-- 9.0 (9124): module fault containment. A timer or a line under the step
-- that keeps failing is turned off on its own, without stopping the guide or
-- the other timers; the tracker's own timers and the danger lines are never
-- turned off; the dashboard's home lists what was turned off and turns it
-- back on with a click.
-- Run from the repo root: lua5.1 tests/fault_containment_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
print("AetherGuide fault containment")

local home
Engine.Dashboard = { AddHomeSection = function(_, def) home = def end }
assert(loadfile("Resilience.lua"))("AetherGuide", {})
local R = Engine.Resilience
local errors = 0
Engine.ReportError = function() errors = errors + 1 end
Engine.Print = function() end

test("a failing timer is turned off; the others keep running", function()
    local good, bad, tracker = 0, 0, 0
    Engine:RegisterNavigationTask("t_good", 0.01, nil, function() good = good + 1 end)
    Engine:RegisterNavigationTask("t_bad", 0.01, nil, function() bad = bad + 1; error("broken") end)
    Engine:RegisterNavigationTask("tracker", 0.01, nil, function() tracker = tracker + 1; error("tracker broken") end)
    for _ = 1, 20 do Engine:RunNavigationTasks(1) end
    eq(good, 20, "the healthy timer ran every time")
    eq(bad, Engine.FEATURE_FAIL_LIMIT, "the failing one stopped after the limit")
    assert(Engine.disabledFeatures.t_bad, "turned off")
    eq(tracker, 20, "the tracker's own timer is never turned off")
    eq(Engine.disabledFeatures.tracker, nil, "only reported")
end)

test("a failing line under the step is turned off; the danger line never is", function()
    local calls = 0
    Engine:RegisterNoteLine("t_line", function() calls = calls + 1; error("bad line") end, 50)
    Engine:RegisterNoteLine("t_ok", function() return "fine" end, 51)
    Engine.CRITICAL_NOTE_LINES.t_danger = true
    local danger = 0
    Engine:RegisterNoteLine("t_danger", function() danger = danger + 1; error("danger broken") end, 52)
    local step = at("ACCEPT", { questId = 1 })
    local lines
    for _ = 1, 10 do lines = Engine:GetNoteLines(step) end
    eq(calls, Engine.FEATURE_FAIL_LIMIT, "stopped asking")
    eq(lines[1], "fine", "the other lines still show")
    eq(danger, 10, "the danger line keeps being asked")
    assert(Engine.disabledFeatures["note t_line"], "turned off under its own name")
end)

test("the home lists what was turned off and a click turns it back on", function()
    assert(home and home.id == "turnedOff", "a home row")
    local items = home.items()
    local names = {}
    for _, it in ipairs(items) do names[it.text] = it end
    assert(names.t_bad and names["note t_line"], "both listed")
    Engine.disabledFeatures.t_chosen = { chosen = true }
    Engine.disabledFeatures.t_client = { capability = true, missing = { "tts" } }
    for _, it in ipairs(home.items()) do
        assert(it.text ~= "t_chosen" and it.text ~= "t_client", "only what failed: " .. it.text)
    end
    names.t_bad.click()
    eq(Engine.disabledFeatures.t_bad, nil, "back on")
    eq(#R.FailedFeatures(), 1, "one left")
end)

H.done()
