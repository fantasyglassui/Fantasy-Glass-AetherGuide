-- 10.0 Shopping and items (10-301 to 10-308), with the whole add-on:
--   301 which vendor sells which item (AetherGuide_VendorItems, loaded on
--       demand): searches for "arrows", a reagent or an item name find the
--       vendors; /ag find and the buy lists name the nearest one;
--   302 the bank counts in buy lists and the bag warning;
--   303 "Next town" on the zone shopping card;
--   304 a vendor row sets a waypoint (out of combat);
--   305 vendor rows by town, "on the way" first;
--   306 the zone list on arrival (ZONE_CHANGED_NEW_AREA), once per stay;
--   307 stack sizes the game told are kept, so the bag warning stops
--       saying "about";
--   (308 is in tests/shopping_test.lua.)
-- Run from the repo root: lua5.1 tests/shop10_test.lua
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
print("AetherGuide 10.0: shopping and items")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
UI.runTimers(4)
local VI, BL, ZS, ZB, SP, C = E.VendorItems, E.BuyList, E.ZoneShop, E.ZoneBags, E.ServicePins, E.ConceptA

local chat = {}
local out = E.Out
E.Out = function(text) chat[#chat + 1] = tostring(text); return out(text) end
local print0 = E.Print
E.Print = function(self, text) chat[#chat + 1] = tostring(text); return print0(self, text) end
local function Said(part)
    for _, l in ipairs(chat) do if l:find(part, 1, true) then return l end end
end
local fighting = false
InCombatLockdown = function() return fighting end
-- You stand in Elwynn Forest by the bowyer in Eastvale (83, 66).
E.ReferenceWorld.PlayerPoint = function() return 1429, 0.833, 0.664 end

---------------------------------------------------------------------------
-- 10-301
---------------------------------------------------------------------------
test("10-301 the vendor data loads only when it's needed", function()
    eq(E.VendorItemsData, nil, "not run at login")
    eq(VI.data, nil, "not parsed at login")
end)

test("10-301 the data's text: shared vendor lists, tags, base 36", function()
    local d = VI.Parse("1\ta\tRough Arrow\t=1\n2\t\tLinen Bag\t3,z\n", "a,b\n")
    eq(d.name[1], "Rough Arrow"); eq(d.tag[1], "a", "arrows")
    eq(VI.SellerList(d, 1)[1], 10, "a shared list: npc a = 10"); eq(VI.SellerList(d, 1)[2], 11)
    eq(VI.SellerList(d, 2)[2], 35, "z = 35")
    eq(VI.SellerList(d, 3), nil, "an item no vendor sells")
    local items, n = VI.Find(d, { "arrows" })
    eq(n, 1); eq(items[1], 1)
    items = VI.Find(d, { "linen", "bags" })
    eq(items[1], 2, "plural words find the name")
end)

test("10-301 the real data: arrows, a reagent, an item's name", function()
    local d = VI:Data(true)
    assert(d, "loaded for a search")
    assert(#d.order > 1000, "the vendor items")
    local items = VI.Find(d, { "arrows" })
    local names = {}
    for _, i in ipairs(items) do names[d.name[i]] = true end
    assert(names["Rough Arrow"] and names["Sharp Arrow"], "arrows by kind and name")
    items = VI.Find(d, { "simple", "wood" })
    eq(#items, 1); eq(d.name[items[1]], "Simple Wood", "a reagent by name")
    local _, n = VI.Find(d, { "reagents" })
    assert(n >= 10, "reagents by kind")
    eq(E.VendorItemsData.items, nil, "the text is let go once read")
end)

test("10-301 a map search for arrows marks the vendors that sell them", function()
    E:SetSetting("servicePins", "search")
    local n = SP:FromSearch("arrows")
    assert(n >= 4, "Elwynn's arrow sellers: " .. n)
    local list = SP:List(1429)
    local names = {}
    for _, s in ipairs(list) do names[s[2]] = true end
    assert(names["Rallic Finn"] and names["Brog Hamfist"], "the bowyer and a general goods vendor")
    for _, s in ipairs(list) do eq(s[3], "vendor", "only vendors") end
    SP:Clear(true)
    E:SetSetting("servicePins", "off")
end)

test("10-301 /ag find names the nearest vendor that sells it", function()
    chat = {}
    SlashCmdList["AETHERGUIDE"]("find rough arrow")
    local line = Said("Rough Arrow: Sold by")
    assert(line, table.concat(chat, "\n"))
    assert(line:find("Rallic Finn", 1, true) or line:find("Drake Lindgren", 1, true), "the nearest, in Eastvale: " .. line)
end)

test("10-301 buy lists name the nearest vendor, with its spot", function()
    local spot = BL.VendorSpot(2512)
    assert(spot, "a vendor for Rough Arrow")
    eq(spot.map, 1429, "on your map")
    assert(spot.name == "Rallic Finn" or spot.name == "Drake Lindgren", spot.name)
    has(BL.VendorText(2512), "Sold by " .. spot.name)
    eq(BL.VendorSells(4470), true, "Simple Wood: a vendor sells it")
end)

---------------------------------------------------------------------------
-- 10-302
---------------------------------------------------------------------------
local function Look(bags, bank)
    return {
        facts = function(q) return ({ [1] = { i = { 50 }, ic = { [50] = 5 } }, [2] = { i = { 51 }, ic = { [51] = 4 } } })[q] end,
        item = function(i) return { "Item " .. i, {}, {}, { 99 } } end,
        itemName = function(i) return "Item " .. i end,
        bind = function() return 0, true end, count = function(i) return bags[i] or 0 end,
        bank = function(i) return bank[i] or 0 end,
        log = function() return {} end,
    }
end

test("10-302 the bank counts: have, in the bank, missing, get from the bank", function()
    local list = BL.FromQuests({ { q = 1, step = 1 }, { q = 2, step = 2 } }, Look({ [50] = 1, [51] = 1 }, { [50] = 2, [51] = 5 }))
    eq(#list.vendor, 2, "both listed")
    local a, b = list.vendor[1], list.vendor[2]
    eq(a.missing, 2, "5 - 1 carried - 2 banked"); eq(a.fromBank, 2)
    eq(BL.HaveText(a), "Have 3 (2 in the bank)")
    eq(BL.QuantityText(a), "Missing 2")
    eq(b.missing, 0, "the bank has the rest"); eq(b.fromBank, 3)
    eq(BL.QuantityText(b), "Get 3 from the bank")
    eq(BL.Short(b), "Get 3 Item 51 from the bank")
    eq(list.enough, 0, "not counted as enough: it's in the bank")
end)

test("10-302 the bank as it was when last opened, per character", function()
    local key = E.Packs.CharacterKey()
    AetherGuideDB.profChars = { [key] = { bank = { [2512] = 200 } }, ["Other - Realm"] = { bank = { [2512] = 5 } } }
    eq(BL.BankCount(2512), 200, "this character's bank")
    eq(BL.BankCount(4470), 0)
end)

test("10-302 the bag warning counts the bank", function()
    local look = {
        facts = function() return { i = { 60 }, ic = { [60] = 10 } } end,
        done = function() return false end, log = function() return {} end,
        count = function() return 2 end, bank = function() return 3 end,
        stack = function() return 1 end, name = function() return "Bone Chip" end,
    }
    local need = ZB.Need({ 1 }, look)
    eq(need.items[1].missing, 5, "10 - 2 carried - 3 banked")
    eq(need.slots, 8, "the banked ones still need room")
    local _, tip = ZB.Text("Westfall", need, 2, 0)
    has(tip[1], "Have 5 (3 in the bank)")
end)

---------------------------------------------------------------------------
-- A guide for the zone card: Westfall, then Redridge (as tests/zone_shop_test.lua)
---------------------------------------------------------------------------
local NAMES = { [1436] = "Westfall", [1433] = "Redridge Mountains", [1429] = "Elwynn Forest" }
C_Map.GetMapInfo = function(id) return { mapID = id, name = NAMES[id] or "Elwynn Forest", mapType = 3, parentMapID = 1415 } end
local BIND = { [723] = 0, [814] = 0, [1015] = 1, [159] = 0, [2665] = 0 }
C_Item.GetItemInfo = function(id)
    if BIND[id] == nil then return nil end
    return "Item " .. id, nil, 1, 10, 0, "Trade Goods", "Meat", 20, "", nil, 10, 7, 8, BIND[id]
end
C_Item.GetItemCount = function() return 0 end
local function S(action, q, map) return { action = action, questId = q, zoneMapId = map, x = 50, y = 50 } end
E:RegisterGuide({
    id = "shop10_test", title = "Shop 10 test (12-20)", faction = "Alliance", minLevel = 12, maxLevel = 20,
    steps = {
        S("ACCEPT", 22, 1436), S("ACCEPT", 103, 1436), S("COMPLETE", 22, 1436), S("TURNIN", 22, 1436),
        S("COMPLETE", 103, 1436), S("TURNIN", 103, 1436), { action = "GRIND", zoneMapId = 1436, x = 40, y = 40, note = "Grind." },
        S("ACCEPT", 16, 1433), S("ACCEPT", 90, 1433), S("TURNIN", 16, 1433), S("TURNIN", 90, 1433),
        { action = "GRIND", zoneMapId = 1433, x = 40, y = 40, note = "Grind." },
    },
})
local function Settle()
    for _ = 1, 4 do
        UI.runTimers(1)
        for _ = 1, 100 do E:RunJobsOnce(0.016) end
    end
end
local function Go(i) E:SelectGuide("shop10_test", i); Settle() end

---------------------------------------------------------------------------
-- 10-306
---------------------------------------------------------------------------
test("10-306 arriving in the zone of a stay ahead shows its list, once", function()
    E.QuestMastery.Data(true)
    AetherGuideCharDB.zoneShopSeen = {}
    Go(1)
    ZS.card = nil
    AetherGuideCharDB.zoneShopSeen = {}
    -- Still on Westfall's steps, but you walk into Redridge.
    eq(ZS.StayAhead(ZS.Runs(E:GetGuide("shop10_test").steps, function(s) return s.zoneMapId end), 3, 1433).first, 8, "the stay ahead there")
    C_Map.GetBestMapForUnit = function() return 1433 end
    UI.fire("ZONE_CHANGED_NEW_AREA")
    Settle()
    assert(ZS.card, "a list on arrival")
    eq(ZS.card.name, "Redridge Mountains", "the zone you walked into")
    local card = ZS.card
    ZS.card = nil
    UI.fire("ZONE_CHANGED_NEW_AREA")
    eq(ZS.card, nil, "not again for the same stay")
    ZS.card = card
    C_Map.GetBestMapForUnit = function() return 1429 end
    UI.fire("ZONE_CHANGED_NEW_AREA")
    eq(ZS.card, card, "a zone the guide doesn't stay in: nothing changes")
end)

---------------------------------------------------------------------------
-- 10-305
---------------------------------------------------------------------------
test("10-305 on the way: the route ahead passes within 150 yards", function()
    local yards = function() return 1000, 1000 end
    local route = { { map = 1, x = 10, y = 10 }, { map = 1, x = 50, y = 10 } }
    eq(BL.OnTheWay({ map = 1, x = 30, y = 20 }, route, yards), true, "100 yards off the leg")
    eq(BL.OnTheWay({ map = 1, x = 30, y = 30 }, route, yards), false, "200 yards off")
    eq(BL.OnTheWay({ map = 2, x = 30, y = 10 }, route, yards), false, "another map")
    eq(BL.OnTheWay({ map = 1, x = 51, y = 11 }, { { map = 1, x = 50, y = 10 } }, yards), true, "a lone point")
end)

test("10-305 vendor rows by town, the towns on the way first", function()
    local function R(name, town, onWay, npc)
        return { name = name, item = npc, kind = "vendor", need = 1, have = 0, missing = 1, bank = 0,
            town = town, onWay = onWay, spot = { npc = npc, name = "Vendor " .. npc, map = 1429, x = 1, y = 1 } }
    end
    local list = { vendor = { R("A", "Goldshire", false, 1), R("B", "Eastvale", true, 2), R("C", "Goldshire", false, 3) },
        auction = {}, more = 0, bound = 0 }
    local view = ZS.View(list, 6)
    eq(#view.groups, 2, "two towns")
    eq(view.groups[1].label, "Eastvale, on the way", "on the way first")
    eq(view.groups[2].label, "Goldshire")
    eq(#view.groups[2].rows, 2, "both Goldshire rows")
    eq(view.groups[2].rows[1].place, "Sold by Vendor 1")
    eq(view.groups[2].rows[1].spot.npc, 1, "the row keeps its vendor's spot")
end)

---------------------------------------------------------------------------
-- 10-304
---------------------------------------------------------------------------
test("10-304 a vendor row sets a waypoint there, not in combat", function()
    local set
    local real = E.SetWaypoint
    E.SetWaypoint = function(_, step, force) set = { step = step, force = force } end
    local spot = { npc = 1198, name = "Rallic Finn", map = 1429, x = 83.28, y = 66.09 }
    fighting = true
    eq(BL.GoTo(spot), false, "not in a fight")
    eq(set, nil)
    fighting = false
    eq(BL.GoTo(spot), true)
    eq(set.step.zoneMapId, 1429); eq(set.step.x, 83.28); eq(set.step.note, "Rallic Finn"); eq(set.force, true)
    -- Items to buy: the row's click.
    set = nil
    local row = C.BuyRow({ name = "Rough Arrow", item = 2512, quests = { 1 }, need = 200, have = 0, missing = 200, bank = 0,
        kind = "vendor", source = "Sold by Rallic Finn", spot = spot, town = "Eastvale", onWay = true })
    assert(row.run, "a click")
    has(row.subtitle, "Eastvale: Sold by Rallic Finn, on the way")
    row.run()
    eq(set.step.note, "Rallic Finn", "the waypoint from Items to buy")
    E.SetWaypoint = real
end)

test("10-304 the Glass card: the vendor is a button that sets the waypoint", function()
    AetherGuideCharDB.zoneShopSeen = {}
    ZS.card = nil
    Go(8)
    assert(ZS.card, "the Redridge list")
    -- A vendor with a spot for one of the rows.
    local row = ZS.card.list.vendor[1]
    row.spot = { npc = 1, name = "Some Vendor", map = 1433, x = 20, y = 30 }
    row.town = "Lakeshire"
    C:ReflowTracker(); UI.runTimers(1)
    local T = C.glassTrackerLayout
    assert(T.shop and T.shop.vendorButtons and T.shop.vendorButtons[1], "a vendor button")
    local set
    local real = E.SetWaypoint
    E.SetWaypoint = function(_, step) set = step end
    T.shop.vendorButtons[1].run()
    eq(set and set.note, "Some Vendor")
    E.SetWaypoint = real
end)

---------------------------------------------------------------------------
-- 10-303
---------------------------------------------------------------------------
test("10-303 Next town: the card goes, and comes back at the next town with a vendor", function()
    assert(ZS.card, "a card")
    local inTown = true
    local real = ZS.InTownWithVendor
    ZS.InTownWithVendor = function() return inTown end
    ZS:RemindLater()
    eq(ZS:Card(), nil, "hidden")
    has(Said("next town") or "", "next town with a vendor")
    ZS:TownCheck()
    eq(ZS:Card(), nil, "pressed in a town: not this one")
    inTown = false
    ZS:TownCheck()
    eq(ZS:Card(), nil, "on the road")
    inTown = true
    fighting = true
    ZS:TownCheck()
    eq(ZS.card.remind, true, "not in a fight")
    fighting = false
    ZS:TownCheck()
    assert(ZS:Card(), "back in the next town")
    eq(ZS.card.remind, nil)
    ZS:Dismiss()
    ZS.InTownWithVendor = real
end)

---------------------------------------------------------------------------
-- 10-307
---------------------------------------------------------------------------
test("10-307 a stack size the game told is kept, so the warning needn't say about", function()
    AetherGuideDB.itemStacks = nil
    BIND[7777] = 0
    eq(ZB.Stack(7777), 20, "the game says 20")
    eq(AetherGuideDB.itemStacks[7777], 20, "kept")
    BIND[7777] = nil
    eq(ZB.Stack(7777), 20, "the game hasn't loaded it: the kept size")
    local t = {}
    for i = 1, ZB.STACK_KEEP + 5 do ZB.KeepStack(t, i, 10) end
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    eq(n, ZB.STACK_KEEP, "bounded")
    eq(t[1], nil, "the smallest ids go first")
end)

test("no errors", function()
    eq(#UI.errors, 0, table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
