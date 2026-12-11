-- 6.0 final #21: the dungeon floor route check (DungeonAtlas.CheckFloors) and /ag datacheck.
-- tools/pack_data_check.lua runs the same check on the content packs.
-- Run from the repo root: lua5.1 tests/floor_data_check_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DungeonData.lua", "DungeonAtlas.lua", "DungeonLoot.lua", "ProfessionData.lua", "EngineeringAudit.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local DA, DL, PD = Engine.DungeonAtlas, Engine.DungeonLoot, Engine.ProfData
print("AetherGuide data check: dungeon floor routes")

local function has(list, text)
    for _, line in ipairs(list) do if line:find(text, 1, true) then return line end end
    return nil
end

local function Guide()
    return { id = "wt", kind = "walkthrough", dungeon = "Test Keep", instanceId = 900, mapIds = { 310, 311 },
        entrance = { zoneMapId = 1421, x = 44, y = 67 },
        bosses = { { name = "Rethilgore", npcId = 1 }, { name = "Arugal", npcId = 2 } },
        steps = {
            { action = "TRAVEL", zoneMapId = 1421, x = 44, y = 67, dungeon = "Test Keep" },
            { action = "BOSS", bossIndex = 1, zoneMapId = 310, x = 66.4, y = 72.2, dungeon = "Test Keep" },
            { action = "TRAVEL", zoneMapId = 311, x = 50, y = 50, dungeon = "Test Keep" },
        } }
end
local function Floors()
    return { [900] = { { name = "Test Keep", approximate = false, floors = {
        { id = 310, name = "Courtyard", paths = { { "main", 696, 600, 680, 595, 669, 567 } },
          stops = { { "Rethilgore", "boss", 664, 722 } } },
        { id = 311, name = "Hall", paths = { { "side", 10, 10, 20, 20 } }, stops = { { "Arugal", "boss", 500, 500 } } },
    } } } }
end

test("good floor data has no problems", function()
    local r = DA.CheckFloors(Floors(), { [900] = Guide() })
    eq(#r.problems, 0, "problems: " .. table.concat(r.problems, "; "))
    eq(#r.missing, 0, "missing: " .. table.concat(r.missing, "; "))
    eq(r.points, 5, "points counted")
    eq(r.stops, 2, "stops counted")
end)

test("a path point or stop off its floor, or a broken path, is a problem", function()
    local f = Floors()
    f[900][1].floors[1].paths[1][3] = 1200
    f[900][1].floors[2].paths[1] = { "main", 10, 10, 20 }
    f[900][1].floors[2].paths[2] = { "detour", 1, 1, 2, 2 }
    f[900][1].floors[2].stops[1][3] = -5
    local r = DA.CheckFloors(f, { [900] = Guide() })
    assert(has(r.problems, "path 1 has 1 points off the floor"), table.concat(r.problems, "; "))
    assert(has(r.problems, "not pairs of at least two points"), "odd path")
    assert(has(r.problems, "is detour, not main or side"), "kind")
    assert(has(r.problems, "stop 1 (Arugal) is off the floor"), "stop")
end)

test("a walkthrough step placed on a map that isn't one of the dungeon's floors is a problem", function()
    local g = Guide()
    g.steps[3].zoneMapId = 999
    local r = DA.CheckFloors(Floors(), { [900] = g })
    assert(has(r.problems, "TRAVEL is placed on map 999"), table.concat(r.problems, "; "))
    g = Guide()
    g.steps[2].x = 120
    r = DA.CheckFloors(Floors(), { [900] = g })
    assert(has(r.problems, "step 2: its spot is off the floor"), table.concat(r.problems, "; "))
end)

test("what's missing is listed: dungeons, boss spots, paths, unchecked and stand-in floors, approximate routes", function()
    local f = Floors()
    f[900][1].floors[2].stops = {}
    f[900][1].floors[2].paths = {}
    f[900][1].floors[3] = { id = 312, name = "Den", paths = { { "main", 1, 1, 2, 2 } }, stops = {} }
    f[900][1].floors[4] = { id = 1002295, name = "Stand-in", paths = { { "main", 1, 1, 2, 2 } }, stops = {} }
    f[901] = { { name = "Rough", approximate = true, floors = { { id = 1029591, name = "Rough", paths = { { "main", 1, 1, 2, 2 } }, stops = {} } } } }
    local other = { id = "wt2", kind = "walkthrough", dungeon = "No Map", instanceId = 902, mapIds = { 5 }, bosses = {}, steps = {} }
    local r = DA.CheckFloors(f, { [900] = Guide(), [902] = other })
    eq(#r.problems, 0, "no problems: " .. table.concat(r.problems, "; "))
    assert(has(r.missing, "Arugal has no spot on any floor"), table.concat(r.missing, "; "))
    assert(has(r.missing, "Hall: no drawn path"), "no path")
    assert(has(r.missing, "map 312 isn't among the dungeon's maps"), "unchecked map")
    assert(has(r.missing, "stand-in floor 1002295"), "stand-in")
    assert(has(r.missing, "Rough: approximate route"), "approximate")
    assert(has(r.missing, "No Map (902): no floor routes"), "no routes")
    eq(has(r.missing, "1029591"), nil, "an approximate route's stand-in floor isn't listed twice")
end)

test("/ag datacheck runs the checks on what's loaded", function()
    local A = Engine.EngineeringAudit
    local out = A:DataChecks()
    assert(#out >= 1, "checks run")
    local said = {}
    local oldPrint = print
    print = function(t) said[#said + 1] = tostring(t) end
    local ok, err = pcall(Engine.slashCommands.datacheck.fn, "floors")
    print = oldPrint
    assert(ok, err)
    assert(said[1] and said[1]:find("AetherGuide floors:", 1, true), tostring(said[1]))
end)

H.done()
