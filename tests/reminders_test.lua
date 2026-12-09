-- Reminders (rested XP, repair, quest timers) and housekeeping (command
-- help, /ag perf, /ag wipe).
-- Run from the repo root: lua5.1 tests/reminders_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Reminders.lua", "Housekeeping.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local R, HK = Engine.Reminders, Engine.Housekeeping
print("AetherGuide reminders and housekeeping")

test("rested share of a level", function()
    eq(R.RestedPercent(250, 1000), 25, "quarter")
    eq(R.RestedPercent(0, 1000), 0, "none")
    eq(R.RestedPercent(9999, 1000), 150, "capped")
end)

test("lowest durability among worn gear", function()
    local gear = { [1] = { 50, 100 }, [5] = { 10, 80 }, [16] = { 70, 70 } }
    eq(R.LowestDurability(function(s) local g = gear[s]; if g then return g[1], g[2] end end), 13, "12.5% rounds to 13")
    eq(R.LowestDurability(function() end), nil, "nothing that wears")
end)

test("the repair line shows only when gear is low", function()
    local pct = 50
    GetInventoryItemDurability = function(slot) if slot == 1 then return pct, 100 end end
    eq(R:RepairLine(), nil, "50% is fine")
    pct = 15
    assert(R:RepairLine():find("15%", 1, true), R:RepairLine())
    pct = 0
    assert(R:RepairLine():find("broken", 1, true), R:RepairLine())
    GetInventoryItemDurability = nil
end)

test("timer warnings fire once as they're crossed", function()
    eq(#R.CrossedWarnings(400, 290), 1, "5 minutes")
    eq(R.CrossedWarnings(400, 290)[1], 300, "at 300")
    eq(#R.CrossedWarnings(290, 280), 0, "already past")
    eq(#R.CrossedWarnings(400, 50), 2, "both at once")
    eq(#R.CrossedWarnings(nil, 50), 0, "first reading")
end)

test("the timer line names the quest", function()
    GetQuestTimers = function() return 125 end
    GetQuestIndexForTimer = function() return 3 end
    GetQuestLogTitle = function() return "Bring the Head" end
    local line = R:TimerLine()
    assert(line and line:find("Bring the Head: 2m left", 1, true), tostring(line))
    GetQuestTimers = nil
end)

test("the rested line shows while leveling", function()
    GetXPExhaustion = function() return 600 end
    UnitXPMax = function() return 1200 end
    local line = R:RestedLine()
    assert(line and line:find("50%", 1, true), tostring(line))
    H.player.level = 60
    eq(R:RestedLine(), nil, "not at 60")
    H.player.level = 10
end)

test("travel time at a speed", function()
    eq(R.TravelSeconds(70, 7), 10, "10 s")
    eq(R.TravelSeconds(nil, 7), nil, "no distance")
    eq(R.TravelSeconds(70, 0), nil, "standing still has no speed")
end)

test("the time line shows only for longer trips", function()
    local d = 100
    local get = Engine.GetDistanceToStep
    Engine.GetDistanceToStep = function() return d end
    eq(R:TimeLine({}), nil, "100 yds is about 14 s: no line")
    d = 1400
    local line = R:TimeLine({})
    assert(line and line:find("3m", 1, true), tostring(line))
    Engine.GetDistanceToStep = get
end)

test("pause stops the route and auto interaction, and carries on", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 900 }), H.at("ACCEPT", { questId = 901 }) })
    Engine:SelectGuide(g.id, 1)
    Engine.slashCommands.pause.fn("")
    eq(Engine:IsPaused(), true, "paused")
    H.onQuest[900] = true
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 1, "nothing moves while paused")
    assert(Engine:GetNoteLines(g.steps[1], g, 1)[1]:find("Paused", 1, true), "the line says so")
    Engine.slashCommands.pause.fn("")
    eq(Engine:IsPaused(), false, "carried on")
    eq(H.activeIdx(), 2, "and the route caught up")
    H.onQuest[900] = nil
end)

test("edit distance", function()
    eq(HK.Distance("kitten", "sitting"), 3, "classic")
    eq(HK.Distance("why", "why"), 0, "same")
end)

test("a mistyped command gets a suggestion", function()
    local words = { "alts", "why", "perf", "travel", "minimap", "splits" }
    eq(HK.Suggest("trvel", words), "travel", "missing letter")
    eq(HK.Suggest("alt", words), "alts", "start of a word")
    eq(HK.Suggest("minimpa", words), "minimap", "swapped letters")
    eq(HK.Suggest("zzzzzz", words), nil, "nothing close")
end)

test("perf lines always say something", function()
    local lines = HK:PerfLines()
    assert(#lines >= 1, "at least one line")
end)

test("wipe asks first, then clears everything", function()
    local reloaded = false
    ReloadUI = function() reloaded = true end
    Engine.slashCommands.wipe.fn("")
    assert(AetherGuideDB ~= nil and not reloaded, "asking doesn't wipe")
    Engine.slashCommands.wipe.fn("confirm")
    assert(AetherGuideDB == nil and AetherGuideCharDB == nil and reloaded, "confirmed")
end)

H.done()
