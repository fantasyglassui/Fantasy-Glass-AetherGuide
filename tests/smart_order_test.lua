-- Closest task first: steps at the same place keep route order.
-- Run from the repo root: lua5.1 tests/smart_order_test.lua
local H = dofile("tests/harness.lua")()
local test, eq, Engine, at, player = H.test, H.eq, H.Engine, H.at, H.player
print("AetherGuide closest-task-first order tests")

-- The test map is 1000 yards across, so 0.1 on the x/y percent scale is 1 yard.
test("two quest givers standing together: after a pickup, the route's next one comes first", function()
    local g = H.newGuide({
        at("ACCEPT", { questId = 899, x = 52.0, y = 50.0 }),
        at("ACCEPT", { questId = 900, x = 50.0, y = 50.0 }),
        at("ACCEPT", { questId = 901, x = 50.5, y = 50.0 }), -- 5 yards from 900, a little closer to you
    })
    player.map, player.x, player.y = 1429, 0.52, 0.50 -- at the first giver
    Engine:SelectGuide(g.id, 1)
    Engine.holdFocus = nil -- as if you hadn't picked step 1 by hand
    H.onQuest[899] = true -- you take the first quest
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 2, "the route's next pickup, not the one a few yards closer")
    H.onQuest[900] = true
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 3, "then the other")
    H.onQuest[899], H.onQuest[900] = nil, nil
end)

test("a task that's really closer still comes first", function()
    local g = H.newGuide({
        at("ACCEPT", { questId = 910, x = 10.0, y = 50.0 }),
        at("ACCEPT", { questId = 911, x = 50.0, y = 50.0 }),
    })
    player.map, player.x, player.y = 1429, 0.50, 0.50 -- 400 yards from the first, at the second
    Engine:SelectGuide(g.id, 1)
    Engine.holdFocus = nil -- as if you hadn't picked step 1 by hand
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 2, "the close one")
    player.x, player.y = 0.5, 0.5
end)

H.done()
