-- Minimap button menu: its rows, and that each one runs.
-- Run from the repo root: lua5.1 tests/minimap_menu_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Why.lua", "Reminders.lua", "MinimapMenu.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local MM = Engine.MinimapMenu
print("AetherGuide minimap menu")

local ran = {}
Engine.OpenGuideMenu = function() ran.guides = true end
Engine.OpenSettings = function() ran.settings = true end
Engine.OpenImport = function() ran.import = true end
Engine.OpenBugReport = function() ran.bug = true end

local function find(items, text)
    for _, it in ipairs(items) do if it.text == text then return it end end
end

test("the rows are there", function()
    local items = MM:Items()
    for _, t in ipairs({ "Pick a guide", "Settings", "Pause the guide", "Why did this step skip?", "Import a guide", "Report a problem" }) do
        assert(find(items, t), "missing " .. t)
    end
end)

test("the dashboard is the first row when it's there", function()
    local opened = false
    Engine:RegisterSlash("dashboard", function() opened = true end, "the dashboard")
    local items = MM:Items()
    eq(items[1].text, "Open the dashboard", "first")
    items[1].onClick()
    assert(opened, "opens it")
    Engine.slashCommands.dashboard = nil
end)

test("each row runs its action", function()
    local items = MM:Items()
    find(items, "Pick a guide").onClick(); find(items, "Settings").onClick()
    find(items, "Import a guide").onClick(); find(items, "Report a problem").onClick()
    assert(ran.guides and ran.settings and ran.import and ran.bug, "all ran")
end)

test("pause becomes carry on", function()
    find(MM:Items(), "Pause the guide").onClick()
    eq(Engine:IsPaused(), true, "paused")
    assert(find(MM:Items(), "Carry on with the guide"), "row changes")
    Engine:SetPaused(false)
end)

H.done()
