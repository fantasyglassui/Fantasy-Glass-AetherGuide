-- 5.0 phase 8 (EndgamePlan.lua): the at-60 path and the dungeon plan.
-- Run from the repo root: lua5.1 tests/endgame_plan_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("EndgamePlan.lua"))("AetherGuide", {})
local EP = Engine.EndgamePlan
print("AetherGuide endgame plan")

test("the path marks what's done and the next step, skipping the any-time ones", function()
    local path, nextStep = EP:Path({ gearShare = 0.9, attune = 0.5, supplies = 0, fire = 0, score = 40 })
    eq(path[1].done, true, "gear done")
    eq(path[2].done, false, "attunements not yet")
    eq(nextStep, 2, "attunements next")
    local _, n2 = EP:Path({ gearShare = 1, attune = 1, fire = 1, supplies = 1, score = 95 })
    eq(n2, nil, "all done: reputations stay any time, not next")
end)

test("the dungeon plan runs the three parts in order", function()
    local ran = {}
    for _, w in ipairs({ "prerun", "bosses", "dungeongear" }) do
        Engine.slashCommands[w] = { fn = function(rest) ran[#ran + 1] = w .. ":" .. rest end }
    end
    local printed = {}
    local old = Engine.Print
    Engine.Print = function(_, t) printed[#printed + 1] = t end
    Engine.slashCommands.dungeonplan.fn(" deadmines ")
    Engine.Print = old
    eq(table.concat(ran, ","), "prerun:deadmines,bosses:deadmines,dungeongear:", "order and names")
    eq(printed[1], "Plan for deadmines:", "heading")
end)

H.done()
