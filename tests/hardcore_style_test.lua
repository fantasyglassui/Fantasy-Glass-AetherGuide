-- 5.0 phase 9 (HardcoreStyle.lua): the style sets the safety thresholds, the
-- gear check, and close calls near a step.
-- Run from the repo root: lua5.1 tests/hardcore_style_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
Engine.Danger = { LEVELS_ABOVE = 4, ELITE_BELOW = 2 }
Engine.SafeWay = { ALERT = 0.3 }
Engine.EscapeHints = { LOW = 0.35 }
Engine.HardcoreCompanion = { LOW = 0.2, AHEAD = 30 }
assert(loadfile("HardcoreStyle.lua"))("AetherGuide", {})
local HS = Engine.HardcoreStyle
print("AetherGuide hardcore style")

test("the style sets the other features' thresholds", function()
    Engine:SetSetting("hardcoreStyle", "careful")
    eq(Engine.Danger.LEVELS_ABOVE, 3, "careful: 3 levels above counts")
    eq(Engine.SafeWay.ALERT, 0.40, "way out at 40%")
    eq(Engine.EscapeHints.LOW, 0.45, "escapes at 45%")
    Engine:SetSetting("hardcoreStyle", "bold")
    eq(Engine.Danger.LEVELS_ABOVE, 6, "bolder"); eq(Engine.HardcoreCompanion.AHEAD, 20, "looks less far")
    Engine:SetSetting("hardcoreStyle", "balanced")
    eq(Engine.Danger.LEVELS_ABOVE, 4, "back to how it shipped")
end)

test("gear check: badly worn, or well behind your level", function()
    eq(#HS.GearProblems(0.9, 30, 32), 0, "fine")
    eq(HS.GearProblems(0.1, 30, 32)[1], "worn", "worn")
    eq(HS.GearProblems(0.9, 20, 32)[1], "behind", "behind")
end)

test("a close call near the step is found, one far away isn't", function()
    local log = { { map = 1429, x = 40, y = 40, at = 0 }, { map = 1429, x = 51, y = 52, at = 0 }, { map = 1411, x = 50, y = 50 } }
    local c = HS.NearCloseCall({ zoneMapId = 1429, x = 50, y = 50 }, log)
    eq(c, log[2], "the near one")
    eq(HS.NearCloseCall({ zoneMapId = 1429, x = 80, y = 80 }, log), nil, "nothing near")
    eq(HS.NearCloseCall({ zoneMapId = 1429 }, log), nil, "a step with no spot")
end)

H.done()
