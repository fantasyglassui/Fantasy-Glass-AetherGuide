-- 6.0 phase 05: the profession workshop (Workshop.lua, CraftProjects.lua,
-- RecipeCollection.lua, ProfessionLedger.lua).
-- Run from the repo root: lua5.1 tests/workshop_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua",
    "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua", "ProfessionMarket.lua", "ProfessionAlts.lua", "CraftQueue.lua",
    "RecipeSources.lua", "ProfessionPlan.lua", "Workshop.lua", "CraftProjects.lua", "RecipeCollection.lua", "ProfessionLedger.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local WS, CPJ, RC, PL = Engine.Workshop, Engine.CraftProjects, Engine.RecipeCollection, Engine.ProfessionLedger
print("AetherGuide profession workshop")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

-- A bag of 4 bolts; a bolt is 4 silk.
local recipes = {
    [4305] = { made = 1, r = { [4306] = 4 }, prof = "Tailoring" },                 -- Bolt of Silk Cloth
    [4245] = { made = 1, r = { [4305] = 3, [2321] = 2 }, prof = "Tailoring" },     -- Small Silk Pack
}
local prices = {}
local bags = {}
local deps = {
    recipe = function(id) return recipes[id] end,
    price = function(id) return prices[id] end,
    have = function(id) return bags[id] or 0 end,
}
local names = { [4305] = "Bolt of Silk Cloth", [4306] = "Silk Cloth", [4245] = "Small Silk Pack", [2321] = "Fine Thread" }
local function name(id) return names[id] or ("#" .. id) end

test("a recipe tree goes down to the raw materials", function()
    local t = WS.Tree(4245, 2, deps)
    eq(t.mode, "make", "the pack is made"); eq(t.times, 2, "twice")
    eq(#t.children, 2, "two parts")
    local bolt = t.children[2].id == 4305 and t.children[2] or t.children[1]
    eq(bolt.id, 4305, "bolts"); eq(bolt.need, 6, "six bolts"); eq(bolt.mode, "make", "made from silk (no price to buy)")
    eq(bolt.children[1].id, 4306, "silk"); eq(bolt.children[1].need, 24, "24 silk")
    local sum = WS.Sum(t)
    eq(#sum.crafts, 2, "two crafts"); eq(sum.crafts[1].id, 4305, "bolts first"); eq(sum.crafts[2].id, 4245, "then the pack")
    eq(sum.unknown, 2, "silk and thread have no price")
end)

test("what you hold is used and set aside; closed parts hide their children", function()
    bags = { [4305] = 2, [4306] = 5 }
    local t = WS.Tree(4245, 1, deps)
    local sum = WS.Sum(t)
    eq(sum.stock[4305], 2, "two bolts from the bags"); eq(sum.stock[4306], 4, "four silk for the third bolt")
    local buy = {}
    for _, b in ipairs(sum.buy) do buy[b.id] = b.count end
    eq(buy[4306], nil, "no silk to buy"); eq(buy[2321], 2, "thread to get")
    local open = WS.Lines(t, {}, name)
    local closed = WS.Lines(t, { [t.path] = true }, name)
    assert(#open > #closed, "closing the root hides the parts")
    assert(open[1].text:find("[-]", 1, true), open[1].text)
    assert(closed[1].text:find("[+]", 1, true), closed[1].text)
    bags = {}
end)

test("parts are bought when that's cheaper, made when that's cheaper", function()
    prices = { [4306] = 100, [2321] = 50, [4305] = 300 }
    local t = WS.Tree(4245, 1, deps)
    local bolt
    for _, c in ipairs(t.children) do if c.id == 4305 then bolt = c end end
    eq(bolt.mode, "buy", "a bolt at 300 beats 400 of silk")
    eq(t.cost, 3 * 300 + 2 * 50, "pack cost")
    prices[4305] = 500
    t = WS.Tree(4245, 1, deps)
    for _, c in ipairs(t.children) do if c.id == 4305 then bolt = c end end
    eq(bolt.mode, "make", "silk is cheaper now")
    local forced = WS.Tree(4245, 1, { recipe = deps.recipe, price = deps.price, have = deps.have, force = { ["4245/4305"] = "buy" } })
    for _, c in ipairs(forced.children) do if c.id == 4305 then bolt = c end end
    eq(bolt.mode, "buy", "you can say buy")
end)

test("make or buy compares your own prices", function()
    prices = { [4306] = 100, [2321] = 50, [4305] = 500, [4245] = 1000 }
    local m = WS.MakeOrBuy(4245, deps)
    eq(m.make, 3 * 400 + 100, "make from scratch"); eq(m.buy, 1000, "auction"); eq(m.verdict, "buy", "buying is cheaper")
    prices[4245] = 5000
    eq(WS.MakeOrBuy(4245, deps).verdict, "make", "making is cheaper")
    prices[4306], prices[4305] = nil, nil
    local u = WS.MakeOrBuy(4245, deps)
    eq(u.make, nil, "no guess without a silk price"); eq(u.unknown, 1, "one missing")
    local lines = WS.MakeOrBuyLines(4245, 1, u)
    assert(lines[1]:find("no price", 1, true), lines[1])
    eq(WS.MakeOrBuy(9999, deps), nil, "no recipe")
end)

test("ways to get a material, side by side", function()
    local ways = WS.WaysFrom(2589, { have = 3, others = "on your other characters: Bob 20", auction = { 40, 2 }, vendor = nil,
        source = { vendors = { 1 }, drops = { "Defias Thug" }, dropCount = 5, dropZone = "Westfall" },
        npcs = { [1] = { name = "Trader", zone = "Elwynn Forest", side = "Horde", x = 1, y = 2 } }, faction = "Alliance",
        gather = nil, makeOrBuy = nil })
    local kinds = {}
    for _, w in ipairs(ways) do kinds[w.kind] = w end
    assert(kinds.hold and kinds.alts and kinds.auction and kinds.drop, "hold, alts, auction, drop")
    eq(kinds.vendor, nil, "a vendor of the other side isn't offered")
    eq(kinds.auction.cost, 40, "auction price")
    assert(kinds.auction.text:find("2 days", 1, true), kinds.auction.text)
    assert(kinds.drop.text:find("and 4 more", 1, true), kinds.drop.text)
    eq(WS.NodeFor("Copper Ore", { "Copper Vein" }), "Copper Vein", "ore from its vein")
    eq(WS.NodeFor("Peacebloom", { "Peacebloom" }), "Peacebloom", "herb by name")
    eq(WS.NodeFor("Linen Cloth", { "Copper Vein" }), nil, "cloth isn't gathered")
end)

test("a project is planned as one and followed to the end", function()
    local store = { list = {} }
    local p = CPJ.New(store, "Silk packs", 100)
    eq(store.current, 1, "current")
    CPJ.AddItem(p, 4245, 2)
    CPJ.AddItem(p, 4245, 1)
    eq(p.items[1].count, 3, "added up")
    eq(select(2, CPJ.New(store, "  ")) ~= nil, true, "a name is needed")
    bags = { [4245] = 1, [4306] = 8 }
    prices = {}
    local prog, roots, sum = CPJ.Plan(p, deps.have, deps)
    eq(prog.got, 1, "one made"); eq(prog.left[1].count, 2, "two to go")
    eq(sum.stock[4306], 8, "silk set aside")
    local text = CPJ.NextText(prog, sum, roots, name)
    eq(text, "Next: make Bolt of Silk Cloth (2 times).", "eight silk make two bolts now")
    bags = { [4245] = 0 }
    prog = CPJ.Progress(p, deps.have)
    eq(prog.got, 1, "a pack mailed away still counts")
    bags = { [4245] = 3 }
    prog = CPJ.Progress(p, deps.have)
    eq(prog.done, true, "done")
    eq(CPJ.NextText(prog, {}, {}, name), "Everything is made.", "done text")
    bags = {}
end)

test("reserved materials warn before you give them up", function()
    local store = { list = {} }
    local p = CPJ.New(store, "Silk packs", 1)
    CPJ.AddItem(p, 4305, 2)
    bags = { [4306] = 10, [2589] = 5 }
    local res = CPJ.Reserved(store, { [2589] = 3 }, deps.have, deps)
    eq(res[4306].n, 8, "eight silk for two bolts")
    eq(res[4306].why[1], "Silk packs", "for the project")
    eq(res[2589].n, 3, "set aside by hand")
    eq(CPJ.Short(res, 4306, 10, 2), nil, "selling two leaves eight")
    eq(CPJ.Short(res, 4306, 10, 3).n, 8, "selling three leaves you short")
    eq(CPJ.ByName(res, "Silk Cloth", name), 4306, "found by name")
    local m = CPJ.MerchantText(res, deps.have, name)
    assert(m:find("Silk Cloth (8)", 1, true), m)
    p.done = 5
    res = CPJ.Reserved(store, {}, deps.have, deps)
    eq(res[4306], nil, "a finished project frees its materials")
    bags = {}
end)

local data = {
    recipes = {
        [2963] = { from = 1, to = 15, makes = 2996, name = "Bolt of Linen Cloth", profession = "Tailoring", reagents = { { 2589, 2 } } },
        [3839] = { from = 100, to = 120, makes = 4305, name = "Bolt of Silk Cloth", profession = "Tailoring", reagents = { { 4306, 4 } } },
        [8000] = { from = 160, to = 180, makes = 8001, name = "Mageweave Thing", profession = "Tailoring", reagents = { { 4338, 2 } } },
        [9000] = { from = 50, to = 60, makes = 9001, name = "Copper Thing", profession = "Blacksmithing", reagents = { { 2840, 2 } } },
    },
    recipeItems = { [7001] = { profession = "Tailoring", skill = 225, spell = 7000, makes = 7002 } },
    recipeVendors = { [11] = { 7001 } },
    npcs = { [11] = { name = "Vendor Sally", zone = "Stormwind City", side = "Alliance", x = 50, y = 50 } },
    itemNames = { [7001] = "Pattern: Runecloth Bag" },
    worldDrops = {}, sources = {},
}

test("the recipe collection: known, left, and where to get them", function()
    local all = RC.All(data, "Tailoring")
    eq(#all, 4, "three leveling recipes and one pattern")
    eq(all[#all].name, "Runecloth Bag", "pattern's name without its prefix")
    local known = {}
    RC.Save(known, "Tailoring", { { name = "Bolt of Linen Cloth", recipeID = 2963 } }, 10)
    local c = RC.Collection(data, "Tailoring", known.Tailoring, 120, "Alliance")
    eq(c.total, 4, "total"); eq(c.known, 1, "one known")
    eq(#c.now, 1, "silk bolts learnable at 120"); eq(#c.later, 2, "two later")
    eq(c.kinds.vendor, 1, "one from a vendor"); eq(c.kinds.trainer, 2, "two likely from a trainer")
    local unseen = RC.Collection(data, "Tailoring", nil, 120, "Alliance")
    eq(unseen.seen, false, "window not seen"); eq(unseen.known, 0, "nothing marked known")
end)

test("milestones: the rank to train and what opens up", function()
    local bands = RC.Milestones(data, "Tailoring", nil, "Alliance")
    eq(#bands, 4, "75, 150, 225, 300")
    eq(bands[1].at, 75, "first"); eq(#bands[1].recipes, 1, "silk bolts at 100")
    eq(bands[2].rank, "Expert", "train Expert past 150"); eq(#bands[2].recipes, 1, "mageweave at 160")
    eq(#bands[3].recipes, 1, "the pattern at 225"); eq(bands[3].kinds.vendor, 1, "from a vendor")
    local text = RC.MilestoneText("Tailoring", bands[2])
    assert(text:find("train Expert to go past 150", 1, true), text)
    eq(RC.Reached(152, 75), 150, "150 is new"); eq(RC.Reached(152, 150), nil, "already said")
    eq(RC.Reached(40, nil), nil, "no milestone yet")
end)

test("profession costs: noted, capped, and when they pay back", function()
    local book = {}
    eq(PL.Note(book, "Tailoring", "training", 1000, nil, 0), true, "training")
    PL.Note(book, "Tailoring", "materials", 4000, 4306, 0)
    PL.Note(book, "Tailoring", "sales", 1000, "Small Silk Pack", 86400 * 2)
    eq(PL.Note(book, "Tailoring", "sales", -5, nil, 0), false, "no negative amounts")
    local st = PL.Status(book.Tailoring, 86400 * 2, { name = "Small Silk Pack", profit = 500 })
    eq(st.spent, 5000, "spent"); eq(st.earned, 1000, "earned"); eq(st.net, -4000, "behind")
    eq(st.payDays, 8, "500 a day: eight days"); eq(st.sales, 8, "or eight sales")
    local lines = PL.Lines("Tailoring", st)
    assert(lines[2]:find("training", 1, true), lines[2])
    for i = 1, PL.KEEP + 20 do PL.Note(book, "Tailoring", "materials", 1, nil, i) end
    eq(#book.Tailoring.log, PL.KEEP, "capped")
    eq(PL.ProfFor(7001, { Tailoring = true }, data, {}), "Tailoring", "a pattern is a recipe")
    eq(select(2, PL.ProfFor(4306, { Tailoring = true }, data, {})), "materials", "silk is a material")
    eq(PL.ProfFor(2840, { Tailoring = true }, data, {}), nil, "not for a profession you don't have")
    -- 6.0 final #04: the pack's data alone doesn't say you make it.
    eq(PL.MakerOf("Bolt of Silk Cloth", { Tailoring = true }, data, {}), nil, "not confirmed: not a sale of yours")
    local confirmed = {}
    RC.Save(confirmed, "Tailoring", { { name = "Bolt of Silk Cloth", recipeID = 3839 } }, 10)
    eq(PL.MakerOf("Bolt of Silk Cloth", { Tailoring = true }, data, {}, confirmed), "Tailoring", "sales by name, once your window showed it")
    eq(PL.MakerOf("Bolt of Silk Cloth", { Tailoring = true }, data, { Tailoring = { [4305] = { name = "Bolt of Silk Cloth", r = { [4306] = 4 } } } }),
        "Tailoring", "or a profession window's recipe")
    eq(Engine:GetSetting("professionLedger"), false, "off until you turn it on")
end)

test("commands, settings and pages are there", function()
    for _, w in ipairs({ "tree", "makeorbuy", "ways", "workshop", "project", "reserve", "collection", "unlocks", "investment" }) do
        assert(Engine.slashCommands[w], "/ag " .. w)
    end
    for _, k in ipairs({ "makeOrBuyLine", "craftProjectLine", "reserveWarnings", "milestoneNotice", "professionLedger" }) do
        local found
        for _, d in ipairs(Engine.settingDefs) do if d.key == k then found = d end end
        assert(found and found.section == "professions", k)
    end
    for _, p in ipairs({ "workshop", "tree:4245:1", "ways:4306", "project:", "collection:Tailoring", "unlocks:Tailoring" }) do
        assert(WS:IsPage(p), p)
    end
    local rows = WS:Rows("workshop", {}, function() end)
    assert(#rows >= 3, "workshop rows")
end)

-- 6.0 final #04: a recipe counts as known only when the game confirmed it.
test("recipes learned in game are known; the pack's data alone never is", function()
    local known = {}
    eq(RC.Learned(known, data, 3839, 5), "Tailoring", "learned: its profession from the data")
    local c = RC.Collection(data, "Tailoring", known.Tailoring, 120, "Alliance")
    eq(c.known, 1, "the learned recipe is known"); eq(c.seen, false, "but the window hasn't been read: the rest is unconfirmed")
    RC.Save(known, "Tailoring", { { name = "Bolt of Linen Cloth", recipeID = 2963 } }, 10)
    c = RC.Collection(data, "Tailoring", known.Tailoring, 120, "Alliance")
    eq(c.known, 2, "a later window read keeps what you learned"); eq(c.seen, true, "window seen")
    eq(RC.Learned(known, data, 999999, 5), nil, "a spell the data doesn't know is left for the window")
    eq(RC.Collection(data, "Tailoring", nil, 120, "Alliance").known, 0, "nothing known without the game")
end)

test("a recipe only the Professions pack has is used for plans but shown as not confirmed", function()
    local CQ, PD = Engine.CraftQueue, Engine.ProfData
    local oldData, oldRecipes = PD.data, Engine.CraftProfit.Recipes
    PD.data = data
    Engine.CraftProfit.Recipes = function() return {} end
    AetherGuideDB.profReagents = {}
    local r = CQ:Recipe(4305)
    eq(r and r.confirmed, false, "from the pack: not confirmed"); eq(r.source, "pack", "source")
    eq(WS.Known(4305), false, "not known"); eq(WS.Known(123456), nil, "no recipe at all")
    local mob = WS.MakeOrBuy(4305)
    eq(mob.confirmed, false, "make or buy knows")
    local all = table.concat(WS.MakeOrBuyLines(4305, 1, mob), "\n")
    assert(all:find("isn't counted as known", 1, true), all)
    local tree = WS.Tree(4305, 1)
    assert(WS.NodeText(tree):find("recipe not confirmed", 1, true), WS.NodeText(tree))
    -- Once a window shows it, it's confirmed.
    Engine.CraftProfit.Recipes = function() return { Tailoring = { [4305] = { name = "Bolt of Silk Cloth", made = 1, r = { [4306] = 4 } } } } end
    eq(WS.Known(4305), true, "a profession window confirms it")
    assert(not WS.NodeText(WS.Tree(4305, 1)):find("not confirmed", 1, true), "no mark once confirmed")
    AetherGuideDB.profReagents = { i4305 = { { id = 4306, count = 4 } } }
    Engine.CraftProfit.Recipes = function() return {} end
    eq(WS.Known(4305), true, "reagents read from the game count too")
    PD.data, Engine.CraftProfit.Recipes = oldData, oldRecipes
    AetherGuideDB.profReagents = nil
end)

H.done()
