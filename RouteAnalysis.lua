-- AetherGuide/RouteAnalysis.lua
-- 8.0 route intelligence, part 3: looking hard at the way to your step.
-- Uses the travel planner (Travel.lua) with what it has learned
-- (RouteKnowledge.lua), the terrain data (TerrainNavigation.lua, Water.lua)
-- and zone levels (ZoneLevels.lua).
--
--   * Movement speed (8025): besides your mount (Travel.lua learns its speed
--     the first time you ride), a faster way of moving on foot you keep up
--     for half a minute (a travel form, an aspect) and your swimming speed
--     are learned from the game (read through E.Plain), and the planner
--     uses the fastest you have. /ag route speed lists them.
--   * What you're missing (8026): a flight path you haven't learned that
--     would save time, a flight you can't pay for, a boat or zeppelin only
--     the other faction can take, a zone above your level at the end, no
--     mount seen yet, the Hearthstone on cooldown when it would help.
--   * There and back (8027): /ag route back times the way there and the way
--     back to where you are now; they often differ (a Hearthstone home,
--     boats that only sail one way, a flight path known at one end).
--   * The ground (8029): for the legs on foot inside a map with terrain data,
--     the way round cliffs and water is measured (a background job), and
--     you're told when there's no dry way (you'll swim) or when swimming
--     straight across is shorter. The data has no heights, so climbs aren't
--     counted, and the planner says so.
--   * /ag route: the way to your step, leg by leg, each with its time and
--     how sure it is (verified, estimated, unverified), the next sailing for
--     a boat leg, contested places on the way and your own quicker way when
--     you've been there before.
--   * Under the step (setting "Route advice"): one line when something
--     above matters (a contested place, a flight path worth learning, your
--     own quicker way, the Hearthstone soon), worked out in the background.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RA = {}
E.RouteAnalysis = RA

RA.SUSTAIN = 30         -- seconds at one speed on foot before it counts
RA.SUSTAIN_SWIM = 5
RA.FLIGHT_SAVING = 120  -- seconds a flight path must save to be worth learning
RA.HEARTH_SAVING = 180
RA.LEVEL_GAP = 3        -- levels under a zone's lowest before it's mentioned
RA.NO_MOUNT_WALK = 180  -- seconds on foot before "no mount" is said
RA.TERRAIN_BEND = 1.25  -- the way round this much longer than straight: say so
RA.ADVICE_SECONDS = 30  -- the line under the step is worked out again this often
RA.TERRAIN_KEEP = 20

E:RegisterSetting({
    key = "routeAdvice", section = "travel", default = true,
    label = "Route advice",
    tooltip = "One line under the step when something about the way there matters: a contested place, a flight path worth learning, your own quicker way, or your Hearthstone soon.",
    onChange = function() RA.advice = nil end,
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Now() return (GetTime and GetTime()) or 0 end
local function T() return E.Travel end
local function Dur(s)
    s = tonumber(s) or 0
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    if s < 90 then return (L["%d sec"]):format(math.floor(s + 0.5)) end
    return (L["%d min"]):format(math.floor(s / 60 + 0.5))
end
RA.Dur = Dur
local function Short(n) local Tr = T(); return Tr and Tr.ShortName and Tr.ShortName(n) or tostring(n) end
local function Copy(t) local o = {}; for k, v in pairs(t or {}) do o[k] = v end; return o end
local function Word(c) return E.ConfidenceLabel and E:ConfidenceLabel(c) or "" end

---------------------------------------------------------------------------
-- Movement speed (8025)
---------------------------------------------------------------------------
local function CharTravel()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    AetherGuideCharDB.travel = AetherGuideCharDB.travel or {}
    return AetherGuideCharDB.travel
end

local run = { kind = nil, speed = 0, since = 0 }
RA.run = run

-- Pure on the facts: what to remember. Returns "form"|"swim"|nil, speed.
function RA.SpeedSample(state, s, now, runSpeed)
    if state.kind == "skip" or type(s) ~= "number" or s <= 0 then run.kind = nil; return nil end
    if run.kind ~= state.kind or math.abs(run.speed - s) > 0.05 then
        run.kind, run.speed, run.since = state.kind, s, now
        return nil
    end
    local need = state.kind == "swim" and RA.SUSTAIN_SWIM or RA.SUSTAIN
    if now - run.since < need then return nil end
    if state.kind == "foot" and s > runSpeed * 1.05 and s < 30 then return "form", s end
    if state.kind == "swim" and s < 30 then return "swim", s end
    return nil
end

function RA:NoteSpeed(now)
    if not GetUnitSpeed then return end
    local s = tonumber(Plain(GetUnitSpeed("player")))
    local state = { kind = "foot" }
    if (UnitOnTaxi and Plain(UnitOnTaxi("player"))) or (IsFlying and Plain(IsFlying()))
        or (IsMounted and Plain(IsMounted())) or (UnitIsDeadOrGhost and Plain(UnitIsDeadOrGhost("player"))) then
        state.kind = "skip"
    elseif IsSwimming and Plain(IsSwimming()) then
        state.kind = "swim"
    end
    local C = T() and T().constants or {}
    local what, v = RA.SpeedSample(state, s, now or Now(), C.RUN_SPEED or 7)
    local t = what and CharTravel()
    if t and what == "form" and v > (t.formSpeed or 0) then t.formSpeed = v; if E.ResetTravelHint then E:ResetTravelHint() end end
    if t and what == "swim" and v > (t.swimSpeed or 0) then t.swimSpeed = v end
end

-- { foot, mount, form, swim, best }: yards a second, learned ones or nil.
function RA:Speeds()
    local t = CharTravel() or {}
    local C = T() and T().constants or {}
    local foot = C.RUN_SPEED or 7
    local out = { foot = foot, mount = t.mountSpeed, form = t.formSpeed, swim = t.swimSpeed }
    out.best = math.max(foot, out.mount or 0, out.form or 0)
    return out
end

function RA.Percent(speed, foot) return math.floor(((speed / foot) - 1) * 100 + 0.5) end

function RA:SpeedLines()
    local s = self:Speeds()
    local out = { L["Running: the game's normal speed."] }
    if s.mount then out[#out + 1] = (L["Riding: %d%% faster than running (learned when you rode)."]):format(RA.Percent(s.mount, s.foot))
    else out[#out + 1] = L["Riding: no mount seen on this character yet. Ride once and travel times use it."] end
    if s.form then out[#out + 1] = (L["Fastest on foot: %d%% faster than running (learned, kept up for half a minute)."]):format(RA.Percent(s.form, s.foot)) end
    if s.swim then out[#out + 1] = (L["Swimming: %d%% of running speed (learned)."]):format(math.floor(s.swim / s.foot * 100 + 0.5)) end
    out[#out + 1] = (L["Travel times use the fastest: %d%% faster than running."]):format(math.max(0, RA.Percent(s.best, s.foot)))
    return out
end

if E.Travel and E.Travel.AddContextHook then
    E.Travel:AddContextHook("routeSpeed", function(ctx)
        local s = RA:Speeds()
        if s.form and s.form > (ctx.speed or 0) then ctx.speed = s.form end
    end)
end
E:RegisterNavigationTask("routeSpeed", 1, nil, function() RA:NoteSpeed() end)

---------------------------------------------------------------------------
-- Where you are and where the step is
---------------------------------------------------------------------------
function RA:Ends(step)
    local Tr = T()
    if not (Tr and step) then return nil end
    local map, x, y = E:GetStepPoint(step)
    local goal = map and Tr.ToWorld(map, x, y)
    local me = Tr:PlayerWorld()
    if not (goal and me) then return nil end
    local R = E.ReferenceWorld
    local pm, px, py
    if R and R.PlayerPoint then pm, px, py = R:PlayerPoint() end
    return me, goal, { map = map, x = x, y = y }, pm and { map = pm, x = px, y = py } or nil
end

---------------------------------------------------------------------------
-- What you're missing (8026). Pure on what's given:
-- facts = { start, goal, goalMap, plan, ctx, level, mounted (speed known),
--   allCtx (every flight path of your side, or nil), known = { [nodeId] = true },
--   money, otherShips (boats and zeppelins of the other side),
--   hearthSpot, hearthLeft (seconds of cooldown), range = { low, high }, zone }
-- Returns { { kind, text, saving } } most useful first.
---------------------------------------------------------------------------
function RA.Access(Tr, f)
    local out = {}
    local plan = f.plan
    local now = plan and plan.cost or f.walkCost or math.huge
    -- A flight path not learned, or not paid for.
    if f.allCtx then
        local all = Tr:Plan(f.start, f.goal, f.allCtx)
        if all and all.cost < now - RA.FLIGHT_SAVING then
            local missing = {}
            for _, leg in ipairs(all.legs) do
                if leg.kind == "fly" then
                    for _, p in ipairs({ { leg.from, leg.fromName }, { leg.to, leg.toName } }) do
                        if p[1].id and not f.known[p[1].id] then missing[#missing + 1] = Short(p[2]) end
                    end
                end
            end
            if #missing > 0 then
                out[#out + 1] = { kind = "flight", saving = now - all.cost, place = missing[1],
                    text = (L["Learn the flight path at %s (talk to its flight master once): it would save about %s."]):format(missing[1], Dur(now - all.cost)) }
            elseif f.money and all.fare and all.fare > f.money then
                out[#out + 1] = { kind = "money", saving = now - all.cost,
                    text = (L["Flying would save about %s, but you can't pay for the flight yet."]):format(Dur(now - all.cost)) }
            end
        end
    end
    -- 9.0 (9027): no way, or a slower one, because of a place you marked blocked.
    if f.ctx and type(f.ctx.blocked) == "table" and next(f.ctx.blocked) then
        local c = Copy(f.ctx)
        c.blocked = nil
        local open = Tr:Plan(f.start, f.goal, c)
        if open and open.cost < now - RA.FLIGHT_SAVING then
            local names = {}
            for key in pairs(f.ctx.blocked) do names[#names + 1] = tostring(key) end
            table.sort(names)
            out[#out + 1] = { kind = "blocked", saving = 0, place = table.concat(names, ", "),
                text = (L["You marked %s as not usable; without it the way would take about %s. /ag route unblock when it works again."]):format(
                    table.concat(names, ", "), Dur(open.cost)) }
            if not plan and f.walkCost == math.huge then
                table.sort(out, function(a, b) return (a.saving or 0) > (b.saving or 0) end)
                return out
            end
        end
    end
    -- No way at all: is it a boat or zeppelin only the other side takes?
    if not plan and f.walkCost == math.huge then
        local any = false
        if f.otherShips and #f.otherShips > 0 then
            local c = Copy(f.ctx)
            c.ships = {}
            for _, s in ipairs(f.ctx.ships or {}) do c.ships[#c.ships + 1] = s end
            for _, s in ipairs(f.otherShips) do c.ships[#c.ships + 1] = s end
            local p = Tr:Plan(f.start, f.goal, c)
            if p then
                for _, leg in ipairs(p.legs) do
                    if leg.kind == "ship" and leg.ship and leg.ship.other then any = true end
                end
            end
        end
        out[#out + 1] = { kind = "noway", saving = 0, text = any
            and L["Only the other faction's boat or zeppelin links these places: look for another way across."]
            or L["No way from here to there is known yet: open a flight master's map so AetherGuide sees your flight paths."] }
    end
    -- The zone at the end is above your level.
    if f.range and f.level and f.range[1] and f.level < f.range[1] - RA.LEVEL_GAP then
        out[#out + 1] = { kind = "level", saving = 0,
            text = (L["It ends in %s, a zone for levels %d-%d; you're level %d."]):format(f.zone or "?", f.range[1], f.range[2] or f.range[1], f.level) }
    end
    -- On foot a long way with no mount known.
    local walk = 0
    if plan then for _, leg in ipairs(plan.legs) do if leg.kind == "walk" then walk = walk + (leg.seconds or 0) end end
    elseif f.walkCost and f.walkCost < math.huge then walk = f.walkCost end
    if not f.mounted and walk >= RA.NO_MOUNT_WALK then
        out[#out + 1] = { kind = "mount", saving = 0, text = L["No mount seen on this character yet, so the times are on foot."] }
    end
    -- The Hearthstone would help but is cooling down.
    if f.hearthSpot and f.hearthLeft and f.hearthLeft > 0 then
        local c = Copy(f.ctx)
        c.hearth = f.hearthSpot
        local p = Tr:Plan(f.start, f.goal, c)
        local used = false
        for _, leg in ipairs(p and p.legs or {}) do if leg.kind == "hearth" then used = true end end
        if used and p.cost + f.hearthLeft < now and now - p.cost >= RA.HEARTH_SAVING then
            out[#out + 1] = { kind = "hearth", saving = now - p.cost - f.hearthLeft,
                text = (L["Your Hearthstone is ready in %s; with it the way takes about %s."]):format(Dur(f.hearthLeft), Dur(p.cost)) }
        end
    end
    table.sort(out, function(a, b) return (a.saving or 0) > (b.saving or 0) end)
    return out
end

-- Every flight path of your side as known, from the reference data (or nil).
function RA:AllFlightsContext(ctx)
    local R = E.ReferenceWorld
    if not (R and R.Enabled and R:Enabled() and R.Data) then return nil end
    local ok, t = pcall(R.Data, R, "transport")
    if not ok or type(t) ~= "table" or type(t.flightNodes) ~= "table" then return nil end
    local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    local mask = side == "Alliance" and 1 or side == "Horde" and 2 or 0
    if mask == 0 then return nil end
    local _, class
    if UnitClass then _, class = UnitClass("player") end
    local c = Copy(ctx)
    c.taxi, c.flightEdges, c.ignoreMoney = {}, {}, true
    local ok2 = {}
    for _, n in ipairs(t.flightNodes) do
        if (n.factionMask == mask or n.factionMask == 3) and (not n.class or n.class == class) and n.worldX then
            ok2[n.id] = true
            c.taxi[#c.taxi + 1] = { id = n.id, name = n.name, cont = n.continentId, x = n.worldX, y = n.worldY }
        end
    end
    for _, p in ipairs(t.flightPaths or {}) do
        if ok2[p.from] and ok2[p.to] and p.accessReview == false and (p.factionMask == mask or p.factionMask == 3) then
            c.flightEdges[p.from] = c.flightEdges[p.from] or {}
            c.flightEdges[p.from][p.to] = { seconds = p.lengthYards / 32 + 20, copper = p.copper }
        end
    end
    return c
end

function RA:OtherShips()
    local Tr = T()
    local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    local mine = side == "Horde" and "H" or (side == "Alliance" and "A" or nil)
    local out = {}
    for _, s in ipairs(Tr.SHIPS or {}) do
        if s.faction and s.faction ~= mine then
            local a, b = Tr.ToWorld(s.a.map, s.a.x, s.a.y), Tr.ToWorld(s.b.map, s.b.x, s.b.y)
            if a and b then a.name, b.name = s.a.name, s.b.name; out[#out + 1] = { kind = s.kind, approx = true, other = true, a = a, b = b } end
        end
    end
    return out
end

local function HearthLeft()
    local getCd = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not getCd then return nil end
    local start, duration = getCd(6948)
    start, duration = Plain(start), Plain(duration)
    if type(start) ~= "number" or type(duration) ~= "number" or start == 0 then return 0 end
    return math.max(0, start + duration - Now())
end

function RA:Facts(me, goal, goalAt, ctx, plan, forHint)
    local Tr = T()
    local known = {}
    for _, n in ipairs(Tr:KnownTaxi()) do if n.id then known[n.id] = true end end
    local ZL, LM = E.ZoneLevels, E.Landmarks
    local low, high
    if ZL and ZL.Range then low, high = ZL:Range(goalAt.map) end
    local d = Tr.Dist(me, goal)
    local s = self:Speeds()
    local walking = d and d / (ctx.speed or 7) or math.huge
    -- Access requires a strictly positive saving over FLIGHT_SAVING.
    -- A nonnegative flight cannot beat a trip that already costs less.
    -- The full planner still gets a complete context on request.
    local all
    if not forHint or (plan and plan.cost or walking) > RA.FLIGHT_SAVING then
        all = self:AllFlightsContext(ctx)
    end
    return {
        start = me, goal = goal, plan = plan, ctx = ctx,
        walkCost = walking,
        allCtx = all, known = known,
        money = GetMoney and Plain(GetMoney()) or nil,
        otherShips = self:OtherShips(),
        hearthSpot = Tr:HearthSpot(), hearthLeft = Tr:HearthReady() and 0 or HearthLeft(),
        range = low and { low, high } or nil, zone = LM and LM.MapName and LM.MapName(goalAt.map) or nil,
        level = UnitLevel and Plain(UnitLevel("player")) or nil, mounted = s.mount ~= nil,
    }
end

---------------------------------------------------------------------------
-- There and back (8027). Pure on the planner: Tr:Plan, start, goal, ctx.
-- Returns { there = { cost, legs, plan }, back = {...}, lines }.
---------------------------------------------------------------------------
local function UsesHearth(plan)
    for _, leg in ipairs(plan and plan.legs or {}) do if leg.kind == "hearth" then return true end end
    return false
end

local function Main(plan)
    for _, leg in ipairs(plan and plan.legs or {}) do
        if leg.kind == "fly" then return (L["fly %s to %s"]):format(Short(leg.fromName), Short(leg.toName))
        elseif leg.kind == "ship" then return (leg.shipKind == "zeppelin" and L["zeppelin to %s"] or L["boat to %s"]):format(Short(leg.toName))
        elseif leg.kind == "hearth" then return (L["Hearthstone to %s"]):format(Short(leg.toName)) end
    end
    return L["on foot"]
end

function RA.BothWays(Tr, start, goal, ctx)
    local speed = (ctx.speed and ctx.speed > 0) and ctx.speed or 7
    local d = Tr.Dist(start, goal)
    local walk = d and d / speed or math.huge
    local there = Tr:Plan(start, goal, ctx)
    local backCtx = Copy(ctx)
    if UsesHearth(there) then backCtx.hearth = nil end
    local back = Tr:Plan(goal, start, backCtx)
    local tCost = there and there.cost or walk
    local bCost = back and back.cost or walk
    local out = { there = { cost = tCost, plan = there }, back = { cost = bCost, plan = back }, lines = {} }
    local function Line(fmt, cost, plan)
        if cost == math.huge then return (fmt):format(L["no way known"], "") end
        return (fmt):format(Dur(cost), Main(plan))
    end
    out.lines[1] = Line(L["There: about %s (%s)."], tCost, there)
    out.lines[2] = Line(L["Back: about %s (%s)."], bCost, back)
    if tCost < math.huge and bCost < math.huge and math.abs(tCost - bCost) >= math.max(60, 0.25 * math.min(tCost, bCost)) then
        local quick = bCost < tCost and L["The way back is quicker"] or L["The way there is quicker"]
        local why
        if UsesHearth(back) and not UsesHearth(there) then why = L["your Hearthstone takes you home"]
        elseif UsesHearth(there) then why = L["your Hearthstone is used on the way there"]
        else
            for _, leg in ipairs(((bCost < tCost) and back or there or {}).legs or {}) do
                if leg.kind == "ship" and leg.ship and leg.ship.directed then why = L["a boat only sails one way"] end
            end
            why = why or L["the flight paths and boats differ each way"]
        end
        out.lines[3] = ("%s: %s."):format(quick, why)
    end
    return out
end

---------------------------------------------------------------------------
-- The ground (8029): a leg on foot inside one map, measured on the terrain
-- data in the background. done(result) with
-- { straight, around (yards or nil: no dry way), water (crosses water), none (no data) }.
---------------------------------------------------------------------------
RA.terrain = {}
RA.terrainOrder = {}

-- 9.0 (9028): how far the terrain data can vouch for a leg on foot.
--   "checked"      a dry way was found round cliffs and water (heights are
--                  still not in the data, so climbs aren't counted);
--   "noway"        both ends are on the data and no dry way joins them;
--   "uncertain"    the data can't place an end (a building, a cave, a
--                  ledge), or the search stopped before it finished;
--   "unsupported"  no terrain data for this map.
function RA.TerrainSupport(r)
    if not r then return nil end
    if r.none then return "unsupported" end
    if r.around then return "checked" end
    if r.unplaced or r.why == "search limit" or r.why == "search error" or r.why == "endpoint unavailable" then return "uncertain" end
    return "noway"
end

RA.SUPPORT_WORDS = {
    checked = L["checked on the terrain data"],
    noway = L["no dry way on the terrain data"],
    uncertain = L["uncertain"],
    unsupported = L["not covered by the terrain data"],
}

function RA.TerrainWords(r, swim)
    if not r then return nil end
    if r.none then return L["No terrain data for this map: the time is for a straight line."] end
    local support = RA.TerrainSupport(r)
    if support == "uncertain" then
        if r.unplaced then
            return L["The terrain data can't place one end of this leg (indoors, a cave or a ledge?): the way is uncertain and the time is for a straight line."]
        end
        return L["The terrain search gave up before finding a way: the way is uncertain and the time is for a straight line."]
    end
    if not r.around then
        if r.water then
            if swim then return (L["No dry way there: you'll swim part of it, at %d%% of running speed."]):format(swim) end
            return L["No dry way there: you'll swim part of it, which is slower than running."]
        end
        return L["The terrain data finds no way on foot (a cliff or a cave?): the arrow points straight."]
    end
    local W = E.Water
    if W and W.SwimWorthIt and W.SwimWorthIt(r.around, r.straight, r.water) then
        return (L["Swimming straight across is shorter: about %d yards against %d around the water."]):format(
            math.floor(r.straight + 0.5), math.floor(r.around + 0.5))
    end
    if r.straight > 0 and r.around >= r.straight * RA.TERRAIN_BEND then
        return (L["On foot the way bends round cliffs and water: about %d yards, %.1f times the straight line."]):format(
            math.floor(r.around + 0.5), r.around / r.straight)
    end
    return nil
end

function RA:Terrain(map, x, y, gx, gy, done)
    local N, R, W = E.TerrainNavigation, E.ReferenceWorld, E.Water
    local key = ("%s:%.3f:%.3f:%.3f:%.3f"):format(tostring(map), x, y, gx, gy)
    if RA.terrain[key] then return done(RA.terrain[key]) end
    local z = N and R and W and W.Zone and W.Zone(map)
    local function Keep(r)
        RA.terrain[key] = r
        RA.terrainOrder[#RA.terrainOrder + 1] = key
        while #RA.terrainOrder > RA.TERRAIN_KEEP do RA.terrain[table.remove(RA.terrainOrder, 1)] = nil end
        done(r)
    end
    if not z then return Keep({ none = true }) end
    local straight = N:Distance(z, x, y, gx, gy)
    local water = W.Crosses(z, x, y, gx, gy)
    local a, b = N:Locate(z, x, y), N:Locate(z, gx, gy)
    if not a or not b then return Keep({ straight = straight, water = water, around = nil, unplaced = true }) end
    if a == b then return Keep({ straight = straight, water = water, around = straight }) end
    local co = coroutine.create(function() return N:Search(z, a, b, true) end)
    local function Step()
        local ok, path, why = coroutine.resume(co)
        if not ok then Keep({ straight = straight, water = water, why = "search error" }); return true end
        if coroutine.status(co) == "dead" then
            Keep({ straight = straight, water = water, around = path and path.yards or nil, why = not path and why or nil })
            return true
        end
        return false
    end
    if not (E.AddJob and E:AddJob("routeTerrain" .. key, Step, { owner = "RouteAnalysis" })) then
        while not Step() do end
    end
end

-- The legs on foot that lie inside one map: { { map, x, y, gx, gy, leg } }.
function RA:FootLegs(plan, me, goal, goalAt, hereAt)
    local out = {}
    local function MapPos(p, map)
        if not (C_Map and C_Map.GetMapPosFromWorldPos and p and map) then return nil end
        local vec = CreateVector2D and CreateVector2D(p.x, p.y) or { x = p.x, y = p.y }
        local ok, m, pos = pcall(C_Map.GetMapPosFromWorldPos, p.cont, vec, map)
        if not (ok and m == map and pos) then return nil end
        local px, py = pos.x, pos.y
        if pos.GetXY then px, py = pos:GetXY() end
        if type(px) == "number" and type(py) == "number" and px >= 0 and px <= 1 and py >= 0 and py <= 1 then return px, py end
    end
    if not plan then
        if hereAt and hereAt.map == goalAt.map then out[1] = { map = goalAt.map, x = hereAt.x, y = hereAt.y, gx = goalAt.x, gy = goalAt.y } end
        return out
    end
    local legs = plan.legs
    local first, last = legs[1], legs[#legs]
    if first and first.kind == "walk" and hereAt then
        local tx, ty = MapPos(first.to, hereAt.map)
        if tx then out[#out + 1] = { map = hereAt.map, x = hereAt.x, y = hereAt.y, gx = tx, gy = ty, leg = first } end
    end
    if last and last ~= first and last.kind == "walk" then
        local fx, fy = MapPos(last.from, goalAt.map)
        if fx then out[#out + 1] = { map = goalAt.map, x = fx, y = fy, gx = goalAt.x, gy = goalAt.y, leg = last } end
    end
    return out
end

---------------------------------------------------------------------------
-- /ag route: the whole picture for your step
---------------------------------------------------------------------------
local function LegLine(leg)
    local what
    if leg.kind == "walk" then what = leg.toName and (L["Head to %s"]):format(Short(leg.toName)) or L["Head to the step"]
    elseif leg.kind == "fly" then what = (L["Fly from %s to %s"]):format(Short(leg.fromName), Short(leg.toName))
    elseif leg.kind == "ship" then what = (leg.shipKind == "zeppelin" and L["Take the zeppelin to %s"] or L["Take the boat to %s"]):format(Short(leg.toName))
    elseif leg.kind == "hearth" then what = (L["Hearth to %s"]):format(Short(leg.toName)) end
    local line = (L["%s: about %s (%s)"]):format(what or "?", Dur(leg.seconds or 0), Word(leg.conf))
    if leg.kind == "ship" then
        if leg.wait then line = line .. " " .. (L["- the next one leaves in about %s, an estimate from the sailings seen"]):format(Dur(leg.wait))
        else line = line .. " " .. L["- sailing times not known yet, so the wait is a guess"] end
    elseif leg.source == "learned" then line = line .. " " .. L["- your own times"]
    elseif leg.source == "timed" then line = line .. " " .. L["- timed once"] end
    return line
end
RA.LegLine = LegLine

function RA:Report(step, extra)
    local Tr = T()
    if not Tr then return { L["Travel planning isn't loaded."] } end
    local me, goal, goalAt, hereAt = self:Ends(step)
    if not me then return { L["Your step has no place to go to, or your spot can't be read here."] } end
    local ctx = Tr:Context()
    local plan = Tr:Plan(me, goal, ctx)
    local lines = {}
    local d = Tr.Dist(me, goal)
    if plan then
        lines[#lines + 1] = (L["The way to your step (%s):"]):format(Word(plan.conf))
        for i, leg in ipairs(plan.legs) do lines[#lines + 1] = ("  %d. %s"):format(i, LegLine(leg)) end
        lines[#lines + 1] = "  " .. (L["In all about %s, against %s on foot."]):format(Dur(plan.cost),
            plan.walkCost < math.huge and Dur(plan.walkCost) or L["no way"])
    elseif d then
        lines[#lines + 1] = (L["Running there is quickest: about %s (%s)."]):format(Dur(d / (ctx.speed or 7)), Word(0.5))
    else
        lines[#lines + 1] = L["No way from here to there is known yet."]
    end
    local s = self:Speeds()
    if s.best > s.foot then lines[#lines + 1] = (L["Times are for moving %d%% faster than running."]):format(RA.Percent(s.best, s.foot)) end
    local facts = self:Facts(me, goal, goalAt, ctx, plan)
    local access = RA.Access(Tr, facts)
    for _, a in ipairs(access) do lines[#lines + 1] = L["Check: "] .. a.text end
    self:Remember(plan, ctx, facts, access)
    local RK = E.RouteKnowledge
    if RK then
        local now = time and time() or 0
        for i, e in ipairs(RK:BusyOnPlan(plan, me, goal)) do
            if i > 3 then break end
            lines[#lines + 1] = L["Contested lately: "] .. RK.SpotWords(e, now) .. "."
        end
        if hereAt then
            local mine = RK:Personal(hereAt.map, hereAt.x, hereAt.y, goalAt.map, goalAt.x, goalAt.y)
            local best = mine[1]
            if best then
                lines[#lines + 1] = (L["Your own way (%s, %d times): %s, about %s."]):format(Word(best.conf), best.n, best.words, Dur(best.seconds))
            end
        end
    end
    if extra then extra(plan, me, goal, goalAt, hereAt) end
    return lines
end

function RA:PrintTerrain(plan, me, goal, goalAt, hereAt)
    local legs = self:FootLegs(plan, me, goal, goalAt, hereAt)
    local s = self:Speeds()
    local swim = s.swim and math.floor(s.swim / s.foot * 100 + 0.5) or nil
    if #legs > 0 then Say(L["The ground: heights aren't in the terrain data, so climbs aren't counted."]) end
    for _, f in ipairs(legs) do
        self:Terrain(f.map, f.x, f.y, f.gx, f.gy, function(r)
            local w = RA.TerrainWords(r, swim)
            local support = RA.SUPPORT_WORDS[RA.TerrainSupport(r) or ""]
            if w then Say(L["The ground: "] .. w)
            elseif support then Say(L["The ground: "] .. (L["this leg is %s."]):format(support)) end
        end)
    end
end

function RA:BackLines(step)
    local Tr = T()
    local me, goal = self:Ends(step)
    if not me then return { L["Your step has no place to go to, or your spot can't be read here."] } end
    local r = RA.BothWays(Tr, me, goal, Tr:Context())
    local out = { L["To your step and back to where you are:"] }
    for _, l in ipairs(r.lines) do out[#out + 1] = "  " .. l end
    return out
end

---------------------------------------------------------------------------
-- The line under the step (worked out in the background, at most every 30 s)
---------------------------------------------------------------------------
RA.advice = nil -- { step, at, line }

function RA:AdviceFor(step)
    local Tr = T()
    local me, goal, goalAt, hereAt = self:Ends(step)
    if not (Tr and me) then return nil end
    local ctx = Tr:Context()
    local plan = Tr:Plan(me, goal, ctx)
    local RK = E.RouteKnowledge
    if RK then
        local busy = RK:BusyOnPlan(plan, me, goal)[1]
        if busy then return L["Contested lately: "] .. RK.SpotWords(busy, time and time() or 0) .. "." end
    end
    local facts = self:Facts(me, goal, goalAt, ctx, plan, true)
    local list = RA.Access(Tr, facts)
    self:Remember(plan, ctx, facts, list)
    for _, a in ipairs(list) do
        if a.kind == "flight" or a.kind == "hearth" then return a.text end
    end
    if RK and hereAt then
        local best = RK:Personal(hereAt.map, hereAt.x, hereAt.y, goalAt.map, goalAt.x, goalAt.y)[1]
        local now = plan and plan.cost or nil
        if best and now and best.n >= 2 and best.seconds < now - 60 then
            return (L["Your own way here was quicker (%s): %s, about %s."]):format(Word(best.conf), best.words, Dur(best.seconds))
        end
    end
    return nil
end

function RA:AdviceLine(step)
    if not step or E:GetSetting("routeAdvice") == false then return nil end
    if UnitOnTaxi and Plain(UnitOnTaxi("player")) then return nil end
    if E.IsHardcoreProfile and E:IsHardcoreProfile() then return nil end
    if E.GetActiveStep and step ~= E:GetActiveStep() then return nil end
    local a = RA.advice
    local now = Now()
    if a and a.step == step and now - a.at < RA.ADVICE_SECONDS then return a.line end
    if not RA.adviceBusy then
        RA.adviceBusy = true
        local function Work()
            RA.adviceBusy = false
            local ok, line = pcall(RA.AdviceFor, RA, step)
            RA.advice = { step = step, at = Now(), line = ok and line or nil }
            return true
        end
        if not (E.AddJob and E:AddJob("routeAdvice", Work, { owner = "RouteAnalysis", noCombat = true })) then
            RA.adviceBusy = false
            RA.advice = { step = step, at = now, line = nil }
        end
    end
    return a and a.step == step and a.line or nil
end

if E.RegisterNoteLine then
    E:RegisterNoteLine("routeAdvice", function(step)
        local line = RA:AdviceLine(step)
        return line and (AetherGuide:ThemeText("|cff9fd0ff") .. line .. "|r") or nil
    end, 18)
end
if E.RegisterCallback then E:RegisterCallback("STEP_CHANGED", function() RA.advice = nil end) end

---------------------------------------------------------------------------
-- 9.0 (9135): why the way changed. Each time the way is worked out (/ag
-- route, the line under the step) a short summary is kept for this session;
-- /ag route why compares the last two and says whether the change came
-- from travel (something blocked or back, the Hearthstone, a new flight
-- path), from stops you moved past, or from the way being less sure.
---------------------------------------------------------------------------
local function WayKey(plan)
    if not plan then return "walk" end
    local parts = {}
    for _, leg in ipairs(plan.legs or {}) do
        parts[#parts + 1] = leg.kind .. ((leg.kind == "fly" or leg.kind == "ship" or leg.kind == "hearth") and (":" .. tostring(leg.toName)) or "")
    end
    return table.concat(parts, ";")
end
RA.WayKey = WayKey

-- A summary of the way now. Pure on its inputs.
function RA.Summary(plan, ctx, facts, idx, guideId, now)
    local blocked = {}
    for k in pairs(ctx and ctx.blocked or {}) do blocked[#blocked + 1] = tostring(k) end
    table.sort(blocked)
    local known = 0
    for _ in pairs(facts and facts.known or {}) do known = known + 1 end
    return { idx = idx, guide = guideId, way = WayKey(plan), words = plan and Main(plan) or L["on foot"],
        cost = plan and plan.cost or (facts and facts.walkCost), conf = plan and plan.conf or nil,
        blocked = table.concat(blocked, ", "), known = known,
        hearth = facts and facts.hearthSpot ~= nil and facts.hearthLeft == 0 or false, at = now }
end

function RA:Remember(plan, ctx, facts, access)
    local _, idx, g = E:GetActiveStep()
    local snap = RA.Summary(plan, ctx, facts, idx, g and g.id, Now())
    local last = RA.snaps and RA.snaps[2]
    if last and last.way == snap.way and last.idx == snap.idx and last.blocked == snap.blocked
        and last.hearth == snap.hearth and last.known == snap.known and last.conf == snap.conf then
        last.at = snap.at
        return
    end
    RA.snaps = { last, snap }
end

local function Level(c) return c and E:ConfidenceLevel(c) or nil end
local RANK = { verified = 3, estimated = 2, unverified = 1 }

-- What changed between two summaries: { { kind, text } } with kind
-- "step", "missed", "travel", "uncertain", "position" or "same". missed =
-- the steps between that weren't done. Pure.
function RA.Deviation(old, new, missed)
    local out = {}
    if not (old and new) then return { { kind = "same", text = L["Nothing to compare yet: /ag route works the way out, then again after it changes."] } } end
    if old.guide == new.guide and old.idx and new.idx and old.idx ~= new.idx then
        if missed and #missed > 0 then
            out[#out + 1] = { kind = "missed", text = (L["You moved past step %s without finishing it, so the way now goes to step %d."]):format(
                table.concat(missed, ", "), new.idx) }
        else
            out[#out + 1] = { kind = "step", text = (L["Step %d is behind you; the way now goes to step %d."]):format(old.idx, new.idx) }
        end
    end
    if old.blocked ~= new.blocked then
        out[#out + 1] = { kind = "travel", text = new.blocked ~= "" and (L["Travel availability: you marked %s as not usable."]):format(new.blocked)
            or L["Travel availability: everything you had blocked is back in travel."] }
    end
    if old.hearth ~= new.hearth then
        out[#out + 1] = { kind = "travel", text = new.hearth and L["Travel availability: your Hearthstone is ready again."]
            or L["Travel availability: your Hearthstone can't be used now (cooling down or not in your bags)."] }
    end
    if (new.known or 0) > (old.known or 0) then
        out[#out + 1] = { kind = "travel", text = (L["Travel availability: you learned %d more flight paths."]):format(new.known - old.known) }
    end
    local lo, ln = Level(old.conf), Level(new.conf)
    if (RANK[ln] or 3) < (RANK[lo] or 3) then
        out[#out + 1] = { kind = "uncertain", text = (L["The way is less sure now: %s before, %s now."]):format(E:ConfidenceLabel(old.conf),
            E:ConfidenceLabel(new.conf)) }
    end
    if old.way ~= new.way and #out == 0 then
        out[#out + 1] = { kind = "position", text = (L["The way changed from %s to %s: from where you are now, not from travel or the steps."]):format(
            old.words or "?", new.words or "?") }
    end
    if #out == 0 then out[1] = { kind = "same", text = (L["The way hasn't changed: %s."]):format(new.words or "?") } end
    return out
end

function RA:WhyLines()
    local snaps = RA.snaps or {}
    local old, new = snaps[1], snaps[2]
    local missed = {}
    local g = E.GetActiveGuide and E:GetActiveGuide()
    if old and new and g and old.guide == g.id and new.guide == g.id and old.idx and new.idx and new.idx > old.idx then
        for i = old.idx, new.idx - 1 do
            local check = E.StepChecks and E.StepChecks.IsStepComplete
            local s = g.steps[i]
            local ok, done = pcall(check or function() return true end, s, i, g)
            if ok and not done and s and E:IsStepApplicable(s) then missed[#missed + 1] = tostring(i) end
        end
    end
    local out = {}
    for _, r in ipairs(RA.Deviation(old, new, missed)) do out[#out + 1] = r.text end
    return out
end

---------------------------------------------------------------------------
-- 9.0 (9138): what would open a way you can't use yet. Each thing the
-- route check finds missing (a flight path not learned, a fare, a blocked
-- boat, a mount) becomes a checklist item with what it needs. You can mark
-- one done yourself (/ag route unlocks done <n>); that's kept as your own
-- confirmation, and the planner still goes by what the game shows.
---------------------------------------------------------------------------
RA.UNLOCK_KEEP = 50
RA.UNLOCK_NEEDS = {
    flight = { L["Go to the flight master there (your side's)."], L["Talk to them once: the path is learned."], L["Open any flight master's map so AetherGuide sees it."] },
    money = { L["Have the fare in your bags when you talk to the flight master."] },
    blocked = { L["Check it works again (the boat sails, the flight master talks to you)."], L["Then /ag route unblock it."] },
    noway = { L["Open a flight master's map so AetherGuide sees your flight paths, or find another way across."] },
    mount = { L["Ride a mount once so AetherGuide learns its speed."] },
    hearth = { L["Wait for your Hearthstone's cooldown."] },
    level = { L["Level up before you go: the zone at the end is above you."] },
}

local function Unlocks(create)
    local db = AetherGuideCharDB
    if type(db) ~= "table" then return create and {} or nil end
    if type(db.travelUnlocks) ~= "table" then
        if not create then return nil end
        db.travelUnlocks = {}
    end
    return db.travelUnlocks
end
RA.Unlocks = Unlocks

function RA.UnlockKey(a) return tostring(a.kind) .. ":" .. tostring(a.place or ""):lower() end

-- The checklist: { { key, text, needs, confirmed (time or nil) } }. Pure.
function RA.UnlockChecklist(access, confirmed)
    local out = {}
    for _, a in ipairs(access or {}) do
        if RA.UNLOCK_NEEDS[a.kind] then
            local key = RA.UnlockKey(a)
            local c = type(confirmed) == "table" and confirmed[key]
            out[#out + 1] = { key = key, kind = a.kind, text = a.text, needs = RA.UNLOCK_NEEDS[a.kind], confirmed = type(c) == "table" and c.at or nil }
        end
    end
    return out
end

local function Date(t)
    if not t or not date then return "?" end
    return date("%Y-%m-%d", t)
end

function RA.UnlockLines(list)
    if #list == 0 then return { L["Nothing to unlock on the way to this step."] } end
    local out = {}
    for i, it in ipairs(list) do
        out[#out + 1] = ("%d. %s%s"):format(i, it.confirmed and "[x] " or "[ ] ", it.text)
        for _, n in ipairs(it.needs) do out[#out + 1] = "     - " .. n end
        if it.confirmed then
            out[#out + 1] = "     " .. (L["Confirmed by you on %s. The planner still goes by what the game shows."]):format(Date(it.confirmed))
        end
    end
    out[#out + 1] = L["/ag route unlocks done <n> marks one done yourself; /ag route unlocks clear forgets your marks."]
    return out
end

function RA:UnlockList(step)
    local Tr = T()
    local me, goal, goalAt = self:Ends(step)
    if not (Tr and me) then return nil end
    local ctx = Tr:Context()
    local plan = Tr:Plan(me, goal, ctx)
    return RA.UnlockChecklist(RA.Access(Tr, self:Facts(me, goal, goalAt, ctx, plan)), Unlocks(false))
end

function RA.Confirm(store, item, now)
    store[item.key] = { at = now, text = item.text }
    local n, oldest, at = 0, nil, nil
    repeat
        n, oldest, at = 0, nil, nil
        for k, v in pairs(store) do
            n = n + 1
            local t = type(v) == "table" and tonumber(v.at) or 0
            if not at or t < at then oldest, at = k, t end
        end
        if n > RA.UNLOCK_KEEP then store[oldest] = nil end
    until n <= RA.UNLOCK_KEEP
end

---------------------------------------------------------------------------
-- 9.0 (9139): getting back. For a destination (your step, your
-- Hearthstone's inn, or a flight path you know), the Hearthstone (ready or
-- how long, and where it goes), portals in the travel data, walking in a
-- straight line and the planner's best way, side by side.
---------------------------------------------------------------------------
-- hearth = { ready, left (seconds), spot (world point), name }. Pure on the planner.
function RA.ReturnOptions(Tr, start, dest, ctx, hearth)
    local out = {}
    local speed = (ctx.speed and ctx.speed > 0) and ctx.speed or 7
    local d = Tr.Dist(start, dest)
    -- Hearthstone
    if not (hearth and hearth.name) then
        out[#out + 1] = { kind = "hearth", text = L["Hearthstone: no home inn known for this character."] }
    else
        local onFoot = hearth.spot and Tr.Dist(hearth.spot, dest)
        local after = onFoot and (L[", then about %s on foot"]):format(Dur(onFoot / speed)) or (hearth.spot and L[", then no way on foot known"] or "")
        if hearth.ready then
            out[#out + 1] = { kind = "hearth", seconds = onFoot and onFoot / speed + 10, text = (L["Hearthstone: ready, to %s%s."]):format(hearth.name, after) }
        else
            out[#out + 1] = { kind = "hearth", seconds = onFoot and (hearth.left or 0) + onFoot / speed + 10,
                text = (L["Hearthstone: ready in %s, to %s%s."]):format(Dur(hearth.left or 0), hearth.name, after) }
        end
    end
    -- Portals the travel data knows
    local portals = 0
    for _, sh in ipairs(ctx.ships or {}) do if sh.kind == "portal" then portals = portals + 1 end end
    if portals == 0 then
        out[#out + 1] = { kind = "portal", text = L["Portals: none in the add-on's travel data."] }
    else
        out[#out + 1] = { kind = "portal", text = (L["Portals: %d in the travel data; the planner's way below uses them when they help."]):format(portals) }
    end
    -- Walking
    if d then
        out[#out + 1] = { kind = "walk", seconds = d / speed, text = (L["Walking: about %s in a straight line (cliffs and water not counted)."]):format(Dur(d / speed)) }
    else
        out[#out + 1] = { kind = "walk", text = L["Walking: no way on foot (another continent)."] }
    end
    -- The planner's best way without the Hearthstone
    local c = Copy(ctx)
    c.hearth = nil
    local plan = Tr:Plan(start, dest, c)
    if plan then out[#out + 1] = { kind = "plan", seconds = plan.cost, text = (L["Best other way: about %s (%s)."]):format(Dur(plan.cost), Main(plan)) } end
    local best
    for _, o in ipairs(out) do if o.seconds and (not best or o.seconds < best.seconds) then best = o end end
    if best then out[#out + 1] = { kind = "best", text = (L["Quickest of these: %s"]):format(best.text) } end
    return out
end

-- The destination asked for: the step, home or a known flight path. Returns world point and name.
function RA:ReturnDest(arg, step)
    local Tr = T()
    arg = tostring(arg or "")
    if arg == "" or arg == "step" then
        local _, goal = self:Ends(step)
        return goal, L["your step"]
    end
    if arg == "home" or arg == "hearth" or arg == "inn" then
        local spot = Tr:HearthSpot()
        return spot, spot and spot.name
    end
    for _, n in ipairs(Tr:KnownTaxi()) do
        if type(n.name) == "string" and n.name:lower():find(arg, 1, true) then return n, n.name end
    end
    return nil
end

function RA:ReturnLines(arg, step)
    local Tr = T()
    if not Tr then return { L["Travel planning isn't loaded."] } end
    local me = Tr:PlayerWorld()
    local dest, name = self:ReturnDest(arg, step)
    if not me then return { L["Your spot can't be read here."] } end
    if not dest then return { L["Pick a destination: your step (the default), home, or a flight path you know by name."] } end
    local bind = GetBindLocation and Plain(GetBindLocation()) or nil
    local hearth = { name = type(bind) == "string" and bind ~= "" and bind or nil, spot = Tr:HearthSpot(), ready = Tr:HearthReady(), left = HearthLeft() }
    local out = { (L["Getting to %s:"]):format(name or "?") }
    for _, o in ipairs(RA.ReturnOptions(Tr, me, dest, Tr:Context(), hearth)) do out[#out + 1] = "  " .. o.text end
    return out
end

local function Show(title, lines)
    if title then Say(title) end
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

-- /ag route why | unlocks [done <n>|clear] | return [place]. True when handled.
function RA:More(word, arg)
    local step = E.GetActiveStep and E:GetActiveStep()
    if word == "why" then
        Show(L["Why the way changed:"], self:WhyLines())
        return true
    elseif word == "unlocks" or word == "unlock" then
        local sub, n = tostring(arg or ""):match("^(%S*)%s*(.-)$")
        if sub == "clear" then
            if AetherGuideCharDB then AetherGuideCharDB.travelUnlocks = nil end
            Say(L["Your travel unlock marks are forgotten."])
            return true
        end
        local list = self:UnlockList(step)
        if not list then Say(L["Your step has no place to go to, or your spot can't be read here."]) return true end
        if sub == "done" then
            local it = list[tonumber(n) or 0]
            if not it then Say(L["Which one? /ag route unlocks lists them by number."]) return true end
            RA.Confirm(Unlocks(true), it, time and time() or 0)
            list = self:UnlockList(step)
        end
        Show(L["What would open a better way:"], RA.UnlockLines(list))
        return true
    elseif word == "return" then
        Show(nil, self:ReturnLines(arg, step))
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- /ag route
---------------------------------------------------------------------------
local function Show(title, lines)
    if title then Say(title) end
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

local function OnOff(key, word, label)
    if word == "on" or word == "off" then
        E:SetSetting(key, word == "on")
        Say((word == "on" and L["%s: on."] or L["%s: off."]):format(label))
        return true
    end
end

E:RegisterSlash("route", function(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word, arg = (word or ""):lower(), (arg or ""):lower()
    local step = E.GetActiveStep and E:GetActiveStep()
    local RK = E.RouteKnowledge
    if word == "back" then
        return Show(nil, RA:BackLines(step))
    elseif word == "speed" then
        return Show(L["How fast you move:"], RA:SpeedLines())
    elseif word == "learn" then
        if arg == "clear" and RK then RK:Clear("times"); return Say(L["Your learned travel times and routes are forgotten."]) end
        if OnOff("routeLearning", arg, L["Learn my travel times"]) then return end
        return Say((L["Learning your travel times is %s. /ag route learn on, off or clear."]):format(
            (RK and RK:Learning()) and L["on"] or L["off"]))
    elseif word == "busy" then
        if arg == "clear" and RK then RK:Clear("busy"); return Say(L["Contested places are forgotten."]) end
        if OnOff("routeCongestion", arg, L["Remember contested places"]) then return end
        local spots = RK and RK.Spots() or {}
        local list, now = {}, time and time() or 0
        for _, e in pairs(spots) do if type(e) == "table" then list[#list + 1] = e end end
        table.sort(list, function(a, b) return (a.at or 0) > (b.at or 0) end)
        if #list == 0 then
            return Say((L["No contested places noted. Remembering them is %s: /ag route busy on, off or clear."]):format(
                (RK and RK:Watching()) and L["on"] or L["off"]))
        end
        local out = {}
        for i, e in ipairs(list) do if i > 10 then break end; out[#out + 1] = RK.SpotWords(e, now) end
        return Show(L["Contested places you've seen:"], out)
    elseif word == "mine" then
        if not RK then return end
        local all = {}
        for key, e in pairs(RK.Journeys()) do
            if type(e) == "table" and type(e.s) == "table" and #e.s > 0 then all[#all + 1] = e end
        end
        table.sort(all, function(a, b) return (a.at or 0) > (b.at or 0) end)
        if #all == 0 then return Say(L["No routes of your own yet: turn on /ag route learn on and travel."]) end
        local out, LM = {}, E.Landmarks
        for i, e in ipairs(all) do
            if i > 10 then break end
            local from = e.from and LM and LM.MapName and LM.MapName(e.from[1]) or "?"
            local to = e.to and LM and LM.MapName and LM.MapName(e.to[1]) or "?"
            out[#out + 1] = (L["%s to %s: %s, about %s (%s, %d times)"]):format(from, to, RK.WayWords(e.way),
                Dur(RK.Median(e.s)), Word(RK.SampleConfidence(e.s) or 0.5), #e.s)
        end
        return Show(L["Your own routes, newest first:"], out)
    elseif word == "block" or word == "unblock" then
        local Tr = T()
        if not Tr then return end
        if word == "block" and arg ~= "" then
            Tr:Block(arg)
            return Say((L["Travel leaves out %s for this session. /ag route unblock %s puts it back."]):format(arg, arg))
        elseif word == "unblock" and arg ~= "" then
            Tr:Unblock(arg)
            return Say(arg == "all" and L["Every blocked place is back in travel."] or (L["%s is back in travel."]):format(arg))
        end
        local names = {}
        for k in pairs(Tr.blocked or {}) do names[#names + 1] = k end
        table.sort(names)
        if #names == 0 then return Say(L["Nothing blocked. /ag route block <place> leaves a boat, zeppelin or flight path out for this session."]) end
        return Say(L["Left out of travel this session: "] .. table.concat(names, ", "))
    elseif RA:More(word, arg) then
        return
    elseif word ~= "" then
        return Say(L["/ag route: the way to your step. Also: back, speed, learn, busy, mine, block, unblock, why, unlocks, return."])
    end
    Show(nil, RA:Report(step, function(...) RA:PrintTerrain(...) end))
end, L["the way to your step, how sure each leg is, and what you're missing (back, speed, learn, busy, mine, block, unblock, why, unlocks, return)"])
