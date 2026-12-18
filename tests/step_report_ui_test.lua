-- Step report button and window on the real tracker (StepReport.lua with UI.lua).
-- Run from the repo root: lua5.1 tests/step_report_ui_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()
UI.runTimers(3)
-- 10.0 (10-701): the classic tracker is made the first time it is used; these tests use it.
Engine.BuildClassicTracker()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what)
    if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end
end
print("Step report UI tests")
local SR = Engine.StepReport

test("the button sits after Steps on the tracker's bottom row", function()
    local parts = Engine.trackerParts
    local btn = SR.button
    assert(btn, "made")
    eq(btn.parent, parts.stepsButton, "a child of Steps, so compact mode hides it")
    eq(btn.points[1][2], parts.stepsButton, "anchored after Steps")
    local frame = parts.frame
    frame:SetWidth(392)
    for _, f in ipairs(frame.hooks.OnSizeChanged or {}) do f(frame) end
    local w = parts.prevButton:GetWidth()
    eq(parts.skipButton:GetWidth(), w, "same width"); eq(parts.stepsButton:GetWidth(), w, "same width")
    assert(10 + 3 * w + 12 + 4 + SR.BUTTON_W + 24 <= 392, "fits beside the resize grip: " .. w)
end)

test("the window: pick a reason, write a note, save", function()
    local g = { id = "report_ui", title = "Report test", category = "Starter Zones (Free)", faction = "Alliance",
        minLevel = 1, maxLevel = 10, steps = {
            { action = "ACCEPT", questId = 783, zoneMapId = 1429, x = 48, y = 42 },
            { action = "TURNIN", questId = 783, zoneMapId = 1429, x = 49, y = 41 },
        } }
    Engine:RegisterGuide(g)
    Engine:SelectGuide(g.id)
    AetherGuideDB.reports = nil
    SR.button.scripts.OnClick(SR.button)
    local f = SR.frame
    assert(f and f.shown, "open")
    eq(#f.pills, 6, "six reasons")
    f.save.scripts.OnClick(f.save)
    eq(#SR.List(), 0, "no reason yet: not saved")
    eq(f.shown, true, "still open")
    f.pills[4].scripts.OnClick(f.pills[4])
    eq(f.pills[4].sel.shown, true, "picked shows"); eq(f.pills[1].sel.shown, false, "others not")
    f.box:SetText("should come after the boat")
    f.save.scripts.OnClick(f.save)
    eq(#SR.List(), 1, "saved"); eq(SR.List()[1].reason, "order", "reason"); eq(SR.List()[1].note, "should come after the boat", "note")
    eq(f.shown, false, "closed")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
