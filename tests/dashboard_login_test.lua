-- Dashboard on login (4.5 #24): off at first; on, it opens once a session
-- after a real login, not after a /reload, not in a fight.
-- Run from the repo root: lua5.1 tests/dashboard_login_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: dashboard on login")

local D, DL = Engine.Dashboard, Engine.DashboardLogin

test("off at first: logging in doesn't open it", function()
    eq(Engine:GetSetting("dashboardOnLogin"), false, "off")
    UI.login()
    UI.classicLook() -- the classic dashboard and tracker, still a choice
    UI.fire("PLAYER_ENTERING_WORLD", true, false)
    UI.runTimers(3)
    eq(D:IsShown(), false, "not opened")
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

local function Fresh() DL.seen, DL.opened = nil, false; D:Hide() end

test("on: opens a moment after logging in, once", function()
    Engine:SetSetting("dashboardOnLogin", true)
    Fresh()
    UI.fire("PLAYER_ENTERING_WORLD", true, false)
    eq(D:IsShown(), false, "a moment later")
    UI.runTimers(3)
    eq(D:IsShown(), true, "opened")
    D:Hide()
    UI.fire("PLAYER_ENTERING_WORLD", false, false) -- a loading screen
    UI.runTimers(3)
    eq(D:IsShown(), false, "once a session")
    eq(DL:Open(), false, "not again")
end)

test("not after a /reload, not in a fight", function()
    Fresh()
    UI.fire("PLAYER_ENTERING_WORLD", false, true)
    UI.runTimers(3)
    eq(D:IsShown(), false, "a reload")
    Fresh()
    local combat = InCombatLockdown
    InCombatLockdown = function() return true end
    UI.fire("PLAYER_ENTERING_WORLD", true, false)
    UI.runTimers(3)
    eq(D:IsShown(), false, "in a fight")
    InCombatLockdown = combat
    Fresh()
    UI.fire("PLAYER_ENTERING_WORLD") -- an older client: no arguments
    UI.runTimers(3)
    eq(D:IsShown(), true, "the first one counts")
    D:Hide()
    Engine:SetSetting("dashboardOnLogin", false)
end)

test("no errors along the way", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    for _, e in ipairs(Engine.errorLog) do error(e.where .. ": " .. e.msg) end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
