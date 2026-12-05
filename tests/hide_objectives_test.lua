-- "Hide finished objectives": finished ones drop off the tracker.
-- Run from the repo root: lua5.1 tests/hide_objectives_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Modules.lua", "Core.lua", "Development.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UI.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide hide finished objectives")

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

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
