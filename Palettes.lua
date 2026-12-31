-- AetherGuide/Palettes.lua
-- Colour-blind palettes (roadmap 4.5 #81): three other sets of colours for
-- the arrow and the tracker (step kinds, good, warning and danger text, the
-- progress bar, the arrow's progress ring, its arrival pulse and the
-- "you're there" ring), picked in settings (Tracker
-- and display, "Colours"):
--   * Red-green safe: blue, orange and yellow (Okabe and Ito's colours), for
--     the most common colour blindness;
--   * Blue-yellow safe: teal, pink and red, for the rarer kind;
--   * No colour: light and dark only, best with "Colour-blind friendly"
--     shapes on (Accessibility.lua).
-- The colours are changed in Engine.Palette itself, so every part that uses
-- the shared palette follows. High contrast still wins for the arrow.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local PAL = {}
Engine.Palettes = PAL
local P = Engine.Palette

PAL.SETS = {
    redgreen = {
        success = "56b4e9", warning = "f0e442", danger = "e69f00", training = "d55e00",
        actions = { ACCEPT = "56b4e9", COMPLETE = "f0e442", TURNIN = "e69f00", TRAVEL = "d0d0d0", FLY = "d0d0d0",
            HEARTH = "cc79a7", TRAIN = "d55e00", GRIND = "d55e00", BUY = "f0e442" },
        arrow = "56b4e9", navigation = "56b4e9", arrived = "f0e442",
    },
    blueyellow = {
        success = "33d6d6", warning = "ff99cc", danger = "ff4040", training = "ff7070",
        actions = { ACCEPT = "33d6d6", COMPLETE = "ff99cc", TURNIN = "ffffff", TRAVEL = "b8b8b8", FLY = "b8b8b8",
            HEARTH = "ff99cc", TRAIN = "ff7070", GRIND = "ff4040", BUY = "ffffff" },
        arrow = "33d6d6", navigation = "33d6d6", arrived = "ff99cc",
    },
    mono = {
        success = "ffffff", warning = "d9d9d9", danger = "ffffff", training = "bfbfbf",
        actions = { ACCEPT = "ffffff", COMPLETE = "d9d9d9", TURNIN = "ffffff", TRAVEL = "a6a6a6", FLY = "a6a6a6",
            HEARTH = "bfbfbf", TRAIN = "bfbfbf", GRIND = "bfbfbf", BUY = "d9d9d9" },
        arrow = "ffffff", navigation = "ffffff", arrived = "ffffff",
    },
}
PAL.CHOICES = {
    { value = "", label = "Standard" },
    { value = "redgreen", label = "Red-green safe" },
    { value = "blueyellow", label = "Blue-yellow safe" },
    { value = "mono", label = "No colour" },
}

-- The standard colours, kept to put back.
local function Copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = Copy(v) end
    return c
end
P.rgb.arrived = P.rgb.arrived or { 0.30, 0.85, 0.45 }
P.rgb.progressLit = P.rgb.progressLit or { 0.40, 1.0, 0.60 }
PAL.standard = {
    success = P.success, warning = P.warning, danger = P.danger, training = P.training,
    actions = Copy(P.actions), navigation = Copy(P.rgb.navigation), arrived = Copy(P.rgb.arrived), progressLit = Copy(P.rgb.progressLit),
}

local function SetRGB(t, hex)
    local r, g, b = Engine:HexRGB(hex)
    t[1], t[2], t[3] = r, g, b
end
local function SetRGBFrom(t, src) t[1], t[2], t[3] = src[1], src[2], src[3] end

function PAL:Current()
    local v = Engine:GetSetting("accessPalette")
    return (type(v) == "string" and self.SETS[v]) and v or ""
end

-- Put a palette's colours into Engine.Palette (tables changed in place, so
-- parts that kept a reference see the new colours). "" is the standard one.
function PAL:Use(name)
    local set = self.SETS[name or ""]
    local std = self.standard
    for _, k in ipairs({ "success", "warning", "danger", "training" }) do P[k] = set and set[k] or std[k] end
    for action, hex in pairs(std.actions) do
        local new = set and set.actions[action] or hex
        P.actions[action] = new
        if P.actionRGB[action] then SetRGB(P.actionRGB[action], new) end
    end
    if set then
        SetRGB(P.rgb.navigation, set.navigation)
        SetRGB(P.rgb.arrived, set.arrived)
        SetRGB(P.rgb.progressLit, set.navigation)
    else
        SetRGBFrom(P.rgb.progressLit, std.progressLit)
        SetRGBFrom(P.rgb.navigation, std.navigation)
        SetRGBFrom(P.rgb.arrived, std.arrived)
    end
    self.inUse = name or ""
end

-- The arrow: the palette's colour, or the theme's edge colour as usual.
function PAL:PaintArrow()
    local AW = Engine.ArrowWindow
    local arrow = AW and AW.arrow
    if not (arrow and arrow.SetVertexColor) then return end
    if Engine.Access and Engine.Access:HighContrast() then return end
    local set = self.SETS[self:Current()]
    if set then arrow:SetVertexColor(Engine:HexRGB(set.arrow))
    elseif Engine.EdgeHex then arrow:SetVertexColor(Engine:HexRGB(Engine:EdgeHex())) end
    if AW.arrived and AW.ring and AW.ring.SetVertexColor then Engine:Tint(AW.ring, "SetVertexColor", "arrived", 1) end
end

function PAL:Apply()
    self:Use(self:Current())
    local a=Engine.ArrowWindow
    if a and a.state=="blocked" and a.ApplyTheme then a:ApplyTheme() end
    self:PaintArrow()
    if Engine.RedrawTracker then pcall(Engine.RedrawTracker) end
    if Engine.RefreshObjectives then pcall(Engine.RefreshObjectives) end
    if Engine.RefreshWorldMapPins then pcall(Engine.RefreshWorldMapPins, Engine) end
end

Engine:RegisterSetting({
    key = "accessPalette", section = "display", default = "",
    label = "Colours",
    tooltip = "Colours for the arrow and the tracker that are easier to tell apart with colour blindness. Click to try the next set. No colour works best with Colour-blind friendly on.",
    choices = PAL.CHOICES,
    onChange = function() PAL:Apply() end,
})

-- Before anything draws, and again on top of each theme change.
PAL:Use(PAL:Current())
Engine:RegisterCallback("ENGINE_READY", function() PAL:Apply() end)
Engine:RegisterCallback("GLASS_THEME_APPLIED", function() PAL:PaintArrow() end)
