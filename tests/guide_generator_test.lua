-- 8.0 phase 02, guide drafts made from the loaded packs (GuideGenerator.lua,
-- GuideGeneratorMore.lua): the pool, ordering, personal leveling, zone,
-- quests, profession, reputation, collection and dungeon drafts, variants,
-- the benchmark, the drafts store and the review rules.
-- Run from the repo root: lua5.1 tests/guide_generator_test.lua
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
print("AetherGuide guide generator")

-- Quest data: 10 <- 11 (chain), 12 alone, 20 Horde, 30 high level, 40 in Westfall.
E.GuideQuestReference = { [10] = "5|A|", [11] = "6|A|10", [12] = "7|A|", [20] = "8|H|", [30] = "30|A|", [40] = "12|A|", [41] = "12|A|" }
E.questLevels = { [10] = { 5, 3 }, [11] = { 6, 4 }, [12] = { 7, 5 }, [20] = { 8, 6 }, [30] = { 30, 28 }, [40] = { 12, 10 }, [41] = { 12, 10 } }
local names = { [10] = "First", [11] = "Second", [12] = "Third", [20] = "Horde one", [30] = "Far one", [40] = "Westfall one", [41] = "Westfall two" }
E.QuestTitle = function(_, q) return names[tonumber(q)] end
local done = {}
E.IsQuestDone = function(_, q) return done[tonumber(q)] == true end

local function st(action, q, map, x, y, extra)
    local s = { action = action, questId = q, zoneMapId = map or 1429, x = x or 10, y = y or 10 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local function quest(q, map, x, y, extra)
    return st("ACCEPT", q, map, x, y, extra), st("COMPLETE", q, map, x + 5, y + 5), st("TURNIN", q, map, x, y)
end
local function guide(id, steps, extra)
    local g = { id = id, title = id, category = "Pack", faction = "Alliance", minLevel = 5, maxLevel = 12, steps = steps, pack = "test" }
    for k, v in pairs(extra or {}) do g[k] = v end
    assert(E:RegisterGuide(g))
    return E:GetGuide(id)
end
local function cat(...)
    local out = {}
    for _, list in ipairs({ ... }) do for _, s in ipairs(list) do out[#out + 1] = s end end
    return out
end
local a10, c10, t10 = quest(10, 1429, 20, 20)
local a11, c11, t11 = quest(11, 1429, 60, 60, { pre = { 10 } })
local a12, c12, t12 = quest(12, 1429, 22, 22)
local a40, c40, t40 = quest(40, 1436, 50, 50)
local a41, c41, t41 = quest(41, 1436, 55, 55)
local a30, c30, t30 = quest(30, 1436, 70, 70)
guide("pack_elwynn", { a11, a10, c10, t10, c11, t11, a12, c12, t12 })
guide("pack_westfall", { a40, c40, t40, a41, c41, t41, a30, c30, t30 }, { protected = true })
guide("pack_horde", { st("ACCEPT", 20, 1411, 40, 40), st("TURNIN", 20, 1411, 40, 40) }, { faction = "Horde" })
-- Your own route is never a source.
AetherGuideDB.importedGuides = { my_route = "x" }
guide("my_route", { st("ACCEPT", 12, 1429, 90, 90), st("TURNIN", 12, 1429, 90, 90) })

local function Me(level, extra)
    local who = { level = level or 5, side = "Alliance", done = function(q) return done[q] == true end,
        onQuest = function() return false end, complete = function() return false end, start = { map = 1429, x = 20, y = 20 } }
    for k, v in pairs(extra or {}) do who[k] = v end
    return who
end
local function index(steps, action, q)
    for i, s in ipairs(steps) do if s.action == action and s.questId == q then return i end end
end

test("the pool: pack routes only, the right side, one pickup per quest with its own route's objectives", function()
    local pool = GEN:LivePool("Alliance")
    assert(pool[10] and pool[11] and pool[12] and pool[40], "alliance quests are there")
    eq(pool[20], nil, "the Horde route isn't a source for an Alliance draft")
    eq(pool[12].accept.guide.id, "pack_elwynn", "your own route is never a source")
    eq(#pool[10].complete, 1, "objectives")
    eq(GEN.IsSource("x", { steps = {}, generated = {} }), false, "a draft isn't a source")
end)

test("personal leveling: your levels, chains in order, zones by level, steps copied with where they came from", function()
    done = {}
    local g = assert(GEN:Leveling(Me(5), 3, 12))
    local s = g.steps
    assert(index(s, "TURNIN", 10) < index(s, "ACCEPT", 11), "the chain's second quest is taken after the first is handed in")
    eq(index(s, "ACCEPT", 30), nil, "a quest far over the levels is left out")
    assert(index(s, "TURNIN", 12) < index(s, "ACCEPT", 40), "Elwynn's lower quests before Westfall's")
    local travel = s[index(s, "ACCEPT", 40) - 1]
    eq(travel.action, "TRAVEL", "a step to go to the next zone"); eq(travel.drafted, true, "written by the generator")
    eq(s[index(s, "ACCEPT", 10)].from, "pack_elwynn", "copied steps say where they came from")
    eq(s[index(s, "ACCEPT", 11)].stepId, nil)
    eq(g.category, "Your drafts"); assert(g.title:find("^Draft: "), g.title)
    eq(g.generated.reviewed, false); eq(g.generated.kind, "leveling")
    eq(g.protected, true, "made from a protected route: stays protected")
    assert(E:ValidateRouteData(g))
end)

test("personal leveling leaves out what you've done and what you can't take yet", function()
    done = { [10] = true }
    local g = assert(GEN:Leveling(Me(6), 3, 12))
    eq(index(g.steps, "ACCEPT", 10), nil, "done")
    assert(index(g.steps, "ACCEPT", 11), "its follow-up is open now")
    done = {}
    local pool = GEN:LivePool("Alliance")
    local onlyEleven = { [11] = pool[11] }
    local kept, blocked = GEN.KeepReachable({ pool[11] }, function() return false end)
    eq(#kept, 0); eq(blocked, 1, "11 needs 10 first, which isn't in the plan")
end)

test("zone plan: every quest in the zone, or what's left for you", function()
    done = { [40] = true }
    local all = assert(GEN:Zone(1436, Me(10), true))
    assert(index(all.steps, "ACCEPT", 40) and index(all.steps, "ACCEPT", 30), "all: done ones too")
    local mine = assert(GEN:Zone(1436, Me(10), false))
    eq(index(mine.steps, "ACCEPT", 40), nil, "yours: not the done one")
    for _, s in ipairs(mine.steps) do eq(tonumber(s.zoneMapId), 1436, "only the zone") end
    done = {}
    local none, why = GEN:Zone(9999, Me(10), true)
    eq(none, nil); assert(why)
end)

test("chosen quests bring what they need first", function()
    done = {}
    local g = assert(GEN:FromQuests({ 11, 999 }, Me(5)))
    assert(index(g.steps, "TURNIN", 10) < index(g.steps, "ACCEPT", 11), "10 comes along")
    assert(g.generated.note:find("999"), "the unknown quest is named")
end)

test("drafts are saved, capped, opened, marked reviewed and deleted", function()
    AetherGuideDB.guideDrafts = nil
    for i = 1, GEN.MAX_DRAFTS + 3 do assert(GEN.Save(assert(GEN:Leveling(Me(5), 3, 7)))) end
    eq(#GEN.Drafts(), GEN.MAX_DRAFTS, "capped")
    local g, rec = GEN.Get(1)
    assert(g, rec); eq(g.generated.reviewed, false)
    eq(GEN.Unreviewed(g), true)
    assert(GEN.MarkReviewed(1)); eq(GEN.Get(1).generated.reviewed, true)
    assert(GEN.Delete(1)); eq(#GEN.Drafts(), GEN.MAX_DRAFTS - 1)
    eq(GEN.Get(99), nil)
    local lines = GEN.ListLines()
    assert(#lines > 2)
end)

test("an unreviewed draft can't be published; the guide check says so", function()
    local g = assert(GEN:Leveling(Me(5), 3, 7))
    g.protected = nil
    local blockers = SP.PublishCheck(g)
    local found = false
    for _, b in ipairs(blockers) do if b:find("not reviewed") then found = true end end
    assert(found, "blocked")
    local f = E:CheckGuide(g)
    local hit = false
    for _, x in ipairs(f) do if x.check == "generatedDraft" and not x.idx then hit = true end end
    assert(hit, "the check")
    g.generated.reviewed = true
    for _, b in ipairs((SP.PublishCheck(g))) do assert(not b:find("not reviewed"), b) end
end)

test("the summary counts how sure each step is and what the generator wrote", function()
    local g = assert(GEN:Leveling(Me(5), 3, 12))
    local c = GEN.Summary(g)
    eq(c.steps, #g.steps)
    eq(c.verified + c.estimated + c.unverified + c.written, c.steps)
    assert(c.written >= 1, "the travel step")
    local lines = GEN.ReviewLines(g)
    assert(lines[2]:find("Not reviewed"), lines[2])
end)

test("/ag studio gen and drafts go through the studio command", function()
    AetherGuideDB.guideDrafts = nil
    SP:Command("gen leveling 3-12")
    eq(#GEN.Drafts(), 1, "made and saved")
    SP:Command("drafts")
    SP:Command("drafts reviewed 1"); eq(GEN.Drafts()[1].reviewed, true)
    SP:Command("drafts play 1")
    eq(E:GetActiveGuide().id, GEN.Drafts()[1].id, "playing the draft")
    SP:Command("gen nonsense")
    SP:Command("drafts delete 1"); eq(#GEN.Drafts(), 0)
    SP:Command("doc")   -- the studio's own words still work
end)

test("variants: Hardcore leaves out dangerous quests and what needs them, warns on medium ones", function()
    local g = E:GetGuide("pack_elwynn")
    local danger = function(s) if s.questId == 10 then return "high", { "elite monsters" } end
        if s.questId == 12 then return "medium", { "monsters up to level 9" } end return "low", {} end
    local d = assert(GEN.Hardcore(g, danger))
    eq(index(d.steps, "ACCEPT", 10), nil, "high: out")
    eq(index(d.steps, "ACCEPT", 11), nil, "needs the left-out quest: out")
    local s12 = d.steps[index(d.steps, "ACCEPT", 12)]
    assert(s12.warn and s12.warn:find("Hardcore"), "medium: warned")
    eq(d.generated.kind, "hardcore")
end)

test("variants: speed leaves out optional steps, quests far under the level and short detours", function()
    local g = guide("speedy", { st("ACCEPT", 40, 1436, 50, 50), st("TRAVEL", nil, 1429, 30, 30), st("ACCEPT", 41, 1429, 30, 30),
        st("TURNIN", 41, 1429, 30, 30), st("TURNIN", 40, 1436, 50, 50), st("ACCEPT", 12, 1436, 1, 1, { optional = true }),
        st("ACCEPT", 10, 1436, 2, 2) }, { minLevel = 14, maxLevel = 18 })
    local d = assert(GEN.Speed(g))
    eq(index(d.steps, "ACCEPT", 41), nil, "a one-quest detour")
    eq(index(d.steps, "ACCEPT", 12), nil, "optional")
    eq(index(d.steps, "ACCEPT", 10), nil, "level 5 under a 14-18 route")
    assert(index(d.steps, "ACCEPT", 40), "the route itself stays")
end)

test("variants: completionist adds the zone's other quests after the last visit", function()
    local g = guide("partial", { st("ACCEPT", 40, 1436, 50, 50), st("TURNIN", 40, 1436, 50, 50, { optional = true }) }, { minLevel = 10, maxLevel = 14 })
    local d = assert(GEN.Complete(g, GEN:LivePool("Alliance")))
    assert(index(d.steps, "ACCEPT", 41), "41 added")
    eq(index(d.steps, "ACCEPT", 30), nil, "too high for the route")
    eq(d.steps[2].optional, nil, "optional steps are part of the route")
end)

test("benchmark: the same measures for any route; time is an estimate", function()
    local g = E:GetGuide("pack_elwynn")
    local m = GEN.Measure(g, { speed = 7, worldPos = function(s) return 1, s.x * 10, s.y * 10 end,
        xp = function(q) if q == 10 then return 100, "learned" end end })
    eq(m.steps, 9); eq(m.quests, 3); eq(m.zones, 1); eq(m.zoneChanges, 0)
    eq(m.xp.total, 100); eq(m.xp.learned, 1); eq(m.xp.unknown, 2)
    assert(m.yards > 0 and m.minutes > m.walkMinutes)
    local lines = GEN.MeasureLines(g, m)
    local joined = table.concat(lines, "\n")
    assert(joined:find("Estimated"), "labelled")
    local results = GEN:Bench({ g, E:GetGuide("pack_westfall") })
    eq(#results, 2)
end)

test("profession: from your skill to the goal, training at the cap, materials first", function()
    E.ProfData = { data = { recipes = {
        [1] = { name = "Bolt", profession = "Tailoring", from = 1, to = 60, reagents = { { 100, 2 } } },
        [2] = { name = "Shirt", profession = "Tailoring", from = 50, to = 100, reagents = { { 101, 1 } } },
    } }, ItemName = function(_, id) return "Item" .. id end }
    E.ProfessionPlan = E.ProfessionPlan or {}
    local PP = E.ProfessionPlan
    PP.Options = function(_, prof, s)
        if s < 50 then return { { id = 1, r = E.ProfData.data.recipes[1], points = 1, learned = true } } end
        if s < 100 then return { { id = 2, r = E.ProfData.data.recipes[2], points = 1, learned = false } } end
        return {}
    end
    PP.NextMilestone = function(s) return 75 end
    local g = assert(GEN:Profession("tailoring", 90, 40, 75))
    eq(g.steps[1].action, "SKILL_TARGET"); assert(g.steps[1].note:find("Item100"), g.steps[1].note)
    local train, craft
    for i, s in ipairs(g.steps) do
        if s.action == "TRAIN_RANK" then train = i; eq(s.skillCap, 150) end
        if s.action == "SKILL_TARGET" and s.skillTarget == 90 then craft = i end
    end
    assert(train and craft and train < craft, "train before going past 75")
    local learn = false
    for _, s in ipairs(g.steps) do if s.action == "LEARN_RECIPE" then learn = true end end
    assert(learn, "a recipe you don't know is learned first")
    eq(GEN:Profession("cooking"), nil, "no recipes for it")
    local segs = GEN.CraftPlan(1, 10, function() return { id = 1, r = { reagents = {} }, points = 0.5 } end)
    eq(segs[1].crafts, 18)
end)

test("dungeon: quests first, the walkthrough, then the hand-ins", function()
    local da, dc, dt = st("ACCEPT", 50, 1436, 40, 80), st("COMPLETE", 50, 1436, 42, 71, { dungeon = "The Deadmines" }), st("TURNIN", 50, 1436, 40, 80)
    guide("pack_dm", { da, dc, dt })
    local wt = { id = "walk_dm", title = "The Deadmines", dungeon = "The Deadmines", kind = "walkthrough", minLevel = 17, maxLevel = 24,
        bosses = { { name = "Rhahk'Zor", npcId = 644 } }, steps = { { action = "BOSS", bossIndex = 1, note = "Kill him." } } }
    local g = assert(GEN:Dungeon("deadmines", nil, wt))
    assert(index(g.steps, "ACCEPT", 50) < 3, "pickup first")
    local boss = 0
    for i, s in ipairs(g.steps) do if s.action == "BOSS" then boss = i end end
    assert(boss > index(g.steps, "ACCEPT", 50) and boss < index(g.steps, "TURNIN", 50), "the run in the middle")
    eq(g.kind, "walkthrough"); eq(g.instanceId, nil)
    eq(GEN:Dungeon("nowhere", {}, nil), nil)
end)

test("collection: a mount's quests in order, a drop as a stop", function()
    local e1 = { name = "Horse", how = "quest", quests = { { id = 11, step = t11 } }, step = a11 }
    local e2 = { name = "Rare raptor", how = "drop", step = { action = "TRAVEL", zoneMapId = 1429, x = 80, y = 80, note = "Kill raptors." } }
    local g = assert(GEN:Collection({ e1, e2 }, "Test"))
    assert(index(g.steps, "TURNIN", 10) < index(g.steps, "ACCEPT", 11), "the chain")
    local drop = false
    for _, s in ipairs(g.steps) do if s.note == "Kill raptors." then drop = true end end
    assert(drop, "the drop stop")
    eq(GEN:Collection({}, "x"), nil)
end)

H.done()
