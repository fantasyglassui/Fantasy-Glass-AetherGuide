-- 9.0 A shopping list when the guide takes you into a new zone
-- (ZoneShop.lua): once per zone stay of a guide, not on a one-step flicker
-- to another map, not in combat (it comes after), the quests handed in
-- during that stay through the shared buy list (vendor with its place,
-- Auction House, need and missing, bound items left out and counted, items
-- you carry enough of left out), a card on the Modern Glass tracker between
-- the objective and Up next with Full list and Dismiss, a line on the
-- classic tracker, a setting, /ag shoplist zone, and no second showing
-- after a reload.
-- Run from the repo root: lua5.1 tests/zone_shop_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
local function has(text, part, what) if not tostring(text):find(part, 1, true) then error((what or "") .. ": no '" .. part .. "' in: " .. tostring(text), 2) end end
print("AetherGuide 9.0: a shopping list when entering a zone")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
UI.runTimers(4)
local ZS, C, BL = E.ZoneShop, E.ConceptA, E.BuyList

-- The game: zone names, and what it says of the items (bind type 0: anyone
-- can trade it; 1: binds when picked up). The items, counts and vendors
-- come from the real quest data (QuestFacts).
local NAMES = { [1436] = "Westfall", [1433] = "Redridge Mountains", [1453] = "Stormwind City" }
C_Map.GetMapInfo = function(id) return { mapID = id, name = NAMES[id] or "Elwynn Forest", mapType = 3, parentMapID = 1415 } end
local BIND = { [723] = 0, [814] = 0, [1015] = 1, [159] = 0, [2665] = 0 }
C_Item.GetItemInfo = function(id)
    if BIND[id] == nil then return nil end
    return "Item " .. id, nil, 1, 10, 0, "Trade Goods", "Meat", 20, "", nil, 10, 7, 8, BIND[id]
end
local bags = {}
C_Item.GetItemCount = function(id) return bags[id] or 0 end
local fighting = false
InCombatLockdown = function() return fighting end

-- A guide: Westfall (with a one-step trip to Stormwind in the middle), then
-- Redridge. Quests 22 (8 Goretusk Liver) and 103 (5 Flask of Oil) are
-- handed in in Westfall; 16 (Refreshing Spring Water, a vendor's) and 90
-- (Stormwind Seasoning Herbs, a vendor's; 10 Lean Wolf Flank, bound here)
-- in Redridge.
local function S(action, q, map) return { action = action, questId = q, zoneMapId = map, x = 50, y = 50 } end
E:RegisterGuide({
    id = "zoneshop_test", title = "Zone shop test (12-20)", faction = "Alliance", minLevel = 12, maxLevel = 20,
    steps = {
        S("ACCEPT", 22, 1436), S("ACCEPT", 103, 1436), S("COMPLETE", 22, 1436), S("TURNIN", 22, 1436),
        { action = "TRAVEL", zoneMapId = 1453, x = 60, y = 60, note = "A quick trip to town." },
        S("COMPLETE", 103, 1436), S("TURNIN", 103, 1436), { action = "GRIND", zoneMapId = 1436, x = 40, y = 40, note = "Grind." },
        S("ACCEPT", 16, 1433), S("ACCEPT", 90, 1433), S("TURNIN", 16, 1433), S("TURNIN", 90, 1433),
        { action = "GRIND", zoneMapId = 1433, x = 40, y = 40, note = "Grind." },
    },
})
local G = E:GetGuide("zoneshop_test")
assert(G, "the test guide")
local shows = 0
local lastCard
local function Seen()
    if ZS.card and ZS.card ~= lastCard then shows = shows + 1 end
    lastCard = ZS.card
end
local function Settle()
    for _ = 1, 4 do
        UI.runTimers(1)
        for _ = 1, 100 do E:RunJobsOnce(0.016) end
    end
end
local function Go(i) E:SelectGuide("zoneshop_test", i); Settle(); Seen() end
local function Layout() C:ReflowTracker(); UI.runTimers(1); return C.glassTrackerLayout end

test("the quest data isn't loaded at login for this", function()
    eq(E.QuestFactsData, nil, "still on demand after login")
    eq(ZS.ready, true, "past login")
end)

test("zone stays: a one-step trip elsewhere is a flicker, short stretches aren't stays", function()
    local runs = ZS.Runs(G.steps, function(s) return s.zoneMapId end)
    eq(#runs, 2, "two stays")
    eq(runs[1].zone, 1436, "Westfall"); eq(runs[1].first, 1, "from 1"); eq(runs[1].last, 8, "the trip to town inside it")
    eq(runs[2].zone, 1433, "Redridge"); eq(runs[2].first, 9, "from 9")
    eq(ZS.RunAt(runs, 5), runs[1], "the trip belongs to the Westfall stay")
    local blip = ZS.Runs({ { zoneMapId = 1 }, { zoneMapId = 1 }, { zoneMapId = 2 }, { zoneMapId = 2 } }, function(s) return s.zoneMapId end)
    eq(#blip, 0, "two steps here and two there: no stay yet")
end)

test("entering a zone: the list for the quests handed in there, vendor and Auction House, need", function()
    AetherGuideCharDB.zoneShopSeen = {}
    ZS.card = nil
    Go(1)
    local card = ZS.card
    assert(card, "a list on entering Westfall")
    eq(card.name, "Westfall", "the zone")
    local view = ZS:Card()
    eq(view.title, "Shopping for Westfall", "the heading")
    eq(#view.groups, 1, "one group")
    eq(view.groups[1].kind, "auction", "both can be traded: the Auction House")
    local names = {}
    for _, r in ipairs(view.groups[1].rows) do names[#names + 1] = r.name .. "=" .. r.quantity end
    table.sort(names)
    eq(table.concat(names, ","), "Flask of Oil=Need 5,Goretusk Liver=Need 8", "the quest data's counts")
end)

test("once per stay: not again on the step to town and back, nor further along", function()
    local before = shows
    local card = ZS.card
    Go(5); eq(ZS.card, card, "the trip to town: the same list")
    Go(6); eq(ZS.card, card, "back in Westfall: the same list")
    eq(shows, before, "no new list")
    eq(#AetherGuideCharDB.zoneShopSeen, 1, "one stay remembered")
end)

test("the next zone: vendor rows with the vendor's place, bound items counted, not listed", function()
    Go(9)
    local card = ZS.card
    assert(card and card.name == "Redridge Mountains", "the Redridge list")
    local view = ZS:Card()
    eq(view.groups[1].kind, "vendor", "vendor first")
    -- 10.0: vendor rows come under the town (or zone) of their vendor.
    local vendorNames = {}
    for _, g in ipairs(view.groups) do
        if g.kind == "vendor" then
            for _, r in ipairs(g.rows) do vendorNames[#vendorNames + 1] = r.name end
        end
    end
    table.sort(vendorNames)
    eq(table.concat(vendorNames, ","), "Refreshing Spring Water,Stormwind Seasoning Herbs", "the vendor items")
    has(view.groups[1].rows[1].place, "Sold by", "where to buy it")
    eq(card.list.bound, 1, "Lean Wolf Flank binds here")
    has(view.notes[1], "1 items drop only or bind to you", "counted")
    for _, g in ipairs(view.groups) do
        for _, r in ipairs(g.rows) do assert(r.name ~= "Lean Wolf Flank", "the bound item isn't listed") end
    end
end)

test("going back to a zone already shown: no list again", function()
    Go(6)
    eq(ZS.card, nil, "Westfall was shown")
end)

test("items you carry enough of are left out; some carried: missing", function()
    AetherGuideCharDB.zoneShopSeen = {}
    ZS.card = nil
    bags[723] = 8; bags[814] = 2
    Go(1)
    local view = ZS:Card()
    eq(#view.groups[1].rows, 1, "only the Flask of Oil left")
    eq(view.groups[1].rows[1].quantity, "Missing 3", "5 needed, 2 carried")
    eq(ZS.card.list.enough, 1, "the liver counted as enough")
    bags[723], bags[814] = nil, nil
end)

test("Glass tracker: a card between the objective and Up next, Dismiss and Full list, tracker still 340 wide", function()
    AetherGuideCharDB.zoneShopSeen = {}
    ZS.card = nil
    Go(1)
    local T = Layout()
    assert(T.shop, "the card is drawn")
    eq(T.shop.title, "Shopping for Westfall", "its heading")
    eq(#T.shop.rows, 2, "two rows")
    eq(T.shop.buttons[1].label, "Full list", "Full list")
    eq(T.shop.buttons[2].label, "Next town", "Next town (10.0)")
    eq(T.shop.buttons[3].label, "Dismiss", "Dismiss")
    eq(C.GLASS_TRACKER_W, 340, "the tracker's width")
    local labels = {}
    for _, b in ipairs(T.buttons) do labels[#labels + 1] = b.label end
    eq(table.concat(labels, "|"), "Back|Skip|Undo Skip|Next", "the footer is still there")
    -- Full list: the Guides page's Items to buy for this guide.
    local opened
    local open = C.OpenEmbedded
    C.OpenEmbedded = function(self, key) opened = key; return true end
    T.shop.buttons[1].button.run()
    C.OpenEmbedded = open
    eq(opened, "@guideshopping", "Items to buy")
    eq(C.guidePreview, "zoneshop_test", "for this guide")
    C:Hide()
    -- Dismiss: gone until /ag shoplist zone.
    T = Layout()
    T.shop.buttons[3].button.run()
    UI.runTimers(1)
    T = Layout()
    eq(T.shop, nil, "dismissed")
    eq(ZS:Card(), nil, "and stays so")
    E.slashCommands["shoplist"].fn("zone")
    UI.runTimers(1)
    assert(ZS:Card(), "/ag shoplist zone shows it again")
    assert(Layout().shop, "on the tracker again")
end)

test("in combat: not drawn and not made; after the fight it comes", function()
    AetherGuideCharDB.zoneShopSeen = {}
    ZS.card = nil
    fighting = true
    Go(9)
    eq(ZS.card, nil, "nothing made in combat")
    eq(Layout().shop, nil, "nothing on the tracker")
    fighting = false
    UI.fire("PLAYER_REGEN_ENABLED")
    Settle()
    assert(ZS.card and ZS.card.name == "Redridge Mountains", "made after the fight")
    assert(Layout().shop, "and drawn")
    fighting = true
    eq(ZS:Card(), nil, "a fight hides it")
    fighting = false
end)

test("a reload doesn't show it again; the saved list is bounded", function()
    -- A reload: the session's card is gone, the saved list stays.
    ZS.card = nil
    Go(10)
    eq(ZS.card, nil, "Redridge was shown before the reload")
    for i = 1, ZS.KEEP + 10 do ZS.Remember("x" .. i) end
    eq(#AetherGuideCharDB.zoneShopSeen, ZS.KEEP, "at most KEEP stays")
    local HB = E.HistoryBounds
    local found
    for _, rule in ipairs(HB.RULES) do if rule.path == "zoneShopSeen" then found = rule end end
    assert(found and found.cap == ZS.KEEP, "a history rule with the same cap")
end)

test("setting off: no list on entering a zone; on by default", function()
    local def
    for _, d in ipairs(E.settingDefs) do if d.key == "zoneShopList" then def = d end end
    assert(def and def.default == true and def.section == "display", "on by default, with the tracker settings")
    AetherGuideCharDB.zoneShopSeen = {}
    ZS.card = nil
    E:SetSetting("zoneShopList", false)
    Go(1)
    eq(ZS:Card(), nil, "no list")
    eq(Layout().shop, nil, "no card")
    E:SetSetting("zoneShopList", true)
end)

test("classic tracker: one line under the step", function()
    AetherGuideCharDB.zoneShopSeen = {}
    ZS.card = nil
    Go(1)
    local glass = C.GlassTrackerActive
    C.GlassTrackerActive = function() return false end
    local line = ZS:Line()
    C.GlassTrackerActive = glass
    has(line, "Shopping for Westfall: ", "the line")
    has(line, "Buy 8 Goretusk Liver (Auction House)", "how many and where")
    eq(ZS:Line(), nil, "not under the Glass tracker (the card is there)")
end)

test("more rows than the card holds: and N more; Auction House rows with the last price seen", function()
    local list = { vendor = {}, auction = {}, more = 2, bound = 0, enough = 0, waiting = {} }
    for k = 1, 8 do
        list.auction[k] = { item = k, name = "Item " .. k, kind = "auction", need = 2, have = 0, missing = 2, unknown = false,
            quests = { 1 }, price = k == 1 and 250 or nil }
    end
    local view = ZS.View(list, 6)
    eq(view.rows, 6, "six rows")
    eq(view.more, 4, "two left over here, two further on")
    has(view.groups[1].rows[1].place, "Last seen at", "the price you saw")
    eq(view.groups[1].rows[2].place, nil, "no price: nothing")
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
