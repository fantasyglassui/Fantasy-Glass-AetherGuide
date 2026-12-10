-- Left-handed layout (Mirror.lua). Run from the repo root: lua5.1 tests/mirror_test.lua
local H = dofile("tests/harness.lua")({ "Mirror.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local MR = Engine.Mirror
print("Left-handed layout tests")

local function Frame(left, top, width, shown)
    local f = { left = left, top = top, width = width, shown = shown ~= false }
    function f:GetLeft() return self.left end
    function f:GetTop() return self.top end
    function f:GetWidth() return self.width end
    function f:GetEffectiveScale() return 1 end
    function f:ClearAllPoints() self.point = nil end
    function f:SetPoint(...) self.point = { ... }; local p = self.point
        if p[1] == "TOPLEFT" and p[3] == "BOTTOMLEFT" then self.left, self.top = p[4], p[5] end end
    function f:IsShown() return self.shown end
    return f
end
UIParent = Frame(0, 1080, 1920)
AetherGuideTrackerFrame = Frame(40, 900, 392)
local ring = Frame(10, 800, 70)
Engine.ArrowWindow = { frame = Frame(900, 800, 76), ring = ring, next = Frame(0, 0, 48), item = Frame(0, 0, 30) }

test("mirrored left edge", function()
    eq(MR.MirroredLeft(40, 392, 1920), 1488, "left side to right side")
    eq(MR.MirroredLeft(1488, 392, 1920), 40, "and back")
end)

test("switching on mirrors the tracker and arrow and swaps the buttons", function()
    Engine:SetSetting("leftHanded", true)
    eq(AetherGuideTrackerFrame.left, 1488, "tracker on the right")
    eq(AetherGuideDB.point[4], 1488, "saved"); eq(AetherGuideDB.point[3], "BOTTOMLEFT", "from the bottom left")
    eq(Engine.ArrowWindow.frame.left, 944, "arrow mirrored")
    eq(Engine.ArrowWindow.next.point[1], "RIGHT", "Next on the left of the ring")
    eq(Engine.ArrowWindow.item.point[2], Engine.ArrowWindow.frame, "item anchored to the window")
    eq(Engine.ArrowWindow.item.point[3], "TOPRIGHT", "item on the right")
end)

test("switching off puts everything back", function()
    Engine:SetSetting("leftHanded", false)
    eq(AetherGuideTrackerFrame.left, 40, "tracker back"); eq(Engine.ArrowWindow.frame.left, 900, "arrow back")
    eq(Engine.ArrowWindow.next.point[1], "LEFT", "Next on the right again")
    eq(Engine.ArrowWindow.item.point[3], "TOPLEFT", "item back on the left")
end)

test("in combat it waits for the fight to end", function()
    InCombatLockdown = function() return true end
    Engine:SetSetting("leftHanded", true)
    eq(AetherGuideTrackerFrame.left, 40, "not yet")
    InCombatLockdown = function() return false end
    H.fire("PLAYER_REGEN_ENABLED")
    eq(AetherGuideTrackerFrame.left, 1488, "after the fight")
    Engine:SetSetting("leftHanded", false)
    InCombatLockdown = nil
end)

test("setting the same value again doesn't flip the frames back", function()
    Engine:SetSetting("leftHanded", true)
    eq(AetherGuideTrackerFrame.left, 1488, "mirrored")
    Engine:SetSetting("leftHanded", true) -- e.g. an imported settings string
    eq(AetherGuideTrackerFrame.left, 1488, "still mirrored")
    Engine:SetSetting("leftHanded", false)
    Engine:SetSetting("leftHanded", false)
    eq(AetherGuideTrackerFrame.left, 40, "still on the left")
end)

test("toggling twice in combat ends where it started", function()
    InCombatLockdown = function() return true end
    Engine:SetSetting("leftHanded", true)
    Engine:SetSetting("leftHanded", false)
    InCombatLockdown = function() return false end
    H.fire("PLAYER_REGEN_ENABLED")
    eq(AetherGuideTrackerFrame.left, 40, "not flipped")
    InCombatLockdown = nil
end)

H.done()
