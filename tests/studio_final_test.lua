-- 6.0 final #16-#20: branching route simulation, version restore, recorded
-- path simplification, prerequisite checks and drag-and-drop move logic.
-- Run from the repo root: lua5.1 tests/studio_final_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local GS, ED, R = Engine.GuideStudio, Engine.RouteEditor, Engine.Recorder
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
print("AetherGuide guide studio, final checks")

local function step(action, q, extra)
    local s = { action = action, questId = q or 0, zoneMapId = 1429, x = 10, y = 10 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local function kinds(issues)
    local t = {}
    for _, p in ipairs(issues) do t[#t + 1] = p.kind .. ":" .. p.step end
    return table.concat(t, ",")
end
local function notes(steps)
    local t = {}
    for _, s in ipairs(steps) do t[#t + 1] = tostring(s.note) end
    return table.concat(t, ",")
end

---------------------------------------------------------------------------
-- 16: every way through a branching route
---------------------------------------------------------------------------
local function branching()
    return { id = "b", title = "B",
        choices = { { group = "where", options = { { id = "north", text = "North" }, { id = "south", text = "South" } } } },
        steps = {
            step("ACCEPT", 1),                                  -- 1 everyone
            step("TRAVEL", 0, { choice = "north" }),            -- 2
            step("TRAVEL", 0, { choice = "south" }),            -- 3
            step("TRAVEL", 0, { faction = "Horde" }),           -- 4
            step("TURNIN", 1),                                  -- 5 everyone
        } }
end

test("a sound branching route: every step reachable, every way ends, no dead ends", function()
    local r = GS.Simulate(branching())
    eq(#r.unreachable, 0, "all reachable"); eq(#r.stalled, 0, "none stalled")
    eq(#r.emptyPaths, 0, "both paths have steps"); eq(r.endless, 0, "all end"); eq(r.empty, 0, "none empty")
    -- 2 paths x (Horde, anyone else) = 4 ways
    eq(r.runs, 4, "ways through"); eq(r.truncated, false, "not cut short")
    eq(#GS.CheckLines(branching()), 0, "nothing to report")
end)

test("a step no way reaches, and a path with no steps, are found", function()
    local g = branching()
    g.steps[2].choice = "nowhere"       -- not a path of this route
    g.steps[3].faction = "Horde"; g.steps[3].choice = "south"
    g.steps[4].class = "MAGE"; g.steps[4].faction = nil
    local r = GS.Simulate(g)
    -- step 2's path doesn't exist; north has no steps now.
    assert(#r.unreachable >= 1 and r.unreachable[1] == 2, "step 2 is never played: " .. table.concat(r.unreachable, ","))
    local names = {}
    for _, p in ipairs(r.emptyPaths) do names[#names + 1] = p.option end
    eq(table.concat(names, ","), "North", "North has no step")
    local lines = GS.CheckLines(g)
    assert(#lines >= 2, "the player is told")
end)

test("a way through that plays nothing is a dead end", function()
    local g = { id = "d", title = "D", steps = { step("TRAVEL", 0, { faction = "Horde" }), step("TRAVEL", 0, { faction = "Alliance" }) } }
    local r = GS.Simulate(g)
    assert(r.empty > 0, "someone who is neither side has no step")
    local found = false
    for _, p in ipairs(GS.RouteIssues(g)) do if p.kind == "empty" then found = true end end
    assert(found, "reported")
end)

test("a step that waits for a quest never handed in on its path is stalled, and the route still ends", function()
    local g = { id = "s", title = "S",
        choices = { { group = "g", options = { { id = "a", text = "A" }, { id = "b", text = "B" } } } },
        steps = {
            step("ACCEPT", 1, { choice = "a" }), step("TURNIN", 1, { choice = "a" }),
            step("ACCEPT", 2, { pre = { 1 } }),   -- after quest 1: only handed in on path a
            step("TRAVEL", 0, { choice = "b" }),
        } }
    local r = GS.Simulate(g)
    eq(r.stalled[1], 3, "step 3 skipped on path b"); eq(r.endless, 0, "still ends")
    eq(#r.unreachable, 0, "played on path a")
end)

test("simulating never touches saved progress or the guide", function()
    local g = branching()
    local text = Engine:ExportGuideToString(g)
    AetherGuideCharDB.guideProgress = { keep = 7 }
    GS.Simulate(g)
    eq(AetherGuideCharDB.guideProgress.keep, 7, "progress")
    eq(Engine:ExportGuideToString(g), text, "same guide")
end)

test("a big branching route is capped, not run for ever", function()
    local choices, steps = {}, { step("ACCEPT", 1) }
    for i = 1, 12 do
        choices[i] = { group = "g" .. i, options = { { id = "a" .. i, text = "A" }, { id = "b" .. i, text = "B" } } }
        steps[#steps + 1] = step("TRAVEL", 0, { choice = "a" .. i })
    end
    local keep = GS.MAX_RUNS
    GS.MAX_RUNS = 100
    local r = GS.Simulate({ id = "big", title = "Big", choices = choices, steps = steps })
    GS.MAX_RUNS = keep
    eq(r.truncated, true, "cut short"); assert(r.runs <= 100, "runs: " .. r.runs)
end)

test("a route whose next route leads back is a loop", function()
    local a = { id = "loopA", title = "A", nextGuideId = "loopB", steps = { step("TRAVEL", 0) } }
    local b = { id = "loopB", title = "B", nextGuideId = "loopA", steps = { step("TRAVEL", 0) } }
    Engine:RegisterGuide(a); Engine:RegisterGuide(b)
    eq(GS.NextLoop(a), "loopA", "back to A")
    eq(GS.NextLoop({ id = "x", nextGuideId = "x" }), "x", "itself")
    eq(GS.NextLoop({ id = "z", nextGuideId = "loopA" }), "loopA", "joins a loop")
    b.nextGuideId = nil
    eq(GS.NextLoop(a), nil, "a chain that ends")
    eq(GS.NextLoop({ id = "q" }), nil, "no next route")
end)

---------------------------------------------------------------------------
-- 19: prerequisites
---------------------------------------------------------------------------
test("prerequisites: fine when the quest is handed in earlier", function()
    local g = { id = "p", title = "P", steps = { step("ACCEPT", 1), step("TURNIN", 1), step("ACCEPT", 2, { pre = { 1 } }) } }
    eq(#GS.PreIssues(g), 0, "no issue")
end)

test("prerequisites: a step that needs a later step, and itself", function()
    local g = { id = "p", title = "P", steps = {
        step("ACCEPT", 2, { pre = { 1 } }), step("ACCEPT", 1), step("TURNIN", 1),
        step("TURNIN", 9, { pre = { 9 } }) } }
    eq(kinds(GS.PreIssues(g)), "later:1,self:4", "later and self")
    local p = GS.PreIssues(g)[1]
    eq(p.other, 3, "points at the turn-in")
    local lines = GS.CheckLines(g, true)
    assert(lines[1]:find("step 3", 1, true) and lines[1]:find("Step 1", 1, true), lines[1])
end)

test("prerequisites: steps that wait for each other are one cycle, said once", function()
    local g = { id = "c", title = "C", steps = {
        step("ACCEPT", 1, { pre = { 2 } }), step("TURNIN", 1),
        step("ACCEPT", 2, { pre = { 1 } }), step("TURNIN", 2) } }
    local issues = GS.PreIssues(g)
    eq(kinds(issues), "cycle:1", "one cycle")
    eq(table.concat(issues[1].steps, ","), "1,2,3,4", "its steps: the pickups and hand-ins that wait")
end)

test("prerequisites: a quest nothing knows is flagged, a known one outside the route is not", function()
    local g = { id = "u", title = "U", steps = { step("ACCEPT", 2, { pre = { 777001 } }) } }
    eq(kinds(GS.PreIssues(g)), "unknown:1", "unknown quest")
    local keep = Engine.QuestTitle
    Engine.QuestTitle = function(_, q) if q == 777001 then return "Known" end end
    eq(#GS.PreIssues(g), 0, "known quest, done before the route")
    Engine.QuestTitle = keep
end)

test("prerequisites: handed in only on another side or path", function()
    local g = { id = "br", title = "BR",
        choices = { { group = "g", options = { { id = "a", text = "A" }, { id = "b", text = "B" } } } },
        steps = { step("TURNIN", 1, { choice = "a" }), step("ACCEPT", 2, { pre = { 1 }, choice = "b" }),
            step("ACCEPT", 3, { pre = { 1 }, choice = "a" }), step("ACCEPT", 4, { pre = { 1 }, faction = "Horde" }) } }
    g.steps[1].faction = "Alliance"
    eq(kinds(GS.PreIssues(g)), "branch:2,branch:4", "path b and the Horde step never meet the turn-in")
end)

test("prerequisites: any-of (preNeed) is met by one good prerequisite", function()
    local g = { id = "n", title = "N", steps = { step("TURNIN", 1), step("ACCEPT", 3, { pre = { 1, 2 }, preNeed = 1 }) } }
    eq(#GS.PreIssues(g), 0, "one of two is enough")
    g.steps[2].preNeed = nil
    assert(#GS.PreIssues(g) >= 1, "both are needed")
end)

test("the editor lists prerequisite problems when saving", function()
    ED:Begin(nil)
    ED:Add(); ED:Set(1, "action", "ACCEPT"); ED:Set(1, "questId", "5")
    ED:Add(); ED:Set(2, "action", "TURNIN"); ED:Set(2, "questId", "4")
    assert(ED:SetWho(1, "after 4"))
    local found
    for _, t in ipairs(ED:Problems()) do if t:find("quest 4", 1, true) then found = t end end
    assert(found, "problem listed")
    ED.dirty = false
end)

---------------------------------------------------------------------------
-- 20: drag and drop
---------------------------------------------------------------------------
local function list(...) local t = {}; for i, n in ipairs({ ... }) do t[i] = { note = n } end return t end
local function order(steps) return notes(steps) end

test("move logic: first, last, onto itself, out of range, empty", function()
    local s = list("a", "b", "c", "d")
    eq(GS.MoveTo(s, 1, 4), 4, "first to last"); eq(order(s), "b,c,d,a", "order")
    eq(GS.MoveTo(s, 4, 1), 1, "last to first"); eq(order(s), "a,b,c,d", "back")
    eq(GS.MoveTo(s, 2, 2), nil, "onto itself"); eq(order(s), "a,b,c,d", "unchanged")
    eq(GS.MoveTo(s, 1, 99), 4, "past the end is last")
    eq(GS.MoveTo(s, 4, -5), 1, "before the start is first")
    eq(order(s), "a,b,c,d", "round trip")
    eq(GS.MoveTo(s, 0, 2), nil, "no step 0"); eq(GS.MoveTo(s, 9, 2), nil, "no step 9")
    eq(GS.MoveTo(s, 1.5, 2), nil, "half a step"); eq(GS.MoveTo(s, 2, nil), nil, "no target")
    eq(GS.MoveTo(s, "x", 2), nil, "not a number"); eq(GS.MoveTo(s, 2, 0 / 0), nil, "NaN")
    eq(GS.MoveTo(s, 1, 2.7), 2, "a fractional drop lands on a whole place")
    eq(GS.MoveTo({}, 1, 1), nil, "empty list"); eq(GS.MoveTo(nil, 1, 2), nil, "no list")
    eq(GS.MoveTo(list("only"), 1, 3), nil, "one step")
    eq(#s, 4, "never loses a step")
end)

test("the editor: a move keeps the selection on its own step", function()
    ED:Begin(nil)
    for _, n in ipairs({ "a", "b", "c", "d" }) do ED:Add(); ED:Set(ED.sel, "note", n) end
    ED.sel = 3                                   -- "c" is selected
    assert(ED:MoveTo(1, 4), "move a to the end")
    eq(order(ED.work.steps), "b,c,d,a", "moved"); eq(ED:Step().note, "c", "c still selected")
    assert(ED:MoveTo(4, 1), "and back")
    eq(ED:Step().note, "c", "c still selected"); eq(ED.sel, 3, "at 3 again")
    ED.sel = 2
    assert(ED:MoveTo(2, 4)); eq(ED:Step().note, "b", "dragging the selected step takes the selection with it")
    ED.sel = nil
    assert(ED:MoveTo(1, 2)); eq(ED.sel, 2, "nothing selected: the moved step is")
    eq(ED:MoveTo(2, 2), false, "onto itself: no change"); eq(ED:MoveTo(9, 1), false, "no such step")
end)

test("the editor: move up and down with a neighbour selected, delete before the selection", function()
    ED:Begin(nil)
    for _, n in ipairs({ "a", "b", "c" }) do ED:Add(); ED:Set(ED.sel, "note", n) end
    ED.sel = 2
    assert(ED:Move(1, 1))                        -- a swaps with b, the selected step
    eq(order(ED.work.steps), "b,a,c", "swapped"); eq(ED:Step().note, "b", "the selected neighbour keeps its selection")
    ED.sel = 3
    assert(ED:Delete(1))
    eq(ED:Step().note, "c", "deleting an earlier step keeps the selection on c")
    assert(ED:Delete(ED.sel)); eq(ED.sel, 1, "deleting the selected one picks the one in its place")
    assert(ED:Delete(1)); eq(ED.sel, nil, "empty list: nothing selected")
    eq(ED:Delete(1), false, "nothing to delete"); eq(ED:Move(1, 1), false, "nothing to move")
    eq(ED:MoveTo(1, 2), false, "empty guide")
    local none = ED.work; ED.work = nil
    eq(ED:MoveTo(1, 2), false, "no route open"); ED.work = none
end)

test("the editor: undo takes back add, delete and move", function()
    ED:Begin(nil)
    for _, n in ipairs({ "a", "b", "c" }) do ED:Add(); ED:Set(ED.sel, "note", n) end
    ED.undoStack = {}; ED.undoOf = ED.work
    ED.sel = 1
    assert(ED:MoveTo(1, 3)); eq(order(ED.work.steps), "b,c,a", "moved")
    assert(ED:Undo()); eq(order(ED.work.steps), "a,b,c", "undone"); eq(ED.sel, 1, "selection back")
    assert(ED:Delete(2)); eq(#ED.work.steps, 2, "deleted")
    assert(ED:Undo()); eq(order(ED.work.steps), "a,b,c", "undeleted")
    ED:Add(); eq(#ED.work.steps, 4, "added")
    assert(ED:Undo()); eq(#ED.work.steps, 3, "unadded")
    assert(ED:Move(1, 1)); assert(ED:Undo()); eq(order(ED.work.steps), "a,b,c", "move undone")
    eq(ED:MoveTo(2, 2), false, "a refused move leaves nothing to undo")
    eq(select(1, ED:Undo()), false, "nothing left"); eq(select(2, ED:Undo()), "Nothing to undo.", "says so")
    ED:Begin(nil)
    eq(select(1, ED:Undo()), false, "a new route starts with no undo")
    for i = 1, ED.UNDO_MAX + 5 do ED:Add() end
    assert(#ED.undoStack <= ED.UNDO_MAX, "capped")
end)

test("the editor: moving a step before the quest it needs says so", function()
    ED:Begin(nil)
    ED:Add(); ED:Set(1, "action", "TURNIN"); ED:Set(1, "questId", "8")
    ED:Add(); ED:Set(2, "action", "ACCEPT"); ED:Set(2, "questId", "9")
    assert(ED:SetWho(2, "after 8"))
    local ok, warn = ED:MoveTo(1, 2)             -- the turn-in goes after the step that needs it
    eq(ok, true, "moved"); assert(warn and warn:find("quest 8", 1, true), tostring(warn))
    local ok2, warn2 = ED:MoveTo(2, 1)
    eq(ok2, true, "back"); eq(warn2, nil, "no warning when it is fine again")
end)

test("moving across branches only changes the order, and the tags stay", function()
    local g = branching()
    local north = g.steps[2]
    assert(GS.MoveTo(g.steps, 2, 3))
    eq(g.steps[3], north, "moved in front of the south step"); eq(north.choice, "north", "its path is kept")
    eq(#GS.Outline(g), 3, "still three branches")
end)

---------------------------------------------------------------------------
-- 17: version restore
---------------------------------------------------------------------------
local function guideText(g) return Engine:ExportGuideToString(g) end

test("save, change, restore gives back exactly the saved route", function()
    AetherGuideDB.guideVersions = nil
    ED:Begin(nil)
    ED:Add(); ED:Set(1, "action", "ACCEPT"); ED:Set(1, "questId", "11"); ED:Set(1, "note", "first")
    ED:Add(); ED:Set(2, "note", "second")
    assert(GS.AddPath(ED.work, "Where", "North, South"))
    assert(ED:SetWho(2, "horde, path south"))
    ED:SetTitle("Studio route")
    local ok, g = ED:Save()
    assert(ok, tostring(g))
    local id = g.id
    local saved = guideText(Engine:GetGuide(id))
    -- Change it and save again.
    ED:Begin(id)
    ED:Set(1, "note", "changed"); ED:Add(); ED:Delete(1); ED:SetTitle("Another title")
    assert(ED:Save())
    assert(guideText(Engine:GetGuide(id)) ~= saved, "really changed")
    eq(#GS:Versions(id), 1, "the first save was kept")
    -- Restore in place and save: the route is what it was.
    ED.dirty = false
    local done, err = GS:Restore(id, 1, true)
    assert(done, tostring(err))
    eq(ED.work.id, id, "same route"); eq(ED.originalId, id, "replaces it")
    assert(ED.dirty, "a draft until saved")
    assert(ED:Save())
    eq(guideText(Engine:GetGuide(id)), saved, "exactly the saved route")
    eq(Engine:GetGuide(id).title, "Studio route", "title back")
    ED.dirty = false
end)

test("restoring as a copy leaves the route alone and refuses over unsaved work", function()
    local id
    for rid in pairs(AetherGuideDB.guideVersions) do id = rid end
    local before = guideText(Engine:GetGuide(id))
    ED.dirty = false
    assert(GS:Restore(id, 1))
    assert(ED.work.id ~= id, "a new id"); eq(ED.originalId, nil, "its own route")
    eq(guideText(Engine:GetGuide(id)), before, "route unchanged")
    eq(select(1, GS:Restore(id, 1, true)), false, "not over unsaved work")
    ED.dirty = false
end)

test("damaged and old versions are handled", function()
    AetherGuideDB.guideVersions = { dmg = {
        "junk", 42, { text = 5 }, { at = 1, text = "" },
        { at = 5, title = "T", steps = 1, text = "AG2:00000000:not a guide" },
        { at = 6, text = "AG1:old_route~Old~General~Both~1~10~;ACCEPT,5,1429,10,10,hello" },
    }, notlist = "oops" }
    eq(#GS:Versions("dmg"), 2, "only entries with text are listed")
    eq(#GS:Versions("notlist"), 0, "a route entry that isn't a list")
    eq(#GS:Versions("nothing"), 0, "unknown route")
    local g, err = GS:VersionGuide("dmg", 1)
    eq(g, nil, "bad checksum"); assert(type(err) == "string" and err:find("damaged", 1, true), tostring(err))
    local old = assert(GS:VersionGuide("dmg", 2), "an old AG1 version still opens")
    eq(old.steps[1].questId, 5, "its step")
    eq(select(1, GS:VersionGuide("dmg", 7)), nil, "no such number"); eq(select(1, GS:VersionGuide("dmg", "x")), nil, "not a number")
    ED.dirty = false
    local ok, why = GS:Restore("dmg", 1, true)
    eq(ok, false, "refuses a damaged one"); assert(why, "with a reason")
    -- A new snapshot cleans the damage out of the list.
    assert(GS:Snapshot("dmg", "AG1:x", "T", 1))
    eq(#GS:Versions("dmg"), 3, "the good ones and the new one")
    AetherGuideDB.guideVersions = "garbage"
    eq(#GS:Versions("dmg"), 0, "a damaged store reads as empty")
    assert(GS:Snapshot("a", "text", "A", 1), "and takes a new one")
    AetherGuideDB.guideVersions = nil
    Engine.slashCommands.versions.fn("")
end)

---------------------------------------------------------------------------
-- 18: recorded path simplification
---------------------------------------------------------------------------
local function walk(x, y, map, extra)
    local s = { action = "TRAVEL", questId = 0, zoneMapId = map or 1429, x = x, y = y, note = "Walk here" }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

test("Douglas-Peucker keeps turns and drops points on a line", function()
    local pts = { { 0, 0 }, { 50, 1 }, { 100, 0 }, { 100, 100 }, { 100, 200 } }
    local keep = R.DouglasPeucker(pts, 10)
    eq(keep[1], true, "first"); eq(keep[3], true, "the corner"); eq(keep[5], true, "last")
    eq(keep[2], nil, "a point on the line goes"); eq(keep[4], nil, "so does the one on the second leg")
    local back = R.DouglasPeucker({ { 0, 0 }, { 100, 0 }, { 0, 1 } }, 10)
    eq(back[2], true, "a turn back is kept")
    eq(#R.DouglasPeucker({ { 1, 1 } }, 5) >= 0, true, "one point")
    local same = R.DouglasPeucker({ { 3, 3 }, { 3, 3 }, { 3, 3 } }, 1)
    eq(same[2], nil, "the same spot")
end)

test("a long straight walk is thinned, turns and map changes stay", function()
    R.MapSize = function() return 5000, 5000 end    -- 1% = 50 yards
    local steps = {
        step("ACCEPT", 5, { note = "Accept" }),
        walk(10, 10), walk(20, 10.1), walk(30, 10), walk(40, 10.2), -- straight east
        walk(50, 10),                                              -- the corner
        walk(50, 20), walk(50.1, 30), walk(50, 40),               -- straight south
        walk(50, 50, 1430, { note = "Into Elsewhere" }),            -- map change (kept)
        walk(52, 50, 1430), walk(54, 50.1, 1430), walk(56, 50, 1430),
        step("TURNIN", 5, { note = "Turn in" }),
    }
    local out, dropped = R.Simplify(steps)
    assert(dropped > 0, "something was dropped")
    eq(#out + dropped, #steps, "nothing else lost")
    local has = {}
    for _, s in ipairs(out) do has[s] = true end
    eq(has[steps[1]] and has[steps[#steps]], true, "quest steps stay")
    eq(has[steps[6]], true, "the corner stays")
    eq(has[steps[10]], true, "the map change stays")
    eq(has[steps[3]], nil, "a point on the straight leg goes")
    eq(has[steps[7]], nil, "and on the next leg")
    -- The result is still in order.
    local last = 0
    for i, s in ipairs(steps) do if has[s] then assert(i > last); last = i end end
    -- A rerun changes nothing more.
    local again, more = R.Simplify(out)
    eq(more, 0, "already simple"); eq(#again, #out, "same")
    R.MapSize = nil
end)

test("simplifying leaves your own marks, flights and other steps alone", function()
    R.MapSize = function() return 5000, 5000 end
    local steps = { walk(10, 10), walk(20, 10), walk(30, 10, 1429, { note = "Waypoint marker" }), walk(40, 10),
        { action = "FLY", questId = 0, zoneMapId = 1429, x = 50, y = 10, note = "Take the flight" },
        walk(60, 10), walk(70, 10, 1429, { hearth = "Inn" }), walk(80, 10) }
    local out, dropped = R.Simplify(steps)
    eq(dropped, 3, "the plain walked points on the line: 20, 40 and 60")
    eq(#out, 5, "the rest")
    eq(R.IsWalkPoint(steps[3]), false, "a mark is not a walked point")
    eq(R.IsWalkPoint(steps[5]), false, "a flight is not")
    eq(R.IsWalkPoint(steps[7]), false, "a step with extra data is not")
    eq(R.IsWalkPoint(steps[1]), true, "a walked point is")
    eq(select(2, R.Simplify({})), 0, "an empty recording")
    eq(#R.Simplify({ walk(1, 1) }), 1, "a single point stays")
    R.MapSize = nil
end)

test("without the map's size nothing is guessed", function()
    R.MapSize = function() return nil end
    local steps = { walk(10, 10), walk(20, 10), walk(20, 10), walk(30, 10) }
    local out, dropped = R.Simplify(steps)
    eq(dropped, 1, "only the repeated point"); eq(#out, 3, "the rest")
    R.MapSize = nil
end)

test("the recording opens in the editor simplified; the recording itself stays whole", function()
    R.MapSize = function() return 5000, 5000 end
    Engine:SetSetting("recordRoutes", true)
    assert(R:Start("Walk"))
    local st = R.State()
    for i = 1, 9 do st.steps[#st.steps + 1] = walk(10 + i * 5, 20) end
    st.steps[#st.steps + 1] = walk(55, 40)
    R:Stop()
    eq(#st.steps, 10, "kept as recorded")
    ED.work, ED.dirty = nil, false
    assert(R:OpenInEditor())
    eq(#ED.work.steps, 3, "start, the corner and the end")
    eq(#R.State().steps, 10, "recording untouched")
    R:Clear(); ED.work, ED.dirty = nil, false
    R.MapSize = nil
end)

H.done()
