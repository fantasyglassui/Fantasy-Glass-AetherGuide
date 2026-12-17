-- 9.0 Every list of items to buy goes through BuyList.lua (E.BuyList):
-- the line under a quest's steps, /ag quest items, the town visit, the
-- one vendor stop and trip manifest (/ag inventory), and the profession
-- material lists (the recipe shopping list and materials pages, /ag
-- shoplist, /ag craftqueue, /ag mats, the craft summary). Each shows how
-- many (need, have, missing), lists every item that can be traded (not
-- only vendor ones), keeps bound items out with a count, and says vendor
-- or Auction House with the last price seen.
-- Run from the repo root: lua5.1 tests/buy_lists_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
local function has(text, part, what) if not tostring(text):find(part, 1, true) then error((what or "") .. ": no '" .. part .. "' in: " .. tostring(text), 2) end end
local function hasnt(text, part, what) if tostring(text):find(part, 1, true) then error((what or "") .. ": '" .. part .. "' in: " .. tostring(text), 2) end end
print("AetherGuide 9.0: every list of items to buy")

local BL, QM, C, TV, LG = E.BuyList, E.QuestMastery, E.ConceptA, E.TownVisit, E.Logistics
local X = "\195\151"

-- A small world: quest items, materials, and what the player carries.
local ITEMS = {
    [723] = { rec = { "Goretusk Liver", { 157 }, {}, {} }, bind = 0 },
    [814] = { rec = { "Flask of Oil", { 36 }, {}, {} }, bind = 0 },
    [1941] = { rec = { "Cask of Merlot", {}, {}, { 277 } }, bind = 4 },
    [1942] = { rec = { "Bottle of Moonshine", {}, {}, { 274 } }, bind = 4 },
    [900] = { rec = { "Gnoll Paw", { 1 }, {}, {} }, bind = 1 },
    [901] = { rec = { "Strange Relic", { 1 }, {}, {} }, bind = nil, loaded = false },
    [2589] = { name = "Linen Cloth", bind = 0 },
    [2320] = { name = "Coarse Thread", bind = 0, vendor = true },
    [3000] = { name = "Bound Essence", bind = 1 },
}
local FACTS = {
    [22] = { i = { 723 }, ic = { [723] = 8 } },
    [103] = { i = { 814 } },
    [116] = { i = { 1941, 1942 }, ic = { [1941] = 1, [1942] = 1 } },
    [99] = { i = { 900 } },
    [98] = { i = { 901 } },
}
local BAGS = { [723] = 3, [2589] = 4 }
local function Name(id) local it = ITEMS[id]; return it.rec and it.rec[1] or it.name end

local function Look(over)
    local requested = {}
    local look = {
        facts = function(q) return FACTS[q] end,
        item = function(id) return ITEMS[id] and ITEMS[id].rec end,
        itemName = Name, gameName = Name,
        vendor = function(id) return ITEMS[id] and ITEMS[id].vendor end,
        bind = function(id) local it = ITEMS[id]; return it.bind, it.loaded ~= false end,
        request = function(id) requested[#requested + 1] = id end,
        count = function(id) return BAGS[id] or 0 end,
        log = function() return {} end, done = function() return false end,
        applicable = function() return true end,
        source = function(id, kind) return kind == "vendor" and ("Sold by vendor " .. id) or nil end,
        price = function(id) if id == 723 or id == 2589 then return 125, 2 end end,
        requested = requested,
    }
    for k, v in pairs(over or {}) do look[k] = v end
    return look
end
local function Find(list, id)
    for _, g in ipairs({ "vendor", "auction", "other" }) do
        for _, r in ipairs(list[g]) do if r.item == id then return r, g end end
    end
end

---------------------------------------------------------------------------
-- The shared parts
---------------------------------------------------------------------------
test("quest lists: quantities, every tradable item, bound ones counted", function()
    local list = BL.FromQuests({ { q = 22, step = 1 }, { q = 103, step = 2 }, { q = 116, step = 3 }, { q = 99, step = 4 } }, Look(), nil,
        { [103] = { "Keeper of the Flame: Collect 5 " .. X .. " Flask of Oil." } })
    local liver, g = Find(list, 723)
    eq(g, "auction", "the liver isn't sold by a vendor but can be traded")
    eq(liver.need, 8, "the quest data's 8"); eq(liver.missing, 5, "three carried")
    eq(Find(list, 814).need, 5, "the guide note's 5 flasks")
    eq(select(2, Find(list, 1941)), "vendor", "a vendor sells the cask")
    eq(Find(list, 1941).vendors[1], 277, "with the vendor's id, for the town visit")
    eq(Find(list, 900), nil, "the paw binds when picked up"); eq(list.bound, 1, "and is counted")
    has(table.concat(BL.CountLines(list), " "), "1 items drop only or bind to you", "the count line")
end)

test("material lists: need, have, missing; vendor, Auction House, and what can't be bought", function()
    local list = BL.FromCounts({ { item = 2589, need = 10 }, { item = 2320, need = 2, have = 0 }, { item = 3000, need = 1 },
        { item = 901, need = 3 } }, Look())
    local linen, g = Find(list, 2589)
    eq(g, "auction", "linen can be traded"); eq(linen.need, 10, "need"); eq(linen.have, 4, "have, from the bags"); eq(linen.missing, 6, "missing")
    eq(linen.price, 125, "the last price seen")
    eq(select(2, Find(list, 2320)), "vendor", "thread: a vendor's price was seen")
    local essence, ge = Find(list, 3000)
    eq(ge, "other", "kept apart"); eq(essence.kind, "bound", "it binds")
    has(BL.PlaceText(essence), "Can't be bought", "said so")
    eq(Find(list, 901).kind, "waiting", "the game hasn't said yet"); eq(list.waiting[1], 901, "asked for")
    eq(BL.PlaceText(Find(list, 901)), "Checking with the game", "said so")
    list = BL.FromCounts({ { item = 2589, need = 4 } }, Look())
    eq(list.enough, 1, "four carried, four needed: enough"); eq(#list.auction, 0, "not listed")
end)

test("the words: quantity, place with the last price, the short line", function()
    local row = { item = 723, name = "Goretusk Liver", kind = "auction", need = 8, have = 0, missing = 8, quests = { 22 } }
    eq(BL.QuantityText(row), "Need 8", "need"); eq(BL.Short(row), "Buy 8 Goretusk Liver (Auction House)", "the tracker line")
    row.have, row.missing = 3, 5
    eq(BL.QuantityText(row), "Missing 5", "missing"); eq(BL.Short(row), "Buy 5 Goretusk Liver (Auction House)", "what's left to buy")
    row.price, row.days = 125, 2
    has(BL.PlaceText(row), "last seen", "the price is labelled"); has(BL.PlaceText(row), "2 days ago", "with its age")
    eq(BL.Short({ name = "Flask of Oil", kind = "vendor", need = 0, unknown = true }), "Buy Flask of Oil (vendor)", "no count: none made up")
    eq(BL.QuantityText({ need = 0, unknown = true }), "Quantity unknown", "honest")
    local text = BL.LineText({ vendor = { { item = 1941, name = "Cask of Merlot", kind = "vendor", need = 1, missing = 1 },
        { item = 1942, name = "Bottle of Moonshine", kind = "vendor", need = 1, missing = 1 } },
        auction = { { item = 723, name = "Goretusk Liver", kind = "auction", need = 8, missing = 8 } } })
    has(text, "Buy 8 Goretusk Liver (Auction House)", "first"); has(text, "Buy 1 Cask of Merlot (vendor) and 2 more", "short: the rest counted")
end)

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local loaded = {}
C_Item = C_Item or {}
local oldInfo, oldReq, oldCount = C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID, C_Item.GetItemCount
local oldGII = GetItemInfo
C_Item.GetItemInfo = function(id)
    local it = ITEMS[id]
    if not it or (it.loaded == false and not loaded[id]) then return nil end
    return Name(id), "link", 1, 10, 1, "", "", 20, "", 0, 1, 7, 0, it.bind
end
GetItemInfo = C_Item.GetItemInfo
C_Item.RequestLoadItemDataByID = function() end
C_Item.GetItemCount = function(id) return BAGS[id] or 0 end
local oldGIC = GetItemCount
GetItemCount = C_Item.GetItemCount
-- Prices seen: a merchant's for the thread, the Auction House's for linen and liver.
AetherGuideDB.vendorPrices = { [2320] = 10 }
local AP = E.AuctionPrices
local oldPrice = AP.Price
AP.Price = function(_, id) if id == 2589 or id == 723 then return 125, 2 end end
local oldData = E.QuestFactsData
E.QuestFactsData = { questFacts = FACTS, questItems = {} }
for id, it in pairs(ITEMS) do if it.rec then E.QuestFactsData.questItems[id] = it.rec end end

test("the line under a quest's steps: short, with how many and where", function()
    local guide = { id = "g", steps = { { action = "ACCEPT", questId = 22 }, { action = "COMPLETE", questId = 103, note = "Collect 5 " .. X .. " Flask of Oil." } } }
    eq(BL:StepLine({ action = "ACCEPT", questId = 22 }, guide, 1), "Buy 5 Goretusk Liver (Auction House)", "eight wanted, three carried")
    eq(BL:StepLine({ action = "COMPLETE", questId = 103 }, guide, 2), "Buy 5 Flask of Oil (Auction House)", "the guide note's count")
    has(BL:StepLine({ action = "TURNIN", questId = 116 }, guide, 3), "Buy 1 Cask of Merlot (vendor)", "vendor items")
    eq(BL:StepLine({ action = "ACCEPT", questId = 99 }, guide, 1), nil, "a bound item: nothing to buy")
    local lines = E:GetNoteLines({ action = "ACCEPT", questId = 22 }, guide, 1)
    local found
    for j, id in pairs(lines.providers) do if id == "questBuy" then found = lines[j] end end
    eq(found, "Buy 5 Goretusk Liver (Auction House)", "it reaches the tracker")
    E:SetSetting("questBuyLine", false)
    eq(BL:StepLine({ action = "ACCEPT", questId = 22 }, guide, 1), nil, "off when turned off")
    E:SetSetting("questBuyLine", true)
end)

test("/ag quest items: the quest data's count and the Auction House", function()
    local plan = QM:ItemPlan(22)
    eq(plan[1].need, 8, "from the quest data when the quest isn't in the log")
    eq(plan[1].buy, "auction", "it can be traded")
    plan = QM:ItemPlan(99)
    eq(plan[1].buy, "bound", "the paw can't be bought")
end)

test("the town visit: the town's vendors first, the Auction House after", function()
    local cask = { item = 1941, name = "Cask of Merlot", kind = "vendor", need = 1, missing = 1, vendors = { 277 } }
    local moon = { item = 1942, name = "Bottle of Moonshine", kind = "vendor", need = 1, missing = 1, vendors = { 274 } }
    local liver = { item = 723, name = "Goretusk Liver", kind = "auction", need = 8, missing = 5 }
    local npcs = { { id = 277, name = "Barkeep Dobbins", kind = "vendor", x = 40, y = 40, sub = "Bartender" },
        { id = 5, name = "Smith", kind = "vendor", x = 50, y = 50, repair = true } }
    local plan = TV.Plan({ buy = { cask, moon }, auction = { liver } }, npcs, { x = 45, y = 45 }, 1000, 1000, {})
    eq(#plan.stops, 1, "one stop: the barkeep here sells the cask")
    eq(plan.stops[1].name, "Barkeep Dobbins", "at the barkeep"); eq(plan.stops[1].tasks[1], "buy 1 Cask of Merlot", "how many")
    local text = table.concat(TV.Lines(plan), "\n")
    hasnt(text, "Moonshine", "no vendor in town sells the moonshine")
    has(text, "For your quests, at the Auction House: 5 Goretusk Liver.", "the Auction House line, with how many")
end)

test("one vendor stop and the trip manifest list quest items too", function()
    local list = BL.FromQuests({ { q = 22, step = 1 }, { q = 116, step = 2 } }, Look())
    local f = { bags = {}, questBuy = list }
    local trip = LG.VendorTrip(f, {}, 277)
    eq(#trip.quest, 1, "the merchant on the step sells the cask"); eq(trip.quest[1].item, 1941, "the cask")
    has(LG.VendorText(trip), "buy 1 Cask of Merlot", "in the line under the step")
    trip = LG.VendorTrip(f, {})
    eq(#trip.quest, 0, "no merchant named: nothing claimed for this one"); eq(#trip.questAll, 2, "but both vendor items for /ag inventory vendor")
    local secs = LG.Manifest({ questBuy = list })
    eq(secs[1].title, "Shopping", "the shopping section")
    local text = table.concat(secs[1].lines, "\n")
    has(text, "Goretusk Liver: Missing 5", "how many"); has(text, "Auction House, last seen", "where, with the price")
    has(text, "Cask of Merlot: Need 1", "vendor items too")
    eq(secs[1].todo, 3, "each one counts")
end)

test("the recipe shopping list: need, have, missing, by where to buy it", function()
    local oldMP = E.Adaptive and E.Adaptive.MaterialPlan
    E.Adaptive = E.Adaptive or {}
    E.Adaptive.MaterialPlan = function(_, n, items)
        local out = {}
        for _, v in ipairs(items) do
            local have = BAGS[v.id] or 0
            out[#out + 1] = { itemId = v.id, need = v.count * n, have = have, missing = math.max(0, v.count * n - have) }
        end
        return out
    end
    C.selectedRecipe = { name = "Linen Bag", items = { { id = 2589, count = 5 }, { id = 2320, count = 1 }, { id = 3000, count = 1 } } }
    C.craftCount = 2
    local rows = {}
    C.Pages["@recipeshopping"](rows)
    local texts = {}
    for _, r in ipairs(rows) do texts[#texts + 1] = r.text end
    local text = table.concat(texts, "\n")
    has(text, "Buy from a vendor\n  Coarse Thread: need 2, have 0, missing 2", "the vendor group")
    has(text, "Auction House\n  Linen Cloth: need 10, have 4, missing 6", "the Auction House group")
    has(text, "last seen at", "with the last price")
    has(text, "Can't be bought\n  Bound Essence: need 2, have 0, missing 2", "what can't be bought, apart")
    rows = {}
    C.Pages["@materials"](rows)
    texts = {}
    for _, r in ipairs(rows) do texts[#texts + 1] = r.text end
    has(table.concat(texts, "\n"), "Linen Cloth: need 10, have 4, missing 6 \194\183 Auction House", "the materials page says where too")
    E.Adaptive.MaterialPlan = oldMP
    C.selectedRecipe = nil
end)

test("material places for /ag craftqueue, /ag mats, /ag shoplist and the craft summary", function()
    local places = BL.Places({ { item = 2589, need = 6, have = 0 }, { item = 2320, need = 2, have = 0 }, { item = 3000, need = 1, have = 0 } })
    eq(places[2589].kind, "auction", "linen"); eq(places[2320].kind, "vendor", "thread")
    eq(places[3000], nil, "nothing to say where to buy a bound one")
end)

local function Capture(fn)
    local out, old = {}, AetherGuide.Out
    AetherGuide.Out = function(t) out[#out + 1] = tostring(t) end
    local ok, err = pcall(fn)
    AetherGuide.Out = old
    assert(ok, err)
    return table.concat(out, "\n")
end

test("/ag craftqueue, /ag shoplist, /ag mats and the craft summary say where to buy", function()
    -- /ag craftqueue
    local CQ = E.CraftQueue
    local oldRecipe, oldPlan = CQ.Recipe, CQ.Plan
    CQ.Recipe = function() return { r = { [2589] = 5 } } end
    CQ.Plan = function() return { crafts = { { id = 5762, times = 2, made = 1 } }, buy = { { id = 2589, count = 6 }, { id = 2320, count = 2 }, { id = 3000, count = 1 } }, cost = 0, unknown = 3 } end
    local text = Capture(function() E.slashCommands.craftqueue.fn("5762 2") end)
    CQ.Recipe, CQ.Plan = oldRecipe, oldPlan
    has(text, "6 Linen Cloth - Auction House, last seen at", "linen at the Auction House, with its price")
    has(text, "2 Coarse Thread - Seen at a merchant for", "the thread from a merchant")
    hasnt(text, "Bound Essence - Auction House", "the bound one isn't sent to the Auction House")
    -- /ag shoplist
    local PP, PD = E.ProfessionPlan, E.ProfData
    local saved = { PP.Skill, PP.ShoppingList, PP.ShoppingRange, PP.RoutesFor, PD.data.recipes }
    PD.data.recipes = { [1] = { profession = "Tailoring" } }
    PP.Skill = function() return 50, 75 end
    PP.ShoppingList = function() return { { id = 2589, need = 10, have = 4 }, { id = 3000, need = 2, have = 0 } }, 75, true end
    PP.ShoppingRange = function() return {}, 75, true end
    PP.RoutesFor = function() return {} end
    text = Capture(function() E.slashCommands.shoplist.fn("tailoring") end)
    PP.Skill, PP.ShoppingList, PP.ShoppingRange, PP.RoutesFor, PD.data.recipes = saved[1], saved[2], saved[3], saved[4], saved[5]
    has(text, "Linen Cloth: 6 more (you have 4) \194\183 Auction House, last seen at", "shoplist: how many and where")
    hasnt(text, "Bound Essence: 2 more (you have 0) \194\183", "nothing claimed for the bound one")
    -- /ag mats
    local PA = E.ProfAlts
    local oldNeeds, oldHave = PA.GuideNeeds, PA.HaveHere
    PA.GuideNeeds = function() return { { id = 2589, need = 10 }, { id = 2320, need = 2 } } end
    PA.HaveHere = function(_, id) return BAGS[id] or 0 end
    local rows = PA:ShoppingRows({ title = "Tailoring", steps = {} }, 1)
    PA.GuideNeeds, PA.HaveHere = oldNeeds, oldHave
    local texts = {}
    for _, r in ipairs(rows) do texts[#texts + 1] = r.text end
    has(table.concat(texts, "\n"), "Linen Cloth: need 10, have 4 \194\183 Auction House", "mats: need, have and where")
    -- The craft summary
    local WS = E.Workshop
    local oldSum = WS.Sum
    WS.Sum = function() return { crafts = {}, buy = { { id = 2589, count = 6, each = 125 } }, cost = 750 } end
    C.craftTree = {}
    rows = {}
    C.Pages["@craftsummary"](rows)
    WS.Sum, C.craftTree = oldSum, nil
    texts = {}
    for _, r in ipairs(rows) do texts[#texts + 1] = r.text end
    has(table.concat(texts, "\n"), "each \194\183 Auction House, last seen at", "the craft summary says where")
end)

E.QuestFactsData = oldData
C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID, C_Item.GetItemCount = oldInfo, oldReq, oldCount
GetItemInfo, GetItemCount, AP.Price = oldGII, oldGIC, oldPrice
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
