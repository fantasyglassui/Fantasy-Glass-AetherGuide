-- Boss role cards, tank training notes, and a second walkthrough of the same
-- dungeon (the Dire Maul tribute run) staying on when you pick it.
-- Run from the repo root: lua5.1 tests/role_cards_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteNotice.lua", "Walkthrough.lua",
    "DungeonData.lua", "RoleCards.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RC, DD, WT = Engine.RoleCards, Engine.DungeonData, Engine.Walkthrough
print("AetherGuide role cards")

AetherGuideCharDB = AetherGuideCharDB or {}
local where = { inside = false, instanceId = nil }
IsInInstance = function() return where.inside, where.inside and "party" or "none" end
GetInstanceInfo = function() return "Dire Maul", "party", 1, "Normal", 5, 0, false, where.instanceId end

local function walk(id, bosses)
    local g = { id = id, title = id, kind = "walkthrough", faction = "Both", dungeon = "Dire Maul", instanceId = 429,
        bosses = bosses, steps = { { action = "TRAVEL", zoneMapId = 1444, x = 59, y = 45, optional = true, note = "In." },
                                   { action = "BOSS", bossIndex = #bosses, note = "Boss." } } }
    assert(Engine:RegisterGuide(g))
    return Engine:GetGuide(id)
end
local main = walk("pack_dc_dungeon_dire_maul", { { name = "Zevrim Thornhoof", npcId = 11490 }, { name = "King Gordok", npcId = 11501 } })
local tribute = walk("pack_dc_dungeon_dire_maul_tribute", { { name = "Guard Mol'dar", npcId = 14326 }, { name = "King Gordok", npcId = 11501 } })
AetherGuide.DungeonExtras = {
    roles = { [429] = { [11490] = { tank = "T1", healer = "H1", damage = "D1" }, [11501] = { tank = "T2", healer = "H2", damage = "D2" } } },
    tank = { [429] = { "Pull the plants with care." } },
    tankGeneral = { "Mark the kill order." },
}

test("next boss with a card", function()
    eq(RC.NextBoss(main, function() return false end), 1, "first")
    eq(RC.NextBoss(main, function(i) return i == 1 end), 2, "first is down")
    eq(RC.NextBoss(tribute, function() return false end, function(b) return RC:Card(tribute, b.npcId) ~= nil end), 2, "Mol'dar has no card")
end)

test("your role's line, and the pull plan for tanks", function()
    AetherGuideCharDB.dungeonRole = "healer"
    eq(RC:Line(main, main.steps[2]):find("H2", 1, true) ~= nil, true, "the BOSS step's boss, healer line")
    AetherGuideCharDB.dungeonRole = "tank"
    local line = RC:Line(main, main.steps[1])
    eq(line:find("T1", 1, true) ~= nil, true, "next boss for the tank")
    eq(line:find("Pull the plants", 1, true) ~= nil, true, "pull plan at the entrance")
    AetherGuideCharDB.dungeonRole = nil
    Engine:SetSetting("roleCards", false)
    eq(RC:Line(main, main.steps[1]), nil, "setting off")
    Engine:SetSetting("roleCards", true)
end)

test("a picked walkthrough of the same dungeon stays on", function()
    eq(WT:FindFor(429), main, "the main one by default")
    Engine:SelectGuide(tribute.id)
    eq(WT:FindFor(429), tribute, "the tribute run once you pick it")
    eq(WT:FindFor(36), nil, "another dungeon")
    Engine:SelectGuide(main.id)
end)

test("commands run", function()
    assert(pcall(Engine.slashCommands.bosscard.fn, ""), "no walkthrough")
    Engine:SelectGuide(main.id)
    assert(pcall(Engine.slashCommands.bosscard.fn, ""), "next")
    assert(pcall(Engine.slashCommands.bosscard.fn, "gordok"), "named")
    assert(pcall(Engine.slashCommands.bosscard.fn, "nobody"), "unknown")
    assert(pcall(Engine.slashCommands.tanktips.fn, ""), "tank tips")
end)

H.done()
