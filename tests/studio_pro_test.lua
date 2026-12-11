-- 7.0 phase 09, the route studio's more tools (StudioPro.lua, StudioPublish.lua):
-- quest chains, batch edit, templates, merge, the difference view, route
-- summaries, test scenarios, the reference check, translations and publishing.
-- Run from the repo root: lua5.1 tests/studio_pro_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua", "GuideQuality.lua",
    "EngineeringAudit.lua", "Ascension.lua", "StudioPro.lua", "StudioPublish.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local SP, GS, ED = E.StudioPro, E.GuideStudio, E.RouteEditor
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
print("AetherGuide route studio, more tools")

-- Quest data for the tests: 10 <- 11 <- 12, 20 for the Horde.
E.GuideQuestReference = { [10] = "5|A|", [11] = "6|A|10", [12] = "12|A|11", [20] = "8|H|" }
E.GuidePointReference = { ["10:ACCEPT"] = { 1429, 40, 50, 197, "Marshal McBride", "test" } }
local names = { [10] = "First", [11] = "Second", [12] = "Third", [20] = "Horde one", [30] = "Elsewhere" }
E.QuestTitle = function(_, q) return names[tonumber(q)] end
C_Map.GetMapInfo = function(m) if m == 1429 or m == 1436 then return { name = m == 1429 and "Elwynn Forest" or "Westfall" } end end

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

test("quest chains: a tree from the steps and the quest data, with what needs a look", function()
    local g = route("chains", { step("ACCEPT", 10), step("TURNIN", 10), step("ACCEPT", 11), step("ACCEPT", 12, 20, 20, { pre = { 11 } }),
        step("TURNIN", 11, 30, 30), step("TURNIN", 12) })
    local lines, c = SP.ChainLines(g)
    eq(c.quests, 3, "three quests")
    eq(c.links, 2, "11 needs 10 (data), 12 needs 11 (route and data)")
    eq(c.dataOnly, 1, "one link only in the data")
    eq(c.late, 1, "quest 11 is handed in after 12 starts")
    local text = table.concat(lines, "\n")
    assert(text:find("First (10)", 1, true), text)
    assert(text:find("handed in later", 1, true), "the late link is named")
    eq(SP.Fill(g), 1, "fill sets the data's link")
    eq(g.steps[3].pre[1], 10, "on the quest's pick-up step")
    eq(select(2, SP.ChainLines(g)).dataOnly, 0, "nothing left only in the data")
end)

test("quest chains: link, unlink, no circles, adding a quest and a whole chain", function()
    local g = route("chains2", { step("ACCEPT", 11), step("TURNIN", 11), step("ACCEPT", 12), step("TURNIN", 12) })
    assert(SP.Link(g, 12, 11))
    eq(select(1, SP.Link(g, 11, 12)), false, "a circle is refused")
    eq(select(1, SP.Link(g, 12, 12)), false, "itself")
    eq(select(1, SP.Link(g, 99, 11)), false, "not in the route")
    eq(SP.Unlink(g, 12, 11), 1, "unlinked")
    eq(g.steps[3].pre, nil, "an empty list goes")
    local fresh = route("chains3", { step("TRAVEL", 0) })
    local added = assert(SP.AddChain(fresh, 12))
    eq(#added, 3, "10, 11 and 12")
    eq(fresh.steps[2].questId, 10, "earliest first")
    eq(fresh.steps[2].zoneMapId, 1429, "a place from the quest point data")
    eq(fresh.steps[2].noteTpl, "accept_from", "who gives it, as a built-in note")
    eq(fresh.steps[3].gameWaypoint, true, "no data: the game's quest marker")
    eq(SP.QuestSteps(fresh)[12].pre[11], true, "linked to the quest before")
    eq(select(1, SP.AddQuest(fresh, 20)), nil, "a Horde quest in an Alliance route is refused")
    eq(SP.AddQuest(fresh, 10), 0, "already there")
    assert(E:ValidateRouteData(fresh))
end)

test("batch edit: a preview, routes a change would break are left out, versions kept", function()
    local a = own(route("my_batch_a", { step("ACCEPT", 10, 10, 10, { note = "Talk to the guard" }), step("TURNIN", 10) }))
    local b = own(route("my_batch_b", { step("ACCEPT", 11, 10, 10, { note = "The guard again" }), step("TURNIN", 11) }))
    eq(select(1, SP.BatchAdd("not_mine")), false, "only your routes")
    assert(SP.BatchAdd(a.id)); assert(SP.BatchAdd(b.id)); assert(SP.BatchAdd(a.id))
    eq(#SP.Batch(), 2, "no doubles")
    eq(select(1, SP.ParseChange("levels 20-10")), nil, "bad levels")
    eq(SP.ParseChange("side horde").value, "Horde")
    local rows = SP.BatchPlan(SP.Batch(), SP.ParseChange("replace guard => captain"))
    eq(rows[1].ok and rows[2].ok, true, "both can change")
    eq(E:GetGuide(a.id).steps[1].note, "Talk to the guard", "a preview changes nothing")
    eq(SP.BatchApply(rows), 2, "both saved")
    eq(E:GetGuide(a.id).steps[1].note, "Talk to the captain", "changed")
    eq(#GS:Versions(a.id), 1, "the version before is kept")
    local bad = SP.BatchPlan(SP.Batch(), SP.ParseChange("next my_batch_a"))
    eq(bad[1].ok, false, "a route can't lead to itself")
    local nx = SP.BatchPlan(SP.Batch(), SP.ParseChange("next nowhere"))
    eq(nx[1].ok, false, "no such route")
    local cat = SP.BatchPlan(SP.Batch(), SP.ParseChange("category My Routes"))
    eq(cat[1].why ~= nil and cat[1].count, 0, "nothing to change")
end)

test("templates: built-in shapes at your spot, your own saved and opened as new routes", function()
    local g = assert(SP.FromTemplate("paths", { faction = "Alliance", level = 12 }, 1429, 40, 50))
    eq(#g.choices, 1, "a choice"); eq(g.steps[2].choice, "first")
    eq(g.minLevel, 12); eq(g.steps[1].x, 40, "at your spot")
    assert(E:ValidateRouteData(g))
    local cls = assert(SP.FromTemplate("class", { class = "MAGE" }, 1429, 1, 1))
    eq(cls.steps[1].class, "MAGE", "for your class")
    assert(SP.SaveTemplate("Mine", g))
    local again = assert(SP.FromTemplate("Mine", {}))
    assert(again.id ~= g.id, "a new id")
    eq(#again.steps, #g.steps)
    eq(select(1, SP.FromTemplate("nope", {})), nil, "no such template")
    for i = 1, SP.MAX_TEMPLATES + 3 do SP.SaveTemplate("t" .. i, g) end
    local n = 0
    for _ in pairs(SP.UserTemplates()) do n = n + 1 end
    eq(n, SP.MAX_TEMPLATES, "capped")
end)

test("merge: steps both have come once, differences are conflicts, sides must fit", function()
    local a = route("ma", { step("ACCEPT", 10), step("COMPLETE", 10, 20, 20), step("TURNIN", 10) })
    local b = route("mb", { step("ACCEPT", 10), step("COMPLETE", 10, 60, 60), step("ACCEPT", 11), step("TURNIN", 10), step("TURNIN", 11) })
    local m = assert(SP.Merge(a, b, "my_merge"))
    eq(#m.guide.steps, 5, "3 shared, 2 only in the second")
    eq(m.conflicts[1].kind, "differs", "the objective is somewhere else")
    eq(m.guide.steps[2].x, 20, "the first route's until settled")
    assert(SP.Settle(m, 1, true))
    eq(m.guide.steps[2].x, 60, "the second route's")
    assert(E:ValidateRouteData(m.guide))
    local h = route("mh", { step("ACCEPT", 20) }, { faction = "Horde" })
    eq(select(1, SP.Merge(a, h)), nil, "Alliance and Horde don't merge")
    local far = route("mf", { step("ACCEPT", 30) }, { minLevel = 40, maxLevel = 45 })
    assert(#assert(SP.Merge(a, far)).notes > 0, "levels far apart are noted")
    local twice = assert(SP.Merge(route("t1", { step("ACCEPT", 10), step("ACCEPT", 11) }), route("t2", { step("ACCEPT", 11), step("ACCEPT", 10) })))
    local found = false
    for _, c in ipairs(twice.conflicts) do if c.kind == "twice" then found = true end end
    assert(found, "a step in another order comes twice and is named")
end)

test("difference view: side by side, sorted into steps, places, requirements and instructions", function()
    local a = route("da", { step("ACCEPT", 10, 10, 10, { note = "old" }), step("TURNIN", 10), step("TRAVEL", 0, 80, 80) })
    local b = route("db", { step("ACCEPT", 10, 10, 10, { note = "new", class = "MAGE" }), step("TURNIN", 10, 15, 15), step("HEARTH", 0, 50, 50) }, { title = "db2" })
    local cols, counts = SP.DiffColumns(a, b)
    eq(#cols[1], #cols[2], "columns line up")
    eq(counts.instructions, 1, "the note"); eq(counts.requirements, 1, "who it's for")
    eq(counts.places, 1, "the hand-in moved"); eq(counts.steps, 2, "one gone, one added")
    local text = table.concat(cols[2], "\n")
    assert(text:find("new", 1, true) and text:find("title: db2", 1, true), text)
    local only = SP.DiffColumns(a, b, "places")
    assert(not table.concat(only[2], "\n"):find("note:", 1, true), "only places shown")
    local same = SP.DiffColumns(a, a)
    assert(table.concat(same[1], "\n"):find("The steps are the same", 1, true))
end)

test("route summary: written from the route itself", function()
    local g = route("doc", { step("ACCEPT", 10), step("COMPLETE", 11, 20, 20, { pre = { 30 } }), step("TURNIN", 10), step("FLY", 0, 30, 30, { zoneMapId = 1436 }) })
    local text = table.concat(SP.Document(g), "\n")
    assert(text:find("Elwynn Forest (3 steps), Westfall (1 steps)", 1, true), text)
    assert(text:find("Quests (2): First, Second", 1, true), text)
    assert(text:find("Elsewhere", 1, true), "a quest done before the route")
    assert(text:find("1 flights", 1, true), text)
end)

test("scenarios: parsed, played through, quests too high or done or needing others", function()
    local sc = assert(SP.ParseScenario("Low mage: alliance, mage, human, level 5, done 10, path second"))
    eq(sc.class, "MAGE"); eq(sc.level, 5); eq(sc.done[1], 10); eq(sc.paths[1], "second")
    eq(select(1, SP.ParseScenario("x: banana")), nil, "unknown word")
    eq(select(1, SP.ParseScenario("no name")), nil, "needs a name")
    local g = route("sc", { step("ACCEPT", 10), step("TURNIN", 10), step("ACCEPT", 12), step("TURNIN", 12),
        step("ACCEPT", 20, 10, 10, { faction = "Horde" }) })
    local r = SP.RunScenario(g, sc)
    eq(r.played, 4, "the Horde step is left out"); eq(r.leftOut, 1)
    local all = {}
    for _, w in ipairs(r.warnings) do all[#all + 1] = w.step .. ":" .. w.text end
    local text = table.concat(all, "\n")
    assert(text:find("1:This player has done this quest already", 1, true), text)
    assert(text:find("3:Quest level 12; this player is level 5", 1, true), text)
    assert(text:find("Second", 1, true), "quest 12 needs 11 first")
    SP.AddScenario(sc)
    eq(SP.FindScenario("1"), sc); eq(SP.FindScenario("low mage"), sc)
    -- The interactive test run starts as the scenario.
    local sim = GS.NewSim(g, {})
    SP.ApplyScenario(sim, sc)
    eq(sim.done[10], true, "done quests count")
    assert(#GS.SimWarnings(sim, 1) > 0, "the test run says it too")
end)

test("reference check: missing quests, maps, paths and next routes; unknown items unconfirmed", function()
    local g = route("refs", { step("ACCEPT", 10), step("ACCEPT", 777), step("TRAVEL", 0, 10, 10, { zoneMapId = 9999 }),
        step("TRAVEL", 0, 10, 10, { choice = "nowhere" }), step("ACCEPT", 11, 10, 10, { itemId = 4242 }) }, { nextGuideId = "gone_route" })
    local res = SP.Inspect(g)
    local kinds = {}
    for _, m in ipairs(res.missing) do kinds[m.kind] = (kinds[m.kind] or 0) + 1 end
    eq(kinds.quest, 1, "quest 777"); eq(kinds.map, 1, "map 9999"); eq(kinds.route, 2, "path and next route")
    local un = {}
    for _, m in ipairs(res.unconfirmed) do un[m.kind] = true end
    eq(un.item, true, "an item the game hasn't sent"); eq(un.npc, true, "the NPC data isn't loaded")
    E.ReferenceWorld = { npcs = { [197] = { name = "Marshal McBride" } } }
    eq(#SP.Inspect(route("r2", { step("ACCEPT", 10) })).unconfirmed, 0, "the NPC is in the data")
    E.ReferenceWorld = { npcs = {} }
    eq(SP.Inspect(route("r3", { step("ACCEPT", 10) })).missing[1].kind, "npc", "an NPC not in the data")
    E.ReferenceWorld = nil
    -- /ag datacheck guides lists them.
    local out = E.EngineeringAudit:DataChecks("guides")
    eq(out[#out][1], "guides")
end)

test("translations: done, missing, out of date and built-in notes", function()
    local g = route("tr", { step("ACCEPT", 10, 10, 10, { note = "Accept First." }), step("TRAVEL", 0, 10, 10, { note = "Run to the hill." }),
        step("TRAVEL", 0, 10, 10, { note = "Wait here." }), step("TURNIN", 10, 10, 10, { noteTpl = "turnin" }) })
    local c = SP.TranslationCounts(g, "deDE")
    eq(c.total, 4); eq(c.missing, 2); eq(c.template, 1); eq(c.auto, 1)
    assert(SP.SetTranslation(g, 2, "deDE", "Lauf zum Hügel."))
    eq(SP.TranslationCounts(g, "deDE").done, 1)
    g.steps[2].note = "Run to the big hill."
    eq(SP.TranslationCounts(g, "deDE").old, 1, "the English changed since")
    eq(SP.UseTemplates(g), 1, "the accept note")
    eq(g.steps[1].noteTpl, "accept")
    assert(SP.TranslationSheet(g, "deDE"):find("2\tRun to the big hill.\tLauf zum Hügel.", 1, true))
    eq(SP.LocaleCode("dede"), "deDE"); eq(SP.LocaleCode("enus"), nil)
    eq(select(1, SP.SetTranslation(g, 4, "deDE", "x")), false, "no note to translate")
    assert(E:ValidateRouteData(g), "translations still read back")
end)

test("publishing: checked, revisions count on, provenance kept, nothing sent", function()
    local sent = 0
    C_ChatInfo.SendAddonMessage = function() sent = sent + 1 end
    SP.Store().author = "Tester"
    local g = own(route("my_pub", { step("ACCEPT", 10), step("TURNIN", 10) }))
    local r = assert(SP.Publish(g, 1000))
    eq(r.meta.revision, 1); eq(r.meta.author, "Tester"); eq(r.meta.origin, "made")
    local back = assert(E:ParseGuideString(r.text))
    eq(back.publish.revision, 1, "the text carries its revision")
    eq(SP.Verify(back, r.text).matches, true, "the content check matches")
    assert(SP.SaveOwn(r.guide))
    local again = assert(SP.Publish(E:GetGuide("my_pub"), 2000))
    eq(again.unchanged, true, "no change: same revision"); eq(again.meta.revision, 1)
    local changed = E:CopyRouteData(E:GetGuide("my_pub"))
    changed.steps[1].note = "new note"
    own(changed)
    local r2 = assert(SP.Publish(E:GetGuide("my_pub"), 3000))
    eq(r2.meta.revision, 2, "a change: the next revision")
    assert(r2.meta.changes:find("1 steps changed", 1, true), r2.meta.changes)
    eq(#r2.meta.history, 2, "both revisions listed")
    -- Someone else's published route: based on theirs.
    local theirs = assert(E:ParseGuideString(r2.text))
    theirs.id = "their_pub"
    SP.Store().author = "Other"
    local r3 = assert(SP.Publish(theirs, 4000))
    eq(r3.meta.basedOn.author, "Tester", "where it came from")
    eq(r3.meta.revision, 3)
    -- Tampered text fails the content check.
    local t = assert(E:ParseGuideString(r2.text))
    t.steps[1].note = "sneaky"
    eq(SP.Verify(t).matches, false, "changed after publishing")
    -- Broken routes aren't published.
    local loop = route("my_loop", { step("ACCEPT", 10, 10, 10, { pre = { 11 } }), step("TURNIN", 10), step("ACCEPT", 11, 10, 10, { pre = { 10 } }), step("TURNIN", 11) })
    loop.steps[1].pre = { 10 }
    local none, why = SP.Publish(loop)
    eq(none, nil, "blocked"); assert(#why > 0)
    eq(sent, 0, "nothing was sent anywhere")
end)

test("knowledge: routes are found and inspected", function()
    own(route("my_findme", { step("ACCEPT", 10) }, { title = "Goldshire loop" }))
    local r = E:KnowledgeSearch("goldshire")
    eq(r[1].kind, "guide"); eq(r[1].id, "my_findme")
    assert(E:KnowledgeInspect("guide", "my_findme")[1]:find("Goldshire loop", 1, true))
end)

test("the /ag studio command runs each tool without errors", function()
    for _, cmd in ipairs({ "", "chain", "batch", "template", "template use zone", "merge", "diff", "doc my_findme",
        "scenario", "scenario run all my_findme", "refs my_findme", "translate", "translate dede", "publish my_findme",
        "author none", "batch preview side both" }) do
        local ok, err = pcall(SP.Command, SP, cmd)
        assert(ok, cmd .. ": " .. tostring(err))
    end
    assert(E.slashCommands.studio, "registered")
    SP:Command("clear")
    eq(AetherGuideDB.studioPro, nil, "the studio's saved data is cleared")
    assert(E:GetGuide("my_findme"), "routes are kept")
end)

H.done()
