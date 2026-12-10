-- 5.0 #110 (FantasyGlassLook.lua): matching Fantasy Glass UI's look.
-- Run from the repo root: lua5.1 tests/fantasy_glass_look_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("FantasyGlassLook.lua"))("AetherGuide", {})
local Look = Engine.FantasyGlassLook
print("AetherGuide Fantasy Glass UI look")

local function near(a, b, what) assert(math.abs(a - b) < 1e-6, ("%s: expected %s, got %s"):format(what, b, a)) end

test("colours are kept within 0 to 1, and junk isn't a colour", function()
    local c = Look.Color(1.5, -0.2, 0.5)
    eq(c[1], 1, "red"); eq(c[2], 0, "green"); eq(c[3], 0.5, "blue")
    eq(Look.Color({ 0.1, 0.2 }), nil, "two numbers")
    eq(Look.Color("red"), nil, "a word")
    eq(Look.Color(0 / 0, 0, 0), nil, "not a number")
    eq(Look.Hex({ 1, 0.5, 0 }), "ff8000", "hex")
end)

test("opacity takes percentages and stays in the slider's range", function()
    near(Look.Opacity(78), 0.78, "percent")
    near(Look.Opacity(0.5), 0.5, "fraction")
    near(Look.Opacity(100), 0.95, "top of slider")
    near(Look.Opacity(0.05), 0.20, "bottom of slider")
    eq(Look.Opacity("x"), nil, "not a number")
end)

test("only font files are fonts", function()
    eq(Look.Font("Interface\\AddOns\\FantasyGlassUI\\Media\\Body.ttf"), "Interface\\AddOns\\FantasyGlassUI\\Media\\Body.ttf", "ttf")
    eq(Look.Font("Fonts\\X.OTF"), "Fonts\\X.OTF", "otf")
    eq(Look.Font(""), nil, "empty"); eq(Look.Font(12), nil, "number"); eq(Look.Font("Fonts\\x.blp"), nil, "texture")
end)

test("Fantasy Glass UI's look maps onto AetherGuide's", function()
    local look = Look.Map({ border = { 0.9, 0.4, 0.1 }, accent = { 0, 1, 0 }, bg = { 0.05, 0.06, 0.07 },
        style = "glass", title = "Fonts\\MORPHEUS.TTF", body = "Fonts\\FRIZQT__.TTF" })
    near(look.edge[1], 0.9, "edge from border"); near(look.edge[4], 0.70, "glass edge alpha")
    near(look.bg[3], 0.07, "glass tint"); near(look.alpha, 0.78, "glass opacity")
    eq(look.style, "GLASS", "style"); eq(look.title, "Fonts\\MORPHEUS.TTF", "title font")
    eq(look.matched, true, "matched")
    local solid = Look.Map({ accent = { 0, 1, 0 }, style = "FANTASY", opacity = 60 })
    near(solid.edge[2], 1, "edge from accent when there's no border"); near(solid.edge[4], 1, "solid edge")
    near(solid.alpha, 0.60, "its own opacity wins")
end)

test("missing or broken values fall back to Gold trim", function()
    local look = Look.Map(nil)
    eq(look.matched, false, "nothing to match")
    near(look.edge[1], 0.66, "gold edge"); near(look.bg[1], 0.04, "gold glass"); near(look.alpha, 0.88, "gold opacity")
    eq(look.title, nil, "no title font")
    local odd = Look.Map({ style = "NEON", border = "blue", opacity = "lots" })
    eq(odd.style, nil, "unknown style"); near(odd.alpha, 0.88, "default opacity")
end)

test("same colour, near enough", function()
    eq(Look.SameColor({ 0.5, 0.5, 0.5, 1 }, { 0.5005, 0.5, 0.5 }), true, "close")
    eq(Look.SameColor({ 0.5, 0.5, 0.5 }, { 0.6, 0.5, 0.5 }), false, "different")
    eq(Look.SameColor(nil, { 0, 0, 0 }), false, "missing")
end)

test("without Fantasy Glass UI nothing is read and nothing errors", function()
    _G.FantasyGlassUI_API = nil
    eq(Look.Installed(), false, "not installed")
    eq(Look.Read(), nil, "nothing read")
    eq(Look:Apply(true), false, "nothing applied")
    eq(Look:TitleFont(), nil, "game's title font")
end)

test("an API that errors is read safely", function()
    _G.FantasyGlassUI_API = { version = 1, GetColor = function() error("boom") end,
        GetStyle = function() error("boom") end, GetFonts = "not a function" }
    local read = Look.Read()
    eq(read.border, nil, "no colour"); eq(read.style, nil, "no style")
    eq(Look:Apply(true), false, "nothing to match")
end)

test("when it's there, its look goes on the frames and follows changes", function()
    local colours = { border = { 0.9, 0.4, 0.1 }, bg = { 0.1, 0.1, 0.2 } }
    _G.FantasyGlassUI_API = { version = 1,
        GetColor = function(role) local c = colours[role]; if c then return c[1], c[2], c[3] end end,
        GetStyle = function() return "GLASS", "AZURE" end,
        GetFonts = function() return "Fonts\\FRIZQT__.TTF", "Fonts\\MORPHEUS.TTF" end }
    local synced
    local saved = Engine.SyncExternalGlassTheme
    Engine.SyncExternalGlassTheme = function(_, opts) synced = opts end
    AetherGuideDB.matchFantasyGlass = nil
    eq(Look.Installed(), true, "installed")
    eq(Look:Apply(true), true, "applied")
    near(synced.borderColor[1], 0.9, "edge"); near(synced.bgAlpha, 0.78, "opacity")
    near(AetherGuideDB.glass.bgColor[3], 0.2, "glass tint"); eq(AetherGuideDB.glass.themeKey, "fgui", "marked")
    eq(Look:TitleFont(), "Fonts\\MORPHEUS.TTF", "title font"); eq(Look:BodyFont(), "Fonts\\FRIZQT__.TTF", "body font")
    synced = nil
    AetherGuideDB.glass.borderColor = { 0.9, 0.4, 0.1, 0.70 }
    eq(Look:Apply(), false, "nothing changed: left alone")
    AetherGuideDB.glass.bgAlpha = 0.5 -- the slider
    colours.border = { 0.2, 0.8, 0.3 }
    eq(Look:Apply(), true, "its theme changed")
    near(synced.borderColor[2], 0.8, "new edge")
    synced = nil
    AetherGuideDB.glass.borderColor = { 1, 1, 1, 1 } -- something else recoloured the glass
    eq(Look:Apply(), true, "put back"); eq(synced.bgAlpha, nil, "the slider's opacity is kept")
    AetherGuideDB.matchFantasyGlass = false
    eq(Look:Apply(true), false, "switched off"); eq(Look:TitleFont(), nil, "own fonts when off")
    AetherGuideDB.matchFantasyGlass = nil
    Engine.SyncExternalGlassTheme = saved
end)

test("a look saved with Fantasy Glass UI goes back to Gold trim without it", function()
    _G.FantasyGlassUI_API = nil
    local applied
    local savedThemes = Engine.GlassThemes
    Engine.GlassThemes = { list = { { key = "goldtrim" } }, Apply = function(_, t) applied = t.key end }
    AetherGuideDB.glass = { themeKey = "fgui" }
    eq(Look:Standalone(), true, "reset"); eq(applied, "goldtrim", "Gold trim")
    AetherGuideDB.glass = { themeKey = "ember" }
    eq(Look:Standalone(), false, "an own theme is kept")
    Engine.GlassThemes = savedThemes
end)

H.done()
