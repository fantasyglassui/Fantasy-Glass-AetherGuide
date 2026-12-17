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

-- The Modern Glass tracker (Feature 7): its edges to the screen's edges,
-- and its middle or its edges to the screen's centre lines, each within
-- Snap.LINE_DISTANCE. Pure: left, top (top-left origin, y down), width,
-- height, screen width and height. Returns left, top and what it lined up
-- with ({ x = "left"|"right"|"centre"|nil, y = "top"|"bottom"|"centre"|nil }).
Snap.LINE_DISTANCE = 12
local function Axis(pos, size, screen, d)
    local mid = screen / 2
    local best, bestGap, what
    local function Try(at, kind)
        local gap = math.abs(at - pos)
        if gap <= d and (not bestGap or gap < bestGap) then best, bestGap, what = at, gap, kind end
    end
    Try(0, "start")
    Try(screen - size, "end")
    Try(mid - size / 2, "centre")
    Try(mid, "centre")         -- its near edge on the centre line
    Try(mid - size, "centre")  -- its far edge on the centre line
    return best or pos, what
end
function Snap.PlaceLines(left, top, w, h, sw, sh, d)
    d = d or Snap.LINE_DISTANCE
    local x, xs = Axis(left, w, sw, d)
    local y, ys = Axis(top, h, sh, d)
    local names = { start = { x = "left", y = "top" }, ["end"] = { x = "right", y = "bottom" }, centre = { x = "centre", y = "centre" } }
    return x, y, { x = xs and names[xs].x or nil, y = ys and names[ys].y or nil }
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
