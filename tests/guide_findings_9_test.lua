-- 9.0 certification line 04: shipped routes are judged per character, and
-- generated drafts as strictly as before (GuideGenerator.lua's
-- CharacterChecks, GuideQuality's QuestieDB links, StudioChecks' quest data,
-- GuideReliability's contradictions and hand-off). Each false-positive kind
-- the 9057 census counted is here with the real steps it came from:
--   either-or quests the step's excl closes      alt_alliance_duskwood_20_30 16-19
--   step conditions no character meets together   pack_dc_class_mage_alliance 8-11
--   "any one of" prerequisites (QuestieDB)        complete_alliance_1442 39-64
--   the reference against QuestieDB               alt_horde_finish_60 (6136)
--   a quest done in the guide before              nextGuideId chain
--   a breadcrumb                                  (QuestieDB's Forever data has none yet)
--   "abandoned" and "abandon and retake"          starter_horde_tirisfal_1_12 4-6,
--                                                 starter_skyborne_zephras_alliance_1_12,
--                                                 alt_alliance_scarlet_42_48 69-71
--   a next guide two guides lead into             group_horde_silverpine/barrens_12_20
--   the side from QuestieDB                       alt_horde_endgame_48_55 (5882)
-- and the real defects the per-character checks find (a dungeon pickup
-- before the hand-in it needs; an either-or quest the step doesn't close).
-- Run from the repo root: lua5.1 tests/guide_findings_9_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local realPrint = print
print = function() end
local E = UI.loadAddon(UI.tocFiles())
UI.login()
E:LoadModule("AetherGuide_QuestFacts")
print = realPrint
local GEN, GR, GQ = E.GuideGen, E.GuideReliability, E.GuideQuality

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function codes(list, code, severity)
    local n = 0
    for _, f in ipairs(list) do if f.code == code and (severity == nil or f.severity == severity) then n = n + 1 end end
    return n
end
local function copy(t)
    local o = {}
    for k, v in pairs(t) do o[k] = type(v) == "table" and copy(v) or v end
    return o
end
local function route(id, steps, extra)
    local g = { id = id, title = id, faction = "Alliance", steps = steps }
    for k, v in pairs(extra or {}) do g[k] = v end
    return g
end
local function draft(steps)
    return assert(GEN.NewDraft(copy(steps), { kind = "quests", title = "t", side = "Alliance" }))
end
print("AetherGuide 9.0 guide findings per character")

test("QuestieDB's links are loaded: side, all of, any one of, either-or", function()
    local d, asked = GQ:Questie(1079)
    eq(asked, true, "the data is there")
    eq(#d.any, 2, "Covert Ops - Alpha: any one of 1074, 1077")
    eq(#d.all, 0, "none needed all")
    local x = GQ:Questie(1793)
    eq(x.x[1], 1794, "Tome of Valor: either-or")
    eq(GQ:Questie(5882).side, "H", "Salve via Hunting is Horde")
    local none, asked2 = GQ:Questie(95218)
    eq(none, nil, "a Mount Hyjal quest QuestieDB doesn't have"); eq(asked2, true, "and that's known")
end)

-- alt_alliance_duskwood_20_30, steps 16-19 (as shipped).
local TOME = {
    { action = "ACCEPT", class = "PALADIN", questId = 1793, minLevel = 20, excl = { 1794 }, race = { "Human", "Dwarf" }, zoneMapId = 1453, x = 38.7, y = 32.8 },
    { action = "TURNIN", race = { "Human", "Dwarf" }, class = "PALADIN", questId = 1793, zoneMapId = 1453, x = 39.8, y = 29.8 },
    { action = "ACCEPT", class = "PALADIN", questId = 1794, minLevel = 20, excl = { 1793 }, race = { "Human", "Dwarf" }, zoneMapId = 1453, x = 39.8, y = 29.8 },
    { action = "TURNIN", race = { "Human", "Dwarf" }, class = "PALADIN", questId = 1794, zoneMapId = 1453, x = 39.8, y = 29.8 },
}

test("either-or quests the step's excl closes: no character takes both (alt Duskwood, Tome of Valor)", function()
    eq(codes(GEN.Semantic(route("tome", copy(TOME))), "exclusive"), 0, "shipped route")
    eq(codes(GEN.Semantic(draft(TOME)), "exclusive", "fatal"), 1, "the same steps in a draft are still fatal")
    -- Without the second step's excl the tracker offers 1794 after 1793 and the game says no.
    local open = copy(TOME); open[3].excl = nil
    eq(codes(GEN.Semantic(route("tome2", open)), "exclusive", "fatal"), 1, "QuestieDB's exclusiveTo the step doesn't close")
end)

-- pack_dc_class_mage_alliance, steps 8-11, with their excl taken off.
local JENNEA = {
    { action = "ACCEPT", class = "MAGE", questId = 1860, minLevel = 10, race = { "Human" }, zoneMapId = 1429, x = 43.2, y = 66.2 },
    { action = "TURNIN", race = { "Human" }, class = "MAGE", questId = 1860, zoneMapId = 1453, x = 49.6, y = 85.8 },
    { action = "ACCEPT", class = "MAGE", questId = 1879, minLevel = 10, race = { "Gnome" }, zoneMapId = 1426, x = 47.5, y = 52.1 },
    { action = "TURNIN", race = { "Gnome" }, class = "MAGE", questId = 1879, zoneMapId = 1455, x = 27.2, y = 8.3 },
}

test("step conditions: two either-or quests for different races are never both taken", function()
    eq(codes(GEN.Semantic(route("jennea", copy(JENNEA))), "exclusive"), 0, "a Human takes one, a Gnome the other")
    local same = copy(JENNEA); same[3].race = { "Human" }; same[4].race = { "Human" }
    eq(codes(GEN.Semantic(route("jennea2", same)), "exclusive", "fatal"), 1, "both for a Human mage")
end)

-- complete_alliance_1442, steps 39-47 and 62-64, the pickups without their pre.
local COVERT = {
    { action = "ACCEPT", questId = 1077, minLevel = 17, zoneMapId = 1453, x = 53, y = 86.6 },
    { action = "TURNIN", questId = 1077, zoneMapId = 1442, x = 59.5, y = 67.2 },
    { action = "ACCEPT", questId = 1079, minLevel = 17, zoneMapId = 1442, x = 59.5, y = 67.2 },
    { action = "COMPLETE", questId = 1079, zoneMapId = 1442, x = 66.1, y = 51.3 },
    { action = "TURNIN", questId = 1079, zoneMapId = 1442, x = 59.5, y = 67.2 },
    { action = "ACCEPT", questId = 1074, minLevel = 17, zoneMapId = 1455, x = 72.1, y = 51.9 },
    { action = "TURNIN", questId = 1074, zoneMapId = 1442, x = 59.5, y = 67.2 },
}

test("'any one of' prerequisites (QuestieDB's preQuestSingle): one handed in is enough (Covert Ops - Alpha)", function()
    eq(codes(GEN.Semantic(route("covert", copy(COVERT))), "prereqOrder"), 0, "1077 is handed in first")
    eq(codes(GEN.Semantic(draft(COVERT)), "prereqOrder", "fatal"), 1, "a draft reads the reference's list as all of them")
    -- Neither handed in first: a real defect.
    local late = { COVERT[3], COVERT[4], COVERT[5], COVERT[1], COVERT[2], COVERT[6], COVERT[7] }
    eq(codes(GEN.Semantic(route("covert2", copy(late))), "prereqOrder", "fatal"), 1, "taken before either")
end)

test("the reference against QuestieDB: QuestieDB has the quest and no such prerequisite (The Corpulent One)", function()
    -- alt_horde_finish_60 took 6136 before 6042 and 6133 are handed in; the
    -- reference lists 6022, 6042, 6133, QuestieDB none.
    local steps = {
        { action = "ACCEPT", questId = 6136, minLevel = 56, zoneMapId = 1423, x = 26.6, y = 74.8 },
        { action = "TURNIN", questId = 6136, zoneMapId = 1423, x = 26.6, y = 74.8 },
        { action = "ACCEPT", questId = 6042, minLevel = 52, zoneMapId = 1423, x = 26.6, y = 74.8 },
        { action = "TURNIN", questId = 6042, zoneMapId = 1423, x = 26.6, y = 74.8 },
    }
    assert(GQ:Reference(6136).pre[2] == 6042, "the reference lists 6042")
    eq(codes(GEN.Semantic(route("corpulent", copy(steps), { faction = "Horde" })), "prereqOrder"), 0, "QuestieDB wins")
end)

test("only the reference knows: to confirm in game, not fatal (Mount Hyjal, More of the Same)", function()
    local steps = {
        { action = "ACCEPT", questId = 95218, minLevel = 54, zoneMapId = 1979, x = 15.4, y = 52.0 },
        { action = "TURNIN", questId = 95218, zoneMapId = 1979, x = 15.6, y = 54.6 },
        { action = "ACCEPT", questId = 90750, minLevel = 54, zoneMapId = 1979, x = 15.6, y = 54.6 },
        { action = "TURNIN", questId = 90750, zoneMapId = 1979, x = 15.6, y = 54.6 },
    }
    local f, fatal = GEN.Validate(route("hyjal", steps))
    eq(codes(f, "prereqOrder", "confirm"), 1, "to confirm")
    eq(fatal, 0, "nothing fatal")
end)

test("a quest handed in by the guide before this one (nextGuideId) is done", function()
    local first = route("cert_chain_a", {
        { action = "ACCEPT", questId = 1077, zoneMapId = 1453, x = 53, y = 86.6 },
        { action = "TURNIN", questId = 1077, zoneMapId = 1442, x = 59.5, y = 67.2 },
    }, { nextGuideId = "cert_chain_b" })
    local second = route("cert_chain_b", {
        { action = "ACCEPT", questId = 1079, zoneMapId = 1442, x = 59.5, y = 67.2, pre = { 1077 }, preNeed = 1 },
        { action = "TURNIN", questId = 1079, zoneMapId = 1442, x = 59.5, y = 67.2 },
        { action = "TURNIN", questId = 1077, zoneMapId = 1442, x = 59.5, y = 67.2, optional = true },
    })
    eq(codes(GEN.Semantic(second), "prereqOrder"), 1, "alone, 1077 comes later")
    assert(E:RegisterGuide(first)); assert(E:RegisterGuide(second))
    eq(codes(GEN.Semantic(E:GetGuide("cert_chain_b")), "prereqOrder"), 0, "after the guide that hands it in")
    E:UnregisterGuide("cert_chain_a"); E:UnregisterGuide("cert_chain_b")
end)

test("a breadcrumb is never a prerequisite", function()
    local d = E.QuestFactsData
    local old = d.questFacts[91001]
    d.questLinks[91001], d.questLinks[91002] = "||", "||91001"
    d.questFacts[91001] = { bc = 91002 }
    local steps = {
        { action = "ACCEPT", questId = 91002, zoneMapId = 1429, x = 40, y = 60 },
        { action = "TURNIN", questId = 91002, zoneMapId = 1429, x = 40, y = 60 },
        { action = "ACCEPT", questId = 91001, zoneMapId = 1429, x = 40, y = 60 },
        { action = "TURNIN", questId = 91001, zoneMapId = 1429, x = 40, y = 60 },
    }
    eq(codes(GEN.Semantic(route("bc", steps)), "prereqOrder"), 0, "the lead-in comes after, and that's fine")
    d.questFacts[91001] = nil
    eq(codes(GEN.Semantic(route("bc2", copy(steps))), "prereqOrder", "fatal"), 1, "not a lead-in: it's needed first")
    d.questLinks[91001], d.questLinks[91002], d.questFacts[91001] = nil, nil, old
end)

test("a pickup before the hand-in it needs is still fatal (Blackfathom Deeps as it shipped)", function()
    local steps = {
        { action = "ACCEPT", questId = 1200, dungeon = "Blackfathom Deeps", minLevel = 18, faction = "Alliance", pre = { 1198 }, preNeed = 1, zoneMapId = 221, gameWaypoint = true },
        { action = "TURNIN", questId = 1198, dungeon = "Blackfathom Deeps", faction = "Alliance", zoneMapId = 221, gameWaypoint = true },
        { action = "TURNIN", questId = 1200, dungeon = "Blackfathom Deeps", faction = "Alliance", zoneMapId = 221, gameWaypoint = true },
    }
    local g = route("bfd", steps, { faction = "Both" })
    eq(codes(GEN.Semantic(g), "prereqOrder", "fatal"), 1, "fatal")
    local fixed = route("bfd2", { copy(steps[2]), copy(steps[1]), copy(steps[3]) }, { faction = "Both" })
    eq(codes(GEN.Semantic(fixed), "prereqOrder"), 0, "after the hand-in, as the pack now has it")
end)

test("the side comes from QuestieDB where it has the quest; the reference alone is to confirm", function()
    local ref = E.GuideQuestReference
    local old = ref[5882]
    ref[5882] = "52|A|"     -- the reference says Alliance; QuestieDB says Horde
    local g = route("salve", { { action = "ACCEPT", questId = 5882, zoneMapId = 1448, x = 34.7, y = 52.8 } }, { faction = "Horde" })
    local _, fatal = GEN.Validate(g)
    eq(fatal, 0, "a Horde quest on a Horde route")
    local a = route("salve2", { { action = "ACCEPT", questId = 5882, zoneMapId = 1448, x = 34.7, y = 52.8 } })
    local f, fatal2 = GEN.Validate(a)
    eq(fatal2, 1, "on an Alliance route it's wrong")
    ref[5882] = old
    -- Shen'dralas: QuestieDB hasn't got it, the reference says Horde.
    ref[93062] = ref[93062] or "48|H|"
    local s = route("shen", { { action = "ACCEPT", questId = 93062, zoneMapId = 2523, x = 50, y = 50 } })
    local f3, fatal3 = GEN.Validate(s)
    eq(fatal3, 0, "not fatal")
    eq(codes(f3, "studio.data", "confirm"), 1, "to confirm in game")
end)

test("'abandoned' and 'abandon and retake' aren't an order to abandon (Tirisfal, Zephras Isle, Scarlet)", function()
    local tir = route("tir", {
        { action = "ACCEPT", class = "WARLOCK", questId = 1470, zoneMapId = 1420, x = 31, y = 66.4, note = "Warlock: accept Piercing the Veil from Venya Marthand. This is the quest for your Imp, your first demon." },
        { action = "COMPLETE", class = "WARLOCK", questId = 1470, zoneMapId = 1420, x = 32.9, y = 61.6, note = "Warlock: Piercing the Veil: Kill Rattlecage Skeletons (level 2-3) around the abandoned smithy near Deathknell for 3 Rattlecage Skulls." },
        { action = "TURNIN", class = "WARLOCK", questId = 1470, zoneMapId = 1420, x = 31, y = 66.4, note = "Warlock: turn in Piercing the Veil to Venya Marthand." },
    }, { faction = "Horde" })
    eq(#GR.Contradictions(tir), 0, "the abandoned smithy")
    eq(GR.SaysAbandon({ note = "Aid For The Refugees: 8 Abandoned Belongings." }), false, "Abandoned Belongings")
    eq(GR.SaysAbandon({ note = "Use Evocation if you run low. Abandon and retake the quest if it goes badly." }), false, "abandon and retake")
    eq(GR.SaysAbandon({ note = "Target Shenthul and type /salute. If it doesn't count, abandon the quest and try again." }), false, "try again")
    eq(GR.SaysAbandon({ note = "Abandon The Exorcism: the next step takes another way." }), true, "an order to abandon")
    local bad = route("abandon", {
        { action = "ACCEPT", questId = 1955, zoneMapId = 1445, x = 46.1, y = 57.1 },
        { action = "COMPLETE", questId = 1955, zoneMapId = 1445, x = 46.1, y = 57.1, note = "Abandon The Exorcism now." },
        { action = "TURNIN", questId = 1955, zoneMapId = 1445, x = 46.1, y = 57.1 },
    })
    eq(#GR.Contradictions(bad), 1, "still found when it says so")
end)

test("a next guide two guides lead into: its turn-in for the other way in is advice, not fatal", function()
    -- group_horde_barrens_12_20 leaves 5723 in the log; group_horde_silverpine_12_20
    -- hands it in; both lead to group_horde_stonetalon_20_30, which hands it in at 190.
    local function q(a, id) return { action = a, questId = id, dungeon = "Ragefire Chasm", groupSize = 5, zoneMapId = 1454, x = 50, y = 50 } end
    local all = {
        silver = { id = "silver", faction = "Horde", nextGuideId = "stone", steps = { q("ACCEPT", 5723), q("COMPLETE", 5723), q("TURNIN", 5723) } },
        barrens = { id = "barrens", faction = "Horde", nextGuideId = "stone", steps = { q("ACCEPT", 5723), q("COMPLETE", 5723) } },
        stone = { id = "stone", faction = "Horde", steps = { q("TURNIN", 5723) } },
    }
    local f = GR.Handoff(all.silver, all)
    eq(#f, 1, "said"); eq(f[1].severity, 2, "advice: the other way in needs it")
    all.barrens = nil
    eq(GR.Handoff(all.silver, all)[1].severity, 3, "with only this way in it's fatal")
end)

test("hand-off per character: a class step handed in before and expected again is found", function()
    local all = {
        a = { id = "a", faction = "Alliance", nextGuideId = "b", steps = {
            { action = "ACCEPT", questId = 1860, class = "MAGE", zoneMapId = 1429, x = 43.2, y = 66.2 },
            { action = "TURNIN", questId = 1860, class = "MAGE", zoneMapId = 1453, x = 49.6, y = 85.8 } } },
        b = { id = "b", faction = "Alliance", steps = {
            { action = "TURNIN", questId = 1860, class = "MAGE", zoneMapId = 1453, x = 49.6, y = 85.8 } } },
    }
    local f = GR.Handoff(all.a, all)
    eq(#f, 1, "found for a mage"); eq(f[1].severity, 3, "fatal")
end)

realPrint(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
