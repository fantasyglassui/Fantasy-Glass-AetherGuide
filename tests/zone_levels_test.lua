-- Zone levels on the world map (ZoneLevels.lua).
-- Run from the repo root: lua5.1 tests/zone_levels_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "ZoneLevels.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local ZL = Engine.ZoneLevels
print("Zone levels on the world map")

Engine.GuidanceData = { zoneLevels = { [1429] = { 4, 10, 44 }, [1436] = { 9, 18, 33 } } }
C_Map.GetMapInfo = function(id) return id == 13 and { mapType = 2 } or { mapType = 3 } end
C_Map.GetMapChildrenInfo = function() return { { mapID = 1429, name = "Elwynn Forest" }, { mapID = 1436, name = "Westfall" }, { mapID = 1453, name = "Stormwind" } } end
C_Map.GetMapRectOnMap = function(id) if id == 1429 then return 0.4, 0.6, 0.7, 0.8 end return 0.2, 0.3, 0.8, 0.9 end

test("colours for your level", function()
    eq(select(2, ZL.Color(20, 30, 10)), 0.25, "red: too high")
    eq(select(2, ZL.Color(11, 18, 10)), 0.55, "orange: a stretch")
    eq(select(2, ZL.Color(4, 10, 10)), 0.85, "yellow: right")
    eq(select(1, ZL.Color(1, 8, 10)), 0.3, "green: easy")
    eq(select(1, ZL.Color(1, 5, 10)), 0.6, "grey: too low")
end)

test("a continent shows each zone's range in its middle; cities without data are left out", function()
    local marks = ZL:Marks(13)
    eq(#marks, 2, "two zones")
    eq(marks[1].text, "4-10", "Elwynn")
    eq(marks[1].x, 0.5, "middle x"); eq(marks[1].y, 0.75, "middle y")
end)

test("a zone map shows its range at the top, and the setting turns it off", function()
    eq(ZL:Marks(1436)[1].text, "Levels 9-18", "zone")
    Engine:SetSetting("zoneLevels", false)
    eq(ZL:Marks(1436), nil, "off")
    Engine:SetSetting("zoneLevels", true)
end)

H.done()
