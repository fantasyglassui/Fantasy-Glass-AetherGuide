-- AetherGuide/RouteLines.lua
-- Route lines: dotted lines joining the next few steps in order, on the
-- world map and on the minimap, so you can see the path ahead.
--
-- Light on work: the world map lines are only redrawn when the step changes,
-- the map being viewed changes or the setting is switched. The minimap only
-- moves its dots when you move, turn or zoom (checked ten times a second);
-- where the steps are in the world is worked out once per step change.
-- Lines only join steps on the same continent.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local Ahead = Engine.RouteAhead
if not Ahead then return end

local RouteLines = {}
Engine.RouteLines = RouteLines

RouteLines.STEPS = 8            -- how many steps ahead are joined
RouteLines.MAP_SPACING = 10     -- pixels between dots on the world map
RouteLines.MAP_GAP = 9          -- clear space around each pin
RouteLines.MAP_MAX_DOTS = 90    -- per line; longer lines spread their dots out
RouteLines.MINI_SPACING = 7     -- pixels between dots on the minimap
RouteLines.MINI_MAX_DOTS = 40

local COLOR = Engine.Palette.rgb.border

Engine:RegisterSetting({
    key = "routeLines", section = "map",
    label = "Route lines on the map",
    tooltip = "Dotted lines join the next few steps on the world map and the minimap, so you can see the way ahead.",
    default = true,
    onChange = function() RouteLines:RefreshAll() end,
})

function RouteLines:Enabled()
    return Engine:GetSetting("routeLines") ~= false and not (Engine:IsHardcoreProfile() and Engine.HardcoreTravel)
end

---------------------------------------------------------------------------
-- Working out the lines (no drawing; tested on its own)
---------------------------------------------------------------------------

-- The steps the lines join: { idx, step, world } for the next few steps that
-- have a place on the map.
function RouteLines:Points()
    local guide = Engine:GetActiveGuide()
    local _, activeIdx = Engine:GetActiveStep()
    if not guide or not activeIdx then return {} end
    local out = {}
    for _, idx in ipairs(Engine:GetUpcomingSteps(guide, activeIdx, self.STEPS)) do
        local step = guide.steps[idx]
        if Engine:GetStepPoint(step) then
            out[#out + 1] = { idx = idx, step = step, world = Ahead.StepWorld(step) }
        end
    end
    return out
end

-- Two steps can be joined when they're on the same continent (or, when the
-- game can't say, on the same map).
local function SameContinent(a, b)
    if a.world and b.world then return a.world.cont == b.world.cont end
    local am = Engine:GetStepPoint(a.step)
    local bm = Engine:GetStepPoint(b.step)
    return am ~= nil and am == bm
end
RouteLines.SameContinent = SameContinent

-- 9.0 (9132): two steps on different floors of one building or dungeon
-- aren't joined by a line (it would cut through floors); /ag gps floors
-- says where the floor changes are instead (Floors.lua).
function RouteLines.FloorChange(a, b)
    local FL = Engine.Floors
    if not (FL and FL.Change and FL.StepMap) then return false end
    local am, bm = FL:StepMap(a.step), FL:StepMap(b.step)
    return FL.Change(am, bm) ~= nil
end

-- Lines on a map, in that map's 0-1 space, already clipped to its edges:
-- { x1, y1, x2, y2, first = true for the line leaving the current step }.
function RouteLines:MapSegments(viewedMap, points)
    if Engine.ReferenceWorld and Engine.ReferenceWorld:Enabled() then
        local hint=Engine:GetTravelHint(Engine:GetActiveStep())
        local segs={}
        if hint and hint.referenceMap==viewedMap and hint.referencePoints then
            local pts=hint.referencePoints
            -- Draw only the first 64 genuine consecutive region links, never a shortcut.
            for i=1,math.min(#pts-1,64) do local a,b=pts[i],pts[i+1];segs[#segs+1]={a.x,a.y,b.x,b.y,first=i==1} end
        end
        return segs
    end
    points = points or self:Points()
    local placed = {}
    for i, p in ipairs(points) do
        local x, y = Ahead.StepOnMap(p.step, viewedMap)
        if x then placed[i] = { x = x, y = y } end
    end
    local segs = {}
    for i = 1, #points - 1 do
        local a, b = placed[i], placed[i + 1]
        if a and b and SameContinent(points[i], points[i + 1]) and not RouteLines.FloorChange(points[i], points[i + 1]) then
            local x1, y1, x2, y2 = Ahead.ClipToBox(a.x, a.y, b.x, b.y, 0, 0, 1, 1)
            if x1 then
                segs[#segs + 1] = { x1, y1, x2, y2, first = (i == 1) }
            end
        end
    end
    return segs
end

-- Lines on the minimap, in pixels from its centre, clipped to its edge.
-- me = player world position; radiusPx = half the minimap's width.
function RouteLines:MinimapSegments(points, me, facing, rotates, radiusPx, radiusYards, square)
    local segs, nodes = {}, {}
    if not me or not radiusPx or radiusPx <= 0 or not radiusYards or radiusYards <= 0 then return segs, nodes end
    local scale = radiusPx / radiusYards
    local px = {}
    for i, p in ipairs(points) do
        if p.world and p.world.cont == me.cont then
            local sx, sy = Ahead.WorldToMinimap(p.world, me, facing, rotates)
            px[i] = { sx * scale, sy * scale }
            if Ahead.InsideMinimap(px[i][1], px[i][2], radiusPx, square) then
                nodes[#nodes + 1] = { px[i][1], px[i][2], current = (i == 1) }
            end
        end
    end
    for i = 1, #points - 1 do
        local a, b = px[i], px[i + 1]
        if a and b then
            local x1, y1, x2, y2 = Ahead.ClipToBox(a[1], a[2], b[1], b[2], -radiusPx, -radiusPx, radiusPx, radiusPx)
            if x1 then segs[#segs + 1] = { x1, y1, x2, y2, first = (i == 1) } end
        end
    end
    return segs, nodes
end

---------------------------------------------------------------------------
-- Drawing: a pool of small dot textures per surface
---------------------------------------------------------------------------
local function NewPool(frame)
    return { frame = frame, dots = {}, used = 0 }
end

local function ResetPool(pool)
    for i = 1, pool.used do pool.dots[i]:Hide() end
    pool.used = 0
end

-- At most this many dots per surface: the pool keeps what it made, so a very
-- long route can't make it grow without end (6.0 final #27).
RouteLines.MAX_POOL_DOTS = 600

local function PlaceDot(pool, x, y, size, alpha, anchor)
    if pool.used >= RouteLines.MAX_POOL_DOTS then return nil end
    pool.used = pool.used + 1
    local dot = pool.dots[pool.used]
    if not dot then
        dot = pool.frame:CreateTexture(nil, "OVERLAY")
        pool.dots[pool.used] = dot
    end
    dot:SetColorTexture(COLOR[1], COLOR[2], COLOR[3], alpha)
    dot:SetSize(size, size)
    dot:ClearAllPoints()
    dot:SetPoint("CENTER", pool.frame, anchor, x, y)
    dot:Show()
    return dot
end

---------------------------------------------------------------------------
-- World map
---------------------------------------------------------------------------
local mapFrame, mapPool

local function MapCanvas()
    if not (WorldMapFrame and WorldMapFrame.ScrollContainer) then return nil end
    return WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer
end

local function EnsureMapFrame()
    if mapFrame then return mapFrame end
    local canvas = MapCanvas()
    if not canvas or not CreateFrame then return nil end
    mapFrame = CreateFrame("Frame", "AetherGuideRouteLinesMap", canvas)
    mapFrame:SetAllPoints(canvas)
    mapFrame:SetFrameStrata("HIGH")
    -- Just under the step pins (MapPins.lua puts them at canvas level + 10).
    mapFrame:SetFrameLevel((canvas:GetFrameLevel() or 0) + 9)
    mapPool = NewPool(mapFrame)
    if canvas.HookScript then
        canvas:HookScript("OnSizeChanged", function() RouteLines:RefreshWorldMap() end)
    end
    return mapFrame
end

function RouteLines:RefreshWorldMap()
    if mapPool then ResetPool(mapPool) end
    if not self:Enabled() then return end
    if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
    local viewedMap = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not viewedMap or not EnsureMapFrame() then return end
    local w, h = mapFrame:GetWidth(), mapFrame:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end

    for _, seg in ipairs(self:MapSegments(viewedMap)) do
        local dots = Ahead.DotsAlong(seg[1] * w, seg[2] * h, seg[3] * w, seg[4] * h,
            self.MAP_SPACING, self.MAP_MAX_DOTS, self.MAP_GAP)
        local alpha = seg.first and 0.95 or 0.65
        for _, d in ipairs(dots) do
            PlaceDot(mapPool, d[1], -d[2], seg.first and 4 or 3, alpha, "TOPLEFT")
        end
    end
end

---------------------------------------------------------------------------
-- Minimap
---------------------------------------------------------------------------
local miniFrame, miniPool
local miniPoints = {}
local last = {}

local function EnsureMiniFrame()
    if miniFrame then return miniFrame end
    if not (Minimap and CreateFrame) then return nil end
    miniFrame = CreateFrame("Frame", "AetherGuideRouteLinesMinimap", Minimap)
    miniFrame:SetAllPoints(Minimap)
    miniFrame:SetFrameLevel((Minimap:GetFrameLevel() or 0) + 4)
    miniPool = NewPool(miniFrame)
    Engine:RegisterNavigationTask("routeLines",0.1,function() return miniFrame:IsVisible() end,function() RouteLines:DrawMinimap(false) end)
    return miniFrame
end

-- Where the next steps are in the world: worked out on step changes only.
function RouteLines:RefreshMinimap()
    miniPoints = self:Enabled() and not (Engine.ReferenceWorld and Engine.ReferenceWorld:Enabled()) and self:Points() or {}
    if not EnsureMiniFrame() then return end
    if #miniPoints < 1 then
        ResetPool(miniPool)
        miniFrame:Hide()
        return
    end
    miniFrame:Show()
    self:DrawMinimap(true)
end

function RouteLines:DrawMinimap(force)
    if not miniFrame or not miniPool then return end
    local me = Ahead.PlayerWorld()
    if not me then ResetPool(miniPool); return end
    local facing = Ahead.Facing()
    local rotates = Ahead.MinimapRotates()
    local radiusYards = Ahead.MinimapRadiusYards()
    local radiusPx = (Minimap:GetWidth() or 140) / 2
    local square = Ahead.MinimapIsSquare()
    -- Nothing moved: leave the dots where they are.
    if not force and last.x == me.x and last.y == me.y and last.r == radiusYards
        and last.px == radiusPx and (not rotates or last.f == facing) and last.rot == rotates then
        return
    end
    last.x, last.y, last.r, last.px, last.f, last.rot = me.x, me.y, radiusYards, radiusPx, facing, rotates

    ResetPool(miniPool)
    local segs, nodes = self:MinimapSegments(miniPoints, me, facing, rotates, radiusPx, radiusYards, square)
    local inner = radiusPx - 2
    for _, seg in ipairs(segs) do
        local dots = Ahead.DotsAlong(seg[1], seg[2], seg[3], seg[4], self.MINI_SPACING, self.MINI_MAX_DOTS, 4)
        for _, d in ipairs(dots) do
            if Ahead.InsideMinimap(d[1], d[2], inner, square) then
                PlaceDot(miniPool, d[1], d[2], 2, seg.first and 0.95 or 0.7, "CENTER")
            end
        end
    end
    for _, n in ipairs(nodes) do
        PlaceDot(miniPool, n[1], n[2], n.current and 6 or 5, 1, "CENTER")
    end
end

---------------------------------------------------------------------------
-- When to redraw
---------------------------------------------------------------------------
function RouteLines:RefreshAll()
    self:RefreshWorldMap()
    self:RefreshMinimap()
end

Engine:RegisterNavigationTask("referenceWorldMap",1,function()return Engine.ReferenceWorld and Engine.ReferenceWorld:Enabled() and WorldMapFrame and WorldMapFrame:IsShown() end,function()RouteLines:RefreshWorldMap()end)
local hooked = false
local function HookWorldMap()
    if hooked or not WorldMapFrame then return end
    hooked = true
    WorldMapFrame:HookScript("OnShow", function() RouteLines:RefreshWorldMap() end)
    if hooksecurefunc then
        if WorldMapFrame.SetMapID then
            hooksecurefunc(WorldMapFrame, "SetMapID", function() RouteLines:RefreshWorldMap() end)
        end
        if WorldMapFrame.OnMapChanged then
            hooksecurefunc(WorldMapFrame, "OnMapChanged", function() RouteLines:RefreshWorldMap() end)
        end
    end
end

Engine:RegisterCallback("ENGINE_READY", function()
    HookWorldMap()
    RouteLines:RefreshAll()
end)
-- The step, the guide, the guide list, route data, choices, skips, filters,
-- settings, the zone or your level changed (Foundation.lua's route caches):
-- the next steps' points are worked out again.
Engine:RegisterCallback("ROUTE_CACHES_STALE", function() RouteLines:RefreshAll() end)

-- Zone changes can make a step's world position known (or not).
local events = AetherGuide:EventFrame("RouteLines")
AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Engine:Guard("route lines", function()
    HookWorldMap()
    RouteLines:RefreshMinimap()
end))
