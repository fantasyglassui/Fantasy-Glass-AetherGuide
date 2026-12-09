-- Dungeon set collector.
-- Run from the repo root: lua5.1 tests/dungeon_sets_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DungeonData.lua", "DungeonSets.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local DS = Engine.DungeonSets
print("AetherGuide dungeon set collector")

local set = { name = "Battlegear of Valor", items = {
    { id = 1, sources = { { 289, 10506 } } },               -- Scholomance boss
    { id = 2, sources = { { 329, 10440 }, { 289, 0 } } },   -- Stratholme boss or Scholomance trash
    { id = 3, sources = { { 289, 1853 } } },                -- Scholomance boss
    { id = 4, sources = { { 229, 9568 } } },                -- Blackrock Spire
    { id = 5, sources = {} },                               -- not a dungeon drop
    { id = 6, sources = { { 229, 9568 } } },
} }

test("the dungeon with the most missing pieces comes first", function()
    local order, none = DS.FarmOrder(set, function() return false end)
    eq(order[1].iid, 289, "Scholomance holds three"); eq(#order[1].pieces, 3, "three pieces")
    eq(order[1].pieces[3].npc, 0, "trash drops last")
    eq(order[2].iid, 229, "then Blackrock Spire"); eq(#order, 2, "two stops")
    eq(none[1], 5, "no dungeon for piece 5")
end)

test("pieces you have are left out", function()
    local order = DS.FarmOrder(set, function(id) return id == 1 or id == 3 end)
    eq(order[1].iid, 229, "Blackrock Spire now has more")
    eq(order[2].iid, 289, "then Scholomance for piece 2"); eq(order[2].pieces[1].npc, 0, "its trash source")
end)

test("owned counts bags and bank", function()
    H.items[16731] = 1
    eq(DS.Owned(16731), true, "in bags"); eq(DS.Owned(16730), false, "not there")
end)

test("command runs with and without the pack", function()
    assert(pcall(Engine.slashCommands.dungeonset.fn, ""), "no pack")
    AetherGuide.DungeonExtras = { sets = { WARRIOR = set, MAGE = { name = "M", items = { { id = 16731, sources = {} } } } }, loot = {} }
    assert(pcall(Engine.slashCommands.dungeonset.fn, ""), "warrior")
    assert(pcall(Engine.slashCommands.dungeonset.fn, "mage"), "mage, complete")
    assert(pcall(Engine.slashCommands.dungeonset.fn, "bard"), "unknown")
end)

H.done()
