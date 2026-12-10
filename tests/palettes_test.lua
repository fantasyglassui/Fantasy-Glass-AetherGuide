-- Colour-blind palettes (Palettes.lua). Run from the repo root: lua5.1 tests/palettes_test.lua
local H = dofile("tests/harness.lua")({ "Accessibility.lua", "Palettes.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local PAL, P = Engine.Palettes, Engine.Palette
print("Colour-blind palette tests")

local arrow = { SetVertexColor = function(self, r, g, b) self.color = { r, g, b } end }
local ring = { SetVertexColor = function(self, r, g, b) self.color = { r, g, b } end }
Engine.ArrowWindow = { arrow = arrow, ring = ring }
local function Hex(c) return ("%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5)) end

test("standard at first, three others to pick", function()
    eq(PAL:Current(), "", "standard")
    eq(#PAL.CHOICES, 4, "standard and three palettes")
    eq(P.actions.ACCEPT, "66ff99", "standard accept green")
    eq(P.success, "66ff99", "standard success")
end)

test("red-green safe: no green left, references follow", function()
    local keptRGB = P.actionRGB.ACCEPT -- MapPins.lua keeps this table
    local keptActions = P.actions      -- StepPreview.lua keeps this one
    Engine:SetSetting("accessPalette", "redgreen")
    eq(P.actions.ACCEPT, "56b4e9", "accept is blue"); eq(keptActions.TURNIN, "e69f00", "same table")
    eq(Hex(keptRGB), "56b4e9", "pin tint changed in place")
    eq(P.success, "56b4e9", "good text blue"); eq(P.danger, "e69f00", "danger orange")
    eq(Engine:ColorText("ACCEPT", "x"), "|cff56b4e9x|r", "step text")
    eq(Engine:ThemeText("|cff66ff99ok|r"), "|cff56b4e9ok|r", "old green text follows")
    eq(Hex(arrow.color), "56b4e9", "arrow")
    eq(Hex(P.rgb.arrived), "f0e442", "arrived ring")
    eq(Hex(P.rgb.progressLit), "56b4e9", "progress ring marks")
end)

test("each palette's colours are all different from the standard greens and reds", function()
    for name, set in pairs(PAL.SETS) do
        for _, k in ipairs({ "success", "danger" }) do
            assert(set[k] ~= "66ff99" and set[k] ~= "ff7a7a", name .. " " .. k)
        end
        for action in pairs(PAL.standard.actions) do assert(set.actions[action], name .. " has " .. action) end
    end
end)

test("back to standard puts every colour back", function()
    Engine:SetSetting("accessPalette", "mono")
    eq(P.actions.COMPLETE, "d9d9d9", "mono")
    Engine:SetSetting("accessPalette", "")
    eq(P.actions.ACCEPT, "66ff99", "accept"); eq(P.success, "66ff99", "success"); eq(P.danger, "ff7a7a", "danger")
    eq(Hex(P.actionRGB.ACCEPT), "66ff99", "rgb")
    eq(Hex(P.rgb.arrived), "4dd973", "arrived ring")
    eq(Hex(P.rgb.progressLit), "66ff99", "progress ring marks")
    eq(Hex(arrow.color), Engine:EdgeHex(), "arrow back to the theme's edge")
end)

test("high contrast keeps its own arrow", function()
    arrow.color = nil
    Engine:SetSetting("accessHighContrast", true)
    Engine:SetSetting("accessPalette", "blueyellow")
    eq(arrow.color, nil, "not repainted")
    Engine:SetSetting("accessHighContrast", false)
    Engine:SetSetting("accessPalette", "")
end)

test("an unknown saved value counts as standard", function()
    AetherGuideDB.accessPalette = "purple"
    eq(PAL:Current(), "", "standard")
    AetherGuideDB.accessPalette = ""
end)

H.done()
