-- AetherGuide/RouteKnowledge.lua
-- 8.0 route intelligence, part 2: what your own travels teach the planner.
-- Nothing here is recorded until you turn it on, it stays on your computer,
-- and every list has a size limit (HistoryBounds.lua has the rules).
--
--   * Travel times (8023), "Learn my travel times" (off until you turn it on):
--     each flight, boat or zeppelin ride you take is timed (the last
--     RK.SAMPLES of each, for the whole account). Once RK.MIN_SAMPLES agree,
--     the travel planner (Travel.lua) uses your time instead of its guess.
--     A flight you've timed once before (Travelling.lua) counts as an
--     estimate meanwhile. Walking: your trips on foot teach how much longer
--     than the straight line the way really is, per continent.
--   * Departures (8024): a boat or zeppelin leg waits for the next sailing
--     when its times have been learned (BoatTimes.lua learns them from the
--     ones you ride or see leave); never from a built-in timetable, and
--     always called an estimate. Unknown sailings keep the old guess and say so.
--   * Your own routes (8030), same switch: when you go somewhere far (the
--     next step, or the next stop of a trip) and get there, how you went
--     (on foot, which flight, which boat, Hearthstone or portal) and how long
--     it took is kept for that from-and-to. Trips with a lot of fighting or
--     time away aren't kept. /ag route says when your own way was quicker.
--   * Contested places (8028), "Remember contested places" (off until you
--     turn it on): where you saw several enemy players at once, or a fight
--     with one started, is noted (per character, the RK.MAX_SPOTS most
--     recent places). When the way to your step passes near one, /ag route
--     and the line under the step say so.
-- Every learned number carries the shared confidence words (DataLayer.lua).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RK = {}
E.RouteKnowledge = RK

RK.SAMPLES = 5          -- times kept per leg
RK.MIN_SAMPLES = 2      -- times before a learned one is used
RK.MAX_LEGS = 200       -- legs kept (account)
RK.MAX_ROUTES = 100     -- your own routes kept (account)
RK.MAX_SPOTS = 60       -- contested places kept (per character)
RK.CELL = 0.05          -- a place: 5% of the map each way
RK.SPOT_CELL = 0.1      -- a contested place: 10% of the map each way
RK.FAR = 300            -- yards: a journey worth timing
RK.ARRIVE = 60          -- yards: you're there
RK.JOURNEY_MAX = 45 * 60
RK.JUMP = 300           -- yards in one look (2 s) that nobody runs: a loading screen
RK.ENEMIES = 3          -- enemy players seen within RK.WINDOW: contested
RK.WINDOW = 90
RK.NEAR_ROUTE = 150     -- yards from the way to count as on it
RK.SPOT_DAYS = 30       -- contested places older than this aren't mentioned
RK.FIGHT_SHARE = 0.15   -- more of the journey in combat than this: not kept

E:RegisterSetting({
    key = "routeLearning", section = "travel", default = false,
    label = "Learn my travel times",
    tooltip = "Time your flights, boat rides and the trips you finish, so travel times come from your own play instead of guesses. Stays on your computer; the oldest go first.",
    onChange = function() RK:Refresh() end,
})
E:RegisterSetting({
    key = "routeCongestion", section = "travel", default = false,
    label = "Remember contested places",
    tooltip = "Note places where you met several enemy players or were attacked by one, and say so when your way passes near one. Only for this character; stays on your computer.",
    onChange = function() RK:Refresh() end,
})

function RK:Learning() return E:GetSetting("routeLearning") == true end
function RK:Watching() return E:GetSetting("routeCongestion") == true end

local function Plain(v) return E.Plain(v) end
local function Clock() return (time and time()) or (os and os.time and os.time()) or 0 end
local function Now() return (GetTime and GetTime()) or 0 end

local function Times()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.routeTimes) ~= "table" then AetherGuideDB.routeTimes = {} end
    return AetherGuideDB.routeTimes
end
local function Journeys()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.routeJourneys) ~= "table" then AetherGuideDB.routeJourneys = {} end
    return AetherGuideDB.routeJourneys
end
local function Spots()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.routeBusy) ~= "table" then AetherGuideCharDB.routeBusy = {} end
    return AetherGuideCharDB.routeBusy
end
RK.Times, RK.Journeys, RK.Spots = Times, Journeys, Spots

---------------------------------------------------------------------------
-- Pure: samples
---------------------------------------------------------------------------
function RK.Median(list)
    local t = {}
    for _, v in ipairs(list or {}) do if type(v) == "number" then t[#t + 1] = v end end
    if #t == 0 then return nil end
    table.sort(t)
    local m = math.floor((#t + 1) / 2)
    if #t % 2 == 0 then return (t[m] + t[m + 1]) / 2 end
    return t[m]
end

-- How sure a learned time is: nothing below RK.MIN_SAMPLES; samples that
-- agree (all within 15% of the middle one) are verified, scattered ones an estimate.
function RK.SampleConfidence(list)
    local n = #(list or {})
    if n < RK.MIN_SAMPLES then return nil end
    local med = RK.Median(list)
    local spread = 0
    for _, v in ipairs(list) do spread = math.max(spread, math.abs(v - med)) end
    if med > 0 and spread <= med * 0.15 then return n >= 3 and 0.9 or 0.8 end
    return 0.55
end

-- Add one to a store entry (pure on the table): keeps the newest `cap`.
function RK.Push(map, key, value, cap, now, extra)
    local e = map[key]
    if type(e) ~= "table" then e = { s = {} }; map[key] = e end
    if type(e.s) ~= "table" then e.s = {} end
    e.s[#e.s + 1] = value
    while #e.s > (cap or RK.SAMPLES) do table.remove(e.s, 1) end
    e.at = now
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
end

-- Drop the oldest keys past cap (by .at).
function RK.Trim(map, cap)
    local keys = {}
    for k, v in pairs(map) do keys[#keys + 1] = { k = k, at = type(v) == "table" and tonumber(v.at) or 0 } end
    if #keys <= cap then return 0 end
    table.sort(keys, function(a, b) if a.at ~= b.at then return a.at < b.at end return tostring(a.k) < tostring(b.k) end)
    for i = 1, #keys - cap do map[keys[i].k] = nil end
    return #keys - cap
end

---------------------------------------------------------------------------
-- Travel times (8023)
---------------------------------------------------------------------------
function RK.FlyKey(from, to) return "fly:" .. tostring(from) .. ">" .. tostring(to) end
function RK.ShipKey(dockKey) return "ship:" .. tostring(dockKey) end
function RK.WalkKey(cont) return "walk:" .. tostring(cont) end

function RK:AddTime(key, seconds)
    if not self:Learning() or type(seconds) ~= "number" or seconds <= 0 then return false end
    local t = Times()
    RK.Push(t, key, math.floor(seconds + 0.5), RK.SAMPLES, Clock())
    RK.Trim(t, RK.MAX_LEGS)
    return true
end

-- Learned seconds, confidence and sample count, or nil when not enough are known.
function RK:Time(key)
    local e = Times()[key]
    if type(e) ~= "table" or type(e.s) ~= "table" then return nil end
    local c = RK.SampleConfidence(e.s)
    if not c then return nil end
    return RK.Median(e.s), c, #e.s
end

-- A flight between two flight masters: learned, else timed once (Travelling.lua).
function RK:FlySeconds(fromName, toName)
    if not (fromName and toName) then return nil end
    local s, c, n = self:Time(RK.FlyKey(fromName, toName))
    if s then return s, c, "learned", n end
    local once = type(AetherGuideDB) == "table" and type(AetherGuideDB.flightTimes) == "table"
        and AetherGuideDB.flightTimes[tostring(fromName) .. ">" .. tostring(toName)]
    if type(once) == "number" and once > 0 then return once, 0.6, "timed", 1 end
    return nil
end

-- How much longer than the straight line walking really takes here (>= 1), or nil.
function RK:WalkFactor(cont)
    local s, c = self:Time(RK.WalkKey(cont))
    if not s then return nil end
    return math.max(1, math.min(3, s / 100)), c
end

---------------------------------------------------------------------------
-- Departures (8024): the next sailing from a dock, from BoatTimes.lua.
---------------------------------------------------------------------------
-- The BoatTimes dock at a world point (a leg's start), or nil.
function RK.DockAt(p)
    local BT, G = E.BoatTimes, E.Guidance
    if not (BT and G and p) then return nil end
    for _, d in ipairs(BT:Docks()) do
        local y = G.Yards(p, d.world)
        if y and y <= BT.AT_DOCK then return d end
    end
end

-- Wait (seconds from `at` seconds from now until the sailing), the
-- confidence and how many departures it's learned from. Never more sure than
-- an estimate: sailings drift.
function RK:Departure(dock, at)
    local BT, G = E.BoatTimes, E.Guidance
    if not (BT and G and dock) or E:GetSetting("boatTimes") == false then return nil end
    local wait, period, n = BT:Next(dock.key, G.ServerTime() + (at or 0))
    if not wait then return nil end
    return wait, math.min(0.7, 0.4 + 0.05 * (n or 0)), n, period
end

-- For the planner: the ride from this dock, with the wait when it's known.
function RK:ShipSeconds(ship, dockPoint, at)
    local p = dockPoint and dockPoint.p or dockPoint
    local dock = RK.DockAt(p)
    if not dock then return nil end
    local ride, rideC = self:Time(RK.ShipKey(dock.key))
    local wait, waitC = self:Departure(dock, at)
    if not ride and not wait then return nil end
    local C = E.Travel and E.Travel.constants or {}
    local base = ride or ship.seconds or C.SHIP_COST or 150
    local conf = E:CombineConfidence(ride and rideC or (ship.seconds and 0.6 or 0.3), wait and waitC or nil)
    return base + (wait or 0), conf, wait and "departure" or "learned", wait
end

---------------------------------------------------------------------------
-- The planner asks for these (Travel.lua's context hooks).
---------------------------------------------------------------------------
if E.Travel and E.Travel.AddContextHook then
    E.Travel:AddContextHook("routeKnowledge", function(ctx)
        ctx.flySeconds = function(from, to)
            local s, c, why = RK:FlySeconds(from.name, to.name)
            return s, c, why
        end
        ctx.shipSeconds = function(ship, dock, at) return RK:ShipSeconds(ship, dock, at) end
        ctx.walkFactor = function(cont) return (RK:WalkFactor(cont)) end
    end)
end

-- Flights and boat rides feed the times, when learning is on.
local TV = E.Travelling
if TV and TV.Landed and not TV.routeKnowledgeWrapped then
    TV.routeKnowledgeWrapped = true
    local landed = TV.Landed
    TV.Landed = function(self, ...)
        local f = self.flight
        local took = f and f.started and (Now() - f.started)
        local r = landed(self, ...)
        if f and f.from and f.to and took and took > 10 and took < 1800 then RK:AddTime(RK.FlyKey(f.from, f.to), took) end
        return r
    end
end
local BT = E.BoatTimes
if BT and BT.Record and not BT.routeKnowledgeWrapped then
    BT.routeKnowledgeWrapped = true
    local record = BT.Record
    BT.Record = function(self, key, when, ...)
        local r = record(self, key, when, ...)
        local G = E.Guidance
        local ride = G and when and (G.ServerTime() - when)
        if ride and ride > 30 and ride <= (BT.TRIP_MAX or 1200) then RK:AddTime(RK.ShipKey(key), ride) end
        return r
    end
end

---------------------------------------------------------------------------
-- Your own routes (8030): the journey under way, a look every 2 seconds.
---------------------------------------------------------------------------
function RK.Cell(map, x, y, size)
    size = size or RK.CELL
    if not (map and x and y) then return nil end
    return ("%d:%d:%d"):format(map, math.floor(x / size), math.floor(y / size))
end

-- The way as a key and as words. legs = { { kind, from, to } }. Pure.
function RK.WayKey(legs)
    local parts = {}
    for _, l in ipairs(legs or {}) do
        if l.kind == "fly" or l.kind == "ship" then parts[#parts + 1] = l.kind .. ":" .. tostring(l.from) .. ">" .. tostring(l.to)
        else parts[#parts + 1] = l.kind end
    end
    return table.concat(parts, ";")
end

local function Short(n) return E.Travel and E.Travel.ShortName and E.Travel.ShortName(n) or tostring(n) end

function RK.WayWords(way)
    local parts = {}
    for part in tostring(way or ""):gmatch("[^;]+") do
        local kind, a, b = part:match("^(%a+):(.-)>(.*)$")
        kind = kind or part
        if kind == "walk" then parts[#parts + 1] = L["on foot"]
        elseif kind == "fly" then parts[#parts + 1] = (L["fly %s to %s"]):format(Short(a), Short(b))
        elseif kind == "ship" then parts[#parts + 1] = (L["boat or zeppelin from %s"]):format(Short(a))
        elseif kind == "jump" then parts[#parts + 1] = L["Hearthstone or portal"] end
    end
    return table.concat(parts, ", ")
end

-- Add a leg to a journey's list unless it's the same kind as the last one. Pure.
function RK.AddLeg(legs, leg)
    local last = legs[#legs]
    if last and last.kind == leg.kind and (leg.kind == "walk" or (last.from == leg.from and last.to == leg.to)) then return false end
    legs[#legs + 1] = leg
    return true
end

-- Where you're headed: the trip's next stop when a trip is going, else your step.
function RK:Goal()
    local IT = E.Itinerary
    local trip = IT and IT.Trip and IT.Trip()
    if trip and trip.going and trip.stops[1] then
        local s = trip.stops[1]
        return s.map, s.x, s.y
    end
    local step = E.GetActiveStep and E:GetActiveStep()
    if step and E.GetStepPoint then return E:GetStepPoint(step) end
end

local function World(map, x, y) return E.Travel and E.Travel.ToWorld and E.Travel.ToWorld(map, x, y) end
local function Me() return E.Travel and E.Travel.PlayerWorld and E.Travel:PlayerWorld() end
local function MyPoint()
    local R = E.ReferenceWorld
    if R and R.PlayerPoint then return R:PlayerPoint() end
end
local function Yards(a, b)
    if not (a and b) or a.cont ~= b.cont then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end
RK.Yards = Yards

RK.journey = nil

function RK:StartJourney(map, x, y, now)
    self.journey = nil
    local goal = World(map, x, y)
    local me = Me()
    local pm, px, py = MyPoint()
    if not (goal and me and pm) then return nil end
    local d = Yards(me, goal)
    if d and d < RK.FAR then return nil end
    local T = E.Travel
    self.journey = {
        target = RK.Cell(map, x, y), goal = goal, goalMap = { map, x, y },
        from = RK.Cell(pm, px, py), fromMap = { pm, px, py },
        start = now or Now(), last = me, legs = {}, fight = 0, straight = d,
        speed = T and T.Speed and T:Speed() or 7, walkOnly = true,
    }
    return self.journey
end

-- Close the journey: kept when it was clean. Returns the record or nil.
function RK:EndJourney(now)
    local j = self.journey
    self.journey = nil
    if not j then return nil end
    local took = (now or Now()) - j.start
    if took <= 0 or took > RK.JOURNEY_MAX or j.fight > took * RK.FIGHT_SHARE or #j.legs == 0 then return nil end
    local way = RK.WayKey(j.legs)
    local key = j.from .. ">" .. j.target .. "|" .. way
    local db = Journeys()
    local e = RK.Push(db, key, math.floor(took + 0.5), RK.SAMPLES, Clock(), { way = way, from = j.fromMap, to = j.goalMap })
    RK.Trim(db, RK.MAX_ROUTES)
    -- On foot all the way, on one continent: how much longer than the straight line.
    if j.walkOnly and j.straight and j.straight >= RK.FAR and j.speed and j.speed > 0 then
        local ratio = took / (j.straight / j.speed)
        if ratio >= 1 and ratio <= 3 then RK:AddTime(RK.WalkKey(j.goal.cont), ratio * 100) end
    end
    return e
end

-- One look (every 2 s while learning): which way you're going, and arriving.
function RK:Tick(now)
    if not self:Learning() then self.journey = nil; return end
    now = now or Now()
    local gm, gx, gy = self:Goal()
    local j = self.journey
    local target = gm and RK.Cell(gm, gx, gy)
    if not j or j.target ~= target then
        if gm then self:StartJourney(gm, gx, gy, now) end
        return
    end
    if (UnitIsAFK and Plain(UnitIsAFK("player"))) or (UnitIsDeadOrGhost and Plain(UnitIsDeadOrGhost("player"))) then
        self.journey = nil
        return
    end
    if now - j.start > RK.JOURNEY_MAX then self.journey = nil; return end
    local me = Me()
    if not me then return end
    local inFight = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and Plain(UnitAffectingCombat("player")))
    if inFight then j.fight = j.fight + 2 end
    if UnitOnTaxi and Plain(UnitOnTaxi("player")) then
        local f = E.Travelling and E.Travelling.flight
        RK.AddLeg(j.legs, { kind = "fly", from = f and f.from or "?", to = f and f.to or "?" })
        j.walkOnly = false
    else
        local d = Yards(j.last, me)
        if not d or d > RK.JUMP then
            -- A loading screen. Off a boat: you were at its dock and are now at the far end.
            local dock = j.dock
            local BT = E.BoatTimes
            local far = dock and BT and BT.Dock and BT:Dock(dock.other)
            local there = far and Yards(me, far.world)
            if there and there <= 400 then RK.AddLeg(j.legs, { kind = "ship", from = dock.name, to = dock.toName })
            else RK.AddLeg(j.legs, { kind = "jump" }) end
            j.walkOnly, j.dock = false, nil
        else
            RK.AddLeg(j.legs, { kind = "walk" })
            j.dock = RK.DockAt(me) or j.dock
        end
    end
    j.last = me
    local left = Yards(me, j.goal)
    if left and left <= RK.ARRIVE then return self:EndJourney(now) end
end

-- Your own ways from here to there, quickest first: { way, words, seconds, n, conf }.
function RK.PersonalFrom(db, fromCell, toCell)
    local out = {}
    local prefix = tostring(fromCell) .. ">" .. tostring(toCell) .. "|"
    for key, e in pairs(db or {}) do
        if type(key) == "string" and key:sub(1, #prefix) == prefix and type(e) == "table" and type(e.s) == "table" and #e.s > 0 then
            local n = #e.s
            local conf = RK.SampleConfidence(e.s) or 0.5 -- once, and you got there: an estimate
            out[#out + 1] = { way = e.way, words = RK.WayWords(e.way), seconds = RK.Median(e.s), n = n, conf = conf, at = e.at }
        end
    end
    table.sort(out, function(a, b) return a.seconds < b.seconds end)
    return out
end

function RK:Personal(fromMap, fx, fy, toMap, tx, ty)
    return RK.PersonalFrom(Journeys(), RK.Cell(fromMap, fx, fy), RK.Cell(toMap, tx, ty))
end

---------------------------------------------------------------------------
-- Contested places (8028)
---------------------------------------------------------------------------
RK.recent = {}   -- enemy player GUID -> when seen
RK.lastNoted = {} -- cell -> when noted (once in 5 minutes)

local function CountRecent(now)
    local n = 0
    for guid, t in pairs(RK.recent) do
        if now - t > RK.WINDOW then RK.recent[guid] = nil else n = n + 1 end
    end
    return n
end

-- Note the spot you're on. kind = "enemies" or "fight". Pure apart from where you are.
function RK.NoteSpot(db, map, x, y, world, kind, count, now)
    local key = RK.Cell(map, x, y, RK.SPOT_CELL)
    if not key then return nil end
    local e = db[key]
    if type(e) ~= "table" then
        e = { map = map, x = math.floor(x * 1000) / 1000, y = math.floor(y * 1000) / 1000, n = 0, fights = 0, most = 0 }
        db[key] = e
    end
    if world then e.cont, e.wx, e.wy = world.cont, math.floor(world.x), math.floor(world.y) end
    e.n = e.n + 1
    if kind == "fight" then e.fights = e.fights + 1 end
    e.most = math.max(e.most or 0, count or 0)
    e.at = now
    RK.Trim(db, RK.MAX_SPOTS)
    return e
end

function RK:Note(kind, count)
    if not self:Watching() then return nil end
    local map, x, y = MyPoint()
    if not map then return nil end
    local key = RK.Cell(map, x, y, RK.SPOT_CELL)
    local now = Now()
    if RK.lastNoted[key] and now - RK.lastNoted[key] < 300 then return nil end
    RK.lastNoted[key] = now
    return RK.NoteSpot(Spots(), map, x, y, Me(), kind, count, Clock())
end

function RK:SawPlate(unit)
    if not (UnitIsPlayer and Plain(UnitIsPlayer(unit)) == true) then return end
    if not (UnitIsEnemy and Plain(UnitIsEnemy("player", unit)) == true) then return end
    local guid = Plain(UnitGUID and UnitGUID(unit))
    if not guid then return end
    local now = Now()
    RK.recent[guid] = now
    local n = CountRecent(now)
    if n >= RK.ENEMIES then self:Note("enemies", n) end
end

function RK:CombatStarted()
    local now = Now()
    local targetEnemy = UnitIsPlayer and Plain(UnitIsPlayer("target")) == true and UnitIsEnemy and Plain(UnitIsEnemy("player", "target")) == true
    local recent = false
    for _, t in pairs(RK.recent) do if now - t <= 15 then recent = true; break end end
    if targetEnemy or recent then self:Note("fight", CountRecent(now)) end
end

-- Distance from p to the segment a-b (same continent), or nil.
function RK.SegmentYards(p, a, b)
    if not (p and a and b) or p.cont ~= a.cont or a.cont ~= b.cont then return nil end
    local dx, dy = b.x - a.x, b.y - a.y
    local len2 = dx * dx + dy * dy
    local t = len2 > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2)) or 0
    return math.sqrt((a.x + t * dx - p.x) ^ 2 + (a.y + t * dy - p.y) ^ 2)
end

-- Contested places near the ways on foot of a plan (or a straight line), newest first.
function RK.BusyAlong(db, segments, now)
    local out = {}
    for _, e in pairs(db or {}) do
        if type(e) == "table" and e.cont and e.wx and (e.n >= 2 or (e.fights or 0) >= 1)
            and (not now or not e.at or now - e.at <= RK.SPOT_DAYS * 86400) then
            local p = { cont = e.cont, x = e.wx, y = e.wy }
            for _, s in ipairs(segments) do
                local d = RK.SegmentYards(p, s[1], s[2])
                if d and d <= RK.NEAR_ROUTE then out[#out + 1] = e; break end
            end
        end
    end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

function RK:BusyOnPlan(plan, start, goal)
    local segs = {}
    if plan and plan.legs then
        for _, leg in ipairs(plan.legs) do if leg.kind == "walk" and leg.from and leg.to then segs[#segs + 1] = { leg.from, leg.to } end end
    elseif start and goal then
        segs[1] = { start, goal }
    end
    if #segs == 0 then return {} end
    return RK.BusyAlong(Spots(), segs, Clock())
end

function RK.SpotWords(e, now)
    local LM = E.Landmarks
    local name = LM and LM.SpotName and LM:SpotName(e.map, e.x, e.y) or (LM and LM.MapName and LM.MapName(e.map)) or ("#" .. tostring(e.map))
    local days = e.at and now and math.floor((now - e.at) / 86400) or 0
    local when = days <= 0 and L["today"] or (days == 1 and L["yesterday"] or (L["%d days ago"]):format(days))
    if (e.fights or 0) > 0 then
        return (L["%s: attacked by enemy players %d times, last %s"]):format(name, e.fights, when)
    end
    return (L["%s: several enemy players seen %d times, last %s"]):format(name, e.n, when)
end

---------------------------------------------------------------------------
-- Switching on and off
---------------------------------------------------------------------------
function RK:Refresh()
    if self:Watching() then
        E:OnGameEvent("NAME_PLATE_UNIT_ADDED", "RouteKnowledge", function(_, unit) RK:SawPlate(unit) end)
        E:OnGameEvent("PLAYER_REGEN_DISABLED", "RouteKnowledge", function() RK:CombatStarted() end)
    else
        E:OffGameEvent("NAME_PLATE_UNIT_ADDED", "RouteKnowledge")
        E:OffGameEvent("PLAYER_REGEN_DISABLED", "RouteKnowledge")
        for k in pairs(RK.recent) do RK.recent[k] = nil end
    end
    if not self:Learning() then self.journey = nil end
end

function RK:Clear(what)
    if what == "busy" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.routeBusy = nil end
    elseif type(AetherGuideDB) == "table" then
        AetherGuideDB.routeTimes, AetherGuideDB.routeJourneys = nil, nil
        self.journey = nil
    end
end

E:RegisterNavigationTask("routeKnowledge", 2, function() return E:GetSetting("routeLearning") == true end, function() RK:Tick() end)
if E.RegisterCallback then E:RegisterCallback("ENGINE_READY", function() RK:Refresh() end) end
