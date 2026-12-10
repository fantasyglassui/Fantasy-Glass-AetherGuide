-- Rotation cards and macro sets (ClassCards.lua, 4.5).
-- Run from the repo root: lua5.1 tests/class_cards_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PackData.lua", "ClassCards.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local CC = Engine.ClassCards
print("AetherGuide class cards")

local level, class = 30, "WARRIOR"
UnitLevel = function() return level end
UnitClass = function() return "Warrior", class end
local known = { [78] = true, [12294] = false, [5308] = false }
IsPlayerSpell = function(id) return known[id] or false end
GetSpellInfo = function(id) if id == 78 then return "Heldenhafter Stoß" end return nil end

local WAR = {
    spells = { ["Heroic Strike"] = { 78, 1 }, ["Mortal Strike"] = { 12294, 40, 1 }, ["Execute"] = { 5308, 24 } },
    rotations = {
        { lo = 1, hi = 19, lines = { "Heroic Strike." }, spells = { "Heroic Strike" } },
        { spec = "arms", specName = "Arms", lo = 20, hi = 39, lines = { "Execute under 20%." }, spells = { "Execute" } },
        { spec = "arms", specName = "Arms", lo = 40, hi = 60, lines = { "Mortal Strike." }, spells = { "Mortal Strike" } },
        { spec = "fury", specName = "Fury", lo = 20, hi = 39, lines = { "Heroic Strike." }, spells = { "Heroic Strike" } },
    },
    macros = { { name = "Strike", body = "/cast Heroic Strike\n/p Hit %t.", what = "Hits.", spells = { "Heroic Strike" } } },
}
AetherGuide:RegisterPackData("classCards", { WARRIOR = WAR, ALL = { macros = { { name = "Assist tank", body = "/assist TankName", what = "x" } } } })

test("the card for spec and level", function()
    eq(CC.Pick(WAR, nil, 5).lo, 1, "under 20: the class card")
    eq(CC.Pick(WAR, "fury", 25).spec, "fury", "the spec's card")
    eq(CC.Pick(WAR, nil, 25).spec, "arms", "no spec: the first")
    eq(CC.Pick(WAR, "fury", 45).spec, "fury", "past the spec's last card: its highest")
    eq(CC.Pick(WAR, "arms", 45).lo, 40, "arms at 45")
    eq(CC.Pick(nil, "arms", 45), nil, "no data")
end)

test("spells you haven't learned are listed", function()
    local m = CC.Missing(WAR, { "Heroic Strike", "Mortal Strike", "Execute" })
    eq(#m, 2, "two missing")
    eq(m[1], "Mortal Strike (talent)", "talent")
    eq(m[2], "Execute (level 24)", "trainer level")
    local lines = CC:CardLines(WAR, CC.Pick(WAR, "arms", 45))
    eq(lines[1], "Arms, levels 40-60", "heading")
    eq(lines[#lines]:find("Mortal Strike", 1, true) ~= nil, true, "not learned line")
end)

test("macros use the game's spell names", function()
    local body = CC.LocalBody(WAR, WAR.macros[1])
    eq(body, "/cast Heldenhafter Stoß\n/p Hit %t.", "localized")
    local list = CC:Macros()
    eq(#list, 2, "class macro and the one for everyone")
    eq(list[2].body, "/assist TankName", "everyone's")
end)

test("commands run", function()
    assert(pcall(Engine.slashCommands.rotation.fn, ""), "rotation")
    assert(pcall(Engine.slashCommands.rotation.fn, "fury"), "by spec")
    assert(pcall(Engine.slashCommands.rotation.fn, "nope"), "unknown spec")
    assert(pcall(Engine.slashCommands.macros.fn, ""), "macros")
    class = "MAGE"
    assert(pcall(Engine.slashCommands.rotation.fn, ""), "class without cards")
end)

H.done()
