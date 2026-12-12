-- 9.0 work order 23, equipment and class education (9201-9210): slot
-- eligibility from the game (Gear.lua, with the wardrobe's armor skills),
-- whole hand loadouts, set bonus scenarios, stat uncertainty labels and the
-- reward worksheet (GearLab.lua), the talent reset planner (TalentPlanner.lua),
-- the rank checklist and class quest reward cards (ClassTimeline.lua), the
-- knowledge checks and the role glossary (ClassAcademy.lua).
-- Run from the repo root: lua5.1 tests/equipment_education_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DataLayer.lua", "Ascension.lua", "Panels.lua",
    "Packs.lua", "Branches.lua", "Alts.lua", "Goals.lua", "PackData.lua", "CharacterGrowth.lua", "Talents.lua", "PerCharacter.lua",
    "TalentOrder.lua", "ClassAdvice.lua", "ClassCards.lua", "WeaponSkills.lua", "GearPaths.lua", "AbilityCenter.lua",
    "ClassAcademy.lua", "ClassAcademyLessons.lua", "ClassTimeline.lua", "TalentPlanner.lua", "GearProfiles.lua", "GearEnchants.lua",
    "GearLab.lua", "Wardrobe.lua", "HistoryBounds.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local G, GL, CA, CT, TP = E.Gear, E.GearLab, E.ClassAcademy, E.ClassTimeline, E.TalentPlanner
print("AetherGuide equipment and class education")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
local STR, STA, INT = "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_INTELLECT_SHORT"

-- A small item world: id -> { loc, class, sub, subName, stats, req, name }
local ITEMS = {
    [201] = { loc = "INVTYPE_HEAD", class = 4, sub = 4, subName = "Plate", stats = { [STR] = 30, [STA] = 30 }, req = 40, name = "Plate Helm" },
    [202] = { loc = "INVTYPE_HEAD", class = 4, sub = 3, subName = "Mail", stats = { [STR] = 5, [STA] = 5 }, req = 40, name = "Mail Coif" },
    [203] = { loc = "INVTYPE_HEAD", class = 4, sub = 3, subName = "Mail", stats = nil, req = 40, name = "Unloaded Coif" },
}
local worn = {}
local function Id(x) return tonumber(tostring(x):match("(%d+)")) end
C_Item.GetItemInfoInstant = function(x)
    local id = Id(x); local it = ITEMS[id]
    if not it then return nil end
    return id, "", it.subName, it.loc, 0, it.class, it.sub
end
C_Item.GetItemInfo = function(x)
    local id = Id(x); local it = ITEMS[id]
    if not it then return nil end
    return it.name, "item:" .. id, 2, 40, it.req, "Armor", it.subName, 1, it.loc, 0, 100
end
GetItemInfo = C_Item.GetItemInfo
function GetItemStats(link) local it = ITEMS[Id(link)]; return it and it.stats end
function GetInventoryItemLink(_, slot) return worn[slot] end
function GetInventoryItemID(_, slot) return worn[slot] and Id(worn[slot]) end
IsEquippableItem = function() return true end
-- The game's skill list: this warrior knows cloth, leather and mail, no plate.
local skills = { { "Armor Proficiencies", true }, { "Cloth" }, { "Leather" }, { "Mail" }, { "Weapon Skills", true }, { "Swords", false, 200 }, { "Shield", false, 1 } }
function GetNumSkillLines() return #skills end
function GetSkillLineInfo(i) local s = skills[i]; return s[1], s[2] or false, nil, s[3] or 1, nil, nil, 300 end
local SUBS = { [4] = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate", [6] = "Shields" }, [2] = { [7] = "One-Handed Swords", [8] = "Two-Handed Swords", [15] = "Daggers" } }
function GetItemSubClassInfo(class, sub) return SUBS[class] and SUBS[class][sub] end
local dual = false
function CanDualWield() return dual end
H.player.class = "WARRIOR"
H.player.level = 45

local shown = {}
E.CharacterHub.Show = function(key, title, lines) shown = { key = key, title = title, lines = lines } end
local function Texts()
    local out = {}
    for _, l in ipairs(shown.lines or {}) do out[#out + 1] = tostring(type(l) == "table" and l.text or l):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    return table.concat(out, "\n")
end
local function has(text, part) assert(text:find(part, 1, true), ("expected %q in:\n%s"):format(part, text)) end

test("9201: eligibility explains class, level, skill and slot, from the game's own lists", function()
    local me = { className = "Warrior", level = 30, armor = { cloth = true, leather = true, mail = true },
        skills = { Swords = true, Shield = true }, skillsMatch = true, dualWield = false }
    local plate = G.Eligibility({ equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4, reqLevel = 25, classes = false }, me)
    eq(plate.ok, false, "no plate skill")
    local byKind = {}
    for _, c in ipairs(plate.checks) do byKind[c.kind] = c end
    eq(byKind.proficiency.ok, false); eq(byKind.proficiency.need, "plate"); eq(byKind.level.ok, true); eq(byKind.class.ok, true)
    local high = G.Eligibility({ equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 3, reqLevel = 35, classes = false }, me)
    eq(high.ok, false, "level too low"); eq(high.checks[2].need, 35)
    local cls = G.Eligibility({ equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1, reqLevel = 1, classes = { "mage", "priest" } }, me)
    eq(cls.ok, false, "a class-limited item"); eq(cls.checks[3].kind, "class")
    local off = G.Eligibility({ equipLoc = "INVTYPE_WEAPONOFFHAND", classID = 2, subclassID = 7, subName = "One-Handed Swords", reqLevel = 1, classes = false }, me)
    eq(off.checks[1].ok, false, "off-hand weapon without dual wield"); eq(off.checks[4].ok, true, "the sword skill matches One-Handed Swords")
    local dagger = G.Eligibility({ equipLoc = "INVTYPE_WEAPON", classID = 2, subclassID = 15, subName = "Daggers", reqLevel = 1, classes = false }, me)
    eq(dagger.ok, false, "no dagger skill")
    local unknown = G.Eligibility({ equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4, reqLevel = 1 }, { className = "Warrior", level = 30 })
    eq(unknown.ok, nil, "nothing known: can't tell, never a guess")
    eq(G.Eligibility({ equipLoc = "INVTYPE_NON_EQUIP" }, me).ok, false, "not equipment")
    eq(G.SkillFor("Shields", { Shield = true }), true, "Shields is the Shield skill")
    ITEM_CLASSES_ALLOWED = "Classes: %s"
    C_TooltipInfo = { GetHyperlink = function() return { lines = { { leftText = "Robe" }, { leftText = "Classes: Mage, Priest" } } } end }
    local classes = G.ClassesOf("item:1")
    eq(classes[1], "mage"); eq(classes[2], "priest")
    C_TooltipInfo = { GetHyperlink = function() return { lines = { { leftText = "Robe" } } } end }
    eq(G.ClassesOf("item:1"), false, "no class line")
    C_TooltipInfo = nil
    -- In the game: the warrior's skill list has no plate, so the advisor never offers the plate helm
    -- (the old class table would allow plate from 40), but the mail coif is offered.
    local meNow = G.Me()
    eq(meNow.armor.plate, nil); eq(meNow.armor.mail, true); eq(meNow.skillsMatch, true)
    eq(G:Compare("item:201"), nil, "no plate skill: not recommended")
    assert(G:Compare("item:202"), "mail is fine")
    GL:Run("inspect item:201")
    local out = Texts()
    has(out, "You can't wear it (yet)."); has(out, "skill: you don't know plate"); has(out, "won't suggest it")
end)

test("9202: two-handers are weighed against whole off-hand pairs you may use", function()
    local items = {
        { id = 1, slot = "mainhand", loc = "INVTYPE_2HWEAPON", score = 30 },
        { id = 2, slot = "mainhand", loc = "INVTYPE_WEAPON", score = 20 },
        { id = 3, slot = "offhand", loc = "INVTYPE_SHIELD", score = 15 },
        { id = 4, slot = "mainhand", loc = "INVTYPE_WEAPON", score = 18 },
    }
    local combos, left = GL.HandCombos(items, { shield = true, dualWield = false })
    eq(combos[1].kind, "pair"); eq(combos[1].main.id, 2); eq(combos[1].off.id, 3); eq(combos[1].total, 35)
    eq(left.dual, 2, "one-handers don't go in the off hand without dual wield")
    combos, left = GL.HandCombos(items, { shield = false, dualWield = false })
    eq(combos[1].kind, "two", "no shield skill: the two-hander wins"); eq(left.shield, 1)
    combos = GL.HandCombos(items, { shield = false, dualWield = true })
    eq(combos[1].kind, "pair"); eq(combos[1].off.id, 4, "dual wield: the second one-hander"); eq(combos[1].total, 38)
    local hands = GL.Hands(items, { shield = false })
    eq(hands.mainhand[1][1], 1); eq(#hands.offhand[1], 0, "the two-hander leaves the off hand empty")
    has(table.concat(GL.HandLines(GL.HandCombos(items, { shield = false })), "\n"), "you don't know shields")
end)

test("9203: set bonuses at each piece count, from the game's tooltip text", function()
    local fmt = { name = "%s (%d/%d)", bonus = "Set: %s", gray = "(%d) Set: %s" }
    local set = GL.ParseSet({ "Battlegear of Valor", "Head", "Battlegear of Valor (2/8)", "  Valor Helm", "|cff00ff00Set: +200 Armor.|r",
        "(4) Set: +10 Strength.", "(6) Set: Chance on hit to heal." }, fmt)
    eq(set.name, "Battlegear of Valor"); eq(set.have, 2); eq(set.total, 8)
    eq(#set.bonuses, 3); eq(set.bonuses[1].active, true); eq(set.bonuses[1].need, nil, "an active bonus's count isn't in the tooltip")
    eq(set.bonuses[2].need, 4)
    local rows = GL.SetScenarios(set)
    eq(#rows, 8)
    eq(#rows[1].active, 0); eq(rows[1].maybe[1], "+200 Armor.", "under what you wear: maybe")
    eq(rows[2].active[1], "+200 Armor.")
    eq(#rows[4].active, 2); eq(#rows[6].active, 3)
    eq(GL.ParseSet({ "Just a helm" }, fmt), nil, "no set line, no set")
end)

test("9204: missing, unsupported and conditional stats are labelled, never zeros", function()
    local u = G.StatUncertainty(nil, {}, nil)
    eq(u.missing, true); eq(u.labels[1], "missing")
    u = G.StatUncertainty({ [STR] = 5, ITEM_MOD_HIT_RATING_SHORT = 1, [STA] = 0 }, { [STR] = 1 }, { "Equip: Improves your chance to hit." })
    eq(u.unsupported[1], "ITEM_MOD_HIT_RATING_SHORT"); eq(#u.unsupported, 1, "a zero stat isn't listed"); eq(u.conditional, 1)
    has(table.concat(G.UncertaintyLines(u), "\n"), "effects")
    -- What you wear and can't score is not a 0 for the slot.
    worn = { [1] = "item:203" }
    local by, low, unknown = GL.Worn()
    eq(low.head, nil, "no low score from an unscored item"); eq(unknown.head, true); eq(by.head[1].unscored, true)
    worn = {}
    local _, low2, unknown2 = GL.Worn()
    eq(low2.head, 0, "an empty slot counts 0"); eq(unknown2.head, nil)
    eq((G:TooltipLine("item:203")), "AetherGuide: stats not loaded yet, not compared", "the tooltip says so")
    has(table.concat(GL.Unscored({ { id = 203, unscored = true }, { id = 202 } }), ","), "Unloaded Coif")
end)

test("9205: the reward worksheet weighs choices by your preferences", function()
    local choices = {
        { id = 1, name = "Sword", slot = "mainhand", score = 20, worn = 10, sell = 5000, eligible = true },
        { id = 2, name = "Ring", slot = "finger", score = 12, worn = 10, sell = 90000, eligible = true },
        { id = 3, name = "Robe", slot = "chest", score = 50, worn = 5, sell = 100, eligible = false },
        { id = 4, name = "Boots", slot = "feet", score = nil, sell = 100, eligible = nil },
    }
    local rows = GL.Worksheet(choices, {})
    eq(rows[1].choice.id, 1, "the biggest upgrade you can wear first"); eq(rows[1].gain, 10)
    eq(rows[#rows].choice.id, 3, "what you can't wear goes last")
    local r4
    for _, r in ipairs(rows) do if r.choice.id == 4 then r4 = r end end
    eq(r4.reasons[1], "unscored", "unscored is said")
    rows = GL.Worksheet(choices, { gold = 1 })
    eq(rows[1].choice.id, 2, "valuing gold: the dear ring")
    rows = GL.Worksheet(choices, { upgrade = 1, slot = "feet" })
    local p = GL.ParsePrefs("gold 2 upgrade 0.5 slot hands avoid feet")
    eq(p.gold, 2); eq(p.upgrade, 0.5); eq(p.slot, "hands"); eq(p.avoid, "feet")
end)

test("9206: the talent reset planner shows the cost you saw and its assumptions, and changes nothing", function()
    local plan = TP.RespecPlan({ current = { ["Fire: A"] = 2 }, picks = { "Fire: A", "Fire: A", "Fire: B" }, level = 20 })
    eq(plan.needed, false, "your points fit"); eq(plan.assumptions[1], "unknown", "no price known")
    plan = TP.RespecPlan({ current = { ["Frost: X"] = 3, ["Fire: A"] = 1 }, picks = { "Fire: A", "Fire: B" }, level = 20,
        seen = { cost = 50000, at = 1 }, money = 40000, reserve = 10000 })
    eq(plan.needed, true); eq(plan.offPoints, 3); eq(plan.spent, 4)
    eq(plan.cost, 50000); eq(plan.short, 10000); eq(plan.belowReserve, 20000)
    eq(plan.assumptions[1], "lastseen"); eq(plan.assumptions[2], "noauto")
    -- The price the game asks in the reset dialog is noted, the last one only.
    H.fire("CONFIRM_TALENT_WIPE", 70000)
    eq(AetherGuideCharDB.respecSeen and AetherGuideCharDB.respecSeen.cost, 70000, "noted from the game's dialog")
    local found = false
    for _, r in ipairs(E.HistoryBounds.RULES) do if r.path == "respecSeen" then found = true end end
    assert(found or E.HistoryBounds.EXEMPT.respecSeen, "saved key is accounted for")
    LearnTalent = function() error("talents must never be spent") end
    ConfirmTalentWipe = function() error("talents must never be reset") end
    AetherGuideCharDB.talentPlan = { picks = { "Fire: A" } }
    CA:Run("respec plan")
    has(Texts(), "never resets or spends talents")
end)

test("9207: the rank checklist lists the ranks your trainer showed that you lack", function()
    local book = { [20] = { "Heroic Strike (Rank 4)", "Rend (Rank 3)" }, [22] = { "Execute (Rank 2)" }, [30] = { "Cleave (Rank 3)" },
        [24] = { "Intercept" } }
    local known = { ["heroic strike"] = 4, rend = 2, execute = 1 }
    local rows = CT.RankChecklist(book, known, 22, { [20] = 3000, [22] = 4000 }, 2)
    eq(#rows, 3, "Heroic Strike 4 is yours; Cleave at 30 is too far; Intercept (24) is in range")
    eq(rows[1].name, "Rend"); eq(rows[1].rank, 3); eq(rows[1].ready, true); eq(rows[1].cost, 3000)
    eq(rows[2].name, "Execute"); eq(rows[2].cost, 4000)
    eq(rows[3].name, "Intercept"); eq(rows[3].rank, nil); eq(rows[3].ready, false)
    eq(#CT.RankChecklist({}, {}, 22, {}, 2), 0, "nothing from the trainer, nothing listed")
end)

test("9208: class quest reward cards link rewards to the chain and eligibility", function()
    local c = { id = 1638, status = "ready", minLevel = 10, pre = nil, turnin = { questId = 1665 },
        accept = { class = "WARRIOR", race = { "Human" }, excl = { 1679 } } }
    local pre = { [1638] = { 100 }, [100] = {}, [1665] = {} }
    local card = CT.Card(c, { rewards = function(q) return q == 1665 and { 6978, 6979 } or nil end,
        pre = function(q) return pre[q] end, done = function() return false end,
        chain = function(q) return GL.QuestChain(q, function(x) return pre[x] or {} end, function() return false end) end, level = 12 })
    eq(card.rewards[1], 6978, "rewards from the turn-in"); eq(#card.rewards, 2)
    eq(card.chain[1], 100, "the quest before it"); eq(card.verified, true)
    local kinds = {}
    for _, ch in ipairs(card.checks) do kinds[ch.kind] = ch end
    eq(kinds.class.ok, true); eq(kinds.level.ok, true); eq(kinds.excl.ok, nil, "ruling out another quest is a warning")
    local unverified = CT.Card(c, { rewards = function() return nil end, pre = function(q) return q == 1638 and { 999 } or nil end,
        done = function() return false end, chain = function() return { 999, 1638 } end, level = 5 })
    eq(unverified.verified, false, "a quest not in the data is said"); eq(#unverified.rewards, 0)
    local lvl
    for _, ch in ipairs(unverified.checks) do if ch.kind == "level" then lvl = ch end end
    eq(lvl.ok, false, "too low")
end)

test("9209: quizzes are optional, explained from the lesson, and change nothing", function()
    local lesson = CA.lessons.res_energy
    local why, page = CA.Explanation(lesson)
    eq(page, 2, "the page about energy over 100"); has(why, "wasted")
    eq(CA.Explanation({ check = { q = "Q", a = { "A" }, right = 1, why = "Because." } }), "Because.", "a lesson's own why first")
    local pick = CA.QuizPick({ { id = "a", check = {}, pages = {} }, { id = "b", check = {}, pages = {} }, { id = "c", pages = {} },
        { id = "d", check = {}, build = function() end } }, function(id) return id == "b" end, 3, 0)
    eq(#pick, 2, "only lessons with a question and fixed pages"); eq(pick[1].id, "b", "finished ones first, as a review")
    AetherGuideCharDB.classAcademy = nil
    CA:Run("quiz resource")
    has(Texts(), "Question 1 of")
    local q = CA.quiz
    local first = CA.lessons[q.ids[1]]
    local right = CA:QuizAnswer(first.check.right)
    eq(right, true)
    has(Texts(), "Why: ")
    eq(CA:IsDone(first.id), false, "a quiz doesn't mark a lesson done")
    CA:Run("quiz stop")
    eq(CA.quiz, nil)
    local db = AetherGuideCharDB.classAcademy
    eq(db and next(db.done or {}) or nil, nil, "nothing saved")
end)

test("9210: one set of role words, checked across lessons and translations", function()
    eq(CA.Term("damage"), "damage dealer")
    local audit = CA.TermAudit({ { source = "x", text = "The DPS should wait for the tank." }, { source = "y", text = "Use CC on the caster." },
        { source = "z", text = "Addicted to ddr" } })
    eq(#audit, 2, "dps and cc found, ddr isn't dd"); eq(audit[1].term, "damage dealer"); eq(audit[2].term, "crowd control")
    eq(#CA.TermAudit(CA:LessonTexts()), 0, "the add-on's own lessons use the role words")
    local tr = CA.TranslationAudit({ enUS = { tank = "tank" }, deDE = { tank = "Tank", healer = "Heiler",
        ["Find a tank first"] = "Such zuerst einen Tank", ["The tank leads"] = "Der Verteidiger führt" } })
    eq(tr.enUS, nil, "English is the source")
    local de = tr.deDE
    eq(#de.inconsistent, 1); eq(de.inconsistent[1].key, "The tank leads", "the one that words the role differently")
    local missingIds = table.concat(de.missing, ",")
    assert(missingIds:find("damage", 1, true) and not missingIds:find("tank", 1, true), missingIds)
    local SX = { GLOSSARY = {}, TERM_BY_ID = { tank = { id = "tank" } } }
    eq(CA.ExtendGlossary(SX), #CA.ROLE_TERMS - 1, "added once, an existing word kept")
    eq(SX.GLOSSARY[1].quiet, true, "explained on request, not on every step")
    CA:Run("glossary")
    has(Texts(), "Damage dealer:")
end)

H.done()
