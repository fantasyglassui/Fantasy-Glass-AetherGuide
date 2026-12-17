-- 9.0 work order 08, Studio Enterprise (9031-9035): repairs go to a copy and
-- come back out, what changed by meaning (not by how it's written), batch
-- corrections with preview, apply, undo and an audit trail, your place kept
-- through a revision, and the before and after check giving the same answer
-- for anyone.
-- Run from the repo root: lua5.1 tests/studio_revisions_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua", "GuideQuality.lua", "GuideOptimization.lua",
    "EngineeringAudit.lua", "Ascension.lua", "StudioPro.lua", "StudioPublish.lua", "DataLayer.lua", "StudioChecks.lua", "StudioWorkshop.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local SP, ED, SW = E.StudioPro, E.RouteEditor, E.StudioWorkshop
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
print("AetherGuide 9.0 Studio Enterprise: repairs, revisions, batch corrections, progress, regressions")

E.GuideQuestReference = { [10] = "5|A|", [11] = "6|A|10", [12] = "12|A|11", [20] = "8|H|", [30] = "40|A|", [40] = "7|A|" }
E.GuidePointReference = { ["10:ACCEPT"] = { 1429, 40, 50, 197, "Marshal McBride", "test" } }
local names = { [10] = "First", [11] = "Second", [12] = "Third", [20] = "Horde one", [30] = "Far one", [40] = "Fourth" }
E.QuestTitle = function(_, q) return names[tonumber(q)] end
C_Map.GetMapInfo = function(m) if m == 1429 or m == 1436 then return { name = m == 1429 and "Elwynn Forest" or "Westfall" } end end
E.GuideMapDimensions = { [1429] = { 1000, 1000 } }

local said = {}
SP.Say = function(t) said[#said + 1] = t end
E.Print = function(_, t) said[#said + 1] = t end
local function lastSaid() return said[#said] or "" end

local function step(action, q, x, y, extra)
    local s = { action = action, questId = q or 0, zoneMapId = 1429, x = x or 10, y = y or 10 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local function route(id, steps, extra)
    local g = { id = id, title = id, category = "My Routes", faction = "Alliance", minLevel = 5, maxLevel = 10, steps = steps }
    for k, v in pairs(extra or {}) do g[k] = v end
    return g
end
local function own(g)
    AetherGuideDB.importedGuides = AetherGuideDB.importedGuides or {}
    local text = assert(E:ExportGuideToString(g))
    if E:GetGuide(g.id) then E:UnregisterGuide(g.id) end
    AetherGuideDB.importedGuides[g.id] = text
    assert(E:RegisterGuide(assert(E:ParseGuideString(text))))
    return E:GetGuide(g.id)
end
local function pack(g)
    if E:GetGuide(g.id) then E:UnregisterGuide(g.id) end
    assert(E:RegisterGuide(assert(E:ParseGuideString(assert(E:ExportGuideToString(g))))))
    return E:GetGuide(g.id)
end
local function text(g) return assert(E:ExportGuideToString(E:CopyRouteData(g))) end
local function show(v)
    if type(v) ~= "table" then return tostring(v) end
    local keys, out = {}, {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. show(v[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end
local function same(actual, expected, what)
    if show(actual) ~= show(expected) then error((what and (what .. ": ") or "") .. "expected " .. show(expected) .. ", got " .. show(actual), 2) end
end
local function closeEditor() ED.work, ED.dirty, ED.originalId, ED.copyOf, ED.undoOf, ED.undoStack = nil, false, nil, nil, nil, nil end
local function copy(t)
    if type(t) ~= "table" then return t end
    local o = {}
    for k, v in pairs(t) do o[k] = copy(v) end
    return o
end

---------------------------------------------------------------------------
-- 9031 Repairs: to a copy, undone, the original and your progress intact
---------------------------------------------------------------------------
test("9031 a repair to a pack's route goes into your own copy; undo takes it back; the route and your progress stay as they were", function()
    closeEditor()
    local g = pack(route("pack_fix", { step("ACCEPT", 10, 10, 10), step("ACCEPT", 11, 12, 12, { pre = { 99 } }),
        step("TURNIN", 10, 12, 12), step("TURNIN", 11, 12, 12) }, { category = "Leveling" }))
    local before = text(g)
    AetherGuideCharDB.guideProgress = { pack_fix = 3 }
    AetherGuideCharDB.skippedSteps = { pack_fix = { [2] = true } }
    local progress = copy({ AetherGuideCharDB.guideProgress, AetherGuideCharDB.skippedSteps })
    local list = SW:FixesCommand("pack_fix")
    eq(#list, 2, "the place and the unknown prerequisite")
    SW:FixesCommand("apply 1")
    assert(ED.work, "a draft is open: " .. lastSaid())
    assert(ED.work.id ~= "pack_fix", "the draft is a copy with its own id")
    eq(ED.copyOf, "pack_fix")
    eq(ED.work.steps[1].x, 40, "the repair is in the copy")
    assert(table.concat(said, "\n"):find("your own copy", 1, true), "the player is told it went into a copy")
    eq(text(E:GetGuide("pack_fix")), before, "the pack's route is untouched")
    eq(AetherGuideDB.importedGuides and AetherGuideDB.importedGuides[ED.work.id], nil, "nothing is saved until Save")
    -- A second fix goes into the same copy.
    SW:FixesCommand("apply 1")
    eq(ED.work.steps[2].pre, nil, "the unknown quest came off the step in the same copy")
    SW:FixesCommand("undo")
    eq(ED.work.steps[2].pre[1], 99, "the second fix is taken back")
    SW:FixesCommand("undo")
    eq(ED.work.steps[1].x, 10, "the first fix is taken back")
    local work = E:CopyRouteData(ED.work)
    work.id, work.title, work.category = g.id, g.title, g.category
    eq(text(work), before, "after undo the copy's steps are the original's")
    eq(#SW.fixes.list, 2, "both fixes are proposed again")
    eq(text(E:GetGuide("pack_fix")), before, "the route is as it was")
    same(copy({ AetherGuideCharDB.guideProgress, AetherGuideCharDB.skippedSteps }), progress, "progress is as it was")
    SW:FixesCommand("undo")
    assert(lastSaid():find("Nothing to undo", 1, true), lastSaid())
    closeEditor()
end)

test("9031 a repair to your own route and its undo leave the saved route and your progress alone", function()
    closeEditor()
    local g = own(route("own_fix", { step("ACCEPT", 10, 10, 10), step("TURNIN", 10, 12, 12) }))
    local before = AetherGuideDB.importedGuides.own_fix
    AetherGuideCharDB.guideProgress = { own_fix = 2 }
    SW:FixesCommand("own_fix")
    SW:FixesCommand("apply 1")
    eq(ED.originalId, "own_fix"); eq(ED.copyOf, nil)
    eq(ED.work.steps[1].x, 40)
    SW:FixesCommand("undo")
    eq(ED.work.steps[1].x, 10)
    eq(AetherGuideDB.importedGuides.own_fix, before, "the saved text is unchanged")
    eq(AetherGuideCharDB.guideProgress.own_fix, 2)
    eq(text(E:GetGuide("own_fix")), text(g))
    closeEditor()
end)

---------------------------------------------------------------------------
-- 9032 What changed: conditions, places, objectives, dependencies; not formatting
---------------------------------------------------------------------------
test("9032 a change only in how a route is written is no change", function()
    local a = route("fmt_a", { step("ACCEPT", 10, 40, 50, { note = "Talk to  the guard.", class = { "MAGE", "WARLOCK" }, pre = { 11, 12 } }),
        step("COMPLETE", 10, 41, 50, { objective = "Kill boars", count = 8, elite = false }),
        step("TURNIN", 10, 40, 50, { race = "Human", warn = "Careful" }) })
    local b = route("fmt_b", { step("ACCEPT", 10, 0.4, 0.5, { coordUnit = "normalized", note = "talk to the guard", class = { "WARLOCK", "MAGE" }, pre = { 12, 11 } }),
        step("COMPLETE", 10, 41.0, 50.0, { objective = "kill boars ", count = 8.0 }),
        step("TURNIN", 10, 40, 50, { race = { "Human" }, warn = "careful" }) })
    b.id, b.title = a.id, a.title
    local items = SW.Meaning(a, b)
    local t = {}
    for _, it in ipairs(items) do t[#t + 1] = it.kind .. ": " .. it.text end
    eq(#items, 0, table.concat(t, "\n"))
end)

test("9032 changed conditions, coordinates, objectives and dependencies are each found, once", function()
    E.stepConditions = E.stepConditions or {}
    local a = route("sem_a", {
        step("ACCEPT", 10, 40, 50, { pre = { 11 } }),
        step("COMPLETE", 10, 41, 50, { objective = "Kill boars", count = 8 }),
        step("TURNIN", 10, 40, 50, { class = "MAGE" }),
        step("ACCEPT", 40, 20, 20, { minLevel = 5 }),
        step("ACCEPT", 12, 20, 20),
    })
    local b = route("sem_b", {
        step("ACCEPT", 10, 40, 50, { pre = { 11, 30 }, preNeed = 1, excl = { 20 } }),
        step("COMPLETE", 10, 41, 50, { objective = "Kill wolves", count = 10 }),
        step("TURNIN", 10, 40, 50, { class = "PRIEST" }),
        step("ACCEPT", 40, 60, 20, { minLevel = 7, elite = true }),
        step("ACCEPT", 12, 20, 20, { choice = "left" }),
    }, { choices = { { group = "way", options = { { id = "left", text = "Left" }, { id = "right", text = "Right" } } } } })
    local items, c = SW.Meaning(a, b)
    local all = {}
    for _, it in ipairs(items) do all[#all + 1] = it.kind .. ": " .. it.text end
    local text = table.concat(all, "\n")
    eq(c.who, 1, "the class changed: " .. text)
    eq(c.path, 1, "a path now: " .. text)
    eq(c.waits, 3, "waits for 30, needs 1 of them, can't be done with 20: " .. text)
    eq(c.condition, 2, "level needed and elite: " .. text)
    eq(c.objective, 2, "objective and how many: " .. text)
    eq(c.place, 1, "quest 40 moved: " .. text)
    eq(c.removed, nil, "a changed objective is the same step, not one gone and one added: " .. text)
    eq(c.added, nil, text)
    assert(text:find("Kill wolves, was Kill boars", 1, true), text)
    assert(text:find("level needed changed: 7, was 5", 1, true), text)
    local lines = table.concat((SW.MeaningLines(a, b)), "\n")
    assert(lines:find("Objectives (2)", 1, true), lines)
end)

---------------------------------------------------------------------------
-- 9033 Batch corrections: preview, apply, undo, audit trail
---------------------------------------------------------------------------
test("9033 a batch edit is previewed, applied, taken back, and every apply and undo is in the audit trail", function()
    closeEditor()
    AetherGuideDB.studioPro = nil
    own(route("batch_a", { step("ACCEPT", 10, 40, 50, { note = "See Bob" }), step("TURNIN", 10, 40, 50) }))
    own(route("batch_b", { step("ACCEPT", 11, 40, 50, { note = "Bob waits" }), step("TURNIN", 11, 40, 50) }))
    own(route("batch_c", { step("ACCEPT", 12, 40, 50, { note = "Nobody" }), step("TURNIN", 12, 40, 50) }))
    local before = { a = AetherGuideDB.importedGuides.batch_a, b = AetherGuideDB.importedGuides.batch_b, c = AetherGuideDB.importedGuides.batch_c }
    for _, id in ipairs({ "batch_a", "batch_b", "batch_c" }) do assert(SP.BatchAdd(id)) end
    -- Preview (dry run): nothing changes, nothing is logged.
    local rows = SP:BatchCommand("preview replace Bob => Rob")
    local ok = 0
    for _, r in ipairs(rows) do if r.ok then ok = ok + 1 end end
    eq(ok, 2)
    eq(AetherGuideDB.importedGuides.batch_a, before.a, "a preview changes nothing")
    eq(#SP.Audit(), 0, "a preview isn't an apply")
    -- Apply
    SP:BatchCommand("apply replace Bob => Rob")
    eq(E:GetGuide("batch_a").steps[1].note, "See Rob")
    eq(E:GetGuide("batch_b").steps[1].note, "Rob waits")
    eq(AetherGuideDB.importedGuides.batch_c, before.c, "a route with nothing to change is left alone")
    local audit = SP.Audit()
    eq(#audit, 1)
    eq(audit[1].action, "apply"); eq(audit[1].tool, "batch"); eq(audit[1].count, 2)
    eq(audit[1].what, "replace Bob => Rob")
    same(audit[1].routes, { "batch_a", "batch_b" })
    -- Undo (rollback)
    SP:BatchCommand("undo")
    eq(AetherGuideDB.importedGuides.batch_a, before.a, "back as it was")
    eq(AetherGuideDB.importedGuides.batch_b, before.b)
    eq(E:GetGuide("batch_a").steps[1].note, "See Bob")
    eq(#audit, 2, "the undo is in the trail too")
    eq(audit[2].action, "undo"); eq(audit[2].count, 2)
    SP:BatchCommand("undo")
    assert(lastSaid():find("no change to take back", 1, true), lastSaid())
    eq(#SP.Audit(), 2, "the trail stays after the undo")
    -- A route changed again after the apply is left alone by the undo.
    SP:BatchCommand("apply levels 6-12")
    local changed = E:CopyRouteData(E:GetGuide("batch_c"))
    changed.title = "Changed by hand"
    assert(SP.SaveOwn(changed))
    local done, left = SP.Rollback()
    eq(done, 2); eq(left, 1)
    eq(E:GetGuide("batch_c").title, "Changed by hand", "your later change is kept")
    same(SP.Audit()[4].left, { "batch_c" })
    -- The trail as text, and its cap.
    local lines = table.concat(SP.AuditLines(), "\n")
    assert(lines:find("batch edit taken back (levels 6-12), 2 routes", 1, true), lines)
    assert(lines:find("Left alone: batch_c", 1, true), lines)
    for _ = 1, SP.MAX_AUDIT + 5 do SP.AddAudit({ action = "apply", tool = "batch", what = "x", routes = {}, count = 0 }) end
    eq(#SP.Audit(), SP.MAX_AUDIT, "capped")
    AetherGuideDB.studioPro = nil
end)

test("9033 search and replace shares the undo and the audit trail", function()
    AetherGuideDB.studioPro = nil
    own(route("rep_a", { step("ACCEPT", 10, 40, 50, { note = "Find Ann" }), step("TURNIN", 10, 40, 50) }))
    SW:ReplaceCommand("apply Ann => Anna")
    eq(E:GetGuide("rep_a").steps[1].note, "Find Anna")
    eq(SP.Audit()[1].tool, "replace")
    SW:ReplaceCommand("undo")
    eq(E:GetGuide("rep_a").steps[1].note, "Find Ann")
    eq(SP.Audit()[2].action, "undo")
    AetherGuideDB.studioPro = nil
end)

---------------------------------------------------------------------------
-- 9034 Progress through a revision
---------------------------------------------------------------------------
test("9034 saving an edited route keeps your place: steps added, removed and moved map to the same steps", function()
    closeEditor()
    local db = AetherGuideCharDB
    own(route("prog", { step("ACCEPT", 10, 10, 10), step("ACCEPT", 11, 11, 11), step("TURNIN", 10, 12, 12),
        step("TURNIN", 11, 13, 13), step("ACCEPT", 12, 14, 14), step("TURNIN", 12, 15, 15) }))
    assert(E:SelectGuide("prog", 5))
    db.guideProgress = db.guideProgress or {}
    db.guideProgress.prog = 5
    db.skippedSteps = { prog = { [2] = true } }
    eq(db.stepIndex, 5)
    -- Edit: step 3 (turn in 10, already passed) deleted, a new step added at the end.
    assert(ED:Begin("prog"))
    assert(ED:Delete(3))
    ED:Add(5)
    ED:Set(6, "action", "TRAVEL"); ED:Set(6, "zoneMapId", 1429); ED:Set(6, "x", 5); ED:Set(6, "y", 5)
    assert(ED:Save())
    local g = E:GetGuide("prog")
    eq(g.steps[db.stepIndex].questId, 12, "still on the pickup of quest 12")
    eq(g.steps[db.stepIndex].action, "ACCEPT")
    eq(db.stepIndex, 4, "which is step 4 now")
    eq(db.guideProgress.prog, 4)
    local skipped = {}
    for i in pairs(db.skippedSteps.prog or {}) do skipped[#skipped + 1] = i end
    same(skipped, { 2 }, "the skipped step (accept 11) moved with it")
    -- When your step itself is gone, you go back to the first step that changed, never past it.
    local cut = E:CopyRouteData(g)
    table.remove(cut.steps, 4)
    assert(SP.SaveOwn(cut))
    eq(db.stepIndex, 4, "the first changed place, not the start")
    -- DEV14: a step added before your place is one you haven't done: the
    -- route reopens there instead of passing it without a word.
    local edited = E:CopyRouteData(E:GetGuide("prog"))
    table.insert(edited.steps, 1, step("TRAVEL", 0, 1, 1))
    assert(SP.SaveOwn(edited))
    eq(db.stepIndex, 1, "back to the new step")
    db.activeGuideId, db.stepIndex = nil, 1
    closeEditor()
end)

test("9034 steps with stable ids keep your place even when they are edited", function()
    local db = AetherGuideCharDB
    own(route("prog_ids", { step("ACCEPT", 10, 10, 10, { stepId = "a" }), step("TURNIN", 10, 12, 12, { stepId = "b" }),
        step("ACCEPT", 11, 14, 14, { stepId = "c" }), step("TURNIN", 11, 15, 15, { stepId = "d" }) }))
    assert(E:SelectGuide("prog_ids", 3))
    local edited = E:CopyRouteData(E:GetGuide("prog_ids"))
    edited.steps[3].note = "A note now"
    edited.steps[1], edited.steps[2] = edited.steps[2], edited.steps[1]
    table.insert(edited.steps, step("TRAVEL", 0, 1, 1, { stepId = "z" }))
    assert(SP.SaveOwn(edited))
    eq(E:GetGuide("prog_ids").steps[db.stepIndex].stepId, "c")
    -- A new step before your place reopens the route there (DEV14).
    edited = E:CopyRouteData(E:GetGuide("prog_ids"))
    table.insert(edited.steps, 1, step("TRAVEL", 0, 2, 2, { stepId = "y" }))
    assert(SP.SaveOwn(edited))
    eq(E:GetGuide("prog_ids").steps[db.stepIndex].stepId, "y")
    db.activeGuideId, db.stepIndex = nil, 1
end)

---------------------------------------------------------------------------
-- 9035 Before and after: deterministic, with what turns out differently
---------------------------------------------------------------------------
test("9035 the before and after check gives the same result for any character and reports changed outcomes", function()
    AetherGuideDB.studioPro = nil -- no saved test players
    local a = route("reg_a", { step("ACCEPT", 10, 10, 10), step("ACCEPT", 11, 20, 20), step("TURNIN", 10, 30, 30),
        step("TURNIN", 11, 40, 40), step("TRAVEL", 0, 50, 50, { class = "MAGE", note = "Mage trainer" }) })
    local b = route("reg_b", { step("ACCEPT", 10, 10, 10), step("ACCEPT", 11, 20, 20), step("TURNIN", 10, 30, 30),
        step("TRAVEL", 0, 50, 50, { class = "MAGE", note = "Mage trainer" }), step("ACCEPT", 12, 60, 60, { class = "PRIEST" }),
        step("TURNIN", 12, 60, 61, { class = "PRIEST" }) })
    local r1 = SW.Regress(a, b)
    -- Someone else runs it: another side, class and race.
    local uf, uc, ur, ul = UnitFactionGroup, UnitClass, UnitRace, UnitLevel
    UnitFactionGroup = function() return "Horde" end
    UnitClass = function() return "Shaman", "SHAMAN" end
    UnitRace = function() return "Orc", "Orc" end
    UnitLevel = function() return 44 end
    local r2 = SW.Regress(a, b)
    UnitFactionGroup, UnitClass, UnitRace, UnitLevel = uf, uc, ur, ul
    assert(type(r1.digest) == "string" and r1.digest ~= "", "there is a digest")
    eq(r2.digest, r1.digest, "the same versions give the same result for anyone")
    eq(SW.Regress(a, b).digest, r1.digest, "and every time")
    -- Who the test players are: from the routes, in the same order.
    local namesOf = {}
    for _, p in ipairs(r1.players) do namesOf[#namesOf + 1] = p.name end
    same(namesOf, { "Alliance", "Alliance, Mage", "Alliance, Priest" })
    -- What turns out differently.
    eq(r1.worse, true)
    local anyone = r1.players[1]
    same(anyone.lost, { 11 }, "quest 11 is no longer handed in")
    eq(#anyone.lostSteps, 1)
    local priest = r1.players[3]
    same(priest.gained, { 12 }, "the priest hands in quest 12 now")
    local kinds = {}
    for _, c in ipairs(r1.changed) do kinds[c.kind] = (kinds[c.kind] or 0) + 1 end
    eq(kinds.questLost, 3, "every player loses quest 11")
    eq(kinds.questGained, 1)
    local lines = table.concat(SW.RegressLines(a, b, r1), "\n")
    assert(lines:find("Alliance no longer hands in Second.", 1, true), lines)
    assert(lines:find("Alliance, Priest hands in Third now.", 1, true), lines)
    -- No change: nothing turns out differently.
    local same = SW.Regress(a, a)
    eq(#same.changed, 0); eq(same.worse, false)
    assert(table.concat(SW.RegressLines(a, a, same), "\n"):find("Every test player gets the same", 1, true))
end)

H.done()
