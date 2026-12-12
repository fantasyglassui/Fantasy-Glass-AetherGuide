-- 9.0 work order 10 (gameplay system quality), the 8.0 systems it names:
--   9046 escorts (QuestPrep, Escorts) and dungeon floors (DungeonAtlas,
--        DungeonFloorView): evidence-backed paths, unknown kept unknown
--   9047 crafting trees and reservations (Workshop, CraftProjects)
--   9048 equipment and talents (GearLab, Gear, TalentPlanner on Forever's nodes)
--   9049 Hardcore journey risk (HardcoreGuardian): unknown is never safe
--   9050 reputation and collections (RepFacts, RepMastery, Completionist)
-- Run from the repo root: lua5.1 tests/gameplay_quality_9_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local TT = dofile("tests/talent_fixture.lua")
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
print("9.0 gameplay system quality (9046-9050)")

function UnitLevel() return 30 end
function UnitClass() return "Mage", "MAGE" end
function UnitFactionGroup() return "Alliance" end
UI.login()
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

---------------------------------------------------------------------------
-- 9046
---------------------------------------------------------------------------
local QM, ES, DA = E.QuestMastery, E.Escorts, E.DungeonAtlas

local function EscortLook(path, walk)
    return { isEscort = function() return true end, facts = function() return {} end, npc = function() return nil end,
        level = 20, questLevel = function() return 20 end, path = function() return path end,
        observed = function() return walk end, foes = function() return {} end, log = {}, timed = {} }
end

test("9046 an escort with no path known says so and draws none", function()
    local lines = QM.EscortLines(91008, EscortLook(nil, nil))
    has(lines, "doesn't document the escort's path")
    hasNot(lines, "recorded path")
    hasNot(lines, "Documented path")
end)

test("9046 a walk you recorded is shown as yours, not as the data's", function()
    local lines = QM.EscortLines(91008, EscortLook(nil, { map = 1429, pts = { 10, 10, 20, 20, 30, 30 }, seen = 2 }))
    has(lines, "doesn't document the escort's path")
    local l = has(lines, "Your recorded path")
    assert(l:find("seen by you 2 times, not reference data", 1, true), l)
    -- The data's own path wins and the walk isn't mixed in.
    lines = QM.EscortLines(91008, EscortLook({ 9005, 1429, { 1, 1, 2, 2 } }, { map = 1429, pts = { 10, 10, 20, 20 } }))
    has(lines, "Documented path")
    hasNot(lines, "recorded path")
end)

test("9046 only a handed-in escort keeps its walk (off by default)", function()
    eq(E:GetSetting("escortPathRecord"), false, "off by default")
    AetherGuideDB.escortWalks = nil
    ES.active = { quest = 777 }
    assert(ES:WalkPoint(1429, 10, 10)); assert(ES:WalkPoint(1429, 20, 20))
    eq(ES:WalkPoint(1429, 20.5, 20.5), false, "too close to the last spot")
    eq(ES:WalkPoint(1430, 50, 50), false, "another map")
    eq(ES:FinishWalk(777, false), nil, "a failed escort keeps nothing")
    eq(ES:Walk(777), nil, "nothing saved")
    assert(ES:WalkPoint(1429, 10, 10)); assert(ES:WalkPoint(1429, 30, 30))
    local rec = ES:FinishWalk(777, true)
    assert(rec and rec.map == 1429 and #rec.pts == 4, "kept")
    eq(ES:Walk(777).seen, 1, "seen once")
    ES.active = nil
end)

test("9046 escort coverage counts documented, recorded and unknown", function()
    local c = QM.EscortCoverage({ [1] = true, [2] = true, [3] = true },
        function(q) return q == 1 and { 5, 1429, { 1, 1, 2, 2 } } or (q == 3 and { 5, 1429, { 1, 1 } }) or nil end,
        function(q) return q == 2 and { pts = { 1, 1, 2, 2 } } or nil end)
    eq(c.documented, 1); eq(c.observed, 1); eq(c.unknown, 1, "a two-point path is no path")
end)

test("9046 a dungeon floor without a drawn path stays unknown, approximate ones say so", function()
    local guide = { id = "wt9046", kind = "walkthrough", instanceId = 9046, mapIds = { 310, 311, 312 }, steps = {} }
    local routes = { { name = "Keep", floors = { { id = 310, name = "Court", paths = { { "main", 1, 1, 2, 2 } }, stops = {} } } },
        { name = "Hall way", approximate = true, floors = { { id = 311, name = "Hall", paths = { { "main", 1, 1, 2, 2 } }, stops = {} },
            { id = 313, name = "Cellar", paths = {}, stops = {} } } } }
    local by = {}
    for _, f in ipairs(DA.FloorCoverage(guide, routes)) do by[f.map] = f.state end
    eq(by[310], "checked"); eq(by[311], "approximate"); eq(by[312], "unknown", "a map with no route")
    eq(by[313], "unknown", "a floor with no drawn path")
    E.DungeonFloors = E.DungeonFloors or {}
    E.DungeonFloors[9046] = routes
    local rows = {}
    E:AddDungeonFloorRows(rows, guide)
    local texts = {}
    for _, r in ipairs(rows) do texts[#texts + 1] = r.text end
    has(texts, "Hall way (approximate route)")
    has(texts, "Cellar: no path known for this floor yet")
    local n = 0
    for _, t in ipairs(texts) do if t:find("no path known for this floor yet", 1, true) then n = n + 1 end end
    eq(n, 2, "the cellar and map 312")
end)

---------------------------------------------------------------------------
-- 9047
---------------------------------------------------------------------------
local WS, CPJ = E.Workshop, E.CraftProjects
local recipes = {
    [1] = { made = 1, r = { [2] = 2 } }, [2] = { made = 1, r = { [1] = 1, [3] = 1 } },   -- 1 needs 2, 2 needs 1
    [10] = { made = 1, r = { [3] = 4 } }, [11] = { made = 1, r = { [3] = 4 } },           -- share material 3
    [20] = { made = 1, r = { [3] = 1 }, confirmed = false },                           -- a recipe you may not know
}
local bags = { [3] = 5 }
local deps = { recipe = function(i) return recipes[i] end, price = function() return nil end, have = function(i) return bags[i] or 0 end }

test("9047 a recipe that needs what it makes is flagged and the plan isn't complete", function()
    local t = WS.Tree(1, 1, deps)
    local sum = WS.Sum(t)
    eq(#sum.cycles, 1, "one cycle"); eq(sum.cycles[1], 1, "item 1 comes round to itself")
    eq(sum.complete, false, "not complete")
    has(WS.PlanWarnings(sum, tostring), "Recipes that need what they make: 1")
end)

test("9047 a recipe the game hasn't shown you is never a plain 'make'", function()
    local t = WS.Tree(20, 1, deps)
    local sum = WS.Sum(t)
    eq(sum.crafts[1].unconfirmed, true, "the craft says so")
    eq(sum.unconfirmed[1], 20, "listed")
    eq(sum.complete, false, "not complete")
    local next = CPJ.NextText({ done = false }, sum, t, tostring)
    assert(next:find("learn the recipe for 20", 1, true), next)
end)

test("9047 a tree too deep to follow is cut and says so", function()
    local deep = {}
    for i = 100, 110 do deep[i] = { made = 1, r = { [i + 1] = 1 } } end
    local t = WS.Tree(100, 1, { recipe = function(i) return deep[i] end, price = function() return nil end, have = function() return 0 end })
    local sum = WS.Sum(t)
    eq(#sum.cut, 1, "cut once"); eq(sum.complete, false)
end)

test("9047 shared materials go to the first project, the next buys the rest", function()
    local store = { list = { { name = "A", items = { { id = 10, count = 1 } } }, { name = "B", items = { { id = 11, count = 1 } } } } }
    local plans, left = CPJ.PlanAll(store, deps.have, deps)
    eq(plans[store.list[1]].sum.stock[3], 4, "A takes four")
    eq(plans[store.list[2]].sum.stock[3], 1, "B gets the one left")
    eq(plans[store.list[2]].sum.buy[1].count, 3, "and buys three")
    eq(left[3], 0, "none left over")
    local res = CPJ.Reserved(store, {}, deps.have, deps)
    eq(res[3].n, 5, "all five set aside"); eq(res[3].need, 8, "eight wanted in all")
end)

---------------------------------------------------------------------------
-- 9048
---------------------------------------------------------------------------
local TP, GL = E.TalentPlanner, E.GearLab

-- Forever's talent window: the old API gives nothing, the nodes give it all.
local function InstallTraits()
    TT.installClient()
    GetNumTalentTabs = function() return 0 end
    C_ClassTalents = { GetActiveConfigID = function() return 7 end }
    C_Traits = {
        GetConfigInfo = function() return { treeIDs = { 1 } } end,
        GetTreeNodes = function()
            local out = {}
            for tab, t in ipairs(TT.tabs) do for i = 1, #t.talents do out[#out + 1] = tab * 100 + i end end
            return out
        end,
        GetNodeInfo = function(_, id)
            local tab, i = math.floor(id / 100), id % 100
            local x = TT.tabs[tab].talents[i]
            -- Pixel positions, as the node system gives them; one arrow: Ice Shards -> Piercing Ice.
            local edges = (tab == 1 and i == 4) and { { targetNode = 108 } } or {}
            return { ID = id, posX = x.column * 60, posY = 1000 + x.tier * 75, maxRanks = x.maxRank, isVisible = true,
                currentRank = TT.ranks[TT.tabs[tab].name .. ": " .. x.name] or 0, entryIDs = { id }, visibleEdges = edges }
        end,
        GetEntryInfo = function(_, id) return { definitionID = id } end,
        GetDefinitionInfo = function(id) return { overrideName = TT.tabs[math.floor(id / 100)].talents[id % 100].name } end,
    }
end

test("9048 the talent checker reads Forever's talent nodes (it saw no tree before)", function()
    InstallTraits()
    E:RegisterGuide(TT.classGuide())
    local tree = TP.ReadTree()
    assert(tree.traits, "from the nodes")
    local t = tree.byKey["Frost: Piercing Ice"]
    assert(t, "a talent the build names")
    eq(t.tier, 3, "its row from the order of the rows")
    eq(t.prereqs[1], "Frost: Ice Shards", "its arrow from the node's edge")
    local findings = TP.Validate(tree, TT.frostPicks())
    for _, f in ipairs(findings) do assert(f.severity < 3, "the frost build can be followed: " .. f.text) end
end)

test("9048 rows and arrows are checked on the nodes", function()
    local tree = TP.ReadTree()
    local picks = {}
    for _ = 1, 5 do picks[#picks + 1] = "Frost: Improved Frostbolt" end
    for _ = 1, 3 do picks[#picks + 1] = "Frost: Elemental Precision" end
    for _ = 1, 2 do picks[#picks + 1] = "Frost: Frost Warding" end
    picks[#picks + 1] = "Frost: Piercing Ice"   -- 10 points in: the row is open, the arrow isn't
    local kinds = {}
    for _, f in ipairs(TP.Validate(tree, picks)) do kinds[f.kind] = true end
    assert(kinds.arrow, "Ice Shards first")
    kinds = {}
    for _, f in ipairs(TP.Validate(tree, { "Frost: Ice Barrier" })) do kinds[f.kind] = true end
    assert(kinds.row, "a row 7 talent with no points in the tree")
    -- Level: at 15 there are six points to spend.
    eq(TP.Simulate(tree, TT.frostPicks(), { budget = TP.PointsAt(15) }).used, 6, "six points at level 15")
end)

test("9048 a two-handed weapon leaves the off hand empty in a loadout", function()
    local a = { { id = 1, slot = "mainhand", score = 30, twoHand = true }, { id = 2, slot = "offhand", score = 12 } }
    local b = { { id = 3, slot = "mainhand", score = 20 }, { id = 4, slot = "offhand", score = 6 } }
    local rows, ta, tb = GL.CompareLoadouts(a, b)
    eq(ta, 30, "the two-hander alone, not 42")
    eq(tb, 26, "one-hander and shield")
    for _, r in ipairs(rows) do if r.slot == "offhand" then eq(#r.a, 0, "no off hand with a two-hander") end end
    -- A strong one-hander and off hand beat a weak two-hander.
    local h = GL.Hands({ { id = 5, slot = "mainhand", score = 10, twoHand = true }, { id = 6, slot = "mainhand", score = 8 },
        { id = 7, slot = "offhand", score = 5 } })
    eq(h.mainhand[1][1], 6); eq(h.offhand[1][1], 7)
end)

test("9048 a role's weights never score gear your class can't wear", function()
    local plate = "item:9048:plate"
    local oldInstant, oldStats = C_Item.GetItemInfoInstant, C_Item.GetItemStats
    C_Item.GetItemInfoInstant = function(link) if link == plate then return 9048, "Armor", "Plate", "INVTYPE_CHEST", 0, 4, 4 end return oldInstant(link) end
    C_Item.GetItemStats = function(link) if link == plate then return { ITEM_MOD_STAMINA_SHORT = 20 } end end
    local score = E.Gear:Score(plate, "MAGE", 60, "tank")
    C_Item.GetItemInfoInstant, C_Item.GetItemStats = oldInstant, oldStats
    eq(score, nil, "a mage gets nothing from plate, even as a tank")
end)

---------------------------------------------------------------------------
-- 9049
---------------------------------------------------------------------------
local HG = E.HardcoreGuardian

test("9049 a journey whose fights have little risk data is unknown, not low", function()
    local rows = {}
    for i = 1, 10 do rows[i] = { idx = i, map = 1, fight = true, points = 0, rating = "low", why = {}, sources = {} } end
    rows[1].sources = { { id = "quest", conf = 0.35 } }; rows[1].conf = 0.35
    local s = HG.Tally(rows)
    eq(s.rating, "unknown", "one fight in ten known")
    local lines = HG.JourneyLines(s, nil, 10)
    has(lines, "unknown (not enough risk data)")
    has(lines, "no data doesn't mean safe")
    -- Well covered and quiet: low.
    for i = 1, 10 do rows[i].sources = { { id = "route", conf = 0.9 } }; rows[i].conf = 0.9 end
    eq(HG.Tally(rows).rating, "low", "known and quiet")
    -- Documented danger still shows when coverage is thin.
    for i = 1, 10 do rows[i].sources = {}; rows[i].points = 0 end
    rows[1].sources = { { id = "route", conf = 0.9 } }; rows[1].points = 40; rows[1].rating = "high"
    eq(HG.Tally(rows).rating, "high", "high stays high")
end)

test("9049 a fighting step nothing documents is unknown, never low", function()
    local r = HG:Row(1, { action = "COMPLETE", questId = 999901, zoneMapId = 1429, x = 50, y = 50 })
    eq(#r.sources, 0, "no data")
    eq(r.rating, "unknown")
    local talk = HG:Row(2, { action = "ACCEPT", questId = 999902, zoneMapId = 1429, x = 50, y = 50 })
    eq(talk.rating, "low", "a pickup isn't a fight")
end)

test("9049 the safe-picks lock leaves out what it can't judge", function()
    local kept, left = HG.Filter({ { id = "a" }, { id = "b" } }, function(o) if o.id == "a" then error("broken") end return true end)
    eq(#kept, 1); eq(kept[1].id, "b"); eq(left[1].id, "a", "an error isn't safe")
    eq(left[1].lockWhy, "no risk data")
    local oldGet = E.GetActiveStep
    E.GetActiveStep = function() return nil end
    local keep = HG:JudgeIdea({ kind = "route" })
    E.GetActiveStep = oldGet
    eq(keep, false, "a route idea with no step to judge")
end)

---------------------------------------------------------------------------
-- 9050
---------------------------------------------------------------------------
local RF, RM, CP = E.RepFacts, E.RepMastery, E.Completionist

test("9050 a daily hand-in counts days, a turn-in doesn't", function()
    local r = { standing = 4, current = 0 }   -- Neutral 0
    local sim = RF.Simulate(r, 5, { quests = {}, handin = { label = "Daily", gain = 250, daily = true } })
    eq(sim.milestones[1].handins, 12, "3000 / 250")
    eq(sim.milestones[1].days, 12, "one a day")
    sim = RF.Simulate(r, 5, { quests = {}, handin = { label = "Cloth", gain = 250 } })
    eq(sim.milestones[1].days, nil, "turn-ins any number a day")
    local text = RM.MilestoneText({ standing = 5, quests = 0, handins = 12, items = {}, days = 12 }, { handin = { label = "Daily" } })
    assert(text:find("at least 12 days", 1, true), text)
end)

test("9050 a quest that stops counting at a standing gives nothing past it", function()
    local r = { standing = 4, current = 2900 }   -- 100 short of Friendly
    local plan = { quests = { { label = "Capped", amount = 1000, upTo = 5 }, { label = "Late", amount = 500, from = 5 } } }
    local sim = RF.Simulate(r, 6, plan)
    -- Capped: 2900 -> 3000 (Friendly starts) only; Late counts from Friendly: 3500. Honored needs 9000 more.
    eq(sim.milestones[1].standing, 5); eq(sim.milestones[1].quests, 1, "Friendly after the capped quest")
    eq(sim.milestones[2].short, RF.Start(6) - (RF.Start(5) + 500), "the rest is short, the capped quest gave only 100")
    -- Locked until a standing: not used before it.
    sim = RF.Simulate({ standing = 4, current = 0 }, 5, { quests = { { label = "Late", amount = 5000, from = 5 } } })
    eq(sim.milestones[1].short, 3000, "a quest that needs Friendly doesn't get you to Friendly")
end)

test("9050 the other side's collectibles are flagged and ranked last", function()
    local e = { key = "mount:9050", how = "vendor", faction = "Horde", itemId = 9050 }
    local ctx = { level = 60, money = 0, side = "Alliance", rep = function() end, done = function() return false end,
        price = function() return nil end, lockouts = {}, eventOf = {}, goals = {}, seconds = {}, setLeft = {}, luck = function() return 0 end }
    local p = CP.Prep(e, ctx)
    eq(p[1].done, false); assert(p[1].text:find("Only for the Horde", 1, true), p[1].text)
    local score, why, blocked = CP.Score({ e = e, needs = {} }, ctx)
    eq(blocked, true); assert(score < 0, "last"); assert(why[1]:find("only for the Horde", 1, true), why[1])
    -- Both sides, or no side known: never blocked for that.
    e.faction = "Both"
    eq(CP.OtherSide(e, ctx), false)
    e.faction = "Horde"; ctx.side = nil
    eq(CP.OtherSide(e, ctx), false, "unknown side")
end)

test("9050 event collectibles: on now counts, off the calendar blocks", function()
    local e = { key = "pet:9051", how = "drop", itemId = 9051 }
    local ctx = { level = 60, money = 0, side = "Alliance", rep = function() end, done = function() return false end,
        price = function() return nil end, lockouts = {}, goals = {}, seconds = {}, setLeft = {}, luck = function() return 0 end,
        eventOf = { [9051] = { title = "Hallow's End", cal = nil } } }
    local _, _, blocked = CP.Score({ e = e, needs = {} }, ctx)
    eq(blocked, true, "not on the calendar")
    ctx.eventOf[9051].cal = { on = true }
    _, _, blocked = CP.Score({ e = e, needs = {} }, ctx)
    eq(blocked, false, "on now")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
