-- The shared navigation scheduler, and running lighter while flying.
-- Run from the repo root: lua5.1 tests/navigation_tasks_test.lua
local H = dofile("tests/harness.lua")()
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide navigation tasks")

test("a fast task runs at its own pace on the ground", function()
    local n = 0
    Engine:RegisterNavigationTask("t_ground", 0.1, nil, function() n = n + 1 end)
    UnitOnTaxi = function() return false end
    for _ = 1, 10 do Engine:RunNavigationTasks(0.1) end
    eq(n, 10, "ten runs in a second")
end)

test("on a flight it runs about once a second", function()
    local n = 0
    Engine:RegisterNavigationTask("t_air", 0.1, nil, function() n = n + 1 end)
    UnitOnTaxi = function() return true end
    for _ = 1, 20 do Engine:RunNavigationTasks(0.1) end
    assert(n >= 1 and n <= 2, "once or twice in two seconds, got " .. n)
    UnitOnTaxi = nil
end)

H.done()
