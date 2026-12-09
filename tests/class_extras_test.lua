-- Class extras: weapon skills, Hardcore escape hints and pet taming tooltips.
-- Run from the repo root: lua5.1 tests/class_extras_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "WeaponSkills.lua", "EscapeHints.lua", "TameInfo.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local W, EH, T = Engine.WeaponSkills, Engine.EscapeHints, Engine.TameInfo
print("AetherGuide class extras")

local rows = {
    { name = "Class Skills", isHeader = true },
    { name = "Arms", rank = 1, max = 1 },
    { name = "Weapon Skills", isHeader = true },
    { name = "Swords", rank = 150, max = 150 },
    { name = "Daggers", rank = 40, max = 150 },
    { name = "Bows", rank = 120, max = 150 },
    { name = "Professions", isHeader = true },
    { name = "Mining", rank = 50, max = 75 },
}

test("weapon skills come from under the weapon header, furthest from the cap first", function()
    local s = W.Parse(rows, "Weapon Skills")
    eq(#s, 3, "three weapons, not Arms or Mining")
    eq(s[1].name, "Daggers", "furthest under first")
    eq(s[3].name, "Swords", "at the cap last")
end)

test("a weapon master step says what you have and what you don't", function()
    GetNumSkillLines = function() return #rows end
    GetSkillLineInfo = function(i) local r = rows[i]; return r.name, r.isHeader, true, r.rank, 0, 0, r.max end
    local line = W:NoteLine({ weaponSkills = { "Daggers", "Polearms" } })
    assert(line:find("Daggers 40/150", 1, true), line)
    assert(line:find("Polearms", 1, true), line)
    eq(W:NoteLine({}), nil, "no line on other steps")
    assert(pcall(Engine.slashCommands.weapons.fn, ""), "/ag weapons runs")
end)

test("the health watch hints once per drop, only in a fight", function()
    local w, show = EH.Watch(false, 0.3, false)
    eq(show, false, "not fighting")
    w, show = EH.Watch(false, 0.3, true)
    eq(show, true, "low in a fight"); eq(w, true, "remembered")
    w, show = EH.Watch(w, 0.2, true)
    eq(show, false, "once per drop")
    w, show = EH.Watch(w, 0.7, true)
    eq(w, false, "safe again")
end)

local escapes = {
    { level = 22, spellId = 1856, name = "Vanish", when = "Walk away." },
    { level = 10, spellId = 2983, name = "Sprint", when = "Run." },
    { level = 8, spellId = 5277, name = "Evasion", when = "Dodge." },
    { level = 1, spellId = 20549, name = "War Stomp", race = "Tauren", when = "Stun." },
    { itemId = 2459, name = "Swiftness Potion", when = "Run faster." },
}

test("only escapes you know, are ready, fit your level and race", function()
    local known = { [1856] = true, [2983] = true, [5277] = true, [20549] = true }
    local cd = { [2983] = { 100, 300 } }
    IsPlayerSpell = function(id) return known[id] end
    GetSpellCooldown = function(id) local c = cd[id]; if c then return c[1], c[2] end return 0, 0 end
    local ok, have = EH.State(escapes[1], 20, "Human")
    eq(have, false, "Vanish needs 22"); eq(ok, false, "not usable at 20")
    ok = EH.State(escapes[2], 30, "Human")
    eq(ok, false, "Sprint on cooldown")
    ok = EH.State(escapes[4], 30, "Human")
    eq(ok, false, "War Stomp is for Tauren")
    ok = EH.State(escapes[5], 30, "Human")
    eq(ok, false, "no potion in bags")
    local ready = EH:Ready(escapes)
    eq(#ready, 1, "at level 10 only Evasion is known and ready"); eq(ready[1].name, "Evasion", "Evasion")
end)

test("the hint names the ready escapes from the loaded guide", function()
    H.player.class, H.player.level = "ROGUE", 30
    UnitClass = function() return "Rogue", "ROGUE" end
    UnitRace = function() return "Human", "Human" end
    Engine:RegisterGuide({ id = "pack_dc_escape_rogue_alliance", title = "Rogue: Hardcore escapes", class = "ROGUE",
        faction = "Alliance", escapes = escapes, steps = { { action = "CHECKLIST", zoneMapId = 1453, x = 50, y = 50, note = "x" } } })
    Engine:SetSetting("escapeHints", true)
    local hp = 100
    UnitHealth = function() return hp end
    UnitHealthMax = function() return 100 end
    UnitAffectingCombat = function() return true end
    UnitIsDeadOrGhost = function() return false end
    local shown
    UIErrorsFrame = { AddMessage = function(_, text) shown = text end }
    hp = 20; EH:OnHealth()
    eq(shown, "Way out: Vanish, Evasion", "ready ones, guide order")
    assert(pcall(Engine.slashCommands.escape.fn, ""), "/ag escape runs")
end)

test("a hunter sees what taming a beast teaches", function()
    eq(T.IdFromGUID("Creature-0-1465-0-2105-1131-000043F59F"), 1131, "creature id")
    eq(T.IdFromGUID("Player-1-0000"), nil, "not a creature")
    Engine:RegisterGuide({ id = "pack_dc_pets_abilities_alliance", title = "Hunter: pets", class = "HUNTER",
        faction = "Alliance", tameables = { [1131] = { "Bite 1" } },
        steps = { { action = "TRAVEL", zoneMapId = 1426, x = 50, y = 50, note = "x" } } })
    eq(T:Line(1131), "Tame to learn: Bite 1", "line")
    UnitClass = function() return "Hunter", "HUNTER" end
    local added
    GameTooltip = GameTooltip or {}
    local tt = GameTooltip
    tt.AddLine = function(_, text) added = text end
    T.OnUnit(tt, { guid = "Creature-0-1465-0-2105-1131-000043F59F" })
    eq(added, "Tame to learn: Bite 1", "tooltip line")
    assert(pcall(Engine.slashCommands.tame.fn, ""), "/ag tame runs")
end)

H.done()
