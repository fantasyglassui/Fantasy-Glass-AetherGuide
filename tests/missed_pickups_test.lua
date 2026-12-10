-- Missed pickup alert (MissedPickups.lua).
-- Run from the repo root: lua5.1 tests/missed_pickups_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "MissedPickups.lua" })
local test, eq, fire, Engine, at = H.test, H.eq, H.fire, H.Engine, H.at
local MP = Engine.MissedPickups
print("Missed pickup alert")

local titles = { [1] = "Wanted: Hogger", [2] = "Kobolds", [3] = "Mage Thing", [5] = "Elsewhere" }
C_QuestLog.GetTitleForQuestID = function(q) return titles[q] end
local maps = { [1429] = { mapType = 3 }, [1453] = { mapType = 3 }, [9999] = { mapType = 5, parentMapID = 1429 } }
C_Map.GetMapInfo = function(id) return maps[id] end
local printed = {}
local realPrint = print
print = function(s) printed[#printed + 1] = tostring(s) end

local g = H.newGuide({
    at("ACCEPT", { questId = 1 }),
    at("ACCEPT", { questId = 2 }),
    at("ACCEPT", { questId = 3, class = "MAGE" }),
    at("ACCEPT", { questId = 4 }),
    at("ACCEPT", { questId = 5, zoneMapId = 1453 }),
    at("TRAVEL", { zoneMapId = 1453 }),
    at("TURNIN", { questId = 1, zoneMapId = 1453 }),
    at("COMPLETE", { questId = 2, zoneMapId = 1453 }),
    at("TURNIN", { questId = 3, zoneMapId = 1453 }),
    at("TURNIN", { questId = 5, zoneMapId = 1453 }),
})
Engine:SelectGuide(g.id, 6)

test("zones: a sub-map belongs to its zone", function()
    eq(MP.ZoneOf(9999), 1429, "up to the zone")
    eq(MP.ZoneOf(1429), 1429, "a zone")
end)

test("pickups in the zone the route needs later", function()
    local list = MP.Find(g, 6, 1429)
    eq(#list, 2, "two")
    eq(list[1], 1, "Hogger"); eq(list[2], 2, "Kobolds")
    H.onQuest[2] = true
    eq(#MP.Find(g, 6, 1429), 1, "taken: not missed")
    H.onQuest[2] = nil
end)

test("one line before you fly, once per quest", function()
    printed = {}
    fire("TAXIMAP_OPENED")
    local line = printed[#printed] or ""
    assert(line:find("before you fly: you never picked up Wanted: Hogger, Kobolds here"), line)
    local n = #printed
    fire("TAXIMAP_OPENED")
    eq(#printed, n, "not again")
end)

test("leaving the zone, and the setting", function()
    MP.told = {}
    printed = {}
    H.player.map = 1453
    fire("ZONE_CHANGED_NEW_AREA")
    local line = printed[#printed] or ""
    assert(line:find("you left without picking up Wanted: Hogger, Kobolds"), line)
    MP.told = {}
    Engine:SetSetting("missedPickups", false)
    eq(MP:Check(1429, "fly"), nil, "off")
    Engine:SetSetting("missedPickups", true)
end)

print = realPrint
H.done()
