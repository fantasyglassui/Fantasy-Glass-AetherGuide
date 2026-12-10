-- Choosing between Fantasy Glass UI's colors and AetherGuide's own look.
-- Run from the repo root: lua5.1 tests/fgui_look_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
_G.FantasyGlassUI_API = { version = 1, GetColor = function() return 0.9, 0.4, 0.1 end }
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UIWidgets.lua", "UI.lua", "GlassThemes.lua", "FantasyGlass.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide Fantasy Glass UI look")

local function edge() return AetherGuideDB.glass.borderColor end

test("by default the tracker takes Fantasy Glass UI's color", function()
    Engine.MatchFantasyGlassTheme()
    assert(math.abs(edge()[1] - 0.9) < 1e-6, "FGUI orange")
end)

test("turning the setting off brings back Gold trim", function()
    Engine:SetSetting("matchFantasyGlass", false)
    local gold = Engine.GlassThemes.list[1]
    assert(gold.key == "goldtrim", "first theme is Gold trim")
    assert(math.abs(edge()[1] - gold.edge[1]) < 1e-6 and math.abs(edge()[2] - gold.edge[2]) < 1e-6, "gold edge")
    Engine.MatchFantasyGlassTheme()
    assert(math.abs(edge()[1] - gold.edge[1]) < 1e-6, "a theme change in FGUI doesn't take it back")
end)

test("an old blue theme from before 3.5 doesn't come back: it's Gold trim", function()
    local aether = Engine.GlassThemes.list[2]
    Engine:SetSetting("matchFantasyGlass", true)
    Engine.GlassThemes:Apply(aether)
    Engine:SetSetting("matchFantasyGlass", false)
    local gold = Engine.GlassThemes.list[1]
    assert(math.abs(edge()[1] - gold.edge[1]) < 1e-6, "gold edge")
end)

test("the setting shows in Tracker and display", function()
    Engine:ShowSettingsSection("display")
    local _, labels = Engine:GetShownSettings()
    local found = false
    for _, l in ipairs(labels) do if l:find("Fantasy Glass UI", 1, true) then found = true end end
    assert(found, "listed")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
