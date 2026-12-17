-- 9.0 work order 21: gathering and fishing field tools (9181-9190; 9189 is
-- in tests/profession_precision_test.lua with its workshop page).
-- Run from the repo root: lua5.1 tests/field_tools_test.lua
-- The nodes, zones and numbers here are test data, not game facts.
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "Gathering.lua",
    "Alts.lua", "PackData.lua", "AuctionPrices.lua", "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua", "ProfessionMarket.lua",
    "ProfessionAlts.lua", "CraftQueue.lua", "RecipeSources.lua", "ProfessionPlan.lua", "Workshop.lua", "CraftProjects.lua",
    "Ascension.lua", "DataLayer.lua", "ProfessionMastery.lua", "MaterialPlanner.lua", "CraftOrders.lua", "Economy.lua",
    "WorldBook.lua", "Resources.lua", "Logistics.lua", "RouteOptimizer.lua", "RouteProfit.lua", "GatheringHeat.lua",
    "GatheringIntel.lua", "GatheringSupply.lua", "FishingIntel.lua", "GuideReliability.lua", "FieldTools.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local GI, FI, FT, RP, GA = E.GatheringIntel, E.FishingIntel, E.FieldTools, E.RouteProfit, E.Gathering
print("AetherGuide 9.0 gathering and fishing field tools")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

test("the modules load and add their words", function()
    assert(FT and GI and FI and RP and GA, "loaded")
    eq(type(GI.words.dupes), "function", "dupes")
    eq(type(GI.words.export), "function", "export")
    for _, w in ipairs({ "card", "catch", "skill" }) do eq(type(FI.words[w]), "function", w) end
    eq(E:GetSetting("gatheringDetourBudget"), 0, "the detour budget starts at none")
end)

---------------------------------------------------------------------------
-- 9181 N081 seasonality tags
---------------------------------------------------------------------------
test("9181: documented time-dependent resources are tagged; the rest stay ordinary", function()
    local timed = { ["Night Bloom"] = { when = "night", from = 20, to = 6 }, ["Feast Fish"] = { when = "event", text = "during the test fair" } }
    local tag = FT.TimeTag("Night Bloom", timed, 23)
    eq(tag.when, "night"); eq(tag.now, true, "23 is in 20 to 6")
    eq(FT.TimeTag("Night Bloom", timed, 12).now, false, "noon isn't")
    eq(FT.TimeTag("Feast Fish", timed, 12).now, nil, "no hours: can't say")
    eq(FT.TimeTag("Peacebloom", timed, 12), nil, "an ordinary node has no tag")
    local r = FT.RouteTags({ "Peacebloom", "Night Bloom" }, timed, 12)
    eq(#r.tagged, 1); eq(r.ordinary[1], "Peacebloom")
    assert(FT.TagText("Night Bloom", FT.TimeTag("Night Bloom", timed, 12)):find("documented, only at night (not now)", 1, true), "said")
end)

---------------------------------------------------------------------------
-- 9182 N082 effort denominator
---------------------------------------------------------------------------
test("9182: tries, gathers with loot seen and timed seconds are kept so yields compare", function()
    local store = {}
    GI.Attempt(store, 1429, "Peacebloom", 990)
    GI.Note(store, 1429, "Peacebloom", 1000, 40)
    GI.Attempt(store, 1429, "Peacebloom", 1050) -- a try that failed
    GI.Attempt(store, 1429, "Peacebloom", 1055)
    GI.Note(store, 1429, "Peacebloom", 1060, 40)
    local rec = store[1429].nodes.Peacebloom
    GI.NoteLoot(rec, { [2447] = 2 })
    local e = GI.Effort(rec)
    eq(e.attempts, 3, "three tries"); eq(e.gathers, 2, "two gathers"); eq(e.eligible, 1, "one with loot seen")
    eq(e.seconds, 60, "a minute timed for this node"); eq(e.timed, 1)
    eq(e.perEligible, 2, "two a gather with loot seen")
    eq(e.comparable, false, "too little to compare")
    local ok, why = GI.Comparable(e, e)
    eq(ok, false); assert(why:find("timed"), why)
    -- An older note without tries counts its gathers.
    eq(GI.Effort({ n = 4, looted = 4, items = 8 }).attempts, 4, "old notes")
    local big = { n = 10, att = 12, looted = 10, items = 20, t = 600, tg = 9 }
    local eb = GI.Effort(big)
    eq(eb.comparable, true, "enough time and samples")
    eq(eb.perHour, 2 * 9 * 3600 / 600, "items an hour from the timed gathers")
    eq(GI.Comparable(eb, eb), true)
end)

---------------------------------------------------------------------------
-- 9183 N083 fishing location card
---------------------------------------------------------------------------
test("9183: the fishing card labels documented, observed and unknown", function()
    local c = FI.Card("Test Lake", nil, { [1] = { n = 5, lo = 40, hi = 60 }, [2] = { n = 1, lo = 35 } }, { "School of Test Fish" })
    eq(c.skill.label, "observed"); eq(c.skill.value, 35, "the lowest you caught at")
    eq(c.water.label, "unknown"); eq(c.lure.label, "unknown")
    local lines = FI.CardLines(c)
    assert(lines[1]:find("your catches only, not the game's rule", 1, true), lines[1])
    eq(lines[2], "Water: unknown")
    assert(lines[4]:find("School of Test Fish", 1, true), "pools listed")
    c = FI.Card("Test Lake", { skill = 75, water = "lake" }, {}, {})
    eq(c.skill.label, "documented"); eq(c.skill.value, 75); eq(c.water.value, "lake"); eq(c.lure.label, "unknown")
    eq(FI.Card("Nowhere", nil, nil, nil).skill.label, "unknown", "nothing known")
end)

---------------------------------------------------------------------------
-- 9184 N084 catch composition
---------------------------------------------------------------------------
test("9184: catches split into fish, junk and other", function()
    eq(FI.Classify({ quality = 0, name = "Waterlogged Boot" }), "junk")
    eq(FI.Classify({ quality = 1, name = "Raw Test Fish" }), "fish")
    eq(FI.Classify({ quality = 1, name = "Odd Fish", documented = true }), "fish", "documented from pools")
    eq(FI.Classify({ quality = 2, name = "Locked Chest" }), "other")
    local kinds = { [1] = "fish", [2] = "junk", [3] = "other" }
    local c = FI.Composition({ [1] = 6, [2] = 3, [3] = 1 }, function(id) return kinds[id] end)
    eq(c.total, 10); eq(c.fish.n, 6); eq(c.junk.n, 3); eq(c.other.kinds[1], 3)
    eq(FI.CompositionText(c), "fish 60%, junk 30%, other 10%")
    -- Sessions compared by zone carry what they caught.
    local list = { { zone = "Z", at = 0, last = 600, catches = 5, items = { [1] = 4, [2] = 1 } } }
    eq(FI.Compare(list, function() return 1 end, 600)[1].items[2], 1, "the zone keeps its items")
end)

---------------------------------------------------------------------------
-- 9185 N085 fishing skill progression
---------------------------------------------------------------------------
test("9185: points a catch from your sessions, with a warning on few samples", function()
    local st = { list = {} }
    FI.Catch(st, "Lake", { [1] = 1 }, 100, 50, 1429)
    for i = 1, 10 do FI.Catch(st, "Lake", { [1] = 1 }, 100 + i * 20, 50 + math.floor(i / 5), 1429) end
    local s = st.cur
    eq(s.skill0, 50); eq(s.skill1, 52); eq(s.map, 1429, "the map is kept")
    local p = FI.SkillProgress({ s }, 52)
    eq(p.catches, 10, "ten catches after the first reading"); eq(p.points, 2)
    eq(p.perPoint, 5, "five catches a point"); eq(p.few, true, "too few to trust")
    eq(FI.SkillProgress({ s }, 150), nil, "sessions far from your skill don't count")
    eq(FI.SkillProgress({ { catches = 5 } }, 50), nil, "sessions without skill don't count")
    local many = { skill0 = 100, skill1 = 110, skillAt = 1, catches = 101 }
    local p2 = FI.SkillProgress({ many }, 105)
    eq(p2.perPoint, 10); eq(p2.few, false, "enough samples")
end)

---------------------------------------------------------------------------
-- 9186 N086 duplicate spots
---------------------------------------------------------------------------
test("9186: your spots near a documented one merge into it; documented spots stay apart", function()
    local pts = {
        { x = 0.50, y = 0.50, name = "Peacebloom", doc = true },
        { x = 0.51, y = 0.50, name = "Peacebloom", doc = true },   -- close, but documented: kept
        { x = 0.505, y = 0.505, name = "Peacebloom", w = 3 },      -- your square on top of them
        { x = 0.80, y = 0.80, name = "Peacebloom", w = 2 },        -- a new place
        { x = 0.805, y = 0.80, name = "Peacebloom", w = 1 },       -- the same new place again
        { x = 0.50, y = 0.50, name = "Silverleaf", w = 1 },        -- another node: never merged with Peacebloom
    }
    local out, st = FT.Dedupe(pts, 0.02)
    eq(st.documented, 2); eq(st.intoDoc, 1); eq(st.intoObs, 1); eq(st.kept, 2)
    eq(#out, 4, "two documented, one new place, one Silverleaf")
    local docW = 0
    for _, p in ipairs(out) do if p.doc then docW = docW + p.w end end
    eq(docW, 5, "your three gathers counted on the documented spot")
end)

---------------------------------------------------------------------------
-- 9187 N087 route interruption markers
---------------------------------------------------------------------------
test("9187: breaks and missing prices are marked in the loop comparison", function()
    AetherGuideDB.routeProfit = {}
    RP:Step("loop", 1, nil, 1000)
    RP:Step("loop", 2, 1, 1100)
    RP:Step("loop", 3, 2, 1100 + RP.IDLE + 50) -- a break after step 2
    RP:Loot("loop", 999001, 1, 1200 + RP.IDLE)
    local e = RP:Book().loop
    eq(e.seconds, 100 + 50, "the break is left out")
    eq(e.breaks, 1); eq(e.idle, RP.IDLE + 50); eq(e.gapAt[2], 1, "at step 2")
    local m = RP.Markers(e, 1)
    eq(m[1].kind, "downtime"); eq(m[1].steps[1], 2)
    eq(m[2].kind, "missing"); eq(m[3].kind, "short")
    assert(RP.MarkerText(m[1]):find("at steps 2", 1, true), RP.MarkerText(m[1]))
end)

---------------------------------------------------------------------------
-- 9188 N088 detour budget
---------------------------------------------------------------------------
test("9188: optional stops fit a player-set extra travel budget, wanted ones first", function()
    local way = { { 0, 0 }, { 1, 0 } }
    local nodes = {
        { 0.5, 0.10, "Peacebloom", "herb" },   -- about 20 yards extra
        { 0.5, 0.22, "Silverleaf", "herb" },   -- about 92 extra
        { 0.5, 0.40, "Earthroot", "herb" },    -- about 280 extra
    }
    local list, left = GA.Budget(nodes, way, 1000, 1000, 150)
    eq(#list, 2, "the two that fit"); eq(left, 0, "the far one was past the budget anyway")
    eq(list[1].name, "Peacebloom", "cheapest first")
    list = GA.Budget(nodes, way, 1000, 1000, 110, { Silverleaf = true })
    eq(list[1].name, "Silverleaf", "what your plans want comes first")
    eq(#list, 1, "and the budget is spent");
    eq(#GA.Budget(nodes, way, 1000, 1000, 0), 0, "no budget, no extra stops")
end)

---------------------------------------------------------------------------
-- 9190 N090 field observation export
---------------------------------------------------------------------------
test("9190: the export has map IDs, times and builds, and no names", function()
    local gather = { [1429] = { nodes = { ["Peacebloom"] = { n = 3, att = 4, looted = 2, items = 5, first = 86400, last = 90000,
        loot = { [2447] = 5 }, t = 60, tg = 1 } } }, [12] = { nodes = { Silverleaf = { n = 1, first = 1, last = 1 } } } }
    local fish = { { zone = "Test Lake", map = 1429, at = 86400, last = 87000, catches = 4, items = { [1] = 3, [2] = 1 }, skill0 = 50, skill1 = 51 } }
    local lines = FT.ExportLines({ gather = gather, fish = fish, map = 1429, client = "1.16.1.999", addon = "9.0.0",
        sanitize = function(s) return (s:gsub("Myname", "<player>")) end })
    assert(lines[1]:find("AetherGuide 9.0.0", 1, true) and lines[1]:find("client 1.16.1.999", 1, true), "builds in the header")
    eq(#lines, 3, "one node note and one session on that map")
    assert(lines[2]:find("kind=gather map=1429 node=Peacebloom n=3 att=4", 1, true), lines[2])
    assert(lines[2]:find("first=1970-01-02T00:00Z", 1, true), "a UTC time")
    assert(lines[2]:find("loot=2447:5", 1, true), "items by id")
    assert(lines[3]:find("kind=fish map=1429 zone=Test%20Lake catches=4", 1, true), lines[3])
    local only = FT.ExportLines({ gather = gather, fish = { { zone = "Myname's pond", catches = 2, items = {} } }, kinds = { fish = true },
        sanitize = function(s) return (s:gsub("Myname", "<player>")) end })
    eq(#only, 2, "fishing only")
    assert(not only[2]:find("Myname", 1, true), "a name in free text is taken out")
end)

H.done()
