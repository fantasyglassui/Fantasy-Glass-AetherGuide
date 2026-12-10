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
    Engine:RegisterModule({ name = "T_New", loadOnDemand = true, meta = { Version = "9.0.0", ["X-AetherGuide-MinEngine"] = "90000" } })
    Engine:RegisterModule({ name = "T_A", loadOnDemand = true, deps = { "T_B" } })
    Engine:RegisterModule({ name = "T_B", loadOnDemand = true, deps = { "T_A" } })
    Engine:RegisterModule({ name = "T_C", loadOnDemand = true, deps = { "T_Nowhere" } })
    local all = table.concat(Engine:VersionProblems(), "\n")
    assert(all:find("T_New needs a newer AetherGuide (9.0.0 or later)", 1, true), all)
    assert(all:find("loop: T_A > T_B > T_A", 1, true), all)
    assert(all:find("T_C needs T_Nowhere, which isn't installed.", 1, true), all)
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

H.done()
