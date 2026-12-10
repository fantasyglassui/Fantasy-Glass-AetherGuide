-- Reduced motion with the arrow window's pulse (ArrowRing.lua, Motion.lua).
-- Run from the repo root: lua5.1 tests/motion_ui_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UI.lua", "Windows.lua", "ArrowRing.lua", "Motion.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("Reduced motion and the arrow pulse")
local AR, AW = Engine.ArrowRing, Engine.ArrowWindow

test("no arrival pulse with reduced motion", function()
    AW.frame:Show()
    AW:SetArrived(false)
    local before = AR.pulses or 0
    Engine:SetSetting("reduceMotion", true)
    AW:SetArrived(true)
    assert((AR.pulses or 0) == before, "no pulse")
    AW:SetArrived(false)
    Engine:SetSetting("reduceMotion", false)
    AW:SetArrived(true)
    assert((AR.pulses or 0) == before + 1, "pulses again with it off")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
