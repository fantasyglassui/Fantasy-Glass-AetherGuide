-- Safe level check: hardcore warning when a zone or its monsters are above you.
-- Run from the repo root: lua5.1 tests/safe_level_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "HardcoreSafeWay.lua", "StepDanger.lua", "SafeLevel.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SL = Engine.SafeLevel
print("AetherGuide safe level check")

test("zone first, then the step's monsters", function()
    eq(SL.Check(18, 20, 30, nil), "zone", "zone above you")
    eq(SL.Check(20, 20, 30, 22), nil, "right level")
    eq(SL.Check(20, 15, 25, 23), "monsters", "monsters three above")
    eq(SL.Check(20, nil, nil, nil), nil, "nothing known")
end)

test("only on hardcore characters", function()
    Engine.ZoneLevels = { Range = function(_, m) if m == 1429 then return 20, 30 end end, Text = function(a, b) return a .. "-" .. b end }
    H.player.level = 15
    local step = H.at("COMPLETE", { questId = 1 })
    Engine.SafeWay.IsHardcore = function() return false end
    eq(SL:Line(step), nil, "not hardcore")
    Engine.SafeWay.IsHardcore = function() return true end
    local line = SL:Line(step)
    assert(line and line:find("level 20-30 and you're 15", 1, true), tostring(line))
    Engine:SetSetting("safeLevelCheck", false)
    eq(SL:Line(step), nil, "off")
end)

H.done()
