-- 8.0 phase 13, the route studio for authors (StudioChecks.lua, StudioWorkshop.lua):
-- shared checks and the score, your rules, what changed, fixes, search and
-- replace, impact, before and after, route order, reference conflicts and
-- the author dashboard.
-- Run from the repo root: lua5.1 tests/studio_enterprise_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua", "GuideQuality.lua", "GuideOptimization.lua",
    "EngineeringAudit.lua", "Ascension.lua", "StudioPro.lua", "StudioPublish.lua", "DataLayer.lua", "StudioChecks.lua", "StudioWorkshop.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local SP, GS, ED, SC, SW = E.StudioPro, E.GuideStudio, E.RouteEditor, E.StudioChecks, E.StudioWorkshop
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
print("AetherGuide route studio for authors")

E.GuideQuestReference = { [10] = "5|A|", [11] = "6|A|10", [12] = "12|A|11", [20] = "8|H|", [30] = "40|A|", [40] = "7|A|" }
E.GuidePointReference = { ["10:ACCEPT"] = { 1429, 40, 50, 197, "Marshal McBride", "test" } }
local names = { [10] = "First", [11] = "Second", [12] = "Third", [20] = "Horde one", [30] = "Far one", [40] = "Fourth" }
E.QuestTitle = function(_, q) return names[tonumber(q)] end
C_Map.GetMapInfo = function(m) if m == 1429 or m == 1436 then return { name = m == 1429 and "Elwynn Forest" or "Westfall" } end end
E.GuideMapDimensions = { [1429] = { 1000, 1000 } }

local said = {}
local realSay = SP.Say
SP.Say = function(t) said[#said + 1] = t end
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
local function find(list, check, idx)
    for _, f in ipairs(list) do if f.check == check and (idx == nil or f.idx == idx) then return f end end
end

test("the studio's checks are shared checks with an area each", function()
    local ids = {}
    for _, c in ipairs(E:GuideChecks()) do ids[c.id] = true end
    for _, id in ipairs({ "studio.route", "studio.refs", "studio.clarity", "studio.data", "studio.place", "studio.length", "studio.conflicts", "studio.rules" }) do
        assert(ids[id], id)
        assert(SC.CheckInfo(id).area, id .. " has an area")
    end
end)

test("checks find route order, quest data, clarity and place problems, with fixes where the data says", function()
    local g = route("checks", {
        step("ACCEPT", 10, 10, 10),                         -- 1: the quest point data says 40, 50
        step("ACCEPT", 11, 12, 12, { pre = { 99 } }),     -- 2: waits for a quest nothing knows
        step("TURNIN", 10, 12, 12),
        step("ACCEPT", 20, 12, 12),                       -- 4: a Horde quest in an Alliance route
        step("ACCEPT", 30, 12, 12),                       -- 5: level 40 in a 5-10 route
        step("TURNIN", 0, 12, 12),                        -- 6: a quest step without a quest
        { action = "TRAVEL", questId = 0, zoneMapId = 0 },  -- 7: no place, no note
    })
    local f = E:CheckGuide(g, { fast = true })
    local place = find(f, "studio.place", 1)
    assert(place and place.fix and place.fix.x == 40 and place.fix.y == 50, "the quest point data's spot")
    assert(place.evidence, "says where it comes from")
    local pre = find(f, "studio.route", 2)
    assert(pre and pre.fix and pre.fix.pre == false, "the unknown quest comes off the step")
    eq(find(f, "studio.data", 4).severity, 3, "other side")
    eq(find(f, "studio.data", 5).severity, 2, "level above the route")
    eq(find(f, "studio.clarity", 6).severity, 3, "no quest ID")
    assert(find(f, "studio.clarity", 7), "no place")
    -- A route for both sides gets a fix that makes the step one side's.
    local both = route("both", { step("ACCEPT", 20, 12, 12), step("TURNIN", 20, 12, 12) }, { faction = "Both" })
    local bf = find(E:CheckGuide(both, { fast = true }), "studio.data", 1)
    eq(bf.fix.faction, "Horde")
end)

test("the score: overall, per area and per check; a clean route scores 100", function()
    local clean = route("clean", { step("ACCEPT", 10, 40, 50, { note = "Talk" }), step("TURNIN", 10, 41, 50, { note = "Hand in" }) })
    local res = E:GuideScoreBreakdown(clean, { fast = true })
    eq(res.score, 100)
    eq(#res.areas, #SC.AREAS)
    local bad = route("bad", { step("ACCEPT", 20, 12, 12), step("TURNIN", 0, 12, 12) })
    local r2 = E:GuideScoreBreakdown(bad, { fast = true })
    assert(r2.score < 100, "problems cost points")
    local deps
    for _, a in ipairs(r2.areas) do if a.id == "dependencies" then deps = a end end
    assert(deps.count > 0 and deps.score < 100, "quest order area")
    local lines = table.concat(SC.ScoreLines(bad, r2), "\n")
    assert(lines:find("Score: ", 1, true), lines)
end)

test("rules: add, refuse duplicates, cap, checks use them and studio routes get them", function()
    AetherGuideDB.studioPro = nil
    eq(select(1, SC.ParseRule("nonsense")), nil)
    local r = assert(SC.ParseRule("vendor 3"))
    assert(SC.AddRule(r))
    eq(select(1, SC.AddRule({ kind = "vendor", value = 3 })), false, "already there")
    assert(SC.AddRule(assert(SC.ParseRule("elite 20"))))
    assert(SC.AddRule(assert(SC.ParseRule("word click"))))
    local g = route("rules", { step("ACCEPT", 10, 40, 50), step("TURNIN", 10, 40, 50, { note = "click the box" }),
        step("ACCEPT", 40, 40, 50, { elite = true }), step("FLY", 0, 40, 50) })
    local f = E:CheckGuide(g, { fast = true })
    local n = 0
    for _, x in ipairs(f) do if x.check == "studio.rules" then n = n + 1 end end
    eq(n, 3, "vendor, elite, word")
    local changes = SC.Apply(g)
    eq(#changes, 2, "a vendor note and an elite warning")
    assert(g.steps[4].note:find("Sell, repair", 1, true))
    eq(g.steps[3].warn, "Elite: bring a group.")
    eq(#SC.Apply(g), 0, "applied once only")
    SC.Rules()[1].off = true
    eq(#SC.RuleFindings({ kind = "vendor", value = 3 }, route("x", { step("FLY", 0) })), 1)
    for i = #SC.Rules() + 1, SC.MAX_RULES do SC.Rules()[i] = { kind = "notes" } end
    eq(select(1, SC.AddRule({ kind = "walk", value = 5 })), false, "capped")
    AetherGuideDB.studioPro = nil
    -- A template gets the rules.
    assert(SC.AddRule({ kind = "notes" }))
    E.ApplyGuideRules(E, route("y", { step("FLY", 0) }))
    AetherGuideDB.studioPro = nil
end)

test("what changed: moves, quest order, places, reworded and rewritten notes", function()
    eq(SW.NoteChange("Talk to the guard.", "talk to the guard"), nil, "punctuation only")
    eq(SW.NoteChange("Talk to the guard at the gate", "Talk to the guard by the gate"), "reworded")
    eq(SW.NoteChange("Talk to the guard", "Kill ten wolves"), "rewritten")
    local a = route("v1", { step("ACCEPT", 10, 10, 10, { note = "Talk to the guard at the gate" }), step("ACCEPT", 11, 20, 20),
        step("ACCEPT", 40, 30, 30), step("TURNIN", 10, 10, 10), step("TURNIN", 11, 20, 20, { note = "Hand it in" }) })
    local b = route("v2", { step("ACCEPT", 11, 20, 20), step("ACCEPT", 10, 10, 10, { note = "Talk to the guard by the gate" }),
        step("ACCEPT", 40, 60, 30), step("TURNIN", 10, 10, 10), step("TURNIN", 11, 20, 20, { note = "Kill ten wolves first" }), step("ACCEPT", 12, 5, 5) })
    local items, c = SW.Meaning(a, b)
    eq(c.moved, 1, "one step moved")
    eq((c.questEarlier or 0) + (c.questLater or 0), 1, "one quest taken in another order")
    eq(c.place, 1, "quest 40's place moved")
    eq(c.reworded, 1); eq(c.rewritten, 1)
    eq(c.questNew, 1, "quest 12 is new")
    local text = table.concat((SW.MeaningLines(a, b)), "\n")
    assert(text:find("moved 300 yards", 1, true), text)
    eq(#SW.Meaning(a, a), 0, "nothing changed")
end)

test("fixes: proposed with evidence, applied one at a time to the draft, skipped, never silently", function()
    local g = own(route("my_fix", { step("ACCEPT", 10, 10, 10), step("ACCEPT", 11, 12, 12, { pre = { 99 } }), step("TURNIN", 10, 12, 12), step("TURNIN", 11, 12, 12) }))
    ED.work, ED.dirty, ED.originalId = nil, false, nil
    local list = SW:FixesCommand("my_fix")
    eq(#list, 2, "the place and the unknown prerequisite")
    eq(E:GetGuide("my_fix").steps[1].x, 10, "nothing changed by listing")
    SW:FixesCommand("skip 2")
    eq(#SW.fixes.list, 1, "skipped")
    SW:FixesCommand("apply 1")
    assert(ED.work and ED.originalId == "my_fix", "opened in the editor")
    eq(ED.work.steps[1].x, 40, "the draft changed")
    eq(E:GetGuide("my_fix").steps[1].x, 10, "the saved route didn't")
    eq(ED.dirty, true)
    assert(ED:Undo(), "the editor's undo takes it back")
    eq(ED.work.steps[1].x, 10)
    SW:FixesCommand("apply 9")
    assert(lastSaid():find("no fix with that number", 1, true))
    -- A new draft that was never saved: fixes go into it, not into a route with a like name.
    ED.work, ED.dirty, ED.originalId = route("my_fi", { step("ACCEPT", 10, 10, 10), step("TURNIN", 10, 40, 50) }), true, nil
    local dl = SW:FixesCommand("")
    eq(#dl, 1)
    SW:FixesCommand("apply 1")
    eq(ED.work.id, "my_fi"); eq(ED.work.steps[1].x, 40)
    eq(E:GetGuide("my_fix").steps[1].x, 10, "my_fix untouched")
    -- A fix that would add a problem is refused.
    local bad = route("bad_fix", { step("ACCEPT", 10), step("TURNIN", 10) })
    eq(select(1, SW.ApplyFix(bad, { idx = 2, fix = { pre = { 10 } } })), false, "waits for its own quest")
    ED.work, ED.dirty, ED.originalId = nil, false, nil
end)

test("search and replace: preview, checked, applied across your routes, undo", function()
    own(route("my_r1", { step("ACCEPT", 10, 40, 50, { note = "Talk to Bob" }), step("TURNIN", 10, 40, 50, { note = "Bob again" }) }))
    own(route("my_r2", { step("ACCEPT", 11, 40, 50, { note = "Nothing here" }), step("TURNIN", 11, 40, 50) }))
    local rows = SW:ReplaceCommand("Bob => Rob")
    local okRows = 0
    for _, r in ipairs(rows) do if r.ok then okRows = okRows + 1 end end
    assert(okRows >= 1)
    eq(E:GetGuide("my_r1").steps[1].note, "Talk to Bob", "a preview changes nothing")
    SW:ReplaceCommand("apply Bob => Rob")
    eq(E:GetGuide("my_r1").steps[1].note, "Talk to Rob")
    eq(E:GetGuide("my_r1").steps[2].note, "Rob again")
    eq(E:GetGuide("my_r2").steps[1].note, "Nothing here")
    SW:ReplaceCommand("undo")
    eq(E:GetGuide("my_r1").steps[1].note, "Talk to Bob", "undone")
    SW:ReplaceCommand("undo")
    assert(lastSaid():find("no replace to take back", 1, true))
    -- Quest replace: only to a quest the data knows.
    local qrows = SW.ReplacePlan("quest 11 => 777")
    for _, r in ipairs(qrows) do if r.id == "my_r2" then eq(r.ok, false, "777 is unknown") end end
    SW:ReplaceCommand("apply quest 11 => 40")
    eq(E:GetGuide("my_r2").steps[1].questId, 40)
    -- An undo after another change leaves that route alone.
    local n = #SP.Store().undo.routes
    SP.Store().undo.routes[1].after = "changed"
    local done, left = SW.ReplaceUndo()
    eq(done, n - 1); eq(left, 1)
end)

test("impact: what waits for a quest, what breaks without it, other routes", function()
    -- Quest 50 is in no data: without its steps, step 3 waits for nothing anyone knows.
    local g = own(route("my_imp", { step("ACCEPT", 50), step("TURNIN", 50), step("ACCEPT", 11, 10, 10, { pre = { 50 } }), step("TURNIN", 11) }))
    own(route("my_imp2", { step("ACCEPT", 50), step("TURNIN", 50) }, { nextGuideId = "my_imp" }))
    local res = SW.Impact(g, { quest = 50 })
    eq(#res.steps, 2); eq(res.waiting[1], 3)
    assert(#res.breaks >= 1, "step 3 waits for a quest that's gone")
    local found = false
    for _, r in ipairs(res.routes) do if r.id == "my_imp2" then found = true end end
    assert(found, "the other route")
    eq(res.leadsHere[1], "my_imp2")
    local r2 = SW.Impact(g, { step = 4 })
    eq(#r2.breaks, 0, "nothing waits for the last hand-in")
    eq(select(1, SW.Impact(g, { step = 99 })), nil)
    -- The data layer's list is used when there is one.
    E.GuidesUsing = function(_, kind, id) return { "my_imp2" } end
    local r3 = SW.Impact(g, { quest = 50 })
    eq(r3.fromData, true); eq(r3.routes[1].id, "my_imp2")
    E.GuidesUsing = function() error("boom") end
    assert(SW.Impact(g, { quest = 50 }), "a failing list falls back to the scan")
    E.GuidesUsing = nil
end)

test("before and after: steps reached, quests handed in and walking, worse when someone loses", function()
    local a = route("reg_a", { step("ACCEPT", 10, 10, 10), step("TURNIN", 10, 20, 10), step("ACCEPT", 11, 30, 10), step("TURNIN", 11, 40, 10) })
    local b = route("reg_b", { step("ACCEPT", 10, 10, 10), step("TURNIN", 10, 20, 10), step("ACCEPT", 11, 30, 10, { pre = { 12 } }), step("TURNIN", 11, 40, 10),
        step("ACCEPT", 12, 40, 10), step("TURNIN", 12, 40, 10) })
    local p = SW.Play(a, {})
    eq(p.reached, 4); eq(p.quests, 2)
    eq(math.floor(p.length + 0.5), 300, "three legs of 100 yards"); eq(p.yards, true)
    local res = SW.Regress(a, b)
    assert(#res.players >= 1)
    eq(res.worse, true, "quest 11 now waits for a later quest")
    local text = table.concat(SW.RegressLines(a, b, res), "\n")
    assert(text:find("worse", 1, true), text)
    eq(SW.Regress(a, a).worse, false)
end)

test("route order: shorter hub orders, checked, accepted into the draft or rejected", function()
    local g = own(route("my_hub", { step("TRAVEL", 0, 10, 10, { note = "Go" }), step("ACCEPT", 10, 90, 10), step("ACCEPT", 11, 15, 10), step("ACCEPT", 40, 50, 10),
        step("TRAVEL", 0, 95, 10, { note = "On" }), step("TURNIN", 10, 95, 12), step("TURNIN", 11, 95, 12), step("TURNIN", 40, 95, 12) }))
    local plans = SW.OrderPlans(g)
    eq(#plans, 1)
    eq(plans[1].ok, true)
    eq(table.concat(plans[1].order, ","), "3,4,2", "near, middle, far")
    ED.work, ED.dirty, ED.originalId = nil, false, nil
    SW:OptimizeCommand("my_hub")
    SW:OptimizeCommand("accept 1")
    eq(ED.work.steps[2].questId, 11, "reordered in the draft")
    eq(E:GetGuide("my_hub").steps[2].questId, 10, "not saved")
    SW:OptimizeCommand("accept 1")
    assert(lastSaid():find("decided", 1, true))
    -- A plan whose steps changed is refused.
    local p = SW.OrderPlans(g)[1]
    local copy = E:CopyRouteData(g)
    copy.steps[3].note = "changed"
    eq(select(1, SW.AcceptOrder(copy, p)), false)
    ED.work, ED.dirty, ED.originalId = nil, false, nil
end)

test("reference conflicts: none without sources, listed with what each source says", function()
    local g = route("conf", { step("ACCEPT", 10), step("TURNIN", 10) })
    local list, any = SW.Conflicts({ g })
    eq(#list, 0)
    E:RegisterEntitySource("test_pack", { kinds = { quest = true }, trust = 0.9, get = function(kind, id) if id == 10 then return { name = "First", map = 1429, x = 40, y = 50 } end end })
    E:RegisterEntitySource("test_seen", { kinds = { quest = true }, trust = 0.5, get = function(kind, id) if id == 10 then return { x = 60, y = 50 } end end })
    E:ForgetEntities()
    list, any = SW.Conflicts({ g })
    eq(any, true); eq(#list, 1)
    eq(list[1].fields[1].field, "x")
    eq(list[1].fields[1].values[1].source, "test_pack", "the most trusted first")
    local text = table.concat(SW.ConflictLines(list, any), "\n")
    assert(text:find("test_seen says 60", 1, true), text)
    assert(find(E:CheckGuide(g, { fast = true }), "studio.conflicts", 1), "a check finds it too")
end)

test("author dashboard: each route's score, findings, conflicts and readiness", function()
    local rows, sum = SW.Board()
    assert(#rows >= 3)
    eq(sum.routes, #rows)
    for _, r in ipairs(rows) do assert(r.score and r.errors and r.ready ~= nil, r.id) end
    local text = table.concat(SW.BoardLines(rows, sum), "\n")
    assert(text:find("ready to publish", 1, true), text)
    local light = SW.Board(true)
    for _, r in ipairs(light) do eq(r.ready, r.errors == 0, "light: from the quick checks") end
    local items = SP.Items()
    local found = false
    for _, it in ipairs(items) do if it.text:find("Your routes", 1, true) then found = true end end
    assert(found, "a line on the home page")
end)

test("/ag studio knows the new words and still the old ones", function()
    said = {}
    SP:Command("rules")
    assert(lastSaid():find("rules add", 1, true))
    SP:Command("score clean_missing_route")
    assert(lastSaid():find("isn't loaded", 1, true))
    local help = table.concat(SP.HELP, "\n")
    assert(help:find("/ag studio board", 1, true))
end)

SP.Say = realSay
H.done()
