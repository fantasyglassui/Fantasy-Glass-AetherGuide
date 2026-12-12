-- 9.0 work order 13 (guide reliability and player feedback), GuideReliability.lua
-- with StepReport.lua, StudioPublish.lua, QuestVerification.lua and the tools
-- tools/triage_reports.lua and tools/replay_step.lua:
--   9101 step evidence   9102 issue capture and export   9103 triage
--   9104 replay          9105 contradictions             9106 quantities
--   9107 coordinate units 9108 hand-off                  9109 evidence expiry
--   9110 correction preview
-- Run from the repo root: lua5.1 tests/guide_reliability_9_test.lua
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
local function find(text, part) assert(tostring(text):find(part, 1, true), ("expected %q in:\n%s"):format(part, tostring(text))) end
local function notFind(text, part) assert(not tostring(text):find(part, 1, true), ("did not expect %q in:\n%s"):format(part, tostring(text))) end
print("9.0 guide reliability and player feedback (9101-9110)")

local level, onQuest, done, objectives = 20, {}, {}, {}
function UnitLevel() return level end
function UnitClass() return "Warrior", "WARRIOR" end
function UnitRace() return "Human", "Human" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Arthasina" elseif u == "party1" then return "Brannoc" end end
function UnitIsPlayer() return true end
function GetRealmName() return "Shadowmoon" end
function GetGuildInfo() return "Knights of Ash" end
function GetBuildInfo() return "1.15.8", "65000", "Dec 1 2026", 11508 end
UI.login()
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
C_QuestLog.IsOnQuest = function(q) return onQuest[q] == true end
C_QuestLog.IsQuestFlaggedCompleted = function(q) return done[q] == true end
C_QuestLog.GetQuestObjectives = function(q) return objectives[q] or {} end
local function Refresh() E.completedQuests = {}; for q in pairs(done) do E.completedQuests[q] = true end end

local GR, SR, SP = E.GuideReliability, E.StepReport, E.StudioPro
assert(GR, "GuideReliability loaded")

local n = 0
local function Guide(steps, extra)
    n = n + 1
    local g = { id = "rel9_" .. n, title = "Reliability " .. n, category = "Imported Routes", faction = "Alliance", steps = steps }
    for k, v in pairs(extra or {}) do g[k] = v end
    assert(E:RegisterGuide(g))
    return E:GetGuide(g.id)
end
local function S(action, extra)
    local s = { action = action, zoneMapId = 1429, x = 50, y = 50 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

---------------------------------------------------------------------------
-- Stable step ids (shared by 9101-9104)
---------------------------------------------------------------------------
test("step ids are the guide manifest's own (tools/content_release.py)", function()
    local ids = GR.StepIds({ { stepId = "boss:1", action = "BOSS" }, { action = "ACCEPT", questId = 783 }, { action = "ACCEPT", questId = 783 },
        { action = "TRAVEL", zoneMapId = 1429, x = 42.5, y = 43.5 }, { action = "TRAVEL" }, { action = "BUY", itemId = 159, choice = "a" },
        { action = "TRAVEL", zoneMapId = 1429, x = 41.6, y = 44.4 } })
    local want = { "id:boss:1", "ACCEPT:q783#1", "ACCEPT:q783#2", "TRAVEL:m1429@42,44#1", "TRAVEL:m0@-#1", "BUY:i159/a#1", "TRAVEL:m1429@42,44#2" }
    for i, w in ipairs(want) do eq(ids[i], w, "step " .. i) end
end)

---------------------------------------------------------------------------
-- 9101
---------------------------------------------------------------------------
local g1 = Guide({ S("ACCEPT", { questId = 99101, note = "Take Kobold Camps." }),
    S("COMPLETE", { questId = 99101, note = "Kill 10 Kobold Vermin.", verified = true }),
    S("TURNIN", { questId = 99101 }) })

test("9101 each part of the step says what backs it and of which kind", function()
    onQuest[99101] = true
    local ev = GR:Evidence(g1, 2)
    local kinds = {}
    for _, r in ipairs(ev.rows) do kinds[r.field .. ":" .. r.kind] = true end
    assert(kinds["place:observed"], "authors checked it")
    assert(kinds["quest:observed"], "in your log")
    assert(kinds["state:inferred"], "the engine's reading")
    local ev1 = GR:Evidence(g1, 1)
    local plain
    for _, r in ipairs(ev1.rows) do if r.field == "place" then plain = r end end
    eq(plain.kind, "inferred", "an unconfirmed spot is not an observation")
    onQuest[99101] = nil
end)

test("9101 the exact source revision: step id, content and game build", function()
    local rev = GR:Evidence(g1, 2).revision
    eq(rev.sid, "COMPLETE:q99101#1")
    eq(rev.content, E:StepContentFingerprint(g1.steps[2]), "content fingerprint")
    eq(rev.build, "1.15.8.65000")
    local text = GR:EvidenceText(g1, 2)
    find(text, "step id COMPLETE:q99101#1")
    find(text, "[seen in the game]")
    find(text, "[worked out]")
end)

test("9101 the evidence line under the step is off by default", function()
    eq(E:GetSetting("stepEvidence"), false)
    local line = GR:SummaryLine(g1, 2)
    find(line, "Evidence: ")
    find(line, "seen")
end)

---------------------------------------------------------------------------
-- 9102
---------------------------------------------------------------------------
test("9102 a report keeps the stable step id, the build and why", function()
    E:SelectGuide(g1.id, 1)
    AetherGuideDB.reports = nil
    local e = assert(SR:Save("offered", "Not here"))
    eq(e.sid, "ACCEPT:q99101#1")
    eq(e.build, "1.15.8.65000")
    assert(type(e.why) == "string" and e.why ~= "", "why")
    assert(type(e.fixture) == "table", "a fixture")
end)

test("9102 the export leaves out names, realm, guild, links and chat", function()
    local e = SR.List()[1]
    e.note = "Arthasina saw |cff1eff00|Hitem:2589|h[Linen Cloth]|h|r with Brannoc of Knights of Ash on Shadowmoon. [Kelsey] whispers: meet me at 5"
    local text = GR:ExportText()
    find(text, "AGR1 ")
    find(text, "sid=ACCEPT:q99101#1")
    find(text, "reason=offered")
    find(text, "build=1.15.8.65000")
    for _, bad in ipairs({ "Arthasina", "Brannoc", "Knights", "Shadowmoon", "Kelsey", "meet", "Hitem" }) do notFind(text, bad) end
    local back = GR.Parse(text)[1]
    find(back.note, "<you> saw [Linen Cloth] with <player> of <guild> on <realm>.")
    find(back.note, "<chat>")
    -- Lua errors kept in the same list aren't exported.
    eq(GR.ExportLine({ kind = "error", msg = "x" }), nil)
end)

---------------------------------------------------------------------------
-- 9103
---------------------------------------------------------------------------
local function Line(guide, sid, reason, note)
    return GR.ExportLine({ guide = guide, step = 1, sid = sid, reason = reason, note = note, build = "65000" }, {})
end

test("9103 reports group by stable step id, worst first, one issue each", function()
    local text = table.concat({ Line("g", "ACCEPT:q5#1", "text", "typo"), Line("g", "TURNIN:q6#1", "offered", "not there"),
        Line("g", "ACCEPT:q5#1", "place", "moved"), Line("g", "ACCEPT:q5#1", "place", "moved too") }, "\n")
    local issues = GR.Triage(GR.Parse(text))
    eq(#issues, 2, "two steps")
    eq(issues[1].sid, "TURNIN:q6#1", "a quest that isn't offered blocks: first")
    eq(issues[1].severity, 3)
    eq(issues[2].count, 3, "three reports, one issue")
    eq(issues[2].severity, 2, "the worst of its reasons")
    eq(issues[2].reasons.place, 2)
    for _, r in ipairs(issues[2].reports) do eq(r.issue, issues[2].issue, "linked") end
    eq(issues[2].issue, GR.IssueId("g", "ACCEPT:q5#1"), "the same id every time")
end)

test("9103 tools/triage_reports.lua triages export files", function()
    local path = os.tmpname()
    local h = io.open(path, "w")
    h:write("AetherGuide issue reports v1\n", Line("g", "ACCEPT:q5#1", "place"), "\n", Line("g", "ACCEPT:q5#1", "text"), "\n")
    h:close()
    local p = io.popen("lua5.1 tools/triage_reports.lua " .. path .. " --json")
    local out = p:read("*a")
    p:close()
    os.remove(path)
    find(out, '"step":"ACCEPT:q5#1"')
    find(out, '"reports":2')
end)

---------------------------------------------------------------------------
-- 9104
---------------------------------------------------------------------------
local g4 = Guide({ S("TURNIN", { questId = 99401 }), S("ACCEPT", { questId = 99402, pre = { 99401 } }),
    S("ACCEPT", { questId = 99403, excl = { 99404 } }), S("ACCEPT", { questId = 99405, minLevel = 25 }),
    S("ACCEPT", { questId = 99406, class = "MAGE" }), S("ACCEPT", { questId = 99407, pre = { 99408 } }) })

test("9104 the replay gets what the engine got, from the fixture alone", function()
    local function Check(label)
        Refresh()
        for i = 2, 6 do
            local fx = GR.Fixture(g4, i)
            local agrees, r = GR.ReplayAgrees(fx)
            assert(agrees, ("%s step %d: replay %s/%s, engine %s/%s"):format(label, i, tostring(r.applicable), r.availability,
                tostring(fx.expect.applicable), fx.expect.availability))
            -- Through the export and back, with no game.
            local back = GR.Deserialize(GR.Serialize(fx))
            eq(GR.Replay(back).availability, r.availability, label .. " step " .. i .. " after the round trip")
        end
    end
    Check("fresh")
    eq(GR.Replay(GR.Fixture(g4, 2)).availability, "wait", "its prerequisite is handed in ahead")
    eq(GR.Replay(GR.Fixture(g4, 6)).availability, "closed", "nothing hands its prerequisite in")
    eq(GR.Replay(GR.Fixture(g4, 5)).applicable, false, "for another class")
    done[99401] = true; onQuest[99404] = true; level = 25
    Check("later")
    eq(GR.Replay(GR.Fixture(g4, 3)).availability, "closed", "ruled out by a quest in the log")
    done[99401] = nil; onQuest[99404] = nil; level = 20
    Refresh()
end)

test("9104 tools/replay_step.lua replays an exported report", function()
    E:SelectGuide(g4.id, 4)
    AetherGuideDB.reports = nil
    assert(SR:Save("offered"))
    local path = os.tmpname()
    local h = io.open(path, "w"); h:write(GR:ExportText()); h:close()
    local p = io.popen("lua5.1 tools/replay_step.lua " .. path)
    local out = p:read("*a")
    local ok = p:close()
    os.remove(path)
    find(out, "1 replayed, 0 differ")
    find(out, "wait because level")
end)

---------------------------------------------------------------------------
-- 9105
---------------------------------------------------------------------------
test("9105 contradicting instructions are flagged", function()
    local g = { id = "c", faction = "Alliance", steps = {
        S("ACCEPT", { questId = 1, pre = { 7 }, excl = { 7 } }),
        S("TURNIN", { questId = 2 }), S("ACCEPT", { questId = 2 }),
        S("COMPLETE", { questId = 3, note = "Abandon Lost Supplies, it can't be done now." }), S("TURNIN", { questId = 3 }),
        S("ACCEPT", { questId = 4, faction = "Horde" }), S("ACCEPT", { questId = 5, race = { "Orc", "Troll" } }),
        S("ACCEPT", { questId = 6, race = { "Orc", "Human" } }),
    } }
    local by = {}
    for _, f in ipairs(GR.Contradictions(g)) do by[f.idx] = (by[f.idx] or "") .. f.text end
    find(by[1], "done and also never taken")
    find(by[3], "again after step 2 handed it in")
    find(by[4], "abandon quest 3, but step 5")
    find(by[6], "other side")
    find(by[7], "races of the other side")
    eq(by[8], nil, "one of its races fits")
    eq(by[2], nil)
    -- A repeatable guide may pick a quest up again.
    g.repeatable = true
    for _, f in ipairs(GR.Contradictions(g)) do assert(f.idx ~= 3, "repeatable") end
end)

test("9105 it runs with the guide checks", function()
    local g = Guide({ S("ACCEPT", { questId = 99501, pre = { 99502 }, excl = { 99502 } }) })
    local seen
    for _, f in ipairs(E:CheckGuide(g)) do if f.check == "reliability.contradictions" then seen = f end end
    assert(seen and seen.severity == 3, "an error finding")
end)

---------------------------------------------------------------------------
-- 9106
---------------------------------------------------------------------------
test("9106 numbers in the text are read", function()
    local q = GR.NoteQuantities("Kill 10 Kobold Vermin and collect 8 Linen Cloth from the crates.")
    eq(#q, 2); eq(q[1].n, 10); eq(q[1].noun, "kobold vermin"); eq(q[2].n, 8); eq(q[2].noun, "linen cloth")
end)

test("9106 text against the step's count and your quest log", function()
    local s = { action = "COMPLETE", questId = 99601, note = "Kill 10 Kobold Vermin.", count = 12 }
    local m = GR.QuantityMismatches(s, {})
    eq(#m, 1); find(m[1].text, "says 10 kobold vermin; the step asks for 12")
    s.count = nil
    m = GR.QuantityMismatches(s, { { text = "Kobold Vermin slain: 0/8", need = 8 } })
    eq(#m, 1); find(m[1].text, "your quest log asks for 8")
    eq(#GR.QuantityMismatches(s, { { text = "Kobold Vermin slain: 0/10", need = 10 } }), 0, "they agree")
    local g = Guide({ S("COMPLETE", { questId = 99601, note = "Kill 10 Kobold Vermin." }) })
    onQuest[99601] = true
    objectives[99601] = { { text = "Kobold Vermin slain: 0/8", type = "monster", numRequired = 8, numFulfilled = 0, finished = false } }
    local seen
    for _, f in ipairs(E:CheckGuide(g)) do if f.check == "reliability.quantities" then seen = f end end
    assert(seen and seen.fix and seen.fix.count == 8, "flagged for review with the log's number")
    onQuest[99601] = nil
end)

---------------------------------------------------------------------------
-- 9107
---------------------------------------------------------------------------
test("9107 percent and 0-1 coordinates mixed up", function()
    local spot = function(s) if s.questId == 1 then return 1429, 42, 55 end end
    local issues = GR.CoordUnitIssues({ steps = {
        { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 0.42, y = 0.55 },         -- 0-1 written as percent, the reference agrees
        { action = "TRAVEL", zoneMapId = 1429, x = 0.3, y = 0.6 },                         -- looks 0-1
        { action = "TRAVEL", zoneMapId = 1429, x = 45, y = 60, coordUnit = "normalized" }, -- percent marked 0-1
        { action = "TRAVEL", zoneMapId = 1429, x = 45, y = 60 },
    } }, spot)
    local by, mixed = {}, false
    for _, f in ipairs(issues) do
        by[f.idx] = math.max(by[f.idx] or 0, f.severity)
        if f.severity == 1 and f.text:find("percent and in 0-1", 1, true) then mixed = true end
    end
    eq(by[1], 3, "sure"); eq(by[2], 2, "suspected"); eq(by[3], 3, "sure"); eq(by[4], nil, "a plain percent step")
    assert(mixed, "the map mixes units")
end)

test("9107 publishing is blocked on a sure mix-up", function()
    E.GuidePointReference = E.GuidePointReference or {}
    E.GuidePointReference["99701:ACCEPT"] = { 1429, 42, 55, 1, "Marshal", "test" }
    local g = Guide({ S("ACCEPT", { questId = 99701, x = 0.42, y = 0.55 }), S("TURNIN", { questId = 99701 }) })
    local blockers = SP.PublishCheck(g)
    find(table.concat(blockers, "\n"), "times 100 it is the reference point")
    E.GuidePointReference["99701:ACCEPT"] = nil
end)

---------------------------------------------------------------------------
-- 9108
---------------------------------------------------------------------------
test("9108 what a guide leaves you with against what the next one expects", function()
    local all = {
        a0 = { id = "a0", nextGuideId = "a", faction = "Alliance", steps = { { action = "ACCEPT", questId = 10 } } },
        a = { id = "a", nextGuideId = "b", faction = "Alliance", maxLevel = 20, steps = {
            { action = "ACCEPT", questId = 1 }, { action = "ACCEPT", questId = 2 }, { action = "TURNIN", questId = 2 } } },
        b = { id = "b", title = "Next", faction = "Alliance", minLevel = 24, steps = {
            { action = "TURNIN", questId = 1 },                 -- carried: fine
            { action = "TURNIN", questId = 10 },                -- carried from the guide before: fine
            { action = "COMPLETE", questId = 2 },               -- already handed in
            { action = "TURNIN", questId = 3 },                 -- never picked up
            { action = "ACCEPT", questId = 4, pre = { 9 } },    -- nothing hands 9 in
            { action = "ACCEPT", questId = 5, pre = { 1 } },    -- 1 is handed in by b itself
        } },
    }
    local f = GR.Handoff(all.a, all)
    local text, sev = {}, {}
    for _, x in ipairs(f) do text[#text + 1] = x.text; sev[x.text] = x.severity end
    local all_ = table.concat(text, "\n")
    find(all_, "ends at level 20; the next one starts at 24")
    find(all_, "hands in quest 2, but the next guide's step 3")
    find(all_, "step 4 expects quest 3 in your log")
    find(all_, "needs quest 9 done")
    notFind(all_, "quest 1 ")
    notFind(all_, "quest 10")
    all.b.faction = "Horde"
    find(table.concat((function() local t = {}; for _, x in ipairs(GR.Handoff(all.a, all)) do t[#t + 1] = x.text end; return t end)(), "\n"),
        "is for the Horde")
end)

---------------------------------------------------------------------------
-- 9109
---------------------------------------------------------------------------
test("9109 observations from another build or a changed step are marked to check again", function()
    eq(GR.Expiry({ build = "65000" }, "1.15.8.65000"), nil, "same build")
    eq(GR.Expiry({ build = "64000" }, "1.15.8.65000"), "build")
    eq(GR.Expiry({ build = "65000", content = "a" }, "65000", "b"), "content")
    local g = Guide({ S("ACCEPT", { questId = 99901 }), S("ACCEPT", { questId = 99902 }) })
    AetherGuideCharDB.evidence = { loot = { old = { guide = "x", boss = 1, item = 2, observations = 1, build = "64000" },
        new = { guide = "x", boss = 1, item = 3, observations = 1, build = "65000" } } }
    AetherGuideDB.questVerification = { maps = {}, observations = {
        [g.id .. ":1"] = { questId = 99901, guideId = g.id, step = 1, mapId = 1429, x = 0.5, y = 0.5, build = "65000", content = "data:old" },
        [g.id .. ":2"] = { questId = 99902, guideId = g.id, step = 2, mapId = 1429, x = 0.5, y = 0.5, build = "65000",
            content = E:StepContentFingerprint(g.steps[2]) } } }
    eq(GR:MarkForRevalidation(), 2, "the old drop and the changed step")
    eq(AetherGuideCharDB.evidence.loot.old.revalidate, "build")
    eq(AetherGuideCharDB.evidence.loot.new.revalidate, nil)
    eq(AetherGuideDB.questVerification.observations[g.id .. ":1"].revalidate, "content")
    eq(AetherGuideDB.questVerification.observations[g.id .. ":2"].revalidate, nil)
    find(GR:EvidenceText(g, 1), "the step changed since: check again")
    find(GR:SummaryLine(g, 1), "1 to check again")
end)

test("9109 a quest point you capture keeps the step's content", function()
    local g = Guide({ S("ACCEPT", { questId = 99903 }) })
    E:SelectGuide(g.id, 1)
    local old = C_QuestLog.GetNextWaypoint
    C_QuestLog.GetNextWaypoint = function() return 1429, 0.4, 0.4 end
    local rec = E.QuestVerification:CaptureActive()
    C_QuestLog.GetNextWaypoint = old
    eq(rec.content, E:StepContentFingerprint(g.steps[1]))
end)

---------------------------------------------------------------------------
-- 9110
---------------------------------------------------------------------------
test("9110 a correction is previewed on a copy; the guide isn't changed", function()
    local g = Guide({ S("ACCEPT", { questId = 99951 }), S("COMPLETE", { questId = 99951, note = "Kill 10 Kobold Vermin." }),
        S("TURNIN", { questId = 99951 }) })
    local before = E:StepContentFingerprint(g.steps[2])
    local p = GR.Preview(g, 2, { x = 60, y = 40, note = "Kill 8 Kobold Vermin." })
    eq(#p.changes, 3)
    eq(p.changes[1].field, "note"); eq(p.changes[2].field, "x"); eq(p.changes[2].old, 50); eq(p.changes[2].new, 60)
    assert(p.before.counts and p.after.counts, "the checks before and after")
    eq(E:StepContentFingerprint(g.steps[2]), before, "the published step is untouched")
    eq(g.steps[2].x, 50)
    p = GR.Preview(g, 1, { moveAfter = 3 })
    eq(p.moved.from, 1); eq(p.moved.to, 3)
    eq(g.steps[1].action, "ACCEPT", "order untouched")
    local text = table.concat(GR.PreviewLines(p), "\n")
    find(text, "the guide itself isn't changed")
    find(text, "moves from 1 to 3")
end)

test("9110 /ag report fix previews, and save keeps it with a report", function()
    local g = Guide({ S("ACCEPT", { questId = 99961 }), S("TURNIN", { questId = 99961 }) })
    E:SelectGuide(g.id, 1)
    AetherGuideDB.reports = nil
    local shown
    local oldOpen = E.OpenCopyText
    E.OpenCopyText = function(title, text) shown = text end
    SR:Slash("fix note Talk to Marshal Dughan inside")
    find(shown, "note: (none) -> Talk to Marshal Dughan inside")
    eq(#SR.List(), 0, "nothing saved by a preview")
    SR:Slash("fix save")
    E.OpenCopyText = oldOpen
    local e = SR.List()[1]
    eq(e.reason, "text"); eq(e.fix.note, "Talk to Marshal Dughan inside")
    find(GR:ExportText(), "fix=")
    eq(GR.Parse(GR:ExportText())[1].fix.note, "Talk to Marshal Dughan inside", "the export carries the proposal")
    eq(g.steps[1].note, nil, "the guide is unchanged")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
