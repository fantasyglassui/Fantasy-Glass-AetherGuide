-- AetherGuide/Flights.lua
-- Flight path checklist (/ag flights): the flight paths on your continent
-- you haven't learned yet, closest first, and the next one your route picks
-- up. Learned flight paths come from Travel.lua (it notes them each time you
-- open a flight master's map); the full list comes from the game's map data.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Flights = {}
Engine.Flights = Flights

Flights.MATCH_YARDS = 150   -- a route's flight path step this close to a node is that node

-- Enum.FlightPathFaction: 0 neutral, 1 Horde, 2 Alliance.
local function FactionEnum()
    local e = Enum and Enum.FlightPathFaction
    return (e and e.Horde) or 1, (e and e.Alliance) or 2
end

local function Dist(a, b)
    if not (a and b) or a.cont ~= b.cont then return nil end
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- The continent map the player is on (Enum.UIMapType.Continent = 2).
function Flights.ContinentMap()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo) then return nil end
    local want = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
    local id = C_Map.GetBestMapForUnit("player")
    for _ = 1, 10 do
        local info = id and C_Map.GetMapInfo(id)
        if not info then return nil end
        if info.mapType == want then return id, info.name end
        id = info.parentMapID
    end
    return nil
end

-- Node IDs this character has learned, from Travel.lua's notes.
function Flights.KnownIds()
    local t = AetherGuideCharDB and AetherGuideCharDB.travel and AetherGuideCharDB.travel.taxi
    local ids = {}
    for id in pairs(t or {}) do ids[id] = true end
    return ids
end

-- Every flight path on a continent map this faction can use, with world positions.
function Flights.NodesFor(mapId, faction)
    local out = {}
    if not (mapId and C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then return out end
    local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, mapId)
    if not ok or type(nodes) ~= "table" then return out end
    local horde, alliance = FactionEnum()
    local toWorld = Engine.Travel and Engine.Travel.ToWorld
    for _, n in ipairs(nodes) do
        local other = (faction == "Alliance" and n.faction == horde) or (faction == "Horde" and n.faction == alliance)
        local pos = n.position
        if n.nodeID and pos and not other then
            local x, y = pos.x, pos.y
            if pos.GetXY then x, y = pos:GetXY() end
            out[#out + 1] = { nodeID = n.nodeID, name = n.name, mapId = mapId, nx = x, ny = y,
                undiscovered = n.isUndiscovered, world = toWorld and toWorld(mapId, x, y) or nil }
        end
    end
    return out
end

-- Pure: which nodes are learned, which are missing (closest first).
-- known: { [nodeID] = true }. me: the player's world position or nil.
function Flights.Checklist(nodes, known, me)
    local list = { known = 0, total = #nodes, missing = {} }
    for _, n in ipairs(nodes) do
        if known[n.nodeID] or n.undiscovered == false then
            list.known = list.known + 1
        else
            n.distance = Dist(me, n.world)
            list.missing[#list.missing + 1] = n
        end
    end
    table.sort(list.missing, function(a, b)
        if a.distance and b.distance then return a.distance < b.distance end
        if a.distance or b.distance then return a.distance ~= nil end
        return tostring(a.name) < tostring(b.name)
    end)
    return list
end

-- The flight path node closest to a world point, within MATCH_YARDS.
function Flights.NodeAt(nodes, w)
    local best, bestD
    for _, n in ipairs(nodes) do
        local d = Dist(w, n.world)
        if d and d <= Flights.MATCH_YARDS and (not bestD or d < bestD) then best, bestD = n, d end
    end
    return best
end

-- The next flight path step on the route (from the current step on) that
-- isn't one you already know. nodes: every node you might match against.
function Flights.NextOnRoute(guide, fromIdx, nodes, known)
    if not guide then return nil end
    local toWorld = Engine.Travel and Engine.Travel.ToWorld
    for idx = math.max(1, fromIdx or 1), #guide.steps do
        local step = guide.steps[idx]
        if step.action == "FLY" and Engine:IsStepApplicable(step)
            and not Engine:IsStepSkipped(guide.id, idx) then
            local mapId, nx, ny = Engine:GetStepPoint(step)
            local node = mapId and toWorld and Flights.NodeAt(nodes, toWorld(mapId, nx, ny))
            if not (node and (known[node.nodeID] or node.undiscovered == false)) then
                return { idx = idx, step = step, node = node, guide = guide }
            end
        end
    end
    return nil
end

-- Nodes on every continent the route might use, for matching route steps.
local CONTINENTS = { 1414, 1415 } -- Kalimdor, Eastern Kingdoms
function Flights:AllNodes(faction)
    local all, seen = {}, {}
    local here = self.ContinentMap()
    local maps = { here }
    for _, m in ipairs(CONTINENTS) do if m ~= here then maps[#maps + 1] = m end end
    for _, m in ipairs(maps) do
        if m and not seen[m] then
            seen[m] = true
            for _, n in ipairs(self.NodesFor(m, faction)) do all[#all + 1] = n end
        end
    end
    return all
end

-- Everything the window shows.
function Flights:Summary()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local mapId, contName = self.ContinentMap()
    local known = self.KnownIds()
    local me = Engine.Travel and Engine.Travel:PlayerWorld()
    local s = self.Checklist(self.NodesFor(mapId, faction), known, me)
    s.continent = contName
    s.learnedAny = next(known) ~= nil
    local _, idx, guide = Engine:GetActiveStep()
    s.nextStep = self.NextOnRoute(guide, idx, self:AllNodes(faction), known)
    return s
end

local function Yards(d)
    if not d then return "" end
    if d >= 1000 then return (AetherGuide:ThemeText(L[" |cff99aabb%.1fk yds|r"])):format(d / 1000) end
    return (AetherGuide:ThemeText(" |cff99aabb%d yds|r")):format(math.floor(d + 0.5))
end

function Flights.NextLine(n)
    if not n then return L["Your route has no more flight paths to learn."] end
    local name = n.node and n.node.name or (n.step.note or L["a flight path"])
    local zone = Engine.Search and Engine.Search.ZoneName(n.step.zoneMapId)
    return (AetherGuide:ThemeText(L["Next on your route: |cffffffff%s|r (step %d%s)"])):format(name, n.idx, zone and (", " .. zone) or "")
end

-- A place to put the map pin for a node: its zone if the game allows, else the continent.
function Flights.PointFor(n)
    if C_Map and C_Map.GetMapInfoAtPosition and C_Map.GetMapPosFromWorldPos and n.world then
        local zone = C_Map.GetMapInfoAtPosition(n.mapId, n.nx, n.ny)
        if zone and zone.mapID then
            local pos = CreateVector2D and CreateVector2D(n.world.x, n.world.y) or { x = n.world.x, y = n.world.y }
            local ok, _, mp = pcall(C_Map.GetMapPosFromWorldPos, n.world.cont, pos, zone.mapID)
            if ok and mp then
                local x, y = mp.x, mp.y
                if mp.GetXY then x, y = mp:GetXY() end
                if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return zone.mapID, x, y end
            end
        end
    end
    return n.mapId, n.nx, n.ny
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local panel

local function Refresh()
    if not (panel and panel:IsShown()) then return end
    local s = Flights:Summary()
    local items = {}
    local nxt = s.nextStep
    items[#items + 1] = { text = Flights.NextLine(nxt), tooltip = nxt and nxt.step.note or nil,
        onClick = nxt and function() Engine:SelectGuide(nxt.guide.id, nxt.idx) end or nil }
    items[#items + 1] = { text = " " }
    if s.total == 0 then
        items[#items + 1] = { text = AetherGuide:ThemeText(L["|cff99aabbThe game didn't list any flight paths for this map.|r"]) }
    else
        items[#items + 1] = { text = (AetherGuide:ThemeText(L["|cffffd966Still to learn in %s|r  (%d of %d known)"])):format(
            s.continent or L["this continent"], s.known, s.total) }
        if not s.learnedAny then
            items[#items + 1] = { text = AetherGuide:ThemeText(L["|cffff9f66Open any flight master's map once so AetherGuide can see which you know.|r"]) }
        end
        for _, n in ipairs(s.missing) do
            items[#items + 1] = { text = "  " .. tostring(n.name) .. Yards(n.distance), node = n,
                tooltip = L["Click to put a pin on the map."],
                onClick = function(item)
                    local mapId, x, y = Flights.PointFor(item.node)
                    Engine:SetWaypoint({ zoneMapId = mapId, x = x, y = y }, true)
                end }
        end
        if #s.missing == 0 then items[#items + 1] = { text = L["  You know them all. Nice!"] } end
    end
    panel.list:SetItems(items)
end

local function EnsurePanel()
    if panel or not (Engine.Panels and Engine.ApplyGlassStyle) then return panel end
    local P = Engine.Panels
    panel = P:Create({ name = "AetherGuideFlightsPanel", key = "flights", title = L["Flight paths"], width = 360, height = 290 })
    panel.list = P:List(panel, 14, 18)
    panel.list:SetPoint("TOPLEFT", 6, -30)
    panel.list:SetPoint("RIGHT", -6, 0)
    panel.list:SetHeight(14 * 18)
    panel:HookScript("OnShow", Refresh)
    return panel
end

function Flights:Toggle()
    if not EnsurePanel() then return false end
    if panel:IsShown() then panel:Hide() else panel:Show() end
    return true
end

local events = AetherGuide:EventFrame("Flights")
AetherGuide.SafeRegister(events, "TAXIMAP_OPENED")
AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
events:SetScript("OnEvent", Engine:Guard("flights", function()
    -- Travel.lua records the map on the same event; look after it has.
    if C_Timer and C_Timer.After then C_Timer.After(0.2, Refresh) else Refresh() end
end))
Engine:RegisterCallback("STEP_CHANGED", function() Refresh() end)

Engine:RegisterSlash("flights", function()
    if Flights:Toggle() then return end
    local s = Flights:Summary()
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. Flights.NextLine(s.nextStep))
    AetherGuide.Out((L["  %d of %d flight paths known in %s."]):format(s.known, s.total, s.continent or L["this continent"]))
    for i = 1, math.min(8, #s.missing) do AetherGuide.Out("  " .. tostring(s.missing[i].name) .. Yards(s.missing[i].distance)) end
end, "flight paths you still need")

---------------------------------------------------------------------------
-- Flight path nearby (4.0): a line under the step when you pass close to a
-- flight path you haven't learned, so you can grab it on the way.
---------------------------------------------------------------------------
Flights.NEARBY_YARDS = 250

Engine:RegisterSetting({
    key = "flightNearby", section = "travel", default = true,
    label = "Point out flight paths nearby",
    tooltip = "Under the step, say when you're close to a flight path you haven't learned yet.",
})

-- The closest unlearned node within NEARBY_YARDS of me, or nil. Pure.
function Flights.Nearby(nodes, known, me)
    local list = Flights.Checklist(nodes, known, me)
    local n = list.missing[1]
    if n and n.distance and n.distance <= Flights.NEARBY_YARDS then return n end
    return nil
end

local nearbyCache = { at = -1 }
-- The unlearned flight path you're close to (looked up at most every 2 s), or nil.
function Flights:NearbyNode()
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then return nil end
    local now = GetTime and GetTime() or 0
    if now - nearbyCache.at >= 2 then
        nearbyCache.at = now
        local faction = UnitFactionGroup and UnitFactionGroup("player")
        local mapId = self.ContinentMap()
        local me = Engine.Travel and Engine.Travel:PlayerWorld()
        nearbyCache.node = me and self.Nearby(self.NodesFor(mapId, faction), self.KnownIds(), me) or nil
    end
    return nearbyCache.node
end
function Flights:ResetNearby() nearbyCache.at = -1; nearbyCache.node = nil end

function Flights:NearbyLine()
    if not Engine:GetSetting("flightNearby") then return nil end
    local n = self:NearbyNode()
    if not n then return nil end
    return AetherGuide:ThemeText("|cff7fd1ff") .. (L["Flight path nearby: %s isn't learned yet."]):format(tostring(n.name)) .. "|r"
end

Engine:RegisterNoteLine("flightNearby", function() return Flights:NearbyLine() end, 70)

---------------------------------------------------------------------------
-- Flight master unlock alert (4.5): the line under the step is easy to miss,
-- so the first time you come close to a flight path you haven't learned, say
-- it once in chat as well (once per flight path each session).
---------------------------------------------------------------------------
Engine:RegisterSetting({
    key = "flightNearbyAlert", section = "travel", default = true,
    label = "Flight path alert in chat",
    tooltip = "The first time you pass close to a flight path you haven't learned, say so once in chat.",
})

Flights.alerted = {}
-- Should we alert for this node now? Pure on the table of nodes already told.
function Flights.ShouldAlert(node, alerted)
    return node ~= nil and node.nodeID ~= nil and not alerted[node.nodeID]
end

function Flights:AlertTick()
    if InCombatLockdown and InCombatLockdown() then return end
    local n = self:NearbyNode()
    if not self.ShouldAlert(n, self.alerted) then return end
    self.alerted[n.nodeID] = true
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (L["You're near the %s flight path and haven't learned it. Talk to its flight master to learn it."]):format(tostring(n.name)))
end

Engine:RegisterNavigationTask("flightNearbyAlert", 2, function() return Engine:GetSetting("flightNearbyAlert") ~= false end,
    function() Flights:AlertTick() end)
