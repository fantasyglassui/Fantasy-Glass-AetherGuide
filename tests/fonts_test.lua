-- Font choices for the tracker (Fonts.lua, applied by Accessibility.lua).
-- Run from the repo root: lua5.1 tests/fonts_test.lua
local H = dofile("tests/harness.lua")({ "Panels.lua", "Accessibility.lua", "Fonts.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Fonts = Engine.Fonts
print("Font choice tests")

local function FontString(size)
    local fs = { font = { "Fonts\\FRIZQT__.TTF", size or 12, "" } }
    function fs:GetFont() return self.font[1], self.font[2], self.font[3] end
    function fs:SetFont(p, s, f) self.font = { p, s, f } end
    function fs:GetTextColor() return 1, 1, 1 end
    function fs:SetTextColor() end
    return fs
end
local note, panelText = FontString(12), FontString(12)
Engine.trackerParts = { noteText = note }
Engine.Panels = Engine.Panels or {}
Engine.Panels.texts = { panelText }

test("standard font and normal size change nothing", function()
    Engine.Access:Apply()
    eq(note.font[1], "Fonts\\FRIZQT__.TTF", "font")
    eq(note.font[2], 12, "size")
end)

test("picking a font and size changes the tracker's text", function()
    Engine:SetSetting("trackerFont", "Fonts\\ARIALN.TTF")
    Engine:SetSetting("trackerFontSize", 1.5)
    eq(note.font[1], "Fonts\\ARIALN.TTF", "font")
    eq(note.font[2], 18, "size")
    eq(panelText.font[1], "Fonts\\FRIZQT__.TTF", "other windows keep their font")
end)

test("works with larger text", function()
    Engine:SetSetting("accessLargeText", true)
    eq(note.font[2], 23, "12 * 1.25 = 15, then * 1.5")
    Engine:SetSetting("accessLargeText", false)
end)

test("an unknown saved value falls back to the standard look", function()
    Engine:SetSetting("trackerFont", "Fonts\\nope.ttf")
    Engine:SetSetting("trackerFontSize", 7)
    eq(note.font[1], "Fonts\\FRIZQT__.TTF", "font")
    eq(note.font[2], 12, "size")
end)

test("the settings cycle through every choice", function()
    local def
    for _, d in ipairs(Engine.settingDefs) do if d.key == "trackerFont" then def = d end end
    Engine:SetSetting("trackerFont", "")
    local seen = {}
    for _ = 1, #Fonts.FACES do
        seen[Engine:GetSetting("trackerFont")] = true
        Engine:SetSetting("trackerFont", Engine:NextSettingChoice(def))
    end
    for _, c in ipairs(Fonts.FACES) do eq(seen[c.value], true, c.label) end
    eq(Engine:GetSetting("trackerFont"), "", "back to the start")
end)

H.done()
