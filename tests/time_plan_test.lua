-- 9.0 time plan (TimePlan.lua): how long the rest of a chapter takes you
-- (your pace, your experience an hour, the route's typical time, or "not
-- enough data yet"), on the Guides card and Today's banner; and the travel
-- tips on Today: set your hearthstone where the route comes back, fly the
-- next long trip, the hearthstone cooldown. Advice only, none in combat.
-- Run from the repo root: lua5.1 tests/time_plan_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: time plan")

function UnitFactionGroup() return "Alliance" end
function UnitLevel() return 12 end
AetherGuideDB = nil
UI.login()

local TP, C = E.TimePlan, E.ConceptA

-- A guide of 10 steps on one map (1436): 4 objectives, 3 travel, 3 more.
local steps = {}
for i = 1, 10 do
    local action = (i == 3 or i == 6 or i == 9) and "TRAVEL" or "ACCEPT"
    steps[i] = { action = action, questId = action == "ACCEPT" and 870000 + i or nil, zoneMapId = 1436, x = 50, y = 50, note = "Step " .. i .. "." }
end
local guide = { id = "tp_guide", title = "Westfall loop", category = "Leveling", faction = "Alliance", minLevel = 10, maxLevel = 14, steps = steps }
E:RegisterGuide(guide)
AetherGuide:RegisterRouteData({ paceEstimates = { tp_guide = { [1436] = { 50, 10, 10 } } } })

-- A pace log as PaceLog.lua leaves it: seconds, steps, seconds and steps by kind.
local function Recorded()
    AetherGuideDB.paceLog = {
        other_a = { ["1429"] = { seconds = 1200, steps = 12, cat = { objective = 960, travel = 240 }, kinds = { objective = 8, travel = 4 } } },
        other_b = { ["1436"] = { seconds = 1500, steps = 15, cat = { objective = 1080, travel = 420 }, kinds = { objective = 9, travel = 6 } } },
    }
    TP:Forget()
end

test("loads without an error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(TP and TP.Estimate and TP.Advice, "Engine.TimePlan")
end)

test("your pace: the median time a step, and by kind once a kind has enough steps", function()
    Recorded()
    local p = TP.PaceFrom(AetherGuideDB.paceLog)
    assert(p, "27 timed steps are enough")
    eq(p.step, 100, "median of 100 and 100 seconds a step")
    eq(p.kinds.objective, 120, "objective: median of 120 and 120")
    eq(p.kinds.travel, 65, "travel: median of 60 and 70")
    -- Too few steps: nothing.
    eq(TP.PaceFrom({ g = { z = { seconds = 600, steps = 10 } } }), nil, "10 steps are too few")
    eq(TP.PaceFrom(nil), nil, "no log")
    -- A kind with too few steps falls back to the median of all steps.
    local q = TP.PaceFrom({ g = { a = { seconds = 2000, steps = 20, cat = { prep = 300 }, kinds = { prep = 3 } } } })
    eq(q.kinds.prep, nil, "3 preparation steps are too few")
    eq(TP.StepSeconds(q, { action = "BUY" }), 100, "so a step takes the overall median")
end)

test("the estimate: your pace, then experience an hour, then typical, then not enough data", function()
    local list = { { action = "ACCEPT" }, { action = "TRAVEL" }, { action = "ACCEPT" } }
    local pace = { step = 100, kinds = { objective = 120, travel = 65 } }
    local e = TP.Estimate({ pace = pace, steps = list, typical = 10 })
    eq(e.source, "yours", "your pace first"); eq(e.seconds, 305, "120 + 65 + 120")
    e = TP.Estimate({ steps = list, xpRate = 6000, xpForecast = 3000, typical = 10 })
    eq(e.source, "xp", "then experience an hour"); eq(e.seconds, 1800, "half an hour")
    e = TP.Estimate({ steps = list, xpRate = 6000, typical = 10 })
    eq(e.source, "typical", "no forecast: typical"); eq(e.seconds, 600, "10 minutes")
    e = TP.Estimate({ steps = list })
    eq(e.source, "none", "nothing reliable")
    eq(TP.Estimate({ steps = {} }), nil, "nothing left: nothing to say")
end)

test("words: about, at your pace or typical, and not enough data yet", function()
    eq(TP.Format(45 * 60), "45 min", "minutes")
    eq(TP.Format(130 * 60 + 40), "2 h 10 min", "hours and minutes, to 5 minutes")
    eq(TP.Format(7 * 60 + 20), "7 min", "short ones to the minute")
    eq(TP.CardLine({ source = "yours", seconds = 130 * 60 }), "About 2 h 10 min at your pace", "card, yours")
    eq(TP.CardLine({ source = "typical", seconds = 45 * 60 }), "About 45 min at a typical pace", "card, typical")
    eq(TP.CardLine({ source = "none" }), "Time to finish: not enough data yet", "card, none")
    eq(TP.BannerPart({ source = "yours", seconds = 45 * 60 }), "about 45 min left", "banner")
    eq(TP.BannerPart({ source = "typical", seconds = 45 * 60 }), "about 45 min left (typical)", "banner, typical")
    eq(TP.BannerPart({ source = "none" }), nil, "banner: nothing when nothing says")
end)

test("in the game: recorded data, then the route's typical time, then not enough data", function()
    E:SelectGuide(guide.id, 5)
    -- With recorded data: steps 5-10 (objectives 5, 7, 8, 10; travel 6, 9).
    Recorded()
    local e = TP:For(guide)
    eq(e.source, "yours", "recorded"); eq(e.seconds, 4 * 120 + 2 * 65, "by kind")
    -- Without: the route's own estimate for the part left (6 of 10 steps of 50 min).
    AetherGuideDB.paceLog = nil; TP:Forget()
    e = TP:For(guide)
    eq(e.source, "typical", "the fallback"); eq(e.seconds, 30 * 60, "60% of 50 minutes")
    -- Neither.
    local bare = { id = "tp_bare", title = "No numbers", category = "Leveling", faction = "Alliance", minLevel = 10, maxLevel = 14,
        steps = { { action = "ACCEPT", questId = 870101, zoneMapId = 1436, x = 1, y = 1 } } }
    E:RegisterGuide(bare)
    eq(TP:For(bare).source, "none", "no data at all")
end)

test("in the game: no step times yet, your experience an hour against the chapter's forecast", function()
    AetherGuideDB.paceLog = nil; TP:Forget()
    E:SelectGuide(guide.id, 5)
    local P, Q = E.Pace, E.QuestXP
    local secs, rate, turnins, forecast = P.SessionSeconds, P.EstimateQuestRate, Q.RouteTurnIns, Q.Forecast
    P.SessionSeconds = function() return 1200 end
    P.EstimateQuestRate = function() return 6000 end
    Q.RouteTurnIns = function() return { 870005, 870007 } end
    local unknown = 0
    Q.Forecast = function() return { total = 1500, unknown = unknown } end
    local e = TP:For(guide)
    eq(e.source, "xp", "from experience an hour"); eq(e.seconds, 900, "1500 of 6000 an hour")
    unknown = 1; TP:Forget()
    eq(TP:For(guide).source, "typical", "a hand-in without a forecast: typical")
    P.SessionSeconds = function() return 60 end; unknown = 0; TP:Forget()
    eq(TP:For(guide).source, "typical", "a minute of play is too little")
    P.SessionSeconds, P.EstimateQuestRate, Q.RouteTurnIns, Q.Forecast = secs, rate, turnins, forecast
    TP:Forget()
end)

test("10-109: the chapter's experience an hour counts quest hand-ins only", function()
    AetherGuideDB.paceLog, AetherGuideDB.paceSteps = nil, nil; TP:Forget()
    E:SelectGuide(guide.id, 5)
    local P, Q = E.Pace, E.QuestXP
    local clock, turnins, forecast = P.clock, Q.RouteTurnIns, Q.Forecast
    AetherGuideCharDB.paceLog = {}
    local t = 0
    P.clock = function() return t end
    P:Start()
    t = 1800 -- half an hour: 9000 experience from monsters, 3000 from two hand-ins
    local s = P:Session()
    s.xp = 12000
    UI.fire("QUEST_TURNED_IN", 870005, 1000, 0)
    P:AddQuestXP(2000)
    eq(s.qxp, 3000, "hand-in experience counted")
    eq(P:EstimateRate(), 24000, "all experience: 24000 an hour")
    eq(P:EstimateQuestRate(), 6000, "hand-ins only: 6000 an hour")
    Q.RouteTurnIns = function() return { 870005, 870007 } end
    Q.Forecast = function() return { total = 1500, unknown = 0 } end
    local e = TP:For(guide)
    eq(e.source, "xp"); eq(e.seconds, 900, "1500 at 6000 an hour, not at 24000")
    -- No hand-in seen this session, and older sessions that didn't count them: as before, typical.
    P:Start(); t = t + 1800; P:Session().xp = 9000
    AetherGuideCharDB.paceLog = { { id = 1, seconds = 3600, xp = 20000 } }
    TP:Forget()
    eq(P:EstimateQuestRate(), nil, "nothing to go on")
    eq(TP:For(guide).source, "typical", "falls back as before")
    -- A saved session keeps its hand-in experience.
    P:AddQuestXP(500); P:SaveSession()
    eq(AetherGuideCharDB.paceLog[1].qxp, 500, "kept with the session")
    P.clock, Q.RouteTurnIns, Q.Forecast = clock, turnins, forecast
    AetherGuideCharDB.paceLog = {}
    P:Start()
    TP:Forget()
end)

test("the pace log counts steps by kind", function()
    AetherGuideDB.paceLog = nil
    local PL = E.PaceLog
    local clock = 100
    PL.clock = function() return clock end
    PL.current = nil
    PL:Begin(guide, steps[3], 3)
    clock = 160
    PL:Begin(guide, steps[4], 4)
    clock = 200
    PL:Close()
    local z = AetherGuideDB.paceLog[guide.id]["1436"]
    eq(z.kinds.travel, 1, "one travel step"); eq(z.kinds.objective, 1, "one objective")
    eq(z.cat.travel, 60, "its seconds")
end)

test("10-108: each step's seconds and kind are kept, the newest 2000", function()
    local PL = E.PaceLog
    AetherGuideDB.paceLog, AetherGuideDB.paceSteps = nil, nil
    local clock = 100
    PL.clock = function() return clock end
    PL.current = nil
    PL:Begin(guide, steps[3], 3)
    clock = 160
    PL:Begin(guide, steps[4], 4)
    clock = 200 + PL.AFK_SECONDS + 1
    PL:Begin(guide, steps[5], 5) -- step 4 was left alone too long: away, not kept
    clock = clock + 45
    PL:Close()
    local list = AetherGuideDB.paceSteps
    eq(#list, 2, "two timed steps")
    eq(list[1].t, 60); eq(list[1].k, "travel"); eq(list[1].a, "TRAVEL")
    eq(list[2].t, 45); eq(list[2].k, "objective"); eq(list[2].a, "ACCEPT")
    for i = 1, PL.STEPS_MAX + 5 do PL.AddStep(i, "objective", "ACCEPT") end
    eq(#AetherGuideDB.paceSteps, PL.STEPS_MAX, "capped")
    eq(AetherGuideDB.paceSteps[1].t, 6, "the oldest went first")
    local rule
    for _, r in ipairs(E.HistoryBounds.RULES) do if r.path == "paceSteps" then rule = r end end
    assert(rule and rule.cap == PL.STEPS_MAX and rule.scope == "account", "a HistoryBounds rule")
    AetherGuideDB.paceSteps = nil
end)

test("10-108: the medians of similar steps come from the real step times", function()
    local list = {}
    -- 12 ACCEPT steps of 30 s, 8 TRAVEL of 200 s, 4 COMPLETE of 600 s (objective).
    for _ = 1, 12 do list[#list + 1] = { t = 30, k = "objective", a = "ACCEPT" } end
    for _ = 1, 8 do list[#list + 1] = { t = 200, k = "travel", a = "TRAVEL" } end
    for _ = 1, 4 do list[#list + 1] = { t = 600, k = "objective", a = "COMPLETE" } end
    list[#list + 1] = { t = 5000, k = "away" }
    local p = TP.PaceFromSteps(list)
    assert(p and p.real, "24 timed steps are enough")
    eq(p.actions.ACCEPT, 30, "accepts"); eq(p.actions.TRAVEL, 200, "travel")
    eq(p.actions.COMPLETE, nil, "4 completes are too few for their own median")
    eq(p.kinds.objective, 30, "objective: 12 of 30 and 4 of 600")
    eq(TP.StepSeconds(p, { action = "COMPLETE" }), 30, "a COMPLETE: its kind's median")
    eq(TP.StepSeconds(p, { action = "TRAVEL" }), 200)
    eq(TP.PaceFromSteps({ { t = 30, k = "objective" } }), nil, "too few")
    -- In the game the real step times come first, the older totals after.
    Recorded()
    AetherGuideDB.paceSteps = list
    E.PaceLog.stepsChecked = nil
    E:SelectGuide(guide.id, 5)
    local e = TP:For(guide)
    eq(e.source, "yours"); eq(e.seconds, 4 * 30 + 2 * 200, "steps 5-10: four accepts, two trips")
    AetherGuideDB.paceSteps = nil; TP:Forget()
    eq(TP:For(guide).seconds, 4 * 120 + 2 * 65, "no step times yet: the totals as before")
end)

test("10-108: old or damaged step lists are put right quietly", function()
    local PL = E.PaceLog
    AetherGuideDB.paceSteps = { { t = 12.4, k = "travel", a = "TRAVEL" }, "junk", { t = "x", k = "travel" },
        { t = 3, k = 7 }, { t = 9, k = "prep", a = string.rep("A", 80) } }
    PL.stepsChecked = nil
    local list = PL.Steps()
    eq(#list, 2, "two good entries kept")
    eq(list[1].t, 12); eq(#list[2].a, PL.ACTION_MAX, "a long action cut")
    AetherGuideDB.paceSteps = "broken"
    PL.stepsChecked = nil
    eq(#PL.Steps(), 0, "not a list: a new one")
    eq(type(AetherGuideDB.paceSteps), "table")
    AetherGuideDB.paceSteps = nil
    TP:Forget()
end)

test("Today's banner and the Guides card say it", function()
    Recorded()
    E:SelectGuide(guide.id, 5)
    local cards = C:GlassToday(guide, 5, guide.steps[5])
    local line = cards[1].lines[1]
    assert(line:find("of %d+ steps") and line:find("about 10 min left", 1, true), "banner: " .. tostring(line))
    C.guidePreview = guide.id
    C.guideCatalog = nil
    local found
    for _, v in ipairs(C.CARD_PAGES["@guidepreview"]()[1].lines) do
        if type(v) == "string" and v:find("at your pace", 1, true) then found = v end
    end
    eq(found, "About 10 min at your pace", "the card")
    AetherGuideDB.paceLog = nil; TP:Forget()
    cards = C:GlassToday(guide, 5, guide.steps[5])
    assert(cards[1].lines[1]:find("(typical)", 1, true), "typical: " .. cards[1].lines[1])
end)

---------------------------------------------------------------------------
-- Hearthstone and flights
---------------------------------------------------------------------------
-- Steps along a line on one map: x is yards from the town.
local function Line(xs, extra)
    local out = {}
    for i, x in ipairs(xs) do out[i] = { action = "ACCEPT", x = x } end
    for i, s in pairs(extra or {}) do for k, v in pairs(s) do out[i][k] = v end end
    return out
end
local function dist(s) return s.x end
local function min5() return 300 end

test("hearth: the route leaves town and comes back; the time from your pace", function()
    local trip = TP.ReturnTrip(Line({ 50, 100, 2000, 2500, 1800, 1500, 120, 60 }), 1, dist, min5)
    assert(trip, "a return trip")
    eq(trip.at, 7, "back at step 7"); eq(trip.seconds, 1800, "six steps of 5 minutes")
    -- Too short a trip: not worth it.
    eq(TP.ReturnTrip(Line({ 50, 2000, 100 }), 1, dist, function() return 200 end), nil, "under ten minutes away is too short")
    -- The route binds the hearthstone itself first.
    eq(TP.ReturnTrip(Line({ 50, 2000, 2000, 2000, 1500, 1500, 1500, 50 }, { [3] = { action = "HEARTH", hearth = "SET" } }), 1, dist, min5),
        nil, "the route binds it first")
    -- Never comes back.
    eq(TP.ReturnTrip(Line({ 50, 2000, 3000, 4000 }), 1, dist, min5), nil, "no return")
    -- No time known: a return all the same, no time.
    trip = TP.ReturnTrip(Line({ 50, 2000, 2000, 50 }), 1, dist, function() return nil end)
    eq(trip.at, 4, "back"); eq(trip.seconds, nil, "no time")
end)

test("flight: the next long trip, when a known flight path saves time", function()
    local function pos(s) return s and { cont = 0, x = s.x, y = 0 } end
    local plan = function() return { cost = 200, walkCost = 600, legs = { { kind = "walk" },
        { kind = "fly", fromName = "Sentinel Hill, Westfall", toName = "Lakeshire, Redridge" } } } end
    local trip = TP.NextFlight(Line({ 0, 100, 3000, 3100 }), 1, pos, plan)
    assert(trip, "a flight")
    eq(trip.after, 2, "after step 2"); eq(trip.saved, 400 - TP.FLIGHT_WAIT, "seconds saved, the wait at the flight master counted")
    eq(trip.from, "Sentinel Hill, Westfall", "from")
    -- Running is quicker (no plan) or the flight saves too little.
    eq(TP.NextFlight(Line({ 0, 3000 }), 1, pos, function() return nil end), nil, "no plan")
    eq(TP.NextFlight(Line({ 0, 3000 }), 1, pos, function() return { cost = 550, walkCost = 600, legs = { { kind = "fly" } } } end),
        nil, "saves too little")
    eq(TP.NextFlight(Line({ 0, 100, 200 }), 1, pos, plan), nil, "no long trip")
end)

test("10-505: a flight tip counts the wait at the flight master, the flight and the walk at the end", function()
    local function pos(s) return s and { cont = 0, x = s.x, y = 0 } end
    local legs = { { kind = "walk", seconds = 60 },
        { kind = "fly", seconds = 240, fromName = "Sentinel Hill, Westfall", toName = "Lakeshire, Redridge" },
        { kind = "walk", seconds = 150 } }
    -- The plan's cost: 60 + 240 + 150 = 450 against 600 on foot: 150 saved
    -- before the wait, 120 after it: just enough.
    local trip = TP.NextFlight(Line({ 0, 100, 3000 }), 1, pos, function() return { cost = 450, walkCost = 600 - 30 + TP.FLIGHT_WAIT, legs = legs } end)
    assert(trip, "the saving holds after the wait")
    eq(trip.wait, TP.FLIGHT_WAIT, "the wait"); eq(trip.fly, 240, "the flight"); eq(trip.walkEnd, 150, "the walk at the end")
    eq(trip.saved, 120, "saved after all three")
    -- 20 seconds less on foot: the wait eats the saving, no tip.
    eq(TP.NextFlight(Line({ 0, 100, 3000 }), 1, pos, function() return { cost = 450, walkCost = 580, legs = legs } end), nil,
        "no tip when the wait at the flight master eats the saving")
    -- Two flights with a change of flight master between: two waits; a
    -- connecting flight without landing: one.
    local two = TP.FlightTrip({ cost = 600, walkCost = 2000, legs = { { kind = "fly", seconds = 200 }, { kind = "walk", seconds = 30 }, { kind = "fly", seconds = 300 } } })
    eq(two.wait, 2 * TP.FLIGHT_WAIT, "two boardings")
    local chained = TP.FlightTrip({ cost = 500, walkCost = 2000, legs = { { kind = "fly", seconds = 200 }, { kind = "fly", seconds = 300 } } })
    eq(chained.wait, TP.FLIGHT_WAIT, "one boarding"); eq(chained.walkEnd, 0, "no walk at the end")
    -- The words name each part, the wait as a fixed allowance.
    local text = TP.FlightText({ after = 2, from = "Sentinel Hill", to = "Lakeshire", saved = 600, wait = 30, fly = 240, walkEnd = 150 })
    eq(text, "After step 2, fly from Sentinel Hill to Lakeshire: it saves about 10 min over going by land (estimate). Counted: 30 sec at the flight master (a fixed allowance), 4 min in the air and 3 min on foot at the end.", "the words")
end)

test("10-506: time left takes a travel step's walk from the terrain data when it is loaded, else as before", function()
    local list = { { action = "ACCEPT", zoneMapId = 1436, x = 10, y = 10 }, { action = "TRAVEL", zoneMapId = 1436, x = 60, y = 60 },
        { action = "ACCEPT", zoneMapId = 1436, x = 61, y = 60 } }
    local pace = { step = 100, kinds = { objective = 120, travel = 65 } }
    local e = TP.Estimate({ pace = pace, steps = list, legSeconds = function(a, b) if b == list[2] then return 700 / 7 end end })
    eq(e.seconds, 120 + 100 + 120, "the measured walk (700 yards) instead of the median travel step")
    eq(e.terrainLegs, 1, "one leg from the terrain")
    e = TP.Estimate({ pace = pace, steps = list, legSeconds = function() return nil end })
    eq(e.seconds, 305, "no measure: as before"); eq(e.terrainLegs, nil)
    -- In the game: only when the terrain data is already loaded, never loading it, never in combat.
    local N = E.TerrainNavigation
    local loaded0, cost0, load0 = N.EvidenceLoaded, N.DirectedCampaignCost, N.LoadEvidence
    local loads, peeks = 0, {}
    N.LoadEvidence = function() loads = loads + 1; return false end
    N.DirectedCampaignCost = function(_, m, ax, ay, bx, by, peek) peeks[#peeks + 1] = peek; return 1400 end
    local isLoaded = false
    N.EvidenceLoaded = function() return isLoaded end
    eq(TP.TerrainLegs(), nil, "not loaded: not used")
    isLoaded = true
    local fn = TP.TerrainLegs()
    assert(fn, "loaded: used")
    eq(fn(list[1], list[2]), 1400 / E.Travel.constants.RUN_SPEED, "yards on foot at running speed")
    eq(fn(list[1], { action = "TRAVEL", zoneMapId = 1429, x = 1, y = 1 }), nil, "another map: unknown")
    eq(peeks[1], true, "a peek: the lookup never loads the data")
    local fight = InCombatLockdown
    InCombatLockdown = function() return true end
    eq(TP.TerrainLegs(), nil, "never in combat")
    InCombatLockdown = fight
    eq(loads, 0, "never loaded by the time plan")
    N.EvidenceLoaded, N.DirectedCampaignCost, N.LoadEvidence = loaded0, cost0, load0
end)

-- The town you're in, with an inn: Sentinel Hill on map 1436.
local town = { key = "1436:1", map = 1436, x = 50, y = 50, name = "Sentinel Hill", side = "Alliance",
    services = { { kind = "inn", name = "Innkeeper Heather" } } }
local inside = true
E.Settlements.Current = function() return town, 10, inside end
E.World.MapYards = function() return 4000, 4000 end
local bind = "Goldshire"
GetBindLocation = function() return bind end
GetSubZoneText = function() return "Sentinel Hill" end
local hg
do
    local s = {}
    local xs = { 50, 51, 90, 95, 90, 95, 90, 52, 50, 50 } -- leaves at step 3 (1600 yards out), back at step 8
    for i, x in ipairs(xs) do s[i] = { action = "ACCEPT", questId = 871000 + i, zoneMapId = 1436, x = x, y = 50 } end
    hg = { id = "tp_hearth", title = "Hearth loop", category = "Leveling", faction = "Alliance", minLevel = 10, maxLevel = 14, steps = s }
    E:RegisterGuide(hg)
end

test("hearth advice in the game: once, not when already set here, and it names the time", function()
    AetherGuideCharDB.timePlanSeen = nil
    Recorded()
    local a = TP:HearthAdvice(hg, 1)
    assert(a, "advice")
    eq(a.text, "Set your hearthstone at Sentinel Hill now; the route comes back here in about 14 min.", "the words")
    bind = "Sentinel Hill"
    eq(TP:HearthAdvice(hg, 1), nil, "already set here")
    bind = "Goldshire"
    inside = false
    eq(TP:HearthAdvice(hg, 1), nil, "only in the town")
    inside = true
    -- Once: after its time it isn't said again.
    AetherGuideCharDB.timePlanSeen[a.key] = (time() or 0) - TP.SHOW_FOR - 1
    eq(TP:HearthAdvice(hg, 1), nil, "said once")
    -- Dismissed: gone.
    AetherGuideCharDB.timePlanSeen = nil
    a = TP:HearthAdvice(hg, 1)
    TP:Dismiss({ a })
    eq(TP:HearthAdvice(hg, 1), nil, "dismissed")
    AetherGuideCharDB.timePlanSeen = nil
end)

test("hearth advice warns when the hearthstone will still be cooling down", function()
    AetherGuideCharDB.timePlanSeen = nil
    local HW = E.HearthWait
    local cd = HW.CooldownLeft
    HW.CooldownLeft = function() return 40 * 60 end
    local a = TP:HearthAdvice(hg, 1)
    HW.CooldownLeft = cd
    assert(a.text:find("still be cooling down then (about 25 min more)", 1, true), a.text)
    AetherGuideCharDB.timePlanSeen = nil
end)

test("Today: travel tips under the route preview; never in combat, off with the setting, hidden by its button", function()
    AetherGuideCharDB.timePlanSeen = nil
    E:SelectGuide(hg.id, 1)
    local function Route()
        for _, c in ipairs(C:GlassToday(hg, 1, hg.steps[1])) do if c.key == "route" then return c end end
    end
    local function Tip(card)
        for _, row in ipairs(card.lines) do if type(row) == "table" and row.travelTip then return row.label, card.titleActions end end
    end
    local tip, hide = Tip(Route())
    assert(tip and tip:find("Set your hearthstone at Sentinel Hill", 1, true), tostring(tip))
    eq(hide[1].tip, "Hide these travel tips", "the hide button")
    local fight = InCombatLockdown
    InCombatLockdown = function() return true end
    eq(Tip(Route()), nil, "none in combat")
    eq(#TP:Advice(hg, 1, hg.steps[1]), 0, "no advice in combat")
    InCombatLockdown = fight
    E:SetSetting("timePlanAdvice", false)
    eq(Tip(Route()), nil, "setting off")
    E:SetSetting("timePlanAdvice", true)
    hide[1].run()
    eq(Tip(Route()), nil, "hidden")
    eq(Route().titleActions, nil, "and its button")
    -- Advice only: the step stays where it was.
    eq(AetherGuideCharDB.stepIndex, 1, "the step stays")
    -- A town with no name: no advice.
    AetherGuideCharDB.timePlanSeen = nil
    local named, sub = town.name, GetSubZoneText
    town.name, GetSubZoneText = nil, function() return "" end
    eq(TP:HearthAdvice(hg, 1), nil, "no name")
    town.name, GetSubZoneText = named, sub
    AetherGuideCharDB.timePlanSeen = nil
end)

test("flight advice in the game uses the flight paths you know", function()
    local T = E.Travel
    local ctx, plan, enabled = T.Context, T.Plan, T.Enabled
    T.Enabled = function() return true end
    T.Context = function() return { taxi = { { id = 1, name = "Sentinel Hill, Westfall" } }, hearth = { cont = 0 } } end
    local seenCtx
    T.Plan = function(_, a, b, c)
        seenCtx = c
        return { cost = 100, walkCost = 700, legs = { { kind = "fly", fromName = "Sentinel Hill, Westfall", toName = "Lakeshire, Redridge" } } }
    end
    local wp = E.GetStepWorldPos
    E.GetStepWorldPos = function(_, s) return 0, s.x * 100, 0 end
    local a = TP:FlightAdvice(hg, 1)
    E.GetStepWorldPos, T.Context, T.Plan, T.Enabled = wp, ctx, plan, enabled
    assert(a, "advice")
    eq(a.text, "After step 2, fly from Sentinel Hill to Lakeshire: it saves about 10 min over going by land (estimate). Counted: 30 sec at the flight master (a fixed allowance).", "the words")
    eq(seenCtx.hearth, nil, "the flight is weighed without the hearthstone")
end)

test("saved tips are bounded", function()
    local rule
    for _, r in ipairs(E.HistoryBounds.RULES) do if r.path == "timePlanSeen" then rule = r end end
    assert(rule and rule.cap == TP.SEEN_MAX, "a HistoryBounds rule")
    AetherGuideCharDB.timePlanSeen = nil
    for n = 1, TP.SEEN_MAX + 5 do TP.Remember("k" .. n, n) end
    local count = 0
    for _ in pairs(AetherGuideCharDB.timePlanSeen) do count = count + 1 end
    eq(count, TP.SEEN_MAX, "capped")
    TP:ClearSeen()
    eq(AetherGuideCharDB.timePlanSeen, nil, "cleared")
end)

test("no Lua errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
