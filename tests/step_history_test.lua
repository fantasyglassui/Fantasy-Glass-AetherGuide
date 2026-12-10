-- Step history: the last 20 finished steps with how long each took.
-- Run from the repo root: lua5.1 tests/step_history_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "StepHistory.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SH = Engine.StepHistory
print("AetherGuide step history")

local now = 1000
SH.clock = function() return now end
local steps = {}
for i = 1, 30 do steps[i] = H.at("ACCEPT", { questId = 100 + i, note = "Step " .. i }) end
local g = H.newGuide(steps)

test("times format as 45s, 2m10s, 1h05m", function()
    eq(SH.Clock(45), "45s", "seconds")
    eq(SH.Clock(130), "2m10s", "minutes")
    eq(SH.Clock(3900), "1h05m", "hours")
end)

test("moving on finishes the step with its time", function()
    AetherGuideCharDB.stepHistory = nil
    SH.current = nil
    Engine:SelectGuide(g.id, 1)
    now = now + 75
    Engine:NextStep()
    local list = SH:List()
    eq(#list, 1, "one finished")
    eq(list[1].idx, 1, "step 1")
    eq(list[1].seconds, 75, "75 s")
    assert(list[1].text:find("Step 1", 1, true) or list[1].text:find("101", 1, true), list[1].text)
end)

test("going back doesn't count", function()
    now = now + 10
    Engine:PreviousStep()
    eq(#SH:List(), 1, "still one")
end)

test("a step left open a long time is time away", function()
    Engine:JumpToStep(5)
    now = now + 20 * 60
    Engine:NextStep()
    local e = SH:List()[1]
    assert(e.away and not e.seconds, "away")
    assert(SH:Lines()[1]:find("time away", 1, true), SH:Lines()[1])
end)

test("only the last 20, newest first", function()
    for _ = 1, 25 do
        local _, idx = Engine:GetActiveStep()
        if idx >= 30 then break end
        now = now + 5
        Engine:NextStep()
    end
    local list = SH:List()
    eq(#list, 20, "20 kept")
    assert(list[1].idx > list[20].idx, "newest first")
    local lines = SH:Lines()
    assert(lines[1]:find("^1%. ") and lines[1]:find("5s$"), lines[1])
end)

test("/ag steps prints them", function()
    local out = {}
    local p = print
    print = function(s) out[#out + 1] = s end
    local ok, err = pcall(Engine.slashCommands["steps"].fn, "")
    AetherGuideCharDB.stepHistory = {}
    local out2 = {}
    print = function(s) out2[#out2 + 1] = s end
    local ok2, err2 = pcall(Engine.slashCommands["steps"].fn, "")
    print = p
    assert(ok and ok2, tostring(err or err2))
    assert(#out == 21, "a heading and 20 lines: " .. #out)
    assert(out2[1]:find("no finished steps", 1, true), out2[1])
end)

H.done()
