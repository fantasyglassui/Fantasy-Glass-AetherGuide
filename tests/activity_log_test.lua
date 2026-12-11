-- 6.0 phase 8 (ActivityLog.lua, AdventureStats.lua): the adventure log and
-- the gameplay analytics read from it.
-- Run from the repo root: lua5.1 tests/activity_log_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Dates.lua", "Pace.lua", "Planner.lua",
    "ActivityLog.lua", "AdventureStats.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local AL, S = Engine.ActivityLog, Engine.AdventureStats
print("AetherGuide adventure log")

local function freshLog()
    AetherGuideCharDB = AetherGuideCharDB or {}
    AetherGuideCharDB.adventureLog = nil
    return AL.Log()
end
local DAY = 86400
local NOW = os.time({ year = 2026, month = 12, day = 10, hour = 15 })
AL.now = function() return NOW end

test("time is split into combat, travel, questing and idle", function()
    eq(AL.Classify({ combat = true, taxi = true }), "combat", "fighting wins")
    eq(AL.Classify({ taxi = true }), "travel", "a flight path")
    eq(AL.Classify({ away = true }), "idle", "away")
    eq(AL.Classify({ yards = 20, dt = 2, sinceAction = 5 }), "questing", "moving between quest monsters")
    eq(AL.Classify({ yards = 20, dt = 2, sinceAction = 40 }), "travel", "moving with nothing done for a while")
    eq(AL.Classify({ yards = 0, dt = 2, sinceAction = 60 }), "questing", "standing at a quest giver")
    eq(AL.Classify({ yards = 0, dt = 2, sinceAction = 200 }), "idle", "standing with nothing done")
end)

test("nothing is logged or saved while the log is off", function()
    AetherGuideCharDB.adventureLog = nil
    Engine:SetSetting("adventureLogging", false)
    eq(Engine:LogActivity("closecall", 1, "x"), false, "off")
    eq(AetherGuideCharDB.adventureLog, nil, "no saved table")
    eq(#S:StatusLines(), 1, "status says it's off")
    eq(S:LastPlayedLine(NOW), nil, "no last played line")
    eq(AetherGuideCharDB.adventureLog, nil, "reports don't make one")
    eq(#S.HomeItems(), 1, "the home offers to turn it on")
end)

test("other features log their own events through the shared API", function()
    Engine:SetSetting("adventureLogging", true)
    local log = freshLog()
    eq(Engine:LogActivity("closecall", 3, "Hogger"), true, "logged")
    eq(Engine:LogActivity("closecall", 2), true, "again")
    eq(Engine:LogActivity("bad kind!", 1), false, "not a word")
    eq(Engine:LogActivity("quest", 176), true, "a known kind")
    local d = log.days[AL.DayKey(NOW)]
    eq(d.extra.closecall.n, 2, "counted"); eq(d.extra.closecall.v, 5, "summed")
    eq(d.quests, 1, "known kinds go in the roll-up")
    eq(log.events[1].info, "Hogger", "info kept")
    eq(Engine:LogActivity("death", nil, ("x"):rep(200)), true, "long info")
    eq(#log.events[#log.events].info, AL.INFO_LEN, "info cut short")
    for i = 1, AL.KEEP_EVENTS + 20 do Engine:LogActivity("tick", i) end
    eq(#log.events, AL.KEEP_EVENTS, "events capped")
    eq(log.events[#log.events].value, AL.KEEP_EVENTS + 20, "newest kept")
    Engine:SetSetting("adventureLogging", false)
    eq(Engine:LogActivity("closecall", 1), false, "off again")
end)

test("days are capped and old days keep only their numbers", function()
    local log = freshLog()
    for i = AL.KEEP_DAYS + 9, 0, -1 do
        local d = AL.Day(log, NOW - i * DAY)
        AL.AddTime(log, d, "travel", 10, { zone = 1429, guide = "g1" }, 2026)
        AL.AddTime(log, d, "questing", 5, { zone = 1430 }, 2026)
        for z = 1, 6 do AL.AddTime(log, d, "questing", z, { zone = 2000 + z }, 2026) end
    end
    local n = 0
    for _ in pairs(log.days) do n = n + 1 end
    eq(n, AL.KEEP_DAYS, "days capped")
    local old = log.days[AL.DayKey(NOW - 100 * DAY)]
    eq(old.zones, nil, "old day: no zones"); eq(old.play, 36, "old day: numbers kept")
    local recent = log.days[AL.DayKey(NOW - 2 * DAY)]
    local zn = 0
    for _ in pairs(recent.zones) do zn = zn + 1 end
    eq(zn, AL.KEEP_ZONES, "a finished day keeps its top zones")
    eq(recent.zones["1429"], 10, "the biggest stays")
    local today = log.days[AL.DayKey(NOW)]
    zn = 0
    for _ in pairs(today.zones) do zn = zn + 1 end
    eq(zn, 8, "today grows freely")
    eq(today.guides.g1.s, 10, "guide time")
    eq(today.travelZones["1429"], 10, "travel by zone")
end)

test("XP is counted across level-ups and kill XP is read from chat", function()
    eq(AL.XPGained({ level = 5, xp = 100, max = 2800 }, { level = 5, xp = 400, max = 2800 }), 300, "same level")
    eq(AL.XPGained({ level = 5, xp = 2700, max = 2800 }, { level = 7, xp = 50, max = 4500 }, function() return 3600 end),
        100 + 3600 + 50, "two levels")
    eq(AL.XPGained({ level = 6, xp = 10 }, { level = 5, xp = 0 }), 0, "never negative")
    COMBATLOG_XPGAIN_FIRSTPERSON = "%s dies, you gain %d experience."
    COMBATLOG_XPGAIN_EXHAUSTION1 = "%s dies, you gain %d experience. (%s exp %s bonus)"
    local xp, killed = AL.ParseKillXP("Kobold Vermin dies, you gain 45 experience. (+22 exp Rested bonus)")
    eq(xp, 45, "rested line"); eq(killed, true, "a kill")
    eq(AL.ParseKillXP("Defias Thug dies, you gain 120 experience."), 120, "plain line")
    eq(AL.ParseKillXP("hello"), nil, "not an XP line")
end)

test("sums, comparisons and the forecast", function()
    local days = {
        [20261208] = { play = 3600, idle = 600, travel = 900, combat = 900, questing = 1200, xp = 6000, questXP = 4000, killXP = 1500, quests = 8 },
        [20261209] = { play = 1800, xp = 3000, quests = 2, goldIn = 500, goldOut = 100 },
    }
    local t = S.Sum(days, 20261201, 20261231)
    eq(t.play, 5400, "play"); eq(t.active, 4800, "active leaves idle out"); eq(t.days, 2, "days")
    eq(t.otherXP, 3500, "other XP is what's left"); eq(math.floor(t.rate), 6750, "XP an hour of active play")
    eq(S.Sum(days, 20261209, 20261209).quests, 2, "a range")
    local pct, word = S.Compare(30, 40, false)
    eq(pct, 33, "fewer seconds a step is faster"); assert(word:find("faster"), word)
    eq(select(2, S.Compare(105, 100, true)), "about your usual pace", "close is the same")
    assert(select(2, S.Compare(50, 100, true)):find("slower"), "half the XP is slower")
    eq(S.Compare(nil, 3), nil, "nothing to compare")
    local f = S.ForecastFrom(20000, 10000, 3600, 1000)
    eq(f.seconds, 7200, "two hours"); eq(f.days, 2, "two days at an hour a day"); eq(f.at, 1000 + DAY, "the second day")
    eq(S.ForecastFrom(0, 1).seconds, 0, "already there"); eq(S.ForecastFrom(10, nil), nil, "no pace")
    eq(S.ForecastFrom(10, 100, nil).at, nil, "no day without a daily habit")
    eq(select(2, S.BestDay(days, "quests")), 20261208, "best day")
    eq(select(2, S.BestDay(days, S.Net)), 20261209, "best gold day")
    eq(S.BestDay(days, "quests", 20261208), 2, "except a day")
end)

test("new records are announced once a day, only with days to beat", function()
    local log = freshLog()
    local today = AL.DayKey(NOW)
    log.days[today] = { quests = 12, xp = 100 }
    log.days[AL.DayKey(NOW - DAY)] = { quests = 5, xp = 900 }
    eq(#S.NewRecords(log, today), 0, "too few days")
    log.days[AL.DayKey(NOW - 2 * DAY)] = { quests = 7, xp = 50 }
    local news = S.NewRecords(log, today)
    eq(#news, 1, "one record"); eq(news[1].kind, "quests", "most quests")
    eq(#S.NewRecords(log, today), 0, "once a day")
end)

test("the reports read the log", function()
    Engine:SetSetting("adventureLogging", true)
    local log = freshLog()
    for i = 0, 9 do
        local t = NOW - i * DAY
        local d = AL.Day(log, t)
        AL.AddTime(log, d, "questing", 1800, { zone = 1429, guide = "g1" }, 2026)
        AL.AddTime(log, d, "travel", 900, { zone = 1436, flight = i % 2 == 0 }, 2026)
        AL.AddTime(log, d, "idle", 300, {}, 2026)
        d.xp, d.questXP, d.killXP, d.kills, d.goldIn = 9000 + i, 6000, 2500, 25, 3000
        d.firstLevel, d.lastLevel = 20, 21
        d.guides.g1.x = 9000
        AL.Record(log, t, "quest", 100 + i)
        AL.Record(log, t, "level", 21)
    end
    AL.Record(log, NOW, "death", nil, "Westfall")
    local tl = S:TimelineLines(2)
    assert(#tl >= 4, "two days and their events")
    assert(tl[2]:find("Died in Westfall", 1, true), tl[2])
    local xp = table.concat(S:XPLines(), "\n")
    assert(xp:find("XP an hour", 1, true) and xp:find("quests", 1, true), xp)
    local tr = table.concat(S:TravelLines(), "\n")
    assert(tr:find("traveling of", 1, true) and tr:find("On flights", 1, true), tr)
    eq(#S:WeekLines(0) > 0, true, "this week")
    local yr = table.concat(S:YearLines(2026), "\n")
    assert(yr:find("Your 2026", 1, true) and yr:find("Busiest month", 1, true), yr)
    assert(table.concat(S:RecordLines(), "\n"):find("Most quests in a day", 1, true), "records")
    assert(S:LastPlayedLine(NOW):find("Last time you played", 1, true), "welcome back line")
    eq(S.XPPace("g1") ~= nil, true, "XP pace on a guide")
    assert(#S.HomeItems() >= 5, "the dashboard row")
    eq(S.DefaultTarget(23), 30, "next ten levels")
    local f = S:Forecast(30)
    assert(f.seconds and f.at, "a forecast with a day")
    assert(S:ForecastLines(30)[1]:find("Level 30", 1, true), "forecast line")
end)

test("the pace log compares a guide with your usual", function()
    AetherGuideDB.paceLog = {
        g1 = { ["1429"] = { seconds = 600, steps = 20 } },
        g2 = { ["1"] = { seconds = 2400, steps = 40 } },
    }
    local here, usual, n = S.StepPace("g1")
    eq(here, 30, "here"); eq(usual, 60, "usual"); eq(n, 20, "steps")
    eq(S.StepPace("g3"), nil, "not enough steps")
    local lines = S:PaceLines({ id = "g1", title = "Test", steps = {} })
    assert(lines[2]:find("100% faster", 1, true), lines[2])
end)

test("the tick counts seconds while the log is on", function()
    Engine:SetSetting("adventureLogging", true)
    local log = freshLog()
    AL.session = nil
    AL.last = {}
    local clock, x = 100, 0
    AL.clock = function() return clock end
    Engine.GetPlayerWorldPos = function() return 1, x, 0 end
    AL:Tick()
    clock = 102; x = 20; AL.lastAction = 0
    AL:Tick()
    local d = log.days[AL.DayKey(NOW)]
    eq(d.travel, 2, "moving with nothing done is travel")
    clock = 104; AL:Acted()
    AL:Tick()
    eq(d.questing, 2, "standing just after doing something is questing")
    eq(d.play, 4, "play")
    eq(AL.session.play, 4, "the session too")
    clock = 500
    AL:Tick()
    eq(d.play, 4 + AL.MAX_DT, "no catch-up after a long pause")
    fire("PLAYER_LEVEL_UP", 11)
    eq(d.levels, 1, "game events reach the log")
    Engine:SetSetting("adventureLogging", false)
    fire("PLAYER_LEVEL_UP", 12)
    eq(d.levels, 1, "not after it's off")
end)

H.done()
