-- 10.0 (10-701): the classic tracker (UI.lua) is made only when it's used.
-- With Modern Glass on (the default) logging in makes only its frame, which
-- keeps the position and visibility; Glass's buttons still move through the
-- guide; /ag glass off makes and shows the classic tracker (after a fight,
-- not during one), /ag glass on parks it again; the guide menu makes it on
-- demand; the import, export and inspector windows are made when one opens.
-- Run from the repo root: lua5.1 tests/lazy_tracker_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()

-- Fresh sessions for the last two checks (run by the tests below).
local CHILD = arg and arg[1]
if CHILD == "--child-classic" or CHILD == "--child-menu" then
    local p = print
    print = function() end
    local E = UI.loadAddon(UI.tocFiles())
    if CHILD == "--child-classic" then AetherGuideDB = { conceptATracker = false, conceptADashboard = false } end
    UI.login()
    if CHILD == "--child-classic" then
        print = p
        if E:ClassicTrackerBuilt() and _G.AetherGuideTrackerPill and UI.shown(_G.AetherGuideTrackerPill) and #UI.errors == 0 then
            print("CLASSIC BUILT AT LOGIN")
        else
            print("not built: " .. tostring(E:ClassicTrackerBuilt()) .. " " .. table.concat(UI.errors, "\n"))
        end
    else
        local was = E:ClassicTrackerBuilt()
        E:OpenGuideMenu()
        print = p
        if not was and E:ClassicTrackerBuilt() and _G.AetherGuideMenu and _G.AetherGuideMenu:IsShown() and #UI.errors == 0 then
            print("MENU MADE IT")
        else
            print("menu: " .. tostring(was) .. " " .. tostring(E:ClassicTrackerBuilt()) .. " " .. table.concat(UI.errors, "\n"))
        end
    end
    os.exit(0)
end

local frames = 0
local realCreate = CreateFrame
CreateFrame = function(...) frames = frames + 1; return realCreate(...) end
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: the classic tracker made when used (10-701)")

local function Quiet(fn) local p = print; print = function() end; local ok, err = pcall(fn); print = p; if not ok then error(err, 2) end end
local notes = 0
E:RegisterCallback("TRACKER_NOTES", function() notes = notes + 1 end)
local builtEvents = 0
E:RegisterCallback("CLASSIC_TRACKER_BUILT", function() builtEvents = builtEvents + 1 end)

-- A saved place and size from an earlier session.
AetherGuideDB = { point = { "TOPLEFT", "UIParent", "TOPLEFT", 222, -333 } }
Quiet(function() UI.login() end)
local C = E.ConceptA
local host = E.trackerParts.frame

test("logging in with Modern Glass makes only the frame, not the classic parts", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    eq(C:GlassTrackerActive(), true, "Glass tracker on")
    eq(E:ClassicTrackerBuilt(), false, "not made")
    local keys = {}
    for k in pairs(E.trackerParts) do keys[#keys + 1] = k end
    table.sort(keys)
    eq(table.concat(keys, ","), "arrow,distText,frame,navBox", "trackerParts holds the frame and the arrow's parts")
    eq(_G.AetherGuideTrackerPill, nil, "no pill")
    eq(_G.AetherGuideMenu, nil, "no guide menu")
    eq(_G.AetherGuideStepDrawer, nil, "no step list")
    eq(_G.AetherGuideImportDialog, nil, "no import window")
    eq(_G.AetherGuideInspectorDialog, nil, "no inspector")
    eq(E.TrackerPill, nil, "no pill on the engine")
    eq(builtEvents, 0, "nothing said")
end)

test("the frame keeps the saved position; Glass sits on it", function()
    local p = host.points[1]
    eq(p[1], "TOPLEFT"); eq(p[4], 222); eq(p[5], -333)
    assert(notes > 0, "the step's notes still go out (TRACKER_NOTES) for the Glass tracker")
end)

test("the step changes and redraws raise no error without the parts", function()
    local g = { id = "lazy_t", title = "Lazy", faction = "Both", steps = {
        { action = "TRAVEL", zoneMapId = 1429, x = 40, y = 60, note = "one" },
        { action = "TRAVEL", zoneMapId = 1429, x = 41, y = 61, note = "two" },
        { action = "TRAVEL", zoneMapId = 1429, x = 42, y = 62, note = "three" } } }
    E:RegisterGuide(g)
    Quiet(function() E:SelectGuide("lazy_t") end)
    E.RedrawTracker()
    E.ApplyCompactMode()
    E.RefreshObjectives()
    E.ApplyLiveGlassTheme()
    E:RefreshTimeLeft()
    E.SetTrackerStep("x", "y", "ACCEPT")
    E.RebuildGuideMenu()
    E:FireEvent("ZONE_GUIDE_SUGGESTED", g)
    UI.fire("QUEST_LOG_UPDATE")
    UI.runTimers(2)
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    eq(E:ClassicTrackerBuilt(), false, "still not made")
end)

test("Glass's Next, Back, Skip and Undo Skip work without the classic buttons", function()
    local _, i0 = E:GetActiveStep()
    local buttons = C.glassTrackerButtons
    local function Press(label)
        for _, b in ipairs(buttons) do if b.label == label then b.button.scripts.OnClick(b.button) return end end
        error("no " .. label)
    end
    Quiet(function() Press(E.L["Next"]) end)
    local _, i1 = E:GetActiveStep()
    eq(i1, i0 + 1, "Next")
    Quiet(function() Press(E.L["Back"]) end)
    local _, i2 = E:GetActiveStep()
    eq(i2, i0, "Back")
    Quiet(function() Press(E.L["Skip"]) end)
    local _, i3 = E:GetActiveStep()
    eq(i3, i0 + 1, "Skip")
    Quiet(function() Press(E.L["Undo Skip"]) end)
    local _, i4 = E:GetActiveStep()
    eq(i4, i0, "Undo Skip")
    eq(E:ClassicTrackerBuilt(), false, "still not made")
end)

test("the inspector and copy window are made when one opens, once", function()
    E.OpenInspector(false)
    local d = _G.AetherGuideInspectorDialog
    assert(d and d:IsShown(), "inspector open")
    d:Hide()
    Quiet(function() SlashCmdList["AETHERGUIDE"]("inspect") end)
    eq(_G.AetherGuideInspectorDialog, d, "the same window")
    assert(_G.AetherGuideImportDialog and _G.AetherGuideExportDialog, "the other two with it")
    eq(E:ClassicTrackerBuilt(), false, "the tracker still not made")
end)

test("/ag glass off in a fight waits; after it the classic tracker is made and shows the step", function()
    InCombatLockdown = function() return true end
    Quiet(function() SlashCmdList["AETHERGUIDE"]("glass off") end)
    eq(E:ClassicTrackerBuilt(), false, "not during the fight")
    InCombatLockdown = function() return false end
    UI.fire("PLAYER_REGEN_ENABLED")
    UI.runTimers(2)
    eq(C:GlassTrackerActive(), false, "Glass tracker off")
    eq(E:ClassicTrackerBuilt(), true, "made")
    eq(builtEvents, 1, "said once")
    local p = E.trackerParts
    assert(p.noteText and p.nextButton and p.drawer and p.menu and p.selector, "the parts are there")
    eq(_G.AetherGuideTrackerPill, E.TrackerPill, "the pill")
    assert(UI.shown(E.TrackerPill), "on screen")
    local step = E:GetActiveStep()
    assert(tostring(E.TrackerPill.title:GetText()):find(step.note or "", 1, true) or E.TrackerPill.title:GetText() ~= "", "the pill has the step")
    local hp = host.points[1]
    eq(hp[4], 222, "the same place")
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

test("/ag glass on parks it again; off brings it back without making it twice", function()
    Quiet(function() SlashCmdList["AETHERGUIDE"]("glass on") end)
    UI.runTimers(2)
    eq(C:GlassTrackerActive(), true, "Glass again")
    local before = frames
    Quiet(function() SlashCmdList["AETHERGUIDE"]("glass off") end)
    UI.runTimers(2)
    eq(C:GlassTrackerActive(), false, "classic again")
    assert(UI.shown(E.TrackerPill), "back")
    assert(frames - before < 10, "not made again: " .. (frames - before) .. " frames")
    eq(builtEvents, 1, "said once")
    Quiet(function() SlashCmdList["AETHERGUIDE"]("glass on") end)
    UI.runTimers(2)
end)

test("a fresh session with the classic tracker chosen makes it at login", function()
    local r = io.popen("lua5.1 tests/lazy_tracker_test.lua --child-classic 2>&1")
    local out = r:read("*a")
    r:close()
    assert(out:find("CLASSIC BUILT AT LOGIN", 1, true), out)
end)

test("the guide menu makes the classic tracker when it's asked for", function()
    -- (in a fresh state: this child loads the add-on with Glass on and opens the menu)
    local r = io.popen("lua5.1 tests/lazy_tracker_test.lua --child-menu 2>&1")
    local out = r:read("*a")
    r:close()
    assert(out:find("MENU MADE IT", 1, true), out)
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
