-- Best kill spot (KillSpot.lua).
-- Run from the repo root: lua5.1 tests/kill_spot_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "MyPins.lua", "Guidance.lua", "KillSpot.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local KS = Engine.KillSpot
print("Best kill spot")

Engine.GuidanceData = { zoneLevels = {}, questMobs = { [7] = { 6, 9 } } }
Engine.ReferenceWorld.npcs = {
    [6] = { name = "Kobold Vermin", spawns = "1429,48,36;1429,48.5,36.5;1429,49,36;1429,20,80;1430,48,36" },
    [9] = { name = "Kobold Worker", spawns = "1429,48.2,36.2;1429,70,10" },
}

test("the densest group wins", function()
    -- 1000 yards a map: 0.06 = 60 yards.
    local s = KS.Densest({ { 0.1, 0.1 }, { 0.5, 0.5 }, { 0.52, 0.5 }, { 0.5, 0.53 }, { 0.9, 0.9 } }, 1000, 1000)
    assert(s, "spot")
    eq(s.count, 3, "three together")
    assert(math.abs(s.x - 0.5067) < 0.001, "middle x " .. s.x)
    eq(KS.Densest({ { 0.1, 0.1 }, { 0.5, 0.5 } }, 1000, 1000), nil, "two alone isn't a spot")
end)

test("a kill step gets its spot from the spawns on its map", function()
    local step = H.at("COMPLETE", { questId = 7 })
    local spot = KS:For(step)
    assert(spot, "spot")
    eq(spot.count, 4, "three vermin and a worker together; the other map doesn't count")
    eq(spot.map, 1429, "map")
    local found
    for _, l in ipairs(Engine:GetNoteLines(step, nil, 1)) do if l:find("Most of them") then found = l end end
    assert(found and found:find("4 close together"), "note line")
    eq(KS:For(H.at("COMPLETE", { questId = 8 })), nil, "no data, no spot")
    eq(KS:For(H.at("ACCEPT", { questId = 7 })), nil, "only quest work steps")
end)

test("/ag killspot points the arrow there", function()
    local g = H.newGuide({ H.at("COMPLETE", { questId = 7 }) })
    Engine:SelectGuide(g.id, 1)
    Engine.slashCommands.killspot.fn("")
    assert(Engine.MyPins.target, "pin set")
end)

H.done()
