-- Easier to see (Accessibility.lua). Run from the repo root: lua5.1 tests/accessibility_test.lua
local H = dofile("tests/harness.lua")({ "Panels.lua", "Accessibility.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Access = Engine.Access
print("Easier to see tests")

-- Stand-in widgets.
local function FontString(size)
    local fs = { font = { "Fonts\\FRIZQT__.TTF", size or 12, "" }, color = { 0.9, 0.9, 0.9 } }
    function fs:GetFont() return self.font[1], self.font[2], self.font[3] end
    function fs:SetFont(p, s, f) self.font = { p, s, f } end
    function fs:GetTextColor() return self.color[1], self.color[2], self.color[3] end
    function fs:SetTextColor(r, g, b) self.color = { r, g, b } end
    function fs:SetText(t) self.text = t end
    function fs:GetStringWidth() return #(self.text or "") * 6 end
    return fs
end
local Texture
local function Backdrop()
    local f = {}
    function f:CreateTexture() return Texture() end
    function f:SetBackdropColor(...) self.bg = { ... } end
    function f:SetBackdropBorderColor(...) self.border = { ... } end
    return f
end
function Texture()
    local t = { shown = true, rotation = 0 }
    function t:SetTexture() end
    function t:SetPoint() end
    function t:SetSize() end
    function t:GetSize() return 22, 22 end
    function t:Show() self.shown = true end
    function t:Hide() self.shown = false end
    function t:SetVertexColor(...) self.color = { ... } end
    function t:SetColorTexture(...) self.color = { ... } end
    function t:SetRotation(a) self.rotation = a end
    function t:IsShown() return self.shown end
    function t:GetObjectType() return "Texture" end
    return t
end

local function reset()
    for _, k in ipairs({ "accessLargeText", "accessHighContrast", "accessShapes" }) do
        if Engine:GetSetting(k) then Engine:SetSetting(k, false) end
    end
end

test("three settings, all off at first", function()
    eq(Engine:GetSetting("accessLargeText"), false, "large text")
    eq(Engine:GetSetting("accessHighContrast"), false, "contrast")
    eq(Engine:GetSetting("accessShapes"), false, "shapes")
end)

test("pin labels: number, or symbol and number", function()
    eq(Access:PinLabel({ action = "ACCEPT" }, 12), "12", "plain")
    Engine:SetSetting("accessShapes", true)
    eq(Access:PinLabel({ action = "ACCEPT" }, 12), "!12", "accept")
    eq(Access:PinLabel({ action = "TURNIN" }, 3), "?3", "turn in")
    eq(Access:PinLabel({ action = "FLY" }, 7), "F7", "flight path")
    eq(Access:PinShape({ action = "TURNIN" }), "circle", "turn in is round")
    eq(Access:PinShape({ action = "ACCEPT" }), "diamond", "accept is a diamond")
    reset()
end)

test("every step kind has its own symbol", function()
    local seen = {}
    for action, style in pairs(Access.PIN_STYLES) do
        eq(seen[style.symbol], nil, "symbol for " .. action .. " is unique")
        seen[style.symbol] = true
    end
end)

test("larger text grows and goes back", function()
    local fs = FontString(12)
    Access:StyleText(fs)
    eq(fs.font[2], 12, "normal")
    Engine:SetSetting("accessLargeText", true)
    Access:StyleText(fs)
    eq(fs.font[2], 15, "larger")
    Access:StyleText(fs)
    eq(fs.font[2], 15, "doesn't keep growing")
    Engine:SetSetting("accessLargeText", false)
    Access:StyleText(fs)
    eq(fs.font[2], 12, "back")
end)

test("high contrast: dark glass, white text, yellow arrow, outlined text; off puts the theme back", function()
    local synced = 0
    Engine.SyncExternalGlassTheme = function() synced = synced + 1; Engine:FireEvent("GLASS_THEME_APPLIED") end
    local note = FontString(12)
    Engine.trackerParts = { frame = Backdrop(), navBox = Backdrop(), drawer = Backdrop(), arrow = Texture(),
        noteText = note, drawerRows = { { txt = FontString(12) } } }
    Engine:SetSetting("accessHighContrast", true)
    local p = Engine.trackerParts
    eq(p.frame.bg[4], 0.92, "solid background")
    eq(p.frame.border[1], 1, "white border")
    eq(p.arrow.color[3], 0.1, "yellow arrow")
    eq(note.color[1], 1, "white text")
    eq(note.font[3]:find("OUTLINE") ~= nil, true, "outlined")
    Engine:SetSetting("accessHighContrast", false)
    eq(synced, 1, "theme put back once")
    eq(note.color[1], 0.9, "text colour back")
    eq(note.font[3], "", "outline gone")
    Engine.trackerParts = nil
end)

test("map pins get shapes and labels, and lose them again", function()
    local pin = { ring = Texture(), inner = Texture(), num = FontString(10), stepIdx = 4, stepData = { action = "ACCEPT" } }
    function pin:SetSize(w, h) self.w, self.h = w, h end
    function pin:GetRegions() return self.ring, self.inner end
    Engine:SetSetting("accessShapes", true)
    Access:StylePin(pin, false)
    eq(pin.num.text, "!4", "label")
    eq(pin.ring.rotation, math.pi / 4, "diamond")
    eq(pin.w, pin.h, "diamond stays square")
    Engine:SetSetting("accessShapes", false)
    Access:StylePin(pin, false)
    eq(pin.num.text, "4", "number only")
    eq(pin.ring.rotation, 0, "square again")
end)

test("pin refresh is wrapped and restyles shown pins", function()
    local calls = 0
    Engine.RefreshWorldMapPins = function() calls = calls + 1 end
    Access.WrapPins()
    local pin = { ring = Texture(), inner = Texture(), num = FontString(10), stepIdx = 2, stepData = { action = "TURNIN" } }
    function pin:SetSize() end
    function pin:IsShown() return true end
    function pin:GetRegions() return self.ring, self.inner end
    AetherGuideWorldMapOverlay = { GetChildren = function() return pin end }
    Engine:SetSetting("accessShapes", true)
    eq(calls >= 1, true, "original still runs")
    eq(pin.num.text, "?2", "restyled")
    reset()
    AetherGuideWorldMapOverlay = nil
end)

test("/ag see switches a setting", function()
    Engine.slashCommands.see.fn("shapes", "see shapes")
    eq(Engine:GetSetting("accessShapes"), true, "on")
    Engine.slashCommands.see.fn("", "see")
    Engine.slashCommands.see.fn("shapes", "see shapes")
    eq(Engine:GetSetting("accessShapes"), false, "off")
end)

H.done()
