-- 6.0 final #24 and #25: crafting project plans (nested reagents, what you
-- hold in bags and bank, reagents shared by projects, recipe cycles, crafts
-- that make more than one) and setting materials aside (overlapping
-- projects, more set aside than you hold, materials used up, a project
-- removed, another character).
-- Run from the repo root: lua5.1 tests/craft_projects_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua",
    "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua", "ProfessionMarket.lua", "ProfessionAlts.lua", "CraftQueue.lua",
    "RecipeSources.lua", "ProfessionPlan.lua", "Workshop.lua", "CraftProjects.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local WS, CPJ = Engine.Workshop, Engine.CraftProjects
print("AetherGuide crafting projects and reserved materials")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

local SILK, BOLT, PACK, THREAD = 4306, 4305, 4245, 2321
local recipes = {
    [BOLT] = { made = 1, r = { [SILK] = 4 }, prof = "Tailoring" },
    [PACK] = { made = 1, r = { [BOLT] = 3, [THREAD] = 2 }, prof = "Tailoring" },
    -- A craft that makes five (like a stack of ammunition), used by two parts.
    [900] = { made = 5, r = { [901] = 1 }, prof = "Engineering" },
    [910] = { made = 1, r = { [900] = 1, [911] = 1 }, prof = "Engineering" },
    [920] = { made = 1, r = { [900] = 1, [921] = 1 }, prof = "Engineering" },
    [930] = { made = 1, r = { [910] = 1, [920] = 1 }, prof = "Engineering" },
    -- Two crafts that make each other (a transmute and its way back).
    [950] = { made = 1, r = { [951] = 2 }, prof = "Alchemy" },
    [951] = { made = 1, r = { [950] = 1 }, prof = "Alchemy" },
    -- One that takes itself.
    [960] = { made = 2, r = { [960] = 1, [961] = 1 }, prof = "Alchemy" },
    -- Nested yields: 3 x 970 (each 2 of 971), 971 made 2 at a time from 3 x 972.
    [970] = { made = 1, r = { [971] = 2 }, prof = "Blacksmithing" },
    [971] = { made = 2, r = { [972] = 3 }, prof = "Blacksmithing" },
}
local bags = {}
local deps = {
    recipe = function(id) return recipes[id] end,
    price = function() return nil end,
    have = function(id) return bags[id] or 0 end,
}
local function have(id) return bags[id] or 0 end
-- The live paths (ReservedNow, the merchant) find recipes through CraftQueue.
Engine.CraftQueue.Recipe = function(_, id) return recipes[id] end
local function buyOf(sum)
    local out = {}
    for _, b in ipairs(sum.buy) do out[b.id] = b.count end
    return out
end
local function craftsOf(sum)
    local out = {}
    for _, c in ipairs(sum.crafts) do out[c.id] = c.times end
    return out
end

---------------------------------------------------------------------------
-- #24 dependency calculations
---------------------------------------------------------------------------

test("nested crafts multiply down, yields round up at each level", function()
    bags = {}
    local sum = WS.Sum(WS.Tree(970, 3, deps))
    local crafts, buy = craftsOf(sum), buyOf(sum)
    eq(crafts[970], 3, "three made")
    eq(crafts[971], 3, "six of 971 at two a craft")
    eq(buy[972], 9, "three crafts of 971 take nine")
    sum = WS.Sum(WS.Tree(971, 5, deps))
    eq(craftsOf(sum)[971], 3, "five at two a craft is three crafts")
    eq(buyOf(sum)[972], 9, "nine for three crafts")
end)

test("what one craft makes beyond the need is used by later parts, and isn't set aside as held", function()
    bags = { [901] = 1 }
    local sum = WS.Sum(WS.Tree(930, 1, deps))
    eq(craftsOf(sum)[900], 1, "one craft of five covers both parts")
    eq(sum.stock[901], 1, "the one material you hold is used")
    eq(sum.stock[900], nil, "the spare from the craft isn't something you hold")
    eq(buyOf(sum)[901], nil, "nothing more to get for it")
end)

test("a spare from a craft isn't kept when the part is bought instead", function()
    bags = {}
    local prices = { [910] = 1, [900] = 1000, [901] = 1000, [911] = 1, [921] = 1, [920] = 100000 }
    local d = { recipe = deps.recipe, have = deps.have, price = function(id) return prices[id] end }
    local t = WS.Tree(930, 1, d)
    local a, b
    for _, c in ipairs(t.children) do if c.id == 910 then a = c elseif c.id == 920 then b = c end end
    eq(a.mode, "buy", "910 is bought")
    eq(b.mode, "make", "920 is made")
    eq(craftsOf(WS.Sum(t))[900], 1, "900 made once, for 920 only")
end)

test("crafts that make each other stop instead of looping", function()
    bags = {}
    local t = WS.Tree(950, 1, deps)
    local sum = WS.Sum(t)
    eq(t.mode, "make", "950 is made")
    eq(t.children[1].id, 951, "from 951")
    eq(t.children[1].mode, "make", "951 is made")
    eq(t.children[1].children[1].id, 950, "which takes 950")
    eq(t.children[1].children[1].mode, "buy", "950 inside its own tree is got, not made again")
    eq(buyOf(sum)[950], 2, "two to get")
    local self = WS.Tree(960, 4, deps)
    eq(self.times, 2, "two crafts of two")
    eq(self.children[1].id, 960, "it takes itself")
    eq(self.children[1].mode, "buy", "and doesn't loop")
end)

test("the bank counts: what you hold is asked for with the bank", function()
    local asked
    local old = GetItemCount
    GetItemCount = function(id, bank) asked = bank; return 7 end
    eq(WS.Have(SILK), 7, "count")
    eq(asked, true, "bank included")
    GetItemCount = old
end)

test("finished things a project counts as made aren't used again as materials", function()
    local store = { list = {} }
    local p = CPJ.New(store, "Bolts and a pack", 1)
    CPJ.AddItem(p, BOLT, 2)
    CPJ.AddItem(p, PACK, 1)
    bags = { [BOLT] = 2 }
    local prog, _, sum = CPJ.Plan(p, have, deps)
    eq(prog.got, 2, "the two bolts count as made")
    eq(craftsOf(sum)[BOLT], 3, "the pack's three bolts are made")
    eq(buyOf(sum)[SILK], 12, "silk for three bolts")
    eq(sum.stock[BOLT], nil, "the counted bolts aren't taken again")
    bags = {}
end)

test("projects share what you hold: the first takes it, the next plans the rest", function()
    local store = { list = {} }
    local a = CPJ.New(store, "A", 1)
    CPJ.AddItem(a, BOLT, 2)
    local b = CPJ.New(store, "B", 2)
    CPJ.AddItem(b, BOLT, 2)
    bags = { [SILK] = 10 }
    local plans = CPJ.PlanAll(store, have, deps)
    eq(plans[a].sum.stock[SILK], 8, "A takes eight")
    eq(plans[b].sum.stock[SILK], 2, "B takes the two left")
    eq(buyOf(plans[b].sum)[SILK], 6, "B still needs six")
    eq(buyOf(plans[a].sum)[SILK], nil, "A needs none")
    local res = CPJ.Reserved(store, {}, have, deps)
    eq(res[SILK].n, 10, "ten set aside, never more than you hold")
    eq(res[SILK].need, 16, "sixteen wanted")
    eq(#res[SILK].why, 2, "for both")
    bags = {}
end)

test("one project's finished things can be another's materials, counted once", function()
    local store = { list = {} }
    local a = CPJ.New(store, "Bolts", 1)
    CPJ.AddItem(a, BOLT, 2)
    local b = CPJ.New(store, "Pack", 2)
    CPJ.AddItem(b, PACK, 1)
    bags = { [BOLT] = 3, [THREAD] = 2 }
    local plans = CPJ.PlanAll(store, have, deps)
    eq(plans[b].sum.stock[BOLT], 1, "the pack gets only the bolt A doesn't count")
    eq(craftsOf(plans[b].sum)[BOLT], 2, "and makes two")
    local res = CPJ.Reserved(store, {}, have, deps)
    eq(res[BOLT].n, 3, "all three bolts set aside")
    bags = {}
end)

---------------------------------------------------------------------------
-- #25 setting materials aside
---------------------------------------------------------------------------

test("setting aside more than you hold: what you hold is set aside, the rest is wanted", function()
    bags = { [2589] = 4 }
    local res = CPJ.Reserved({ list = {} }, { [2589] = 20 }, have, deps)
    eq(res[2589].n, 4, "four held")
    eq(res[2589].need, 20, "twenty wanted")
    eq(CPJ.Short(res, 2589, 4, 1) ~= nil, true, "giving one up leaves you shorter")
    bags = {}
    res = CPJ.Reserved({ list = {} }, { [2589] = 20 }, have, deps)
    eq(res[2589] ~= nil, true, "a hand reservation stays listed when you hold none")
    eq(res[2589].n, 0, "nothing held")
    eq(CPJ.MerchantText(res, have, function() return "Linen" end), nil, "nothing to warn about at a merchant")
end)

test("a hand reservation and a project on the same item add up, capped by what you hold", function()
    local store = { list = {} }
    local p = CPJ.New(store, "Bolts", 1)
    CPJ.AddItem(p, BOLT, 1)
    bags = { [SILK] = 6 }
    local res = CPJ.Reserved(store, { [SILK] = 5 }, have, deps)
    eq(res[SILK].n, 6, "all six held")
    eq(res[SILK].need, 9, "four for the bolt and five by hand")
    bags = {}
end)

test("materials used up by crafting don't count as sold", function()
    local store = { list = {} }
    local p = CPJ.New(store, "Bolts", 1)
    CPJ.AddItem(p, BOLT, 2)
    bags = { [SILK] = 8 }
    local res = CPJ.Reserved(store, {}, have, deps)
    eq(res[SILK].need, 8, "eight wanted")
    -- One bolt made: four silk gone, one bolt in the bags.
    bags = { [SILK] = 4, [BOLT] = 1 }
    res = CPJ.Reserved(store, {}, have, deps)
    eq(res[SILK].need, 4, "four still wanted")
    eq(CPJ.Short(res, SILK, 4, 0), nil, "not short")
    -- Then four silk sold.
    bags = { [SILK] = 0, [BOLT] = 1 }
    res = CPJ.Reserved(store, {}, have, deps)
    eq(res[SILK].need, 4, "still wanted after selling")
    bags = {}
end)

test("at a merchant: selling reserved materials warns, crafting with them and removed projects don't", function()
    local warned = {}
    local oldPrint, oldCount = print, GetItemCount
    print = function(text) warned[#warned + 1] = tostring(text) end
    local ok, err = pcall(function()
    local store = { list = {} }
    local p = CPJ.New(store, "Bolts", 1)
    CPJ.AddItem(p, BOLT, 2)
    AetherGuideCharDB.craftProjects = store
    AetherGuideCharDB.craftReserves = {}
    GetItemCount = function(id) return bags[id] or 0 end
    bags = { [SILK] = 8 }
    CPJ.Changed()
    H.fire("MERCHANT_SHOW")
    -- One bolt made at the anvil next to the merchant.
    bags = { [SILK] = 4, [BOLT] = 1 }
    CPJ.Changed()
    CPJ:CheckSold()
    eq(table.concat(warned, "\n"):find("You sold", 1, true), nil, "crafting isn't selling")
    -- Then two silk sold.
    bags = { [SILK] = 2, [BOLT] = 1 }
    CPJ.Changed()
    CPJ:CheckSold()
    eq(table.concat(warned, "\n"):find("You sold", 1, true) ~= nil, true, "selling warns")
    -- The project removed: selling the rest says nothing.
    warned = {}
    store.list = {}
    CPJ.warned = {}
    CPJ.Changed()
    bags = { [SILK] = 0, [BOLT] = 1 }
    CPJ:CheckSold()
    eq(table.concat(warned, "\n"):find("You sold", 1, true), nil, "a removed project reserves nothing")
    H.fire("MERCHANT_CLOSED")
    end)
    print = oldPrint
    GetItemCount = oldCount
    bags = {}
    assert(ok, err)
end)

test("a removed project frees what it set aside at once", function()
    local store = { list = {} }
    AetherGuideCharDB.craftProjects = store
    AetherGuideCharDB.craftReserves = {}
    local oldCount = GetItemCount
    GetItemCount = function(id) return bags[id] or 0 end
    bags = { [SILK] = 8 }
    local p = CPJ.New(store, "Bolts", 1)
    CPJ.AddItem(p, BOLT, 2)
    CPJ.Changed()
    eq(CPJ:ReservedNow()[SILK].n, 8, "set aside")
    local oldPrint = print
    print = function() end
    local ok, err = pcall(Engine.slashCommands.project.fn, "done 1")
    print = oldPrint
    assert(ok, err)
    eq(CPJ:ReservedNow()[SILK], nil, "freed")
    -- Removing an earlier project keeps the current one current.
    CPJ.New(store, "First", 1)
    CPJ.New(store, "Second", 2)
    local third = CPJ.New(store, "Third", 3)
    eq(store.current, 3, "the third is current")
    print = function() end
    ok, err = pcall(Engine.slashCommands.project.fn, "done 1")
    print = oldPrint
    assert(ok, err)
    eq(CPJ:Current(), third, "still the third")
    GetItemCount = oldCount
    bags = {}
end)

test("another character's projects and reservations are its own", function()
    local oldCount = GetItemCount
    GetItemCount = function(id) return bags[id] or 0 end
    bags = { [SILK] = 8 }
    local first = { craftProjects = { list = {} }, craftReserves = { [SILK] = 3 } }
    local second = { craftProjects = { list = {} }, craftReserves = {} }
    AetherGuideCharDB = first
    CPJ.Changed()
    eq(CPJ:ReservedNow()[SILK].n, 3, "the first character's")
    AetherGuideCharDB = second
    eq(CPJ:ReservedNow()[SILK], nil, "not carried over to the next character")
    AetherGuideCharDB = first
    eq(CPJ:ReservedNow()[SILK].n, 3, "back again")
    GetItemCount = oldCount
    bags = {}
end)

H.done()
