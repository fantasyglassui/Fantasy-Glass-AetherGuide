-- Next steps list (#81): which steps are listed and where the panel sits.
-- Run from the repo root: lua5.1 tests/step_preview_test.lua
local H = dofile("tests/harness.lua")({ "RouteAhead.lua", "StepPreview.lua" })
local test, eq, Engine, at, newGuide = H.test, H.eq, H.Engine, H.at, H.newGuide
local UI = dofile("tests/uistub.lua")
local SP = Engine.StepPreview
print("Next steps list tests")

local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local g = newGuide({
    at("ACCEPT", { questId = 1, note = "Talk to Ana." }),
    at("COMPLETE", { questId = 1, note = "Kill boars." }),
    at("ACCEPT", { questId = 2, class = "MAGE", note = "Mage only." }),
    at("TURNIN", { questId = 1, note = "Back to Ana." }),
    at("GRIND", { level = 6, note = "Level up." }),
    at("ACCEPT", { questId = 3, note = "Skipped one." }),
    at("ACCEPT", { questId = 4, note = "Last one." }),
})

test("off by default", function()
    eq(SP:Enabled(), false, "off")
end)

test("lists the steps after the current one that apply to you", function()
    Engine:SelectGuide(g.id, 1)
    AetherGuideCharDB.skippedSteps = { [g.id] = { [6] = true } }
    local rows = SP:Rows(g, 1, 5)
    eq(#rows, 4, "four left that apply")
    eq(rows[1].idx, 2, "next"); eq(rows[2].idx, 4, "mage step left out")
    eq(rows[3].idx, 5, "grind"); eq(rows[4].idx, 7, "skipped step left out")
    eq(plain(rows[1].text), "Kill boars.", "falls back to the note")
    assert(rows[1].text:find("|cffffd966", 1, true), "coloured by kind")
    eq(#SP:Rows(g, 1, 2), 2, "count respected")
    AetherGuideCharDB.skippedSteps = {}
end)

test("uses the tracker's step wording when there is one", function()
    Engine.DescribeStep = function(_, step) return "Accept: Quest " .. tostring(step.questId) end
    local rows = SP:Rows(g, 6, 1)
    eq(plain(rows[1].text), "Accept: Quest 4", "described")
    assert(rows[1].text:find("^|cff66ff99Accept:|r"), "verb coloured: " .. rows[1].text)
    Engine.DescribeStep = nil
end)

test("how many: 5 by default, kept between 1 and 8", function()
    eq(SP:Count(), 5, "default")
    AetherGuideDB.stepPreviewCount = 20; eq(SP:Count(), 8, "max")
    AetherGuideDB.stepPreviewCount = 0; eq(SP:Count(), 1, "min")
    AetherGuideDB.stepPreviewCount = nil
end)

UI.install()
local tracker = CreateFrame("Frame", "AetherGuideTrackerFrame", UIParent)
tracker.bottom = 500
local drawer = CreateFrame("Frame", "AetherGuideStepDrawer", tracker)
drawer.shown = false
drawer.bottom = 370

test("panel under the tracker, rows clickable", function()
    Engine:SetSetting("stepPreview", true)
    local panel = _G.AetherGuideStepPreview
    assert(panel and panel.shown, "panel shown")
    eq(panel.points[1][2], tracker, "under the tracker")
    eq(panel.points[1][1], "TOPLEFT", "hangs below")
    local shown = 0
    for _, c in ipairs(panel.children) do if c.kind == "Button" and c.shown then shown = shown + 1 end end
    eq(shown, 5, "five rows")
end)

test("under the step list when that's open; above the tracker near the bottom", function()
    local panel = _G.AetherGuideStepPreview
    drawer:Show()
    eq(panel.points[1][2], drawer, "under the step list")
    drawer:Hide()
    eq(panel.points[1][2], tracker, "back under the tracker")
    tracker.bottom = 40
    SP:Refresh()
    eq(panel.points[1][1], "BOTTOMLEFT", "flipped above")
    tracker.bottom = 500
end)

test("/ag upcoming: toggles and sets the count", function()
    local real = print; print = function() end
    Engine.slashCommands.upcoming.fn("3")
    eq(SP:Count(), 3, "count"); eq(SP:Enabled(), true, "on")
    Engine.slashCommands.upcoming.fn("")
    eq(SP:Enabled(), false, "off")
    eq(_G.AetherGuideStepPreview.shown, false, "panel hidden")
    print = real
end)

test("hidden at the end of the route", function()
    Engine:SetSetting("stepPreview", true)
    Engine:SelectGuide(g.id, 7)
    eq(_G.AetherGuideStepPreview.shown, false, "nothing after the last step")
end)

H.done()
