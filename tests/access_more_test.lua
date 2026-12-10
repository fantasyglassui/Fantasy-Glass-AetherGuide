-- 5.0 #109 (Accessibility.lua, ArrowHints.lua, Keybinds.lua): text size,
-- words beside colours, high contrast helpers and the two new keys.
-- Run from the repo root: lua5.1 tests/access_more_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Panels.lua", "Accessibility.lua", "Keybinds.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local A = Engine.Access
print("AetherGuide easier to see, more")

test("text scale stays between 90% and 150%, and the old switch still means 125%", function()
    eq(A.ScaleFor(1, false), 1, "normal")
    eq(A.ScaleFor(1, true), 1.25, "old larger text")
    eq(A.ScaleFor(1.4, true), 1.4, "the size setting wins")
    eq(A.ScaleFor(3, false), 1.5, "at most 150%")
    eq(A.ScaleFor(0.5, false), 0.9, "at least 90%")
    eq(A.ScaleFor(nil, false), 1, "unset")
    eq(A.ScaledSize(12, 1.5), 18, "12 at 150%")
    eq(A.ScaledSize(10, 0.9), 9, "10 at 90%")
end)

test("the text size setting scales text and goes back", function()
    local fs = { font = { "Fonts\\FRIZQT__.TTF", 12, "" } }
    function fs:GetFont() return self.font[1], self.font[2], self.font[3] end
    function fs:SetFont(p, s, f) self.font = { p, s, f } end
    Engine:SetSetting("accessTextScale", 1.5)
    A:StyleText(fs)
    eq(fs.font[2], 18, "150%")
    A:SetBaseSize(fs, 10)
    eq(fs.font[2], 15, "a size set later scales from itself")
    Engine:SetSetting("accessTextScale", 1)
    A:StyleText(fs)
    eq(fs.font[2], 10, "back to its own size")
end)

test("words beside colours", function()
    eq(A.WithMark("3 slots", "warn", true), "! 3 slots", "warning")
    eq(A.WithMark("Boar: 5/5", "done", true), "Boar: 5/5 (done)", "finished")
    eq(A.WithMark("1 floor up", "danger", true), "Danger: 1 floor up", "danger with a floor")
    eq(A.WithMark("", "danger", true), "Danger", "danger alone")
    eq(A.WithMark("3 slots", "warn", false), "3 slots", "off")
    eq(A.WithMark("x", "nothing", true), "x", "unknown kind")
    eq(Engine:GetSetting("accessMarks"), true, "on by default")
    eq(A:Mark("a", "warn"), "! a", "used through the setting")
    Engine:SetSetting("accessMarks", false)
    eq(A:Mark("a", "warn"), "a", "off")
    Engine:SetSetting("accessShapes", true)
    eq(A:Mark("a", "warn"), "! a", "colour-blind friendly turns them on too")
    Engine:SetSetting("accessShapes", false)
    Engine:SetSetting("accessMarks", true)
end)

test("heat map marks by how busy a square is", function()
    eq(A.HeatMark(10, 10), "+++", "busiest")
    eq(A.HeatMark(5, 10), "++", "half")
    eq(A.HeatMark(1, 10), "+", "quiet")
    eq(A.HeatMark(0, 10), "", "none")
end)

test("high contrast lifts dim colours and keeps bright ones", function()
    local muted = A.ContrastRGB({ 0.56, 0.53, 0.47 })
    assert(A.Luma(muted) >= A.MIN_LUMA - 1e-9, "lifted enough")
    assert(muted[1] >= 0.56 and muted[2] >= 0.53, "only lighter")
    local white = A.ContrastRGB({ 1, 1, 1 })
    eq(white[1], 1, "white stays")
end)

test("the arrow's line says Danger with the tint", function()
    local src = assert(io.open("ArrowHints.lua")):read("*a")
    assert(src:find("AH.TopLine(self:FloorText(), danger", 1, true), "the arrow uses TopLine")
    -- TopLine itself, loaded on its own against the engine.
    Engine.RegisterNavigationTask = Engine.RegisterNavigationTask or function() end
    assert(loadfile("ArrowHints.lua"))("AetherGuide", {})
    local AH = Engine.ArrowHints
    eq(AH.TopLine(nil, true, true), "Danger", "danger alone")
    eq(AH.TopLine("Go inside", true, true), "Danger: Go inside", "with a floor hint")
    eq(AH.TopLine("Go inside", true, false), "Go inside", "words off")
    eq(AH.TopLine(nil, false, true), nil, "nothing to say")
end)

test("keys for /ag now and /ag alt run the slash words", function()
    local ran = {}
    Engine:RegisterSlash("now", function(rest) ran.now = rest end)
    Engine:RegisterSlash("alt", function(rest) ran.alt = rest end)
    AetherGuide_Binding("now")
    AetherGuide_Binding("alt")
    eq(ran.now, "", "now")
    eq(ran.alt, "", "alt")
    eq(type(BINDING_NAME_AETHERGUIDE_NOW), "string", "named")
    eq(type(BINDING_NAME_AETHERGUIDE_ALT), "string", "named")
    local xml = assert(io.open("Bindings.xml")):read("*a")
    assert(xml:find('AetherGuide_Binding("now")', 1, true) and xml:find('AetherGuide_Binding("alt")', 1, true), "in Bindings.xml")
end)

test("high contrast reaches the arrow window, and its theme comes back", function()
    local function Tex() local t = {}; function t:SetVertexColor(...) self.color = { ... } end; return t end
    local pill = {}
    function pill:SetBackdropColor(...) self.bg = { ... } end
    function pill:SetBackdropBorderColor(...) self.border = { ... } end
    local themed = 0
    Engine.ArrowWindow = { frame = {}, ring = Tex(), arrow = Tex(), pill = pill,
        ApplyTheme = function(aw) themed = themed + 1; aw.ring.color = { 0.6, 0.5, 0.2, 1 } end }
    Engine:SetSetting("accessHighContrast", true)
    local AW = Engine.ArrowWindow
    eq(AW.ring.color[1], 1, "white ring")
    eq(AW.arrow.color[3], 0.1, "yellow arrow")
    eq(pill.bg[4], 0.92, "solid pill")
    AW:ApplyTheme()
    eq(AW.ring.color[1], 1, "a theme change keeps high contrast")
    Engine:SetSetting("accessHighContrast", false)
    eq(AW.ring.color[1], 0.6, "theme back")
    Engine.ArrowWindow = nil
end)

H.done()
