-- Water tips (Water.lua, 4.5). Run from the repo root: lua5.1 tests/water_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceManifest.lua", "ReferenceWorld.lua", "Helpers.lua", "TerrainNavigation.lua", "Water.lua" })
local test, eq, Engine, player, fire = H.test, H.eq, H.Engine, H.player, H.fire
local W = Engine.Water
print("Water tips")

-- A 4x4 test map: one region per cell; the middle column (x 0.5-0.75) is a lake.
local FULL, ALL_WAYS = "P//", "FVV"
local function cell(wet) return FULL .. ALL_WAYS .. (wet and "1" or "0") .. "A" .. ("A"):rep(16) end
local cells = {}
for j = 0, 3 do for i = 0, 3 do cells[#cells + 1] = cell(i == 2) end end
Engine.ReferenceWorld:RegisterTerrain(1429, 4, { 0, 0, 1000, 1000 }, table.concat(cells))
local z = Engine.ReferenceWorld:Zone(1429)

test("water and dry ground from the terrain data", function()
    eq(W.InWater(z, 0.6, 0.5), true, "the lake")
    eq(W.InWater(z, 0.2, 0.5), false, "dry")
    eq(W.InWater(z, 2, 0.5), nil, "off the map")
end)

test("a straight line across the lake crosses water", function()
    eq(W.Crosses(z, 0.1, 0.5, 0.9, 0.5), true, "across")
    eq(W.Crosses(z, 0.1, 0.1, 0.4, 0.9), false, "along the shore")
end)

test("the breath bar teaches how long your breath lasts", function()
    eq(W.BreathSeconds(), nil, "not yet")
    fire("MIRROR_TIMER_START", "EXHAUSTION", 60000, 60000, -1, false, "Fatigue")
    eq(W.BreathSeconds(), nil, "not breath")
    fire("MIRROR_TIMER_START", "BREATH", 180000, 180000, -1, false, "Breath")
    eq(W.BreathSeconds(), 180, "three minutes")
    assert(Engine.Helpers:BreathLine({ underwater = true }):find("180 seconds", 1, true), "underwater steps use it too")
end)

local clock = 100
GetTime = function() return clock end

test("a step in the lake gets a line with your breath and your elixir", function()
    H.items[5996] = 1
    local line = W:Line(H.at("COMPLETE", { x = 60, y = 50 }))
    assert(line and line:find("in water", 1, true), tostring(line))
    assert(line:find("180 seconds", 1, true), line)
    assert(line:find("Elixir of Water Breathing", 1, true), line)
    eq(W:Line(H.at("COMPLETE", { x = 20, y = 50 })), nil, "dry step")
end)

test("crossing the lake with water walking says so", function()
    player.map, player.x, player.y = 1429, 0.1, 0.5
    eq(W:Line(H.at("COMPLETE", { x = 90, y = 50 })), nil, "no way to walk on water")
    IsSpellKnown = function(id) return id == 546 end
    local line = W:Line(H.at("COMPLETE", { x = 90, y = 51 }))
    assert(line and line:find("Water Walking", 1, true), tostring(line))
end)

test("the setting turns it off", function()
    Engine:SetSetting("waterTips", false)
    eq(W:Line(H.at("COMPLETE", { x = 60, y = 52 })), nil, "off")
end)

test("swimming is offered only when the way round is much longer", function()
    eq(W.SwimWorthIt(900, 300, true), true, "three times as long")
    eq(W.SwimWorthIt(400, 300, true), false, "not much longer")
    eq(W.SwimWorthIt(900, 300, false), false, "no water in the way")
    eq(W.SwimWorthIt(nil, 300, true), false, "no path yet")
end)

test("the yards left along the arrow's path", function()
    local N = Engine.TerrainNavigation
    -- A made-up path from (0.125,0.625) up and round the lake: cells (0,2) -> (0,0) -> (3,0) -> (3,2).
    local function id(i, j) return 4 * (j * 4 + i) + 1 end
    local result = { map = 1429, path = { ids = { id(0, 2), id(0, 1), id(0, 0), id(1, 0), id(2, 0), id(3, 0), id(3, 1), id(3, 2) } } }
    local left = W.PathYardsLeft(N, z, result, 0.125, 0.625, 0.875, 0.625)
    eq(math.floor(left + 0.5), 1989, "up, across and down, from where you stand")
    eq(W.PathYardsLeft(N, z, result, 0.6, 0.9, 0.875, 0.625), nil, "you're off the path")
end)

test("the line under the step", function()
    local N = Engine.TerrainNavigation
    Engine:SetSetting("swimShortcut", true)
    local function id(i, j) return 4 * (j * 4 + i) + 1 end
    N.result = { map = 1429, path = { ids = { id(0, 2), id(0, 1), id(0, 0), id(1, 0), id(2, 0), id(3, 0), id(3, 1), id(3, 2) } } }
    player.map, player.x, player.y = 1429, 0.125, 0.625
    clock = clock + 5
    local line = W:SwimLine(H.at("COMPLETE", { x = 87.5, y = 62.5 }))
    assert(line and line:find("about 750 yards against 1989", 1, true), tostring(line))
    Engine:SetSetting("swimShortcut", false)
    eq(W:SwimLine(H.at("COMPLETE", { x = 87.5, y = 62.6 })), nil, "off")
end)

H.done()
