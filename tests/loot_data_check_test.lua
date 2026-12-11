-- 6.0 final #22: the boss loot and mechanic record check (DungeonLoot.Check), each
-- record's source, and the engine's cross-checked drops merged with the pack's.
-- tools/pack_data_check.lua runs the same check on the content packs.
-- Run from the repo root: lua5.1 tests/loot_data_check_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DungeonData.lua", "DungeonAtlas.lua", "DungeonLoot.lua", "ProfessionData.lua", "EngineeringAudit.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local DA, DL, PD = Engine.DungeonAtlas, Engine.DungeonLoot, Engine.ProfData
print("AetherGuide data check: boss loot and mechanics")

local function has(list, text)
    for _, line in ipairs(list) do if line:find(text, 1, true) then return line end end
    return nil
end

local function Guide()
    return { id = "wt", kind = "walkthrough", dungeon = "Test Keep", instanceId = 900, mapIds = { 310, 311 },
        entrance = { zoneMapId = 1421, x = 44, y = 67 },
        bosses = { { name = "Rethilgore", npcId = 1 }, { name = "Arugal", npcId = 2 } },
        steps = {
            { action = "TRAVEL", zoneMapId = 1421, x = 44, y = 67, dungeon = "Test Keep" },
            { action = "BOSS", bossIndex = 1, zoneMapId = 310, x = 66.4, y = 72.2, dungeon = "Test Keep" },
            { action = "TRAVEL", zoneMapId = 311, x = 50, y = 50, dungeon = "Test Keep" },
        } }
end
local function Floors()
    return { [900] = { { name = "Test Keep", approximate = false, floors = {
        { id = 310, name = "Courtyard", paths = { { "main", 696, 600, 680, 595, 669, 567 } },
          stops = { { "Rethilgore", "boss", 664, 722 } } },
        { id = 311, name = "Hall", paths = { { "side", 10, 10, 20, 20 } }, stops = { { "Arugal", "boss", 500, 500 } } },
    } } } }
end

---------------------------------------------------------------------------
-- #22 loot and mechanics
---------------------------------------------------------------------------

test("every record in the engine's loot table has a source and is well formed", function()
    local r = DL.Check({}, {})
    eq(#r.problems, 0, "problems: " .. table.concat(r.problems, "; "))
    assert(r.records >= 50, "records: " .. r.records)
end)

test("the engine's table has the cross-checked drops of the alias bosses", function()
    eq(DL.references[2959][246016][1], 273043, "Arcanic Enigma")
    eq(DL.references[2970][260274][1], 274608, "Min'loth")
    eq(DL.references[2999][250660][1], 271204, "The Baron")
    eq(DL.references[3039][259281][1], 275001, "War Handler Ashka")
    eq(DL.references[3039][258968][1], 275009, "Overlord Mugg")
    eq(DL.references[3001][261993][1], 280026, "King Op")
    local s = DL.SourcesFor(3039, 258968, nil, false)
    assert(has(s, "foreverquestlog.com/npcs/258968"), table.concat(s, ", "))
    s = DL.SourcesFor(3039, 258966, nil, false)
    assert(has(s, "foreverwiki.net/dungeons/kroldok-stronghold"), "the dungeon's sources")
end)

test("a record with no source, a boss not in the roster, a bad item or a card without a line is a problem", function()
    local guides = { [900] = Guide() }
    local own = { [900] = { [1] = { 10, 10 }, [7] = { -1 } } }
    local extras = { roles = { [900] = { [1] = { tank = "t", healer = "h" } } } }
    local r = DL.Check(guides, { own = own, sources = {}, extras = extras })
    assert(has(r.problems, "boss 1: the record has no source"), table.concat(r.problems, "; "))
    assert(has(r.problems, "boss 7: not in the walkthrough's roster"), "roster")
    assert(has(r.problems, "item 10 is listed twice"), "twice")
    assert(has(r.problems, "item -1 isn't an item ID"), "bad id")
    assert(has(r.problems, "(card): no damage line"), "card line")
    assert(has(r.missing, "Arugal has no listed drop"), table.concat(r.missing, "; "))
    assert(has(r.missing, "Arugal has no role card or tactics"), "no card")
    eq(has(r.missing, "Rethilgore has no role card"), nil, "Rethilgore has a card")
    local ok = DL.Check(guides, { own = { [900] = { [1] = { 10 } } }, sources = { [900] = { "https://example.test/keep" } },
        pack = { [900] = { [2] = { 11 } } } })
    eq(#ok.problems, 0, "sourced records: " .. table.concat(ok.problems, "; "))
    eq(ok.listed, 2, "both bosses have a listed drop")
end)

test("raid tactics count as a boss's mechanics and need a line for everyone", function()
    local g = Guide()
    g.bosses[1].tactics = { all = "Spread out.", tank = "Face him away." }
    g.bosses[2].tactics = { tank = "x" }
    local r = DL.Check({ [900] = g }, {})
    eq(r.cards, 2, "two with tactics")
    assert(has(r.problems, "Arugal's tactics have no line for everyone"), table.concat(r.problems, "; "))
end)

test("the loot panel lists the pack's and the engine's drops together, with where they're from", function()
    Engine.DungeonLootReference = { [3039] = { [258968] = { 275009, 999001 } } }
    local g = { id = "kd", instanceId = 3039, bosses = { { name = "Overlord Mugg", npcId = 258968 }, { name = "Slavecrusher Grox", npcId = 258966 } } }
    local rows = {}
    DL:AddRows(rows, g)
    assert(rows[1].text:find("2 items", 1, true), rows[1].text)
    assert(rows[1].tooltip and rows[1].tooltip:find("Dungeons and classes pack", 1, true), tostring(rows[1].tooltip))
    assert(rows[1].tooltip:find("foreverquestlog", 1, true), rows[1].tooltip)
    assert(rows[2].text:find("1 items", 1, true), "the engine's own drop still shows with the pack loaded: " .. rows[2].text)
    eq(DL:Coverage(g).reference, 2, "both reference-backed")
    Engine.DungeonLootReference = nil
end)

H.done()
