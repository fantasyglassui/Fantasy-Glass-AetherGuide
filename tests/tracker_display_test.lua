-- Tracker display options on the real UI: "Hide finished objectives" and
-- "Arrow only".
-- Run from the repo root: lua5.1 tests/tracker_display_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UIWidgets.lua", "UI.lua", "Windows.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide tracker display")

C_QuestLog.IsOnQuest = function(q) return q == 77 end
C_QuestLog.GetQuestObjectives = function(q)
    if q ~= 77 then return {} end
    return { { text = "Boar: 5/5", numFulfilled = 5, numRequired = 5, finished = true },
             { text = "Wolf: 2/8", numFulfilled = 2, numRequired = 8, finished = false } }
end
local g = { id = "obj_test", title = "Obj", category = "Complete Campaign (12-60)",
    steps = { { action = "COMPLETE", questId = 77, zoneMapId = 1429, x = 50, y = 50, note = "Kill things" } } }
assert(Engine:RegisterGuide(g))
Engine:SelectGuide(g.id, 1)
local text = Engine.trackerParts.objectiveText

test("both objectives show by default", function()
    Engine.RefreshObjectives()
    local t = text:GetText() or ""
    assert(t:find("Boar", 1, true) and t:find("Wolf", 1, true), t)
end)

test("finished ones drop off with the setting on", function()
    Engine:SetSetting("hideFinishedObjectives", true)
    local t = text:GetText() or ""
    assert(not t:find("Boar", 1, true) and t:find("Wolf", 1, true), t)
    Engine:SetSetting("hideFinishedObjectives", false)
end)

local tracker, arrow = _G.AetherGuideTrackerFrame, Engine.ArrowWindow.frame

test("arrow only hides the tracker and keeps the arrow", function()
    tracker:Show()
    Engine:SetSetting("arrowOnly", true)
    assert(not tracker:IsShown(), "tracker hidden")
    assert(arrow:IsShown(), "arrow shown")
    tracker:Show()
    assert(not tracker:IsShown(), "it stays hidden when something shows it")
end)

test("/ag toggles the arrow in arrow-only mode", function()
    Engine.ToggleTracker()
    assert(not arrow:IsShown(), "arrow hidden")
    Engine.ToggleTracker()
    assert(arrow:IsShown(), "arrow back")
end)

test("turning it off brings the tracker back", function()
    Engine:SetSetting("arrowOnly", false)
    assert(tracker:IsShown(), "tracker back")
    assert(arrow:IsShown(), "arrow still there")
end)

test("the arrow has its own size", function()
    local AW = Engine.ArrowWindow
    AW:SetScale(1.5)
    assert(math.abs(AW:Scale() - 1.5) < 1e-9, "150%")
    AW:SetScale(9)
    assert(math.abs(AW:Scale() - 2) < 1e-9, "capped at 200%")
end)

test("/ag reset <part> puts back one thing", function()
    AetherGuideDB.arrowPoint = { "CENTER", "UIParent", "CENTER", 300, 300 }
    SlashCmdList["AETHERGUIDE"]("reset arrow")
    assert(AetherGuideDB.arrowPoint == nil, "arrow place cleared")
    assert(math.abs(Engine.ArrowWindow:Scale() - 1) < 1e-9, "arrow size back")
    AetherGuideDB.panels = { alts = { "CENTER", "CENTER", 1, 1 } }
    SlashCmdList["AETHERGUIDE"]("reset windows")
    assert(AetherGuideDB.panels == nil, "window places cleared")
    AetherGuideDB.size = { w = 500, h = 300 }
    SlashCmdList["AETHERGUIDE"]("reset tracker")
    assert(AetherGuideDB.size == nil, "tracker size cleared")
end)

test("the arrow eases into a turn and holds still when you're there", function()
    local arrowTex = Engine.ArrowWindow.arrow
    local dist = 200
    local orig = Engine.GetStepWorldPos
    Engine.GetStepWorldPos = function() return 0, dist, 0 end
    Engine.GetPlayerWorldPos = function() return 0, 0, 0 end
    Engine.GetTravelHint = function() return nil end
    local function frame() Engine:RunNavigationTasks(0.2) end
    frame()
    local a1 = arrowTex.rotation
    -- A small turn of the player (DEV14: a new target snaps the arrow at once,
    -- so the turn comes from the facing, as in the game).
    local facing = GetPlayerFacing
    GetPlayerFacing = function() return -0.6 end
    frame()
    local a2 = arrowTex.rotation
    assert(a2 and a1 and math.abs(a2 - a1) > 0.01 and math.abs(a2 - a1) < 0.59, "part of the way: " .. tostring(a2))
    frame(); frame(); frame(); frame(); frame(); frame()
    assert(math.abs(arrowTex.rotation - (a1 + 0.6)) < 0.02, "gets there")
    dist = 2
    Engine.GetStepWorldPos = function() return 0, dist, 0 end
    frame()
    local held = arrowTex.rotation
    Engine.GetPlayerWorldPos = function() return 0, dist, -dist end -- a big jump in direction, but you're there
    frame()
    GetPlayerFacing = facing
    assert(math.abs(arrowTex.rotation - held) < 1e-9, "holds still within a few yards")
    Engine.GetStepWorldPos = orig
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
