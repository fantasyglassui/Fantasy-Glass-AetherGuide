-- AetherGuide/Expeditions.lua
-- 6.0 treasure expeditions (6019) and scenic travel routes (6021).
--
-- Treasure expeditions: the zones worth a trip for treasure right now, and a
-- planned way round one. A zone's worth is its chest spots (the Treasure
-- pack's chest routes), the rares there at your level you haven't killed
-- (the rare encyclopedia), rares that can drop something on your /ag want
-- list, and world secrets you haven't found, set against how far away it is.
-- Zones well above your level are left out. The plan is a trip: the arrow
-- takes you round the stops, nearest first.
--   /ag expedition              the best zones for a trip
--   /ag expedition <n>          plan the trip to zone n of that list
--   /ag expedition here         plan one in the zone you're in
--   /ag expedition <zone>       plan one in a zone by name
--
-- Scenic travel routes: when you're not in a hurry, a way to your step past
-- a few named places on the way (the Explorer pack's areas and the world
-- secrets), the ones you haven't explored first, keeping the extra distance
-- small. The arrow goes through them and then back on your step.
--   /ag scenic          the scenic way to your step
--   /ag scenic go       follow it
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local EX = {}
E.Expeditions = EX
local SC = {}
E.Scenic = SC

EX.PACK = "AetherGuide_Treasure"
EX.MAX_STOPS = 25
EX.TOO_HIGH = 3          -- zones whose lowest level is more than this over yours are left out
EX.RARE_BELOW, EX.RARE_ABOVE = 8, 3
EX.OTHER_CONTINENT = 20000 -- yards counted for a zone across the sea

local function DJ() return E.Discovery end
local function ZoneName(map) return (DJ() and DJ().ZoneName(map)) or ("#" .. tostring(map)) end
local function Level() return Plain(UnitLevel and UnitLevel("player")) or 1 end

---------------------------------------------------------------------------
-- Chest spots
---------------------------------------------------------------------------
-- The chest's name from a chest route's note ("... a Battered Chest can spawn here").
function EX.ChestName(note)
    local name = type(note) == "string" and note:match(":%s+[Aa]n?%s+(.-)%s+can spawn here")
    return name
end

-- { [map] = { { map, x, y, label } } } from the Treasure pack's chest routes.
function EX:ChestSpots()
    local rev = E.registryRevision or 0
    if self.spots and self.spots.rev == rev then return self.spots.byZone end
    local byZone = {}
    for id, g in pairs(E:GetAllGuides() or {}) do
        local map = type(id) == "string" and tonumber(id:match("^chests_(%d+)$"))
        if map and g.pack == "treasure" then
            local list = {}
            for _, s in ipairs(g.steps or {}) do
                if s.action == "TRAVEL" and not s.optional and tonumber(s.x) and tonumber(s.y) then
                    list[#list + 1] = { map = s.zoneMapId or map, x = tonumber(s.x), y = tonumber(s.y),
                        label = EX.ChestName(s.note) or L["Chest spot"] }
                end
            end
            if #list > 0 then byZone[map] = list end
        end
    end
    self.spots = { rev = rev, byZone = byZone }
    return byZone
end

-- Load the Treasure pack if it's installed and nothing has its routes yet.
function EX:EnsureData()
    if next(self:ChestSpots()) then return true end
    if E.LoadAdaptivePack and E.PackInstalled and E:PackInstalled(self.PACK) then
        E:LoadAdaptivePack(self.PACK)
    end
    return next(self:ChestSpots()) ~= nil
end

-- A known chest spot within `yards` of you (a world point): the spot or nil.
function EX:ChestSpotNear(me, yards)
    if not me then return nil end
    local map = DJ() and DJ():CurrentZone()
    for _, s in ipairs(map and self:ChestSpots()[map] or {}) do
        s.world = s.world or DJ().World(s.map, s.x, s.y)
        local d = DJ().Yards(s.world, me)
        if d and d <= yards then return s end
    end
end

---------------------------------------------------------------------------
-- What a zone holds
---------------------------------------------------------------------------
local function RareFits(e, level)
    return e and (e.maxLevel or 0) >= level - EX.RARE_BELOW and (e.minLevel or 99) <= level + EX.RARE_ABOVE
end

-- { map, chests, rares = { entries }, wanted = n, secrets = { spots } }
function EX:ZoneFinds(map, level)
    level = level or Level()
    local out = { map = map, chests = self:ChestSpots()[map] or {}, rares = {}, wanted = 0, secrets = {} }
    local R, RW = E.Rares, E.RareWatch
    for _, id in ipairs(R and R.InZone and R:InZone(map) or {}) do
        local e = R:Entry(id)
        local wants = RW and RW.WantedFrom and #RW:WantedFrom(id) > 0
        if wants then out.wanted = out.wanted + 1 end
        if e and (wants or (RareFits(e, level) and not e.killed)) then out.rares[#out.rares + 1] = e end
    end
    local MS = E.MapSecrets
    for _, s in ipairs(MS and MS:For(map) or {}) do
        if not (DJ() and DJ():FoundSecret(map, s)) then out.secrets[#out.secrets + 1] = s end
    end
    return out
end

-- A zone's worth for a trip. Pure.
function EX.Value(f)
    return #f.chests + 2 * #f.rares + 2 * #f.secrets + 5 * (f.wanted or 0)
end

-- Rank zones by worth for the distance: rows { map, value, yards }. Pure.
function EX.Rank(rows, n)
    local out = {}
    for _, r in ipairs(rows or {}) do
        if (r.value or 0) > 0 then
            r.worth = r.value / (1 + (r.yards or 0) / 3000)
            out[#out + 1] = r
        end
    end
    table.sort(out, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end; return a.map < b.map end)
    while #out > (n or 5) do table.remove(out) end
    return out
end

local function TooHigh(map, level)
    local ZL = E.ZoneLevels
    local low = ZL and ZL.Range and ZL:Range(map)
    return low ~= nil and low > level + EX.TOO_HIGH
end

-- The best zones for a trip now.
function EX:Best(n)
    self:EnsureData()
    if E.Rares and E.Rares.EnsurePack then E.Rares:EnsurePack() end
    local level = Level()
    local maps = {}
    for map in pairs(self:ChestSpots()) do maps[map] = true end
    local R = E.Rares
    for map in pairs(R and R.Index and R:Index().byZone or {}) do maps[map] = true end
    local MS = E.MapSecrets
    for map in pairs(MS and MS.spots or {}) do maps[map] = true end
    -- Only zones (not dungeons or caves), when the add-on knows which they are.
    local zones = DJ():KnownZones()
    local me = DJ().Me()
    local rows = {}
    for map in pairs(maps) do
        if (next(zones) == nil or zones[map]) and not TooHigh(map, level) then
            local f = self:ZoneFinds(map, level)
            local centre = DJ().World(map, 50, 50)
            local yards = DJ().Yards(centre, me) or EX.OTHER_CONTINENT
            rows[#rows + 1] = { map = map, value = EX.Value(f), yards = yards, finds = f }
        end
    end
    return EX.Rank(rows, n)
end

function EX.FindsText(f)
    local bits = {}
    if #f.chests > 0 then bits[#bits + 1] = (L["%d chest spots"]):format(#f.chests) end
    if #f.rares > 0 then bits[#bits + 1] = (L["%d rares"]):format(#f.rares) end
    if (f.wanted or 0) > 0 then bits[#bits + 1] = (L["%d with a drop you want"]):format(f.wanted) end
    if #f.secrets > 0 then bits[#bits + 1] = (L["%d secrets"]):format(#f.secrets) end
    return table.concat(bits, ", ")
end

-- The stops of a trip round a zone, nearest first from you.
function EX:Stops(map, level)
    local f = self:ZoneFinds(map, level)
    local stops = {}
    for _, s in ipairs(f.chests) do stops[#stops + 1] = { map = map, x = s.x, y = s.y, label = s.label } end
    for _, e in ipairs(f.rares) do
        for _, p in ipairs(e.points) do
            if p.map == map then
                stops[#stops + 1] = { map = map, x = p.x, y = p.y, label = (L["%s (rare)"]):format(e.name) }
                break
            end
        end
    end
    for _, s in ipairs(f.secrets) do stops[#stops + 1] = { map = map, x = s.x, y = s.y, label = s.name } end
    local hereMap, x, y = DJ().Here()
    stops = DJ().Order(stops, (hereMap == map and x) and { x = x, y = y } or nil)
    while #stops > EX.MAX_STOPS do table.remove(stops) end
    return stops, f
end

function EX:Plan(map)
    self:EnsureData()
    local stops, f = self:Stops(map)
    if #stops == 0 then return 0, f end
    local n = E.Trip:Start((L["Expedition: %s"]):format(ZoneName(map)), stops, "expedition")
    return n, f
end

E:RegisterSlash("expedition", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(%S*)")
    local map
    if word == "here" then
        map = DJ():CurrentZone()
    elseif tonumber(word) then
        local r = EX.last and EX.last[tonumber(word)]
        if not r then E:Print(L["No zone with that number. /ag expedition lists them."]); return end
        map = r.map
    elseif word ~= "" then
        map = DJ():FindZone(rest)
        if not map then E:Print(L["No zone by that name."]); return end
    end
    if map then
        local n, f = EX:Plan(map)
        if n == 0 then E:Print((L["Nothing known to find in %s for you now."]):format(ZoneName(map))); return end
        E:Print((L["Expedition to %s: %d stops (%s). The arrow takes you round, nearest first; /ag trip next skips one, /ag trip stop ends it."]):format(
            ZoneName(map), n, EX.FindsText(f)))
        if E:GetGuide("chests_" .. map) then
            AetherGuide.Out("  " .. L["Want to keep going round? The chest route for this zone is in the guide list, under Chest routes."])
        end
        return
    end
    local best = EX:Best(5)
    EX.last = best
    if #best == 0 then
        E:Print(L["No treasure known near your level. Chests come with the Treasure and rare hunter pack."])
        return
    end
    E:Print(L["Worth the trip now (/ag expedition <n> plans one):"])
    for i, r in ipairs(best) do
        local far = r.yards >= EX.OTHER_CONTINENT and L["across the sea"] or (L["about %d yards away"]):format(math.floor(r.yards / 100 + 0.5) * 100)
        AetherGuide.Out(("  %d. %s: %s, %s"):format(i, ZoneName(r.map), EX.FindsText(r.finds), far))
    end
end, L["the zones worth a trip for chests, rares and secrets, and a planned way round one"])

---------------------------------------------------------------------------
-- Scenic routes
---------------------------------------------------------------------------
SC.MIN_TRIP = 300   -- yards: shorter than this, there's no scenic way
SC.MAX_STOPS = 4
SC.SPREAD = 150     -- yards: stops at least this far apart
SC.BUDGET = 0.4     -- the extra distance allowed, as a share of the straight way

local function D(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

local function Length(start, goal, stops)
    local len, at = 0, start
    for _, s in ipairs(stops) do len = len + D(at, s); at = s end
    return len + D(at, goal)
end

-- Pick the stops: start, goal and cands as { x, y } (cands with .new for
-- places you haven't seen). Returns the stops in order and the extra yards,
-- or nil when the trip is too short. Pure.
function SC.Pick(start, goal, cands, opts)
    opts = opts or {}
    local direct = D(start, goal)
    if direct < (opts.min or SC.MIN_TRIP) then return nil, 0 end
    local budget = math.max(200, direct * (opts.budget or SC.BUDGET))
    local dx, dy = goal.x - start.x, goal.y - start.y
    local scored = {}
    for _, c in ipairs(cands or {}) do
        local extra = D(start, c) + D(c, goal) - direct
        if extra <= budget then
            local t = ((c.x - start.x) * dx + (c.y - start.y) * dy) / (direct * direct)
            if t > 0.05 and t < 0.95 then
                scored[#scored + 1] = { c = c, t = t, score = (c.new and 2 or 1) / (1 + extra / 500) }
            end
        end
    end
    table.sort(scored, function(a, b) if a.score ~= b.score then return a.score > b.score end; return a.t < b.t end)
    local chosen = {}
    for _, s in ipairs(scored) do
        if #chosen >= (opts.max or SC.MAX_STOPS) then break end
        local near = false
        for _, o in ipairs(chosen) do if D(o.c, s.c) < SC.SPREAD then near = true; break end end
        if not near then
            local try = {}
            for _, o in ipairs(chosen) do try[#try + 1] = o end
            try[#try + 1] = s
            table.sort(try, function(a, b) return a.t < b.t end)
            local pts = {}
            for i, o in ipairs(try) do pts[i] = o.c end
            if Length(start, goal, pts) - direct <= budget then chosen = try end
        end
    end
    local out = {}
    for i, o in ipairs(chosen) do out[i] = o.c end
    return out, Length(start, goal, out) - direct
end

-- The places that can be on a scenic way, on continent `cont`.
function SC:Candidates(cont)
    local P = E.Places
    if P then P:EnsureData() end
    self.world = self.world or {}
    local out = {}
    for map, list in pairs(P and P.areas or {}) do
        for _, a in ipairs(list) do
            local key = map .. ":" .. a.area
            local w = self.world[key]
            if w == nil then w = DJ().World(map, a.x, a.y) or false; self.world[key] = w end
            if w and w.cont == cont then
                local seen = P:IsExplored(map, a)
                out[#out + 1] = { x = w.x, y = w.y, cont = w.cont, map = map, mx = a.x, my = a.y,
                    label = a.name or tostring(a.area), new = seen == false }
            end
        end
    end
    local MS = E.MapSecrets
    for map, list in pairs(MS and MS.spots or {}) do
        for _, s in ipairs(list) do
            local w = DJ().World(map, s.x, s.y)
            if w and w.cont == cont then
                out[#out + 1] = { x = w.x, y = w.y, cont = cont, map = map, mx = s.x, my = s.y, label = s.name,
                    new = not DJ():FoundSecret(map, s) }
            end
        end
    end
    return out
end

-- The scenic way to the active step: stops, extra yards; or nil, why.
function SC:Route()
    local step = E:GetActiveStep()
    if not step then return nil, L["No step to go to. Pick a guide first."] end
    local me = DJ().Me()
    local cont, x, y = E:GetStepWorldPos(step)
    if not (me and x) then return nil, L["Your spot or the step's can't be read here."] end
    if me.cont ~= cont then return nil, L["Your step is across the sea: no scenic way there."] end
    local stops, extra = SC.Pick(me, { x = x, y = y }, self:Candidates(cont))
    if not stops then return nil, L["Your step is close: no scenic way needed."] end
    if #stops == 0 then return nil, L["No named places near the way to your step."] end
    return stops, extra
end

---------------------------------------------------------------------------
-- 9.0 (9223): how hard a scenic way looks, from what the data knows
---------------------------------------------------------------------------
-- Each leg (start to a stop, stop to stop, the last stop to the step):
-- { water = true|false|nil (nil: no terrain data for it), low, high
-- (the levels of the zone it ends in), map }. Only known facts count: a
-- leg the terrain data doesn't cover is said to be unknown, never easy,
-- and no label promises the way can be walked (cliffs, walls and doors
-- aren't in any data).
SC.LEVEL_GAP = 2   -- a zone whose lowest level is this far over yours makes the way hard

SC.LABEL = { easy = L["Easy"], moderate = L["Moderate"], hard = L["Hard"], unknown = L["Unknown ground"] }

-- legs, level -> label key, { reasons }. Pure.
function SC.Difficulty(legs, level)
    local reasons, known, wet, high, seen = {}, 0, 0, false, {}
    for _, leg in ipairs(legs or {}) do
        if leg.water == true then wet = wet + 1; known = known + 1
        elseif leg.water == false then known = known + 1 end
        if leg.low and level and leg.low > level + SC.LEVEL_GAP and not seen[leg.map or 0] then
            seen[leg.map or 0] = true
            high = true
            reasons[#reasons + 1] = (L["passes %s (levels %d-%d), above your level"]):format(E.Discovery and E.Discovery.ZoneName(leg.map) or ("#" .. tostring(leg.map)), leg.low, leg.high or leg.low)
        end
    end
    local n = #(legs or {})
    if wet > 0 then table.insert(reasons, 1, (L["crosses water on %d of %d legs"]):format(wet, n)) end
    if known < n then reasons[#reasons + 1] = (L["the terrain data doesn't cover %d of %d legs"]):format(n - known, n) end
    local key
    if high then key = "hard"
    elseif known == 0 then key = "unknown"
    elseif wet > 0 then key = "moderate"
    elseif known < n then key = "unknown"
    else key = "easy" end
    return key, reasons
end

-- The legs of a scenic way: stops as SC:Route gives them, the goal as
-- { map, x, y } (0-100).
function SC:Legs(stops, start, goal)
    local W, ZL = E.Water, E.ZoneLevels
    local pts = {}
    if start then pts[#pts + 1] = start end
    for _, s in ipairs(stops or {}) do pts[#pts + 1] = { map = s.map, x = s.mx, y = s.my } end
    if goal then pts[#pts + 1] = goal end
    local legs = {}
    for i = 2, #pts do
        local a, b = pts[i - 1], pts[i]
        local leg = { map = b.map }
        if a.map and a.map == b.map and a.x and b.x and W and W.Zone and W.Crosses then
            local z = W.Zone(b.map)
            if z then
                local ok, wet = pcall(W.Crosses, z, a.x / 100, a.y / 100, b.x / 100, b.y / 100)
                if ok then leg.water = wet == true end
            end
        end
        if ZL and ZL.Range and b.map then leg.low, leg.high = ZL:Range(b.map) end
        legs[#legs + 1] = leg
    end
    return legs
end

function SC.DifficultyLine(key, reasons)
    local line = (L["Difficulty: %s"]):format(SC.LABEL[key] or key)
    if #reasons > 0 then line = line .. " (" .. table.concat(reasons, "; ") .. ")" end
    return line .. ". " .. L["Not a promise the way can be walked: cliffs and walls aren't in the data."]
end

function SC:RouteDifficulty(stops)
    local step = E:GetActiveStep()
    local here = { DJ().Here() }
    local start = here[1] and here[2] and { map = here[1], x = here[2], y = here[3] } or nil
    local goal = step and step.zoneMapId and step.x and { map = step.zoneMapId, x = step.x, y = step.y } or nil
    local level = E.World and E.World.Level() or 1
    return SC.Difficulty(self:Legs(stops, start, goal), level)
end

E:RegisterSlash("scenic", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "off" or word == "stop" then
        if E.Trip.cur and E.Trip.cur.kind == "scenic" then E.Trip:Stop() end
        E:Print(L["Back on the straight way to your step."])
        return
    end
    local stops, extra = SC:Route()
    if not stops then E:Print(extra); return end
    local names = {}
    for i, s in ipairs(stops) do
        names[i] = s.new and (L["%s (new to you)"]):format(s.label) or s.label
        if s.map ~= DJ():CurrentZone() then names[i] = names[i] .. " - " .. ZoneName(s.map) end
    end
    if word == "go" then
        local list = {}
        for i, s in ipairs(stops) do list[i] = { map = s.map, x = s.mx, y = s.my, label = s.label, world = { cont = s.cont, x = s.x, y = s.y } } end
        E.Trip:Start(L["Scenic way"], list, "scenic")
        E:Print((L["The scenic way: %s, then your step. About %d yards longer. Check the ground on the way: hills and water aren't counted."]):format(
            table.concat(names, ", "), math.floor(extra / 10 + 0.5) * 10))
        AetherGuide.Out("  " .. SC.DifficultyLine(SC:RouteDifficulty(stops)))
        return
    end
    E:Print((L["A scenic way to your step: past %s. About %d yards longer than straight there. /ag scenic go to follow it."]):format(
        table.concat(names, ", "), math.floor(extra / 10 + 0.5) * 10))
    AetherGuide.Out("  " .. SC.DifficultyLine(SC:RouteDifficulty(stops)))
end, L["a way to your step past places worth seeing, when you're not in a hurry (/ag scenic go)"])
