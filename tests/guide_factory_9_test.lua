-- 9.0 work order 05, Guide Factory refinement (GuideGenerator.lua,
-- GuideGeneratorMore.lua): prerequisite ordering (9016), profession drafts
-- that are feasible or say what they rest on (9017), reputation and
-- collection drafts (9018), dungeon walkthrough drafts (9019) and the
-- semantic check before a draft is approved or published (9020).
-- Run from the repo root: lua5.1 tests/guide_factory_9_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua", "GuideQuality.lua",
    "EngineeringAudit.lua", "Ascension.lua", "StudioPro.lua", "StudioPublish.lua", "StepDanger.lua", "QuestXP.lua",
    "ZoneRoute.lua", "DataLayer.lua", "GuideGenerator.lua", "GuideGeneratorMore.lua", "GuideRepair.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local GEN, SP = E.GuideGen, E.StudioPro
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
print("AetherGuide 9.0 guide factory")

E.GuideQuestReference = {}
E.questLevels = {}
E.QuestTitle = function(_, q) return "Q" .. tostring(q) end
local done = {}
E.IsQuestDone = function(_, q) return done[tonumber(q)] == true end

local function st(action, q, map, x, y, extra)
    local s = { action = action, questId = q, zoneMapId = map or 1429, x = x or 10, y = y or 10 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
-- A quest's three steps; pre/excl/preNeed/faction go on the pickup.
local function quest(q, x, extra, map)
    return { st("ACCEPT", q, map, x, x, extra), st("COMPLETE", q, map, x + 1, x + 1), st("TURNIN", q, map, x, x) }
end
local function entry(q, extra, x)
    local a = quest(q, x or 20, extra)
    local g = { id = "g" .. q }
    return { q = q, accept = { step = a[1], guide = g }, complete = { { step = a[2], guide = g } }, turnin = { step = a[3], guide = g } }
end
local function pool(list)
    local p = {}
    for _, e in ipairs(list) do p[e.q] = e end
    return p
end
local function Me(extra)
    local who = { level = 10, side = "Alliance", done = function(q) return done[q] == true end,
        onQuest = function() return false end, complete = function() return false end, start = { map = 1429, x = 20, y = 20 } }
    for k, v in pairs(extra or {}) do who[k] = v end
    return who
end
local function index(steps, action, q)
    for i, s in ipairs(steps) do if s.action == action and s.questId == q then return i end end
end
local function has(list, code)
    for _, f in ipairs(list or {}) do if f.code == code then return f end end
end

---------------------------------------------------------------------------
-- 9016 prerequisite ordering
---------------------------------------------------------------------------
test("9016 a long chain listed backwards still comes along whole", function()
    -- 101 needs 102, 102 needs 103 ... 112 needs nothing: twelve rounds.
    local list = {}
    for q = 101, 112 do list[#list + 1] = entry(q, q < 112 and { pre = { q + 1 } } or nil) end
    local kept, blocked = GEN.KeepReachable(list, function() return false end)
    eq(blocked, 0, "every quest of the chain is reachable")
    eq(#kept, 12)
end)

test("9016 a loop in the prerequisites is left out and named, not ordered anyway", function()
    done = {}
    local p = pool({ entry(60, { pre = { 61 } }), entry(61, { pre = { 60 } }), entry(62, nil, 40) })
    local g = assert(GEN:FromQuests({ 60, 62 }, Me(), p))
    eq(index(g.steps, "ACCEPT", 60), nil, "60 is in a loop")
    eq(index(g.steps, "ACCEPT", 61), nil, "61 is in a loop")
    assert(index(g.steps, "ACCEPT", 62), "the other quest stays")
    local _, looped = GEN.Acyclic({ p[60], p[61], p[62] })
    eq(#looped, 2)
    assert(g.generated.note:find("60"), g.generated.note)
    eq(#GEN.Semantic(g) == 0 or not has(GEN.Semantic(g), "prereqOrder"), true, "what's left is in order")
end)

test("9016 a quest whose prerequisite no pack places is left out, with the reason kept", function()
    done = {}
    local p = pool({ entry(70, { pre = { 71 } }), entry(72, nil, 40) })
    local g = assert(GEN:FromQuests({ 70, 72 }, Me(), p))
    eq(index(g.steps, "ACCEPT", 70), nil, "70 can't be taken without 71")
    assert(index(g.steps, "ACCEPT", 72))
    assert(has(g.generated.issues, "prereqMissing"), "the missing quest is kept as evidence")
    assert(has(g.generated.issues, "prereqUnmet"), "the left-out quest too")
    -- Done already: then it's fine.
    done = { [71] = true }
    local g2 = assert(GEN:FromQuests({ 70 }, Me(), p))
    assert(index(g2.steps, "ACCEPT", 70), "the prerequisite is done")
    done = {}
end)

test("9016 a branch (one of two) brings one option, never two that shut each other out", function()
    done = {}
    local p = pool({ entry(80, { pre = { 81, 82 }, preNeed = 1 }, 20), entry(81, { excl = { 82 } }, 30), entry(82, { excl = { 81 } }, 40) })
    local g = assert(GEN:FromQuests({ 80 }, Me(), p))
    local a, b = index(g.steps, "ACCEPT", 81), index(g.steps, "ACCEPT", 82)
    assert((a ~= nil) ~= (b ~= nil), "exactly one branch")
    assert(index(g.steps, "TURNIN", a and 81 or 82) < index(g.steps, "ACCEPT", 80), "the branch before the quest")
end)

test("9016 faction: a step for the other side isn't a source, and what needs it is left out", function()
    done = {}
    local horde = quest(90, 30, { faction = "Horde" })
    local both = quest(91, 40, { pre = { 90 } })
    local guides = { mixed = { id = "mixed", faction = "Both", steps = { horde[1], horde[2], horde[3], both[1], both[2], both[3] } } }
    local p = GEN.Pool(guides, { side = "Alliance" })
    eq(p[90], nil, "the Horde pickup isn't in an Alliance pool")
    assert(p[91])
    local g, why = GEN:FromQuests({ 91 }, Me(), p)
    assert(not g or not index(g.steps, "ACCEPT", 91), "91 needs a Horde quest")
    local hp = GEN.Pool(guides, { side = "Horde" })
    assert(hp[90], "but it is for Horde")
end)

---------------------------------------------------------------------------
-- 9017 profession drafts
---------------------------------------------------------------------------
local recipes = {
    [1] = { name = "Bolt", profession = "Tailoring", from = 1, to = 60, reagents = { { 100, 2 } } },
    [2] = { name = "Shirt", profession = "Tailoring", from = 50, to = 100, reagents = { { 101, 1 } } },
    [3] = { name = "Mystery", profession = "Tailoring", from = 60, to = 120 },
    [4] = { name = "Hard", profession = "Tailoring", from = 90, to = 140, reagents = { { 102, 1 } } },
}
E.ProfData = { data = { recipes = recipes }, ItemName = function(_, id) return "Item" .. id end }
E.ProfessionPlan = E.ProfessionPlan or {}
local PP = E.ProfessionPlan
PP.NextMilestone = function() return 75 end
local options
PP.Options = function(_, prof, s) return options(s) end

test("9017 known recipes and pack training: a feasible draft", function()
    options = function(s)
        if s < 60 then return { { id = 1, r = recipes[1], points = 1, learned = true } } end
        return {}
    end
    local g = assert(GEN:Profession("tailoring", 55, 40, 75))
    eq(g.generated.feasibility, "feasible")
    eq(g.generated.conditions, nil)
    eq(#GEN.Semantic(g), 0, "nothing to fix")
end)

test("9017 an unknown recipe, unknown materials and a trainer no pack places make it conditional", function()
    options = function(s)
        if s < 60 then return { { id = 1, r = recipes[1], points = 1, learned = nil } } end
        if s < 100 then return { { id = 3, r = recipes[3], points = 1, learned = false } } end
        return {}
    end
    local g = assert(GEN:Profession("tailoring", 90, 40, 75))
    eq(g.generated.feasibility, "conditional")
    local text = table.concat(g.generated.conditions, " | ")
    assert(text:find("know Bolt"), text)
    assert(text:find("Mystery"), text)
    assert(text:find("trainer"), text)
    local learn = false
    for _, s in ipairs(g.steps) do if s.action == "LEARN_RECIPE" then learn = true end end
    assert(learn, "a recipe you don't know is learned first")
    local f = GEN.Semantic(g)
    eq(has(f, "skillCap"), nil, "training comes before the skill goes past the cap")
end)

test("9017 a recipe that needs more skill than you'd have stops the plan: incomplete, not complete", function()
    -- The pick offers a recipe above the skill (bad data): the old plan used it anyway.
    local segs, _, reached, stop = GEN.CraftPlan(80, 120, function(s) return { id = 4, r = recipes[4], points = 1 } end)
    eq(#segs, 0); eq(reached, false); eq(stop, "skill")
    local _, _, reached2, stop2 = GEN.CraftPlan(1, 10, function() return { id = 1, r = recipes[1], points = 0 } end)
    eq(reached2, false); eq(stop2, "nopoints")
    options = function(s)
        if s < 60 then return { { id = 1, r = recipes[1], points = 1, learned = true } } end
        return {}
    end
    local g = assert(GEN:Profession("tailoring", 70, 40, 75))
    eq(g.generated.feasibility, "incomplete")
    assert(g.title:find("40%-60"), g.title)
    assert(has(g.generated.issues, "incomplete"))
end)

test("9017 a skill target past the cap with no training is a fatal finding", function()
    local g = { id = "p", title = "p", steps = {
        { action = "SKILL_TARGET", skillName = "Tailoring", skillTarget = 70, note = "a" },
        { action = "SKILL_TARGET", skillName = "Tailoring", skillTarget = 90, note = "b" } },
        generated = { kind = "profession", start = { skillName = "Tailoring", cap = 75 } } }
    local f = assert(has(GEN.Semantic(g), "skillCap"))
    eq(f.severity, "fatal"); eq(f.idx, 2)
end)

---------------------------------------------------------------------------
-- 9018 reputation and collection drafts
---------------------------------------------------------------------------
test("9018 reputation: other side refused, locked quests left out, repeated hand-ins once", function()
    done = {}
    local guides = { rg = { id = "rg", faction = "Alliance" } }
    local get = function(id) return guides[id] end
    local p = pool({ entry(200, nil, 20), entry(201, { rep = { factionId = 72, standing = 6 } }, 30) })
    local hand = st("HANDIN", 300, 1429, 50, 50, { itemId = 5 })
    local f = { guides = { rg = true }, unlocks = { { questId = 201, standing = 6 } }, places = {} }
    local stState = { r = { standing = 5 }, quests = { { questId = 200, step = p[200].turnin.step, guide = guides.rg } },
        handins = { { step = hand, guide = guides.rg }, { step = hand, guide = guides.rg } }, unknown = 0 }
    local g = assert(GEN.RepDraft(f, stState, Me(), p, "Stormwind", get))
    assert(index(g.steps, "ACCEPT", 200))
    eq(index(g.steps, "ACCEPT", 201), nil, "needs Honored, you're Friendly")
    local n = 0
    for _, s in ipairs(g.steps) do if s.action == "HANDIN" then n = n + 1 end end
    eq(n, 1, "the repeatable hand-in once")
    assert(has(g.generated.issues, "repLocked"))
    -- Standing unknown: kept, with the condition said.
    stState.r = nil
    local g2 = assert(GEN.RepDraft(f, stState, Me(), p, "Stormwind", get))
    assert(index(g2.steps, "ACCEPT", 201))
    assert(has(g2.generated.issues, "repUnknown"))
    -- A faction whose routes are all Horde.
    guides.rg.faction = "Horde"
    local none, why = GEN.RepDraft(f, stState, Me(), p, "Orgrimmar", get)
    eq(none, nil); assert(why:find("other side"), why)
end)

test("9018 collection: other side and no evidence are left out and named", function()
    done = {}
    local p = pool({ entry(210, nil, 20) })
    local ok = { name = "Horse", how = "quest", quests = { { id = 210, step = p[210].turnin.step } } }
    local horde = { name = "Wolf", how = "vendor", faction = "Horde", step = st("BUY", nil, 1411, 40, 40, { itemId = 9 }) }
    local nothing = { name = "Ghost", how = "drop" }
    local g = assert(GEN.CollectionDraft({ ok, horde, nothing }, "Mine", Me(), p))
    local buy = false
    for _, s in ipairs(g.steps) do if s.action == "BUY" then buy = true end end
    eq(buy, false, "the Horde vendor isn't a stop")
    assert(g.generated.note:find("Wolf") and g.generated.note:find("Ghost"), g.generated.note)
    assert(has(g.generated.issues, "noEvidence") and has(g.generated.issues, "otherSide"))
    local none, why = GEN.CollectionDraft({ nothing }, "x", Me(), p)
    eq(none, nil); assert(why:find("Ghost"), why)
end)

---------------------------------------------------------------------------
-- 9019 dungeon walkthroughs
---------------------------------------------------------------------------
local function walk(steps, extra)
    local wt = { id = "walk_x", title = "Test Halls", dungeon = "Test Halls", kind = "walkthrough", minLevel = 20, maxLevel = 25,
        bosses = { { name = "One" }, { name = "Two" } }, steps = steps,
        entrance = { zoneMapId = 1436, x = 40, y = 80 }, wings = { Upper = { mapIds = { 999 } } } }
    for k, v in pairs(extra or {}) do wt[k] = v end
    return wt
end

test("9019 the entrance, wings and floors come along; bosses in order", function()
    done = {}
    local wt = walk({ { action = "BOSS", bossIndex = 1, zoneMapId = 999, x = 10, y = 10, wing = "Upper", note = "One." },
        { action = "BOSS", bossIndex = 2, note = "Two." } })
    local g = assert(GEN:Dungeon("test halls", {}, wt))
    eq(g.steps[1].action, "TRAVEL", "the way in first"); eq(g.steps[1].zoneMapId, 1436)
    eq(g.entrance.zoneMapId, 1436, "the entrance is kept")
    assert(g.wings and g.wings.Upper, "the wings are kept")
    eq(g.steps[2].zoneMapId, 999, "the boss's floor"); eq(g.steps[2].wing, "Upper")
    eq(has(GEN.Semantic(g), "bossOrder"), nil)
    eq(has(GEN.Semantic(g), "noEntrance"), nil)
end)

test("9019 a boss step the list doesn't have is left out, not a broken draft", function()
    local wt = walk({ { action = "BOSS", bossIndex = 2, note = "Two." }, { action = "BOSS", bossIndex = 1, note = "One." },
        { action = "BOSS", bossIndex = 7, note = "Nobody." } })
    local g, why = GEN:Dungeon("test halls", {}, wt)
    assert(g, why)
    for _, s in ipairs(g.steps) do assert(s.bossIndex ~= 7, "the unknown boss is out") end
    assert(has(g.generated.issues, "bossUnknown"))
    assert(has(g.generated.issues, "bossOrder"), "two before one is named")
end)

test("9019 a dungeon quest whose prerequisite you haven't done isn't picked up", function()
    done = {}
    local p = pool({ entry(50, { dungeon = "Test Halls" }, 20), entry(51, { dungeon = "Test Halls", pre = { 52 } }, 30) })
    local g = assert(GEN:Dungeon("test halls", p, walk({ { action = "BOSS", bossIndex = 1 }, { action = "BOSS", bossIndex = 2 } })))
    assert(index(g.steps, "ACCEPT", 50))
    eq(index(g.steps, "ACCEPT", 51), nil, "51 needs 52")
    eq(index(g.steps, "TURNIN", 51), nil, "and isn't handed in")
    assert(has(g.generated.issues, "prereqUnmet"))
end)

test("9019 no walkthrough: the quests only, said so", function()
    local p = pool({ entry(55, { dungeon = "Lost Vault" }, 20) })
    local g = assert(GEN:Dungeon("lost vault", p, nil))
    assert(has(g.generated.issues, "noWalkthrough"))
    eq(g.kind, nil)
end)

---------------------------------------------------------------------------
-- 9020 semantic validation before publication
---------------------------------------------------------------------------
local function draftWith(steps)
    local g = assert(GEN.NewDraft(steps, { kind = "quests", title = "t", side = "Alliance" }))
    return g
end

test("9020 a fatal finding blocks approval and publishing; the reason is kept", function()
    local a1, a2 = quest(400, 20), quest(401, 30, { pre = { 400 } })
    -- 401 taken before 400 is handed in.
    local g = draftWith({ a2[1], a1[1], a1[2], a1[3], a2[2], a2[3] })
    local findings, fatal = GEN.Validate(g)
    assert(fatal >= 1, "fatal")
    eq(findings[1].code, "prereqOrder")
    local rec, why = GEN.Decide(g, "approved")
    eq(rec, nil, "approval refused"); assert(why:find("fixed first"), why)
    eq(GEN.Unreviewed(g), true)
    -- Even marked reviewed by hand, publishing is blocked while it's wrong.
    g.generated.reviewed = true
    local blockers = SP.PublishCheck(g)
    local hit = false
    for _, b in ipairs(blockers) do if b:find("handed in") then hit = true end end
    assert(hit, "publishing blocked")
    -- The guide check shows it as an error.
    local cf = false
    for _, f in ipairs(E:CheckGuide(g)) do if f.check == "draftSemantics" and f.severity == 3 then cf = true end end
    assert(cf, "the guide check")
end)

test("9020 exclusive quests both taken are fatal", function()
    local a, b = quest(410, 20, { excl = { 411 } }), quest(411, 30)
    local g = draftWith({ a[1], a[3], b[1], b[3] })
    assert(has(GEN.Semantic(g), "exclusive"))
end)

test("9020 a clean draft is approved; the decision, reviewer and evidence are kept and travel with it", function()
    AetherGuideDB.guideDrafts = nil
    local a1, a2 = quest(420, 20), quest(421, 30, { pre = { 420 } })
    local g = draftWith({ a1[1], a1[2], a1[3], a2[1], a2[2], a2[3] })
    g.generated.issues = { { code = "prereqMissing", severity = "advisory", text = "Not placed: 999", evidence = "the loaded packs" } }
    assert(GEN.Save(g))
    local ok, review = GEN.MarkReviewed(1, "approved", "checked in Elwynn")
    assert(ok, review)
    local back = GEN.Get(1)
    eq(back.generated.reviewed, true)
    local r = back.generated.review
    eq(r.decision, "approved"); eq(r.by, "Me"); eq(r.note, "checked in Elwynn"); eq(r.fatal, 0)
    assert(r.advisory >= 1 and has(r.findings, "prereqMissing"), "the evidence is kept with the decision")
    eq(GEN.Drafts()[1].review.decision, "approved")
    g = back; g.protected = nil
    for _, b in ipairs((SP.PublishCheck(g))) do assert(not b:find("handed in"), b) end
    -- Turned down: kept, not publishable.
    assert(GEN.MarkReviewed(1, "rejected", "wrong zone"))
    local back2 = GEN.Get(1)
    eq(back2.generated.review.decision, "rejected"); eq(back2.generated.reviewed, false)
    eq(GEN.Drafts()[1].reviewed, false)
    local lines = table.concat(GEN.ReviewLines(back2), "\n")
    assert(lines:find("turned it down") and lines:find("wrong zone"), lines)
end)

test("9020 the studio command refuses to mark a broken draft reviewed", function()
    AetherGuideDB.guideDrafts = nil
    local a1, a2 = quest(430, 20), quest(431, 30, { pre = { 430 } })
    assert(GEN.Save(draftWith({ a2[1], a1[1], a1[3], a2[3] })))
    SP:Command("drafts reviewed 1")
    eq(GEN.Drafts()[1].reviewed, false, "not marked")
    local lines = table.concat(GEN.ReviewLines((GEN.Get(1))), "\n")
    assert(lines:find("Before publishing: 1 to fix"), lines)
end)

H.done()
