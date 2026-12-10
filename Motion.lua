-- AetherGuide/Motion.lua
-- Reduced motion (roadmap 4.5 #83): one switch for players who find moving
-- things on screen tiring or upsetting.
--   * The arrow holds still until the way to go changes by more than a few
--     degrees, instead of turning a little with every step you take.
--   * Pulses, glows and other animations stay off. Every AetherGuide part
--     that animates asks Engine.Motion first:
--       if Engine.Motion:Play(group) then ... end   -- plays unless reduced
--       if Engine.Motion:Reduced() then (show the end state) end
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local Motion = {}
Engine.Motion = Motion
Motion.HOLD = math.rad(12) -- how far the way must turn before the arrow follows

function Motion:Reduced() return Engine:GetSetting("reduceMotion") == true end

-- Play an animation group unless motion is reduced. True when it played.
function Motion:Play(group)
    if not group then return false end
    if self:Reduced() then
        if group.Stop then pcall(group.Stop, group) end
        return false
    end
    if group.Play then group:Play() end
    return true
end

-- Should the arrow stay where it is? (UI.lua asks each time it turns.)
function Motion:HoldArrow(shown, angle)
    if not (shown and angle) or not self:Reduced() then return false end
    local d = (angle - shown + math.pi) % (2 * math.pi) - math.pi
    return math.abs(d) < self.HOLD
end

Engine:RegisterSetting({
    key = "reduceMotion", section = "display", default = false,
    label = "Reduced motion",
    tooltip = "Turns off pulses and animations, and the arrow only turns when the way changes clearly instead of following every small move.",
    onChange = function() Engine:FireEvent("MOTION_CHANGED", Motion:Reduced()) end,
})
