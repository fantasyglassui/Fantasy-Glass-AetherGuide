-- Shorter step text (ShortSteps.lua). Run from the repo root: lua5.1 tests/short_steps_test.lua
local H = dofile("tests/harness.lua")({ "ShortSteps.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SS = Engine.ShortSteps
print("Short step text tests")

test("first sentence of the first line", function()
    eq(SS.Short("Kill 10 boars. They roam the field.\nMore here"), "Kill 10 boars.", "sentence")
    eq(SS.Short("Talk to Marshal Dughan"), "Talk to Marshal Dughan", "no full stop")
    eq(SS.Short("\n  \nGo east. Then north."), "Go east.", "blank lines skipped")
    eq(SS.Short("|cffffd966Travel to Westfall|r. The arrow points the way."), "|cffffd966Travel to Westfall|r.", "colour kept whole")
    eq(SS.Short("|cffffd966Watch out! Elites|r here."), "|cffffd966Watch out!|r", "an open colour is closed")
    eq(SS.Short("Version 4.5 is out"), "Version 4.5 is out", "a dot inside a number isn't a sentence end")
    eq(SS.Short(""), "", "empty"); eq(SS.Short(nil), nil, "nothing")
end)

test("the tracker note is shortened only while the setting is on", function()
    local fs = { SetText = function(self, t) self.text = t end }
    Engine.trackerParts = { noteText = fs }
    local redrawn = 0
    Engine.RedrawTracker = function() redrawn = redrawn + 1 end
    eq(SS:Hook(), true, "hooked"); eq(SS:Hook(), false, "once")
    fs:SetText("One. Two.\nThree")
    eq(fs.text, "One. Two.\nThree", "off: everything")
    Engine:SetSetting("shortSteps", true)
    eq(redrawn, 1, "redrawn when switched")
    fs:SetText("One. Two.\nThree")
    eq(fs.text, "One.", "on: one line")
    Engine:SetSetting("shortSteps", false)
end)

H.done()
