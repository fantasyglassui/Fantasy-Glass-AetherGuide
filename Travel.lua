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
Travel.constants = { SHIP_COST = SHIP_COST, RUN_SPEED = RUN_SPEED, AT_NODE = AT_NODE, FLY_SPEED = FLY_SPEED, FLY_DETOUR = FLY_DETOUR, FLY_OVERHEAD = FLY_OVERHEAD, HEARTH_COST = HEARTH_COST, MIN_SAVING = MIN_SAVING }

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
    -- 8.0: on foot takes longer than the straight line; a factor learned from
    -- your own trips (RouteKnowledge.lua) slows walking legs down to match.
    if type(ctx.walkFactor) == "function" then
        local ok, f = pcall(ctx.walkFactor, start.cont)
        if ok and type(f) == "number" and f >= 1 and f <= 3 then speed = speed / f end
    end

    -- Points: 1 = you, 2 = the step, then flight paths, docks, the hearth spot.
    -- 9.0 (9027): a flight path, boat or zeppelin marked blocked (ctx.blocked,
    -- /ag route block) or carrying blocked = true is left out, and so is the
    -- Hearthstone when ctx.noHearth says it can't be used.
    local points = { { kind = "start", p = start }, { kind = "goal", p = goal } }
    for _, n in ipairs(ctx.taxi or {}) do
        if not Travel.IsBlocked(ctx, n) then points[#points + 1] = { kind = "taxi", p = n, name = n.name } end
    end
    for si, s in ipairs(ctx.ships or {}) do
        if s.a and s.b and not s.blocked and not Travel.IsBlocked(ctx, s.a) and not Travel.IsBlocked(ctx, s.b) then
            local ia = #points + 1
            points[ia] = { kind = "dock", p = s.a, name = s.a.name, ship = si }
            points[ia + 1] = { kind = "dock", p = s.b, name = s.b.name, ship = si, other = ia }
            points[ia].other = ia + 1
        end
    end
    local hearthIdx
    if ctx.hearth and not ctx.noHearth then
        hearthIdx = #points + 1
        points[hearthIdx] = { kind = "hearthspot", p = ctx.hearth, name = ctx.hearth.name }
    end

    local function WalkingSeconds(a,b)
        local measured = ctx.walkYards and ctx.walkYards(a,b)
        if type(measured) == "number" and measured >= 0 and measured < math.huge then
            return measured / speed, "terrain"
        end
        local distance = Dist(a,b)
        if distance then return distance / speed, "line" end
    end
    local walkCost = WalkingSeconds(start,goal) or math.huge

    -- Ways out of point i: { to, cost, kind, confidence, source, wait }. `at` is
    -- when you'd get to point i (seconds from now): a boat's wait depends on it.
    -- 8.0: ctx.flySeconds(from, to) and ctx.shipSeconds(ship, dock, at) may
    -- give better times (learned ones); they return seconds, confidence, source[, wait].
    local function Edges(i, at)
        local out, from = {}, points[i]
        for j, to in ipairs(points) do
            if j ~= i and to.kind ~= "start" and to.kind ~= "hearthspot" then
                local d = Dist(from.p, to.p)
                local seconds, source = WalkingSeconds(from.p,to.p)
                if seconds then out[#out + 1] = { j, seconds, "walk", 0.5, source } end
                if d and from.kind == "taxi" and to.kind == "taxi" then
                    local ref=ctx.flightEdges and ctx.flightEdges[from.p.id] and ctx.flightEdges[from.p.id][to.p.id]
                    if not ctx.flightEdges or ref then
                        local secs, conf, src = ref and ref.seconds or d * FLY_DETOUR / FLY_SPEED + FLY_OVERHEAD, ref and 0.6 or 0.4, ref and "reference" or "guess"
                        if ctx.flySeconds then
                            local ok, s2, c2, w2 = pcall(ctx.flySeconds, from, to)
                            if ok and type(s2) == "number" and s2 > 0 then secs, conf, src = s2, c2 or conf, w2 or "learned" end
                        end
                        out[#out + 1] = { j, secs, "fly", conf, src }
                    end
                end
            end
        end
        if from.kind == "dock" then local ship=ctx.ships[from.ship]; if not ship.directed or i<from.other then
            local secs, conf, src, wait = ship.seconds or SHIP_COST, ship.seconds and 0.6 or 0.3, ship.seconds and "reference" or "guess", nil
            if ctx.shipSeconds then
                local ok, s2, c2, w2, wt = pcall(ctx.shipSeconds, ship, from, at or 0)
                if ok and type(s2) == "number" and s2 > 0 then secs, conf, src, wait = s2, c2 or conf, w2 or "learned", wt end
            end
            out[#out + 1] = { from.other, secs, "ship", conf, src, wait }
        end end
        if from.kind == "start" and hearthIdx then
            out[#out + 1] = { hearthIdx, HEARTH_COST, "hearth", 0.6, "rule" }
        end
        return out
    end

    -- Dijkstra over a few dozen points: plain arrays are plenty.
    local cost, prev, how, done, why = { [1] = 0 }, {}, {}, {}, {}
    while true do
        local best, bi = math.huge, nil
        for i, c in pairs(cost) do
            if not done[i] and c < best then best, bi = c, i end
        end
        if not bi or bi == 2 then break end
        done[bi] = true
        for _, e in ipairs(Edges(bi, best)) do
            local j, c, kind = e[1], best + e[2], e[3]
            if not done[j] and c < (cost[j] or math.huge) then
                cost[j], prev[j], how[j], why[j] = c, bi, kind, e
            end
        end
    end
    if not cost[2] then return nil end

    local total = cost[2]
    local usedHearth = false
    local fare, fareUnknown = 0, false
    local chain = {}
    local i = 2
    while prev[i] do
        table.insert(chain, 1, { from = prev[i], to = i, kind = how[i] })
        if how[i] == "hearth" then usedHearth = true end
        -- 9.0 (9027): a flight whose fare the data doesn't have is flown, and
        -- the plan says the fare is unknown (it used to stop with an error).
        if how[i]=="fly" and ctx.flightEdges then
            local row = ctx.flightEdges[points[prev[i]].p.id]
            local edge = row and row[points[i].p.id]
            local copper = edge and tonumber(edge.copper)
            if copper then fare = fare + copper else fareUnknown = true end
        end
        i = prev[i]
    end

    local money = GetMoney and tonumber(Engine.Plain(GetMoney()))
    if ctx.flightEdges and money and not ctx.ignoreMoney and fare>money then local again={};for k,v in pairs(ctx) do again[k]=v end;again.taxi={};return self:Plan(start,goal,again) end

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
        local e = why[link.to] or {}
        local leg = { kind = link.kind, to = b.p, toName = b.name, from = a.p, fromName = a.name,
                      seconds = cost[link.to] - cost[link.from], conf = e[4], source = e[5], wait = e[6] }
        if link.kind == "ship" then leg.shipKind = (ctx.ships[a.ship] or {}).kind; leg.approx = (ctx.ships[a.ship] or {}).approx; leg.ship = ctx.ships[a.ship] end
        legs[#legs + 1] = leg
    end
    local conf
    for _, leg in ipairs(legs) do if leg.conf then conf = math.min(conf or 1, leg.conf) end end
    return { cost = total, walkCost = walkCost, legs = legs, conf = conf, fare = fare, fareUnknown = fareUnknown or nil }
end

-- 9.0 (9027): places the player says can't be used right now (a boat that
-- isn't sailing, a flight master who won't talk to you): for this session
-- only, by name (lower case, any part of the name) or node id.
Travel.blocked = Travel.blocked or {}
function Travel.IsBlocked(ctx, p)
    local list = ctx and ctx.blocked
    if type(list) ~= "table" or type(p) ~= "table" then return false end
    if p.id and list[p.id] then return true end
    local name = type(p.name) == "string" and p.name:lower() or nil
    if not name then return false end
    for key in pairs(list) do
        if type(key) == "string" and key ~= "" and name:find(key, 1, true) then return true end
    end
    return false
end

function Travel:Block(name)
    name = tostring(name or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return false end
    self.blocked[name] = true
    if Engine.RefreshNavigationContext then Engine:RefreshNavigationContext() end
    return true
end

function Travel:Unblock(name)
    name = tostring(name or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" or name == "all" then self.blocked = {} else self.blocked[name] = nil end
    if Engine.RefreshNavigationContext then Engine:RefreshNavigationContext() end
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
            local fmt = leg.shipKind == "zeppelin" and L["Take the zeppelin from %s to %s."] or (leg.shipKind=="airship" and "Take the airship from %s to %s." or L["Take the boat from %s to %s."])
            return { kind = "ship", target = leg.from, arrivalName = leg.toName,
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
    local cont, x, y = Engine:GetPlayerWorldPos()
    if cont == nil or x == nil or y == nil then return nil end
    return {cont=cont,x=x,y=y}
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
    local current = Enum and Enum.FlightPathState and Enum.FlightPathState.Current or 0
    local reachable = Enum and Enum.FlightPathState and Enum.FlightPathState.Reachable or 1
    local n = 0
    for _, node in ipairs(nodes) do
        local pos = node.position
        if node.nodeID and pos and (node.state == current or node.state == reachable) then
            local x, y = pos.x, pos.y
            if pos.GetXY then x, y = pos:GetXY() end
            local w = ToWorld(mapId, x, y)
            if w then
                t.taxi[node.nodeID] = { id = node.nodeID, name = node.name, cont = w.cont, x = w.x, y = w.y }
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
    for id, n in pairs(t.taxi) do n.id=tonumber(id); list[#list + 1] = n end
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
    if not (GetUnitSpeed and IsMounted and AetherGuide.Plain(IsMounted())) then return end
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then return end
    if IsFlying and AetherGuide.Plain(IsFlying()) then return end
    local s = AetherGuide.Plain(GetUnitSpeed("player"))
    local t = CharData()
    if t and s and s > RUN_SPEED and s < 30 and s > (t.mountSpeed or 0) then t.mountSpeed = s end
end

function Travel:Enabled()
    return not (AetherGuideDB and AetherGuideDB.smartTravel == false)
end

function Travel:Context()
    local ctx = {
        taxi = self:KnownTaxi(),
        ships = self:Ships(),
        hearth = self:HearthReady() and self:HearthSpot() or nil,
        speed = self:Speed(),
    }
    if Engine.ReferenceWorld and Engine.ReferenceWorld:Enabled() then
        ctx = Engine.ReferenceWorld:TransportContext(ctx) or {taxi={},ships={},flightEdges={},hearth=ctx.hearth,speed=ctx.speed}
    end
    if next(self.blocked) then
        ctx.blocked = {}
        for k in pairs(self.blocked) do ctx.blocked[k] = true end
    end
    -- 8.0: learned times, departures and movement speed add to it (RouteKnowledge.lua, RouteAnalysis.lua).
    for _, h in ipairs(self.contextHooks) do pcall(h.fn, ctx) end
    return ctx
end

-- fn(ctx) may set ctx.speed, ctx.flySeconds(from, to), ctx.shipSeconds(ship, dock, at).
Travel.contextHooks = {}
function Travel:AddContextHook(id, fn)
    for _, h in ipairs(self.contextHooks) do if h.id == id then h.fn = fn; return end end
    self.contextHooks[#self.contextHooks + 1] = { id = id, fn = fn }
end

local function EntranceHint(step)
    if step.manualEntrance then
        return { kind = "blocked", blocked = true, text = L["Check the guide for the approach."] }
    end
end

-- The hint for a step, cached for two seconds.
local cache = { at = -100 }
function Engine:GetTravelHint(step)
    if not step then return nil end
    local hardcore = self:IsHardcoreProfile() and self.HardcoreTravel
    if not hardcore and not Travel:Enabled() then return EntranceHint(step) end
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then
        if hardcore then return {kind="blocked",blocked=true,text=L["Hardcore: wait until you land."]} end
        return nil
    end
    -- Logging in (Core.lua): wait for the terrain route hint before pointing.
    if self.loginQuietHint and not hardcore then return nil end
    local now = GetTime and GetTime() or 0
    local hint
    local mapId, nx, ny
    if hardcore and step.gameWaypoint then
        -- Do not mistake the static fallback for a confirmed server waypoint.
        if C_QuestLog and C_QuestLog.GetNextWaypoint and step.questId then
            local ok,m,x,y=pcall(C_QuestLog.GetNextWaypoint,step.questId)
            if ok and type(m)=="number" and m>0 and type(x)=="number" and type(y)=="number" and x>=0 and x<=1 and y>=0 and y<=1 then mapId,nx,ny=m,x,y end
        end
    else mapId,nx,ny=self:GetStepPoint(step) end
    if cache.step == step and cache.hardcore == hardcore and cache.guide == self:GetActiveGuide()
        and cache.map == mapId and cache.x == nx and cache.y == ny
        and now - cache.at < (hardcore and .5 or 2) then return cache.hint end
    local goal = mapId and ToWorld(mapId, nx, ny)
    local start = Travel:PlayerWorld()
    if hardcore then
        hint = self.HardcoreTravel:Hint(step,self:GetActiveGuide(),start,goal)
    elseif goal and start then
        local ref = self.ReferenceWorld and self.ReferenceWorld:Enabled()
        local pm,px,py
        if ref then pm,px,py=self.ReferenceWorld:PlayerPoint() end
        if ref and pm==mapId and self.TerrainNavigation then hint=self.TerrainNavigation:Hint(pm,px,py,nx,ny) end
        if not hint then
            local context = Travel:Context()
            local terrain = self.TerrainNavigation
            if pm == mapId and terrain and terrain.RuntimeCampaignCost then
                context.walkYards = function(a,b)
                    if a == start and b == goal then
                        return terrain:RuntimeCampaignCost(pm,px,py,nx,ny,true)
                    end
                end
            end
            local plan = Travel:Plan(start, goal, context)
            hint = Travel:FirstHint(plan, start)
            if hint then
                hint.plan=plan
                if ref then
                    -- Where a flight master/dock is on the current map, use the coarse
                    -- terrain graph to approach it rather than aiming across a cliff.
                    if hint.target and hint.target.cont==start.cont and pm and self.TerrainNavigation and C_Map and C_Map.GetMapPosFromWorldPos then
                        local vec=CreateVector2D and CreateVector2D(hint.target.x,hint.target.y) or {x=hint.target.x,y=hint.target.y}
                        local ok,m,p=pcall(C_Map.GetMapPosFromWorldPos,hint.target.cont,vec,pm)
                        if ok and m==pm and p then local tx,ty=p.x,p.y;if p.GetXY then tx,ty=p:GetXY() end
                            if type(tx)=="number" and type(ty)=="number" and tx>=0 and tx<=1 and ty>=0 and ty<=1 and ((hint.target.x-start.x)^2+(hint.target.y-start.y)^2)>40^2 then
                                local approach=self.TerrainNavigation:Hint(pm,px,py,tx,ty)
                                if approach then approach.text=approach.text.." Then: "..hint.text;approach.plan=plan;hint=approach end
                            end
                        end
                    end
                end
            end
            -- No hint means running straight there is quickest: the arrow points the way.
        end
    end
    hint = hint or EntranceHint(step)
    cache.step, cache.at, cache.hint, cache.hardcore = step, now, hint, hardcore
    cache.guide, cache.map, cache.x, cache.y = self:GetActiveGuide(), mapId, nx, ny
    return hint
end

function Engine:ResetTravelHint() cache = { at = -100 } end

-- Both arrow surfaces use the same policy for transport, unavailable points,
-- and explicit safety blocks.
function Engine:GetNavigationTarget(step, continent)
    if not step then return nil, "inactive" end
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then return nil, "taxi" end
    local ok, hint = pcall(self.GetTravelHint, self, step)
    if hint and hint.kind == "arrived" then return nil, "arrived", hint end
    if not ok or (hint and hint.blocked) then return nil, "blocked", hint end
    if hint and (hint.target or hint.kind == "hearth") then
        if hint.target and continent ~= nil and hint.target.cont == continent then
            return hint.target, "travel", hint
        end
        return nil, "transport", hint
    end
    if self:IsHardcoreProfile() and self.HardcoreTravel then return nil, "blocked", hint end
    if self.loginQuietHint then return nil, "pending", hint end
    if step.manualEntrance then
        return nil, "blocked", EntranceHint(step)
    end
    local cont, x, y = self:GetStepWorldPos(step)
    if x and y and continent ~= nil and cont == continent then
        return { cont = cont, x = x, y = y }, "step", hint
    end
    return nil, "unavailable", hint
end

function Engine:RefreshNavigationContext()
    self:InvalidatePlayerWorldPosition()
    self:ResetTravelHint()
    self:FireEvent("NAVIGATION_CONTEXT_CHANGED")
end

-- Register before the tracker and arrow so their step listeners see fresh advice.
Engine:RegisterCallback("STEP_CHANGED", function() Engine:ResetTravelHint() end)
Engine:RegisterCallback("GUIDE_COMPLETED", function() Engine:ResetTravelHint() end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_CONTROL_GAINED" }) do
    Engine:OnGameEvent(event, "TravelNavigation", function()
        Engine:RefreshNavigationContext()
    end)
end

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

-- Route advice for the active destination, shared by the command and page.
function Travel:HandoffLine(step, hint)
    if not step then return end
    if step.action == "HEARTH" and step.hearth == "SET" then
        return step.bindNearStep and L["Bind at the intended inn near the guide marker."]
            or L["Bind your Hearthstone with the innkeeper."]
    end
    if (step.action == "FLY" or step.action == "HEARTH") and step.arrivalMapId then
        local map = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(step.arrivalMapId)
        local name = map and map.name or tostring(step.arrivalMapId)
        if step.action == "FLY" then return L["Continue after landing in %s."]:format(name) end
        return L["Continue once you reach the intended inn in %s."]:format(name)
    end
    if hint and hint.arrivalName then return L["Disembark at %s before following the next direction."]:format(ShortName(hint.arrivalName)) end
    if step.manualEntrance then return L["Check the guide for the approach."] end
    if step.action == "FLY" then return L["Use the flight master and follow the guide's flight instructions."] end
    if step.action == "HEARTH" then return L["Check your bind location before using the Hearthstone."] end
end

Engine:RegisterNoteLine("travelHandoff", function(step)
    local line = Travel:HandoffLine(step)
    if line then return line end
    if step and Engine:GetActiveStep() == step then return Travel:HandoffLine(step, Engine:GetTravelHint(step)) end
end, 9)

function Travel:AdviceLines(step)
    if not step then return { L["No active destination."] } end
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then
        return { L["Wait until you land."] }
    end
    local ok, hint = pcall(Engine.GetTravelHint, Engine, step)
    local lines = {}
    if not ok then hint = nil end
    local handoff = self:HandoffLine(step, hint)
    if self:HandoffLine(step) and type(step.note) == "string" and step.note ~= "" then lines[#lines + 1] = step.note end
    if hint and hint.text then lines[#lines + 1] = hint.text end
    if handoff and (not hint or handoff ~= hint.text) then lines[#lines + 1] = handoff end
    if hint and hint.blocked then return lines end
    if Engine:IsHardcoreProfile() then
        if not hint then lines[#lines + 1] = L["No reviewed travel advice is available."] end
        return lines
    end
    if not hint or not hint.plan then
        lines[#lines + 1] = L["No transport itinerary is available for this step."]
        return lines
    end
    for _, line in ipairs(self:Describe(hint.plan)) do lines[#lines + 1] = line end
    lines[#lines + 1] = L["Travel times are estimates. Check the route in game."]
    return lines
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = AetherGuide:EventFrame("Travel")
AetherGuide.SafeRegister(events, "TAXIMAP_OPENED")
AetherGuide.SafeRegister(events, "HEARTHSTONE_BOUND")
events:SetScript("OnEvent", Engine:Guard("travel", function(_, event)
    if event == "TAXIMAP_OPENED" then
        local before = #Travel:KnownTaxi()
        Travel:RecordTaxiMap()
        if #Travel:KnownTaxi() ~= before then Engine:RefreshNavigationContext() end
    elseif event == "HEARTHSTONE_BOUND" then
        Travel:RecordHearth()
        Engine:RefreshNavigationContext()
    end
end))

Engine:RegisterNavigationTask("travelSpeed",1,nil,function() Travel:NoteSpeed() end)
