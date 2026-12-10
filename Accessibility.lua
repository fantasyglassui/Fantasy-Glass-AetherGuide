-- AetherGuide/Accessibility.lua
-- Easier to see: larger text, a high-contrast tracker, and map pins and an
-- arrow that don't rely on colour alone (each kind of step gets its own
-- symbol and pin shape, and the arrow gets a dark outline).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Access = {}
Engine.Access = Access

Access.TEXT_SCALE = 1.25

-- A symbol and a shape for each kind of step. "!" and "?" are the marks
-- players already know from quest givers.
Access.PIN_STYLES = {
    ACCEPT   = { symbol = "!", shape = "diamond", word = L["Accept"] },
    TURNIN   = { symbol = "?", shape = "circle",  word = L["Turn in"] },
    COMPLETE = { symbol = "x", shape = "square",  word = L["Do"] },
    TRAVEL   = { symbol = ">", shape = "square",  word = L["Go to"] },
    FLY      = { symbol = "F", shape = "square",  word = L["Flight path"] },
    HEARTH   = { symbol = "H", shape = "square",  word = L["Hearth"] },
    TRAIN    = { symbol = "T", shape = "square",  word = L["Train"] },
    GRIND    = { symbol = "L", shape = "square",  word = L["Level up"] },
    BUY      = { symbol = "$", shape = "square",  word = L["Buy"] },
}

-- High contrast: near-black glass, white border and text, a yellow arrow
-- (yellow on black reads well for every kind of colour blindness).
Access.HIGH_CONTRAST = {
    bg = Engine.Palette.contrast.bg,
    border = Engine.Palette.contrast.border,
    text = Engine.Palette.contrast.text,
    arrow = Engine.Palette.contrast.arrow,
}

function Access:LargeText() return Engine:GetSetting("accessLargeText") == true end
function Access:HighContrast() return Engine:GetSetting("accessHighContrast") == true end
function Access:Shapes() return Engine:GetSetting("accessShapes") == true end

-- The label a pin shows: its symbol and step number when shapes are on.
function Access:PinLabel(step, idx)
    if not self:Shapes() then return tostring(idx) end
    local style = self.PIN_STYLES[step and step.action or ""]
    return (style and style.symbol or "") .. tostring(idx)
end
function Access:PinShape(step)
    local style = self.PIN_STYLES[step and step.action or ""]
    return style and style.shape or "square"
end

-- Font size for a text: its own size, made larger when asked.
function Access:FontSize(base)
    base = tonumber(base) or 12
    if not self:LargeText() then return base end
    return math.floor(base * self.TEXT_SCALE + 0.5)
end

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
-- tracker: it's the tracker's own text, so the font choice (Fonts.lua) and
-- streamer mode apply too.
function Access:StyleText(fs, tracker)
    if not (fs and fs.GetFont and fs.SetFont) then return end
    if not fs.agBaseFont then
        local path, size, flags = fs:GetFont()
        if not path then return end
        fs.agBaseFont = { path, size, flags or "" }
    end
    local base = fs.agBaseFont
    local flags = base[3]
    if self:HighContrast() and not tostring(flags):find("OUTLINE") then
        flags = (flags ~= "" and (flags .. ",") or "") .. "OUTLINE"
    end
    local path, size = base[1], self:FontSize(base[2])
    local F = tracker and Engine.Fonts
    if F then path, size, flags = F:Path(path), F:Size(size), F:Flags(flags) end
    -- A font the game won't load: keep the text's own, never blank text.
    if (fs:SetFont(path, size, flags) == false or not fs:GetFont()) and path ~= base[1] then
        if F and F.Failed then F:Failed(path) end
        fs:SetFont(base[1], size, flags)
    end
end

local function EachTrackerText(fn)
    local p = Engine.trackerParts
    if not p then return end
    for _, k in ipairs({ "actionText", "noteText", "objectiveText", "utilityText", "selectorText", "distText" }) do
        if p[k] then fn(p[k], k) end
    end
    for _, row in ipairs(p.drawerRows or {}) do
        if row.txt then fn(row.txt, "drawer") end
    end
end

---------------------------------------------------------------------------
-- Tracker and arrow
---------------------------------------------------------------------------
local outline -- a dark copy of the arrow behind it

local function EnsureOutline()
    local p = Engine.trackerParts
    if outline or not (p and p.navBox and p.arrow) then return outline end
    outline = p.navBox:CreateTexture(nil, "ARTWORK")
    outline:SetTexture(Engine.Icons.Path("arrow"))
    outline:SetPoint("CENTER", p.arrow, "CENTER", 0, 0)
    local w, h = p.arrow:GetSize()
    outline:SetSize((w or 22) + 8, (h or 22) + 8)
    Engine:Tint(outline, "SetVertexColor", "black", 0.95)
    outline:Hide()
    if hooksecurefunc then
        hooksecurefunc(p.arrow, "SetRotation", function(_, angle)
            if outline then outline:SetRotation(angle) end
        end)
        hooksecurefunc(p.arrow, "Show", function()
            if outline and (Access:Shapes() or Access:HighContrast()) then outline:Show() end
        end)
        hooksecurefunc(p.arrow, "Hide", function() if outline then outline:Hide() end end)
    end
    return outline
end

local applying = false
-- fromTheme: the glass theme was just applied, so only add our look on top.
function Access:Apply(fromTheme)
    if applying then return end
    applying = true
    local ok, err = pcall(function()
        local p = Engine.trackerParts
        EachTrackerText(function(fs, k)
            self:StyleText(fs, true)
            if k == "noteText" or k == "drawer" or k == "objectiveText" then
                if not fs.agBaseColor and fs.GetTextColor then fs.agBaseColor = { fs:GetTextColor() } end
                local c = self:HighContrast() and self.HIGH_CONTRAST.text or fs.agBaseColor
                if c and fs.SetTextColor then fs:SetTextColor(c[1], c[2], c[3]) end
            end
        end)
        for _, fs in ipairs(Engine.Panels and Engine.Panels.texts or {}) do self:StyleText(fs) end
        for _, fs in pairs(Engine.SharedText or {}) do self:StyleText(fs) end

        if p then
            local hc = self.HIGH_CONTRAST
            if self:HighContrast() then
                for _, k in ipairs({ "frame", "navBox", "drawer" }) do
                    local f = p[k]
                    if f and f.SetBackdropColor then
                        f:SetBackdropColor(hc.bg[1], hc.bg[2], hc.bg[3], hc.bg[4])
                        f:SetBackdropBorderColor(hc.border[1], hc.border[2], hc.border[3], hc.border[4])
                    end
                end
                if p.arrow then p.arrow:SetVertexColor(hc.arrow[1], hc.arrow[2], hc.arrow[3], hc.arrow[4]) end
                self.hcShown = true
            elseif self.hcShown and not fromTheme then
                -- Put the normal glass theme back (it calls us again afterwards).
                self.hcShown = false
                applying = false
                if Engine.SyncExternalGlassTheme then Engine:SyncExternalGlassTheme({}) end
                applying = true
            end

            local o = EnsureOutline()
            if o then
                if (self:Shapes() or self:HighContrast()) and p.arrow:IsShown() then o:Show() else o:Hide() end
            end
        end
        if Engine.RefreshWorldMapPins then Engine:RefreshWorldMapPins() end
    end)
    applying = false
    if not ok then Engine:ReportError("easier to see", err) end
end

---------------------------------------------------------------------------
-- Map pins: wrap the pin refresh and restyle the pins it placed.
---------------------------------------------------------------------------
local maskPath = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local function SetCircle(pin, on)
    if on and not pin.agMask and pin.CreateMaskTexture then
        local m = pin:CreateMaskTexture()
        m:SetTexture(maskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:SetAllPoints(pin)
        pin.agMask = m
    end
    if not pin.agMask then return end
    for _, t in ipairs({ pin.ring, pin.inner }) do
        if t and t.AddMaskTexture then
            if on and not t.agMasked then t:AddMaskTexture(pin.agMask); t.agMasked = true
            elseif not on and t.agMasked then t:RemoveMaskTexture(pin.agMask); t.agMasked = false end
        end
    end
end

function Access:StylePin(pin, isActive)
    local step, idx = pin.stepData, pin.stepIdx
    if not (step and idx) then return end
    if not pin.inner then
        -- The pin's second texture is its dark middle.
        for _, r in ipairs({ pin:GetRegions() }) do
            if r ~= pin.ring and r.GetObjectType and r:GetObjectType() == "Texture" then pin.inner = r end
        end
    end
    if pin.num then
        self:StyleText(pin.num)
        pin.num:SetText(self:PinLabel(step, idx))
    end
    local shapes = self:Shapes()
    local shape = shapes and self:PinShape(step) or "square"
    if pin.ring and pin.ring.SetRotation then pin.ring:SetRotation(shape == "diamond" and math.pi / 4 or 0) end
    SetCircle(pin, shape == "circle")
    if shapes or self:LargeText() then
        local w = pin.num and pin.num.GetStringWidth and pin.num:GetStringWidth() or 0
        local h = (isActive and 22 or 18) + (self:LargeText() and 4 or 0)
        local wide = math.max(h, w + 8)
        -- Diamonds and circles stay round; square pins can widen for the label.
        pin:SetSize(wide, shape == "square" and h or wide)
    end
    if self:HighContrast() then
        if pin.inner then Engine:Tint(pin.inner, "SetColorTexture", "black", 1) end
        if isActive and pin.ring then Engine:Tint(pin.ring, "SetColorTexture", "contrastArrow", 1) end
    elseif pin.inner then
        Engine:Tint(pin.inner, "SetColorTexture", "pinInterior", 0.90)
    end
end

---------------------------------------------------------------------------
-- Settings and hooks
---------------------------------------------------------------------------
local function Changed() Access:Apply() end

Engine:RegisterSetting({ key = "accessLargeText", section = "display", label = "Larger text", default = false, onChange = Changed,
    tooltip = "Makes the text in the tracker, the step list, map pins and AetherGuide's windows bigger." })
Engine:RegisterSetting({ key = "accessHighContrast", section = "display", label = "High-contrast tracker", default = false, onChange = Changed,
    tooltip = "A solid dark background with white text and border, and a bright yellow arrow." })
Engine:RegisterSetting({ key = "accessShapes", section = "display", label = "Colour-blind friendly", default = false, onChange = Changed,
    tooltip = "Map pins show a symbol and shape for each kind of step (! accept, ? turn in, x do, F flight path...) and the arrow gets a dark outline, so nothing relies on colour alone." })

Engine:RegisterCallback("ENGINE_READY", function()
    Access:Apply()
end)
Engine:RegisterCallback("GLASS_THEME_APPLIED", function() Access:Apply(true) end)

Engine:RegisterSlash("see", function(rest)
    local word = (rest or ""):lower():match("^(%S+)")
    local keys = { text = "accessLargeText", contrast = "accessHighContrast", shapes = "accessShapes" }
    local key = keys[word or ""]
    if key then
        Engine:SetSetting(key, not Engine:GetSetting(key))
    end
    local function onoff(k) return Engine:GetSetting(k) and AetherGuide:ThemeText("|cff66ff99on|r") or AetherGuide:ThemeText("|cffff5555off|r") end
    print((AetherGuide:ThemeText("|cff66d9ffAetherGuide, easier to see:|r ") .. L["larger text %s, high contrast %s, colour-blind friendly %s."])
        :format(onoff("accessLargeText"), onoff("accessHighContrast"), onoff("accessShapes")))
    if not key then print(L["  Switch one with /ag see text, /ag see contrast or /ag see shapes."]) end
end, "larger text, high contrast, colour-blind friendly pins")
