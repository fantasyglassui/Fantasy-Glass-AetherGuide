-- Dungeon master: level 60 notes under a walkthrough and /ag master (DungeonMaster.lua, 4.5).
-- Run from the repo root: lua5.1 tests/dungeon_master_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteNotice.lua", "Walkthrough.lua",
    "DungeonData.lua", "RoleCards.lua", "DungeonMaster.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local DM = Engine.DungeonMaster
print("AetherGuide dungeon master")

AetherGuideCharDB = AetherGuideCharDB or {}
IsInInstance = function() return false, "none" end
local level = 60
UnitLevel = function() return level end

local g = { id = "pack_dc_dungeon_test", title = "Test", kind = "walkthrough", faction = "Both", dungeon = "The Deadmines",
    instanceId = 36, bosses = { { name = "Edwin VanCleef", npcId = 639 } },
    steps = { { action = "TRAVEL", zoneMapId = 1436, x = 42, y = 71, optional = true, note = "In." },
              { action = "BOSS", bossIndex = 1, note = "Boss." } } }
assert(Engine:RegisterGuide(g))
g = Engine:GetGuide(g.id)
AetherGuide.DungeonExtras = {
    master = { [36] = { level = 21, solo = "easy", lines = { "Solo it.", "Worth killing: Edwin VanCleef (quest)." } } },
    masterGeneral = { "Pull casters around a corner." },
    masterSolo = { WARRIOR = "Whirlwind packs." },
}

test("the line at 60 on the first step only", function()
    local line = DM:Line(g, g.steps[1], 60)
    eq(line ~= nil and line:find("Worth killing", 1, true) ~= nil, true, "shown at 60")
    eq(DM:Line(g, g.steps[1], 40), nil, "not at 40")
    eq(DM:Line(g, g.steps[2], 60), nil, "not on the boss step")
    Engine:SetSetting("dungeonMaster", false)
    eq(DM:Line(g, g.steps[1], 60), nil, "setting off")
    Engine:SetSetting("dungeonMaster", true)
end)

test("no notes for another dungeon", function()
    eq(DM:Notes({ instanceId = 999 }), nil, "none")
end)

test("command runs", function()
    assert(pcall(Engine.slashCommands.master.fn, ""), "no walkthrough")
    Engine:SelectGuide(g.id)
    assert(pcall(Engine.slashCommands.master.fn, ""), "on the walkthrough")
end)

H.done()
