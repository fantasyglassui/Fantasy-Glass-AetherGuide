-- Rested XP plan (#164): how long rested XP lasts, where to stop, and the
-- line when it runs out.
-- Run from the repo root: lua5.1 tests/rested_plan_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "Pace.lua", "Away.lua", "ClassTime.lua", "RestedPlan.lua" })
local test, eq, Engine, at, player = H.test, H.eq, H.Engine, H.at, H.player
local RP = Engine.RestedPlan
print("AetherGuide rested XP plan")

local t = 0
Engine.Away.raw = function() return t end
local pool = 0
GetXPExhaustion = function() return pool > 0 and pool or nil end
UnitXPMax = function() return 10000 end
-- One inn, at 50, 80 on the test map.
Engine.ReferenceWorld = { Services = function(_, mid, kind) return kind == "inn" and mid == 1429 and { { 1, "Innkeeper Farley", "inn", "Both", 50, 80 } } or {} end }

test("minutes left at the rate it's used", function()
    eq(RP.MinutesLeft(3000, 1000, 600), 30, "1000 in 10 min, 3000 left")
    eq(RP.MinutesLeft(3000, 1000, 60), nil, "too soon")
    eq(RP.MinutesLeft(0, 1000, 600), nil, "none left")
end)

local g = H.newGuide({
    at("ACCEPT", { questId = 1 }), at("COMPLETE", { questId = 1, x = 50, y = 30 }),
    at("TURNIN", { questId = 1, x = 50, y = 79 }), at("COMPLETE", { questId = 2, x = 20, y = 20 }),
})
Engine:SelectGuide(g.id, 1)

test("the stop is the first step near an inn", function()
    local stop = RP:StopAfter(0)
    eq(stop.idx, 3, "the turn-in by the inn"); eq(stop.inn.name, "Innkeeper Farley", "inn")
end)

test("the plan while rested", function()
    player.level = 20
    pool = 5000; RP:Observe(5000, 0)
    t = 600; pool = 4000; RP:Observe(4000, 600)
    local lines = RP:Plan()
    assert(lines[1]:find("40%% of a level"), lines[1])
    assert(lines[2]:find("lasts about"), lines[2])
    local found = false
    for _, l in ipairs(lines) do if l:find("Good place to stop", 1, true) then found = true end end
    assert(found, "stop named")
end)

test("the line when it runs out, once", function()
    eq(RP:Line(), nil, "not yet")
    t = 700; pool = 0; RP:Observe(0, 700)
    local l = RP:Line()
    assert(l and l:find("used up", 1, true) and l:find("Innkeeper Farley", 1, true), tostring(l))
    t = 1100
    eq(RP:Line(), nil, "only for a few minutes")
end)

test("/ag rested runs", function()
    assert(pcall(Engine.slashCommands.rested.fn, ""), "rested")
end)

H.done()
