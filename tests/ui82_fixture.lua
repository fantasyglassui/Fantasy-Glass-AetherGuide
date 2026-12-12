-- Shared set-up for the 8.2 interface tests (phase 14): the harness with
-- the Knowledge Center, workspaces, goals, the shared data layer and the
-- 8.2 interface files loaded. local H = dofile("tests/ui82_fixture.lua")
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
for _, f in ipairs({ "Ascension.lua", "DataLayer.lua", "Panels.lua", "Personal.lua", "Search.lua", "SettingsShare.lua", "DashboardPanels.lua",
    "TrackerLayout.lua", "Goals.lua", "AdventurePlanning.lua", "SidePanel.lua", "Tour.lua", "FocusMode.lua", "Keybinds.lua", "Accessibility.lua",
    "StepExperience.lua", "KnowledgeCenter.lua", "RecFeedback.lua", "NoticeRules.lua", "Workspaces.lua", "Onboarding.lua",
    "DataSources.lua", "DataIntel.lua", "DataIntelView.lua",
    "SearchSyntax.lua", "Workflows.lua", "EntityGraph.lua", "EntityInspector.lua", "QuickActions.lua", "Roadmap.lua",
    "AccessProfiles.lua", "WorkspaceNav.lua", "DashWidgets.lua", "ToolFinder.lua" }) do
    assert(loadfile(f))("AetherGuide", {})
end
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

-- Chat lines, captured: H.said() returns them and starts again.
local said = {}
local print0, Print0 = print, H.Engine.Print
function H.capture()
    said = {}
    print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end said[#said + 1] = table.concat(t, " ") end
    H.Engine.Print = function(_, text) said[#said + 1] = tostring(text) end
end
function H.release() print = print0; H.Engine.Print = Print0 end
function H.said() local s = table.concat(said, "\n"); said = {}; return s end
-- Pages of the Knowledge Center: the rows a page makes.
function H.page(name)
    local rows, opened = {}, {}
    local key = name:match("^[^:]+")
    H.Engine.ActivityPages[key](name, rows, function(p) opened[#opened + 1] = p end)
    return rows, opened
end
function H.rowWith(rows, text)
    for _, r in ipairs(rows) do if type(r.text) == "string" and r.text:find(text, 1, true) then return r end end
end
return H
