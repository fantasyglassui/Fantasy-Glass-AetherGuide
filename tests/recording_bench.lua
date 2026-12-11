-- Cost of the analytics and recording features (6.0 final #29): ActivityLog
-- (with AdventureStats), TravelHistory, the route Recorder, ScreenshotJournal
-- and SurvivalHistory. For each game event they listen to and for the
-- once-a-second task, the time and memory of one call with everything off
-- and with the feature on. Stand-in game API (tests/harness.lua): the numbers
-- compare features and catch regressions; the frame cost in the game needs a
-- live client (/ag perf profile).
--
-- Usage, from the repo root:
--   lua5.1 tests/recording_bench.lua            print the table
--   lua5.1 tests/recording_bench.lua --markdown the same as Markdown (docs/6.0-PERFORMANCE.md)
-- tests/recording_overhead_test.lua loads it with "--rows".
local mode = ...
local clock = 0
function GetTime() return clock end
C_Timer = { NewTicker = function() return { Cancel = function() end } end, After = function() end }
function hooksecurefunc() end
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
local realPrint = print
print = function() end
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Dates.lua", "Pace.lua", "Planner.lua",
    "RouteAhead.lua", "MyPins.lua", "Wayfinding.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "StepDanger.lua", "DeathReport.lua", "HardcoreCompanion.lua", "HardcoreSafeWay.lua", "HardcoreTravel.lua", "DangerEvidence.lua",
    "HardcoreStyle.lua", "ActivityLog.lua", "AdventureStats.lua", "TravelHistory.lua", "Recorder.lua", "ScreenshotJournal.lua",
    "SurvivalHistory.lua" })
local E, fire, player = H.Engine, H.fire, H.player
geterrorhandler = function() return function() end end
E.ReportError = function() end
E.Print = function() end
UnitHealth = function() return 80 end
UnitHealthMax = function() return 100 end
UnitAffectingCombat = function() return false end
UnitIsDeadOrGhost = function() return false end
UnitOnTaxi = function() return false end
GetRealZoneText = function() return "Elwynn Forest" end
Screenshot = function() end
fire("ENGINE_READY")
E:FireEvent("ENGINE_READY")

-- feature -> { settings to switch on, a start function }
local FEATURES = {
    { name = "ActivityLog + AdventureStats", settings = { "adventureLogging" } },
    { name = "TravelHistory", settings = { "travelHistory" } },
    { name = "Recorder", settings = { "recordRoutes", "recordTravelPoints" }, start = function() E.Recorder:Start("bench") end,
      stop = function() E.Recorder:Stop() end },
    { name = "ScreenshotJournal", settings = { "screenshotJournal" } },
    { name = "SurvivalHistory", settings = { "keepSurvivalHistory" } },
}
local ALL = {}
for _, f in ipairs(FEATURES) do for _, s in ipairs(f.settings) do ALL[#ALL + 1] = s end end

-- The events they listen to, in the order a player meets them.
local EVENTS = {
    { "UNIT_HEALTH (you)", "UNIT_HEALTH", { "player" } },
    { "UNIT_HEALTH (another unit)", "UNIT_HEALTH", { "target" } },
    { "UNIT_SPELLCAST_SUCCEEDED (you)", "UNIT_SPELLCAST_SUCCEEDED", { "player", "", 1459 } },
    { "UNIT_SPELLCAST_SUCCEEDED (another unit)", "UNIT_SPELLCAST_SUCCEEDED", { "party1", "", 1459 } },
    { "QUEST_LOG_UPDATE", "QUEST_LOG_UPDATE", {} },
    { "LOOT_OPENED", "LOOT_OPENED", {} },
    { "PLAYER_MONEY", "PLAYER_MONEY", {} },
    { "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_COMBAT_XP_GAIN", { "Boar dies, you gain 54 experience." } },
    { "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED_NEW_AREA", {} },
    { "SCREENSHOT_SUCCEEDED", "SCREENSHOT_SUCCEEDED", {} },
}

local REPS = 2000
local function measure(f)
    collectgarbage("collect"); collectgarbage("stop")
    local m0, t0 = collectgarbage("count"), os.clock()
    for _ = 1, REPS do f() end
    local t1, m1 = os.clock(), collectgarbage("count")
    collectgarbage("restart")
    return (t1 - t0) * 1e6 / REPS, math.max(0, (m1 - m0) * 1024 / REPS)
end
local function setAll(on)
    for _, f in ipairs(FEATURES) do
        if not on and f.stop and E.Recorder:IsRecording() then f.stop() end
        for _, s in ipairs(f.settings) do E:SetSetting(s, on) end
    end
end
local function tick() clock = clock + 61; E:RunNavigationTasks(61) end

local rows = {}
local function add(label, offUs, offB, onUs, onB, feature) rows[#rows + 1] = { label = label, feature = feature,
    offUs = offUs, offB = offB, onUs = onUs, onB = onB } end

-- Everything off.
setAll(false)
AetherGuideCharDB.adventureLog, AetherGuideCharDB.travelLog, AetherGuideCharDB.screenshotJournal = nil, nil, nil
local off = {}
for i, ev in ipairs(EVENTS) do off[i] = { measure(function() fire(ev[2], unpack(ev[3])) end) } end
local offTick, offTickB = measure(tick)
local savedWhenOff = {}
for _, k in ipairs({ "adventureLog", "travelLog", "routeRecording", "screenshotJournal", "survivalHistory" }) do
    savedWhenOff[k] = AetherGuideCharDB[k] ~= nil
end

-- Each feature on in turn.
local ON_EVENTS = {
    ["ActivityLog + AdventureStats"] = { "UNIT_HEALTH (you)", "QUEST_LOG_UPDATE", "LOOT_OPENED", "PLAYER_MONEY", "CHAT_MSG_COMBAT_XP_GAIN" },
    ["TravelHistory"] = { "UNIT_SPELLCAST_SUCCEEDED (you)", "UNIT_SPELLCAST_SUCCEEDED (another unit)", "ZONE_CHANGED_NEW_AREA" },
    ["Recorder"] = { "UNIT_SPELLCAST_SUCCEEDED (you)", "UNIT_SPELLCAST_SUCCEEDED (another unit)", "QUEST_LOG_UPDATE" },
    ["ScreenshotJournal"] = { "SCREENSHOT_SUCCEEDED" },
    ["SurvivalHistory"] = { "UNIT_HEALTH (you)", "UNIT_HEALTH (another unit)", "ZONE_CHANGED_NEW_AREA" },
}
local byLabel = {}
for i, ev in ipairs(EVENTS) do byLabel[ev[1]] = i end
for _, feat in ipairs(FEATURES) do
    setAll(false)
    for _, s in ipairs(feat.settings) do E:SetSetting(s, true) end
    if feat.start then feat.start() end
    for _, label in ipairs(ON_EVENTS[feat.name]) do
        local i = byLabel[label]
        local ev = EVENTS[i]
        local us, b = measure(function() fire(ev[2], unpack(ev[3])) end)
        add(label, off[i][1], off[i][2], us, b, feat.name)
    end
    local us, b = measure(tick)
    add("once-a-second task", offTick, offTickB, us, b, feat.name)
end
setAll(false)
print = realPrint

if mode == "--rows" then return rows, savedWhenOff, E, fire end
realPrint(mode == "--markdown" and "| Feature | Call | Off us | Off bytes | On us | On bytes |\n|---|---|---:|---:|---:|---:|"
    or ("%-30s %-40s %8s %8s %8s %8s"):format("feature", "call", "off us", "off B", "on us", "on B"))
for _, r in ipairs(rows) do
    realPrint((mode == "--markdown" and "| %s | %s | %.2f | %.0f | %.2f | %.0f |" or "%-30s %-40s %8.2f %8.0f %8.2f %8.0f"):format(
        r.feature, r.label, r.offUs, r.offB, r.onUs, r.onB))
end
