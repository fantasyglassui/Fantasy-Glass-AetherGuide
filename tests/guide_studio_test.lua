-- 6.0 guide creation studio (GuideStudio.lua, Recorder.lua, RouteEditor.lua):
-- map placing, drag and drop, branches, test runs, versions, step compare and
-- the route recorder.
-- Run from the repo root: lua5.1 tests/guide_studio_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local GS, ED, R = Engine.GuideStudio, Engine.RouteEditor, Engine.Recorder
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
print("AetherGuide guide studio")

local function step(action, q, x, y, extra)
    local s = { action = action, questId = q or 0, zoneMapId = 1429, x = x or 10, y = y or 10 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

test("Only for: sides, classes, races, quests and paths are read and written back", function()
    local g = { steps = {}, choices = nil }
    local c = assert(GS.ParseWho("Horde, mage, warlock, undead, after 123", g))
    eq(c.faction, "Horde", "one side")
    eq(#c.class, 2, "two classes"); eq(c.class[1], "MAGE", "class file name")
    eq(c.race, "Scourge", "undead is Scourge")
    eq(c.pre[1], 123, "after a quest")
    eq(GS.ParseWho("alliance, horde", g).faction, nil, "both sides is everyone")
    eq(GS.ParseWho("", g).class, nil, "empty clears")
    eq(GS.ParseWho("race Skyborne", g).race, "Skyborne", "a race not in the list")
    local bad, why = GS.ParseWho("banana", g)
    eq(bad, nil, "unknown word"); assert(why:find("banana", 1, true), why)
    eq(GS.ParseWho("path darkshore", g), nil, "no such path yet")
    assert(GS.AddPath(g, "Where at 20", "Darkshore, Westfall"))
    eq(g.choices[1].options[2].id, "westfall", "option ids")
    eq(GS.ParseWho("path Westfall", g).choice, "westfall", "path by its text")
    eq(select(1, GS.AddPath(g, "Where at 20", "a, b")), nil, "same question twice")
    eq(select(1, GS.AddPath(g, "One", "only")), nil, "two options at least")
    local s = step("ACCEPT", 5)
    assert(GS.SetWho(s, "horde, mage, nightelf, path westfall, after 7", g))
    eq(GS.WhoText(s, g), "horde, mage, nightelf, after 7, path Westfall", "written back as typed")
    eq(GS.WhoTag(s, g), "Horde, Mage, Night Elf, after #7, Westfall", "tag for the list")
    assert(GS.SetWho(s, "", g))
    eq(GS.WhoTag(s, g), nil, "everyone again")
    eq(s.pre, nil, "after cleared")
end)

test("a branching route saves, reloads and keeps its branches", function()
    ED:Begin(nil)
    H.player.x, H.player.y = 0.3, 0.4
    ED:Add(); ED:Set(1, "action", "ACCEPT"); ED:Set(1, "questId", "11")
    ED:Add(); ED:Set(2, "action", "TURNIN"); ED:Set(2, "questId", "11")
    assert(GS.AddPath(ED.work, "Where next", "North, South"))
    assert(ED:SetWho(1, "horde, mage"))
    assert(ED:SetWho(2, "path south"))
    local ok, parsed = ED:Save()
    assert(ok, tostring(parsed))
    eq(parsed.steps[1].faction, "Horde", "faction kept")
    eq(parsed.steps[2].choice, "south", "path kept")
    eq(#parsed.choices, 1, "choices kept")
    eq(#GS.Outline(parsed), 2, "two branches")
    eq(select(1, ED:SetWho(1, "nonsense")), false, "a bad Only for is refused")
end)

test("drag and drop moves a step to another place", function()
    local steps = { "a", "b", "c", "d" }
    eq(GS.MoveTo(steps, 1, 3), 3, "down"); eq(table.concat(steps), "bcad", "a after c")
    eq(GS.MoveTo(steps, 4, 1), 1, "up"); eq(table.concat(steps), "dbca", "d first")
    eq(GS.MoveTo(steps, 2, 99), 4, "past the end goes last"); eq(table.concat(steps), "dcab", "b last")
    eq(GS.MoveTo(steps, 2, 2), nil, "same place")
    ED:Begin(nil)
    for _ = 1, 3 do ED:Add() end
    ED:Set(1, "note", "one"); ED:Set(2, "note", "two"); ED:Set(3, "note", "three")
    ED.dirty = false
    assert(ED:MoveTo(3, 1))
    eq(ED:Step(1).note, "three", "moved"); eq(ED.sel, 1, "picked where it went"); assert(ED.dirty, "needs saving")
end)

test("the map designer adds and moves steps where you click", function()
    ED:Begin(nil)
    C_Map.GetMapInfo = function(id) return { name = "Zone " .. id, mapType = id == 1415 and 2 or 3 } end
    local ok, i = GS:PlaceAt(1429, 0.25, 0.5)
    assert(ok); eq(i, 1, "first step")
    local s = ED:Step(1)
    eq(s.zoneMapId, 1429, "map"); eq(s.x, 25, "x in percent"); eq(s.y, 50, "y")
    eq(select(1, GS:PlaceAt(1415, 0.5, 0.5)), false, "not on a continent")
    assert(GS:PlaceAt(1429, 0.6, 0.6))
    eq(#ED.work.steps, 2, "added after")
    ED.sel = 1
    assert(GS:PlaceAt(1430, 0.1, 0.2, true))
    eq(#ED.work.steps, 2, "moved, not added"); eq(ED:Step(1).zoneMapId, 1430, "moved map"); eq(ED:Step(1).x, 10, "moved x")
    C_Map.GetMapInfo = nil
end)

test("a test run plays the draft as any side and path, and leaves progress alone", function()
    local g = { id = "t", title = "T", choices = { { group = "g", text = "Where", options = { { id = "n", text = "North" }, { id = "s", text = "South" } } } },
        steps = {
            step("ACCEPT", 1), step("TURNIN", 1),
            step("ACCEPT", 2, 10, 10, { faction = "Horde" }),
            step("TRAVEL", 0, 20, 20, { choice = "s" }),
            step("ACCEPT", 3, 30, 30, { pre = { 1 } }),
            step("TURNIN", 4),
        } }
    local before = AetherGuideCharDB.guideProgress and AetherGuideCharDB.guideProgress.t
    local sim = GS.NewSim(g, { faction = "Alliance", class = "WARRIOR", race = "Human" })
    eq(sim.idx, 1, "starts at 1")
    eq(GS.SimNext(sim), 2, "next")
    eq(GS.SimNext(sim), 5, "Horde step and the South path left out; quest 1 handed in")
    assert(#GS.SimWarnings(sim, 6) > 0, "turning in a quest never taken is flagged")
    eq(GS.SimNext(sim), 6, "on"); eq(GS.SimNext(sim), nil, "the end")
    eq(GS.SimBack(sim), 6, "back")
    eq(GS.SimBack(sim), 5, "back again")
    sim = GS.NewSim(g, { faction = "Horde" })
    sim.picks.g = "s"
    eq(GS.SimLeftOut(sim), 0, "as Horde on the South path every step is in")
    local ids = GS.SimIdentities(g, { faction = "Alliance", class = "WARRIOR", race = "Human" })
    eq(#ids, 2, "you and Horde"); eq(ids[2].who.faction, "Horde", "Horde")
    local left, right = GS.SimLines(GS.NewSim(g, ids[1].who), "You")
    assert(#left > 3 and #right > 1, "lines")
    eq(AetherGuideCharDB.guideProgress and AetherGuideCharDB.guideProgress.t, before, "saved progress untouched")
end)

test("saving a route keeps the version before; restore opens a copy", function()
    AetherGuideDB.guideVersions = nil
    ED:Begin(nil)
    ED:Add(); ED:Set(1, "note", "first")
    local ok, g = ED:Save()
    assert(ok)
    eq(#GS:Versions(g.id), 0, "nothing before the first save")
    ED:Set(1, "note", "second")
    assert(ED:Save())
    eq(#GS:Versions(g.id), 1, "one earlier version")
    assert(ED:Save())
    eq(#GS:Versions(g.id), 1, "unchanged: no new version")
    for i = 1, GS.KEEP + 3 do ED:Set(1, "note", "n" .. i); assert(ED:Save()) end
    eq(#GS:Versions(g.id), GS.KEEP, "capped")
    local old = assert(GS:VersionGuide(g.id, 1))
    assert(old.steps[1].note ~= "n" .. (GS.KEEP + 3), "an older note")
    ED.dirty = false
    assert(GS:Restore(g.id, 1))
    assert(ED.work.id ~= g.id, "a new id"); assert(ED.dirty, "a draft")
    eq(Engine:GetGuide(g.id).steps[1].note, "n" .. (GS.KEEP + 3), "the saved route is unchanged")
    eq(select(1, GS:Restore(g.id, 1)), false, "not over unsaved work")
    GS:ClearVersions(g.id)
    eq(#GS:Versions(g.id), 0, "cleared")
    ED.dirty = false
end)

test("too many routes with versions: the oldest route's go", function()
    AetherGuideDB.guideVersions = nil
    for i = 1, GS.ROUTES + 2 do GS:Snapshot("r" .. i, "text" .. i, "R", 1) end
    local n = 0
    for _ in pairs(AetherGuideDB.guideVersions) do n = n + 1 end
    eq(n, GS.ROUTES, "capped")
    AetherGuideDB.guideVersions = nil
end)

test("step by step compare: same, changed, gone and added", function()
    local a = { id = "a", title = "A", steps = { step("ACCEPT", 1), step("COMPLETE", 1, 20, 20), step("TURNIN", 1), step("ACCEPT", 9) } }
    local b = { id = "b", title = "B", steps = { step("ACCEPT", 1), step("ACCEPT", 5), step("COMPLETE", 1, 40, 40), step("TURNIN", 1, 10, 10, { note = "x" }) } }
    local rows, c = GS.Diff(a, b)
    eq(c.same, 1, "accept 1 the same"); eq(c.changed, 2, "complete moved, turn-in note")
    eq(c.added, 1, "accept 5 added"); eq(c.gone, 1, "accept 9 gone")
    eq(rows[2].kind, "added", "in order")
    local lines = GS.DiffLines(a, b, false)
    assert(lines[2]:find("1 the same", 1, true), lines[2])
    local _, same = GS.Diff(a, a)
    eq(same.same, 4, "a route matches itself")
end)

test("the recorder is off until turned on, records quest events and is capped", function()
    Engine:SetSetting("recordRoutes", false)
    eq(R:Start("Test"), false, "off by default")
    Engine:SetSetting("recordRoutes", true)
    assert(R:Start("Test"))
    fire("QUEST_ACCEPTED", 3, 77)
    eq(R:Count(), 1, "accept recorded")
    eq(R.State().steps[1].questId, 77, "quest id from the second argument")
    eq(R.ObjectiveName("Kobold Vermin slain: 4/10"), "Kobold Vermin slain", "count left out")
    local objs = {}
    local new = R.NewObjectives(77, { { text = "Wolf slain: 5/5", type = "monster", finished = true },
        { text = "Fang: 1/3", type = "item", finished = false } }, objs)
    eq(#new, 1, "only finished"); eq(new[1].objectiveType, "monster", "type"); eq(new[1].objectiveSlot, 1, "slot")
    fire("QUEST_TURNED_IN", 77)
    eq(R:Count(), 2, "turn-in recorded")
    eq(R.WantTravelPoint(nil, { map = 1, x = 1, y = 1 }), true, "first point")
    eq(R.WantTravelPoint({ map = 1 }, { map = 2 }, nil), true, "new zone")
    eq(R.WantTravelPoint({ map = 1 }, { map = 1 }, 100), false, "too close")
    eq(R.WantTravelPoint({ map = 1 }, { map = 1 }, 300), true, "far enough")
    local keep = R.MAX
    R.MAX = 3
    for _ = 1, 4 do R:AddManualMark("m") end
    eq(R:Count(), 3, "capped, oldest dropped")
    R.MAX = keep
    R:Stop()
    eq(R:IsRecording(), false, "stopped")
    ED.work, ED.dirty = nil, false
    assert(R:OpenInEditor(), "opens in the editor")
    eq(#ED.work.steps, 3, "the steps are the draft"); assert(ED.dirty, "not saved yet")
    R:Clear()
    eq(R:Count(), 0, "cleared")
    ED.work, ED.dirty = nil, false
end)

test("paths command adds and clears choices on the draft", function()
    ED:Begin(nil)
    GS:PathsCommand("Where to go: Darkshore, Westfall")
    eq(#ED.work.choices, 1, "added")
    GS:PathsCommand("clear")
    eq(ED.work.choices, nil, "cleared")
end)

H.done()
