-- Travel hints with the reference data on (the default): when running straight
-- there is quickest, or the terrain data can't help, there's no hint, so the
-- arrow stays. Only hardcore travel may hide the arrow.
-- Run from the repo root: lua5.1 tests/travel_hint_test.lua
local H = dofile("tests/harness.lua")()
local test, eq, Engine = H.test, H.eq, H.Engine
print("Travel hint tests")

local realRW = Engine.ReferenceWorld
Engine.ReferenceWorld = {
    Enabled = function() return true end,
    PlayerPoint = function() return 1429, 0.5, 0.5 end,
    Zone = function() return nil end,
    TransportContext = function(_, ctx) return ctx end,
}
-- TerrainNavigation reads ReferenceWorld when it loads.
dofile("TerrainNavigation.lua")
C_Map = C_Map or {}
C_Map.GetWorldPosFromMapPos = function(map, v) return 0, { x = (v.x or 0) * 1000 + map, y = (v.y or 0) * 1000 } end
C_Map.GetBestMapForUnit = function() return 1429 end
C_Map.GetPlayerMapPosition = function() return { x = 0.5, y = 0.5 } end

test("a step in the next zone over, with nothing faster than running: no hint, no hidden arrow", function()
    Engine:ResetTravelHint()
    local hint = Engine:GetTravelHint({ action = "TRAVEL", zoneMapId = 1431, x = 50, y = 50 })
    eq(hint == nil or not hint.blocked, true, "arrow not hidden")
    eq(hint and hint.kind or "none", "none", "no reference-unavailable line")
end)

test("terrain data that can't place the step gives no hint", function()
    eq(Engine.TerrainNavigation:Hint(1429, 0.5, 0.5, 0.6, 0.6), nil, "no zone data")
end)

Engine.ReferenceWorld = realRW
H.done()
