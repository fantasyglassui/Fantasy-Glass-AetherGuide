-- AetherGuide/Snap.lua
-- Tracker snapping (roadmap, 4.0): let go of the tracker near a screen edge
-- and it lines up with that edge. Setting: "Snap the tracker to screen edges".
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Snap = {}
Engine.Snap = Snap

Snap.DISTANCE = 16 -- pixels

Engine:RegisterSetting({
    key = "snapTracker", section = "display", default = true,
    label = "Snap the tracker to screen edges",
    tooltip = "When you let go of the tracker near an edge of the screen, it lines up with that edge.",
})

-- Where a box should go. Pure: left, top (top-left origin, y down), width,
-- height, screen width and height. Returns left, top.
function Snap.Place(left, top, w, h, sw, sh)
    local d = Snap.DISTANCE
    if math.abs(left) <= d then left = 0
    elseif math.abs(sw - (left + w)) <= d then left = sw - w end
    if math.abs(top) <= d then top = 0
    elseif math.abs(sh - (top + h)) <= d then top = sh - h end
    return left, top
end

function Engine.SnapFrame(f)
    if Engine:GetSetting("snapTracker") == false then return end
    if not (f.GetLeft and f.GetTop and UIParent and UIParent.GetWidth) then return end
    local scale = f.GetEffectiveScale and f:GetEffectiveScale() / (UIParent:GetEffectiveScale() or 1) or 1
    local l, t = f:GetLeft(), f:GetTop()
    local w, h = f:GetWidth(), f:GetHeight()
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    if not (l and t and w and h and sw and sh) then return end
    l, t, w, h = l * scale, t * scale, w * scale, h * scale
    local left, top = Snap.Place(l, sh - t, w, h, sw, sh)
    if left == l and top == sh - t then return end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left / scale, -top / scale)
end
