-- Pin a step: kept on screen with live objectives while the route moves on.
-- Run from the repo root: lua5.1 tests/step_pin_test.lua
local H = dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UIWidgets.lua", "UI.lua", "Windows.lua", "RouteAhead.lua", "StepPreview.lua", "StepIcons.lua", "StepPin.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide pin a step")
local SP = Engine.StepPin
local function eq(a, b, msg) if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function panel() return _G.AetherGuidePinnedStep end

local have = 2
C_QuestLog.IsOnQuest = function(q) return q == 77 end
C_QuestLog.IsComplete = function() return have >= 5 end
C_QuestLog.GetQuestObjectives = function(q)
    if q ~= 77 then return {} end
    return { { type = "monster", text = "Boar slain: " .. have .. "/5", numFulfilled = have, numRequired = 5, finished = have >= 5 } }
end
local g = { id = "pin_test", title = "Pins", category = "Complete Campaign (12-60)", steps = {
    { action = "COMPLETE", questId = 77, zoneMapId = 1429, x = 50, y = 50, note = "Kill boars" },
    { action = "ACCEPT", questId = 78, zoneMapId = 1429, x = 52, y = 50, note = "Next" },
    { action = "ACCEPT", questId = 79, zoneMapId = 1429, x = 54, y = 50, note = "After" },
} }
assert(Engine:RegisterGuide(g))
Engine:SelectGuide(g.id, 1)

test("nothing pinned: no panel", function()
    assert(SP:Get() == nil)
    assert(not (panel() and panel():IsShown()))
end)

test("/ag pinstep pins the current step and it stays as the route moves on", function()
    SlashCmdList["AETHERGUIDE"]("pinstep")
    assert(SP:Get() and SP:Get().idx == 1, "pinned")
    assert(panel():IsShown(), "panel shown")
    Engine:NextStep()
    assert(panel():IsShown(), "still shown")
    local text = panel().body:GetText()
    assert(text:find("Boar 2/5", 1, true), text)
end)

test("objectives count up live", function()
    have = 4
    UI.fire("QUEST_LOG_UPDATE")
    assert(panel().body:GetText():find("Boar 4/5", 1, true), panel().body:GetText())
    have = 5
    UI.fire("QUEST_LOG_UPDATE")
    assert(panel().body:GetText():find("Done", 1, true), "done")
end)

test("kept for the character between sessions", function()
    assert(AetherGuideCharDB.pinnedStep.guide == "pin_test" and AetherGuideCharDB.pinnedStep.idx == 1)
end)

test("/ag pinstep <number> and off", function()
    SlashCmdList["AETHERGUIDE"]("pinstep 3")
    assert(SP:Get().idx == 3)
    SlashCmdList["AETHERGUIDE"]("pinstep 99")
    assert(SP:Get().idx == 3, "no such step: unchanged")
    SlashCmdList["AETHERGUIDE"]("pinstep off")
    assert(SP:Get() == nil and not panel():IsShown(), "unpinned")
end)

test("shift-click in Coming up pins that step", function()
    Engine:SetSetting("stepPreview", true)
    Engine:SelectGuide(g.id, 1)
    local row = _G.AetherGuideStepPreview.children[2]
    for _, c in ipairs(_G.AetherGuideStepPreview.children) do if c.stepIdx then row = c; break end end
    IsShiftKeyDown = function() return true end
    row.scripts.OnClick(row)
    IsShiftKeyDown = function() return false end
    assert(SP:Get() and SP:Get().idx == row.stepIdx, "pinned the row's step")
    assert(select(2, Engine:GetActiveStep()) == 1, "didn't jump")
    SP:Unpin()
end)

test("clicking the panel goes to the step; X unpins", function()
    Engine:SelectGuide(g.id, 2)
    SP:Pin(g, 3)
    panel().scripts.OnClick(panel())
    assert(select(2, Engine:GetActiveStep()) == 3, "jumped")
    panel().close.scripts.OnClick(panel().close)
    assert(SP:Get() == nil)
end)

test("a pin follows its step by stepId when a route update moves it", function()
    local g2 = { id = "pin_ids", steps = { { stepId = "a" }, { stepId = "b" }, { stepId = "c" } } }
    eq(SP.Find(g2, { idx = 2, stepId = "b" }), 2, "where it was")
    table.insert(g2.steps, 1, { stepId = "new" })
    eq(SP.Find(g2, { idx = 2, stepId = "b" }), 3, "moved down one")
    table.remove(g2.steps, 3)
    eq(SP.Find(g2, { idx = 3, stepId = "b" }), nil, "gone with the update")
    eq(SP.Find(g2, { idx = 2 }), 2, "no stepId: by number")
    -- In the game: pin a step with an id, then the guide gains a step in front.
    g.steps[3].stepId = "pin-after"
    assert(SP:Pin(g, 3))
    eq(AetherGuideCharDB.pinnedStep.stepId, "pin-after", "saved with its id")
    table.insert(g.steps, 1, { action = "ACCEPT", questId = 80, zoneMapId = 1429, x = 40, y = 50, note = "Inserted" })
    local step, _, idx = SP:Step()
    eq(idx, 4, "found at its new place")
    eq(step.questId, 79, "same step")
    table.remove(g.steps, 1)
    g.steps[3].stepId = nil
    SP:Unpin()
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
