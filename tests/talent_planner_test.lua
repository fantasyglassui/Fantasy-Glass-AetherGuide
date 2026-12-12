-- 8.1 phase 18 (TalentPlanner.lua): the talent simulator, the build checker,
-- your own plan and the spec change guide. Talents come from a fake game
-- talent window (tests/talent_fixture.lua) with arrows (GetTalentPrereqs).
-- Run from the repo root: lua5.1 tests/talent_planner_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "DataLayer.lua", "PackData.lua",
    "Panels.lua", "CharacterGrowth.lua", "Talents.lua", "PerCharacter.lua", "TalentOrder.lua", "ClassAdvice.lua", "ClassCards.lua",
    "AbilityCenter.lua", "ClassAcademy.lua", "ClassAcademyLessons.lua", "ClassTimeline.lua", "TalentPlanner.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local TP, CA = E.TalentPlanner, E.ClassAcademy
local TT = dofile("tests/talent_fixture.lua")
print("AetherGuide talent planner")

AetherGuideCharDB = AetherGuideCharDB or {}
H.player.class, H.player.level = "MAGE", 30
TT.installClient()

-- Arrows: Ice Block needs Cold Snap, Ice Barrier needs Ice Block, Combustion
-- needs Critical Mass (tier, column of the source).
local ARROWS = { ["Frost:5:2"] = { 3, 2 }, ["Frost:7:2"] = { 5, 2 }, ["Fire:7:2"] = { 5, 2 } }
function GetTalentPrereqs(tab, i)
    local t = TT.tabs[tab]
    local x = t and t.talents[i]
    local a = x and ARROWS[t.name .. ":" .. x.tier .. ":" .. x.column]
    if a then return a[1], a[2], true end
end

-- Spending points would be an error here: nothing may call it.
function LearnTalent() error("LearnTalent was called") end

local shown = {}
E.CharacterHub.Show = function(key, title, lines) shown = { key = key, title = title, lines = lines } end
local function Texts()
    local out = {}
    for _, l in ipairs(shown.lines or {}) do out[#out + 1] = (type(l) == "table" and l.text or l):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    return table.concat(out, "\n")
end
local function Run(rest) E.slashCommands.academy.fn(rest); return Texts() end

E:RegisterGuide(TT.classGuide())
E:RegisterPackData("classCards", { MAGE = {
    spells = { ["Frostbolt"] = { 116, 4 }, ["Cold Snap"] = { 12472, 20, 1 }, ["Ice Block"] = { 11958, 30, 1 },
        ["Fireball"] = { 133, 1 }, ["Pyroblast"] = { 11366, 20, 1 }, ["Scorch"] = { 2948, 22 } },
    rotations = {
        { spec = "frost", specName = "Frost", lo = 20, hi = 60, lines = { "Frostbolt." }, spells = { "Frostbolt", "Cold Snap" } },
        { spec = "fire", specName = "Fire", lo = 20, hi = 60, lines = { "Fireball." }, spells = { "Fireball", "Scorch", "Pyroblast" } },
    } } })

local function K(...) local t = {}; for i, x in ipairs({ ... }) do t[i] = x end; return t end
local function Rep(t, key, n) for _ = 1, n do t[#t + 1] = key end; return t end

test("points by level: one a level from 10, 51 by 60", function()
    eq(TP.PointsAt(9), 0); eq(TP.PointsAt(10), 1); eq(TP.PointsAt(30), 21); eq(TP.PointsAt(60), 51); eq(TP.PointsAt(70), 51)
    eq(TP.LevelOf(1), 10); eq(TP.LevelOf(51), 60)
end)

test("the game's tree, with arrows matched to talents", function()
    local tree = TP.ReadTree()
    eq(#tree.tabs, 3, "three trees")
    local ib = tree.byKey["Frost: Ice Block"]
    eq(ib.maxRank, 1); eq(ib.tier, 5)
    eq(ib.prereqs[1], "Frost: Cold Snap", "Ice Block's arrow")
    eq(#tree.byKey["Frost: Ice Shards"].prereqs, 0, "no arrow")
end)

test("simulate: rows, ranks, arrows and missing talents", function()
    local tree = TP.ReadTree()
    -- Ice Shards (row 2) before 5 points in Frost: refused.
    local sim = TP.Simulate(tree, Rep(Rep({}, "Frost: Ice Shards", 1), "Frost: Improved Frostbolt", 5))
    eq(sim.issues[1].kind, "row", "row 2 too early"); eq(sim.issues[1].pick, 1)
    eq(sim.ranks["Frost: Improved Frostbolt"], 5, "the rest goes on")
    -- Six ranks of a five-rank talent.
    sim = TP.Simulate(tree, Rep({}, "Frost: Improved Frostbolt", 6))
    eq(sim.issues[1].kind, "rank"); eq(sim.used, 5)
    -- An arrow: Ice Block without Cold Snap.
    local picks = Rep(Rep(Rep({}, "Frost: Improved Frostbolt", 5), "Frost: Ice Shards", 5), "Frost: Piercing Ice", 3)
    Rep(picks, "Frost: Frostbite", 3); Rep(picks, "Frost: Shatter", 5); Rep(picks, "Frost: Ice Block", 1)
    sim = TP.Simulate(tree, picks)
    eq(sim.issues[#sim.issues].kind, "arrow", "needs Cold Snap"); eq(sim.issues[#sim.issues].need, "Frost: Cold Snap")
    -- A talent the game doesn't have.
    sim = TP.Simulate(tree, K("Fire: Gone", "Fire: Impact"))
    eq(sim.issues[1].kind, "missing"); eq(sim.used, 1)
    -- A budget: points by level 12 are 3.
    sim = TP.Simulate(tree, Rep({}, "Frost: Improved Frostbolt", 5), { budget = TP.PointsAt(12) })
    eq(sim.used, 3); eq(sim.left, 2); eq(sim.steps[3].point, 3)
    -- From the ranks you have: what you have is passed over.
    sim = TP.Simulate(tree, Rep({}, "Frost: Improved Frostbolt", 5), { start = { ["Frost: Improved Frostbolt"] = 2 }, budget = 1 })
    eq(sim.used, 1); eq(sim.steps[1].rank, 3); eq(sim.steps[1].point, 3)
end)

test("fits: points you spent the build's way, or not", function()
    eq(TP.Fits({ ["Frost: Improved Frostbolt"] = 3 }, Rep({}, "Frost: Improved Frostbolt", 5)), true)
    local ok, off = TP.Fits({ ["Fire: Impact"] = 2, ["Frost: Improved Frostbolt"] = 3 }, Rep({}, "Frost: Improved Frostbolt", 2))
    eq(ok, false); eq(#off, 2); eq(off[1].key, "Fire: Impact"); eq(off[2].n, 1)
end)

test("validate: errors, warnings and notes in plain words", function()
    local tree = TP.ReadTree()
    local picks = Rep(Rep({}, "Frost: Ice Shards", 1), "Fire: Gone", 1)
    local f = TP.Validate(tree, picks, { current = { ["Fire: Impact"] = 1 }, level = 20 })
    local kinds = {}
    for _, x in ipairs(f) do kinds[x.kind] = x end
    assert(kinds.row and kinds.row.severity == 3, "row")
    assert(kinds.row.text:find("needs 5 points in its tree first, and there are 0", 1, true), kinds.row.text)
    assert(kinds.missing and kinds.missing.severity == 2, "missing")
    assert(kinds.short and kinds.short.severity == 1, "unfinished")
    assert(kinds.level and kinds.level.text:find("at level 20 you have 11", 1, true), "fewer than your level")
    assert(kinds.off and kinds.off.text:find("Fire: Impact x1", 1, true), "off-plan points")
    eq(f[1].severity, 3, "errors first")
    local over = Rep({}, "Frost: Improved Frostbolt", 52)
    local found
    for _, x in ipairs(TP.Validate(tree, over)) do if x.kind == "over" then found = x end end
    assert(found and found.text:find("52 points: only 51", 1, true), "over 51")
    eq(#TP.Validate({ tabs = {}, byKey = {} }, picks), 1, "no tree yet: one note")
end)

test("/ag academy check: the class guide's builds and your plan", function()
    local t = Run("check")
    assert(t:find("Frost (51 points)", 1, true) and t:find("Fire (51 points)", 1, true), t)
    assert(t:find("Fire: Gone isn't in this game's talent window", 1, true), t)
    t = Run("check frost")
    assert(not t:find("Fire (51", 1, true), "one build")
end)

test("the guide check runs on your class guide's builds only", function()
    local g = E:GetGuide("pack_dc_class_mage_alliance")
    local f = E:CheckGuide(g)
    local mine = {}
    for _, x in ipairs(f) do if x.check == "talentBuilds" then mine[#mine + 1] = x end end
    assert(#mine > 0, "findings")
    assert(mine[1].text:find("^Frost: ") or mine[1].text:find("^Fire: "), mine[1].text)
    for _, x in ipairs(mine) do assert(x.severity >= 2, "notes are left out") end
    local other = { id = "x", kind = "class", class = "WARRIOR", talentBuilds = { { id = "a", picks = { "Arms: Nope" } } }, steps = {} }
    for _, x in ipairs(E:CheckGuide(other)) do assert(x.check ~= "talentBuilds", "another class can't be checked here") end
end)

test("your plan: from a build, add, undo, clear, capped at 51", function()
    local t = Run("plan")
    assert(t:find("You have no plan yet", 1, true), t)
    t = Run("plan from frost")
    assert(t:find("copy of Frost (51 points)", 1, true), t)
    eq(#AetherGuideCharDB.talentPlan.picks, 51)
    t = Run("plan add ice shards")
    assert(t:find("at most 51", 1, true), t)
    Run("plan clear")
    eq(#AetherGuideCharDB.talentPlan.picks, 0)
    t = Run("plan add improved frostbolt 9")
    assert(t:find("Frost: Improved Frostbolt x5", 1, true), "only its five ranks: " .. t)
    t = Run("plan add ice shards 2")
    assert(t:find("Added Frost: Ice Shards x2", 1, true), t)
    t = Run("plan add winter's chill")
    assert(t:find("Can't be followed:", 1, true), "a row too far is said at once: " .. t)
    Run("plan undo")
    eq(#AetherGuideCharDB.talentPlan.picks, 7)
    t = Run("plan add nothing like it")
    assert(t:find("No talent called", 1, true), t)
    t = Run("plan")
    assert(t:find("1. Frost: Improved Frostbolt x5, 6. Frost: Ice Shards x2", 1, true), t)
    t = Run("check plan")
    assert(t:find("Your plan (7 points)", 1, true) and t:find("Unfinished: 7 of 51", 1, true), t)
end)

test("simulator: from your talents when they fit, else from a reset; nothing spent", function()
    TT.reset()
    TT.ranks["Frost: Improved Frostbolt"] = 3
    local t = Run("sim frost 14")
    assert(t:find("Frost at level 14", 1, true) and t:find("nothing changes", 1, true), t)
    assert(t:find("From the talents you have now.", 1, true), t)
    assert(t:find("Points: Frost 5, Fire 0, Arcane 0 (5 of 5).", 1, true), t)
    assert(t:find("Level 13: Improved Frostbolt 4/5", 1, true), t)
    eq(TT.ranks["Frost: Improved Frostbolt"], 3, "your talents are untouched")
    TT.ranks["Fire: Impact"] = 2
    t = Run("sim frost 60")
    assert(t:find("fresh reset", 1, true), t)
    assert(t:find("Level 10: Improved Frostbolt 1/5", 1, true), t)
    TP.SHOW_STEPS = 40
    t = Run("sim fire 40")
    TP.SHOW_STEPS = 24
    assert(t:find("Pyroblast 1/1 (a new ability)", 1, true), t)
    assert(t:find("can't be taken here: /ag academy check fire", 1, true), t)
    t = Run("sim plan 20")
    assert(t:find("Your plan at level 20", 1, true), t)
    t = Run("sim nothing")
    assert(t:find("Name a build or your plan", 1, true), t)
    TT.reset()
end)

test("changing spec: role, reset, first picks, new abilities, checklist", function()
    TT.reset()
    E.TalentOrder:SetSpec("frost")
    TT.ranks["Frost: Improved Frostbolt"] = 5
    TT.ranks["Frost: Elemental Precision"] = 3
    local t = Run("switch fire")
    assert(t:find("Changing to Fire", 1, true), t)
    assert(t:find("8 of your 8 points aren't in it", 1, true), t)
    assert(t:find("At your level it takes: Improved Fireball 5", 1, true), t)
    assert(t:find("New on its rotation card: Fireball (level 1), Scorch (level 22), Pyroblast (talent).", 1, true), t)
    assert(t:find("Used less: Frostbolt, Cold Snap.", 1, true), t)
    assert(t:find("1. Reset your talents at your class trainer.", 1, true), t)
    assert(t:find("/ag spec fire", 1, true), t)
    t = Run("switch")
    assert(t:find("Which build?", 1, true) and t:find("Fire (fire)", 1, true) and not t:find("Frost (frost)", 1, true), t)
    TT.reset()
    t = Run("switch fire")
    assert(t:find("nothing to reset", 1, true), t)
    assert(not t:find("Reset your talents", 1, true), t)
end)

H.done()
