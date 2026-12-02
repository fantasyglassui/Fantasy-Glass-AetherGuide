-- AetherGuide/Travel.lua
-- Smart travel: works out the quickest way to the current step from the
-- flight paths this character knows, boats and zeppelins, the hearthstone
-- and running, and tells the tracker the first leg ("Fly from Ironforge to
-- Lakeshire"). The arrow points at that leg's flight master or dock.
--
-- Flight paths are learned by opening any flight master's map: the game
-- then lists every node this character can fly to. The hearthstone spot is
-- remembered when you bind it (or matched to a flight path of the same town).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Travel = {}
Engine.Travel = Travel

local HEARTHSTONE_ITEM = 6948
local RUN_SPEED = 7            -- yards a second on foot
local FLY_SPEED = 32           -- yards a second on a flight path
local FLY_DETOUR = 1.3         -- flight paths curve around; straight line x this
local FLY_OVERHEAD = 20        -- talking to the flight master, take-off, landing
local SHIP_COST = 150          -- waiting for the boat or zeppelin plus the trip
local HEARTH_COST = 20         -- cast and loading screen
local HEARTH_MIN_SAVING = 180  -- only suggest the hearthstone when it saves 3+ minutes
local MIN_SAVING = 45          -- seconds a plan must save over running
local MIN_RATIO = 0.8          -- and it must take at most 80% of the running time
local AT_NODE = 40             -- yards: you're at the flight master or dock
Travel.constants = { RUN_SPEED = RUN_SPEED, AT_NODE = AT_NODE }

-- Boats and zeppelins. Zeppelin towers and the Ratchet/Booty Bay piers are
-- placed at their dock masters; the other boat docks are approximate.
-- faction: who can ride it ("A", "H", or nil for both).
Travel.SHIPS = {
    { kind = "zeppelin", faction = "H",
      a = { map = 1411, x = 0.5082, y = 0.1354, name = "Orgrimmar" },
      b = { map = 1420, x = 0.6074, y = 0.5887, name = "Undercity" } },
    { kind = "zeppelin", faction = "H",
      a = { map = 1411, x = 0.5069, y = 0.1289, name = "Orgrimmar" },
      b = { map = 1434, x = 0.3154, y = 0.2936, name = "Grom'gol" } },
    { kind = "zeppelin", faction = "H",
      a = { map = 1420, x = 0.6178, y = 0.5918, name = "Undercity" },
      b = { map = 1434, x = 0.3143, y = 0.2991, name = "Grom'gol" } },
    { kind = "boat",
      a = { map = 1413, x = 0.6354, y = 0.3861, name = "Ratchet" },
      b = { map = 1434, x = 0.2608, y = 0.7335, name = "Booty Bay" } },
    { kind = "boat", faction = "A", approx = true,
      a = { map = 1437, x = 0.0490, y = 0.6340, name = "Menethil Harbor" },
      b = { map = 1445, x = 0.7160, y = 0.5640, name = "Theramore" } },
    { kind = "boat", faction = "A", approx = true,
      a = { map = 1437, x = 0.0460, y = 0.5710, name = "Menethil Harbor" },
      b = { map = 1439, x = 0.3240, y = 0.4380, name = "Auberdine" } },
    { kind = "boat", faction = "A", approx = true,
      a = { map = 1439, x = 0.3320, y = 0.4030, name = "Auberdine" },
      b = { map = 1438, x = 0.5490, y = 0.9680, name = "Rut'theran Village" } },
    { kind = "boat", faction = "A", approx = true,
      a = { map = 1444, x = 0.4330, y = 0.4280, name = "the Feralas coast" },
      b = { map = 1444, x = 0.3100, y = 0.3960, name = "Feathermoon Stronghold" } },
}

---------------------------------------------------------------------------
-- The planner. Pure: everything it needs comes in, so it can be tested.
--
-- start, goal: { cont, x, y } in world yards.
-- ctx.taxi:  list of { name, cont, x, y } this character can fly to
-- ctx.ships: list of { kind, name pairs, a = { cont, x, y, name }, b = {...} }
-- ctx.hearth: { cont, x, y, name } when the hearthstone is ready, else nil
-- ctx.speed: running (or riding) speed in yards a second
--
-- Returns nil when running is best, or a plan:
--   { cost, walkCost, legs = { { kind = "walk"|"fly"|"ship"|"hearth", ... } } }
---------------------------------------------------------------------------
local function Dist(a, b)
    if a.cont ~= b.cont then return nil end
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end
Travel.Dist = Dist

local function ShortName(name)
    return (name or "?"):match("^([^,]+)") or name
end
Travel.ShortName = ShortName

function Travel:Plan(start, goal, ctx)
    if not start or not goal then return nil end
    ctx = ctx or {}
    local speed = (ctx.speed and ctx.speed > 0) and ctx.speed or RUN_SPEED

    -- Points: 1 = you, 2 = the step, then flight paths, docks, the hearth spot.
    local points = { { kind = "start", p = start }, { kind = "goal", p = goal } }
    for _, n in ipairs(ctx.taxi or {}) do
        points[#points + 1] = { kind = "taxi", p = n, name = n.name }
    end
    for si, s in ipairs(ctx.ships or {}) do
        local ia = #points + 1
        points[ia] = { kind = "dock", p = s.a, name = s.a.name, ship = si }
        points[ia + 1] = { kind = "dock", p = s.b, name = s.b.name, ship = si, other = ia }
        points[ia].other = ia + 1
    end
    local hearthIdx
    if ctx.hearth then
        hearthIdx = #points + 1
        points[hearthIdx] = { kind = "hearthspot", p = ctx.hearth, name = ctx.hearth.name }
    end

    local walkCost = (function()
        local d = Dist(start, goal)
        return d and d / speed or math.huge
    end)()

    -- Ways out of point i: { to, cost, kind }
    local function Edges(i)
        local out, from = {}, points[i]
        for j, to in ipairs(points) do
            if j ~= i and to.kind ~= "start" and to.kind ~= "hearthspot" then
                local d = Dist(from.p, to.p)
                if d then out[#out + 1] = { j, d / speed, "walk" } end
                if d and from.kind == "taxi" and to.kind == "taxi" then
                    out[#out + 1] = { j, d * FLY_DETOUR / FLY_SPEED + FLY_OVERHEAD, "fly" }
                end
            end
        end
        if from.kind == "dock" then out[#out + 1] = { from.other, SHIP_COST, "ship" } end
        if from.kind == "start" and hearthIdx then
            out[#out + 1] = { hearthIdx, HEARTH_COST, "hearth" }
        end
        return out
    end

    -- Dijkstra over a few dozen points: plain arrays are plenty.
    local cost, prev, how, done = { [1] = 0 }, {}, {}, {}
    while true do
        local best, bi = math.huge, nil
        for i, c in pairs(cost) do
            if not done[i] and c < best then best, bi = c, i end
        end
        if not bi or bi == 2 then break end
        done[bi] = true
        for _, e in ipairs(Edges(bi)) do
            local j, c, kind = e[1], best + e[2], e[3]
            if not done[j] and c < (cost[j] or math.huge) then
                cost[j], prev[j], how[j] = c, bi, kind
            end
        end
    end
    if not cost[2] then return nil end

    local total = cost[2]
    local usedHearth = false
    local chain = {}
    local i = 2
    while prev[i] do
        table.insert(chain, 1, { from = prev[i], to = i, kind = how[i] })
        if how[i] == "hearth" then usedHearth = true end
        i = prev[i]
    end

    -- Worth it? Running stays the answer unless the plan clearly wins.
    if walkCost < math.huge then
        local saving = walkCost - total
        if saving < MIN_SAVING or total > walkCost * MIN_RATIO then return nil end
        if usedHearth and saving < HEARTH_MIN_SAVING then
            -- Try again without the hearthstone before giving up.
            local again = {}
            for k, v in pairs(ctx) do again[k] = v end
            again.hearth = nil
            return self:Plan(start, goal, again)
        end
    end
    if #chain == 1 and chain[1].kind == "walk" then return nil end

    local legs = {}
    for _, link in ipairs(chain) do
        local a, b = points[link.from], points[link.to]
        local leg = { kind = link.kind, to = b.p, toName = b.name, from = a.p, fromName = a.name }
        if link.kind == "ship" then leg.shipKind = (ctx.ships[a.ship] or {}).kind; leg.approx = (ctx.ships[a.ship] or {}).approx end
        legs[#legs + 1] = leg
    end
    return { cost = total, walkCost = walkCost, legs = legs }
end

-- What to tell the player now: the first leg that isn't just running to the
-- step. Returns { text, target = { cont, x, y } or nil, kind }.
function Travel:FirstHint(plan, start)
    if not plan then return nil end
    local legs = plan.legs
    for li, leg in ipairs(legs) do
        local nextLeg = legs[li + 1]
        if leg.kind == "hearth" then
            return { kind = "hearth", text = L["Use your Hearthstone to return to %s."]:format(ShortName(leg.toName)) }
        elseif leg.kind == "fly" then
            return { kind = "fly", target = leg.from,
                     text = L["Fly from %s to %s."]:format(ShortName(leg.fromName), ShortName(leg.toName)) }
        elseif leg.kind == "ship" then
            local fmt = leg.shipKind == "zeppelin" and L["Take the zeppelin from %s to %s."] or L["Take the boat from %s to %s."]
            return { kind = "ship", target = leg.from,
                     text = fmt:format(ShortName(leg.fromName), ShortName(leg.toName)) }
        elseif leg.kind == "walk" and nextLeg and (nextLeg.kind == "fly" or nextLeg.kind == "ship") then
            -- Running to the flight master or dock: the next leg says what to do there.
        elseif leg.kind == "walk" and not nextLeg then
            return nil
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- What the game knows: positions, flight paths, the hearthstone.
---------------------------------------------------------------------------
local function ToWorld(mapId, nx, ny)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and mapId and nx and ny) then return nil end
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapId, CreateVector2D and CreateVector2D(nx, ny) or { x = nx, y = ny })
    if not ok or not cont or not pos then return nil end
    return { cont = cont, x = pos.x, y = pos.y }
end
Travel.ToWorld = ToWorld

function Travel:PlayerWorld()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return nil end
    local x, y = pos.x, pos.y
    if pos.GetXY then x, y = pos:GetXY() end
    return ToWorld(map, x, y)
end

local function CharData()
    if not AetherGuideCharDB then return nil end
    AetherGuideCharDB.travel = AetherGuideCharDB.travel or {}
    local t = AetherGuideCharDB.travel
    t.taxi = t.taxi or {}
    return t
end

-- Opening a flight master's map lists every node; those you can fly to are
-- "current" (you're here) or "reachable". Enum.FlightPathState: 0, 1, 2.
function Travel:RecordTaxiMap()
    local t = CharData()
    if not t or not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes) then return 0 end
    local mapId = GetTaxiMapID and GetTaxiMapID()
    if not mapId then return 0 end
    local nodes = C_TaxiMap.GetAllTaxiNodes(mapId) or {}
    local unreachable = Enum and Enum.FlightPathState and Enum.FlightPathState.Unreachable or 2
    local n = 0
    for _, node in ipairs(nodes) do
        local pos = node.position
        if node.nodeID and pos and node.state ~= unreachable then
            local x, y = pos.x, pos.y
            if pos.GetXY then x, y = pos:GetXY() end
            local w = ToWorld(mapId, x, y)
            if w then
                t.taxi[node.nodeID] = { name = node.name, cont = w.cont, x = w.x, y = w.y }
                n = n + 1
            end
        end
    end
    return n
end

function Travel:RecordHearth()
    local t = CharData()
    if not t then return end
    local w = self:PlayerWorld()
    if w then
        w.name = GetBindLocation and GetBindLocation() or nil
        t.hearth = w
    end
end

function Travel:KnownTaxi()
    local t = CharData()
    local list = {}
    if not t then return list end
    for _, n in pairs(t.taxi) do list[#list + 1] = n end
    return list
end

-- Where the hearthstone goes: the spot saved when you bound it, or a known
-- flight path in the same town ("Lakeshire" and "Lakeshire, Redridge").
function Travel:HearthSpot()
    local t = CharData()
    local bind = GetBindLocation and GetBindLocation()
    if t and t.hearth and (not bind or not t.hearth.name or t.hearth.name == bind) then
        return t.hearth
    end
    if bind and bind ~= "" then
        local want = bind:lower()
        for _, n in ipairs(self:KnownTaxi()) do
            if n.name and n.name:lower():find(want, 1, true) then
                return { cont = n.cont, x = n.x, y = n.y, name = bind }
            end
        end
    end
    return nil
end

function Travel:HearthReady()
    local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(HEARTHSTONE_ITEM))
        or (GetItemCount and GetItemCount(HEARTHSTONE_ITEM)) or 0
    if count < 1 then return false end
    local getCd = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not getCd then return false end
    local start, duration = getCd(HEARTHSTONE_ITEM)
    if not start or start == 0 or not duration or duration == 0 then return true end
    return (start + duration - (GetTime and GetTime() or 0)) <= 0
end

local function PlayerFaction()
    local f = UnitFactionGroup and UnitFactionGroup("player")
    return f == "Horde" and "H" or (f == "Alliance" and "A" or nil)
end

local shipCache
function Travel:Ships()
    if shipCache then return shipCache end
    local faction, list = PlayerFaction(), {}
    for _, s in ipairs(self.SHIPS) do
        if not s.faction or s.faction == faction then
            local a, b = ToWorld(s.a.map, s.a.x, s.a.y), ToWorld(s.b.map, s.b.x, s.b.y)
            if a and b then
                a.name, b.name = s.a.name, s.b.name
                list[#list + 1] = { kind = s.kind, approx = s.approx, a = a, b = b }
            end
        end
    end
    if #list > 0 then shipCache = list end
    return list
end

-- Riding speed: the fastest you've been seen moving on the ground while mounted.
function Travel:Speed()
    local t = CharData()
    return (t and t.mountSpeed) or RUN_SPEED
end

function Travel:NoteSpeed()
    if not (GetUnitSpeed and IsMounted and IsMounted()) then return end
    if UnitOnTaxi and UnitOnTaxi("player") then return end
    if IsFlying and IsFlying() then return end
    local s = GetUnitSpeed("player")
    local t = CharData()
    if t and s and s > RUN_SPEED and s < 30 and s > (t.mountSpeed or 0) then t.mountSpeed = s end
end

function Travel:Enabled()
    return not (AetherGuideDB and AetherGuideDB.smartTravel == false)
end

function Travel:Context()
    return {
        taxi = self:KnownTaxi(),
        ships = self:Ships(),
        hearth = self:HearthReady() and self:HearthSpot() or nil,
        speed = self:Speed(),
    }
end

-- The hint for a step, cached for two seconds.
local cache = { at = -100 }
function Engine:GetTravelHint(step)
    if not step or not Travel:Enabled() then return nil end
    if UnitOnTaxi and UnitOnTaxi("player") then return nil end
    local now = GetTime and GetTime() or 0
    if cache.step == step and now - cache.at < 2 then return cache.hint end
    local hint
    local mapId, nx, ny = self:GetStepPoint(step)
    local goal = mapId and ToWorld(mapId, nx, ny)
    local start = Travel:PlayerWorld()
    if goal and start then
        local plan = Travel:Plan(start, goal, Travel:Context())
        hint = Travel:FirstHint(plan, start)
        if hint then hint.plan = plan end
    end
    cache.step, cache.at, cache.hint = step, now, hint
    return hint
end

function Engine:ResetTravelHint() cache.at = -100 end

-- A line per leg, for /ag travel.
function Travel:Describe(plan)
    if not plan then return { L["Running there is quickest."] } end
    local lines = {}
    for _, leg in ipairs(plan.legs) do
        if leg.kind == "walk" then
            lines[#lines + 1] = leg.toName and L["Head to %s"]:format(ShortName(leg.toName)) or L["Head to the step"]
        elseif leg.kind == "fly" then
            lines[#lines + 1] = L["Fly from %s to %s"]:format(ShortName(leg.fromName), ShortName(leg.toName))
        elseif leg.kind == "ship" then
            lines[#lines + 1] = (leg.shipKind == "zeppelin" and L["Take the zeppelin to %s"] or L["Take the boat to %s"]):format(ShortName(leg.toName))
        elseif leg.kind == "hearth" then
            lines[#lines + 1] = L["Hearth to %s"]:format(ShortName(leg.toName))
        end
    end
    lines[#lines + 1] = L["About %d min, against %s on foot."]:format(math.ceil(plan.cost / 60),
        plan.walkCost < math.huge and L["%d min"]:format(math.ceil(plan.walkCost / 60)) or L["no way"])
    return lines
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("TAXIMAP_OPENED")
events:RegisterEvent("HEARTHSTONE_BOUND")
events:SetScript("OnEvent", Engine:Guard("travel", function(_, event)
    if event == "TAXIMAP_OPENED" then
        local before = #Travel:KnownTaxi()
        Travel:RecordTaxiMap()
        if #Travel:KnownTaxi() ~= before then Engine:ResetTravelHint() end
    elseif event == "HEARTHSTONE_BOUND" then
        Travel:RecordHearth()
        Engine:ResetTravelHint()
    end
end))

local speedElapsed = 0
events:SetScript("OnUpdate", function(_, elapsed)
    speedElapsed = speedElapsed + (elapsed or 0)
    if speedElapsed >= 1 then
        speedElapsed = 0
        pcall(Travel.NoteSpeed, Travel)
    end
end)
