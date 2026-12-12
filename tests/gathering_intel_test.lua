-- 8.2 phase 08: Gathering Intelligence 2.0 (GatheringIntel.lua,
-- GatheringSupply.lua, FishingIntel.lua).
-- Run from the repo root: lua5.1 tests/gathering_intel_test.lua
-- The numbers here are test data, not game facts.
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua",
    "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua", "ProfessionMarket.lua", "ProfessionAlts.lua", "CraftQueue.lua",
    "RecipeSources.lua", "ProfessionPlan.lua", "Workshop.lua", "CraftProjects.lua", "Ascension.lua", "DataLayer.lua",
    "ProfessionMastery.lua", "MaterialPlanner.lua", "CraftOrders.lua", "Economy.lua", "WorldBook.lua", "Resources.lua",
    "Logistics.lua", "RouteOptimizer.lua", "GatheringHeat.lua", "GatheringIntel.lua", "GatheringSupply.lua", "FishingIntel.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local GI, GS, FI = E.GatheringIntel, E.GatheringSupply, E.FishingIntel
print("AetherGuide 8.2 gathering intelligence")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

local function near(a, b, what) assert(math.abs(a - b) < 1e-6, ("%s: %s, expected %s"):format(what, tostring(a), tostring(b))) end

test("the modules load and add their words to /ag resources and /ag fishing", function()
    assert(GI and GS and FI, "loaded")
    eq(type(GI.words.yield), "function", "yield")
    eq(type(GI.words.scarce), "function", "scarce from GatheringSupply")
    eq(type(FI.words.atlas), "function", "atlas")
    eq(E.slashWordsRegisteredTwice.resources, nil, "no second registration of resources")
    eq(E.slashWordsRegisteredTwice.fishing, nil, "no second registration of fishing")
    eq(E:GetSetting("gatherObservations"), false, "learning from gathering starts off")
    eq(E:GetSetting("fishingSessions"), false, "fishing sessions start off")
end)

---------------------------------------------------------------------------
-- 8071 / 8075
---------------------------------------------------------------------------
test("gathers are noted with time, skill and loot; gaps make outings", function()
    local store = {}
    local rec = GI.Note(store, 1429, "Peacebloom", 1000, 40)
    eq(rec.n, 1, "one gather")
    GI.Note(store, 1429, "Peacebloom", 1060, 35)
    GI.Note(store, 1429, "Silverleaf", 1120, 50)
    GI.Note(store, 1429, "Peacebloom", 5000, 60) -- a new outing: the gap isn't timed
    local m = store[1429]
    eq(m.t, 120, "two minutes timed")
    eq(m.g, 2, "two timed gathers")
    eq(m.nodes.Peacebloom.n, 3, "three Peacebloom")
    eq(m.nodes.Peacebloom.skill, 35, "lowest skill kept")
    eq(GI.Note(store, "x", "Peacebloom", 1), nil, "a map must be a number")
    eq(GI.Note(store, 1429, "", 1), nil, "a node needs a name")
    assert(GI.NoteLoot(rec, { [2447] = 2 }), "loot noted")
    GI.NoteLoot(rec, { [2447] = 4, [2452] = 1 })
    eq(GI.NoteLoot(rec, { [2447] = 0 }), false, "nothing looted isn't a sample")
    local y = GI.Yield(rec)
    eq(y.n, 2, "two samples")
    near(y.mean, 3.5, "mean items a node")
    eq(y.lo, 2, "fewest")
    eq(y.hi, 5, "most")
    eq(y.items[1].id, 2447, "most common item first")
    eq(GI.Yield({ n = 3 }), nil, "no loot seen, no yield")
end)

test("caps: zones, nodes and kinds of loot", function()
    local store = {}
    local old = GI.MAX_MAPS
    GI.MAX_MAPS = 2
    GI.Note(store, 1, "A", 10); GI.Note(store, 2, "A", 20); GI.Note(store, 3, "A", 30)
    eq(store[1], nil, "the oldest zone goes")
    assert(store[2] and store[3], "the newer stay")
    GI.MAX_MAPS = old
    local rec = { n = 1 }
    local loot = {}
    for i = 1, GI.MAX_LOOT + 3 do loot[i] = i end
    GI.NoteLoot(rec, loot)
    local n = 0
    for _ in pairs(rec.loot) do n = n + 1 end
    eq(n, GI.MAX_LOOT, "kinds of loot capped")
    assert(rec.loot[GI.MAX_LOOT + 3], "the commonest kinds stay")
end)

test("confidence grows with samples and fades with age, in the shared words", function()
    eq(GI.Confidence(0, 0), 0, "no samples")
    eq(E:ConfidenceLevel(GI.Confidence(25, 3)), "verified", "many fresh samples")
    eq(E:ConfidenceLevel(GI.Confidence(5, 3)), "estimated", "a few")
    eq(E:ConfidenceLevel(GI.Confidence(1, 0)), "unverified", "one")
    eq(E:ConfidenceLevel(GI.Confidence(25, 400)), "unverified", "old notes count for little")
    assert(GI.Confidence(25, 60) < GI.Confidence(25, 10), "older is less sure")
    eq(GI.AgeDays(0, 86400 * 3), 3, "age in days")
    local text = GI.SureText(GI.Confidence(5, 2), 5, 2)
    assert(text:find("Estimated", 1, true) and text:find("5 samples", 1, true), text)
    local store = {}
    for i = 1, 25 do GI.NoteLoot(GI.Note(store, 1, "A", 100 + i), { [1] = 1 }) end
    GI.Note(store, 2, "B", 100)
    local list = GI.Records(store, 200)
    eq(list[1].node, "A", "surest first")
    eq(E:ConfidenceLevel(list[2].c), "unverified", "one gather, no loot")
end)

test("a zone's hourly yield needs enough timed gathering", function()
    local store = {}
    for i = 0, 9 do GI.NoteLoot(GI.Note(store, 1, "A", i * 60), { [1] = 2 }) end
    local p = GI.Predict(store[1], 600)
    eq(p.rate, 9 * 3600 / 540, "nodes an hour from the timed gaps")
    near(p.perGather, 2, "items a node")
    near(p.perHour, p.rate * 2, "items an hour")
    local short = {}
    GI.Note(short, 1, "A", 0); GI.Note(short, 1, "A", 30)
    eq(GI.Rate(short[1]), nil, "half a minute is too little")
    local per, n = GI.PerGatherOf(store, "A", 1)
    near(per, 2, "per gather across zones")
    eq(n, 10, "samples")
    eq(GI.PerGatherOf(store, "Z", 1), nil, "unknown node")
end)

---------------------------------------------------------------------------
-- 8074
---------------------------------------------------------------------------
test("the skill map orders nodes by skill and says what you can gather", function()
    local list = GI.SkillMap({ ["Copper Vein"] = 1, ["Tin Vein"] = 65, Peacebloom = 1, Mageroyal = 50 },
        { Peacebloom = "herb" }, { ore = 70 }, function() return { { map = 1, n = 3 } } end,
        function(n) return n == "Tin Vein" and 66 or nil end, nil)
    eq(#list, 4, "all nodes")
    eq(list[1].skill, 1, "lowest first")
    local by = {}
    for _, r in ipairs(list) do by[r.node] = r end
    eq(by["Tin Vein"].can, true, "70 mining gathers tin")
    eq(by["Tin Vein"].seen, 66, "the skill you gathered it at")
    eq(by.Mageroyal.can, false, "no herbalism")
    eq(by.Mageroyal.have, nil, "no herbalism skill")
    eq(by.Mageroyal.kind, "herb", "kind from the name")
    local ore = GI.SkillMap({ ["Copper Vein"] = 1, Peacebloom = 1 }, {}, { ore = 1 }, nil, nil, "ore")
    eq(#ore, 1, "only ore")
    local ok, why = GI.CanGather("Iron Deposit", { ore = 100 }, { ["Iron Deposit"] = 125 }, {})
    eq(ok, false, "too low")
    assert(why:find("125"), why)
    eq(GI.CanGather("Peacebloom", { ore = 300 }, {}, { Peacebloom = "herb" }), false, "needs herbalism")
    eq(GI.CanGather("Peacebloom", { herb = 1 }, { Peacebloom = 1 }, {}), true, "can")
end)

---------------------------------------------------------------------------
-- 8072
---------------------------------------------------------------------------
test("the route designer groups spots into stops and loops them in order", function()
    local pts = {
        { x = 0.10, y = 0.10, name = "A" }, { x = 0.11, y = 0.12, name = "A" }, { x = 0.12, y = 0.11, name = "B" },
        { x = 0.90, y = 0.10, name = "A" }, { x = 0.50, y = 0.50, name = "B" }, { x = 0.10, y = 0.90, name = "A" },
        { x = 2, y = 0.5, name = "A" }, -- off the map
    }
    local stops = GI.Cluster(pts, 5, 10)
    eq(#stops, 4, "nearby spots make one stop, off-map left out")
    eq(stops[1].n, 3, "busiest first")
    eq(GI.StopLabel(stops[1]), "A ×2, B", "label")
    local plan = GI.Design(stops, 1000, 1000, E.RouteOptimizer.Solve)
    eq(#plan.stops, 4, "every stop")
    eq(plan.stops[1], stops[1], "starts at the busiest")
    local fallback = GI.Design(stops, 1000, 1000, nil)
    assert(plan.yards <= fallback.yards + 1e-6, "never longer than nearest-first")
    assert(plan.yards > 0 and plan.seconds > 0, "length and time")
    eq(#GI.Cluster(pts, 5, 2), 2, "capped")
    eq(GI.Design({}, 1000, 1000).yards, 0, "nothing to route")
end)

test("designed routes are kept, capped, and fall back to your own gathering", function()
    AetherGuideDB.gatherHeat = { [1429] = { ["10:10"] = { n = 4, k = { ["Mithril Deposit"] = 4 } } } }
    E.Gathering = { Nodes = function() return { { 0.5, 0.5, "Peacebloom", "herb" }, { 0.52, 0.5, "Peacebloom", "herb" } } end }
    AetherGuideDB.gatherRoutes = nil
    local r = GI:Make(1429, { "Peacebloom", "Mithril Deposit" })
    assert(r, "made")
    eq(#r.stops, 2, "a data stop and one from your gathering")
    eq(r.mine, true, "says some come from you")
    eq(#GI.Routes(), 1, "kept")
    for _ = 1, GI.MAX_ROUTES + 2 do GI:Make(1429, { "Peacebloom" }) end
    eq(#GI.Routes(), GI.MAX_ROUTES, "capped")
    local none, why = GI:Make(1429, { "Black Lotus" })
    eq(none, nil, "no spots")
    assert(type(why) == "string", "says why")
    eq((GI:Make(nil, { "Peacebloom" })), nil, "no zone")
    eq((GI:Make(1429, {})), nil, "no nodes")
end)

---------------------------------------------------------------------------
-- 8073
---------------------------------------------------------------------------
test("expeditions rank zones by how many wanted things you can gather there", function()
    local rows = {
        { map = 1, low = 10, high = 20, nodes = { Peacebloom = { kind = "herb", n = 30 }, ["Copper Vein"] = { kind = "ore", n = 5 } } },
        { map = 2, low = 10, high = 20, nodes = { Peacebloom = { kind = "herb", n = 80 } } },
        { map = 3, low = 50, high = 60, nodes = { Peacebloom = { kind = "herb", n = 10 }, ["Copper Vein"] = { kind = "ore", n = 9 } } },
        { map = 4, nodes = { ["Iron Deposit"] = { kind = "ore", n = 40 } } },
    }
    local ok = function(n) return n ~= "Iron Deposit" end
    local list = GI.Expedition(rows, { "Peacebloom", "Copper Vein", "Iron Deposit", "mackerel" }, ok,
        { [2] = { ["Raw Slitherskin Mackerel"] = 7 } }, 15)
    eq(list[1].map, 2, "two objectives with a fish, near your level, wins on spots")
    eq(list[1].got[2].kind, "fish", "the fish you caught there")
    eq(list[2].map, 1, "two objectives near your level next")
    eq(list[3].map, 3, "far from your level after")
    for _, r in ipairs(list) do assert(r.map ~= 4, "nothing you can gather") end
end)

---------------------------------------------------------------------------
-- 8078 / 8079 / 8080
---------------------------------------------------------------------------
test("scarcity: what's left after mail, worst supply first", function()
    local kinds = { [1] = {}, [2] = { gather = true }, [3] = { gather = true, auction = true, hold = true }, [4] = {} }
    local list = GS.Scarcity({ { id = 1, short = 5, mailed = 0 }, { id = 2, short = 9, mailed = 2 },
        { id = 3, short = 20, mailed = 0 }, { id = 4, short = 3, mailed = 3 } }, function(id) return kinds[id] end)
    eq(#list, 3, "covered by mail is left out")
    eq(list[1].status, "none", "no source first")
    eq(list[2].status, "thin", "one way")
    eq(list[2].left, 7, "after mail")
    eq(list[3].status, "ok", "several ways; holding doesn't count as a way")
    eq(list[3].n, 2, "two ways")
    assert(GS.ScarceLine(list[1]):find("no way you can use yet", 1, true), "line")
end)

test("bag room: how many more nodes fit", function()
    local fit, sure = GS.Capacity(2, { { id = 1, per = 2, have = 0, slots = 0, stack = 10 } })
    eq(fit, 10, "two slots of ten, two a node")
    eq(sure, true, "stack known")
    local fit2, sure2, Need = GS.Capacity(1, { { id = 1, per = 1, have = 15, slots = 1, stack = 20 },
        { id = 2, per = 0.5 } })
    eq(sure2, false, "an unknown stack is an estimate")
    eq(fit2, 5, "five more fill the open stack; the second item takes the last slot")
    eq(Need(6), 2, "the sixth needs a new stack")
    eq(GS.Capacity(0, { { id = 1, per = 1, stack = 20 } }), 0, "full bags")
    eq(GS.Capacity(5, {}), nil, "nothing known")
    local mix, n = GS.LootMix({ { looted = 2, loot = { [1] = 4 } }, { looted = 2, loot = { [1] = 2, [2] = 2 } }, { n = 1 } })
    eq(n, 4, "samples")
    near(mix[1].per, 1.5, "per gather")
    eq(mix[2].id, 2, "second item")
end)

test("supply chain: an item's nodes and the work to gather it", function()
    local store = { [1] = { nodes = { ["Odd Node"] = { looted = 1, loot = { [99] = 2 } } } } }
    local list = GS.NodesFor(2770, { objects = { "Copper Vein", "Battered Chest" } }, "Copper Ore", { "Copper Vein", "Tin Vein" }, store)
    eq(#list, 1, "objects that are nodes, and the name")
    eq(list[1], "Copper Vein", "the vein")
    local own = GS.NodesFor(99, nil, "Thing", {}, store)
    eq(own[1], "Odd Node", "your own loot shows where it comes from")
    local g, h = GS.Effort(10, 2.5, 40)
    eq(g, 4, "nodes")
    near(h, 0.1, "hours")
    eq(GS.Effort(10, nil, 40), nil, "no yield known")
    local g2, h2 = GS.Effort(3, 1, nil)
    eq(g2, 3, "nodes without a rate")
    eq(h2, nil, "no time without a rate")
end)

test("the slash words answer without errors", function()
    local real, report = print, E.ReportError
    local out, errors = {}, {}
    E.ReportError = function(_, where, err) errors[#errors + 1] = where .. ": " .. tostring(err) end
    print = function(...) out[#out + 1] = table.concat({ ... }, " ") end
    local ok, err = pcall(function()
        GI:Run("records")
        GI:Run("skills")
        GI:Run("routes")
        GI:Run("route")
        GI:Run("expedition")
        GI:Run("scarce")
        GI:Run("supply")
        FI:Run("atlas")
        FI:Run("atlas missing")
        FI:Run("sessions")
        GI:Run("yield Peacebloom")
        GI:Run("space")
        GI:Run("records Peacebloom")
        GI:Run("expedition Peacebloom, Copper Vein")
        GI:Run("expedition go 1")
        GI:Run("route go 1")
        GI:Run("route Elwynn Forest: Peacebloom")
    end)
    print = real
    E.ReportError = report
    assert(ok, err)
    eq(#errors, 0, table.concat(errors, "; "))
    assert(#out > 0, "said something")
    eq(GI:Run("Peacebloom"), false, "a node name goes to Resources.lua")
    eq(FI:Run("Mackerel"), false, "a fish name goes to Economy.lua")
end)

test("with the pack's node data: the skill map and where an item is gathered", function()
    E:RegisterProfessionData({ pack = "t", nodes = { "Copper Vein", "Peacebloom" }, nodeSkill = { ["Copper Vein"] = 1, Peacebloom = 1 },
        sources = { [2770] = { objects = { "Copper Vein" } } }, itemNames = { [2770] = "Copper Ore" } })
    eq(GI.NodeSkills()["Copper Vein"], 1, "the pack's documented skill reaches the engine")
    local real, out = print, {}
    print = function(...) out[#out + 1] = table.concat({ ... }, " ") end
    local ok, err = pcall(function() GI:Run("skills ore") end)
    print = real
    assert(ok, err)
    local found = false
    for _, l in ipairs(out) do if l:find("Copper Vein", 1, true) then found = true end end
    eq(found, true, "Copper Vein on the map")
    eq(GS.Nodes(2770)[1], "Copper Vein", "Copper Ore comes from Copper Vein")
end)

---------------------------------------------------------------------------
-- 8076 / 8077
---------------------------------------------------------------------------
test("the fishing atlas lists species by zone and what's documented but not caught", function()
    local book = { Elwynn = { [1] = { n = 6, lo = 10, hi = 30 }, [2] = { n = 2 } }, Westfall = { [1] = { n = 4, lo = 40, hi = 50 } } }
    local sp = FI.Species(book)
    eq(#sp, 2, "two species")
    eq(sp[1].id, 1, "most caught first")
    eq(sp[1].total, 10, "every zone")
    eq(sp[1].lo, 10, "lowest skill")
    eq(sp[1].hi, 50, "highest skill")
    eq(sp[1].zones[1].zone, "Elwynn", "zone with most first")
    near(sp[1].zones[1].share, 0.75, "share of the zone's catches")
    local doc = FI.Documented({ [1] = { objects = { "School of Fish" } }, [3] = { objects = { "Sagefish School" }, dropZone = "Wetlands" },
        [4] = { objects = { "Copper Vein" } } })
    eq(doc[4], nil, "not a pool")
    local col = FI.Collection(sp, doc)
    eq(col.documented, 2, "documented")
    eq(col.have, 1, "caught one")
    eq(col.missing[1].id, 3, "still to catch")
    eq(#FI.Species({}), 0, "nothing caught")
end)

test("fishing sessions split on zone and gaps, and compare by zone", function()
    local st = { list = {} }
    for i = 0, 5 do FI.Catch(st, "Elwynn", { [1] = 1 }, 1000 + i * 30) end
    local _, closed = FI.Catch(st, "Westfall", { [2] = 1 }, 1200)
    eq(closed.zone, "Elwynn", "a new zone closes the session")
    eq(closed.catches, 6, "six catches")
    for i = 1, 3 do FI.Catch(st, "Westfall", { [2] = 1 }, 1200 + i * 60) end
    local _, gap = FI.Catch(st, "Westfall", { [2] = 1 }, 1380 + FI.GAP + 1)
    eq(gap.catches, 4, "a long gap closes it too")
    eq(FI.Catch(st, "", {}, 1), nil, "no zone")
    local sum = FI.Summary(closed, function() return 100 end)
    near(sum.minutes, 3, "150 seconds between six catches, plus one gap")
    near(sum.perHour, 120, "catches an hour")
    near(sum.valuePerHour, 12000, "worth an hour")
    eq(FI.Summary({ catches = 1, at = 1, last = 1 }), nil, "one catch can't be timed")
    local rows = FI.Compare(st.list, function(id) return id == 1 and 100 or nil end, 2000)
    eq(rows[1].zone, "Elwynn", "most worth an hour first")
    eq(rows[2].unknown, 1, "a fish with no price")
    st.list = {}
    for i = 1, FI.KEEP + 3 do st.cur = { zone = "Z", at = i, last = i + 10, catches = 3, items = {} }; FI.Close(st) end
    eq(#st.list, FI.KEEP, "sessions capped")
    eq(FI.Close({}), nil, "nothing to close")
end)

test("learning from gathering only records when turned on", function()
    AetherGuideDB.gatherObs = {}
    E.MyPins = { Here = function() return 1429, 0.5, 0.5 end }
    local GH = E.GatheringHeat
    GH.pending.g1 = "Peacebloom"
    eq(GH:Done("g1"), true, "the heat map still notes the gather")
    eq(next(AetherGuideDB.gatherObs), nil, "off by default: nothing learned")
    E:SetSetting("gatherObservations", true)
    GH.pending.g2 = "Peacebloom"
    GH:Done("g2")
    eq(AetherGuideDB.gatherObs[1429].nodes.Peacebloom.n, 1, "noted when on")
    assert(GI.pendingLoot, "waiting for its loot")
    GetNumLootItems = function() return 1 end
    GetLootSlotLink = function() return "|cffffffff|Hitem:2447::::|h[Peacebloom]|h|r" end
    GetLootSlotInfo = function() return "icon", "Peacebloom", 3 end
    H.fire("LOOT_OPENED")
    eq(AetherGuideDB.gatherObs[1429].nodes.Peacebloom.items, 3, "its loot counted")
    eq(GI.pendingLoot, nil, "once")
    E:SetSetting("gatherObservations", false)
end)

H.done()
