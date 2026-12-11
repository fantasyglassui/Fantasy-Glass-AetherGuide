-- 8.0 phase 03, advanced route intelligence: RouteOptimizer.lua (8021, 8022),
-- RouteKnowledge.lua (8023, 8024, 8028, 8030) and RouteAnalysis.lua (8025,
-- 8026, 8027, 8029), and what they add to Travel.lua and Itinerary.lua.
-- Run from the repo root: lua5.1 tests/route_intelligence_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DataLayer.lua", "ReferenceManifest.lua", "ReferenceWorld.lua",
    "Helpers.lua", "TerrainNavigation.lua", "Guidance.lua", "BoatTimes.lua", "Pace.lua", "Travelling.lua", "QuestLogTidy.lua",
    "RouteAhead.lua", "MyPins.lua", "Landmarks.lua", "Itinerary.lua", "ZoneLevels.lua", "Water.lua",
    "RouteOptimizer.lua", "RouteKnowledge.lua", "RouteAnalysis.lua" })
local test, eq, Engine, player, fire = H.test, H.eq, H.Engine, H.player, H.fire
local RO, RK, RA, IT, T = Engine.RouteOptimizer, Engine.RouteKnowledge, Engine.RouteAnalysis, Engine.Itinerary, Engine.Travel
print("AetherGuide route intelligence (8.0 phase 03)")

-- A clock the tests move by hand, and one made-up boat (dock A at 100,100; B at 900,900 yards).
local clock = 0
GetTime = function() return clock end
time = time or os.time
Engine.Travel.SHIPS = { { kind = "boat", a = { map = 1429, x = 0.1, y = 0.1, name = "Here" }, b = { map = 1429, x = 0.9, y = 0.9, name = "There" } } }

local said = {}
Engine.Print = function(_, text) said[#said + 1] = tostring(text) end
local printed = {}
local realPrint = print
local function Capture(fn)
    printed, said = {}, {}
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end; printed[#printed + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn)
    print = realPrint
    if not ok then error(err, 2) end
    local all = {}
    for _, s in ipairs(said) do all[#all + 1] = s end
    for _, s in ipairs(printed) do all[#all + 1] = s end
    return table.concat(all, "\n")
end
local function has(text, part) assert(text:find(part, 1, true), ("%q not in:\n%s"):format(part, text)) end

-- Every order of n stops, the slow way, to check the fast ones.
local function Brute(n, cost)
    local best, bestO
    local used, o = {}, {}
    local function Go(k)
        if k > n then
            local t = RO.Total(o, cost)
            if not best or t < best then best = t; bestO = { unpack(o) } end
            return
        end
        for j = 1, n do if not used[j] then used[j] = true; o[k] = j; Go(k + 1); used[j] = false end end
    end
    Go(1)
    return bestO, best
end

local function Matrix(n, seed)
    math.randomseed(seed)
    local m = {}
    for i = 0, n do m[i] = {}; for j = 1, n do m[i][j] = math.random(10, 500) end end
    return function(i, j) return m[i][j] end
end

local function IsPermutation(o, n)
    if #o ~= n then return false end
    local seen = {}
    for _, v in ipairs(o) do if seen[v] or v < 1 or v > n then return false end; seen[v] = true end
    return true
end

---------------------------------------------------------------------------
-- 8021: the order of several stops
---------------------------------------------------------------------------
test("8021: few stops are ordered exactly, even when times differ each way", function()
    for seed = 1, 6 do
        local cost = Matrix(6, seed)
        local o, t, how = RO.Solve(6, cost)
        local _, bt = Brute(6, cost)
        eq(how, "exact", "how"); assert(IsPermutation(o, 6), "every stop once")
        eq(t, bt, "the quickest order (seed " .. seed .. ")")
        eq(RO.Total(o, cost), t, "total matches the order")
    end
    local o, t = RO.Exact(0, function() return 1 end)
    eq(#o, 0, "no stops"); eq(t, 0, "nothing to do")
    o = RO.Exact(1, function() return 5 end)
    eq(o[1], 1, "one stop")
end)

test("8021: many stops: insertion then improvement, never worse than going to the nearest first", function()
    for seed = 1, 4 do
        local n = 11
        local cost = Matrix(n, seed * 7)
        local o, t, how = RO.Solve(n, cost)
        eq(how, "improved", "how")
        assert(IsPermutation(o, n), "every stop once")
        local simple, st = IT.SimpleOrder(n, cost)
        assert(t <= st + 0.01, ("%d against the simple %d"):format(t, st))
        assert(IsPermutation(simple, n), "the old order still works")
    end
    -- An unknown way counts as very long, never as nothing.
    local o = RO.Solve(3, function(i, j) if i == 0 and j == 2 then return nil end return 10 end)
    assert(o[1] ~= 2, "the stop with no way from here isn't first")
end)

test("8021: in the background the order comes a step a frame (E:AddJob)", function()
    local cost = Matrix(10, 99)
    local got
    RO:SolveLater(10, cost, function(o, t, how) got = { o = o, t = t, how = how } end)
    local frames = 0
    while not got and frames < 500 do Engine:RunJobsOnce(0.016); frames = frames + 1 end
    assert(got, "finished")
    assert(frames > 1, "spread over frames: " .. frames)
    local o2, t2 = RO.Solve(10, cost)
    eq(got.t, t2, "same answer as all at once")
    local small
    RO:SolveLater(4, Matrix(4, 3), function(o, t, how) small = how end)
    for _ = 1, 5 do Engine:RunJobsOnce(0.016) end
    eq(small, "exact", "few stops: exact")
end)

---------------------------------------------------------------------------
-- 8022: quests as stops, and rebuilding when they change
---------------------------------------------------------------------------
local function MakeStop(q, e) return { name = (e and e.complete and "Hand in " or "") .. q, questId = q, questDone = e and e.complete or nil, map = 1429, x = 0.1 * (q % 9), y = 0.5 } end

test("8022: what changes when quests change", function()
    local stops = { { name = "inn", map = 1, x = 0, y = 0 }, MakeStop(1), MakeStop(2), MakeStop(3) }
    local log = { { questID = 2, complete = true }, { questID = 3 }, { questID = 4 }, { questID = 5 } }
    local function done(q) return q == 1 end
    local ch = RO.Changes(stops, log, done, false, MakeStop, 0)
    eq(#ch.remove, 1, "quest 1 handed in"); eq(ch.remove[1], 2, "its stop")
    assert(ch.swap[3] and ch.swap[3].questDone, "quest 2 now goes to its hand-in")
    eq(#ch.add, 0, "not following the log: nothing added")
    ch = RO.Changes(stops, log, done, true, MakeStop, 1)
    eq(#ch.add, 2, "room for one plus the one that went")
    ch = RO.Changes(stops, {}, function() return false end, false, MakeStop, 0)
    eq(#ch.remove, 3, "dropped quests go; the inn stays")
    eq(ch.remove[1], 4, "highest index first, so removing is safe")
end)

test("8022: the trip rebuilds a few seconds after quest changes, once", function()
    AetherGuideCharDB.trip = { stops = { MakeStop(11), MakeStop(12) }, fromQuests = true }
    local log = { { questID = 12, complete = true, title = "Twelve" }, { questID = 13, title = "Thirteen" } }
    local realLog = RO.LogQuests
    RO.LogQuests = function() return log end
    local realStop = RO.QuestStop
    RO.QuestStop = MakeStop
    local out = Capture(function()
        fire("QUEST_TURNED_IN", 11)
        fire("QUEST_ACCEPTED", 13)
        assert(RO.dirty, "waiting")
        Engine:RunNavigationTasks(1)
        eq(#AetherGuideCharDB.trip.stops, 2, "not yet: changes are gathered first")
        clock = clock + 10
        Engine:RunNavigationTasks(2)
        for _ = 1, 50 do Engine:RunJobsOnce(0.016) end
    end)
    RO.LogQuests, RO.QuestStop = realLog, realStop
    eq(RO.dirty, nil, "done")
    local stops = AetherGuideCharDB.trip.stops
    eq(#stops, 2, "one went, one came")
    local ids = {}
    for _, s in ipairs(stops) do ids[s.questId] = s end
    assert(not ids[11], "handed in: gone"); assert(ids[12] and ids[12].questDone, "ready: hand-in"); assert(ids[13], "new quest added")
    has(out, "Your trip changed with your quests")
end)

test("8022: a quest's place comes from the guide, then the game, then the shared records", function()
    Engine:RegisterEntitySource("routeTest", { kinds = { quest = true }, trust = 0.9,
        get = function(_, id) if id == 501 then return { name = "Far", map = 1433, x = 40, y = 60 } end end })
    Engine:ForgetEntities()
    local p = RO.QuestPlace(501, false)
    eq(p.from, "records", "from the records"); eq(p.map, 1433, "map"); eq(p.x, 0.4, "x")
    eq(RO.QuestPlace(502, false), nil, "nowhere known: left out, never made up")
    C_QuestLog.GetNextWaypoint = function(q) if q == 502 then return 1429, 0.3, 0.3 end end
    eq(RO.QuestPlace(502, false).from, "game", "the game's waypoint")
    C_QuestLog.GetNextWaypoint = nil
    local stop = RO.QuestStop(501, { title = "Far", complete = false })
    eq(stop.name, "Far", "named"); eq(stop.questId, 501, "tied to the quest")
end)

test("8022: /ag trip add quests puts the log on the trip", function()
    AetherGuideCharDB.trip = { stops = {} }
    local realLog = RO.LogQuests
    RO.LogQuests = function() return { { questID = 501, title = "Far" }, { questID = 999, title = "Nowhere" } } end
    local out = Capture(function() Engine.slashCommands.trip.fn("add quests") end)
    RO.LogQuests = realLog
    has(out, "Added 1 of your quests"); has(out, "1 quests have no known place")
    eq(AetherGuideCharDB.trip.fromQuests, true, "follows the log now")
    eq(AetherGuideCharDB.trip.stops[1].questId, 501, "the stop")
    Capture(function() Engine.slashCommands.trip.fn("clear") end)
    eq(AetherGuideCharDB.trip.fromQuests, nil, "clearing stops following")
end)

---------------------------------------------------------------------------
-- The planner: times per leg, how sure, and the hooks
---------------------------------------------------------------------------
local A, B = { cont = 0, x = 0, y = 0 }, { cont = 0, x = 10000, y = 0 }
local taxiA = { id = 1, name = "Alpha, Somewhere", cont = 0, x = 100, y = 0 }
local taxiB = { id = 2, name = "Beta, Elsewhere", cont = 0, x = 9900, y = 0 }

test("the planner gives each leg its time and how sure it is", function()
    local plan = T:Plan(A, B, { taxi = { taxiA, taxiB }, ships = {}, speed = 7 })
    assert(plan, "flying wins")
    local sum = 0
    for _, leg in ipairs(plan.legs) do assert(leg.seconds and leg.seconds >= 0, "seconds"); sum = sum + leg.seconds; assert(leg.conf, "confidence") end
    assert(math.abs(sum - plan.cost) < 0.01, "legs add up")
    eq(plan.legs[2].kind, "fly", "the flight"); eq(plan.legs[2].source, "guess", "a guess from the straight line")
    eq(Engine:ConfidenceLevel(plan.conf), "estimated", "an estimate overall")
end)

test("8023: learned flight times replace the guess; walking slows to what you really take", function()
    local ctx = { taxi = { taxiA, taxiB }, ships = {}, speed = 7,
        flySeconds = function(from, to) if from.name == "Alpha, Somewhere" then return 100, 0.9, "learned" end end }
    local plan = T:Plan(A, B, ctx)
    eq(plan.legs[2].seconds, 100, "your time"); eq(plan.legs[2].source, "learned", "source")
    local slow = T:Plan(A, B, { taxi = { taxiA, taxiB }, ships = {}, speed = 7, walkFactor = function() return 2 end })
    assert(math.abs(slow.walkCost - 10000 / 3.5) < 0.01, "walking at half the straight-line speed")
    local bad = T:Plan(A, B, { taxi = { taxiA, taxiB }, ships = {}, speed = 7, walkFactor = function() return 50 end })
    assert(math.abs(bad.walkCost - 10000 / 7) < 0.01, "a silly factor is ignored")
    local broken = T:Plan(A, B, { taxi = { taxiA, taxiB }, ships = {}, speed = 7, flySeconds = function() error("boom") end })
    assert(broken, "a failing hook doesn't stop the plan")
end)

test("8023: times are learned only with the setting on, and only agreeing ones are trusted", function()
    eq(Engine:GetSetting("routeLearning"), false, "off by default")
    eq(RK:AddTime("fly:a>b", 100), false, "nothing recorded while off")
    eq(AetherGuideDB.routeTimes and AetherGuideDB.routeTimes["fly:a>b"], nil, "nothing saved")
    Engine:SetSetting("routeLearning", true)
    RK:AddTime("fly:a>b", 100)
    eq(RK:Time("fly:a>b"), nil, "one time isn't enough")
    RK:AddTime("fly:a>b", 104)
    local s, c, n = RK:Time("fly:a>b")
    eq(s, 102, "the middle"); eq(Engine:ConfidenceLevel(c), "verified", "two that agree"); eq(n, 2, "count")
    RK:AddTime("fly:c>d", 100); RK:AddTime("fly:c>d", 300)
    local _, c2 = RK:Time("fly:c>d")
    eq(Engine:ConfidenceLevel(c2), "estimated", "scattered times: an estimate")
    for i = 1, 9 do RK:AddTime("fly:a>b", 100 + i) end
    eq(#AetherGuideDB.routeTimes["fly:a>b"].s, RK.SAMPLES, "only the newest kept")
    for i = 1, RK.MAX_LEGS + 5 do AetherGuideDB.routeTimes["x" .. i] = { s = { 1 }, at = i } end
    RK:AddTime("fly:a>b", 101)
    local count = 0
    for _ in pairs(AetherGuideDB.routeTimes) do count = count + 1 end
    eq(count, RK.MAX_LEGS, "capped")
    assert(AetherGuideDB.routeTimes["fly:a>b"], "the newest stays")
end)

test("8023: a flight timed once before counts as an estimate; flights you land from are timed", function()
    AetherGuideDB.flightTimes = { ["Gamma>Delta"] = 77 }
    local s, c, why = RK:FlySeconds("Gamma", "Delta")
    eq(s, 77, "timed once"); eq(why, "timed", "source"); eq(Engine:ConfidenceLevel(c), "estimated", "estimate")
    eq(RK:FlySeconds("Nowhere", "Else"), nil, "unknown")
    local TV = Engine.Travelling
    clock = 1000
    TV:StartFlight("Gamma", "Delta"); clock = 1090; TV:Landed()
    TV:StartFlight("Gamma", "Delta"); clock = 1182; TV:Landed()
    local s2, _, why2 = RK:FlySeconds("Gamma", "Delta")
    eq(why2, "learned", "now learned"); eq(s2, 91, "the middle of 90 and 92")
end)

test("8024: a boat leg waits for the next sailing when the sailings are known, and says it's an estimate", function()
    local BT = Engine.BoatTimes
    local dock = { cont = 0, x = 100, y = 100 }
    eq(RK:ShipSeconds({}, dock, 0), nil, "nothing known: the old guess stays")
    local G = Engine.Guidance
    local st = G.ServerTime
    G.ServerTime = function() return 10000 end
    Engine:SetSetting("routeLearning", false) -- these are sailings seen, not rides
    BT:Record("1a", 10000 - 700); BT:Record("1a", 10000 - 100)
    Engine:SetSetting("routeLearning", true)
    local secs, conf, why, wait = RK:ShipSeconds({}, dock, 0)
    eq(wait, 500, "the next one in 500 s"); eq(why, "departure", "source")
    eq(secs, 500 + T.constants.SHIP_COST, "wait plus the ride")
    eq(Engine:ConfidenceLevel(conf), "unverified", "an unknown ride keeps it unsure")
    local secs2, _, _, wait2 = RK:ShipSeconds({}, dock, 300)
    eq(wait2, 200, "arriving later: a shorter wait")
    G.ServerTime = st
    assert(Engine:ConfidenceLevel(select(2, RK:Departure(BT:Dock("1a"), 0))) ~= "verified", "a sailing is never more than an estimate")
end)

---------------------------------------------------------------------------
-- 8030: your own routes
---------------------------------------------------------------------------
test("8030: a journey you finish is kept with the way you went; fights and time away aren't", function()
    AetherGuideDB.routeJourneys = nil
    local R = Engine.ReferenceWorld
    local realPoint, realMe = R.PlayerPoint, T.PlayerWorld
    local pos = { cont = 0, x = 0, y = 0 }
    T.PlayerWorld = function() return { cont = pos.cont, x = pos.x, y = pos.y } end
    R.PlayerPoint = function() return 1429, pos.x / 1000, pos.y / 1000 end
    T.PlayerWorld = function() return { cont = pos.cont, x = pos.x, y = pos.y } end
    R.PlayerPoint = function() return 1429, pos.x / 1000, pos.y / 1000 end
    eq(RK:StartJourney(1429, 0.1, 0.0, 0), nil, "too close to time")
    RK:StartJourney(1429, 0.9, 0.0, 0)
    assert(RK.journey, "far enough to time")
    local realGoal = RK.Goal
    RK.Goal = function() return 1429, 0.9, 0.0 end
    for i = 1, 6 do pos.x = math.min(900, i * 160); RK:Tick(i * 20) end
    RK.Goal = realGoal
    T.PlayerWorld, R.PlayerPoint = realMe, realPoint
    eq(RK.journey, nil, "arrived")
    local mine = RK:Personal(1429, 0.0, 0.0, 1429, 0.9, 0.0)
    eq(#mine, 1, "one way known"); eq(mine[1].way, "walk", "on foot"); eq(mine[1].seconds, 120, "two minutes")
    eq(Engine:ConfidenceLevel(mine[1].conf), "estimated", "once: an estimate")
    assert(RK:Time(RK.WalkKey(0)) == nil, "one walk isn't enough to learn a factor")
    -- A journey that was mostly a fight isn't kept.
    RK.journey = { target = "t", goal = { cont = 0, x = 0, y = 0 }, from = "f", start = 0, legs = { { kind = "walk" } }, fight = 50, walkOnly = false }
    eq(RK:EndJourney(100), nil, "too much fighting")
end)

test("8030: ways are named in plain words, and the quickest of yours comes first", function()
    eq(RK.WayKey({ { kind = "walk" }, { kind = "fly", from = "A, x", to = "B, y" }, { kind = "jump" } }), "walk;fly:A, x>B, y;jump", "key")
    local words = RK.WayWords("walk;fly:Alpha, Somewhere>Beta, Elsewhere;jump")
    has(words, "on foot"); has(words, "fly Alpha to Beta"); has(words, "Hearthstone or portal")
    local db = { ["a>b|walk"] = { s = { 300, 310 }, way = "walk" }, ["a>b|fly:X>Y"] = { s = { 120 }, way = "fly:X>Y" }, ["a>c|walk"] = { s = { 5 }, way = "walk" } }
    local list = RK.PersonalFrom(db, "a", "b")
    eq(#list, 2, "only from a to b"); eq(list[1].way, "fly:X>Y", "quickest first")
    eq(Engine:ConfidenceLevel(list[2].conf), "verified", "two that agree")
    local legs = {}
    RK.AddLeg(legs, { kind = "walk" }); RK.AddLeg(legs, { kind = "walk" }); RK.AddLeg(legs, { kind = "fly", from = 1, to = 2 }); RK.AddLeg(legs, { kind = "fly", from = 1, to = 2 })
    eq(#legs, 2, "repeats merge")
end)

---------------------------------------------------------------------------
-- 8028: contested places
---------------------------------------------------------------------------
test("8028: several enemy players or a fight mark a place, only with the setting on", function()
    local guids = {}
    UnitIsPlayer = function(u) return u ~= "npc" end
    UnitIsEnemy = function(_, u) return u ~= "friend" end
    UnitGUID = function(u) return guids[u] end
    eq(Engine:GetSetting("routeCongestion"), false, "off by default")
    eq(RK:Note("enemies", 3), nil, "nothing noted while off")
    Engine:SetSetting("routeCongestion", true)
    RK:Refresh()
    for i = 1, 3 do guids["nameplate" .. i] = "Player-" .. i; fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
    local spots = AetherGuideCharDB.routeBusy
    local n = 0
    for _, e in pairs(spots or {}) do n = n + 1; eq(e.most, 3, "three enemies"); eq(e.n, 1, "once") end
    eq(n, 1, "one place")
    guids.friend = "Player-f"; fire("NAME_PLATE_UNIT_ADDED", "friend")
    RK.lastNoted = {}
    fire("PLAYER_REGEN_DISABLED")
    for _, e in pairs(spots) do eq(e.fights, 1, "a fight with enemy players near"); eq(e.n, 2, "twice") end
    RK.lastNoted = {}
    for i = 1, RK.MAX_SPOTS + 10 do RK.NoteSpot(spots, 1429, (i % 10) / 10 + 0.01, math.floor(i / 10) / 10 + 0.01, nil, "enemies", 3, i) end
    local count = 0
    for _ in pairs(spots) do count = count + 1 end
    assert(count <= RK.MAX_SPOTS, "capped: " .. count)
    Engine:SetSetting("routeCongestion", false); RK:Refresh()
    UnitIsPlayer, UnitIsEnemy, UnitGUID = nil, nil, nil
    AetherGuideCharDB.routeBusy = nil
end)

test("8028: a contested place near the way on foot is mentioned; old or far ones aren't", function()
    local now = 100 * 86400
    local db = {
        near = { map = 1429, x = 0.5, y = 0.1, cont = 0, wx = 500, wy = 100, n = 2, fights = 0, most = 3, at = now - 86400 },
        far = { map = 1429, x = 0.5, y = 0.9, cont = 0, wx = 500, wy = 900, n = 5, fights = 2, most = 3, at = now },
        old = { map = 1429, x = 0.5, y = 0.1, cont = 0, wx = 510, wy = 100, n = 5, fights = 2, most = 3, at = now - 90 * 86400 },
        once = { map = 1429, x = 0.5, y = 0.1, cont = 0, wx = 520, wy = 100, n = 1, fights = 0, most = 3, at = now },
    }
    local list = RK.BusyAlong(db, { { { cont = 0, x = 0, y = 0 }, { cont = 0, x = 1000, y = 0 } } }, now)
    eq(#list, 1, "only the recent, repeated one near the way"); eq(list[1], db.near, "that one")
    has(RK.SpotWords(db.near, now), "several enemy players seen 2 times, last yesterday")
    has(RK.SpotWords(db.far, now), "attacked by enemy players 2 times, last today")
    eq(RK.SegmentYards({ cont = 1, x = 0, y = 0 }, { cont = 0, x = 0, y = 0 }, { cont = 0, x = 1, y = 0 }), nil, "another continent")
end)

---------------------------------------------------------------------------
-- 8025: movement speed
---------------------------------------------------------------------------
test("8025: a faster way on foot counts after half a minute; a short sprint doesn't", function()
    RA.run.kind = nil
    local foot = { kind = "foot" }
    eq(RA.SpeedSample(foot, 9.8, 0, 7), nil, "just started")
    eq(RA.SpeedSample(foot, 9.8, 10, 7), nil, "a sprint")
    local what, v = RA.SpeedSample(foot, 9.8, 31, 7)
    eq(what, "form", "kept up"); eq(v, 9.8, "speed")
    RA.run.kind = nil
    RA.SpeedSample(foot, 7, 0, 7)
    eq(RA.SpeedSample(foot, 7, 40, 7), nil, "normal running isn't news")
    RA.run.kind = nil
    RA.SpeedSample({ kind = "swim" }, 4.7, 0, 7)
    eq(RA.SpeedSample({ kind = "swim" }, 4.7, 6, 7), "swim", "swimming")
    eq(RA.SpeedSample({ kind = "skip" }, 20, 100, 7), nil, "mounted or flying: Travel.lua's job")
end)

test("8025: the planner moves at the fastest you have; /ag route speed says so", function()
    AetherGuideCharDB.travel = AetherGuideCharDB.travel or {}
    AetherGuideCharDB.travel.formSpeed = 9.8
    AetherGuideCharDB.travel.mountSpeed = nil
    local ctx = T:Context()
    eq(ctx.speed, 9.8, "faster than running")
    AetherGuideCharDB.travel.mountSpeed = 14
    eq(T:Context().speed, 14, "the mount wins")
    local out = Capture(function() Engine.slashCommands.route.fn("speed") end)
    has(out, "Riding: 100% faster than running"); has(out, "Fastest on foot: 40% faster")
    AetherGuideCharDB.travel.mountSpeed = nil
    out = Capture(function() Engine.slashCommands.route.fn("speed") end)
    has(out, "no mount seen on this character yet")
    AetherGuideCharDB.travel.formSpeed = nil
end)

---------------------------------------------------------------------------
-- 8026: what you're missing
---------------------------------------------------------------------------
test("8026: a flight path you haven't learned, a zone above you, no mount, the Hearthstone soon", function()
    local ctx = { taxi = {}, ships = {}, speed = 7 }
    local allCtx = { taxi = { taxiA, taxiB }, ships = {}, speed = 7, flightEdges = { [1] = { [2] = { seconds = 330, copper = 50 } } }, ignoreMoney = true }
    local facts = { start = A, goal = B, plan = nil, ctx = ctx, walkCost = 10000 / 7, allCtx = allCtx, known = { [1] = true },
        money = 1000, otherShips = {}, range = { 30, 40 }, level = 20, zone = "Badlands", mounted = false,
        hearthSpot = { cont = 0, x = 9990, y = 0, name = "Beta" }, hearthLeft = 120 }
    local list = RA.Access(T, facts)
    local kinds = {}
    for _, a in ipairs(list) do kinds[a.kind] = a end
    assert(kinds.flight, "learn the flight path"); has(kinds.flight.text, "Beta")
    assert(kinds.level, "zone above you"); has(kinds.level.text, "levels 30-40; you're level 20")
    assert(kinds.mount, "no mount"); assert(kinds.hearth, "hearth soon"); has(kinds.hearth.text, "ready in")
    eq(list[1].kind, "hearth", "the biggest saving first")
    facts.known[2] = true; facts.money = 10
    kinds = {}
    for _, a in ipairs(RA.Access(T, facts)) do kinds[a.kind] = a end
    assert(not kinds.flight and kinds.money, "known, but can't pay")
    facts.mounted, facts.level, facts.hearthLeft, facts.allCtx = true, 35, 0, nil
    eq(#RA.Access(T, facts), 0, "nothing missing")
end)

test("8026: no way across: the other faction's boat is named as the reason", function()
    local far = { cont = 1, x = 500, y = 500 }
    local other = { { kind = "boat", other = true, a = { cont = 0, x = 50, y = 0, name = "Dock" }, b = { cont = 1, x = 400, y = 500, name = "Far dock" } } }
    local facts = { start = A, goal = far, plan = nil, ctx = { taxi = {}, ships = {}, speed = 7 }, walkCost = math.huge, known = {}, otherShips = other, mounted = true }
    local list = RA.Access(T, facts)
    eq(list[1].kind, "noway", "no way"); has(list[1].text, "other faction's boat")
    facts.otherShips = {}
    has(RA.Access(T, facts)[1].text, "No way from here to there is known yet")
end)

---------------------------------------------------------------------------
-- 8027: there and back
---------------------------------------------------------------------------
test("8027: going and coming back are timed apart, and the difference is explained", function()
    local home = { cont = 0, x = 0, y = 0, name = "Home, Town" }
    local ctx = { taxi = {}, ships = {}, speed = 7, hearth = home }
    local r = RA.BothWays(T, { cont = 0, x = 200, y = 0 }, { cont = 0, x = 6000, y = 0 }, ctx)
    assert(r.back.cost < r.there.cost, "back is quicker")
    has(r.lines[2], "Hearthstone to Home"); has(r.lines[3], "your Hearthstone takes you home")
    -- Used going there: not ready for the way back.
    local r2 = RA.BothWays(T, { cont = 0, x = 6000, y = 0 }, { cont = 0, x = 0, y = 0 }, ctx)
    has(r2.lines[1], "Hearthstone"); eq(r2.back.plan, nil, "back on foot")
    has(r2.lines[3], "your Hearthstone is used on the way there")
    local r3 = RA.BothWays(T, A, { cont = 5, x = 0, y = 0 }, { taxi = {}, ships = {}, speed = 7 })
    has(r3.lines[1], "no way known")
end)

---------------------------------------------------------------------------
-- 8029: the ground
---------------------------------------------------------------------------
-- A 4x4 map: the middle column (x 0.5-0.75) is a lake, as in tests/water_test.lua.
local FULL, ALL_WAYS = "P//", "FVV"
local function cell(wet) return FULL .. ALL_WAYS .. (wet and "1" or "0") .. "A" .. ("A"):rep(16) end
local cells = {}
for j = 0, 3 do for i = 0, 3 do cells[#cells + 1] = cell(i == 2) end end
Engine.ReferenceWorld:RegisterTerrain(1429, 4, { 0, 0, 1000, 1000 }, table.concat(cells))

test("8029: the way on foot is measured on the terrain data in the background", function()
    local got
    RA:Terrain(1429, 0.1, 0.1, 0.1, 0.9, function(r) got = r end)
    for _ = 1, 200 do if got then break end; Engine:RunJobsOnce(0.016) end
    assert(got, "measured"); assert(got.around, "a dry way"); eq(got.water, false, "no water on the way")
    local lake
    RA:Terrain(1429, 0.1, 0.1, 0.9, 0.1, function(r) lake = r end)
    for _ = 1, 200 do if lake then break end; Engine:RunJobsOnce(0.016) end
    assert(lake, "measured"); eq(lake.water, true, "crosses the lake"); eq(lake.around, nil, "no dry way round")
    has(RA.TerrainWords(lake, 67), "you'll swim part of it, at 67% of running speed")
    has(RA.TerrainWords(lake), "slower than running")
    local none
    RA:Terrain(4242, 0.1, 0.1, 0.5, 0.5, function(r) none = r end)
    has(RA.TerrainWords(none), "No terrain data for this map")
    has(RA.TerrainWords({ straight = 100, around = 300, water = false }), "3.0 times the straight line")
    has(RA.TerrainWords({ straight = 100, around = 400, water = true }), "Swimming straight across is shorter")
    eq(RA.TerrainWords({ straight = 100, around = 105, water = false }), nil, "nearly straight: nothing to say")
end)

---------------------------------------------------------------------------
-- /ag route and the line under the step
---------------------------------------------------------------------------
test("/ag route shows each leg with how sure it is, and its sub-commands work", function()
    local g = H.newGuide({ H.at("TRAVEL", { x = 90, y = 10 }) })
    Engine:SelectGuide(g.id)
    player.x, player.y = 0.1, 0.1
    local out = Capture(function() Engine.slashCommands.route.fn("") end)
    assert(out:find("Running there is quickest", 1, true) or out:find("The way to your step", 1, true), out)
    has(out, "Estimated")
    out = Capture(function() Engine.slashCommands.route.fn("back") end)
    has(out, "There: about"); has(out, "Back: about")
    out = Capture(function() Engine.slashCommands.route.fn("learn") end)
    has(out, "Learning your travel times is on")
    out = Capture(function() Engine.slashCommands.route.fn("learn off") end)
    has(out, "Learn my travel times: off.")
    eq(Engine:GetSetting("routeLearning"), false, "switched off")
    out = Capture(function() Engine.slashCommands.route.fn("busy") end)
    has(out, "No contested places noted")
    out = Capture(function() Engine.slashCommands.route.fn("mine") end)
    has(out, "Your own routes")
    out = Capture(function() Engine.slashCommands.route.fn("learn clear") end)
    eq(AetherGuideDB.routeTimes, nil, "forgotten"); eq(AetherGuideDB.routeJourneys, nil, "forgotten")
    out = Capture(function() Engine.slashCommands.route.fn("nonsense") end)
    has(out, "back, speed, learn, busy, mine")
end)

test("the line under the step is worked out in the background and names a contested place first", function()
    local step = Engine:GetActiveStep()
    RA.advice = nil
    local me, goal = RA:Ends(step)
    AetherGuideCharDB.routeBusy = { k = { map = 1429, x = 0.5, y = 0.1, cont = 0, wx = (me.x + goal.x) / 2, wy = (me.y + goal.y) / 2,
        n = 3, fights = 0, most = 4, at = (time and time() or 0) } }
    eq(RA:AdviceLine(step), nil, "nothing yet: it's being worked out")
    for _ = 1, 5 do Engine:RunJobsOnce(0.016) end
    local line = RA:AdviceLine(step)
    assert(line, "a line"); has(line, "Contested lately")
    Engine:SetSetting("routeAdvice", false)
    eq(RA:AdviceLine(step), nil, "switched off")
    Engine:SetSetting("routeAdvice", true)
    AetherGuideCharDB.routeBusy = nil
end)

test("settings, saved data and the slash word are registered once", function()
    eq(Engine.slashWordsRegisteredTwice.route, nil, "/ag route once")
    for _, key in ipairs({ "routeLearning", "routeCongestion", "routeAdvice" }) do
        eq(Engine.settingKeysRegisteredTwice and Engine.settingKeysRegisteredTwice[key], nil, key)
    end
end)

H.done()
