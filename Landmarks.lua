-- AetherGuide/Landmarks.lua
-- Landmark navigation (6.0 #6006): directions by things you can see, such
-- as "past the inn" or "turn left at the flight master". Nothing is made up:
-- the landmarks of a map come from data the add-on already has:
--   * inns, flight masters, trainers and vendors (the reference services,
--     AetherGuide_Services, the same data as the map's service pins);
--   * mailboxes (the guidance data, AetherGuide_Guidance);
--   * the named areas of a zone (towns, camps, lakes), when a pack with
--     places is installed (Places.lua);
--   * your own pins (MyPins.lua).
-- The game itself says which area you're standing in (the subzone name).
-- Bridges, roads and buildings without an NPC aren't in any data, so the
-- directions never mention them.
--
-- Used by the next turn and /ag gps (AdventureGPS.lua), pins, the trip
-- planner and the way back to the route. The setting turns the landmark
-- words off; the turns stay.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local LM = {}
E.Landmarks = LM

LM.NEAR = 45          -- yards: a landmark this close to a spot is "at" it
LM.PAST = 30          -- yards: this close to the way, you go past it
LM.CACHE = 6          -- maps whose landmarks are kept

E:RegisterSetting({ key = "landmarkDirections", section = "map", default = true,
    label = L["Directions by landmarks"],
    tooltip = L["Say the inn, flight master, mailbox or named place you pass or turn at. Only places the add-on has data for are named."],
    onChange = function() LM.cache, LM.order = {}, {} end })

function LM:Enabled() return E:GetSetting("landmarkDirections") ~= false end

-- How a landmark reads in a sentence. Pure.
LM.PRIORITY = { area = 1, inn = 1, flight = 1, pin = 1, mailbox = 2, npc = 3 }
function LM.Label(kind, name)
    if kind == "inn" then return name and (L["the inn (%s)"]):format(name) or L["the inn"]
    elseif kind == "flight" then return L["the flight master"]
    elseif kind == "mailbox" then return L["the mailbox"]
    elseif kind == "pin" then return (L["your pin (%s)"]):format(tostring(name or "?"))
    end
    return tostring(name or "?")
end

---------------------------------------------------------------------------
-- Map scale: yards across a map, so distances work on map points
---------------------------------------------------------------------------
local scales = {}
function LM.Scale(map)
    if scales[map] then return scales[map][1], scales[map][2] end
    local T = E.Travel
    local a = T and T.ToWorld and T.ToWorld(map, 0, 0)
    local b = a and T.ToWorld(map, 1, 0)
    local c = a and T.ToWorld(map, 0, 1)
    if not (a and b and c) or a.cont ~= b.cont then return nil end
    local w = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
    local h = math.sqrt((c.x - a.x) ^ 2 + (c.y - a.y) ^ 2)
    if w <= 0 or h <= 0 then return nil end
    scales[map] = { w, h }
    return w, h
end

-- Yards between two points of one map (0-1), given its size. Pure.
function LM.Yards(w, h, x1, y1, x2, y2)
    return math.sqrt(((x1 - x2) * w) ^ 2 + ((y1 - y2) * h) ^ 2)
end

-- Yards from a point to a segment, and how far along it (0-1). Pure.
function LM.ToSegment(w, h, px, py, ax, ay, bx, by)
    local dx, dy = (bx - ax) * w, (by - ay) * h
    local len2 = dx * dx + dy * dy
    local t = 0
    if len2 > 0 then t = math.max(0, math.min(1, (((px - ax) * w) * dx + ((py - ay) * h) * dy) / len2)) end
    local cx, cy = ax + (bx - ax) * t, ay + (by - ay) * t
    return LM.Yards(w, h, px, py, cx, cy), t
end

---------------------------------------------------------------------------
-- The landmarks of a map: { { x, y (0-1), kind, name, label } }
---------------------------------------------------------------------------
local function Side() return UnitFactionGroup and E.Plain(UnitFactionGroup("player")) or nil end

-- Build the list from plain data. Pure: src = { services = { {id, name,
-- kind, side, x, y, title} }, mailboxes = { x, y, x, y, ... } (0-100),
-- areas = { { name, x, y } } (0-100), pins = { { x, y, note, zone } } (0-1) }.
function LM.Build(src)
    local out, seenNpc = {}, {}
    src = src or {}
    for _, s in ipairs(src.services or {}) do
        if s[3] == "inn" or s[3] == "flight" then seenNpc[s[1] or s[2]] = true end
    end
    for _, s in ipairs(src.services or {}) do
        local kind = s[3]
        local x, y = tonumber(s[5]), tonumber(s[6])
        if x and y then
            if kind == "inn" or kind == "flight" then
                out[#out + 1] = { x = x / 100, y = y / 100, kind = kind, name = s[2], label = LM.Label(kind, s[2]) }
            elseif (kind == "trainer" or kind == "vendor") and not seenNpc[s[1] or s[2]] then
                local name = s[2]
                if type(s[7]) == "string" and s[7] ~= "" then name = ("%s (%s)"):format(s[2], s[7]) end
                out[#out + 1] = { x = x / 100, y = y / 100, kind = "npc", name = name, label = LM.Label("npc", name) }
            end
        end
    end
    local m = src.mailboxes or {}
    for i = 1, #m - 1, 2 do
        local x, y = tonumber(m[i]), tonumber(m[i + 1])
        if x and y then out[#out + 1] = { x = x / 100, y = y / 100, kind = "mailbox", label = LM.Label("mailbox") } end
    end
    for _, a in ipairs(src.areas or {}) do
        local x, y = tonumber(a.x), tonumber(a.y)
        if x and y and type(a.name) == "string" and a.name ~= "" then
            out[#out + 1] = { x = x / 100, y = y / 100, kind = "area", name = a.name, label = a.name }
        end
    end
    for _, p in ipairs(src.pins or {}) do
        local x, y = tonumber(p.x), tonumber(p.y)
        if x and y then
            local name = p.note or p.zone
            out[#out + 1] = { x = x, y = y, kind = "pin", name = name, label = LM.Label("pin", name) }
        end
    end
    return out
end

LM.cache, LM.order = {}, {}

function LM:Sources(map)
    local R = E.ReferenceWorld
    local src = { services = R and R.Services and R:Services(map, nil, Side()) or {} }
    local G = E.Guidance
    local data = G and G.Data and G:Data()
    src.mailboxes = data and data.mailboxes and data.mailboxes[map] or nil
    local P = E.Places
    if P then
        if P.EnsureData then pcall(P.EnsureData, P) end
        src.areas = P.areas and P.areas[map] or nil
    end
    local pins = {}
    for _, p in ipairs(type(AetherGuideDB) == "table" and AetherGuideDB.myPins or {}) do
        if type(p) == "table" and p.mapId == map then pins[#pins + 1] = p end
    end
    src.pins = pins
    return src
end

function LM:ForMap(map)
    if not map then return {} end
    local c = self.cache[map]
    if c then return c end
    c = LM.Build(self:Sources(map))
    self.cache[map] = c
    self.order[#self.order + 1] = map
    while #self.order > LM.CACHE do self.cache[table.remove(self.order, 1)] = nil end
    return c
end

-- Your pins changed: forget their maps' lists.
function LM:Forget(map)
    if map then self.cache[map] = nil else self.cache, self.order = {}, {} end
end

-- The best landmark within `within` yards of a point: landmark, yards. The
-- inn or a named place beats a vendor a little closer. Pure on the list.
function LM.Nearest(list, w, h, x, y, within)
    local best, bestScore, bestYards
    within = within or LM.NEAR
    for _, lm in ipairs(list or {}) do
        local d = LM.Yards(w, h, x, y, lm.x, lm.y)
        if d <= within then
            local score = d + ((LM.PRIORITY[lm.kind] or 3) - 1) * 15
            if not bestScore or score < bestScore then best, bestScore, bestYards = lm, score, d end
        end
    end
    return best, bestYards
end

-- Landmarks you pass along a segment, not near either end: { lm }, in the
-- order you reach them. Pure.
function LM.Along(list, w, h, ax, ay, bx, by, within, skipEnds)
    within, skipEnds = within or LM.PAST, skipEnds or LM.NEAR
    local found = {}
    for _, lm in ipairs(list or {}) do
        if (LM.PRIORITY[lm.kind] or 3) <= 2 then
            local d, t = LM.ToSegment(w, h, lm.x, lm.y, ax, ay, bx, by)
            if d <= within and LM.Yards(w, h, lm.x, lm.y, ax, ay) > skipEnds and LM.Yards(w, h, lm.x, lm.y, bx, by) > skipEnds then
                found[#found + 1] = { lm = lm, t = t }
            end
        end
    end
    table.sort(found, function(a, b) return a.t < b.t end)
    local out = {}
    for _, f in ipairs(found) do out[#out + 1] = f.lm end
    return out
end

-- "by the inn" / "near Goldshire" for a spot on a map, or nil.
function LM:Near(map, x, y, within)
    if not (self:Enabled() and map and x and y) then return nil end
    local w, h = LM.Scale(map)
    if not w then return nil end
    local lm, d = LM.Nearest(self:ForMap(map), w, h, x, y, within or LM.NEAR)
    if not lm then return nil end
    return lm, d
end

local function MapName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return type(info) == "table" and E.Plain(info.name) or nil
end
LM.MapName = MapName

-- Words for a spot: "by the inn, Elwynn Forest", "Goldshire, Elwynn Forest"
-- or just the zone. Used to name pins and where you left the route. bare:
-- "the inn, Elwynn Forest", to follow "to" or "at".
function LM:SpotName(map, x, y, bare)
    local zone = MapName(map)
    local lm = self:Near(map, x, y, 80)
    if lm then
        local near = (bare or lm.kind == "area") and lm.label or (L["by %s"]):format(lm.label)
        return zone and ("%s, %s"):format(near, zone) or near
    end
    return zone
end

-- Where you stand now: the game's own area name, or a landmark, or the zone.
function LM:Here()
    local sub = GetSubZoneText and E.Plain(GetSubZoneText())
    local zone = GetZoneText and E.Plain(GetZoneText())
    if type(sub) == "string" and sub ~= "" and sub ~= zone then
        return type(zone) == "string" and zone ~= "" and ("%s, %s"):format(sub, zone) or sub
    end
    local R = E.ReferenceWorld
    local map, x, y
    if R and R.PlayerPoint then map, x, y = R:PlayerPoint() end
    if map then return self:SpotName(map, x, y, true) end
    return type(zone) == "string" and zone ~= "" and zone or nil
end
