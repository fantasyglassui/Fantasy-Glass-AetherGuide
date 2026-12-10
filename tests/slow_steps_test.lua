-- Slow step detector (SlowSteps.lua with StepHistory.lua and StepReport.lua).
-- Run from the repo root: lua5.1 tests/slow_steps_test.lua
local H = dofile("tests/harness.lua")({ "Icons.lua", "StepReport.lua", "StepHistory.lua", "SlowSteps.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SL, SH, SR = Engine.SlowSteps, Engine.StepHistory, Engine.StepReport
print("Slow step tests")

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = tostring(s) end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end

test("usual time is the middle of recent steps, newest left out", function()
    local h = { { seconds = 999 }, { seconds = 60 }, { seconds = 90 }, { away = true }, { seconds = 30 }, { seconds = 120 }, { seconds = 70 } }
    eq(SL.Usual(h, true), 70, "middle of 30 60 70 90 120")
    eq(SL.Usual({ { seconds = 1 }, { seconds = 2 } }), nil, "too few")
end)

test("slow means four times usual and five minutes", function()
    eq(SL.IsSlow(600, 120), true, "10 min vs 2")
    eq(SL.IsSlow(250, 50), false, "under five minutes")
    eq(SL.IsSlow(400, 120), false, "not four times")
    eq(SL.IsSlow(600, nil), false, "no usual yet")
end)

local t = 0
SH.clock = function() return t end
local steps = {}
for i = 1, 10 do steps[i] = H.at("COMPLETE", { questId = 100 + i, note = "Step " .. i, stepId = "s" .. i }) end
local g = H.newGuide(steps)

local function Finish(idx, seconds)
    Engine:FireEvent("STEP_CHANGED", g, g.steps[idx], idx)
    t = t + seconds
    Engine:FireEvent("STEP_CHANGED", g, g.steps[idx + 1], idx + 1)
end

test("off by default: it's for reports, not for every player's chat", function()
    eq(Engine:GetSetting("slowSteps"), false, "default")
    Engine:SetSetting("slowSteps", true)
end)

test("a slow step after normal ones is noted once, with a line", function()
    AetherGuideCharDB.stepHistory, AetherGuideCharDB.slowSteps = nil, nil
    Quiet(function() for i = 1, 6 do Finish(i, 60) end end)
    eq(#SL:List(), 0, "normal steps")
    Quiet(function() Finish(7, 900) end)
    eq(#SL:List(), 1, "noted")
    eq(SL:List()[1].stepId, "s7", "which step"); eq(SL:List()[1].usual, 60, "usual")
    assert(said[1] and said[1]:find("15 times", 1, true), tostring(said[1]))
end)

test("time away isn't slow", function()
    Quiet(function() Finish(8, 20 * 60) end)
    eq(#SL:List(), 1, "away, not slow")
end)

test("report saves it with the step reports, once", function()
    AetherGuideDB.reports = nil
    Quiet(function() Engine.slashCommands.slow.fn("report") end)
    eq(#SR.List(), 1, "saved")
    local line = SR.Line(SR.List()[1], 1)
    assert(line:find("[slow]", 1, true) and line:find("took 15m00s", 1, true), line)
    Quiet(function() Engine.slashCommands.slow.fn("report") end)
    eq(#SR.List(), 1, "not twice"); assert(said[1]:find("already", 1, true), said[1])
    Quiet(function() Engine.slashCommands.slow.fn("") end)
    assert(said[2] and said[2]:find("15m00s", 1, true), tostring(said[2]))
end)

test("setting off: not noted", function()
    Engine:SetSetting("slowSteps", false)
    Quiet(function() Finish(9, 900) end)
    eq(#SL:List(), 1, "off")
    Engine:SetSetting("slowSteps", true)
end)

H.done()
