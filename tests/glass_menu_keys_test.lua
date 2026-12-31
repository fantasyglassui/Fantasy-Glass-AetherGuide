-- 10-104: the Glass tracker's Settings menu without the mouse. Tab and
-- Shift-Tab or the arrows walk its rows, Enter or Space uses one, Escape
-- closes it; the dashboard's ring; every key goes to the game in a fight
-- or while another text box has the keys.
-- Run from the repo root: lua5.1 tests/glass_menu_keys_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: the tracker's Settings menu by keyboard")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
UI.runTimers(3)
local C = E.ConceptA
local fighting = false
InCombatLockdown = function() return fighting end

test("the menu opens and takes the keys", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    eq(C:GlassTrackerMenu(true), true, "shown")
    local menu = C.glassMenu
    assert(menu:GetScript("OnKeyDown"), "the menu listens to keys")
    eq(menu.focusKey, nil, "no ring until a key")
    eq(C:GlassTrackerMenuKey("DOWN"), false, "an arrow before Tab walks the character")
end)

test("Tab and Shift-Tab, arrows, wrapping round", function()
    E:SetSetting("conceptATrackerScale", 0)
    C:GlassTrackerMenuDraw()
    local keys = {}
    for _, item in ipairs(C:GlassTrackerMenuFocusList()) do keys[#keys + 1] = item.key end
    -- the smallest size: "-" can't be used, so it is left out; v11 adds
    -- Appearance and Journey before All tracker settings
    eq(table.concat(keys, ","), "lock,snap,reset,larger,appearance,journey,all,help", "the rows in order")
    eq(C:GlassTrackerMenuKey("TAB"), true)
    eq(C.glassMenu.focusKey, "lock", "the first row")
    assert(C.glassMenu.focusRing and C.glassMenu.focusRing:IsShown(), "the ring shows")
    eq(C:GlassTrackerMenuKey("DOWN"), true); eq(C.glassMenu.focusKey, "snap")
    eq(C:GlassTrackerMenuKey("RIGHT"), true); eq(C.glassMenu.focusKey, "reset")
    eq(C:GlassTrackerMenuKey("UP"), true); eq(C.glassMenu.focusKey, "snap")
    local shift = IsShiftKeyDown
    IsShiftKeyDown = function() return true end
    C:GlassTrackerMenuKey("TAB"); eq(C.glassMenu.focusKey, "lock", "Shift-Tab goes back")
    C:GlassTrackerMenuKey("TAB"); eq(C.glassMenu.focusKey, "help", "and round to the last")
    IsShiftKeyDown = shift
    C:GlassTrackerMenuKey("TAB"); eq(C.glassMenu.focusKey, "lock", "Tab round to the first")
end)

test("Enter and Space use the row; the ring stays on it after a redraw", function()
    C:GlassTrackerMenuFocus("snap")
    local was = E:GetSetting("snapTracker") ~= false
    eq(C:GlassTrackerMenuKey("SPACE"), true)
    eq(E:GetSetting("snapTracker") ~= false, not was, "Space toggled snap")
    eq(C.glassMenu.focusKey, "snap", "still on snap")
    eq(C:GlassTrackerMenuKey("ENTER"), true)
    eq(E:GetSetting("snapTracker") ~= false, was, "Enter toggled it back")
    -- size: + until the largest, the ring moves on when + can't be used
    C:GlassTrackerMenuFocus("larger")
    for _ = 2, #C.TRACKER_SCALES do C:GlassTrackerMenuKey("ENTER") end
    eq(E:GetSetting("conceptATrackerScale"), C.TRACKER_SCALES[#C.TRACKER_SCALES].value, "the largest")
    eq(C.glassMenu.focusKey, "appearance", "+ can't be used now: the next row (v11: Appearance)")
    E:SetSetting("conceptATrackerScale", 0)
    C:GlassTrackerMenuDraw()
end)

test("v11: Enter on Journey and Appearance opens them in the dashboard and closes the menu", function()
    C:GlassTrackerMenu(true)
    C:GlassTrackerMenuFocus("journey")
    eq(C.glassMenu.focusKey, "journey")
    eq(C:GlassTrackerMenuKey("ENTER"), true)
    eq(C.glassMenu:IsShown(), false, "the menu closed")
    eq(C:IsShown(), true, "the dashboard opened")
    eq(C.embedded, "journey", "on Journey")
    C:Hide()
    C:GlassTrackerMenu(true)
    C:GlassTrackerMenuFocus("appearance")
    eq(C:GlassTrackerMenuKey("SPACE"), true)
    eq(C.glassMenu:IsShown(), false, "the menu closed")
    eq(C.embedded, "@appearance", "on Appearance")
    C:Hide()
    C:GlassTrackerMenu(true)
end)

test("in a fight or typing elsewhere every key goes on; Escape closes", function()
    C:GlassTrackerMenuFocus("lock")
    fighting = true
    eq(C:GlassTrackerMenuKey("TAB"), false, "a fight")
    eq(C:GlassTrackerMenuKey("ESCAPE"), false, "the game's Escape in a fight")
    fighting = false
    local chat = UI.newRegion("EditBox")
    GetCurrentKeyBoardFocus = function() return chat end
    eq(C:GlassTrackerMenuKey("ENTER"), false, "typing in chat")
    GetCurrentKeyBoardFocus = nil
    eq(C:GlassTrackerMenuKey("W"), false, "other keys: the game's")
    eq(C:GlassTrackerMenuKey("ESCAPE"), true)
    eq(C.glassMenu:IsShown(), false, "closed")
    eq(C.glassMenu.focusRing:IsShown(), false, "no ring left behind")
    eq(C.glassMenu.focusKey, nil)
    eq(C:GlassTrackerMenuKey("TAB"), false, "closed: nothing taken")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
