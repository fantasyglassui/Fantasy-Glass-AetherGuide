-- 9.0 (9125): the event storm coalescer. A burst of calls becomes one run
-- with the latest arguments; a storm that never stops still runs every
-- maxWait; waiting keys are bounded; without timers each call runs at once.
-- Run from the repo root: lua5.1 tests/event_coalesce_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide event storm coalescer")

local clock, timers = 100, {}
GetTime = function() return clock end
local function advance(dt)
    clock = clock + dt
    local due = {}
    for i = #timers, 1, -1 do if timers[i].at <= clock then table.insert(due, 1, table.remove(timers, i)) end end
    for _, t in ipairs(due) do t.fn() end
end
C_Timer = { After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end }

test("a burst of 50 events is one run, with the latest state", function()
    local runs, last = 0, nil
    local refresh = Engine:Coalesce("t_bags", function(bag) runs = runs + 1; last = bag end, 0.2)
    for bag = 1, 50 do refresh(bag) end
    eq(runs, 0, "nothing yet")
    advance(0.25)
    eq(runs, 1, "one run")
    eq(last, 50, "the latest arguments")
    eq(Engine:CoalesceCounts().t_bags.calls, 50, "every call counted")
end)

test("a storm that never stops still shows fresh state every maxWait", function()
    local runs = 0
    local refresh = Engine:Coalesce("t_storm", function() runs = runs + 1 end, 0.5, 1)
    for _ = 1, 30 do refresh(); advance(0.1) end   -- 3 seconds of events
    assert(runs >= 2 and runs <= 6, "bounded and regular: " .. runs)
end)

-- v11: a call past the cap, or without game timers, no longer runs inline in
-- the event handler: it joins one bounded "mergedRefresh" job that runs a
-- waiting key per frame, out of combat, with the latest arguments.
test("at most COALESCE_MAX keys wait; past that a call waits for the shared job", function()
    local max = Engine.COALESCE_MAX
    Engine.COALESCE_MAX = 3
    local ran, how = {}, {}
    local ok, err = pcall(function()
        for i = 1, 5 do how[i] = select(2, Engine:Coalesce("t_k" .. i, function() ran[#ran + 1] = i end, 1)()) end
    end)
    Engine.COALESCE_MAX = max
    assert(ok, err)
    eq(how[1], "timer", "under the cap: a timer"); eq(how[3], "timer", "the third: a timer")
    eq(how[4], "deferred", "past the cap: the shared job"); eq(how[5], "deferred", "the fifth too")
    eq(#ran, 0, "nothing runs inside the event")
    eq(Engine:HasJob("mergedRefresh"), true, "one shared job")
    Engine:RunJobsOnce(0.016)
    eq(#ran, 1, "one waiting key a frame"); eq(ran[1], 4, "the first past the cap")
    Engine:RunJobsOnce(0.016)
    eq(#ran, 2, "then the next"); eq(ran[2], 5, "the fifth")
    advance(1.1)
    eq(#ran, 5, "the rest after their delay")
end)

test("without game timers calls wait for the shared job, merged", function()
    local timer = C_Timer
    C_Timer = nil
    local runs, last, how1, how2 = 0, nil, nil, nil
    local ok, err = pcall(function()
        local f = Engine:Coalesce("t_now", function(v) runs = runs + 1; last = v end, 1)
        how1 = select(2, f(1)); how2 = select(2, f(2))
    end)
    C_Timer = timer
    assert(ok, err)
    eq(how1, "deferred", "the first call: the shared job"); eq(how2, "merged", "the second joins it")
    eq(runs, 0, "nothing runs inside the event")
    Engine:RunJobsOnce(0.016)
    eq(runs, 1, "one run"); eq(last, 2, "the latest arguments")
    Engine:RunJobsOnce(0.016)
    eq(runs, 1, "and only one")
end)

test("a failing run is charged to its key, not to whoever fired the event", function()
    local f = Engine:Coalesce("t_fail", function() error("boom") end, 0.1)
    local errors = 0
    local report = Engine.ReportError
    Engine.ReportError = function() errors = errors + 1 end
    f(); advance(0.2)
    Engine.ReportError = report
    eq(errors, 1, "reported once")
end)

test("the target button's nameplate storm goes through the coalescer", function()
    local src = io.open("QuestTarget.lua"):read("*a")
    assert(src:find('Coalesce("questTarget"', 1, true), "QuestTarget.lua")
end)

H.done()
