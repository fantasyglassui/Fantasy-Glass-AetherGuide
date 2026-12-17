-- 9.0 work order 24 (Hardcore conservative planning, 9211-9220):
--   9211 stops left out for want of evidence (HardcoreGuardian)
--   9212 how old a hazard observation is, and its game build (DangerEvidence,
--        HazardMap, HardcoreIncidents)
--   9213 the documented factors behind a step's risk (StepDanger, HardcoreGuardian)
--   9214 retreat endpoints: observed or an unverified bookmark (HardcorePanel)
--   9215 escort briefings in variants, no unsupported encounter claims (QuestPrep)
--   9216 the emergency panel's readability preview (HardcorePanel)
--   9217 preparation rule presets, critical rules kept (HardcoreGuardian)
--   9218 your labels on recorded incidents (HardcoreIncidents)
--   9219 the personal danger calibration checked on held-out quests (DangerCalibration)
--   9220 a route revision that loses safety evidence (HardcoreGuardian)
-- Run from the repo root: lua5.1 tests/hardcore_planning_9_test.lua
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
local function has(list, part)
    for _, l in ipairs(list) do if tostring(l):find(part, 1, true) then return l end end
    error(("expected %q in:\n%s"):format(part, table.concat(list, "\n")), 2)
end
local function hasNot(list, part)
    for _, l in ipairs(list) do if tostring(l):find(part, 1, true) then error(("did not expect %q in %q"):format(part, l), 2) end end
end
local function capture(fn)
    local out, oldOut, oldPrint = {}, AetherGuide.Out, E.Print
    AetherGuide.Out = function(t) out[#out + 1] = tostring(t) end
    E.Print = function(_, t) out[#out + 1] = tostring(t) end
    local ok, err = pcall(fn)
    AetherGuide.Out, E.Print = oldOut, oldPrint
    if not ok then error(err, 2) end
    return out
end
print("9.0 Hardcore conservative planning (9211-9220)")

function UnitLevel() return 30 end
function UnitClass() return "Mage", "MAGE" end
function UnitFactionGroup() return "Alliance" end
function GetBuildInfo() return "1.16.1", "60001", "Dec 1 2026", 16001 end
UI.login()
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

local HG, HP, HI, DE, HM, DC, QM, SD = E.HardcoreGuardian, E.HardcorePanel, E.HardcoreIncidents, E.DangerEvidence,
    E.HazardMap, E.DangerCalibration, E.QuestMastery, E.StepDanger

---------------------------------------------------------------------------
-- 9211
---------------------------------------------------------------------------
test("9211 stops with no evidence are listed as left out, with why", function()
    local rows = {
        { idx = 3, fight = true, rating = "unknown", sources = {} },
        { idx = 4, fight = true, rating = "low", sources = { { id = "route", conf = 0.9 } } },
        { idx = 5, fight = true, rating = "high", sources = { { id = "quest", conf = 0.35 } } },
        { idx = 6, fight = false, rating = "low", sources = {} },
        { idx = 7, fight = true, rating = "unknown", sources = {} },
    }
    local x = HG.Exclusions(rows)
    eq(x.fights, 4, "fights"); eq(#x.insufficient, 2, "unknown ones"); eq(#x.high, 1, "high ones")
    local lines = HG.ExclusionLines(x, function(i) return "Kill wolves " .. i end,
        { { title = "Murloc camp", lockWhy = "no risk data" }, { title = "Elite cave", lockWhy = "documented as high danger" } })
    has(lines, "leaves out 2 of 4 fighting steps ahead")
    has(lines, "Step 3, Kill wolves 3: no route warning, no quest monster data and no record of yours")
    has(lines, "Step 7, Kill wolves 7")
    has(lines, "Unknown is treated as risky")
    has(lines, "1 more are left out because they're documented as high danger")
    local l = has(lines, "Safe picks only left out 1 ideas")
    assert(l:find("Murloc camp", 1, true) and not l:find("Elite cave", 1, true), l)
    -- Covered: nothing left out for want of data, and no claim of safety.
    lines = HG.ExclusionLines(HG.Exclusions({ rows[2] }), nil, nil)
    has(lines, "isn't proof of safety")
    assert(E.HardcoreCompanion.SUB.excluded and E.HardcoreCompanion.SUB.why, "/ag risk excluded, why")
end)

---------------------------------------------------------------------------
-- 9212
---------------------------------------------------------------------------
test("9212 a hazard observation says when and on which game build", function()
    local now = 1000000
    eq(DE.Age(now - 3 * 86400, "60001", now, "60001").text, "seen 3 days ago, on this game build", "same build")
    local a = DE.Age(now - 86400, "59000", now, "60001")
    eq(a.same, false, "older build"); assert(a.text:find("older game build (59000): check it still holds", 1, true), a.text)
    eq(DE.Age(now, nil, now, "60001").text, "seen today, game build not recorded", "no build kept")
    eq(DE.Age(nil, "60001", now, "60001").same, true, "no date")
    -- New records keep the build.
    eq(HI.Make("close", { at = 5 }).b, "60001", "incident build")
    local ev = DE:Record("c", { questId = 4, map = 1429, x = 10, y = 10 })
    eq(ev.b, "60001", "evidence build")
    -- The hazard map's words carry the age.
    local t = HM.Text({ kind = "close", by = "Hogger", at = (time and time()) or os.time(), b = "59000" })
    assert(t:find("Hogger nearly killed you here", 1, true) and t:find("older game build (59000)", 1, true), t)
    local merged = HM.Merge({ { kind = "close", x = 1, y = 1, at = 10, b = "1" }, { kind = "death", x = 1.2, y = 1, at = 20, b = "2" } })
    eq(merged[1].at, 20, "newest dates the place"); eq(merged[1].b, "2", "and its build")
    local row = HI.Row({ k = "death", at = 0, by = "Wolf", b = "60001" })
    assert(row:find("on this game build", 1, true), row)
end)

---------------------------------------------------------------------------
-- 9213
---------------------------------------------------------------------------
test("9213 the risk breaks down into documented factors, never a safety claim", function()
    local _, _, factors = SD.Score({ dungeon = "Deadmines", groupSize = 5 }, 20, { elite = true, maxLevel = 25 })
    eq(#factors, 4, "four factors")
    eq(factors[1].source, "route", "dungeon from the route"); eq(factors[3].source, "quest", "elite from quest data")
    local b = HG.Breakdown(factors, nil, 1)
    eq(b.shipped, 11, "points add up"); eq(b.rating, "high", "rating")
    local lines = HG.BreakdownLines(b, 12)
    has(lines, "Step 12: high, 11.0 points")
    has(lines, "+3 dungeon: Deadmines (route notes)")
    has(lines, "+3 elite monsters (quest data)")
    has(lines, "a low score doesn't mean safe")
    -- Your record and the calibration show as their own parts.
    b = HG.Breakdown(factors, { deaths = 2, close = 1, attempts = 4, killers = {} }, 1.2)
    lines = HG.BreakdownLines(b, 12)
    has(lines, "Your own record: 2 deaths and 1 close calls in 4 tries")
    has(lines, "Times 1.20 from your personal danger")
    -- Nothing documented: unknown, not safe.
    has(HG.BreakdownLines(HG.Breakdown({}, nil, 1), 2), "No documented factor: the risk isn't known.")
end)

---------------------------------------------------------------------------
-- 9214
---------------------------------------------------------------------------
test("9214 retreat endpoints: observed apart from unverified bookmarks", function()
    local list = {}
    HP.AddSpot(list, 1429, 40, 40, "Camp", 100)
    HP.AddSpot(list, 1429, 60, 60, "Tower", 200, nil, true)
    eq(HP.Observed(list[1]), true, "marked where you stood"); eq(HP.Observed(list[2]), false, "typed in")
    local lines = HP.CardLines(HP.OnMap(list, 1429, 50, 50), "the inn", "40 yards back", function() return "day 1" end)
    has(lines, "Retreat endpoints here: 2 observed, 2 not verified.")
    has(lines, "Camp: observed, you stood there day 1.")
    has(lines, "Tower: a bookmark you typed in, not verified")
    has(lines, "The way you came: observed this session (40 yards back).")
    has(lines, "the inn: from the reference data, not checked by you.")
    eq(HP.Verify(list, 1429, 20, 20, 300), 0, "far away")
    eq(HP.Verify(list, 1429, 60.5, 60.4, 300), 1, "reached")
    eq(HP.Observed(list[2]), true, "verified once reached")
    eq(list[2].reached, 300, "when")
end)

---------------------------------------------------------------------------
-- 9215
---------------------------------------------------------------------------
local function EscortLook(foes, npcs, rec, optional)
    return { isEscort = function() return true end, facts = function() return {} end,
        npc = function(id) return npcs[id] end, level = 20, questLevel = function() return 24 end,
        path = function() return nil end, observed = function() return nil end,
        foes = function() return foes end, log = {}, timed = {},
        record = function() return rec end, optional = function() return optional end }
end

test("9215 escort briefings: no ambush claim, hazards and options from evidence", function()
    local look = EscortLook({ 1, 2 }, { [1] = { name = "Ogre", elite = true, minLevel = 25 }, [2] = { name = "Rat", minLevel = 5 } },
        { deaths = 1, close = 2 }, true)
    local full = QM.EscortBriefing(91008, look, "full")
    has(full, "doesn't list ambushes, so none are named here")
    hasNot(full, "expect a few attacks")
    local hc = QM.EscortBriefing(91008, look, "hardcore")
    local hz = has(hc, "Known hazards:")
    assert(hz:find("4 levels above you", 1, true) and hz:find("Ogre is elite (quest data)", 1, true)
        and hz:find("1 deaths and 2 close calls", 1, true), hz)
    assert(not hz:find("Rat", 1, true), "a low creature isn't a hazard: " .. hz)
    local o = has(hc, "Options:")
    assert(o:find("route marks it optional", 1, true) and o:find("/ag quest elite 91008", 1, true), o)
    local short = QM.EscortBriefing(91008, look, "short")
    assert(#short < #hc, "short is shorter")
    has(short, "Quest level 24, you're 20.")
    hasNot(short, "Creatures the data places")
    -- Nothing documented: no hazard named, no claim of safety either.
    local quiet = EscortLook({}, {}, nil, false)
    quiet.questLevel = function() return 20 end
    local q = QM.EscortBriefing(91008, quiet, "hardcore")
    has(q, "No hazard is documented for it. That isn't proof it's safe.")
    hasNot(q, "Options:")
end)

---------------------------------------------------------------------------
-- 9216
---------------------------------------------------------------------------
test("9216 the panel preview shows sample text at a size, nothing real", function()
    eq(HP.ClampScale(5), 2, "capped"); eq(HP.ClampScale(0.1), 0.75, "floored"); eq(HP.ClampScale("1.5"), 1.5, "kept")
    for _, l in ipairs(HP.PreviewLines()) do
        if not l.head then assert(l.text:find("Preview", 1, true) or l.text:find("Sample text only", 1, true), l.text) end
    end
    local oldInfo = HP.Info
    HP.Info = function() error("the preview must not read the game") end
    local scale = HP:Preview(1.5)
    eq(scale, 1.5, "scale")
    local f = _G.AetherGuideEmergencyPanel
    assert(f and f.preview == 1.5, "in preview")
    assert(tostring(f.title.text):find("preview at 150%", 1, true), tostring(f.title.text))
    assert(tostring(f.body.text):find("Sample text only", 1, true), "sample body")
    HP:Refresh()   -- refreshing leaves the preview alone
    assert(tostring(f.body.text):find("Sample text only", 1, true), "still the preview")
    eq(HP:EndPreview(), true, "ended")
    eq(f.preview, nil, "out of preview")
    HP.Info = oldInfo
end)

---------------------------------------------------------------------------
-- 9217
---------------------------------------------------------------------------
test("9217 preparation presets and your edits; critical rules always stay", function()
    local std = HG.Rules("standard", {})
    eq(table.concat(std.high, ","), "potion,bandage,food,hearth,escape,repair,level", "standard high")
    local con = HG.Rules("conservative", {})
    has(con.medium, "hearth"); eq(con.lowGear, 0.5, "repairs sooner"); eq(con.levelGap, 2, "levels sooner")
    -- Edits add and remove, but a critical one can't be removed.
    local edits = {}
    assert(HG.EditRule(edits, "+", "medium", "bandage"))
    assert(HG.EditRule(edits, "-", "medium", "food"))
    local ok, why = HG.EditRule(edits, "-", "high", "hearth")
    eq(ok, nil, "refused"); eq(why, "critical", "critical")
    local r = HG.Rules("standard", edits)
    has(r.medium, "bandage"); hasNot(r.medium, "food")
    -- Even an edit list written by hand (an imported or older file) keeps them.
    r = HG.Rules("conservative", { { op = "-", rating = "high", need = "escape" }, { op = "-", rating = "high", need = "level" } })
    has(r.high, "escape"); has(r.high, "level"); eq(#r.kept, 2, "kept against the edits")
    -- The rules decide what's missing.
    local kit = { potions = 0, bandages = 0, food = 3, hearth = true, escape = true, durability = 0.4, questLevel = 32, level = 30 }
    eq(#HG.Deficits(kit, "medium", HG.Rules("standard", {})), 1, "standard: no heals")
    eq(#HG.Deficits(kit, "medium", HG.Rules("conservative", {})), 3, "conservative: heals, repairs and levels")
    -- The setting picks the preset; your edits live apart from it.
    E:SetSetting("guardianRulePreset", "conservative")
    eq(HG.ActiveRules().preset, "conservative", "setting")
    E:SetSetting("guardianRulePreset", "standard")
    local out = capture(function() HG:RulesCommand("remove high hearthstone") end)
    has(out, "a Hearthstone ready stays for high danger: it's a critical rule.")
    eq(E.CRITICAL_NOTE_LINES.guardianPrep, true, "its warning line is a critical line")
end)

---------------------------------------------------------------------------
-- 9218
---------------------------------------------------------------------------
test("9218 incidents in your own log take a cause, how sure and context", function()
    local lab = HI.ParseLabel("patrol unsure group escort")
    eq(lab.c, "patrol", "cause"); eq(lab.u, "unsure", "unsure"); eq(table.concat(lab.x, ","), "group,escort", "contexts")
    eq(HI.LabelText(lab), "a patrol, not sure, in a group, on an escort", "text")
    local bad, word = HI.ParseLabel("dragons")
    eq(bad, nil, "unknown word"); eq(word, "dragons", "which")
    eq((HI.ParseLabel("solo")), nil, "a cause is needed")
    E:SetSetting("recordIncidents", true)
    AetherGuideDB.hcIncidents = nil
    HI.merged = nil
    local t0 = os.time() + 100000
    HI:Add(HI.Make("close", { at = t0, zone = "Elwynn" }))
    HI:Add(HI.Make("death", { at = t0 + 10, zone = "Duskwood" }))
    HI.merged = nil
    local out = capture(function() HI:Label("1 elite sure dungeon") end)
    has(out, "Labelled: an elite, sure, in a dungeon.")
    eq(AetherGuideDB.hcIncidents[2].lab.c, "elite", "kept with the newest record")
    HI.merged = nil
    has(HI.Analyze(HI:Last(1), {}), "Your label: an elite, sure, in a dungeon.")
    capture(function() HI:Label("2 adds") end)
    local causes = HI.Causes(AetherGuideDB.hcIncidents)
    eq(#causes, 2, "two causes"); eq(causes[1].n, 1, "counted")
    capture(function() HI:Label("1 clear") end)
    eq(AetherGuideDB.hcIncidents[2].lab, nil, "cleared")
    E:SetSetting("recordIncidents", false)
    AetherGuideDB.hcIncidents = nil
    HI.merged = nil
end)

---------------------------------------------------------------------------
-- 9219
---------------------------------------------------------------------------
test("9219 a learned danger change is checked on held-out quests first", function()
    local s = { tries = {}, hits = {}, gaps = {}, seen = {}, seenList = {}, held = {}, hold = { tries = {}, hits = {} } }
    for i = 1, 40 do DC.CountTry(s, i .. "|", "medium") end
    eq(s.hold.tries.medium, 10, "one in four held out")
    eq(s.tries.medium, 30, "the rest learned from")
    -- Trouble on a held-out quest is counted apart.
    DC.CountHit(s, "close", "medium", nil, "4|")
    DC.CountHit(s, "close", "medium", nil, "1|")
    eq(s.hold.hits.medium, 1, "held-out trouble"); eq(s.hits.medium, 1, "learned trouble")
    -- Lots of trouble learned, but the held-out quests were clean: not adopted.
    s.hits.medium = 15
    local h = DC.Holdout(s)
    assert(h.factor > 1, "it learned a raise")
    eq(h.adopt, false, "held-out quests disagree"); eq(h.why, "worse", "why")
    local lines = DC.HoldoutLines(h)
    has(lines, "Checked on 10 held-out quests: 1 trouble seen")
    has(lines, "give or take")
    has(lines, "Not used: on the held-out quests it does worse")
    -- Trouble on the held-out quests too: adopted.
    s.hold.hits.medium = 6
    h = DC.Holdout(s)
    eq(h.adopt, true, "backed by the held-out quests")
    -- Too few held out: waits.
    s.hold.tries.medium = 3
    eq(DC.Holdout(s).why, "few", "waits")
    -- Apply follows the check.
    AetherGuideCharDB.dangerCalibration = s
    s.hold.tries.medium = 10; s.hold.hits.medium = 0
    E:SetSetting("personalDanger", true)
    eq(DC:Apply(), 1, "not adopted: no change")
    s.hold.hits.medium = 6
    assert(DC:Apply() > 1, "adopted")
    E:SetSetting("personalDanger", false)
    DC:Apply()
    AetherGuideCharDB.dangerCalibration = nil
end)

---------------------------------------------------------------------------
-- 9220
---------------------------------------------------------------------------
test("9220 a route revision that drops safety evidence is flagged", function()
    local function G(steps) return { id = "hc_test_guide", title = "Test route", steps = steps } end
    local old = G({
        { action = "COMPLETE", questId = 10, warn = "Elites near the cave", elite = true, verified = true },
        { action = "COMPLETE", questId = 11, dungeon = "Deadmines" },
        { action = "COMPLETE", questId = 12, groupSize = 3 },
        { action = "TURNIN", questId = 13 },
    })
    local ev = HG.SafetyEvidence(old)
    local n = 0
    for _, t in pairs(ev) do n = n + 1; assert(t ~= "", "only steps with evidence") end
    eq(n, 3, "three steps carry safety evidence")
    local new = G({
        { action = "COMPLETE", questId = 10, elite = true },
        { action = "COMPLETE", questId = 12, groupSize = 3 },
        { action = "TURNIN", questId = 13 },
    })
    local lost = HG.Downgrade(ev, HG.SafetyEvidence(new))
    eq(#lost, 2, "two steps lost evidence")
    local byQuest = {}
    for _, l in ipairs(lost) do byQuest[l.id] = l end
    local warnLost
    for id, l in pairs(byQuest) do if id:find("10") then warnLost = l end end
    assert(warnLost and table.concat(warnLost.lost) == "wv" and not warnLost.gone, "the warning and the check went")
    -- Saved per guide, and only a new version is compared.
    AetherGuideDB.hcGuideSafety = nil
    eq(HG:CheckDowngrade(old, "1.0", 10), nil, "first sight: nothing to compare")
    eq(HG:CheckDowngrade(new, "1.0", 20), nil, "same version: not compared")
    AetherGuideDB.hcGuideSafety = nil
    HG:CheckDowngrade(old, "1.0", 10)
    local got = HG:CheckDowngrade(new, "1.1", 20)
    eq(#got, 2, "new version: two lost")
    eq(AetherGuideDB.hcGuideSafety.hc_test_guide.from, "1.0", "from")
    local lines = HG.DowngradeLines(new, got, "1.0", "1.1")
    has(lines, "Test route changed (1.0 to 1.1) and lost safety evidence it had on 2 steps")
    has(lines, "a route warning, a check in the game")
    has(lines, "is gone, with a dungeon")
    has(lines, "Treat those steps as unknown")
    -- Kept guides are capped.
    for i = 1, HG.SAFETY_GUIDES + 5 do HG:CheckDowngrade({ id = "g" .. i, steps = {} }, "1", 100 + i) end
    local count = 0
    for _ in pairs(AetherGuideDB.hcGuideSafety) do count = count + 1 end
    assert(count <= HG.SAFETY_GUIDES, "capped: " .. count)
    AetherGuideDB.hcGuideSafety = nil
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
