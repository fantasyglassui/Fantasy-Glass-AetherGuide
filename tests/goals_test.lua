-- 5.0 #113 (Goals.lua): several goals at once.
-- Run from the repo root: lua5.1 tests/goals_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("Goals.lua"))("AetherGuide", {})
local G = Engine.Goals
print("AetherGuide goals")

test("goals are read from what you type", function()
    eq(G.Parse("level 40").target, 40, "level")
    local s = G.Parse("skill first aid 150")
    eq(s.what, "First Aid", "profession name"); eq(s.target, 150, "skill")
    eq(G.Parse("gold 100").target, 1000000, "gold in copper")
    eq(G.Parse("item 12345").what, 12345, "item id")
    eq(G.Parse("item |cff0070dd|Hitem:6448::::|h[Tail Spike]|h|r").what, 6448, "a shift-clicked item")
    eq(G.Parse("level 99"), nil, "no such level"); eq(G.Parse("banana"), nil, "nonsense")
end)

test("the plan puts the goal furthest behind first and does two at once", function()
    local have = { level = function() return 30 end, skill = function() return 30 end,
        money = function() return 500000 end, item = function() return 0 end }
    local goals = { { kind = "level", target = 40 }, { kind = "skill", what = "Mining", target = 150 },
        { kind = "gold", target = 1000000 } }
    local plan = G:Plan(have, goals)
    eq(plan[1].goal.kind, "skill", "Mining 30/150 is furthest behind")
    local level
    for _, r in ipairs(plan) do if r.goal.kind == "level" then level = r end end
    assert(level.next:find("gathering detours level Mining", 1, true), level.next)
    local done = G:Plan(have, { { kind = "level", target = 20 } })
    eq(done[1].next, nil, "reached: nothing to do")
end)

H.done()
