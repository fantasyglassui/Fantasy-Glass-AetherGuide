-- Dungeon speed challenges: medals, guild times and the timer text.
-- Run from the repo root: lua5.1 tests/speed_challenge_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Comms.lua", "RunHistory.lua",
    "DungeonData.lua", "SpeedChallenge.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SC, RH = Engine.SpeedChallenge, Engine.RunHistory
print("AetherGuide speed challenges")

AetherGuideCharDB, AetherGuideDB = AetherGuideCharDB or {}, AetherGuideDB or {}
local t = 5000
GetTime = function() return t end
local par = { gold = 1200, silver = 1800, bronze = 2400 }
AetherGuide.DungeonExtras = { par = { [36] = par } }
Engine:RegisterGuide({ id = "wt_dm", title = "Deadmines", kind = "walkthrough", dungeon = "The Deadmines", instanceId = 36,
    bosses = { { name = "Rhahk'Zor", npcId = 644 } }, steps = { H.at("TRAVEL") } })

test("medals and the next target", function()
    eq(SC.Medal(1100, par), "gold", "gold"); eq(SC.Medal(1800, par), "silver", "silver on the dot")
    eq(SC.Medal(3000, par), nil, "too slow"); eq(SC.Medal(nil, par), nil, "no time")
    local m, at = SC.NextTarget(1500, par)
    eq(m, "silver", "gold is gone"); eq(at, 1800, "at 30 minutes")
end)

test("guild times keep each player's best, fastest first", function()
    local store = {}
    eq(SC.NoteTime(store, 36, "Ana", 1500), true, "first")
    eq(SC.NoteTime(store, 36, "Ana", 1700), false, "slower is ignored")
    SC.NoteTime(store, 36, "Bo", 1300)
    local list = SC.Ranking(store[36], "Me", 1400)
    eq(list[1].who, "Bo", "Bo fastest"); eq(list[2].me, true, "then me"); eq(#list, 3, "three")
    eq(SC.NoteTime(store, 36, "Cy", -5), false, "bad time")
end)

test("a full clear earns a medal and is the best", function()
    RH:Start("The Deadmines", "party", 36)
    RH.run.full = true
    t = t + 1000
    local e = RH:Finish()
    eq(e.medal, "gold", "gold medal")
    eq(RH.BestFor(AetherGuideCharDB.dungeonRuns, 36, true).seconds, 1000, "best full clear")
end)

test("guild messages", function()
    Engine.Comms:Receive("AetherGuide", "DT:36:900", "GUILD", "Ana")
    eq(AetherGuideDB.guildDungeonTimes[36].Ana.seconds, 900, "noted")
    Engine.Comms:Receive("AetherGuide", "DT:36:800", "PARTY", "Bo")
    eq(AetherGuideDB.guildDungeonTimes[36].Bo, nil, "guild only")
end)

test("timer text and commands", function()
    RH:Start("The Deadmines", "party", 36)
    t = t + 600
    eq(SC.Text():find("10:00", 1, true) ~= nil or SC.Text():find("10m", 1, true) ~= nil, true, "elapsed shown")
    local UI = dofile("tests/uistub.lua"); UI.install()
    Engine:SetSetting("speedTimer", true); assert(pcall(SC.Refresh, SC), "refresh on")
    eq(UI.shown(_G.AetherGuideSpeedTimer), true, "timer shown")
    Engine:SetSetting("speedTimer", false); assert(pcall(SC.Refresh, SC), "refresh off")
    RH.run = nil
    for _, a in ipairs({ "", "deadmines", "nowhere" }) do assert(pcall(Engine.slashCommands.medals.fn, a), "medals " .. a) end
end)

H.done()
