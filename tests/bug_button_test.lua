-- Tell us what broke (BugButton.lua).
-- Run from the repo root: lua5.1 tests/bug_button_test.lua
local H = dofile("tests/harness.lua")({ "GroupSize.lua", "BugButton.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Bug = Engine.BugButton
print("Bug report button tests")

test("no tracker (UI not loaded): no button, no error", function()
    eq(Bug:Create(), nil, "nothing to attach to")
end)

test("the button sits beside Export and opens the bug report", function()
    local made
    Engine.trackerExportButton = { name = "export" }
    Engine.CreateGlassButton = function(parent, w, h, text)
        made = { parent = parent, text = text, scripts = {} }
        function made:SetPoint(...) self.point = { ... } end
        function made:SetScript(name, fn) self.scripts[name] = fn end
        return made
    end
    local opened = 0
    Engine.OpenBugReport = function() opened = opened + 1 end
    local btn = Bug:Create()
    eq(btn, made, "made")
    eq(made.parent, Engine.trackerExportButton, "a child of Export, so compact mode hides it")
    eq(made.point[2], Engine.trackerExportButton, "anchored beside Export")
    made.scripts.OnClick()
    eq(opened, 1, "opens the report")
    eq(Bug:Create(), made, "only one")
end)

test("the report has the step as the tracker shows it, without colour codes", function()
    Engine.DescribeStep = function(_, step) return "Accept: " .. tostring(step.note) end
    Engine:SelectGuide(H.newGuide({ H.at("GRIND", { level = 60, questId = 77, note = "Wolves", groupSize = 3 }) }).id)
    local report = Engine:BuildBugReport()
    local stepAt = report:find("\nStep: ", 1, true)
    local shownAt = report:find("\nStep shown: #1 Accept: Wolves", 1, true)
    eq(stepAt ~= nil and shownAt ~= nil and shownAt > stepAt, true, "after the Step line:\n" .. report)
    eq(report:find("Group quest: meant for 3 players.", 1, true) ~= nil, true, "note lines")
    eq(report:find("|c", 1, true), nil, "no colour codes")
    Engine.DescribeStep = nil
end)

test("no guide: the report is unchanged", function()
    AetherGuideCharDB.activeGuideId = nil
    local report = Engine:BuildBugReport()
    eq(report:find("Step shown", 1, true), nil, "nothing added")
    eq(report:find("Guide: none selected", 1, true) ~= nil, true, "the usual report")
end)

H.done()
