-- 5.0 phase 1 (Foundation.lua and the setting checks in Registry.lua):
-- versions, capabilities, services, the game event hub that turns off a
-- feature that keeps failing, the module check and settings that check
-- their own values. Run from the repo root: lua5.1 tests/foundation_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
print("AetherGuide foundation")

-- Errors are expected here: count them instead of stopping the test.
local reported = {}
geterrorhandler = function() return function(msg) reported[#reported + 1] = msg end end
local printed = {}
Engine.Print = function(_, text) printed[#printed + 1] = text end
local clock = 1000
GetTime = function() return clock end

test("a version as a number, and the add-on's two numbers agree", function()
    eq(Engine.VersionNumber("5.0.1"), 50001, "5.0.1")
    eq(Engine.VersionNumber("v4.5.0-test3"), 40500, "a test build")
    eq(Engine.VersionNumber("4.5"), 40500, "no patch number")
    eq(Engine.VersionNumber("@project-version@"), nil, "not a version")
    eq(Engine.VersionNumber(Engine.PRODUCT_VERSION), Engine.ENGINE_VERSION, "PRODUCT_VERSION and ENGINE_VERSION")
end)

test("a module that needs a newer engine, a missing dependency and a loop are all named", function()
    -- A major version past this engine's (11.0: ENGINE_VERSION is 110000).
    local major = math.floor(Engine.ENGINE_VERSION / 10000) + 1
    local needs = ("%d.0.0"):format(major)
    Engine:RegisterModule({ name = "T_New", loadOnDemand = true, meta = { Version = needs, ["X-AetherGuide-MinEngine"] = tostring(major * 10000) } })
    Engine:RegisterModule({ name = "T_A", loadOnDemand = true, deps = { "T_B" } })
    Engine:RegisterModule({ name = "T_B", loadOnDemand = true, deps = { "T_A" } })
    Engine:RegisterModule({ name = "T_C", loadOnDemand = true, deps = { "T_Nowhere" } })
    local all = table.concat(Engine:VersionProblems(), "\n")
    assert(all:find("T_New needs a newer AetherGuide (" .. needs .. " or later)", 1, true), all)
    assert(all:find("loop: T_A > T_B > T_A", 1, true), all)
    assert(all:find("T_C needs T_Nowhere, which isn't installed.", 1, true), all)
end)

test("old files left behind: the TOC and the code disagree", function()
    local saved = Engine.AddOns
    Engine.AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "4.5.0" or nil end }
    local all = table.concat(Engine:VersionProblems(), "\n")
    assert(all:find("disagree (4.5.0", 1, true), all)
    Engine.AddOns = { GetAddOnMetadata = function(_, field) return field == "Version" and "@project-version@" or nil end }
    all = table.concat(Engine:VersionProblems(), "\n")
    assert(not all:find("disagree", 1, true), "a test build isn't judged: " .. all)
    Engine.AddOns = saved
end)

test("saved data from a newer add-on is pointed out", function()
    AetherGuideDB.developmentSaveSchema = (Engine.SAVE_SCHEMA_VERSION or 0) + 1
    local all = table.concat(Engine:VersionProblems(), "\n")
    assert(all:find("saved data is from a newer AetherGuide", 1, true), all)
    AetherGuideDB.developmentSaveSchema = nil
end)

test("capabilities: what this client has, checked once", function()
    C_VoiceChat = nil
    eq(Engine:Can("tts"), false, "no text to speech")
    C_VoiceChat = { SpeakText = function() end }
    eq(Engine:Can("tts"), false, "remembered from the first check")
    eq(Engine:Can("nonsense"), false, "unknown names are false")
    local names = {}
    for _, c in ipairs(Engine:Capabilities()) do names[#names + 1] = c.name end
    assert(#names >= 10, "the list covers the client")
end)

test("services: offered by name; a missing one is a harmless stand-in", function()
    local api = Engine:Provide("T_Arrow", { Point = function(_, x) return x * 2 end }, 2)
    eq(Engine:Service("T_Arrow"):Point(21), 42, "the service answers")
    local s, ok = Engine:Service("T_Arrow", 3)
    eq(ok, false, "too old")
    eq(s:Point(21), nil, "the stand-in does nothing")
    local missing, ok2 = Engine:Service("T_NotThere")
    eq(ok2, false, "not there")
    eq(missing:Anything(1, 2, 3), nil, "any call on the stand-in is safe")
    assert(Engine.serviceMisses.T_NotThere, "the miss is noted")
    assert(api)
end)

test("game events reach every feature; one failing doesn't stop the others", function()
    local good, bad = 0, 0
    Engine:OnGameEvent("T_EVENT", "Good", function(event, n) good = good + n end)
    Engine:OnGameEvent("T_EVENT", "Broken", function() bad = bad + 1; error("boom") end)
    Engine:OnGameEvent("T_EVENT", "AlsoGood", function(event, n) good = good + n end)
    fire("T_EVENT", 1)
    eq(good, 2, "both working features ran")
    eq(bad, 1, "the broken one ran too")
    assert(#reported >= 1 and tostring(reported[1]):find("boom"), "the error was reported")
end)

test("a feature that keeps failing is turned off by itself, and can be turned back on", function()
    clock = 2000
    for _ = 1, 10 do fire("T_EVENT", 1) end
    assert(not Engine:FeatureEnabled("Broken"), "turned off")
    assert(Engine:FeatureEnabled("Good"), "the others stay on")
    local said = table.concat(printed, "\n")
    assert(said:find("Broken kept failing, so it's turned off for now", 1, true), said)
    local before = #reported
    fire("T_EVENT", 1)
    eq(#reported, before, "a turned-off feature isn't run")
    Engine:EnableFeature("Broken")
    assert(Engine:FeatureEnabled("Broken"), "back on")
end)

test("errors spread out over time don't turn a feature off", function()
    local n = 0
    Engine:OnGameEvent("T_SLOW", "Flaky", function() n = n + 1; error("now and then") end)
    for i = 1, 8 do clock = 5000 + i * 100; fire("T_SLOW") end
    eq(n, 8, "it ran every time")
    assert(Engine:FeatureEnabled("Flaky"), "one error every 100 s is not 'keeps failing'")
end)

test("Isolate wraps timers and frame scripts the same way", function()
    local calls = 0
    local fn = Engine:Isolate("Ticker", function(x) calls = calls + 1; if x then error("tick") end; return "ok" end)
    eq(fn(false), "ok", "passes results through")
    clock = 9000
    for _ = 1, 5 do fn(true) end
    eq(fn(false), nil, "turned off after five quick errors")
    eq(calls, 6, "and no longer runs")
end)

test("OffGameEvent stops a feature's handler", function()
    local n = 0
    Engine:OnGameEvent("T_OFF", "Once", function() n = n + 1 end)
    fire("T_OFF"); Engine:OffGameEvent("T_OFF", "Once"); fire("T_OFF")
    eq(n, 1, "ran once")
end)

test("settings check their values: a damaged saved value goes back to the default", function()
    AetherGuideDB.t_bool = "yes please"
    AetherGuideDB.t_num = 999
    AetherGuideDB.t_ok = 3
    Engine:RegisterSetting({ key = "t_bool", label = "T bool", default = true })
    Engine:RegisterSetting({ key = "t_num", label = "T num", default = 1, min = 0, max = 10 })
    Engine:RegisterSetting({ key = "t_ok", label = "T ok", default = 1, min = 0, max = 10 })
    eq(AetherGuideDB.t_bool, true, "text where true/false belongs")
    eq(AetherGuideDB.t_num, 1, "a number past the top")
    eq(AetherGuideDB.t_ok, 3, "a good value is kept")
    eq(#Engine.settingRepairs >= 2, true, "the repairs are noted for /ag savedata")
end)

test("settings refuse a value of the wrong kind, and keep a choice that's no longer offered", function()
    eq(Engine:SetSetting("t_num", "lots"), false, "text for a number")
    eq(AetherGuideDB.t_num, 1, "unchanged")
    eq(Engine:SetSetting("t_num", 0 / 0), false, "not a number")
    Engine:SetSetting("t_num", 7)
    eq(AetherGuideDB.t_num, 7, "a good value is saved")
    Engine:RegisterSetting({ key = "t_pick", label = "T pick", default = "a", choices = { { value = "a", label = "A" }, { value = "b", label = "B" } } })
    Engine:SetSetting("t_pick", "gone")
    eq(AetherGuideDB.t_pick, "gone", "an old choice is kept; the setting shows its first choice")
    eq(Engine:SetSetting("t_pick", 5), false, "but not a number for a text choice")
end)

test("event frames share the hub: every feature hears the event, each on its own", function()
    local a, b, seen = 0, 0, nil
    local fa = Engine:EventFrame("T_FrameA")
    local fb = Engine:EventFrame("T_FrameB")
    fa:RegisterEvent("T_SHARED"); fb:RegisterEvent("T_SHARED")
    fa:SetScript("OnEvent", function(self, event, n) a = a + n; seen = self end)
    fb:SetScript("OnEvent", function(_, _, n) b = b + n end)
    fire("T_SHARED", 2)
    eq(a, 2, "first frame"); eq(b, 2, "second frame")
    eq(seen, fa, "the handler gets its own frame as self")
    eq(Engine:GameEventCounts().T_SHARED, 2, "two listeners on one hub event")
    eq(fa:IsEventRegistered("T_SHARED"), true, "IsEventRegistered")
    fa:UnregisterAllEvents()
    fire("T_SHARED", 1)
    eq(a, 2, "unregistered: no more calls"); eq(b, 3, "the other still hears it")
end)

test("unit events reach only the frames that asked for that unit", function()
    local mine, any = 0, 0
    local fu = Engine:EventFrame("T_Unit")
    fu:RegisterUnitEvent("T_UNIT_HEALTH", "player")
    fu:SetScript("OnEvent", function() mine = mine + 1 end)
    local fall = Engine:EventFrame("T_AllUnits")
    fall:RegisterEvent("T_UNIT_HEALTH")
    fall:SetScript("OnEvent", function() any = any + 1 end)
    fire("T_UNIT_HEALTH", "target"); fire("T_UNIT_HEALTH", "player")
    eq(mine, 1, "only the player's"); eq(any, 2, "every unit")
end)

test("a frame whose handler keeps failing is turned off; the others keep going", function()
    clock = 20000
    local ok = 0
    local bad = Engine:EventFrame("T_BadFrame")
    bad:RegisterEvent("T_BUSY"); bad:SetScript("OnEvent", function() error("bad frame") end)
    local good = Engine:EventFrame("T_GoodFrame")
    good:RegisterEvent("T_BUSY"); good:SetScript("OnEvent", function() ok = ok + 1 end)
    for _ = 1, 8 do fire("T_BUSY") end
    eq(ok, 8, "the good frame ran every time")
    eq(Engine:FeatureEnabled("T_BadFrame"), false, "the failing one is off")
end)

test("the tracker's own frames are reported but never turned off", function()
    clock = 30000
    local n = 0
    local core = Engine:EventFrame("Core")
    core:RegisterEvent("T_CORE"); core:SetScript("OnEvent", function() n = n + 1; error("core trouble") end)
    for _ = 1, 8 do fire("T_CORE") end
    eq(n, 8, "it keeps running"); eq(Engine:FeatureEnabled("Core"), true, "never turned off")
end)

-- 11.0 (Foundation.lua RunBatch): the frame budget is 1 ms at 60 fps
-- (JOB_BUDGET.normal), a new piece starts only with a quarter millisecond
-- of that budget left, and a piece that takes longer than a quarter
-- millisecond runs at most once a frame.
test("jobs: big work runs a little each frame and finishes", function()
    eq(Engine.JOB_BUDGET.normal, 1, "1 ms a frame at 60 fps")
    local ms = 0
    debugprofilestop = function() return ms end
    local done, piece = false, 0
    Engine:AddJob("T_Index", function() piece = piece + 1; ms = ms + 0.2; return piece >= 20 end, { done = function() done = true end })
    eq(Engine:AddJob("T_Index", function() end), false, "the same job isn't queued twice")
    Engine:RunJobsOnce(1 / 60)
    assert(piece >= 3 and piece <= 5, "about 1 ms of 0.2 ms pieces at 60 fps, got " .. piece)
    for _ = 1, 10 do Engine:RunJobsOnce(1 / 60) end
    eq(piece, 20, "finished"); eq(done, true, "and said so")
    eq(#Engine:JobsPending(), 0, "nothing left")
    -- A slow piece (over a quarter millisecond) runs once a frame.
    local slow = 0
    Engine:AddJob("T_Slow", function() slow = slow + 1; ms = ms + 0.6; return slow >= 3 end)
    Engine:RunJobsOnce(1 / 60)
    eq(slow, 1, "one slow piece in the first frame")
    Engine:RunJobsOnce(1 / 60)
    eq(slow, 2, "and one more the next frame")
    Engine:RunJobsOnce(1 / 60)
    eq(slow, 3, "finished on the third frame")
    eq(#Engine:JobsPending(), 0, "nothing left")
end)

test("jobs take turns, so a long first job doesn't hold up the next", function()
    local ms = 0
    debugprofilestop = function() return ms end
    local long, short = 0, 0
    Engine:AddJob("T_Long", function() long = long + 1; ms = ms + 0.6; return long >= 100 end)
    Engine:AddJob("T_Short", function() short = short + 1; ms = ms + 0.1; return true end)
    Engine:RunJobsOnce(1 / 60)
    eq(short, 1, "the short job ran in the first frame")
    -- 11.0: a piece over a quarter millisecond runs once a frame, so the
    -- long job takes one turn and leaves the rest of the frame.
    eq(long, 1, "the long one took its one turn this frame")
    for _ = 1, 100 do Engine:RunJobsOnce(1 / 60) end
    eq(#Engine:JobsPending(), 0, "both finished")
end)

test("jobs get less time when the game is slow and more when it's fast", function()
    for _ = 1, 30 do Engine:RunJobsOnce(1 / 20) end
    eq(Engine:JobBudget(), Engine.JOB_BUDGET.slow, "20 fps")
    for _ = 1, 30 do Engine:RunJobsOnce(1 / 144) end
    eq(Engine:JobBudget(), Engine.JOB_BUDGET.fast, "144 fps")
    for _ = 1, 30 do Engine:RunJobsOnce(1 / 60) end
    eq(Engine:JobBudget(), Engine.JOB_BUDGET.normal, "60 fps")
end)

test("jobs wait out combat when asked, and a failing job is dropped", function()
    local fighting, ran = true, 0
    InCombatLockdown = function() return fighting end
    Engine:AddJob("T_Calm", function() ran = ran + 1; return true end, { noCombat = true })
    Engine:RunJobsOnce(1 / 60)
    eq(ran, 0, "waits in combat")
    fighting = false
    Engine:RunJobsOnce(1 / 60)
    eq(ran, 1, "runs after")
    Engine:AddJob("T_Broken", function() error("job broke") end, { owner = "T_JobOwner" })
    Engine:RunJobsOnce(1 / 60)
    eq(#Engine:JobsPending(), 0, "the broken job is gone")
    InCombatLockdown = nil
end)

test("queued modules load through the job queue", function()
    Engine:RegisterModule({ name = "T_Queued", loadOnDemand = true })
    Engine:AddModuleChunk("T_Queued", "a.lua", "T_QUEUED_RAN = (T_QUEUED_RAN or 0) + 1")
    local result
    eq(Engine:QueueModule("T_Queued", function(ok) result = ok end), true, "queued")
    eq(T_QUEUED_RAN, nil, "not run yet")
    -- 11.0 (Modules.lua StageModule): a queued module is compiled a chunk a
    -- frame first, and runs on the frame after its last chunk compiled.
    local compiles = Engine.moduleStages.compiles
    Engine:RunJobsOnce(1 / 60)
    eq(T_QUEUED_RAN, nil, "compiled on the next frame, not run yet")
    eq(Engine.moduleStages.compiles, compiles + 1, "its one chunk was compiled")
    eq(result, nil, "nothing reported yet")
    Engine:RunJobsOnce(1 / 60)
    eq(T_QUEUED_RAN, 1, "ran on the frame after"); eq(result, true, "and reported back")
    Engine:RunJobsOnce(1 / 60)
    eq(T_QUEUED_RAN, 1, "ran once")
end)

test("a module that fails to load takes its event subscriptions with it", function()
    Engine:RegisterModule({ name = "T_Fails", loadOnDemand = true })
    Engine:AddModuleChunk("T_Fails", "a.lua", [[
        local f = AetherGuide:EventFrame("T_Fails")
        f:RegisterEvent("T_FAILS_EVENT")
        f:SetScript("OnEvent", function() T_FAILS_HEARD = true end)
        error("this module is broken")
    ]])
    local ok = Engine:LoadModule("T_Fails")
    eq(ok, false, "the module failed")
    eq(Engine:GameEventCounts().T_FAILS_EVENT, nil, "its subscription was undone")
    fire("T_FAILS_EVENT")
    eq(T_FAILS_HEARD, nil, "nothing from the failed module runs")
end)

H.done()
