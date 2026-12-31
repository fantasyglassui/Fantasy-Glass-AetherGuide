-- AetherGuide/TimePlan.lua
-- 9.0: time to finish a chapter, and hearthstone and flight advice on Today.
--
-- Time (Guides detail card, Today's banner): how long the rest of a guide
-- takes you, in this order:
--   1. your pace: the steps left times your median time a step of the same
--      action (else kind: travel, preparation, objective), from the steps
--      the pace log (PaceLog.lua) timed one by one, else its totals, once
--      it has timed TP.MIN_STEPS steps; a travel step's walk measured by the
--      terrain data (only when that data is already loaded, never in combat)
--      replaces the median for it;
--   2. your quest experience an hour (Pace.lua, hand-ins only) against the
--      experience the rest of the chapter's hand-ins forecast (QuestXP.lua),
--      when every hand-in has a forecast;
--   3. the route's own estimate (RouteData.lua's paceEstimates), labelled
--      "typical";
--   4. else "not enough data yet".
-- Every number is an estimate and says "about".
--
-- Advice (Today, under the route preview; nothing in combat, never
-- acts for you, each line dismissible, setting "timePlanAdvice"):
--   a. you're in an inn town the route comes back to later in the chapter,
--      and your hearthstone is set elsewhere: set it here now (once);
--   b. the next long trip between two route steps is quicker on a flight
--      path you know: fly from X to Y, about N min faster. 10.0: the
--      saving counts the wait at the flight master (TP.FLIGHT_WAIT, fixed,
--      and the tip says so), the flight time (the travel planner's flight
--      data) and the walk at the end; no tip unless the saving holds after
--      all three;
--   c. Hearthstone cooldown: HearthWait.lua's advice for the step you're on,
--      and a warning when it will still be cooling down at the return.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local TP = {}
E.TimePlan = TP

TP.MIN_STEPS = 20       -- timed steps before your pace counts
TP.MIN_ENTRY = 3        -- steps a guide and zone needs to count in the median
TP.MIN_KIND = 8         -- timed steps of a kind before its own median counts
TP.MIN_XP_SECONDS = 600 -- seconds of play before your experience an hour counts
TP.CACHE = 5            -- seconds an estimate is kept
TP.NEAR = 300           -- yards: a step this close to the town is in it
TP.AWAY = 800           -- yards: a step this far (or on another map) is a trip away
TP.MIN_AWAY = 10 * 60   -- the trip away must take this long to be worth a hearth
TP.SHOW_FOR = 15 * 60   -- the hearth suggestion shows this long, once
TP.LONG = 1000          -- yards: a trip between steps this long is "long"
TP.LOOKAHEAD = 12       -- steps ahead to look for the next long trip
TP.MIN_FLY_SAVING = 120 -- seconds a flight must save to be mentioned
TP.FLIGHT_WAIT = 30     -- seconds at the flight master each time you board (fixed; the tip says so)
TP.SEEN_MAX = 60

E:RegisterSetting({
    key = "timePlanAdvice", section = "travel", default = true,
    label = "Hearthstone and flight advice on Today",
    tooltip = "On Today, suggest setting your hearthstone where the route comes back, and flight paths that save time on the next long trip. Advice only: it never binds, flies or changes steps for you.",
})

local function Num(v)
    v = tonumber(v)
    if v and v == v and v > -math.huge and v < math.huge then return v end
end

local function Median(list)
    table.sort(list)
    local n = #list
    if n == 0 then return nil end
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return list[n / 2] / 2 + list[n / 2 + 1] / 2
end
TP.Median = Median

local function Fighting()
    return (InCombatLockdown and E.Plain(InCombatLockdown()) == true)
        or (UnitAffectingCombat and E.Plain(UnitAffectingCombat("player")) == true) or false
end
TP.Fighting = Fighting

---------------------------------------------------------------------------
-- Your pace (pure)
---------------------------------------------------------------------------
-- log = the pace log ({ [guideId] = { [zone] = { seconds, steps, cat, kinds } } }).
-- Returns { step = median seconds a step, kinds = { [kind] = seconds }, steps }
-- or nil when fewer than TP.MIN_STEPS steps were timed.
function TP.PaceFrom(log)
    local rates, steps, kinds, kindSteps = {}, 0, {}, {}
    for _, zones in pairs(type(log) == "table" and log or {}) do
        for _, e in pairs(type(zones) == "table" and zones or {}) do
            if type(e) == "table" then
                local n, s = Num(e.steps), Num(e.seconds)
                if n and s and n >= TP.MIN_ENTRY and s > 0 then
                    rates[#rates + 1] = s / n
                    steps = steps + n
                end
                local cat = type(e.cat) == "table" and e.cat or {}
                for kind, count in pairs(type(e.kinds) == "table" and e.kinds or {}) do
                    count, s = Num(count), Num(cat[kind])
                    if kind ~= "away" and count and count >= 2 and s and s > 0 then
                        kinds[kind] = kinds[kind] or {}
                        table.insert(kinds[kind], s / count)
                        kindSteps[kind] = (kindSteps[kind] or 0) + count
                    end
                end
            end
        end
    end
    if steps < TP.MIN_STEPS or #rates == 0 then return nil end
    local out = { step = Median(rates), kinds = {}, steps = steps }
    for kind, list in pairs(kinds) do
        if kindSteps[kind] >= TP.MIN_KIND then out.kinds[kind] = Median(list) end
    end
    return out
end

-- 10-108: your pace from the steps timed one by one (PaceLog's paceSteps,
-- { { t = seconds, k = kind, a = action } }): the median of every step, of
-- each kind and of each action (the "similar steps"), once TP.MIN_STEPS
-- were timed; a kind or action needs TP.MIN_KIND of its own. nil when too
-- few. Pure.
function TP.PaceFromSteps(steps)
    local all, kinds, actions = {}, {}, {}
    for _, e in ipairs(type(steps) == "table" and steps or {}) do
        local t = type(e) == "table" and Num(e.t) or nil
        if t and t >= 0 and e.k ~= "away" then
            all[#all + 1] = t
            local k = type(e.k) == "string" and e.k or "other"
            kinds[k] = kinds[k] or {}
            table.insert(kinds[k], t)
            if type(e.a) == "string" then
                actions[e.a] = actions[e.a] or {}
                table.insert(actions[e.a], t)
            end
        end
    end
    if #all < TP.MIN_STEPS then return nil end
    local out = { step = Median(all), kinds = {}, actions = {}, steps = #all, real = true }
    for k, list in pairs(kinds) do if #list >= TP.MIN_KIND then out.kinds[k] = Median(list) end end
    for a, list in pairs(actions) do if #list >= TP.MIN_KIND then out.actions[a] = Median(list) end end
    return out
end

-- Seconds one step takes at a pace from TP.PaceFrom: the median of the
-- same action, else of the same kind, else of every step. Pure.
function TP.StepSeconds(pace, step)
    if not pace then return nil end
    local PL = E.PaceLog
    local kind = PL and PL.Category and PL.Category(step) or "other"
    local action = type(step) == "table" and step.action or nil
    return (pace.actions and action and pace.actions[action]) or pace.kinds[kind] or pace.step
end

---------------------------------------------------------------------------
-- The estimate (pure with `look`)
---------------------------------------------------------------------------
-- look = { pace, steps = { remaining step tables }, xpRate = xp an hour or nil,
-- xpForecast = forecast xp for the rest or nil, typical = minutes or nil,
-- legSeconds = function(fromStep, toStep) -> seconds on foot or nil (the
-- terrain data's measured walk, TP.TerrainLegs) }.
-- Returns { seconds, source = "yours" | "xp" | "typical", steps } or
-- { source = "none" } when nothing reliable says, or nil when nothing is left.
function TP.Estimate(look)
    look = look or {}
    local list = look.steps or {}
    if #list == 0 then return nil end
    if look.pace then
        -- 10.0: a travel step whose leg the terrain data measures takes
        -- that walk's time instead of your median travel step.
        local sec, legs = 0, 0
        local PL = E.PaceLog
        for i, s in ipairs(list) do
            local t
            if look.legSeconds and i > 1 and PL and PL.Category and PL.Category(s) == "travel" then
                t = Num(look.legSeconds(list[i - 1], s))
                if t and t >= 0 then legs = legs + 1 else t = nil end
            end
            sec = sec + (t or TP.StepSeconds(look.pace, s) or 0)
        end
        if sec > 0 then return { seconds = sec, source = "yours", steps = #list, terrainLegs = legs > 0 and legs or nil } end
    end
    local rate, xp = Num(look.xpRate), Num(look.xpForecast)
    if rate and rate > 0 and xp and xp > 0 then
        return { seconds = xp / rate * 3600, source = "xp", steps = #list }
    end
    local typical = Num(look.typical)
    if typical and typical > 0 then return { seconds = typical * 60, source = "typical", steps = #list } end
    return { source = "none", steps = #list }
end

-- "45 min", "2 h 10 min": whole minutes under 20 min, else to 5 minutes.
function TP.Format(seconds)
    seconds = Num(seconds) or 0
    if seconds < 60 then return L["under a minute"] end
    local m = seconds / 60
    m = m < 20 and math.floor(m + 0.5) or math.floor(m / 5 + 0.5) * 5
    if m < 60 then return (L["%d min"]):format(m) end
    local h = math.floor(m / 60)
    if m % 60 == 0 then return (L["%d h"]):format(h) end
    return (L["%d h %d min"]):format(h, m % 60)
end

-- The Guides card's line. Pure.
function TP.CardLine(est)
    if not est then return nil end
    if est.source == "none" then return L["Time to finish: not enough data yet"] end
    if est.source == "typical" then return (L["About %s at a typical pace"]):format(TP.Format(est.seconds)) end
    return (L["About %s at your pace"]):format(TP.Format(est.seconds))
end

-- Today's banner: "about 45 min left", or nil. Pure.
function TP.BannerPart(est)
    if not est or est.source == "none" then return nil end
    if est.source == "typical" then return (L["about %s left (typical)"]):format(TP.Format(est.seconds)) end
    return (L["about %s left"]):format(TP.Format(est.seconds))
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
function TP:Pace()
    local PL = E.PaceLog
    -- The steps timed one by one first; the older totals until there are enough.
    local real = PL and PL.Steps and TP.PaceFromSteps(PL.Steps())
    if real then return real end
    local log = PL and PL.Log and PL.Log()
    return TP.PaceFrom(log)
end

local function Anchor(g)
    local db = AetherGuideCharDB or {}
    if db.activeGuideId == g.id and tonumber(db.stepIndex) then return tonumber(db.stepIndex) end
    return tonumber((db.guideProgress or {})[g.id]) or 1
end

-- The steps of g left from idx (those that apply to you, not skipped).
function TP.Remaining(g, idx, indices)
    local out = {}
    if type(g) ~= "table" or type(g.steps) ~= "table" then return out end
    idx = idx or Anchor(g)
    local ok, list = true, indices
    if not list then ok, list = pcall(E.GetApplicableIndices, E, g) end
    if not ok or type(list) ~= "table" then
        list = {}
        for i = 1, #g.steps do list[i] = i end
    end
    for _, i in ipairs(list) do
        if i >= idx and not E:IsStepSkipped(g.id, i) then out[#out + 1] = g.steps[i] end
    end
    return out
end

-- Your quest experience an hour (10-109: hand-ins only, not monsters, as
-- the chapter's forecast counts only hand-ins), when enough play backs it;
-- nil sends the estimate on to the route's typical time, as before.
local function XPRate()
    local P = E.Pace
    if not (P and P.EstimateQuestRate and P.SessionSeconds) then return nil end
    local seconds = P:SessionSeconds() or 0
    for _, e in ipairs(P.Log and P.Log() or {}) do
        if type(e) == "table" and Num(e.qxp) then seconds = seconds + (Num(e.seconds) or 0) end
    end
    if seconds < TP.MIN_XP_SECONDS then return nil end
    local ok, rate = pcall(P.EstimateQuestRate, P)
    return ok and Num(rate) or nil
end

-- The experience the rest of the chapter's hand-ins forecast, or nil when
-- any of them has no forecast.
local function XPForecast(g, idx)
    local Q, P = E.QuestXP, E.Pace
    if not (Q and Q.RouteTurnIns and Q.Forecast and Q.RenderEstimator and P and P.XPForLevel) then return nil end
    local ok, f = pcall(function()
        local quests = Q.RouteTurnIns(g, idx, #g.steps - idx + 1)
        if #quests == 0 then return nil end
        local level = tonumber(E.Plain(UnitLevel and UnitLevel("player"))) or 1
        local start = { level = level, xp = tonumber(E.Plain(UnitXP and UnitXP("player"))) or 0,
            max = tonumber(E.Plain(UnitXPMax and UnitXPMax("player"))) or P.XPForLevel(level) }
        return Q.Forecast(quests, start, Q:RenderEstimator(), function(l) return P.XPForLevel(l) end)
    end)
    if not ok or type(f) ~= "table" or f.unknown > 0 or (f.capped or 0) > 0 then return nil end
    return f.total
end

-- 10.0: the walk between two route steps from the terrain data
-- (TerrainNavigation.lua's measured costs between the route's own points),
-- as function(fromStep, toStep) -> seconds or nil. Only when that data is
-- already loaded (this never loads it) and never in combat; nil otherwise,
-- and the estimate stays as it was.
function TP.TerrainLegs()
    local N = E.TerrainNavigation
    if Fighting() or not (N and N.EvidenceLoaded and N.DirectedCampaignCost) then return nil end
    local ok, loaded = pcall(N.EvidenceLoaded, N)
    if not ok or loaded ~= true then return nil end
    local T = E.Travel
    local speed = (T and T.constants and Num(T.constants.RUN_SPEED)) or 7
    return function(a, b)
        local ok1, ma, xa, ya = pcall(E.GetStepPoint, E, a)
        local ok2, mb, xb, yb = pcall(E.GetStepPoint, E, b)
        if not (ok1 and ok2 and ma and ma == mb and Num(xa) and Num(ya) and Num(xb) and Num(yb)) then return nil end
        local ok3, yards = pcall(N.DirectedCampaignCost, N, ma, xa, ya, xb, yb, true)
        yards = ok3 and Num(yards)
        if not yards or yards < 0 then return nil end
        return yards / speed
    end
end

local cache, cacheCount = {}, 0
-- The estimate for a guide (or a dashboard entry with .id / .guide).
function TP:For(entry, indices)
    if type(entry) ~= "table" or not entry.id then return nil end
    local g = entry.steps and entry or entry.guide or E:GetGuide(entry.id)
    local now = GetTime and GetTime() or 0
    -- Keep at most one anchor per guide, with a bounded number of guides.
    local key = entry.id
    local at = g and Anchor(g) or 0
    local c = cache[key]
    if not indices and c and c.anchor == at and c.revision == E.routeRevision and c.registry == E.registryRevision
        and now >= c.at and now - c.at < TP.CACHE then return c.est end
    local GT = E.GuideTime
    local typical
    if GT and GT.RouteTotal and GT.Left then
        local m, n = GT.RouteTotal(entry.id)
        local share = m and GT.Left(g and { id = entry.id, guide = g } or entry, n, indices)
        if m and share then typical = m * share end
    end
    local est
    if g and type(g.steps) == "table" then
        local idx = Anchor(g)
        local steps = TP.Remaining(g, idx, indices)
        local look = { pace = self:Pace(), steps = steps, typical = typical }
        if look.pace then look.legSeconds = TP.TerrainLegs() end
        if not look.pace and #steps > 0 then
            look.xpRate = XPRate()
            if look.xpRate then look.xpForecast = XPForecast(g, idx) end
        end
        est = TP.Estimate(look)
    elseif typical then
        est = { seconds = typical * 60, source = "typical" }
    elseif entry.id then
        est = { source = "none" }
    end
    if indices then return est end
    if not c then
        if cacheCount >= 64 then cache, cacheCount = {}, 0 end
        cacheCount = cacheCount + 1
    end
    cache[key] = { at=now, anchor=at, revision=E.routeRevision, registry=E.registryRevision, est=est }
    return est
end

function TP:Forget() cache, cacheCount = {}, 0 end

---------------------------------------------------------------------------
-- a. Hearthstone: the route comes back here (pure with `dist` and `secs`)
---------------------------------------------------------------------------
-- From idx on, the route leaves the town (a step TP.AWAY or more from it, or
-- off its map) and comes back (a step within TP.NEAR). dist(step) -> yards
-- from the town or nil (another map); secs(step) -> seconds or nil.
-- Returns { at = step index, seconds or nil } or nil (no return, a route
-- bind first, or a trip too short to be worth it).
function TP.ReturnTrip(steps, idx, dist, secs)
    local left, total, known = false, 0, true
    for i = idx or 1, #(steps or {}) do
        local s = steps[i]
        if type(s) == "table" then
            if s.action == "HEARTH" and s.hearth == "SET" then return nil end
            local d = dist(s)
            if not left then
                if d == nil or d >= TP.AWAY then left = true end
            elseif d and d <= TP.NEAR then
                if known and total < TP.MIN_AWAY then return nil end
                return { at = i, seconds = known and total or nil }
            end
            local t = secs and secs(s)
            if t then total = total + t else known = false end
        end
    end
    return nil
end

local function CharDB()
    if not AetherGuideCharDB then return nil end
    if type(AetherGuideCharDB.timePlanSeen) ~= "table" then AetherGuideCharDB.timePlanSeen = {} end
    return AetherGuideCharDB.timePlanSeen
end

local function Remember(key, value)
    local seen = CharDB()
    if not seen then return end
    seen[key] = value
    local n, oldest, ok = 0, nil, nil
    for k, v in pairs(seen) do
        n = n + 1
        if not oldest or (tonumber(v) or 0) < oldest then oldest, ok = tonumber(v) or 0, k end
    end
    if n > TP.SEEN_MAX and ok then seen[ok] = nil end
end
TP.Remember = Remember

local function Clock() return (time and time()) or 0 end

-- Seconds a step takes: your pace, else the route's typical time a step.
local function StepTimer(g)
    local pace = TP:Pace()
    if pace then return function(s) return TP.StepSeconds(pace, s) end end
    local GT = E.GuideTime
    local m, n = GT and GT.RouteTotal and GT.RouteTotal(g.id)
    if m and n and n > 0 then return function() return m * 60 / n end end
    return function() return nil end
end

-- The hearth suggestion for where you are: { key, text } or nil.
function TP:HearthAdvice(g, idx)
    local ST, WI = E.Settlements, E.World
    if not (ST and WI and g and idx) then return nil end
    local ok, town, _, inside = pcall(ST.Current, ST)
    if not ok or not town or not inside then return nil end
    local side = E.Plain(UnitFactionGroup and UnitFactionGroup("player"))
    if ST.Friendly and not ST.Friendly(town, side) then return nil end
    local inn
    for _, s in ipairs(town.services or {}) do if s.kind == "inn" then inn = true; break end end
    if not inn then return nil end
    -- The town's own name, else the place the game says you're in; no name, no advice.
    local sub = E.Plain(GetSubZoneText and GetSubZoneText())
    local name = town.name or (type(sub) == "string" and sub ~= "" and sub) or nil
    if not name then return nil end
    -- Already set here?
    local bind = E.Plain(GetBindLocation and GetBindLocation())
    if type(bind) == "string" and bind ~= "" then
        local b = bind:lower()
        if b == tostring(name):lower() or (type(sub) == "string" and b == sub:lower()) then return nil end
    end
    local key = "hearth|" .. tostring(g.id) .. "|" .. tostring(town.key)
    local seen = CharDB()
    local first = seen and seen[key]
    if first and Clock() - first > TP.SHOW_FOR then return nil end
    local w, h = WI.MapYards(town.map)
    local function dist(s)
        local map, nx, ny = E:GetStepPoint(s)
        if map ~= town.map or not nx then return nil end
        return WI.Dist(nx * 100, ny * 100, town.x, town.y, w, h)
    end
    local trip = TP.ReturnTrip(g.steps, idx, dist, StepTimer(g))
    if not trip then return nil end
    if not first then Remember(key, Clock()) end
    local text
    if trip.seconds then
        text = (L["Set your hearthstone at %s now; the route comes back here in about %s."]):format(name, TP.Format(trip.seconds))
        local HW = E.HearthWait
        local cd = HW and HW.CooldownLeft and HW.CooldownLeft()
        if cd and cd > trip.seconds then
            text = text .. " " .. (L["Your hearthstone will still be cooling down then (about %s more)."]):format(TP.Format(cd - trip.seconds))
        end
    else
        text = (L["Set your hearthstone at %s now; the route comes back here later."]):format(name)
    end
    return { key = key, text = text }
end

---------------------------------------------------------------------------
-- b. The next long trip, by a flight path you know (pure with `pos`, `plan`)
---------------------------------------------------------------------------
-- What a flight plan really takes: the walk to the flight master, the
-- wait there (TP.FLIGHT_WAIT each time you board), the flight and the walk
-- at the end. plan = Travel:Plan's plan (its cost has the walks and the
-- flight, not the wait). Returns { total, wait, fly, walkEnd, saved } or
-- nil. Pure.
function TP.FlightTrip(route)
    if type(route) ~= "table" or not Num(route.cost) or not Num(route.walkCost) then return nil end
    local wait, fly, walkEnd, flying = 0, 0, 0, false
    local flyKnown, endKnown, lastFly = true, true, 0
    for i, leg in ipairs(route.legs or {}) do if leg.kind == "fly" then lastFly = i end end
    if lastFly == 0 then return nil end
    for i, leg in ipairs(route.legs or {}) do
        local secs = Num(leg.seconds)
        if leg.kind == "fly" then
            if not flying then wait = wait + TP.FLIGHT_WAIT end
            flying = true
            if secs then fly = fly + secs else flyKnown = false end
        else
            flying = false
            if i > lastFly and leg.kind == "walk" then
                if secs then walkEnd = walkEnd + secs else endKnown = false end
            end
        end
    end
    local total = route.cost + wait
    return { total = total, wait = wait, fly = flyKnown and fly or nil, walkEnd = endKnown and walkEnd or nil,
        saved = route.walkCost - total }
end

-- pos(step) -> { cont, x, y } or nil; plan(a, b) -> Travel:Plan's plan or nil.
-- Returns { after = step index, from, to, saved, wait, fly, walkEnd } or nil.
function TP.NextFlight(steps, idx, pos, plan)
    local prev, prevIdx
    for i = idx or 1, math.min(#(steps or {}), (idx or 1) + TP.LOOKAHEAD) do
        local p = pos(steps[i])
        if p then
            if prev and prev.cont == p.cont then
                local dx, dy = prev.x - p.x, prev.y - p.y
                if math.sqrt(dx * dx + dy * dy) >= TP.LONG then
                    local route = plan(prev, p)
                    if not route then return nil end
                    local fly
                    for _, leg in ipairs(route.legs or {}) do if leg.kind == "fly" then fly = leg; break end end
                    local trip = fly and TP.FlightTrip(route)
                    if not trip or trip.saved < TP.MIN_FLY_SAVING then return nil end
                    return { after = prevIdx, from = fly.fromName, to = fly.toName, saved = trip.saved,
                        wait = trip.wait, fly = trip.fly, walkEnd = trip.walkEnd }
                end
            end
            prev, prevIdx = p, i
        end
    end
    return nil
end

-- A short time: "30 sec" under a minute, else TP.Format's words.
function TP.Short(seconds)
    seconds = Num(seconds) or 0
    if seconds < 60 then return (L["%d sec"]):format(math.floor(seconds + 0.5)) end
    return TP.Format(seconds)
end

-- The flight tip's words. Pure.
function TP.FlightText(trip, short)
    short = short or function(n) return n end
    local text = (L["After step %d, fly from %s to %s: it saves about %s over going by land (estimate)."]):format(
        trip.after, short(trip.from), short(trip.to), TP.Format(trip.saved))
    if trip.fly and trip.walkEnd then
        text = text .. " " .. (L["Counted: %s at the flight master (a fixed allowance), %s in the air and %s on foot at the end."]):format(
            TP.Short(trip.wait), TP.Short(trip.fly), TP.Short(trip.walkEnd))
    else
        text = text .. " " .. (L["Counted: %s at the flight master (a fixed allowance)."]):format(TP.Short(trip.wait))
    end
    return text
end

function TP:FlightAdvice(g, idx)
    local T = E.Travel
    if not (T and T.Enabled and T:Enabled() and g and idx) then return nil end
    local ok, ctx = pcall(T.Context, T)
    if not ok or type(ctx) ~= "table" or #(ctx.taxi or {}) == 0 then return nil end
    local plain = {}
    for k, v in pairs(ctx) do plain[k] = v end
    plain.hearth = nil
    local function pos(s)
        if type(s) ~= "table" or not E:IsStepApplicable(s) then return nil end
        local cont, x, y = E:GetStepWorldPos(s)
        if cont and x and y then return { cont = cont, x = x, y = y } end
    end
    local trip = TP.NextFlight(g.steps, idx, pos, function(a, b) return T:Plan(a, b, plain) end)
    if not trip then return nil end
    local key = ("fly|%s|%d"):format(tostring(g.id), trip.after)
    local seen = CharDB()
    if seen and seen[key] then return nil end
    return { key = key, text = TP.FlightText(trip, T.ShortName) }
end

---------------------------------------------------------------------------
-- c. The cooldown (HearthWait.lua's line, as plain text)
---------------------------------------------------------------------------
local function Uncolor(s)
    return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

function TP:CooldownAdvice(step, g, idx)
    local HW = E.HearthWait
    if not (HW and HW.Line and step) then return nil end
    local ok, line = pcall(HW.Line, HW, step, g, idx)
    if not ok or type(line) ~= "string" or line == "" then return nil end
    local key = ("wait|%s|%d"):format(tostring(g and g.id), idx or 0)
    local seen = CharDB()
    if seen and seen[key] then return nil end
    return { key = key, text = Uncolor(line) }
end

-- Every advice line for Today: { { key, text } ... } (empty in combat or
-- with the setting off).
function TP:Advice(g, idx, step)
    local out = {}
    if not (g and idx and step) or not E:GetSetting("timePlanAdvice") or Fighting() then return out end
    if UnitOnTaxi and E.Plain(UnitOnTaxi("player")) == true then return out end
    for _, fn in ipairs({ self.HearthAdvice, self.FlightAdvice }) do
        local ok, a = pcall(fn, self, g, idx)
        if ok and a then out[#out + 1] = a end
    end
    local ok, a = pcall(self.CooldownAdvice, self, step, g, idx)
    if ok and a then out[#out + 1] = a end
    return out
end

-- Hide advice lines (their keys) from now on.
function TP:Dismiss(list)
    for _, a in ipairs(list or {}) do
        if a.key then Remember(a.key, a.key:match("^hearth|") and 0 or Clock()) end
    end
end

function TP:ClearSeen()
    if AetherGuideCharDB then AetherGuideCharDB.timePlanSeen = nil end
end

-- The pace log's new step changes make old estimates stale.
E:OnGameEvent("PLAYER_LEVEL_UP", "TimePlan", function() TP:Forget() end)
