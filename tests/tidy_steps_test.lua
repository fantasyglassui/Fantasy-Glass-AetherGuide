-- Guides tidy their steps as they register, so a bad step can't trip the tracker.
-- Run from the repo root: lua5.1 tests/tidy_steps_test.lua
local H = dofile("tests/harness.lua")({})
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide: tidying guide steps")

test("bad steps are dropped or fixed, good ones kept as they are", function()
    local g = { id = "tidy_test", title = "Tidy", steps = {
        { action = "accept", questId = "783", zoneMapId = "1429", x = "48.9", y = 41.6 },
        "not a step",
        { action = "COMPLETE", questId = 7, zoneMapId = 1429, x = 250, y = 40 },
        { action = "TURNIN", questId = 7, zoneMapId = 1429, x = 48.2, y = 42 },
    } }
    assert(Engine:RegisterGuide(g))
    eq(#g.steps, 3, "the string is gone")
    local a = g.steps[1]
    eq(a.action, "ACCEPT", "upper case"); eq(a.questId, 783, "number"); eq(a.x, 48.9, "x number")
    eq(g.steps[2].x, nil, "off-map x dropped")
    eq(g.steps[2].gameWaypoint, true, "follows the game's marker")
    eq(g.steps[3].x, 48.2, "good step kept")
    assert(g.repaired and g.repaired >= 5, "counted: " .. tostring(g.repaired))
end)

test("a clean guide isn't marked repaired", function()
    local g = { id = "tidy_clean", title = "Clean", steps = { { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 1, y = 2 } } }
    Engine:RegisterGuide(g)
    eq(g.repaired, nil, "nothing changed")
end)

H.done()
