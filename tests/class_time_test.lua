-- Class time estimates (#167): the step model, learning your class's factor
-- from finished steps, and the estimates.
-- Run from the repo root: lua5.1 tests/class_time_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "Pace.lua", "Away.lua", "ClassTime.lua" })
local test, eq, Engine, at, player = H.test, H.eq, H.Engine, H.at, H.player
local CT = Engine.ClassTime
print("AetherGuide class time estimates")

local t = 1000
Engine.Away.raw = function() return t end

test("the step model", function()
    eq(CT.ActionMinutes({ action = "ACCEPT" }), 0.3, "talk")
    eq(CT.ActionMinutes({ action = "COMPLETE" }), 4, "kill")
    eq(CT.ActionMinutes({ action = "COMPLETE", dungeon = "Deadmines" }), 6, "dungeon")
    eq(CT.ActionMinutes({ action = "FLY" }), 3, "flight")
    eq(CT.ActionMinutes({ action = "GRIND", level = 20 }), 0, "grind from pace")
end)

test("still learning until half an hour of steps", function()
    eq(CT:Factor("ROGUE"), nil, "nothing yet")
    CT:Learn(600, 1200, "ROGUE")
    eq(CT:Factor("ROGUE"), nil, "20 model minutes")
    CT:Learn(600, 600, "ROGUE")
    eq(CT:Factor("ROGUE"), 1200 / 1800, "factor")
    eq(CT:Learn(4000, 60, "ROGUE"), false, "a break isn't learned")
end)

test("the factor stays in range", function()
    eq(CT.FactorOf({ real = 100000, model = 2000 }), CT.HIGH, "capped")
    eq(CT.FactorOf({ real = 1, model = 2000 }), CT.LOW, "floored")
end)

local g = H.newGuide({
    at("ACCEPT", { questId = 1 }), at("COMPLETE", { questId = 1 }), at("TURNIN", { questId = 1 }),
    at("COMPLETE", { questId = 2 }), at("COMPLETE", { questId = 3 }),
})

test("finished steps teach your class's factor", function()
    player.x, player.y = 0.5, 0.5
    CT:OnStep(g, 1, 0)
    CT:OnStep(g, 2, 30) -- 0.3 model minutes (18 s) took 30 s
    local rec = CT:Store("WARRIOR")
    eq(rec.real, 30, "real"); eq(math.floor(rec.model + 0.5), 18, "model")
    CT:OnStep(g, 5, 100) -- passed three steps, still counted
    eq(rec.real, 100, "70 more")
    CT:OnStep(g, 1, 200); CT:OnStep(g, 5, 9999) -- a long break
    eq(rec.real, 100, "not counted")
end)

test("estimates: model times your factor", function()
    AetherGuideDB.classPace.WARRIOR = nil
    local m, learned = CT:Minutes(g, 2)
    eq(learned, false, "learning"); eq(math.floor(m * 10 + 0.5), 123, "4 + 0.3 + 4 + 4")
    for _ = 1, 4 do CT:Learn(1000, 500, "WARRIOR") end
    m, learned = CT:Minutes(g, 2)
    eq(learned, true, "learned"); eq(math.floor(m * 10 + 0.5), 246, "twice as slow")
end)

test("the line and /ag eta", function()
    Engine:SelectGuide(g.id, 2)
    eq(CT:Line(g.steps[2], g, 2), nil, "off by default")
    Engine:SetSetting("classTimeLine", true)
    assert(CT:Line(g.steps[2], g, 2):find("at your class's pace", 1, true), "line")
    Engine:SetSetting("classTimeLine", false)
    assert(pcall(Engine.slashCommands.eta.fn, ""), "eta")
end)

H.done()
