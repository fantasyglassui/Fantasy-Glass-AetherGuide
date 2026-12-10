-- Gamepad mode (Gamepad.lua, Bindings.xml). Run from the repo root: lua5.1 tests/gamepad_test.lua
local H = dofile("tests/harness.lua")({ "Keybinds.lua", "Gamepad.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Pad = Engine.Gamepad
print("Gamepad tests")

local function Button(protected)
    local b = { insets = { 0, 0, 0, 0 } }
    function b:GetObjectType() return "Button" end
    function b:IsProtected() return protected end
    function b:SetHitRectInsets(l, r, t, bo) self.insets = { l, r, t, bo } end
    return b
end
local next, item = Button(false), Button(true)
local label = { GetObjectType = function() return "FontString" end }
AetherGuideTrackerPill = { GetChildren = function() return next, label end }
AetherGuideArrowFrame = { GetChildren = function() return item end }

test("every tracker action can be bound, including the guide menu and the quest item", function()
    local xml = assert(io.open("Bindings.xml")):read("*a")
    for _, name in ipairs({ "AETHERGUIDE_NEXT", "AETHERGUIDE_PREV", "AETHERGUIDE_SKIP", "AETHERGUIDE_TOGGLE", "AETHERGUIDE_MENU",
        "CLICK AetherGuideArrowItemButton:LeftButton", "CLICK AetherGuideTargetButton:LeftButton" }) do
        eq(xml:find('name="' .. name .. '"', 1, true) ~= nil, true, name)
        eq(type(_G["BINDING_NAME_" .. name]), "string", "named: " .. name)
    end
    local opened = 0
    Engine.OpenGuideMenu = function() opened = opened + 1 end
    AetherGuide_Binding("menu")
    eq(opened, 1, "menu binding opens the guide menu")
end)

test("off by default; on, the tracker's buttons are easier to hit", function()
    eq(Engine:GetSetting("gamepadMode"), false, "off")
    Engine:SetSetting("gamepadMode", true)
    eq(next.insets[1], -Pad.HIT_GROW, "bigger")
    eq(item.insets[1], -Pad.HIT_GROW, "secure button too, out of combat")
    Engine:SetSetting("gamepadMode", false)
    eq(next.insets[1], 0, "back")
end)

test("secure buttons are left alone in combat", function()
    InCombatLockdown = function() return true end
    Engine:SetSetting("gamepadMode", true)
    eq(item.insets[1], 0, "untouched in combat")
    InCombatLockdown = function() return false end
    Engine:SetSetting("gamepadMode", false)
end)

test("with ConsolePort, our windows join its cursor once each", function()
    local added = {}
    ConsolePort = { AddInterfaceCursorFrame = function(_, f) added[#added + 1] = f end }
    AetherGuideDashboard, AetherGuideMenu = { n = "dashboard" }, { n = "menu" }
    eq(Pad.ControllerInUse(), true, "controller")
    eq(Pad:RegisterCursorFrames(), 2, "two windows")
    eq(Pad:RegisterCursorFrames(), 0, "not twice")
    eq(added[1].n, "dashboard", "the dashboard (settings live there)")
end)

test("offered once in chat when a controller is in use", function()
    local said = 0
    local real = print; print = function() said = said + 1 end
    H.fire("PLAYER_ENTERING_WORLD")
    Engine:FireEvent("ENGINE_READY")
    Engine:FireEvent("ENGINE_READY")
    print = real
    eq(said, 1, "once"); eq(AetherGuideDB.gamepadOffered, true, "remembered")
    ConsolePort = nil
end)

H.done()
