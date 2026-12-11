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

test("your own goals are free text, tickable and keep a spot", function()
    local g = G.Parse("add Get the Kodo mount")
    eq(g.kind, "text", "free text"); eq(g.text, "Get the Kodo mount", "your words, as typed")
    eq(G.Parse("add   "), nil, "empty")
    local have = { level = function() return 1 end }
    eq(select(3, G.Progress(g, have)), 0, "open")
    g.done = true
    eq(select(3, G.Progress(g, have)), 1, "ticked")
    local pinned = { kind = "text", text = "x", target = 1, point = { map = 1, x = 0.5, y = 0.25, zone = "Elwynn" } }
    local plan = G:Plan(have, { pinned })
    assert(plan[1].next:find("50.0, 25.0", 1, true), plan[1].next)
    eq(G.Name(pinned), "x", "name is the text")
end)

test("your steps show once you're past the step they follow, until ticked", function()
    local s = G.NewStep("  sell greys  ", "g1", 5)
    eq(s.text, "sell greys", "trimmed"); eq(G.NewStep(" ", "g1", 1), nil, "empty")
    eq(G.StepDue(s, "g1", 5), false, "not yet: still on the step it follows")
    eq(G.StepDue(s, "g1", 6), true, "next step")
    eq(G.StepDue(s, "g2", 1), true, "another guide")
    local list = { s, G.NewStep("train", "g1", 9) }
    eq(select(2, G.DueStep(list, "g1", 7)), 1, "first due")
    eq(G.TickStep(list, nil, "g1", 7).text, "sell greys", "ticks the due one")
    eq(#list, 1, "removed"); eq(G.DueStep(list, "g1", 7), nil, "train comes later")
    eq(G.TickStep(list, 1).text, "train", "tick by number")
end)

H.done()
