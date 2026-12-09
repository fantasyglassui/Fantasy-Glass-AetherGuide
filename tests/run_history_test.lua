-- Dungeon run history and honor per hour.
-- Run from the repo root: lua5.1 tests/run_history_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "RunHistory.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RH = Engine.RunHistory
print("AetherGuide run history")

local t = 1000
GetTime = function() return t end

test("a run is saved with its time and deaths, short visits aren't", function()
    RH:Start("The Deadmines", "party"); t = t + 30
    eq(RH:Finish(), nil, "30 seconds is a peek")
    RH:Start("The Deadmines", "party"); RH.run.deaths = 2; t = t + 1800
    local e = RH:Finish()
    eq(e.seconds, 1800, "30 minutes"); eq(e.deaths, 2, "two deaths")
end)

test("best and average per dungeon", function()
    local best, avg, n = RH.Stats({ { name = "The Deadmines", seconds = 1800 }, { name = "The Deadmines", seconds = 1200 }, { name = "Wailing Caverns", seconds = 900 } }, "deadmines")
    eq(best, 1200, "best"); eq(avg, 1500, "average"); eq(n, 2, "two runs")
    eq(RH.Stats({}, "x"), nil, "none")
end)

test("honor in a message and the ranking", function()
    eq(RH.HonorIn("Grunt dies, honorable kill Rank: Scout (Estimated Honor Points: 12)"), 12, "last number")
    local list = RH.HonorRanking({ ["Warsong Gulch"] = { honor = 600, seconds = 1800, games = 2 }, ["Arathi Basin"] = { honor = 1500, seconds = 3600, games = 2 } })
    eq(list[1].name, "Arathi Basin", "1500 an hour beats 1200"); eq(math.floor(list[2].perHour), 1200, "WSG")
end)

test("loot by link, bosses, and the run survives a reload", function()
    AetherGuideCharDB = AetherGuideCharDB or {}
    time = time or function() return 100000 end
    RH:Start("The Deadmines", "party", 36)
    RH:AddLoot("|cff1eff00|Hitem:5193::|h[Cape of the Brotherhood]|h|r", 1)
    RH:AddLoot("|cff9d9d9d|Hitem:1::|h[Junk]|h|r", 1)
    RH:BossDown("Rhahk'Zor"); RH:BossDown("Rhahk'Zor")
    eq(#RH.run.loot, 1, "only the green one kept"); eq(RH.run.items, 2, "both counted"); eq(#RH.run.bosses, 1, "boss once")
    RH.run = nil                                   -- /reload
    eq(RH:Resume("Wailing Caverns"), false, "another dungeon")
    eq(RH:Resume("The Deadmines"), true, "carried on")
    t = t + 900
    local e = RH:Finish()
    eq(e.instanceId, 36, "instance kept"); eq(e.loot[1]:find("5193") ~= nil, true, "loot kept")
    eq(AetherGuideCharDB.dungeonRunNow, nil, "saved run cleared")
    eq(RH.BestFor({ { instanceId = 36, seconds = 900 }, { instanceId = 36, seconds = 600, full = true } }, 36, true).seconds, 600, "best full clear")
end)

test("honor with decimals, brackets and queue waits", function()
    eq(RH.HonorIn("You have been awarded 12.5 honor points."), 12.5, "decimal honor")
    eq(RH.Bracket(19), "10-19", "19"); eq(RH.Bracket(60), "60", "60"); eq(RH.Bracket(45), "40-49", "45")
    -- AV: 3000 honor in an hour over 2 games but a 30-minute wait each; WSG: 1500 in an hour, no wait.
    local t = { ["Alterac Valley"] = { honor = 3000, seconds = 3600, games = 2 }, ["Warsong Gulch"] = { honor = 1500, seconds = 3600, games = 3 } }
    local list = RH.HonorRanking(t, { ["Alterac Valley"] = { seconds = 3600, count = 2 }, ["Warsong Gulch"] = { seconds = 0, count = 3 } })
    eq(math.floor(list[1].perHourWithWait), 1500, "AV counting the wait: 3000 over 2 hours")
    -- The game's live estimate wins over the saved average.
    list = RH.HonorRanking(t, { ["Alterac Valley"] = { seconds = 3600, count = 2 } }, { ["Alterac Valley"] = 60 })
    eq(list[1].name, "Alterac Valley", "a short queue now puts AV first")
end)

test("queue waits are learned from the game's queue status", function()
    local status = "queued"
    GetBattlefieldStatus = function(i) if i == 1 then return status, "Warsong Gulch" end return "none" end
    GetBattlefieldEstimatedWaitTime = function() return 120000 end
    AetherGuideCharDB = {}
    t = 5000; RH:QueueUpdate()
    eq(RH.Queues()[1].estimate, 120, "estimate in seconds")
    t = 5300; status = "confirm"; RH:QueueUpdate()
    eq(AetherGuideCharDB.bgWaits["Warsong Gulch"].seconds, 300, "waited five minutes")
    UnitLevel = function() return 19 end
    RH.bg = { name = "Warsong Gulch", started = t, honor = 400, bracket = "10-19" }; t = t + 1200
    RH:EndBattleground()
    eq(AetherGuideCharDB.honorByBracket["10-19"]["Warsong Gulch"].honor, 400, "saved in the 10-19 bracket")
    local list, mine = RH:Ranking()
    eq(mine, true, "your bracket's numbers"); eq(list[1].name, "Warsong Gulch", "WSG")
    GetBattlefieldStatus, GetBattlefieldEstimatedWaitTime = nil, nil
end)

test("commands run", function()
    assert(pcall(Engine.slashCommands.runs.fn, ""), "runs"); assert(pcall(Engine.slashCommands.runs.fn, "deadmines"), "one")
    assert(pcall(Engine.slashCommands.runs.fn, "last"), "last")
    assert(pcall(Engine.slashCommands.honor.fn, ""), "honor")
end)

H.done()
