-- Raid tactics by role, world boss sightings and quests learned in game (4.0).
-- Run from the repo root: lua5.1 tests/endgame_raids_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "EndgameProgress.lua", "Walkthrough.lua",
    "DungeonLoot.lua", "RaidTactics.lua", "WorldBosses.lua", "QuestLearn.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local RT, WB, QL = Engine.RaidTactics, Engine.WorldBosses, Engine.QuestLearn
print("AetherGuide raid tactics, world bosses and learned quests")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

local raid = {
    id = "endgame_raid_test", title = "Test raid walkthrough", kind = "walkthrough", pack = "endgame", faction = "Both",
    dungeon = "Molten Core", instanceId = 409, mapIds = { 232 },
    bosses = {
        { name = "Lucifron", npcId = 12118, loot = { 16800, 16805 },
          tactics = { all = "Kill the guards first.", tank = "Tank the guards apart.", damage = "Guards, then him." } },
        { name = "Magmadar", npcId = 11982, tactics = { all = "He fears.", healer = "Move out of lava." } },
    },
    tips = { { text = "Fire resistance helps." }, { text = "Decurse key.", role = "healer" } },
    steps = {
        { action = "TRAVEL", zoneMapId = 1427, x = 34.8, y = 85.3, optional = true, note = "Entrance." },
        { action = "BOSS", bossIndex = 1, note = "Lucifron." },
        { action = "BOSS", bossIndex = 2, note = "Magmadar." },
    },
}
assert(Engine:RegisterGuide(raid))

test("the role comes from /ag endgame role; damage classes count as damage", function()
    AetherGuideCharDB.endgame = { role = "tank" }
    eq(RT:Role(), "tank", "set")
    AetherGuideCharDB.endgame = { role = "caster" }
    eq(RT:Role(), "damage", "caster is damage")
    AetherGuideCharDB.endgame = {}
    player.class = "MAGE"
    eq(RT:Role(), "damage", "mage")
    player.class = "PALADIN"
    eq(RT:Role(), nil, "paladin could be anything")
end)

test("role tips show for that role, or for everyone while the role isn't known", function()
    AetherGuideCharDB.endgame = { role = "tank" }
    eq(RT:TipFits({ text = "x", role = "healer" }), false, "healer tip for a tank")
    eq(RT:TipFits({ text = "x" }), true, "tip for all")
    eq(RT:TipFits("plain"), true, "plain string")
    AetherGuideCharDB.endgame = {}
    player.class = "DRUID"
    eq(RT:TipFits({ text = "x", role = "healer" }), true, "unknown role sees all")
end)

test("under a boss step: your role's line; elsewhere: the next boss", function()
    AetherGuideCharDB.endgame = { role = "tank" }
    local line = RT:Lines(raid, raid.steps[2])
    assert(line and line:find("Tank the guards apart.", 1, true), tostring(line))
    assert(not line:find("Kill the guards first.", 1, true), "the note already has the general line")
    line = RT:Lines(raid, raid.steps[1])
    assert(line and line:find("Lucifron", 1, true) and line:find("Kill the guards first.", 1, true), tostring(line))
    AetherGuideCharDB.endgame = { role = "healer" }
    eq(RT:Lines(raid, raid.steps[2]), nil, "no healer line for Lucifron")
    AetherGuideCharDB.endgame = {}
    player.class = "SHAMAN"
    line = RT:Lines(raid, raid.steps[2])
    assert(line and line:find("/ag endgame role", 1, true), "asks for a role")
    eq(RT:Lines({ kind = "endgame", bosses = raid.bosses }, raid.steps[2]), nil, "walkthroughs only")
end)

test("a boss's listed loot comes from the guide when the reference has none", function()
    local rows = {}
    Engine.DungeonLoot:AddRows(rows, raid)
    assert(#rows >= 2, "a row per boss")
    assert(not rows[1].text:find("no listed drops", 1, true), rows[1].text)
    assert(rows[2].text:find("no listed drops", 1, true), rows[2].text)
end)

local wbGuide = { id = "endgame_world_bosses_test", title = "World bosses", pack = "endgame", faction = "Both",
    worldBosses = { { npcId = 6109, name = "Azuregos" } },
    steps = { { action = "CHECKLIST", npcId = 6109, zoneMapId = 1447, x = 53.3, y = 80.4, note = "Azuregos." } } }
assert(Engine:RegisterGuide(wbGuide))

test("world boss sightings are saved for listed bosses only, and shown on their steps", function()
    eq(WB:Watched()[6109], "Azuregos", "watched")
    eq(WB:Record(12397, "seen", 100), false, "not listed")
    assert(WB:Line(6109, 100):find("haven't seen", 1, true), "nothing yet")
    eq(WB:Record(6109, "seen", 1000), true, "seen")
    eq(WB:Record(6109, "killed", 1000 + 3600), true, "killed")
    local line = WB:Line(6109, 1000 + 2 * 86400)
    assert(line:find("seen alive 2 days ago", 1, true) and line:find("seen killed 1 days ago", 1, true), line)
    eq(WB.Ago(30), "just now", "now"); eq(WB.Ago(600), "10 minutes", "minutes")
    eq(AetherGuideDB.worldBossLog[6109].seen, 1000, "saved for the account")
end)

test("a reputation gain right after a turn-in is saved for that quest", function()
    eq(QL:ParseGain("Your Guardians of Hyjal reputation has increased by 250."), "Guardians of Hyjal", "parsed")
    eq(select(2, QL:ParseGain("Your Guardians of Hyjal reputation has increased by 250.")), 250, "amount")
    eq(QL:ParseGain("You feel rested."), nil, "other lines")
    QL:TurnedIn(9001, 10)
    eq(QL:Gain("Your Guardians of Hyjal reputation has increased by 250.", 11), true, "counted")
    eq(QL:Gain("Your Darnassus reputation has increased by 10.", 20), false, "too late")
    QL:MarkDaily(9001)
    local line = QL:Line(9001)
    assert(line and line:find("daily", 1, true) and line:find("+250 Guardians of Hyjal", 1, true), tostring(line))
    eq(QL:Line(9002), nil, "nothing learned")
    QL:TurnedIn(9003, 30, 12345, 60)
    local money, level = QL:Money(9003)
    eq(money, 12345, "money paid"); eq(level, 60, "at 60")
    assert(QL:Line(9003):find("60", 1, true), "money line")
    QL:TurnedIn(9004, 31, 0, 60)
    eq(QL:Money(9004), nil, "no money, nothing saved")
end)

H.done()
