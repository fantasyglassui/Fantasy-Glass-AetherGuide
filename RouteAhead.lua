-- AetherGuide/RouteAhead.lua
-- Shared helpers for the features that look down the route: which steps come
-- next, where a step is on whatever map is open, and where a spot in the world
-- sits on the minimap. Used by RouteLines.lua, MinimapArrow.lua,
-- StepPreview.lua and ItemStarts.lua. Nothing here draws anything.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local Ahead = {}
Engine.RouteAhead = Ahead

---------------------------------------------------------------------------
-- The steps ahead
---------------------------------------------------------------------------

-- The next `count` steps of the guide that apply to this character and
-- haven't been skipped, starting at fromIdx (included). Returns a list of
-- step indexes. `limit` caps how far ahead to look (default 200 steps).
function Engine:GetUpcomingSteps(guide, fromIdx, count, limit)
    local out = {}
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return out end
    count = count or 5
    local idx = math.max(1, fromIdx or 1)
    local last = math.min(#guide.steps, idx + (limit or 200) - 1)
    while idx <= last and #out < count do
        local step = guide.steps[idx]
        if self:IsStepApplicable(step) and not self:IsStepSkipped(guide.id, idx) then
            out[#out + 1] = idx
        end
        idx = idx + 1
    end
    return out
end

---------------------------------------------------------------------------
-- World and map positions
---------------------------------------------------------------------------

-- A map position (0-1) as a world position { cont, x, y } (yards), or nil.
function Ahead.ToWorld(mapId, nx, ny)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and mapId and nx and ny) then return nil end
    local vec = CreateVector2D and CreateVector2D(nx, ny) or { x = nx, y = ny }
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, mapId, vec)
    if not ok or not cont or not pos then return nil end
    local x, y = pos.x, pos.y
    if pos.GetXY then x, y = pos:GetXY() end
    if not x or not y then return nil end
    return { cont = cont, x = x, y = y }
end

-- Where a step is in the world, or nil.
function Ahead.StepWorld(step)
    local mapId, nx, ny = Engine:GetStepPoint(step)
    if not mapId then return nil end
    return Ahead.ToWorld(mapId, nx, ny)
end

-- Where the player is in the world, or nil.
function Ahead.PlayerWorld()
    if Engine.Travel and Engine.Travel.PlayerWorld then
        local ok, w = pcall(Engine.Travel.PlayerWorld, Engine.Travel)
        if ok then return w end
        return nil
    end
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return nil end
    local x, y = pos.x, pos.y
    if pos.GetXY then x, y = pos:GetXY() end
    return Ahead.ToWorld(map, x, y)
end

-- A step's position on the map being viewed (0-1, may fall outside that
-- range when the step is off the edge), plus its world position.
-- Returns nil when the step can't be placed on that map.
function Ahead.StepOnMap(step, viewedMap)
    local mapId, nx, ny = Engine:GetStepPoint(step)
    if not mapId or not viewedMap then return nil end
    local world = Ahead.ToWorld(mapId, nx, ny)
    if mapId == viewedMap then return nx, ny, world end
    if world and C_Map and C_Map.GetMapPosFromWorldPos then
        local vec = CreateVector2D and CreateVector2D(world.x, world.y) or { x = world.x, y = world.y }
        local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, world.cont, vec, viewedMap)
        if ok and pos then
            local x, y = pos.x, pos.y
            if pos.GetXY then x, y = pos:GetXY() end
            if x and y then return x, y, world end
        end
    end
    -- Fallback: the step's map drawn as a rectangle on the viewed map.
    if C_Map and C_Map.GetMapRectOnMap then
        local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, mapId, viewedMap)
        if ok and minX and maxX and minY and maxY and maxX > minX and maxY > minY then
            return minX + nx * (maxX - minX), minY + ny * (maxY - minY), world
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Line geometry
---------------------------------------------------------------------------

-- Clip a segment to a box (Liang-Barsky). Returns the clipped ends or nil.
function Ahead.ClipToBox(x1, y1, x2, y2, minX, minY, maxX, maxY)
    local t0, t1 = 0, 1
    local dx, dy = x2 - x1, y2 - y1
    local p = { -dx, dx, -dy, dy }
    local q = { x1 - minX, maxX - x1, y1 - minY, maxY - y1 }
    for i = 1, 4 do
        if p[i] == 0 then
            if q[i] < 0 then return nil end
        else
            local t = q[i] / p[i]
            if p[i] < 0 then
                if t > t1 then return nil end
                if t > t0 then t0 = t end
            else
                if t < t0 then return nil end
                if t < t1 then t1 = t end
            end
        end
    end
    return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

-- Points every `spacing` units along a segment (ends left clear so the
-- dots don't sit under the pins). At most maxDots: longer lines spread out.
function Ahead.DotsAlong(x1, y1, x2, y2, spacing, maxDots, gap)
    local out = {}
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    gap = gap or 0
    if len <= gap * 2 or spacing <= 0 then return out end
    local usable = len - gap * 2
    local n = math.floor(usable / spacing)
    if maxDots and n > maxDots then
        n = maxDots
        spacing = usable / n
    end
    for i = 0, n do
        local t = (gap + i * spacing) / len
        if t > 1 then break end
        out[#out + 1] = { x1 + dx * t, y1 + dy * t }
    end
    return out
end

---------------------------------------------------------------------------
-- The minimap
---------------------------------------------------------------------------

-- How far the minimap sees from its centre to its edge, in yards, when the
-- game won't say (zoom 0-5, outdoors and indoors).
local OUTDOOR_RADIUS = { 233.33, 200, 166.67, 133.33, 100, 66.67 }
local INDOOR_RADIUS = { 150, 120, 90, 60, 40, 25 }

function Ahead.MinimapRadiusYards()
    if C_Minimap and C_Minimap.GetViewRadius then
        local ok, r = pcall(C_Minimap.GetViewRadius)
        if ok and type(r) == "number" and r > 0 then return r end
    end
    local zoom = (Minimap and Minimap.GetZoom and Minimap:GetZoom()) or 0
    local indoors = IsIndoors and AetherGuide.Plain(IsIndoors())
    local list = indoors and INDOOR_RADIUS or OUTDOOR_RADIUS
    return list[zoom + 1] or list[1]
end

-- Whether the minimap turns with the player.
function Ahead.MinimapRotates()
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not get then return false end
    local ok, v = pcall(get, "rotateMinimap")
    return ok and v == "1"
end

-- Square minimaps (some UI add-ons) say so through GetMinimapShape.
function Ahead.MinimapIsSquare()
    if GetMinimapShape then
        local ok, shape = pcall(GetMinimapShape)
        return ok and shape == "SQUARE"
    end
    return false
end

-- A world position as an offset from the minimap's centre, in yards on the
-- screen (right and up are positive). `facing` only matters when rotating.
function Ahead.WorldToMinimap(target, me, facing, rotates)
    local dx, dy = target.x - me.x, target.y - me.y
    -- World x runs north and world y runs west.
    local sx, sy = -dy, dx
    if rotates and facing then
        local c, s = math.cos(-facing), math.sin(-facing)
        sx, sy = sx * c - sy * s, sx * s + sy * c
    end
    return sx, sy
end

-- Is a minimap offset (in pixels) inside the visible minimap of this radius?
function Ahead.InsideMinimap(px, py, radius, square)
    if square then return math.abs(px) <= radius and math.abs(py) <= radius end
    return px * px + py * py <= radius * radius
end

-- The facing the minimap uses, or 0.
function Ahead.Facing()
    if GetPlayerFacing then
        local ok, f = pcall(GetPlayerFacing)
        if ok and f then return f end
    end
    return 0
end
