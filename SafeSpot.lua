-- AetherGuide/SafeSpot.lua
-- Escape route (4.5): on a hardcore character, every step gets its nearest
-- safe spot: the closest inn or flight master of your faction on the step's
-- map (the reference data, AetherGuide_Services). A line under the step says
-- which and which way ("Safe spot: the inn (Innkeeper Farley), about 300
-- yards north-east"), and the world map shows it as a pin beside the step's.
-- It's where to head if the step goes wrong; when a fight is already going
-- badly, "Safe way out" (HardcoreSafeWay.lua) says where to run from where
-- you stand. Towns can still have dangers on the way: it's advice only.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SS = {}
Engine.SafeSpot = SS

SS.MAX = 2000   -- yards: a spot further than this isn't offered

Engine:RegisterSetting({
    key = "safeSpot", section = "safety", default = true,
    label = "Safe spot for each step (Hardcore)",
    tooltip = "On a hardcore character, show each step's nearest inn or flight master of your faction, under the step and as a pin on the world map.",
    onChange = function() if Engine.RefreshWorldMapPins then Engine:RefreshWorldMapPins() end end,
})

local function P(v) return Engine.Plain(v) end

local function On()
    if not Engine:GetSetting("safeSpot") then return false end
    local SW = Engine.SafeWay
    return SW and SW.IsHardcore and SW:IsHardcore() or false
end
SS.On = On

local function WorldPos(mid, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos) then return nil end
    local v = CreateVector2D and CreateVector2D(x / 100, y / 100) or { x = x / 100, y = y / 100 }
    local cont, world = C_Map.GetWorldPosFromMapPos(mid, v)
    if not world then return nil end
    return cont, P(world.x), P(world.y)
end

local cache = setmetatable({}, { __mode = "k" })
-- The safe spot for a step: { name, kind, map, x, y (map %), yards, dir } or nil.
function SS:ForStep(step)
    if type(step) ~= "table" then return nil end
    local mid = tonumber(step.zoneMapId)
    if not mid then return nil end
    if cache[step] ~= nil then return cache[step] or nil end
    local R = Engine.ReferenceWorld
    local G = Engine.Guidance
    if not (R and R.Services) or (G and G.InCombat and G.InCombat() and not R.services) then return nil end
    local c, sx, sy = Engine:GetStepWorldPos(step)
    if not sx then return nil end
    local side = UnitFactionGroup and P(UnitFactionGroup("player")) or nil
    local best
    for _, kind in ipairs({ "inn", "flight" }) do
        for _, s in ipairs(R:Services(mid, kind, side) or {}) do
            local tc, tx, ty = WorldPos(mid, s[5], s[6])
            if tx and tc == c then
                local yards = math.sqrt((tx - sx) ^ 2 + (ty - sy) ^ 2)
                if yards <= SS.MAX and (not best or yards < best.yards) then
                    best = { name = s[2], kind = kind, map = mid, x = s[5], y = s[6], yards = yards }
                end
            end
        end
    end
    if best then
        local SW = Engine.SafeWay
        local _, nx, ny = Engine:GetStepPoint(step)
        if SW and SW.Compass and nx then best.dir = SW.Compass(best.x / 100 - nx, best.y / 100 - ny) end
    end
    cache[step] = best or false
    return best
end

local function Round(y) return math.max(10, math.floor(y / 10 + 0.5) * 10) end

-- The text for a spot. Pure on its input.
function SS.Text(spot)
    local what = spot.kind == "inn" and L["the inn (%s)"] or L["the flight master (%s)"]
    local place = what:format(spot.name or "?")
    if spot.yards < 30 then return (L["Safe spot: %s, right by the step."]):format(place) end
    if spot.dir then
        return (L["Safe spot: %s, about %d yards %s."]):format(place, Round(spot.yards), spot.dir)
    end
    return (L["Safe spot: %s, about %d yards away."]):format(place, Round(spot.yards))
end

function SS:Line(step)
    if not On() or type(step) ~= "table" or step.virtual then return nil end
    local spot = self:ForStep(step)
    if not spot then return nil end
    return AetherGuide:ThemeText("|cff99ddff") .. SS.Text(spot) .. "|r"
end

Engine:RegisterNoteLine("safeSpot", function(step) return SS:Line(step) end, 9)

---------------------------------------------------------------------------
-- The world map pin (beside the step pins MapPins.lua draws)
---------------------------------------------------------------------------
local pin
local function Pin(parent)
    if pin then pin:SetParent(parent) return pin end
    pin = CreateFrame("Button", nil, parent)
    pin:SetSize(16, 16)
    local bg = pin:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.2, 0.55, 0.3, 0.95)
    local txt = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("CENTER")
    txt:SetText("S")
    pin:SetScript("OnEnter", function(self)
        if not self.spot then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Safe spot"], 1, 1, 1, 1, true)
        GameTooltip:AddLine(SS.Text(self.spot), 0.6, 0.85, 1, true)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return pin
end

function SS:RefreshPin()
    if pin then pin:Hide() end
    if not On() or not (WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()) then return end
    local parent = _G.AetherGuideWorldMapOverlay
    if not parent then return end
    local step = Engine:GetActiveStep()
    local spot = step and self:ForStep(step)
    local viewed = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not spot or spot.map ~= viewed then return end
    local w, h = parent:GetWidth(), parent:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local p = Pin(parent)
    p.spot = spot
    p:ClearAllPoints()
    local ms = AetherGuide.MapMarkScale and AetherGuide.MapMarkScale() or 1
    p:SetScale(ms)
    p:SetPoint("CENTER", parent, "TOPLEFT", spot.x * w / 100 / ms, -spot.y * h / 100 / ms)
    p:Show()
end

local refresh = Engine.RefreshWorldMapPins
if refresh then
    function Engine:RefreshWorldMapPins(...)
        refresh(self, ...)
        local ok, err = pcall(SS.RefreshPin, SS)
        if not ok then self:ReportError("safe spot pin", err) end
    end
end
