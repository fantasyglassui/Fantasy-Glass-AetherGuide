-- Raid role checklists under raid walkthroughs.
-- Run from the repo root: lua5.1 tests/raid_checklist_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "EndgameProgress.lua", "Walkthrough.lua",
    "RaidTactics.lua", "RaidChecklist.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RC = Engine.RaidChecklist
print("AetherGuide raid role checklists")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

local raid = {
    id = "endgame_raid_checktest", title = "Test raid", kind = "walkthrough", pack = "endgame", faction = "Both",
    dungeon = "Molten Core", instanceId = 409,
    bosses = {
        { name = "Lucifron", npcId = 12118, tactics = { all = "Guards first." },
          checklist = { all = { "Fire resistance on" }, tank = { "Guards apart" }, healer = { "Decurse" }, damage = { "Guards first", "Then him" } } },
        { name = "Magmadar", npcId = 11982, tactics = { all = "Fear." } },
    },
    steps = { { action = "BOSS", bossIndex = 1, note = "Lucifron." }, { action = "BOSS", bossIndex = 2, note = "Magmadar." } },
}
assert(Engine:RegisterGuide(raid))

test("lines for a role, or every role", function()
    local c = raid.bosses[1].checklist
    eq(#RC.Lines(c, "damage"), 3, "everyone plus two damage lines")
    eq(#RC.Lines(c, nil), 5, "all roles")
    eq(RC.Lines(c, "tank")[2].key, "tank1", "keys")
    local done, total = RC.Count(RC.Lines(c, "damage"), { all1 = 100, damage2 = 100 - RC.KEEP }, 200)
    eq(done, 1, "an old tick doesn't count"); eq(total, 3, "three lines")
end)

test("ticking, the note line and the ready check", function()
    AetherGuideCharDB.endgame = { role = "melee" }
    RC:Reset()
    local line = Engine:GetNoteLines(raid.steps[1], raid, 1)
    local text = table.concat(line, "\n")
    assert(text:find("Checklist for Lucifron:|r 0 of 3 ticked", 1, true), text)
    RC:Toggle(12118, "all1")
    text = table.concat(Engine:GetNoteLines(raid.steps[1], raid, 1), "\n")
    assert(text:find("1 of 3 ticked", 1, true), text)
    Engine.GetActiveGuide = function() return raid end
    local open = RC:ReadyCheck()
    eq(#open, 2, "two lines still open"); eq(open[1], "Guards first", "first open line")
    RC:Toggle(12118, "all1")
    eq(RC.Count(RC.Lines(raid.bosses[1].checklist, "damage"), RC:Ticks(12118), os.time()), 0, "untick")
end)

H.done()
