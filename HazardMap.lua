-- AetherGuide/HazardMap.lua
-- 6.0 #6028 Hazard proximity map: the dangerous places near you, as pins on
-- the world map and as a list (/ag hazards). Only places the add-on knows
-- from data it already has or from what you recorded:
--   * deaths and close calls of your characters (danger evidence, 5.0, and
--     the survival history when you keep it), with what caused them;
--   * hazards you marked yourself for hardcore travel (/ag hctravel hazard);
--   * the patrol paths of elite, rare elite and boss monsters hostile to you
--     (AetherGuide_Risk/Patrols.lua).
-- On by itself for Hardcore characters. No pin doesn't mean safe.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local HM = {}
E.HazardMap = HM

HM.MERGE = 1.5        -- map %: spots this close are one place
HM.MAX_PINS = 60      -- pins at most on one map (nearest to you first)
HM.PATROL_POINTS = 5  -- pins along one patrol path
HM.SHOW = 8           -- rows in /ag hazards
HM.NEAR_YARDS = 600   -- /ag hazards lists places within this

E:RegisterSetting({ key = "hazardMap", section = "safety", default = false, hardcoreOnly = true,
    label = L["Dangerous places on the world map"],
    tooltip = L["Pins on the world map where your characters died or nearly died, hazards you marked and elite patrol paths. On by itself for Hardcore characters. /ag hazards lists the nearest."],
    onChange = function() if E.RefreshWorldMapPins then E:RefreshWorldMapPins() end end })

local function P(v) return E.Plain(v) end
local function On() return E:HardcoreOnly("hazardMap") end
HM.On = On

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- Merge spots (map %) of deaths and close calls that are within HM.MERGE:
-- one place with the counts added, a death winning over a close call.
-- list: { { kind = "death"|"close", x, y, by, n } }. Pure.
function HM.Merge(list)
    local out = {}
    for _, h in ipairs(list or {}) do
        local into
        if h.kind == "death" or h.kind == "close" then
            for _, o in ipairs(out) do
                if (o.kind == "death" or o.kind == "close") and math.abs(o.x - h.x) <= HM.MERGE and math.abs(o.y - h.y) <= HM.MERGE then
                    into = o
                    break
                end
            end
        end
        if into then
            into.n = (into.n or 1) + (h.n or 1)
            if h.kind == "death" then into.deaths = (into.deaths or 0) + (h.n or 1) else into.close = (into.close or 0) + (h.n or 1) end
            if h.kind == "death" and into.kind ~= "death" then into.kind, into.by = "death", h.by or into.by end
            into.by = into.by or h.by
            -- 9.0 (9212): the newest observation dates the place.
            if tonumber(h.at) and h.at > (tonumber(into.at) or 0) then into.at, into.b = h.at, h.b end
        else
            local c = {}
            for k, v in pairs(h) do c[k] = v end
            c.n = h.n or 1
            if h.kind == "death" then c.deaths = c.n elseif h.kind == "close" then c.close = c.n end
            out[#out + 1] = c
        end
    end
    return out
end

-- Up to n points spread along a path { {x, y} }. Pure.
function HM.Sample(points, n)
    local out = {}
    if #points <= n then
        for _, p in ipairs(points) do out[#out + 1] = p end
        return out
    end
    for i = 1, n do
        local at = math.floor((i - 1) * (#points - 1) / (n - 1) + 0.5) + 1
        out[#out + 1] = points[at]
    end
    return out
end

-- Sort places by distance to (px, py), in the same units. Pure.
function HM.ByDistance(list, px, py)
    for _, h in ipairs(list) do h.d = math.sqrt((h.x - px) ^ 2 + (h.y - py) ^ 2) end
    table.sort(list, function(a, b) return a.d < b.d end)
    return list
end

---------------------------------------------------------------------------
-- Collecting from the add-on's data
---------------------------------------------------------------------------
local function MapPosFromWorld(cont, wx, wy, mid)
    if not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
    local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, CreateVector2D(wx, wy), mid)
    if not ok or not pos then return nil end
    local x, y = P(pos.x), P(pos.y)
    if not (x and y) or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return x * 100, y * 100
end

-- Kept a little while per map: deaths, marks and patrols change rarely.
HM.KEEP_FOR = 30
local cache = {}
function HM:Changed() cache = {} end
local function Now() return P(GetTime and GetTime()) or 0 end

-- Every known hazard on a map: { { kind, x, y (map %), by, level, elite, n,
-- radius, name } }. kind: "death", "close", "marked" or "patrol".
function HM:OnMap(mid)
    mid = tonumber(mid)
    if not mid then return {} end
    local c = cache[mid]
    if c and Now() - c.at < HM.KEEP_FOR then return c.list end
    local spots = {}
    local DE = E.DangerEvidence
    if DE and DE.Stats and E:GetSetting("learnDanger") ~= false then
        for _, s in ipairs(DE:Stats().spots or {}) do
            if s.m == mid then spots[#spots + 1] = { kind = s.death and "death" or "close", x = s.x, y = s.y, by = s.by, at = s.at, b = s.b } end
        end
    end
    local SH = E.SurvivalHistory
    -- Your own history, when danger evidence isn't learning (else it's already counted there).
    if SH and SH:On() and (not DE or E:GetSetting("learnDanger") == false) then
        for _, ev in ipairs(SH:Spots(mid)) do
            spots[#spots + 1] = { kind = ev.k, x = ev.x, y = ev.y, by = ev.by, level = ev.bl, elite = ev.be, at = ev.at, b = ev.b }
        end
    end
    local out = HM.Merge(spots)
    local enemies = DE and DE.Stats and DE:Stats().enemies or {}
    for _, h in ipairs(out) do
        local en = h.by and enemies[h.by]
        if en then h.level, h.elite = h.level or en.level, h.elite or en.elite end
    end
    local HT = E.HardcoreTravel
    if HT and HT.Data then
        for name, h in pairs(HT:Data().hazards or {}) do
            if type(h) == "table" and h.cont and h.x and h.y then
                local x, y = MapPosFromWorld(h.cont, h.x, h.y, mid)
                if x then out[#out + 1] = { kind = "marked", x = x, y = y, name = tostring(name), radius = h.radius } end
            end
        end
    end
    local PW = E.PatrolWarning
    local data = PW and PW.Data and PW:Data()
    if data then
        local faction = UnitFactionGroup and P(UnitFactionGroup("player")) or nil
        local ids = {}
        for id in pairs(data) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local p = data[id]
            if PW.Hostile(p.friendly, faction) then
                local pts = {}
                for _, xy in ipairs(PW.PathOn(p.path, mid)) do pts[#pts + 1] = { x = xy[1], y = xy[2] } end
                for _, pt in ipairs(HM.Sample(pts, HM.PATROL_POINTS)) do
                    out[#out + 1] = { kind = "patrol", x = pt.x, y = pt.y, name = p.name, level = p.maxLevel, rank = p.rank }
                end
            end
        end
    end
    E.BoundedSet(cache, mid, { at = Now(), list = out }, 128)
    return out
end

-- Hazards near you on your map, nearest first, with yards and direction.
function HM:Near(maxYards)
    local R = E.ReferenceWorld
    local mid, px, py
    if R and R.PlayerPoint then mid, px, py = R:PlayerPoint() end
    if not mid then return {}, nil end
    local T = E.Travel
    local me = T and T.ToWorld and T.ToWorld(mid, px, py)
    local list = {}
    for _, h in ipairs(self:OnMap(mid)) do
        local c = {}
        for k, v in pairs(h) do c[k] = v end
        local w = me and T.ToWorld(mid, h.x / 100, h.y / 100)
        c.yards = w and w.cont == me.cont and math.sqrt((w.x - me.x) ^ 2 + (w.y - me.y) ^ 2) or nil
        list[#list + 1] = c
    end
    HM.ByDistance(list, px * 100, py * 100)
    local out, patrols = {}, {}
    for _, h in ipairs(list) do
        -- One row per patrol: its nearest point.
        local dup = h.kind == "patrol" and patrols[h.name]
        if not dup and (not maxYards or not h.yards or h.yards <= maxYards) then
            if h.kind == "patrol" then patrols[h.name] = true end
            out[#out + 1] = h
        end
    end
    return out, { map = mid, x = px * 100, y = py * 100 }
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local RANK = { [1] = L["elite"], [2] = L["rare elite"], [3] = L["boss"] }

local function Who(h)
    local DE = E.DangerEvidence
    if h.by and DE and DE.Describe then return DE.Describe(h.by, h.level, h.elite) end
    return h.by
end

-- The words for one hazard, with how old the observation is (9.0, 9212)
-- for deaths and close calls. Pure apart from L.
function HM.Text(h)
    local text = HM.BaseText(h)
    local DE = E.DangerEvidence
    if (h.kind == "death" or h.kind == "close") and DE and DE.AgeText then
        text = text .. " (" .. DE.AgeText(h.at, h.b) .. ")"
    end
    return text
end

function HM.BaseText(h)
    if h.kind == "death" then
        local who = Who(h)
        if who then return (L["%s killed one of your characters here"]):format(who) end
        return L["One of your characters died here"]
    elseif h.kind == "close" then
        local who = Who(h)
        if who then return (L["%s nearly killed you here"]):format(who) end
        return L["You nearly died here"]
    elseif h.kind == "marked" then
        return (L["A hazard you marked: %s"]):format(tostring(h.name))
    elseif h.kind == "patrol" then
        return (L["%s patrols here (%s, level %d)"]):format(tostring(h.name), RANK[h.rank] or L["elite"], tonumber(h.level) or 0)
    end
    return "?"
end

local function Round(y) return math.max(10, math.floor(y / 10 + 0.5) * 10) end

-- "Hogger nearly killed you here: about 120 yards north-east". Pure apart from L.
function HM.Row(h, here)
    local text = HM.Text(h)
    local SW = E.SafeWay
    local dir = here and SW and SW.Compass and SW.Compass(h.x - here.x, h.y - here.y)
    if h.yards and dir then return (L["%s: about %d yards %s"]):format(text, Round(h.yards), dir) end
    if h.yards then return (L["%s: about %d yards away"]):format(text, Round(h.yards)) end
    return text
end

---------------------------------------------------------------------------
-- World map pins (beside the step pins MapPins.lua draws)
---------------------------------------------------------------------------
local COLORS = {
    death = { 0.85, 0.15, 0.15, "X" }, close = { 0.95, 0.55, 0.1, "!" },
    marked = { 0.9, 0.8, 0.2, "H" }, patrol = { 0.6, 0.3, 0.85, "P" },
}
local pins = {}

local function Pin(i, parent)
    local pin = pins[i]
    if pin then pin:SetParent(parent) return pin end
    pin = CreateFrame("Button", nil, parent)
    pin:SetSize(13, 13)
    pin.bg = pin:CreateTexture(nil, "BACKGROUND")
    pin.bg:SetAllPoints()
    pin.txt = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pin.txt:SetPoint("CENTER")
    pin:SetScript("OnEnter", function(self)
        if not self.hazard then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Danger"], 1, 0.4, 0.4, 1, true)
        GameTooltip:AddLine(HM.Text(self.hazard), 1, 0.85, 0.6, true)
        local h = self.hazard
        if (h.deaths or 0) + (h.close or 0) > 1 then
            GameTooltip:AddLine((L["%d deaths and %d close calls near here."]):format(h.deaths or 0, h.close or 0), 0.9, 0.9, 0.9, true)
        end
        GameTooltip:AddLine(L["From your own deaths, your marks and the patrol data. No pin doesn't mean safe."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pins[i] = pin
    return pin
end

function HM:RefreshPins()
    for _, p in ipairs(pins) do p:Hide() end
    if not On() or not (WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()) then return end
    local parent = _G.AetherGuideWorldMapOverlay
    if not parent then return end
    local mid = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not mid then return end
    local w, h = parent:GetWidth(), parent:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local list = {}
    for _, z in ipairs(self:OnMap(mid)) do list[#list + 1] = z end
    local R = E.ReferenceWorld
    local pm, px, py
    if R and R.PlayerPoint then pm, px, py = R:PlayerPoint() end
    -- Near you first when you're on this map; the rest of the map after.
    if pm == mid then HM.ByDistance(list, px * 100, py * 100) end
    for i = 1, math.min(#list, HM.MAX_PINS) do
        local z = list[i]
        local pin = Pin(i, parent)
        local c = COLORS[z.kind] or COLORS.close
        pin.bg:SetColorTexture(c[1], c[2], c[3], 0.9)
        pin.txt:SetText(c[4])
        pin.hazard = z
        pin:ClearAllPoints()
        local ms = AetherGuide.MapMarkScale and AetherGuide.MapMarkScale() or 1
        pin:SetScale(ms)
        pin:SetPoint("CENTER", parent, "TOPLEFT", z.x * w / 100 / ms, -z.y * h / 100 / ms)
        pin:Show()
    end
end

local refresh = E.RefreshWorldMapPins
if refresh then
    function E:RefreshWorldMapPins(...)
        refresh(self, ...)
        local ok, err = pcall(HM.RefreshPins, HM)
        if not ok then self:ReportError("hazard pins", err) end
    end
end

---------------------------------------------------------------------------
-- /ag hazards
---------------------------------------------------------------------------
E:RegisterSlash("hazards", function()
    local list, here = HM:Near(HM.NEAR_YARDS)
    if not here then return E:Print(L["Your spot can't be read here."]) end
    if #list == 0 then
        return E:Print(L["No known dangerous places near you. The data isn't complete: no warning doesn't mean it's safe."])
    end
    E:Print(L["Dangerous places near you, nearest first:"])
    for i = 1, math.min(HM.SHOW, #list) do AetherGuide.Out(("  %d. %s"):format(i, HM.Row(list[i], here))) end
    if not On() then
        AetherGuide.Out("  " .. L["Turn on \"Dangerous places on the world map\" to see them as pins."])
    else
        AetherGuide.Out("  " .. L["The world map shows them as pins."])
    end
end, L["dangerous places near you: deaths, close calls, your marks and elite patrols"])

E:RegisterCallback("SURVIVAL_INCIDENT", function() HM:Changed() end)
E:RegisterCallback("SETTING_CHANGED", function(key)
    if key == "learnDanger" or key == "keepSurvivalHistory" or key == "hazardMap" then HM:Changed() end
end)
