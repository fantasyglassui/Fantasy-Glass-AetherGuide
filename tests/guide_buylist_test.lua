-- 9.0 Guides -> "Items to buy" (QuestObjectives.lua QM.BuyList and
-- QM:GuidePurchaseRows, the page in ConceptAGuides.lua): how many of each
-- item (quest log, quest data, guide note, summed over quests, have, need
-- and missing), which items can be bought (a vendor, or the game's bind
-- type says it can be traded), items the game hadn't loaded (asked for and
-- the page built once more), the cap, the vendor and Auction House groups,
-- and an honest "Quantity unknown".
-- Run from the repo root: lua5.1 tests/guide_buylist_test.lua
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
print("AetherGuide 9.0: items to buy for the quests ahead")

local QM, C = E.QuestMastery, E.ConceptA
local X = "\195\151"   -- the "×" the campaign's notes use

test("the game's bind type decides what can be traded", function()
    eq(QM.BuyKind({ "Cask", {}, {}, { 277 } }, 4), "vendor", "a vendor sells it, whatever its binding")
    eq(QM.BuyKind({ "Liver", { 1 }, {}, {} }, 0), "auction", "no binding")
    eq(QM.BuyKind(nil, 2), "auction", "binds when equipped")
    eq(QM.BuyKind(nil, 3), "auction", "binds when used")
    eq(QM.BuyKind(nil, 1), "bound", "binds when picked up")
    eq(QM.BuyKind(nil, 4), "bound", "a quest item")
    eq(QM.BuyKind({ "x", {}, {}, {} }, nil), nil, "not known until the game says")
end)

test("a guide note's count, by the item's whole name", function()
    eq(QM.NoteCount("Goretusk Liver Pie: Collect 8 " .. X .. " Goretusk Liver from Goretusk.", "Goretusk Liver"), 8, "the note")
    eq(QM.NoteCount("Collect 3 " .. X .. " goretusk snout.", "Goretusk Snout"), 3, "any case")
    eq(QM.NoteCount("Collect 2 " .. X .. " Goretusk Liver Pie.", "Goretusk Liver"), nil, "another item's name")
    eq(QM.NoteCount("Collect Goretusk Liver.", "Goretusk Liver"), nil, "no count")
end)

test("quantities: the quest log, then the quest data, then the guide's note", function()
    local log = { { text = "Goretusk Liver: 3/8", need = 8, have = 3 } }
    local n, from = QM.QuestItemNeed(723, { "Goretusk Liver" }, log, { ic = { [723] = 6 } }, { "Collect 4 " .. X .. " Goretusk Liver." })
    eq(n, 8, "the log"); eq(from, "log", "from the log")
    n, from = QM.QuestItemNeed(723, { "Goretusk Liver" }, {}, { ic = { [723] = 8 } }, { "Collect 4 " .. X .. " Goretusk Liver." })
    eq(n, 8, "the data"); eq(from, "data", "from the data")
    n, from = QM.QuestItemNeed(723, { "Goretusk Liver" }, {}, { i = { 723 } }, { "Collect 4 " .. X .. " Goretusk Liver." })
    eq(n, 4, "the note"); eq(from, "note", "from the note")
    n = QM.QuestItemNeed(723, { "Goretusk Liver" }, {}, { i = { 723 } }, {})
    eq(n, nil, "nothing says")
    n = QM.QuestItemNeed(723, { "Goretusk Liver", "Foie de sanglier" }, { { text = "Foie de sanglier : 1/8", need = 8 } }, nil, nil)
    eq(n, 8, "the game's own name matches the log in another language")
end)

-- A small world: items, quests and what the player carries.
local ITEMS = {
    [723] = { rec = { "Goretusk Liver", { 157 }, {}, {} }, bind = 0 },
    [730] = { rec = { "Goretusk Snout", { 157 }, {}, {} }, bind = 0 },
    [814] = { rec = { "Flask of Oil", { 36 }, {}, {} }, bind = 0 },
    [1941] = { rec = { "Cask of Merlot", {}, {}, { 277 } }, bind = 4 },
    [1942] = { rec = { "Bottle of Moonshine", {}, {}, { 274 } }, bind = 4 },
    [900] = { rec = { "Gnoll Paw", { 1 }, {}, {} }, bind = 4 },
    [901] = { rec = { "Strange Relic", { 1 }, {}, {} }, bind = nil, loaded = false },
    [902] = { rec = { "Odd Herb", { 1 }, {}, {} }, bind = 0 },
}
local FACTS = {
    [22] = { i = { 723 }, ic = { [723] = 8 } },
    [38] = { i = { 730 }, ic = { [730] = 3 } },
    [103] = { i = { 814 } },
    [116] = { i = { 1941, 1942 }, ic = { [1941] = 1, [1942] = 1 } },
    [97] = { i = { 723 }, ic = { [723] = 5 } },
    [99] = { i = { 900 } },
    [98] = { i = { 901 } },
    [96] = { i = { 902 } },
}
local function Guide()
    return { id = "test-guide", steps = {
        { action = "ACCEPT", questId = 22 },
        { action = "COMPLETE", questId = 103, note = "Keeper of the Flame: Collect 5 " .. X .. " Flask of Oil." },
        { action = "TURNIN", questId = 22 },
        { action = "TURNIN", questId = 38 },
        { action = "TURNIN", questId = 103 },
        { action = "TURNIN", questId = 116 },
        { action = "TURNIN", questId = 99 },
        { action = "TURNIN", questId = 98 },
        { action = "TURNIN", questId = 97 },
        { action = "TURNIN", questId = 96 },
    } }
end
local function Look(over)
    local requested = {}
    local look = {
        facts = function(q) return FACTS[q] end,
        item = function(id) return ITEMS[id] and ITEMS[id].rec end,
        itemName = function(id) return ITEMS[id].rec[1] end,
        gameName = function(id) return ITEMS[id].rec[1] end,
        bind = function(id) local it = ITEMS[id]; return it.bind, it.loaded ~= false end,
        request = function(id) requested[#requested + 1] = id end,
        count = function(id) return ({ [723] = 3, [730] = 3 })[id] or 0 end,
        log = function() return {} end, done = function() return false end,
        applicable = function() return true end,
        source = function(id, kind) return kind == "vendor" and ("Sold by vendor " .. id) or nil end,
        price = function(id) if id == 814 then return 125, 2 end end,
        requested = requested,
    }
    for k, v in pairs(over or {}) do look[k] = v end
    return look
end
local function Find(list, id)
    for _, g in ipairs({ "vendor", "auction" }) do
        for _, r in ipairs(list[g]) do if r.item == id then return r, g end end
    end
end

test("summed over the quests ahead, with have, need and missing", function()
    local list = QM.BuyList(Guide(), 1, Look())
    local liver, group = Find(list, 723)
    eq(group, "auction", "the liver isn't sold by a vendor but can be traded")
    eq(liver.need, 13, "8 for Goretusk Liver Pie and 5 for the other quest")
    eq(#liver.quests, 2, "both quests are named"); eq(liver.quests[1], 22, "the pie first")
    eq(liver.have, 3, "three in the bags"); eq(liver.missing, 10, "ten to go")
    eq(Find(list, 730), nil, "three snouts carried: enough for Westfall Stew, so not listed")
    eq(list.enough, 1, "and counted")
    local oil = Find(list, 814)
    eq(oil.need, 5, "the guide's note gives the flasks of oil"); eq(oil.price, 125, "the last price seen"); eq(oil.days, 2, "and its age")
end)

test("vendor items and Auction House items, soonest first", function()
    local list = QM.BuyList(Guide(), 1, Look())
    eq(#list.vendor, 2, "Dry Times' two vendor items")
    eq(list.vendor[1].item, 1941, "same step: lower id first"); eq(list.vendor[1].source, "Sold by vendor 1941", "the vendor line")
    eq(list.vendor[1].need, 1, "one cask")
    local order = {}
    for _, r in ipairs(list.auction) do order[#order + 1] = r.item end
    eq(table.concat(order, ","), "723,814,902", "the liver (step 1), the oil (step 2), the herb last")
    eq(list.bound, 1, "the gnoll paw binds when picked up: left out and counted")
    eq(Find(list, 900), nil, "not listed")
end)

test("an item the game hasn't loaded is asked for, not guessed", function()
    local look = Look()
    local list = QM.BuyList(Guide(), 1, look)
    eq(#list.waiting, 1, "one item waiting"); eq(list.waiting[1], 901, "the relic")
    eq(look.requested[1], 901, "the game was asked for it"); eq(Find(list, 901), nil, "not listed yet")
end)

test("honest when no source knows how many", function()
    local list = QM.BuyList(Guide(), 1, Look())
    local herb = Find(list, 902)
    eq(herb.need, 0, "no count"); eq(herb.unknown, true, "unknown")
    local row = C.BuyRow(herb)
    eq(row.value, "Quantity unknown", "said so"); has(row.subtitle, "Auction House", "where to buy it")
end)

test("the list starts at the saved step and is capped, with a count of the rest", function()
    local list = QM.BuyList(Guide(), 5, Look())
    eq(Find(list, 723).quests[1], 97, "the pie's turn-in is behind the saved step; only the later quest counts")
    eq(Find(list, 723).need, 5, "its five")
    list = QM.BuyList(Guide(), 1, Look(), 2)
    eq(#list.vendor + #list.auction, 2, "two rows"); eq(list.more, 3, "three more counted")
    eq(Find(list, 723) ~= nil and Find(list, 814) ~= nil, true, "the soonest kept")
end)

test("done, skipped and other-side turn-ins don't count", function()
    local list = QM.BuyList(Guide(), 1, Look({ done = function(q) return q == 22 end,
        applicable = function(step) return step.questId ~= 97 end }))
    eq(Find(list, 723), nil, "both liver quests gone")
end)

test("the page rows: need, missing, have, Auction House price", function()
    local row = C.BuyRow({ item = 723, name = "Goretusk Liver", kind = "auction", quests = { 22, 97 }, need = 13, have = 3, missing = 10, price = 125, days = 2 })
    eq(row.value, "Missing 10", "missing once some are carried")
    has(row.tip, "Have 3 of 13", "have of need"); has(row.subtitle, "last seen", "the price is labelled as last seen")
    has(row.subtitle, "2 days ago", "with its age")
    row = C.BuyRow({ item = 1941, name = "Cask of Merlot", kind = "vendor", quests = { 116 }, need = 1, have = 0, missing = 1, source = "Sold by Barkeep" })
    eq(row.value, "Need 1", "need when none carried"); has(row.subtitle, "Sold by Barkeep", "the vendor line")
    row = C.BuyRow({ item = 1, name = "Thing", kind = "auction", quests = { 1, 2 }, need = 4, unknown = true, have = 0, missing = 4 })
    eq(row.value, "Need 4 or more", "one quest's count unknown")
    has(row.subtitle, "Auction House", "no price seen: just the place")
end)

-- The game's item data, for the live path.
local loaded, requests = {}, {}
C_Item = C_Item or {}
local oldInfo, oldReq, oldCount = C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID, C_Item.GetItemCount
C_Item.GetItemInfo = function(id)
    local it = ITEMS[id]
    if not it or (it.loaded == false and not loaded[id]) then return nil end
    return it.rec[1], "link", 1, 10, 1, "", "", 20, "", 0, 1, 7, 0, (id == 901 and 0 or it.bind)
end
C_Item.RequestLoadItemDataByID = function(id) requests[#requests + 1] = id end
C_Item.GetItemCount = function() return 0 end

test("the live list: the bind type from the game, uncached items, one refresh", function()
    local oldData = E.QuestFactsData
    E.QuestFactsData = { questFacts = FACTS, questItems = {} }
    for id, it in pairs(ITEMS) do E.QuestFactsData.questItems[id] = it.rec end
    local refreshed = 0
    QM.OnBuyListReady = function() refreshed = refreshed + 1 end
    QM.buyWait = nil
    local guide = Guide()
    local list = QM:GuidePurchaseRows(guide, 1)
    eq(#list.waiting, 1, "the relic isn't loaded"); eq(requests[1], 901, "asked for")
    eq(Find(list, 723).need, 13, "the quest data's counts reach the list")
    eq(list.bound, 1, "bound by the game's bind type")
    loaded[901] = true
    QM.ItemArrived(nil, 901)
    eq(refreshed, 1, "the page is built again once the item arrives")
    list = QM:GuidePurchaseRows(guide, 1)
    eq(#list.waiting, 0, "nothing waiting"); eq(Find(list, 901).kind, "auction", "the relic can be traded after all")
    loaded[901] = nil
    QM:GuidePurchaseRows(guide, 1)
    QM.ItemArrived(nil, 901)
    eq(refreshed, 1, "never more than once for the same list")
    QM.OnBuyListReady, QM.buyWait = nil, nil
    E.QuestFactsData = oldData
end)

test("Goretusk Liver Pie needs 8 in the shipped quest data", function()
    local d = E.QuestFactsData
    if not (d and d.questFacts) then
        local env = setmetatable({ AetherGuide = { } }, { __index = _G })
        local chunk = assert(loadfile("AetherGuide_QuestFacts/Data.lua"))
        setfenv(chunk, env)
        chunk()
        d = env.AetherGuide.QuestFactsData
    end
    eq(d.questFacts[22].ic[723], 8, "Goretusk Liver Pie")
    eq(d.questFacts[38].ic[730], 3, "Westfall Stew's snouts")
    eq(d.questFacts[103].ic[814], 5, "Keeper of the Flame's flasks of oil")
    eq(d.questFacts[116].ic[1941], 1, "Dry Times' cask of Merlot")
end)

C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID, C_Item.GetItemCount = oldInfo, oldReq, oldCount
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
