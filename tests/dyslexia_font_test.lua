-- Dyslexia-friendly font (Fonts.lua, OpenDyslexic in Art/Fonts).
-- Run from the repo root: lua5.1 tests/dyslexia_font_test.lua
local H = dofile("tests/harness.lua")({ "Panels.lua", "Accessibility.lua", "Fonts.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Fonts = Engine.Fonts
print("Dyslexia font tests")

local loadable = true
local function FontString(size)
    local fs = { font = { "Fonts\\FRIZQT__.TTF", size or 12, "" } }
    function fs:GetFont() return self.font[1], self.font[2], self.font[3] end
    function fs:SetFont(p, s, f)
        if p == Fonts.DYSLEXIA and not loadable then return false end
        self.font = { p, s, f }
        return true
    end
    function fs:GetTextColor() return 1, 1, 1 end
    function fs:SetTextColor() end
    return fs
end
local note = FontString(12)
Engine.trackerParts = { noteText = note }

local function Exists(path)
    local fh = io.open(path, "rb")
    if fh then fh:close() return true end
    return false
end

test("the font and its licence ship together", function()
    eq(Exists("Art/Fonts/OpenDyslexic-Regular.otf"), true, "font file")
    local fh = assert(io.open("Art/Fonts/OFL.txt", "r"))
    local text = fh:read("*a"); fh:close()
    assert(text:find("SIL OPEN FONT LICENSE Version 1.1", 1, true), "OFL text")
    assert(text:find("Reserved Font Name OpenDyslexic", 1, true), "copyright line")
    eq(Fonts.DYSLEXIA, "Interface\\AddOns\\AetherGuide\\Art\\Fonts\\OpenDyslexic-Regular.otf", "game path")
end)

test("offered on clients that read Latin letters, and used on the tracker", function()
    local found
    for _, c in ipairs(Fonts.FACES) do if c.value == Fonts.DYSLEXIA then found = c end end
    assert(found, "in the choices")
    Engine:SetSetting("trackerFont", Fonts.DYSLEXIA)
    eq(note.font[1], Fonts.DYSLEXIA, "tracker uses it")
end)

test("Korean and Chinese clients keep their own font", function()
    Engine.LOCALE = "zhCN"
    eq(Fonts.ClientReadsLatin(), false, "no Latin font there")
    eq(Fonts:Path("Fonts\\ARKai_T.ttf"), "Fonts\\ARKai_T.ttf", "own font kept")
    Engine.LOCALE = "deDE"
    eq(Fonts:Path("x"), Fonts.DYSLEXIA, "German client uses it")
    Engine.LOCALE = nil
end)

test("a font the game won't load leaves the text's own font", function()
    loadable = false
    local fresh = FontString(12)
    Engine.trackerParts = { noteText = fresh }
    Engine.Access:Apply()
    eq(fresh.font[1], "Fonts\\FRIZQT__.TTF", "own font kept")
    eq(Fonts.failed[Fonts.DYSLEXIA], true, "remembered")
    eq(Fonts:Path("Fonts\\FRIZQT__.TTF"), "Fonts\\FRIZQT__.TTF", "not tried again")
    Engine:SetSetting("trackerFont", "")
end)

H.done()
