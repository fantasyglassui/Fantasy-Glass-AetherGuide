-- 5.0 phase 2 (Performance.lua): load factor, low-resource mode, the cache
-- that follows guide changes, pools, the background guide index, the
-- profiler and memory per module.
-- Run from the repo root: lua5.1 tests/performance_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Housekeeping.lua", "GuideMenuSearch.lua", "Motion.lua", "Performance.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local P = Engine.Performance
print("AetherGuide performance")

local now, speed, fps = 100, 0, 60
GetTime = function() return now end
GetUnitSpeed = function() return speed end
GetFramerate = function() return fps end
local said = {}
Engine.Print = function(_, t) said[#said + 1] = t end

test("load factor: 1 while moving at a good frame rate", function()
    speed = 7; fps = 60; AetherGuideDB.lowResource = false
    eq(Engine:LoadFactor(), 1, "normal")
end)

test("load factor grows when standing still, when the game is slow and in low-resource mode", function()
    speed = 0
    P:Idle(); now = now + 11
    eq(Engine:LoadFactor(), 2, "standing still 11 s")
    fps = 20
    eq(Engine:LoadFactor(), 3, "and slow")
    Engine:SetSetting("lowResource", true)
    eq(Engine:LoadFactor(), P.MAX_FACTOR, "and low-resource: capped")
    speed = 5; fps = 60
    eq(Engine:LoadFactor(), 2, "moving again in low-resource mode")
end)

test("low-resource mode gives background jobs the smallest budget and stops animations", function()
    eq(Engine:JobBudget(), Engine.JOB_BUDGET.slow, "smallest budget")
    eq(Engine.Motion:Reduced(), true, "animations off")
    Engine:SetSetting("lowResource", false)
    eq(Engine.Motion:Reduced(), false, "back on (Reduced motion itself is off)")
end)

test("the cache keeps results until guides change", function()
    local builds = 0
    local c = Engine:Cache("T_metrics")
    local g = {}
    eq(c:Get(g, function() builds = builds + 1; return 42 end), 42, "built")
    eq(c:Get(g, function() builds = builds + 1; return 43 end), 42, "kept")
    eq(builds, 1, "built once")
    Engine.registryRevision = Engine.registryRevision + 1
    eq(c:Get(g, function() builds = builds + 1; return 44 end), 44, "rebuilt after the guides changed")
    eq(c:Get("none", function() return nil end), false, "nothing is remembered as false")
end)

test("pools hand back frames instead of making new ones", function()
    local made = 0
    local pool = Engine:Pool(function() made = made + 1; return { shown = true } end, function(f) f.shown = false end)
    local a = pool:Acquire(); local b = pool:Acquire()
    eq(made, 2, "two made"); eq(pool:InUse(), 2, "two in use")
    pool:Release(a); eq(a.shown, false, "reset on release")
    local c = pool:Acquire()
    eq(c, a, "the released one comes back"); eq(made, 2, "no new frame")
    pool:ReleaseAll(); eq(pool:InUse(), 0, "all back")
    assert(b)
end)

test("the guide search index is built in the background, a little at a time", function()
    for i = 1, 60 do Engine:RegisterGuide({ id = "t_idx_" .. i, title = "Index test " .. i, steps = { { action = "TRAVEL", zoneMapId = 1429, x = 1, y = 1 } } }) end
    debugprofilestop = nil
    eq(P:WarmGuideIndex(), true, "queued")
    Engine:RunJobsOnce(1 / 60)
    local pending = Engine:JobsPending()
    eq(#pending, 1, "not all in one frame")
    for _ = 1, 20 do Engine:RunJobsOnce(1 / 60) end
    eq(#Engine:JobsPending(), 0, "finished")
end)

test("modules record the memory they took when they loaded", function()
    Engine:RegisterModule({ name = "T_Heavy", loadOnDemand = true })
    Engine:AddModuleChunk("T_Heavy", "a.lua", "T_HEAVY = {}; for i = 1, 20000 do T_HEAVY[i] = { i, tostring(i) } end")
    assert(Engine:LoadModule("T_Heavy"))
    local row
    for _, m in ipairs(Engine:ModuleHealth()) do if m.name == "T_Heavy" then row = m end end
    assert(row and (row.memoryKB or 0) > 100, "memory measured: " .. tostring(row and row.memoryKB))
    local lines = table.concat(P:ModuleMemoryLines(10), "\n")
    assert(lines:find("T_Heavy", 1, true), lines)
end)

test("the profiler times each feature and reports the slowest", function()
    local ms = 0
    debugprofilestop = function() return ms end
    eq(P:StartProfile(5), true, "started")
    local work = Engine:Isolate("T_SlowFeature", function() ms = ms + 3 end)
    for _ = 1, 4 do work() end
    now = now + 5
    local text = table.concat(P:Report(), "\n")
    assert(text:find("T_SlowFeature: 2.40 ms/s, 4 calls, slowest 3.0 ms", 1, true), text)
    assert(text:find("Load factor now", 1, true), text)
    P:StopProfile()
    eq(P.profiling, nil, "stopped")
end)

test("/ag perf profile and /ag perf modules", function()
    said = {}
    Engine.slashCommands.perf.fn("modules")
    assert(table.concat(said, "\n"):find("Memory by module", 1, true), table.concat(said, "\n"))
end)

test("a cache stays bounded, and an old profile timer can't stop a new profile", function()
    -- v11: at the cap the least recently used entry goes, instead of the whole cache.
    local c = Engine:Cache("T_bounded", 3)
    local keys = { {}, {}, {}, {} }
    c:Get(keys[1], function() return 1 end)
    local clears = c.clears
    for i = 2, 4 do c:Get(keys[i], function() return i end) end
    eq(c.writes, 3, "bounded at the cap")
    eq(c.evicted, 1, "one entry made room")
    eq(c.clears, clears, "the rest are kept, not cleared")
    eq(c:Peek(keys[1]), nil, "the oldest went")
    eq(c:Peek(keys[2]), 2, "the next is kept"); eq(c:Peek(keys[4]), 4, "the newest is kept")
    c:Get(keys[1], function() return 1 end)
    eq(c:Peek(keys[3]), nil, "a read keeps an entry fresh: the least recently used goes")
    eq(c:Peek(keys[2]), 2, "the one just read stays")
    eq(c:Size(), 3, "still at the cap")
    local timers = {}
    local saved = C_Timer
    C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
    P:StartProfile(5); P:StopProfile()
    P:StartProfile(5)
    timers[1]()
    assert(P.profiling, "the first profile's timer left the second running")
    timers[2]()
    eq(P.profiling, nil, "its own timer stops it")
    C_Timer = saved
end)

H.done()
