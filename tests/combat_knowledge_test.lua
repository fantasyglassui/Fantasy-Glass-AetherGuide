-- 8.2 phase 05, Aether Combat Knowledge (CombatReference.lua, CombatJournal.lua,
-- CombatKnowledge.lua): enemy cards, preparation profiles, the combat
-- journal, resistances, crowd control, defensive abilities, difficulty,
-- the report after a fight, the elite checklist and the combat words.
-- Run from the repo root: lua5.1 tests/combat_knowledge_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
print("AetherGuide: combat knowledge")

local level, hp = 20, 100
function UnitLevel(u) if u == "target" then return 22 end return level end
function UnitClass() return "Mage", "MAGE" end
UI.login()
function UnitHealth() return hp end
function UnitHealthMax() return 100 end
local clock = 1000
function GetTime() return clock end
local now = 500000
time = function() return now end

local CR, CJ, CK, SX = E.CombatReference, E.CombatJournal, E.CombatKnowledge, E.StepExperience
assert(CR and CJ and CK and SX, "modules loaded")

-- The list window: capture instead of drawing.
local shown
CK.Show = function(key, title, lines) shown = { key = key, title = title, lines = lines } end
local function Texts()
    local out = {}
    for _, l in ipairs(shown and shown.lines or {}) do
        out[#out + 1] = tostring(type(l) == "table" and l.text or l):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    end
    return table.concat(out, "\n")
end
local function Has(text, part) assert(text:find(part, 1, true), "missing '" .. part .. "' in:\n" .. text) end
local function Slash(rest) E.slashCommands.combat.fn(rest) end

-- Your spellbook: what CA.Known reads.
local book = {}
E.AbilityCenter.Known = function() return book end

---------------------------------------------------------------------------
-- Reference tables and the glossary (8045, 8046, 8042, 8050)
---------------------------------------------------------------------------
test("combat words join the existing glossary, once", function()
    eq(SX.TERM_BY_ID.interrupt ~= nil, true, "interrupt added")
    eq(SX.Lookup("interrupt").id, "interrupt", "/ag explain interrupt")
    eq(SX.Lookup("line of sight").id, "los", "multi-word lookup")
    eq(SX.Lookup("elite").id, "elite", "the old words still work")
    local n = #SX.GLOSSARY
    eq(CR.ExtendGlossary(SX), 0, "added again: nothing")
    eq(#SX.GLOSSARY, n, "no second copy")
    local ids = CR.CombatTermIds(SX)
    local set = {}
    for _, id in ipairs(ids) do set[id] = true end
    assert(set.elite and set.pull and set.threat and set.wipe, "old and new combat words listed")
    assert(not set.hearthstone, "not a combat word")
end)

test("quiet words are explained on request but not picked out of step text", function()
    local terms = SX.TermsFor({ action = "COMPLETE", note = "Slow down and interrupt the casters; root yourself in place." })
    local set = {}
    for _, id in ipairs(terms) do set[id] = true end
    eq(set.interrupt, true, "interrupt is named")
    eq(set.slow, nil, "slow isn't")
    eq(set.root, nil, "root isn't")
    eq(SX.Lookup("slow").id, "slow", "but /ag explain slow works")
end)

test("every combat word has its English text", function()
    for _, t in ipairs(CR.TERMS) do
        assert(E.L[t.text] == t.text, "text: " .. t.id)
        assert(t.text:find("^[^:]+:"), "starts with its name: " .. t.id)
    end
end)

test("crowd control works on the right kinds of enemy", function()
    local poly, sap, shackle, nova
    for _, c in ipairs(CR.CC) do
        if c.name == "Polymorph" then poly = c elseif c.name == "Sap" then sap = c
        elseif c.name == "Shackle Undead" then shackle = c elseif c.name == "Frost Nova" then nova = c end
    end
    eq(CR.Works(poly, "beast"), true, "polymorph a beast")
    eq(CR.Works(poly, "undead"), false, "not undead")
    eq(CR.Works(poly, nil), nil, "unknown kind: can't say")
    eq(CR.Works(nova, nil), true, "no kind needed")
    eq(CR.Works(sap, "humanoid"), true, "sap")
    eq(CR.Works(shackle, "humanoid"), false, "shackle only undead")
    eq(#CR.CCFor("MAGE") >= 2, true, "mage crowd control")
    eq(CR.InterruptsFor("MAGE")[1].name, "Counterspell", "mage interrupt")
    for _, c in ipairs(CR.CC) do
        assert(CR.CLASS_NAMES[c.class] and CR.KIND_NAMES[c.kind] and c.how and c.limit, "complete: " .. c.name)
        for _, t in ipairs(c.types or {}) do assert(CR.TYPE_NAMES[t], c.name .. " type " .. t) end
    end
end)

test("defensive abilities by class and race", function()
    local function Names(list) local s = {} for _, d in ipairs(list) do s[d.name] = true end return s end
    eq(Names(CR.DefensiveFor("PRIEST", "Human"))["Desperate Prayer"], true, "human priest")
    eq(Names(CR.DefensiveFor("PRIEST", "Undead"))["Desperate Prayer"], nil, "undead priest")
    eq(#CR.DefensiveFor("NOPE"), 0, "unknown class")
    for class, list in pairs(CR.DEFENSIVE) do
        assert(CR.CLASS_NAMES[class], class)
        for _, d in ipairs(list) do assert(CR.DEF_KIND_NAMES[d.kind] and d.what, class .. " " .. d.name) end
    end
end)

test("creature types and profile words", function()
    eq(CR.TypeKey("Undead"), "undead", "english")
    eq(CR.TypeKey("undead"), "undead", "any case")
    eq(CR.TypeKey(""), nil, "empty")
    C_CreatureInfo = { GetCreatureTypeInfo = function(id) if id == 6 then return { name = "Untoter" } end end }
    eq(CR.TypeKey("Untoter"), "undead", "the game's own name")
    C_CreatureInfo = nil
    eq(CR.ProfileId("beasts"), "beast", "plural")
    eq(CR.ProfileId("Elites"), "elite", "case")
    eq(CR.ProfileId("dragons"), "dragonkin", "dragons")
    eq(CR.ProfileId("pack"), "group", "pack")
    eq(CR.ProfileId("nothing like it"), nil, "unknown")
end)

---------------------------------------------------------------------------
-- Pure rules (8047)
---------------------------------------------------------------------------
test("grey level and difficulty", function()
    eq(CK.GreyLevel(5), 0, "low levels: everything gives experience")
    eq(CK.GreyLevel(20), 13, "20")
    eq(CK.GreyLevel(50), 39, "50")
    eq(CK.GreyLevel(60), 51, "60")
    eq((CK.Difficulty(25, "normal", 20)), "deadly", "5 above")
    eq((CK.Difficulty(23, "normal", 20)), "hard", "3 above")
    eq((CK.Difficulty(20, "elite", 20)), "hard", "elite at your level")
    eq((CK.Difficulty(22, "elite", 20)), "deadly", "elite above")
    eq((CK.Difficulty(19, "normal", 20)), "even", "one below")
    eq((CK.Difficulty(16, "normal", 20)), "easy", "four below")
    eq((CK.Difficulty(12, "normal", 20)), "trivial", "grey")
    eq((CK.Difficulty(10, "boss", 60)), "deadly", "a boss")
    eq((CK.Difficulty(-1, "normal", 20)), "deadly", "a skull")
    eq(CK.Difficulty(nil, "normal", 20), nil, "no level")
    local key, gap = CK.Difficulty(23, "normal", 20)
    eq(gap, 3, "gap")
    local comfy, grey = CK.Ladder(25, "normal")
    eq(comfy, 23, "even from 23")
    assert(grey and grey > 25, "grey later")
    eq((CK.Ladder(25, "boss")), nil, "a boss never is")
    local ecomfy = CK.Ladder(25, "elite")
    eq(ecomfy, 26, "an elite: later")
end)

test("ranks, GUIDs and documented resistance notes", function()
    eq(CK.RankOf({ rank = 0 }), "normal", "normal")
    eq(CK.RankOf({ elite = true }), "elite", "elite")
    eq(CK.RankOf({ elite = true, rare = true }), "rareelite", "rare elite")
    eq(CK.RankOf({ rank = 3 }), "boss", "boss")
    eq(CK.RankOf(nil, "worldboss"), "boss", "world boss")
    eq(CK.RankOf(nil, "trivial"), "normal", "anything else")
    eq(CK.RankOf(nil, nil), nil, "nothing")
    eq(CK.NpcIdFromGuid("Creature-0-4372-0-14-1234-0000ABCD"), 1234, "creature")
    eq(CK.NpcIdFromGuid("Player-1-00000001"), nil, "player")
    eq(CK.NpcIdFromGuid(nil), nil, "nil")
    local notes = CK.ResistNotes({ "Fire resistance helps you a lot here.", "Steady fire damage on everyone.", "He is immune to fear. Stay back." })
    eq(#notes, 2, "two notes")
    eq(notes[1], "Fire resistance helps you a lot here.", "first")
    eq(notes[2], "He is immune to fear.", "second, one sentence")
end)

---------------------------------------------------------------------------
-- The journal (8043, 8044, 8048), pure
---------------------------------------------------------------------------
local ME, PET = "Player-1-00000001", "Pet-0-1-0-0-416-01"
local WOLF1, WOLF2, MAGE = "Creature-0-1-0-1-1131-A", "Creature-0-1-0-1-1131-B", "Creature-0-1-0-1-474-C"
local FOE = 0x40 + 0x800 + 0x0200   -- hostile NPC
local FRIEND = 0x10 + 0x800
local function Row(sub, src, srcName, srcFlags, dst, dstName, dstFlags, ...)
    return { 0, sub, false, src, srcName, srcFlags, 0, dst, dstName, dstFlags, 0, ... }
end

local function PlayFight(fight)
    local rows = {
        Row("SWING_DAMAGE", WOLF1, "Prowler", FOE, ME, "Me", 0x511, 30),
        Row("SWING_DAMAGE", WOLF2, "Prowler", FOE, ME, "Me", 0x511, 20),
        Row("SPELL_CAST_START", MAGE, "Defias Conjurer", FOE, nil, nil, 0, 133, "Fireball", 4),
        Row("SPELL_DAMAGE", MAGE, "Defias Conjurer", FOE, ME, "Me", 0x511, 133, "Fireball", 4, 90, 0, 4, 0, 0, 0),
        Row("SPELL_CAST_START", MAGE, "Defias Conjurer", FOE, nil, nil, 0, 133, "Fireball", 4),
        Row("SPELL_DAMAGE", MAGE, "Defias Conjurer", FOE, ME, "Me", 0x511, 133, "Fireball", 4, 80, 0, 4, 0, 0, 0),
        Row("SPELL_MISSED", ME, "Me", 0x511, MAGE, "Defias Conjurer", FOE, 116, "Frostbolt", 16, "RESIST"),
        Row("SPELL_MISSED", ME, "Me", 0x511, MAGE, "Defias Conjurer", FOE, 116, "Frostbolt", 16, "RESIST"),
        Row("SPELL_DAMAGE", ME, "Me", 0x511, MAGE, "Defias Conjurer", FOE, 116, "Frostbolt", 16, 50, 0, 16, 10, 0, 0),
        Row("SPELL_MISSED", ME, "Me", 0x511, WOLF1, "Prowler", FOE, 118, "Polymorph", 64, "IMMUNE"),
        Row("SPELL_INTERRUPT", ME, "Me", 0x511, MAGE, "Defias Conjurer", FOE, 2139, "Counterspell", 64, 133, "Fireball", 4),
        Row("SWING_DAMAGE", PET, "Pet", 0x1111, WOLF1, "Prowler", FOE, 15),
        Row("SPELL_HEAL", "Player-1-2", "Friend", FRIEND, ME, "Me", 0x511, 2050, "Heal", 2, 100),
        Row("UNIT_DIED", nil, nil, 0, WOLF1, "Prowler", FOE),
        Row("UNIT_DIED", nil, nil, 0, "Creature-0-1-0-1-99-Z", "Someone else's", FOE),
    }
    local about = 0
    for i, r in ipairs(rows) do
        if CJ.Feed(fight, r, ME, PET, i == 6 and 0.25 or nil) then about = about + 1 end
    end
    return about
end

test("a fight is read from the combat log", function()
    local fight = CJ.NewFight(100)
    local about = PlayFight(fight)
    eq(about, 13, "rows about the fight (not the heal, not someone else's kill)")
    eq(fight.taken, 220, "damage taken")
    eq(fight.done, 65, "damage dealt (yours and your pet's)")
    eq(fight.low, 0.25, "lowest health")
    eq(fight.kills, 1, "kills")
    eq(fight.interrupts, 1, "interrupts")
    eq(fight.schools[1], 50, "physical")
    eq(fight.schools[4], 170, "fire")
    local rec = CJ.Finish(fight, 130, now, 1429, { [MAGE] = { level = 22, elite = true, type = "humanoid" } })
    eq(rec.secs, 30, "seconds")
    eq(rec.count, 3, "three enemies")
    eq(#rec.foes, 2, "two names")
    eq(rec.foes[1].n, "Defias Conjurer", "hardest hitter first")
    eq(rec.foes[1].e, true, "elite from the game")
    eq(rec.foes[2].c, 2, "two prowlers")
    eq(rec.spells[1].n, "Fireball", "top spell")
    eq(rec.spells[1].c, 2, "twice")
    eq(rec.casts[1].c, 2, "two casts begun")
    eq(rec.resisted[1].n, "Frostbolt", "most resisted first")
    eq(rec.resisted[1].r, 2, "two full resists")
    eq(rec.resisted[1].t, 3, "three tries")
    eq(rec.interrupted[1].n, "Fireball", "what you stopped")
end)

test("a fight with no enemy, or a bad row, isn't kept", function()
    local fight = CJ.NewFight(0)
    eq(CJ.Feed(fight, Row("SPELL_HEAL", "x", "Friend", FRIEND, ME, "Me", 0, 1, "Heal", 2, 50), ME), false, "a heal")
    eq(CJ.Feed(fight, nil, ME), false, "nothing")
    eq(CJ.Feed(nil, {}, ME), false, "no fight")
    eq(CJ.Finish(fight, 10, now), nil, "no enemy")
    eq(CJ.Finish(nil, 10, now), nil, "no fight")
end)

test("what's learned about each enemy", function()
    local fight = CJ.NewFight(100)
    PlayFight(fight)
    local rec = CJ.Finish(fight, 130, now, 1429, { [MAGE] = { level = 22, elite = true, type = "humanoid" } })
    local enemies = CJ.Learn({}, fight, rec, now)
    local m = enemies["Defias Conjurer"]
    eq(m.f, 1, "one fight")
    eq(m.s.Fireball, 2, "used on you")
    eq(m.cs.Fireball, 2, "casts begun")
    eq(m.sc[4], 170, "fire damage")
    eq(m.r["16"].t, 3, "frost tries")
    eq(m.r["16"].r, 2, "frost resists")
    eq(m.r["16"].p, 1, "partly resisted")
    eq(m.x.Fireball, 1, "interrupted")
    eq(m.t, "humanoid", "type")
    eq(m.e, true, "elite")
    local w = enemies.Prowler
    eq(w.f, 1, "two prowlers, one fight")
    eq(w.k, 1, "one killed")
    eq(w.im.Polymorph, 1, "immune to polymorph")
    eq(w.r["64"].i, 1, "arcane immune")
    -- A second fight adds up.
    local f2 = CJ.NewFight(200)
    PlayFight(f2)
    CJ.Learn(enemies, f2, CJ.Finish(f2, 210, now + 5), now + 5)
    eq(enemies["Defias Conjurer"].f, 2, "two fights")
    eq(enemies["Defias Conjurer"].s.Fireball, 4, "four hits")
    eq(enemies["Defias Conjurer"].at, now + 5, "newest")
end)

test("caps: spells per enemy, enemies kept", function()
    local m = {}
    for i = 1, 12 do m["Spell" .. i] = i end
    CJ.Trim(m, 8)
    local n = 0
    for _ in pairs(m) do n = n + 1 end
    eq(n, 8, "eight spells")
    eq(m.Spell1, nil, "the least used went")
    eq(m.Spell12, 12, "the most used stays")
    local enemies = {}
    for i = 1, 10 do enemies["E" .. i] = { at = i } end
    eq(CJ.CapEnemies(enemies, 6), 4, "four went")
    eq(enemies.E1, nil, "oldest went")
    eq(enemies.E10 ~= nil, true, "newest stays")
    eq(CJ.CapEnemies(enemies, 6), 0, "nothing more")
end)

test("the report after a fight: what to prepare", function()
    local fight = CJ.NewFight(100)
    PlayFight(fight)
    local rec = CJ.Finish(fight, 130, now, 1429, { [MAGE] = { level = 22, elite = true } })
    local f = CJ.Findings(rec, { interrupts = { "Counterspell" }, cc = { "Polymorph" }, usual = 10 })
    local ids = {}
    for _, p in ipairs(f.prep) do ids[p.id] = p.text end
    assert(ids.low and ids.low:find("25%", 1, true), "low health")
    assert(ids.many, "three at once")
    assert(ids.hold and ids.hold:find("Polymorph", 1, true), "hold one")
    assert(ids["cast:Fireball"] and ids["cast:Fireball"]:find("Counterspell", 1, true), "interrupt it")
    assert(ids["resist:Frostbolt"], "frost resisted")
    assert(ids["immune:Polymorph"], "immune")
    assert(ids.school and ids.school:find("fire", 1, true), "most damage was fire")
    assert(ids.long, "three times your usual")
    assert(ids.elite, "elite")
    eq(f.good[1], "You stopped 1 casts.", "went well")
    -- Without an interrupt, the other advice.
    local g = CJ.Findings(rec, {})
    for _, p in ipairs(g.prep) do if p.id == "cast:Fireball" then assert(p.text:find("sight", 1, true), "line of sight") end end
    -- A clean fight.
    local clean = CJ.Findings({ low = 0.9, kills = 1, count = 1, secs = 8, taken = 10, schools = { [1] = 10 } }, {})
    eq(#clean.prep, 0, "nothing to prepare")
    eq(#clean.good, 1, "clean")
    local died = CJ.Findings({ died = true, low = 0 }, {})
    eq(died.prep[1].id, "died", "died")
    eq(#CJ.Findings(nil).prep, 0, "nothing")
end)

test("journal summary, record against one enemy, usual length", function()
    local fights = {
        { secs = 10, taken = 100, low = 0.8, kills = 1, foes = { { n = "Prowler", d = 100 } } },
        { secs = 30, taken = 300, low = 0.2, kills = 2, died = true, foes = { { n = "Defias Conjurer", d = 250 }, { n = "Prowler", d = 50 } } },
    }
    local s = CJ.Summary(fights)
    eq(s.n, 2, "fights"); eq(s.secs, 20, "average"); eq(s.taken, 200, "taken")
    eq(s.low, 0.2, "lowest"); eq(s.close, 1, "close"); eq(s.deaths, 1, "deaths"); eq(s.kills, 3, "kills")
    eq(s.foes[1].n, "Defias Conjurer", "hardest hitter")
    eq(CJ.Summary({}).n, 0, "empty")
    local a = CJ.Against(fights, "Prowler")
    eq(a.n, 2, "two"); eq(a.secs, 20, "secs"); eq(a.deaths, 1, "deaths")
    eq(CJ.Against(fights, "Nobody").n, 0, "none")
    eq(CJ.Usual(fights), nil, "too few")
    eq(CJ.Usual({ { secs = 5 }, { secs = 9 }, { secs = 7 }, { secs = 30 }, { secs = 8 } }), 8, "the middle")
    eq(CJ.HasFlag(0x40 + 0x800, 0x40), true, "flag")
    eq(CJ.HasFlag(0x10, 0x40), false, "no flag")
    eq(CJ.HasFlag(nil, 0x40), false, "nil")
    eq(CJ.SchoolName(4), "Fire", "fire"); eq(CJ.SchoolName(20), "Mixed", "mixed"); eq(CJ.SchoolName(nil), nil, "nil")
end)

---------------------------------------------------------------------------
-- The journal in play
---------------------------------------------------------------------------
local logRow
CombatLogGetCurrentEventInfo = function() return unpack(logRow, 1, 20) end
-- A client with an open combat log (9121: the journal needs it).
if E.RecheckCapabilities then E:RecheckCapabilities() end
local function Log(row) logRow = row; UI.fire("COMBAT_LOG_EVENT_UNFILTERED") end

test("off by default: nothing is read or kept", function()
    eq(E:GetSetting("combatJournal"), false, "off")
    UI.fire("PLAYER_REGEN_DISABLED")
    Log(Row("SWING_DAMAGE", WOLF1, "Prowler", FOE, ME, "Me", 0x511, 30))
    UI.fire("PLAYER_REGEN_ENABLED")
    eq(#CJ:Fights(), 0, "no fights")
    eq(CJ:Enemies(false), nil, "no enemies")
end)

test("on: a fight is kept, with a tip in chat", function()
    local said = {}
    local print0 = E.Print
    E.Print = function(_, text) said[#said + 1] = text end
    Slash("journal on")
    eq(E:GetSetting("combatJournal"), true, "on")
    clock = 2000
    UI.fire("PLAYER_REGEN_DISABLED")
    for i = 1, 4 do
        if i == 2 then hp = 20 end
        Log(Row("SWING_DAMAGE", WOLF1, "Prowler", FOE, ME, "Me", 0x511, 30))
        Log(Row("SWING_DAMAGE", WOLF2, "Prowler", FOE, ME, "Me", 0x511, 30))
        Log(Row("SPELL_CAST_START", MAGE, "Defias Conjurer", FOE, nil, nil, 0, 133, "Fireball", 4))
        Log(Row("SPELL_DAMAGE", MAGE, "Defias Conjurer", FOE, ME, "Me", 0x511, 133, "Fireball", 4, 40, 0, 4, 0, 0, 0))
    end
    clock = 2025
    UI.fire("PLAYER_REGEN_ENABLED")
    hp = 100
    E.Print = print0
    local fights = CJ:Fights()
    eq(#fights, 1, "one fight")
    eq(fights[1].secs, 25, "seconds")
    eq(fights[1].low, 0.2, "low")
    eq(CJ:Enemy("Prowler").f, 1, "learned")
    local tip
    for _, t in ipairs(said) do if t:find("/ag combat last", 1, true) then tip = t end end
    assert(tip, "a tip: " .. table.concat(said, " | "))
    -- Fights are capped.
    for i = 1, CJ.KEEP_FIGHTS + 5 do
        UI.fire("PLAYER_REGEN_DISABLED")
        Log(Row("SWING_DAMAGE", WOLF1, "Prowler", FOE, ME, "Me", 0x511, 5))
        clock = clock + 3
        UI.fire("PLAYER_REGEN_ENABLED")
    end
    eq(#CJ:Fights(), CJ.KEEP_FIGHTS, "capped")
end)

test("off again: nothing more is kept; clear forgets it", function()
    Slash("journal off")
    local n = #CJ:Fights()
    UI.fire("PLAYER_REGEN_DISABLED")
    Log(Row("SWING_DAMAGE", WOLF1, "Prowler", FOE, ME, "Me", 0x511, 5))
    UI.fire("PLAYER_REGEN_ENABLED")
    eq(#CJ:Fights(), n, "nothing new")
    Slash("journal clear")
    eq(#CJ:Fights(), 0, "cleared")
    eq(CJ:Enemies(false), nil, "enemies cleared")
end)

---------------------------------------------------------------------------
-- Enemy cards and the other views (8041, 8042, 8044-8047, 8049)
---------------------------------------------------------------------------
E.ReferenceWorld.npcs = {
    [474] = { name = "Defias Rogue Wizard", minLevel = 14, maxLevel = 15, rank = 0, elite = false, rare = false, spawns = "1436,50,50" },
    [1131] = { name = "Prowler", minLevel = 9, maxLevel = 10, rank = 0, spawns = "1436,20,20;1429,40,40" },
    [7000] = { name = "Ironbark Brute", minLevel = 24, maxLevel = 25, rank = 1, elite = true, spawns = "1431,30,30" },
    [7001] = { name = "Ironbark Brute", minLevel = 1, maxLevel = 1, rank = 0, friendlyToFaction = "A", spawns = "" },
    [7002] = { name = "Mister Friendly", minLevel = 10, maxLevel = 10, rank = 1, elite = true, friendlyToFaction = "AH" },
}
CK.names = nil

-- What you learned in a fight with the wizard.
local function Learned()
    local fight = CJ.NewFight(0)
    local W = "Creature-0-1-0-1-474-Q"
    CJ.Feed(fight, Row("SPELL_CAST_START", W, "Defias Rogue Wizard", FOE, nil, nil, 0, 143, "Fireball", 4), ME)
    CJ.Feed(fight, Row("SPELL_DAMAGE", W, "Defias Rogue Wizard", FOE, ME, "Me", 0x511, 143, "Fireball", 4, 30, 0, 4, 0, 0, 0), ME)
    CJ.Feed(fight, Row("SPELL_CAST_START", W, "Defias Rogue Wizard", FOE, nil, nil, 0, 143, "Fireball", 4), ME)
    for _ = 1, 4 do CJ.Feed(fight, Row("SPELL_MISSED", ME, "Me", 0x511, W, "Defias Rogue Wizard", FOE, 133, "Fireball", 4, "RESIST"), ME) end
    local rec = CJ.Finish(fight, 20, now, 1436, { [W] = { level = 15, type = "humanoid" } })
    AetherGuideDB.combatEnemies = CJ.Learn({}, fight, rec, now)
    AetherGuideCharDB.combatFights = { rec }
end

test("an enemy card: documented, seen by you, weak spots", function()
    Learned()
    book = { { name = "Polymorph" }, { name = "Counterspell" } }
    local e = CK:Enemy("defias rogue wizard", true)
    eq(e.npcId, 474, "found by name")
    eq(e.maxLevel, 15, "level")
    eq(e.type, "humanoid", "type you saw")
    local text = table.concat(CK:CardLines(e), "\n")
    Has(text, "levels 14 to 15, normal")
    Has(text, "From the add-on's data")
    Has(text, "Seen by you (Unverified)")
    Has(text, "Used on you: Fireball (1)")
    Has(text, "Casts spells you can interrupt: Fireball")
    Has(text, "Fire: 4 of 4 fully resisted")
    Has(text, "Polymorph")
    Slash("enemy Defias Rogue Wizard")
    eq(shown.key, "CombatEnemy", "the card's window")
    Has(Texts(), "Get ready for it")
end)

test("finding enemies: an enemy beats a friendly NPC of the same name; unknown names", function()
    eq(CK:Enemy("Ironbark Brute", true).npcId, 7000, "the enemy")
    eq(CK:Enemy("7000", true).rank, "elite", "by ID")
    eq(CK:Enemy("No Such Thing", true), nil, "unknown")
    local said
    local print0 = E.Print
    E.Print = function(_, t) said = t end
    Slash("enemy No Such Thing")
    Has(said, "Nothing known about No Such Thing")
    Slash("enemy")
    Has(said, "Target an enemy")
    E.Print = print0
    local text = table.concat(CK:CardLines(CK:Enemy("Ironbark Brute", true)), "\n")
    Has(text, "Nothing is documented about what it does")
end)

test("your target: live level, rank and kind", function()
    local target = true
    local UE, UN, UG, UC, UT, UP = UnitExists, UnitName, UnitGUID, UnitClassification, UnitCreatureType, UnitIsPlayer
    UnitExists = function(u) return u == "target" and target end
    UnitIsPlayer = function() return false end
    UnitName = function(u) if u == "target" then return "Ironbark Brute" end return "Me" end
    UnitGUID = function(u) if u == "target" then return "Creature-0-1-0-1-7000-X" end return ME end
    UnitClassification = function() return "elite" end
    UnitCreatureType = function() return "Giant" end
    local e = CK:Enemy("", true)
    eq(e.npcId, 7000, "id from the GUID")
    eq(e.type, "giant", "kind from the game")
    eq(e.rank, "elite", "rank")
    Has(table.concat(CK:CardLines(e), "\n"), "What the game shows now")
    -- Preparation: giant + elite + higher level.
    Slash("prep")
    local text = Texts()
    Has(text, "Getting ready for Ironbark Brute")
    Has(text, "Giants"); Has(text, "Elites"); Has(text, "Enemies above your level")
    -- Crowd control on it.
    Slash("cc")
    text = Texts()
    Has(text, "Crowd control on Ironbark Brute")
    Has(text, "Frost Nova")
    assert(not text:find("Polymorph (known)", 1, true), "polymorph doesn't work on giants")
    -- The elite checklist.
    Slash("elite")
    text = Texts()
    Has(text, "Elite checklist: Ironbark Brute")
    Has(text, "elites at or above your level need a")
    Has(text, "things to sort out first")
    -- How hard.
    Slash("compare")
    text = Texts()
    Has(text, "How hard Ironbark Brute is for you")
    Has(text, "Deadly (5 levels above you)")
    Has(text, "An even fight from level 26")
    UnitExists, UnitName, UnitGUID, UnitClassification, UnitCreatureType, UnitIsPlayer = UE, UN, UG, UC, UT, UP
end)

test("the elite checklist, pure", function()
    local items = CK.EliteChecklist({ level = 30, elite = { maxLevel = 24, rank = "elite", type = "beast" }, health = 1, mana = 0.5,
        group = 1, escapes = { { id = "potion", ok = true, text = "Potions: 2" }, { id = "health", ok = true, text = "skip" } },
        cc = { "Polymorph" }, interrupts = { "Counterspell" }, casts = true, deaths = 2 })
    local texts, bad = {}, 0
    for _, it in ipairs(items) do texts[#texts + 1] = it.text; if it.ok == false then bad = bad + 1 end end
    local all = table.concat(texts, "\n")
    Has(all, "It is level 24 and you are 30.")
    Has(all, "Mana 50%.")
    Has(all, "Potions: 2")
    assert(not all:find("skip", 1, true), "health from the escape list isn't doubled")
    Has(all, "your Counterspell can stop them")
    Has(all, "It has killed you 2 times before.")
    eq(bad, 2, "mana and deaths")
    local boss = CK.EliteChecklist({ level = 60, elite = { maxLevel = 63, rank = "boss" } })
    eq(boss[1].ok, false, "a boss")
    eq(CK.EliteChecklist({ level = 10, elite = {} })[1].ok, nil, "unknown level")
end)

test("resistances: one enemy and the whole list", function()
    Learned()
    Slash("resist Defias Rogue Wizard")
    local text = Texts()
    Has(text, "Resistances: Defias Rogue Wizard")
    Has(text, "Fire: 4 of 4 fully resisted")
    Slash("resist")
    Has(Texts(), "Resistances seen by you")
    Has(Texts(), "Defias Rogue Wizard")
    Slash("resist Prowler")
    Has(Texts(), "haven't seen it resist anything")
    local rows = CK.ResistRows({ ["4"] = { t = 2, r = 0, p = 0, i = 2 }, ["16"] = { t = 5, r = 1, p = 2, i = 0 }, ["8"] = { t = 0 } })
    eq(#rows, 2, "tried kinds only")
    eq(rows[1].name, "Frost", "most tried first")
    eq(CK.ResistText(rows[1]), "Frost: 1 of 5 fully resisted, 2 partly", "text")
    eq(CK.ResistText(rows[2]), "Fire: immune every time (2 tries)", "immune")
end)

test("crowd control lists, defenses and the academy part", function()
    book = { { name = "Polymorph" }, { name = "Blink" }, { name = "Ice Block" } }
    Slash("cc undead")
    local text = Texts()
    Has(text, "Crowd control on undead")
    assert(not text:find("Polymorph", 1, true), "polymorph left out for undead")
    Has(text, "Good to know")
    Slash("cc all")
    text = Texts()
    Has(text, "Shackle Undead"); Has(text, "Banish"); Has(text, "Polymorph")
    Slash("defense")
    text = Texts()
    Has(text, "Defensive abilities: Mage")
    Has(text, "Ice Block (known)")
    Has(text, "Mana Shield")
    Slash("defense warrior")
    Has(Texts(), "Defensive abilities: Warrior")
    Has(Texts(), "Shield Wall")
    shown = nil
    E.slashCommands.academy.fn("defense")
    eq(shown and shown.key, "CombatDefense", "/ag academy defense")
end)

test("preparation profiles by word, and the list", function()
    Slash("prep undead")
    Has(Texts(), "Undead"); Has(Texts(), "Shackle Undead")
    Slash("prep nothing like it")
    Has(Texts(), "No profile or enemy called nothing like it")
    Has(Texts(), "Preparation by kind of enemy")
end)

test("the route ahead, rated", function()
    local g = { id = "ck_route", title = "Route", category = "Complete Campaign (12-60)", steps = {
        { action = "ACCEPT", questId = 9001, zoneMapId = 1429, x = 50, y = 50 },
        { action = "COMPLETE", questId = 9002, zoneMapId = 1429, x = 50, y = 50 },
        { action = "COMPLETE", questId = 9003, zoneMapId = 1429, x = 50, y = 50 },
    } }
    assert(E:RegisterGuide(g))
    E:SelectGuide("ck_route", 1)
    local SD = E.StepDanger
    local risk0 = SD.Risk
    SD.Risk = function(_, s)
        if s.questId == 9002 then return { maxLevel = 26, elite = true } end
        if s.questId == 9003 then return { maxLevel = 18 } end
    end
    Slash("compare")
    local text = Texts()
    Has(text, "Enemies on your route ahead")
    Has(text, "monsters up to level 26 with elites, deadly")
    Has(text, "monsters up to level 18, even")
    -- The note line and the home item for elites.
    local s2 = g.steps[2]
    assert(CK:EliteNote(s2), "a line for the elite step")
    eq(CK:EliteNote(g.steps[3]), nil, "none without elites")
    local gm = GetNumGroupMembers
    GetNumGroupMembers = function() return 3 end
    eq(CK:EliteNote(s2), nil, "not in a group")
    GetNumGroupMembers = gm
    E:SetSetting("combatEliteLine", false)
    eq(CK:EliteNote(s2), nil, "setting off")
    E:SetSetting("combatEliteLine", true)
    SD.Risk = function() return nil end
    Slash("compare")
    Has(Texts(), "No documented enemies")
    SD.Risk = risk0
end)

test("the last fight report and the journal page", function()
    Learned()
    Slash("last")
    local text = Texts()
    Has(text, "After the fight: Defias Rogue Wizard")
    Has(text, "To prepare next time")
    Has(text, "resisted your Fireball 4 of 4 times")
    Slash("last 9")
    Has(Texts(), "Your close calls and deaths: /ag survival last.")
    Slash("journal")
    text = Texts()
    Has(text, "Combat journal")
    Has(text, "1 fights")
    Has(text, "Hardest hitters")
end)

test("home items and the Adventure Director", function()
    Learned()
    E:SetSetting("combatJournal", true)
    local fights = CJ:Fights()
    fights[#fights].at = now
    local items = CK.HomeItems()
    local found
    for _, it in ipairs(items) do if it.text:find("Last fight", 1, true) then found = it end end
    assert(found, "a home item for the last fight")
    local opps = E:Opportunities({})
    local opp
    for _, o in ipairs(opps) do if tostring(o.id):find("^combatLesson") then opp = o end end
    assert(opp, "an opportunity")
    now = now + CK.FRESH + 10
    for _, it in ipairs(CK.HomeItems()) do assert(not it.text:find("Last fight", 1, true), "stale") end
    E:SetSetting("combatJournal", false)
end)

test("the Knowledge Center finds enemies and combat abilities", function()
    Learned()
    local r = E:KnowledgeSearch("defias rogue", 10, { enemy = true })
    eq(r[1] and r[1].title, "Defias Rogue Wizard", "an enemy you fought")
    local brute = E:KnowledgeSearch("ironbark", 10, { enemy = true })
    eq(#brute, 1, "a reference elite, once")
    eq(#E:KnowledgeSearch("mister friendly", 10, { enemy = true }), 0, "friendly NPCs aren't enemies")
    local lines = E:KnowledgeInspect("enemy", "Defias Rogue Wizard")
    assert(lines and table.concat(lines, "\n"):find("Seen by you", 1, true), "inspect gives the card")
    local cc = E:KnowledgeSearch("shackle", 10, { combat = true })
    eq(cc[1] and cc[1].title, "Shackle Undead", "crowd control")
    local inspect = E:KnowledgeInspect("combat", cc[1].id)
    assert(inspect[1]:find("undead", 1, true), "inspect crowd control")
    local def = E:KnowledgeSearch("evasion", 10, { combat = true })
    eq(def[1] and def[1].title, "Evasion", "defensive")
    local prep = E:KnowledgeSearch("undead", 10, { combat = true })
    local any
    for _, x in ipairs(prep) do if x.id == "prep:undead" then any = x end end
    assert(any, "preparation profile")
    eq(E.KnowledgeCenter.KindLabel("enemy"), "Enemy", "label")
end)

test("every part runs; unknown parts list them; words page", function()
    local said = {}
    local print0, printG = E.Print, print
    E.Print = function(_, t) said[#said + 1] = t end
    print = function(t) said[#said + 1] = t end
    Slash("nonsense")
    print = printG
    E.Print = print0
    Has(table.concat(said, "\n"), "Parts of /ag combat:")
    Has(table.concat(said, "\n"), "terms:")
    Slash("")
    eq(shown.key, "CombatKnowledge", "home")
    Has(Texts(), "Crowd control")
    Slash("terms")
    Has(Texts(), "Interrupt:")
    Has(Texts(), "Elite:")
    for _, p in ipairs(CK.PARTS) do
        assert(E.L[p.label] == p.label and E.L[p.help] == p.help, "translated: " .. p.word)
        Slash(p.word)
    end
end)

test("the slash word and help topic", function()
    assert(E.slashCommands.combat, "/ag combat")
    local found
    for _, t in ipairs(E.SlashHelp and E.SlashHelp.TOPICS or {}) do
        for _, w in ipairs(t.words) do if w == "combat" then found = t.id end end
    end
    eq(found, "safety", "help topic")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
