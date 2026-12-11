-- Step text icons: kill, loot, use and talk before objectives and upcoming
-- steps, the word instead with "Words instead of icons", off with the setting.
-- Run from the repo root: lua5.1 tests/step_icons_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UIWidgets.lua", "UI.lua", "Windows.lua", "RouteAhead.lua", "StepIcons.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide step text icons")
local SI, Icons = Engine.StepIcons, Engine.Icons

C_QuestLog.IsOnQuest = function(q) return q == 77 end
C_QuestLog.GetQuestObjectives = function(q)
    if q ~= 77 then return {} end
    return { { type = "monster", text = "Boar: 2/5", numFulfilled = 2, numRequired = 5, finished = false },
             { type = "item", text = "Wolf Pelt: 1/8", numFulfilled = 1, numRequired = 8, finished = false } }
end

test("on by default; objective kinds map to icons", function()
    assert(SI:On(), "on")
    assert(SI.ForObjective({ type = "monster" }) == "kill")
    assert(SI.ForObjective({ type = "item" }) == "loot")
    assert(SI.ForObjective({ type = "object" }) == "use")
    assert(SI.ForObjective({ type = "event" }) == nil, "no icon for other kinds")
    assert(SI.ForObjective(nil) == nil)
end)

test("the prefix is the icon's texture", function()
    local p = SI:Prefix({ type = "monster" })
    assert(p:find(Icons.Path("kill"), 1, true), p)
    assert(SI:Prefix({ type = "event" }) == "", "none")
end)

test("steps: talk for pickups and hand-ins, use for item steps, else the objective", function()
    assert(SI.NameForStep({ action = "ACCEPT", questId = 1 }) == "talk")
    assert(SI.NameForStep({ action = "TURNIN", questId = 1 }) == "talk")
    assert(SI.NameForStep({ action = "COMPLETE", questId = 5, useItem = true }) == "use")
    assert(SI.NameForStep({ action = "COMPLETE", questId = 77 }) == "kill")
    assert(SI.NameForStep({ action = "GRIND", level = 5 }) == nil)
end)

local g = { id = "icons_test", title = "Icons", category = "Complete Campaign (12-60)",
    steps = { { action = "COMPLETE", questId = 77, zoneMapId = 1429, x = 50, y = 50, note = "Kill things" },
              { action = "TURNIN", questId = 77, zoneMapId = 1429, x = 51, y = 50, note = "Hand it in" } } }
assert(Engine:RegisterGuide(g))
Engine:SelectGuide(g.id, 1)

test("the tracker's objectives start with their icons", function()
    Engine.RefreshObjectives()
    local t = Engine.trackerParts.objectiveText:GetText() or ""
    assert(t:find(Icons.Path("kill"), 1, true) and t:find(Icons.Path("loot"), 1, true), t)
end)

test("the next-step chip gets talk for a hand-in", function()
    local chip = Engine.TrackerChipText(g.steps[2])
    assert(chip:find(Icons.Path("talk"), 1, true), chip)
end)

test("words instead of icons", function()
    Engine:SetSetting("iconWords", true)
    assert(SI:Prefix({ type = "monster" }) == "[Kill] ", SI:Prefix({ type = "monster" }))
    Engine:SetSetting("iconWords", false)
end)

test("the setting turns them off", function()
    Engine:SetSetting("stepIcons", false)
    assert(SI:Prefix({ type = "monster" }) == "")
    assert(SI:ForStep({ action = "ACCEPT" }) == "")
    Engine.RefreshObjectives()
    local t = Engine.trackerParts.objectiveText:GetText() or ""
    assert(not t:find(Icons.Path("kill"), 1, true), t)
    Engine:SetSetting("stepIcons", true)
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
