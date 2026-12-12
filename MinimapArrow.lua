-- AetherGuide/MinimapArrow.lua
-- An arrow on the rim of the minimap pointing to the next step, for when the
-- tracker is tucked away. It points where the tracker's arrow points: with
-- smart travel, at the flight master or dock of the first leg; otherwise at
-- the step. When the spot is close enough to be on the minimap, a small
-- marker sits on it instead.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local Ahead = Engine.RouteAhead
if not Ahead then return end

local MinimapArrow = {}
Engine.MinimapArrow = MinimapArrow

local COLOR = Engine.Palette.rgb.navigation
local UPDATE_EVERY = 0.05

Engine:RegisterSetting({
    key = "minimapArrow", section = "map",
    label = "Arrow on the minimap",
    tooltip = "Shows the way to your next step on the edge of the minimap, so you can follow it even with the tracker tucked away.",
    default = true,
    onChange = function() MinimapArrow:Refresh() end,
})

function MinimapArrow:Enabled()
    return Engine:GetSetting("minimapArrow") ~= false
end

---------------------------------------------------------------------------
-- Where to point (no drawing; tested on its own)
---------------------------------------------------------------------------

-- The spot the arrow points at, as a world position, or nil. Same choice as
-- the tracker arrow: a smart-travel leg target on your continent first.
function MinimapArrow:Target(step, me)
    if not step then return nil end
    if Engine.GetTravelHint then
        local ok, hint = pcall(Engine.GetTravelHint, Engine, step)
        if ok and hint and hint.blocked then return nil end
        if ok and hint and hint.target and me and hint.target.cont == me.cont then
            return hint.target, "travel"
        end
    end
    if Engine:IsHardcoreProfile() and Engine.HardcoreTravel then return nil end
    local world = Ahead.StepWorld(step)
    if world then return world, "step" end
    return nil
end

-- Where to draw: { inside = true, x, y } for a marker on the minimap, or
-- { inside = false, x, y, angle } for the arrow on the rim (angle turns the
-- arrow counter-clockwise from pointing up). nil when there's nothing to show.
function MinimapArrow:Place(me, target, facing, rotates, radiusPx, radiusYards, square)
    if not me or not target or me.cont ~= target.cont then return nil end
    if not radiusPx or radiusPx <= 0 or not radiusYards or radiusYards <= 0 then return nil end
    local sx, sy = Ahead.WorldToMinimap(target, me, facing, rotates)
    local scale = radiusPx / radiusYards
    local px, py = sx * scale, sy * scale
    if Ahead.InsideMinimap(px, py, radiusPx - 4, square) then
        return { inside = true, x = px, y = py }
    end
    local angle = math.atan2(-px, py)
    local ex, ey
    if square then
        local m = math.max(math.abs(px), math.abs(py))
        ex, ey = px / m * (radiusPx + 2), py / m * (radiusPx + 2)
    else
        local len = math.sqrt(px * px + py * py)
        ex, ey = px / len * (radiusPx + 2), py / len * (radiusPx + 2)
    end
    return { inside = false, x = ex, y = ey, angle = angle }
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local holder, arrow, marker

local function Ensure()
    if holder then return holder end
    if not (Minimap and CreateFrame) then return nil end
    holder = CreateFrame("Frame", "AetherGuideMinimapArrow", Minimap)
    holder:SetAllPoints(Minimap)
    holder:SetFrameLevel((Minimap:GetFrameLevel() or 0) + 6)

    arrow = holder:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(20, 20)
    arrow:SetTexture(Engine.Icons.Path("arrow"))
    arrow:SetVertexColor(COLOR[1], COLOR[2], COLOR[3], 1)
    arrow:Hide()

    marker = holder:CreateTexture(nil, "OVERLAY")
    marker:SetSize(9, 9)
    marker:SetTexture("Interface\\Buttons\\WHITE8x8")
    Engine:Tint(marker, "SetVertexColor", "marker", 1)
    if marker.SetRotation then marker:SetRotation(math.pi / 4) end -- a small diamond
    marker:Hide()

    Engine:RegisterNavigationTask("minimapArrow",UPDATE_EVERY,function() return holder:IsVisible() end,function() MinimapArrow:Update() end)
    return holder
end

function MinimapArrow:Update()
    if not holder then return end
    local place
    local step = Engine:GetActiveStep()
    local onTaxi = UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player"))
    if step and not onTaxi then
        local me = Ahead.PlayerWorld()
        local target = self:Target(step, me)
        place = self:Place(me, target, Ahead.Facing(), Ahead.MinimapRotates(),
            (Minimap:GetWidth() or 140) / 2, Ahead.MinimapRadiusYards(), Ahead.MinimapIsSquare())
    end
    if not place then
        arrow:Hide(); marker:Hide()
    elseif place.inside then
        arrow:Hide()
        marker:ClearAllPoints()
        marker:SetPoint("CENTER", holder, "CENTER", place.x, place.y)
        marker:Show()
    else
        marker:Hide()
        arrow:ClearAllPoints()
        arrow:SetPoint("CENTER", holder, "CENTER", place.x, place.y)
        arrow:SetRotation(place.angle)
        arrow:Show()
    end
    self.lastPlace = place
end

function MinimapArrow:Refresh()
    if not Ensure() then return end
    if self:Enabled() and Engine:GetActiveStep() then
        holder:Show()
        self:Update()
    else
        holder:Hide()
    end
end

Engine:RegisterCallback("ENGINE_READY", function() MinimapArrow:Refresh() end)
Engine:RegisterCallback("STEP_CHANGED", function() MinimapArrow:Refresh() end)
Engine:RegisterCallback("GUIDE_COMPLETED", function() MinimapArrow:Refresh() end)
