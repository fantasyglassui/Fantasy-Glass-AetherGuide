-- 9.0 work order 19, dungeon navigation and encounter education (9161-9170):
--   9161 access card               9162 boss optionality      9163 mechanic glossary links
--   9164 wipe recovery             9165 quest pickups         9166 loot eligibility
--   9167 simpler route variant     9168 evidence cards        9169 lockouts
--   9170 exit and onward card
-- Nothing here reads the combat log (closed on this client).
-- Run from the repo root: lua5.1 tests/dungeon_navigation_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function has(text, part) assert(tostring(text):find(part, 1, true), ("expected %q in:\n%s"):format(part, tostring(text))) end
local function hasnt(text, part) assert(not tostring(text):find(part, 1, true), ("did not expect %q in:\n%s"):format(part, tostring(text))) end
local function J(t) return table.concat(t, "\n") end
print("9.0 dungeon navigation and encounter education (9161-9170)")

local IR, IM, DD, P = E.InstanceRoutes, E.InstanceMastery, E.DungeonData, E.Planner
assert(IR, "InstanceRoutes loaded")
local names = { [1436] = "Westfall", [291] = "Deadmines", [1453] = "Stormwind City", [1429] = "Elwynn Forest" }
C_Map.GetMapInfo = function(id) return { mapID = id, name = names[id] or ("Map " .. tostring(id)), mapType = 3, parentMapID = 1415 } end

local g = { id = "wt_dm_9", title = "Deadmines walkthrough", kind = "walkthrough", faction = "Both", dungeon = "The Deadmines",
    instanceId = 36, minLevel = 15, maxLevel = 21, mapIds = { 291 }, entrance = { zoneMapId = 1436, x = 42.5, y = 71.7 }, pack = "dc9",
    bosses = {
        { name = "Rhahk'Zor", npcId = 644, where = "behind the first door, in the mine",
          tactics = { all = "He hits hard: the tank holds him in the doorway while the others stay out of melee.", tank = "Hold threat; face him away.", healer = "Keep the tank up." } },
        { name = "Miner Johnson", npcId = 3586, where = "a rare in the tunnels" },
        { name = "Sneed", npcId = 643 },
        { name = "Cookie", npcId = 645, where = "in the galley", build = "1.15.6", reviewed = "2026-11-02" },
        { name = "Edwin VanCleef", npcId = 639, where = "on the top deck of the ship",
          tactics = { all = "At half health he calls adds: kill them, then him. Interrupt nothing; just watch threat.", damage = "Kill the adds first, then VanCleef." } } },
    tips = { { text = "Defias casters cast from range: use line of sight to pull them." }, { text = "Edwin VanCleef calls two adds at half health." },
        { text = "You need a key from the Defias to enter the side door." } },
    steps = {
        { action = "TRAVEL", zoneMapId = 1436, x = 42.5, y = 71.7, radius = 40, optional = true, note = "The entrance." },
        { action = "BOSS", zoneMapId = 291, x = 36.5, y = 61.7, bossIndex = 1, note = "Kill Rhahk'Zor." },
        { action = "BOSS", zoneMapId = 291, x = 52.7, y = 50.2, bossIndex = 2, optional = true, note = "Kill Miner Johnson." },
        { action = "BOSS", bossIndex = 3, faction = "Horde", note = "Kill Sneed." },
        { action = "BOSS", bossIndex = 4, optional = true, note = "Kill Cookie." },
        { action = "BOSS", bossIndex = 5, note = "Kill Edwin VanCleef." } } }
assert(E:RegisterGuide(g))

test("9161 the access card: who it's for, what its text says you need, and the way to the entrance", function()
    local f = IR:AccessFacts(g)
    eq(f.entrance.zone, "Westfall", "entrance zone")
    local text = J(IR.AccessLines(f))
    has(text, "The walkthrough is for levels 15 to 21.")
    has(text, "Made for a dungeon group.")
    has(text, "The walkthrough says: You need a key from the Defias to enter the side door.")
    has(text, "Entrance (documented): Westfall 42.5, 71.7.")
    has(text, "From here:")
    local raid = J(IR.AccessLines({ minLevel = 60, maxLevel = 60, level = 52, faction = "Horde", mine = "Alliance", raidSize = 40, said = {},
        attune = { { title = "Molten Core attunement", done = false } } }))
    has(raid, "You're 52: below it."); has(raid, "for the Horde side, not yours"); has(raid, "raid of up to 40")
    has(raid, "[ ] Attunement: Molten Core attunement (not done yet)."); has(raid, "No entrance in the data")
    has(J(IR.AccessLines({ said = {}, attune = {} })), "No key, attunement or other entry rule")
end)

test("9162 bosses are required, optional, not for you or not on the way you picked", function()
    local marks = IM.BossMarks(g, function(s) return E:IsStepApplicable(s) end)
    local rows = IR.Matrix(g, marks, nil)
    eq(rows[1].state, "required", "Rhahk'Zor"); eq(rows[2].state, "optional", "Miner Johnson")
    eq(rows[3].state, "unavailable", "Sneed is Horde only"); eq(rows[3].why, "notyou", "why")
    eq(rows[4].state, "optional", "Cookie"); eq(rows[5].state, "required", "VanCleef")
    local wing = IR.Matrix(g, marks, { 1, 2 })
    eq(wing[5].state, "off", "not on this way")
    local text = J(IR.MatrixLines(rows))
    has(text, "3. Sneed: not for you (its step isn't for your character (side, class or level))")
    has(text, "2 required, 2 optional, 1 not for you, 0 not on this way.")
    local nostep = IM.BossMarks({ bosses = { { name = "A" } }, steps = {} }, nil)
    eq(nostep.unavailable[1], "nostep", "no step for it")
end)

test("9163 each documented mechanic word links to its glossary entry and your role's line", function()
    local SX = E.StepExperience
    local links = IR.MechanicLinks(g.bosses[5], E.DungeonAtlas.TipsFor(g.tips, g.bosses[5].name), "damage", SX)
    local byTerm = {}
    for _, l in ipairs(links) do byTerm[l.term] = l end
    assert(byTerm.adds, "adds linked"); assert(byTerm.threat, "threat linked"); assert(byTerm.interrupt, "interrupt linked")
    has(byTerm.adds.explain, "Adds: extra enemies")
    eq(byTerm.adds.role, "Kill the adds first, then VanCleef.", "the damage dealer's line names the adds")
    local text = J(IR.LinkLines(links, "damage dealer"))
    has(text, "[adds] Adds:"); has(text, "For you (damage dealer): Kill the adds first"); has(text, "More: /ag explain adds")
    local tank = IR.MechanicLinks(g.bosses[1], {}, "tank", SX)
    local t2 = {}
    for _, l in ipairs(tank) do t2[l.term] = l end
    assert(t2.threat and t2.melee, "threat and melee")
    has(J(IR.LinkLines(IR.MechanicLinks({ name = "x" }, {}, "tank", SX))), "No glossary words")
end)

test("9164 after a wipe: the regroup spot, what's down and what's next, as text only", function()
    local WT = E.Walkthrough
    local old = WT.IsKilled
    WT.IsKilled = function(_, _, i) return i <= 2 end
    local f = IR:RecoveryFacts(g)
    WT.IsKilled = old
    local text = J(IR.RecoveryLines(f))
    has(text, "Regroup at the entrance (documented): Westfall 42.5, 71.7.")
    has(text, "Seen down this run: Rhahk'Zor, Miner Johnson.")
    has(text, "Next boss still up: Sneed.")
    has(J(IR.RecoveryLines({ down = {}, next = nil })), "No regroup spot in the data")
    -- A death inside shows the line under the step for a while.
    eq(IR.DeathLine({ iid = 36, at = 1000 }, g, 1100) ~= nil, true, "shown")
    eq(IR.DeathLine({ iid = 36, at = 1000 }, g, 1000 + IR.WIPE_SHOWN + 1), nil, "gone later")
    eq(IR.DeathLine({ iid = 99, at = 1000 }, g, 1100), nil, "another dungeon")
end)

test("9165 quests picked up outside, where, and which aren't in your log", function()
    local quests = {
        { questId = 166, title = "The Defias Brotherhood", state = "take", pickup = "Accept The Defias Brotherhood from Gryan Stoutmantle.",
          acceptStep = { action = "ACCEPT", zoneMapId = 1436, x = 56.3, y = 47.5 } },
        { questId = 214, title = "Red Silk Bandanas", state = "log", acceptStep = { action = "ACCEPT", zoneMapId = 1436, x = 56.6, y = 47.4 } },
        { questId = 2040, title = "Underground Assault", state = "later", acceptStep = { action = "ACCEPT", zoneMapId = 1453, x = 40, y = 50 } },
        { questId = 9, title = "Inside job", state = "take", acceptStep = { action = "ACCEPT", zoneMapId = 291, x = 10, y = 10 } },
        { questId = 10, title = "No pickup", state = "log" } }
    local list = IR.Pickups(quests, g, function(m) return names[m] end)
    eq(#list, 3, "outside pickups only")
    eq(list[1].accepted, false, "not accepted first")
    local text = J(IR.PickupLines(list))
    has(text, "[ ] The Defias Brotherhood - Westfall 56.3, 47.5 (not in your log)")
    has(text, "Accept The Defias Brotherhood from Gryan Stoutmantle.")
    has(text, "[ ] Underground Assault - Stormwind City 40.0, 50.0 (not in your log; your level is too low for it yet)")
    has(text, "[x] Red Silk Bandanas"); hasnt(text, "Inside job")
end)

test("9166 where an item comes from is kept apart from who can use it", function()
    local bits = E.DungeonGear.CLASS_BITS
    local plate = { 3, 30, 5, 4, 4, bits.WARRIOR + bits.PALADIN }
    local text = J(IR.EligibilityLines(1, plate, { { dungeon = "The Deadmines", boss = "Edwin VanCleef" } },
        { level = 20, class = "MAGE", armor = { cloth = true } }, bits))
    has(text, "Where it comes from:\n  Drops from Edwin VanCleef in The Deadmines.")
    has(text, "Needs level 30; you're 20.")
    has(text, "Only for: Paladin, Warrior. Not your class.")
    has(text, "It's plate: the game says you can't wear it yet.")
    has(text, "both parts above count")
    local cloth = J(IR.EligibilityLines(2, { 3, 18, 5, 4, 1, -1 }, {}, { level = 20, class = "MAGE", armor = nil }, bits))
    has(cloth, "No source in the add-on's loot data."); has(cloth, "Needs level 18: you have it."); has(cloth, "Any class.")
    has(cloth, "the game didn't say whether you can wear it")
    has(J(IR.EligibilityLines(3, nil, {}, { level = 20 }, bits)), "No use restrictions in the add-on's data")
    has(J(IR.EligibilityLines(4, { 3, 20, 13, 2, 7, -1 }, {}, { level = 20 }, bits)), "A weapon")
end)

test("9167 the ways through include the simpler one from the walkthrough's own optional marks", function()
    local marks = IM.BossMarks(g, function(s) return E:IsStepApplicable(s) end)
    local opts = IM.RouteOptions(g, { need = {}, optional = marks.optional, unavailable = marks.unavailable, belowLevel = true })
    local req
    for _, o in ipairs(opts) do if o.key == "required" then req = o end end
    assert(req, "a required-only way")
    eq(table.concat(req.bosses, ","), "1,5", "Rhahk'Zor and VanCleef")
    eq(req.verified, true, "from the walkthrough's data")
    has(req.when, "below the walkthrough's level range")
    local none = IM.RouteOptions(g, { need = {} })
    for _, o in ipairs(none) do eq(o.key ~= "required", true, "no marks, no simpler way") end
end)

test("9168 each mechanic summary shows its source, build and last review, or that none is recorded", function()
    local pack = { id = "dc9", title = "Dungeons and classes pack", version = "1.3.0" }
    local cards = IR.EvidenceCards(g, g.bosses[1], pack, {})
    eq(#cards, 4, "everyone, tank, healer, where")
    local text = J(IR.EvidenceLines(cards, "1.15.7", { pulls = 3, kills = 1, wipes = 2 }))
    has(text, "Source: Dungeons and classes pack 1.3.0. Build: not recorded. Last review: not recorded.")
    has(text, "Your own pulls (learned from your play): 3, 1 kills, 2 wipes.")
    local cookie = J(IR.EvidenceLines(IR.EvidenceCards(g, g.bosses[4], pack, {}), "1.15.7"))
    has(cookie, "Build: 1.15.6. Last review: 2026-11-02."); has(cookie, "Recorded on build 1.15.6; you're on 1.15.7: check it again.")
    has(J(IR.EvidenceLines({}, nil)), "No mechanic summary in the data")
end)

test("9169 lockouts are told as the game showed them, read through Plain, without promising entry", function()
    local secret = setmetatable({}, { __tostring = function() return "secret" end })
    local oldPlain, oldN, oldInfo = E.Plain, GetNumSavedInstances, GetSavedInstanceInfo
    E.Plain = function(v) if v == secret then return nil end return oldPlain(v) end
    GetNumSavedInstances = function() return 2 end
    GetSavedInstanceInfo = function(i)
        if i == 1 then return "The Deadmines", 77, 7200, 1, true, false, false, false, 5, "Normal", 5, 2 end
        return secret, 1, 100, 1, true
    end
    local list = P:Lockouts()
    E.Plain, GetNumSavedInstances, GetSavedInstanceInfo = oldPlain, oldN, oldInfo
    eq(#list, 1, "the hidden one is left out")
    eq(list[1].down, 2, "bosses down"); assert(list[1].at, "when it was read")
    local text = J(P.LockoutFor(list, "Deadmines"))
    has(text, "The Deadmines (Normal)"); has(text, "Saved with 2 of 5 bosses down.")
    has(text, "the game said it resets in"); has(text, "Reset times can move")
    local none = J(P.LockoutFor(list, "Shadowfang Keep"))
    has(none, "No lockout seen for Shadowfang Keep."); has(none, "the game decides at the door")
end)

test("9170 the way out and on: the documented entrance, hand-ins with how far, then the route", function()
    eq(IR.ExitLine(g), "Out: the walkthrough's entrance in Westfall 42.5, 71.7 (documented).", "exit line")
    local text = J(IR.ExitLines({ exit = IR.ExitLine(g), turnins = { { title = "The Defias Brotherhood", zone = "Westfall", x = 56.3, y = 47.5,
        where = "Hand in to Gryan Stoutmantle.", way = { seconds = 240 } } }, open = { "Red Silk Bandanas" }, nextStep = "Fly to Lakeshire." }))
    has(text, "Out: the walkthrough's entrance in Westfall")
    has(text, "The Defias Brotherhood - Westfall 56.3, 47.5 (about")
    has(text, "Hand in to Gryan Stoutmantle."); has(text, "Still open inside: Red Silk Bandanas.")
    has(text, "Then your route: Fly to Lakeshire.")
    has(J(IR.ExitLines({ turnins = {}, open = {} })), "leave by the portal you came in through")
    -- The after-run card carries the way out too.
    has(J(E.DungeonCompanion.AfterLines({ ready = {}, open = {}, exit = IR.ExitLine(g) })), "Out: the walkthrough's entrance")
    -- The dungeon companion keeps the hand-in's step, so the card can place it.
    local info = E.DungeonCompanion.QuestInfo(166, { steps = { { { action = "TURNIN", questId = 166, zoneMapId = 1436, x = 56.3, y = 47.5, note = "Hand in." }, g } } },
        function() return true end)
    eq(info.turninStep and info.turninStep.zoneMapId, 1436, "turn-in step kept")
end)

test("the new /ag instance words open their pages", function()
    local opened
    local oldOpen = E.Adaptive.Open
    E.Adaptive.Open = function(_, page) opened = page end
    for word, base in pairs({ access = "iraccess", matrix = "irmatrix", regroup = "irregroup", pickups = "irpickups", lockout = "irlockout", exit = "irexit" }) do
        opened = nil
        eq(IM:Command(word .. " deadmines"), true, word)
        eq(opened, base .. ":36", word .. " page")
        local rows = {}
        E.ActivityPages[base](opened, rows, function() end)
        assert(#rows > 2, word .. " rows")
    end
    IM:Command("glossary vancleef"); eq(opened, "irglossary:36:5", "glossary page")
    local rows = {}
    E.ActivityPages.irglossary(opened, rows, function() end)
    assert(#rows > 2, "glossary rows")
    IM:Command("evidence cookie"); eq(opened, "irevidence:36:4", "evidence page")
    E.Adaptive.Open = oldOpen
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
