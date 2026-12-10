-- Reduced motion (Motion.lua). Run from the repo root: lua5.1 tests/motion_test.lua
local H = dofile("tests/harness.lua")({ "Motion.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Motion = Engine.Motion
print("Reduced motion tests")

local function Group()
    local g = { played = 0, stopped = 0 }
    function g:Play() self.played = self.played + 1 end
    function g:Stop() self.stopped = self.stopped + 1 end
    return g
end

test("off at first: animations play, the arrow turns freely", function()
    eq(Engine:GetSetting("reduceMotion"), false, "off")
    local g = Group()
    eq(Motion:Play(g), true, "played"); eq(g.played, 1, "once")
    eq(Motion:HoldArrow(1.0, 1.05), false, "turns")
end)

test("on: animations stay off and the arrow holds small turns", function()
    local heard
    Engine:RegisterCallback("MOTION_CHANGED", function(on) heard = on end)
    Engine:SetSetting("reduceMotion", true)
    eq(heard, true, "others told")
    local g = Group()
    eq(Motion:Play(g), false, "not played"); eq(g.played, 0, "no play"); eq(g.stopped, 1, "stopped")
    eq(Motion:HoldArrow(1.0, 1.1), true, "small turn held")
    eq(Motion:HoldArrow(1.0, 1.0 + math.rad(30)), false, "clear turn followed")
    eq(Motion:HoldArrow(0.05, 2 * math.pi - 0.05), true, "across zero is still small")
    eq(Motion:HoldArrow(nil, 1.0), false, "first heading always shown")
    eq(Motion:Play(nil), false, "nothing to play")
    Engine:SetSetting("reduceMotion", false)
end)

H.done()
