-- The tracker's guide line, the step list and the world map pins, with the
-- whole add-on loaded against stand-in frames (tests/uistub.lua): only the
-- steps that are for you count, are listed and are pinned.
-- Run from the repo root: lua5.1 tests/tracker_test.lua
local load = dofile("tests/harness.lua")          -- the WoW API stand-ins only
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()
-- 10.0 (10-701): the classic tracker is made the first time it is used; these tests use it.
Engine.BuildClassicTracker()
assert(#UI.errors == 0, table.concat(UI.errors, "\n"))

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what)
    if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end
end
print("AetherGuide tracker tests")

-- A warrior's guide with two mage-only steps; every step far from the player.
local function step(extra)
    local s = { action = "TRAVEL", zoneMapId = 1429, x = 5, y = 5 }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local guide = { id = "tracker_test", title = "Tracker test", faction = "Both", steps = {
    step({ note = "one" }),
    step({ note = "mage two", class = "MAGE" }),
    step({ note = "mage three", class = "MAGE" }),
    step({ note = "four", x = 20 }),
    step({ note = "five", x = 30 }),
} }
assert(Engine:RegisterGuide(guide))
AetherGuideDB.smartOrder = false

test("the guide line counts only your steps", function()
    Engine:SelectGuide(guide.id, 4)
    Engine:FireEvent("STEP_CHANGED", guide, guide.steps[4], 4)
    local text = Engine.trackerCount:GetText() or ""
    assert(text:find("1 of 3", 1, true), "step count: " .. text)
end)

test("the step list leaves out steps that aren't for you", function()
    Engine:SelectGuide(guide.id, 1)
    Engine.trackerParts.drawer:Show()
    Engine:FireEvent("STEP_CHANGED", guide, guide.steps[1], 1)
    local rows = {}
    for _, row in ipairs(Engine.trackerParts.drawerRows) do
        if row.shown and row.targetStepIdx then rows[#rows + 1] = row.targetStepIdx end
    end
    eq(table.concat(rows, ","), "1,4,5", "rows")
end)

test("map pins only for your steps that aren't skipped", function()
    Engine:SelectGuide(guide.id, 1)
    AetherGuideCharDB.skippedSteps[guide.id] = { [5] = true }
    WorldMapFrame:Show()
    Engine:RefreshWorldMapPins()
    local pinned = {}
    local overlay = _G.AetherGuideWorldMapOverlay
    for _, pin in ipairs(overlay and overlay.children or {}) do
        if pin.shown and pin.stepIdx then pinned[#pinned + 1] = pin.stepIdx end
    end
    table.sort(pinned)
    eq(table.concat(pinned, ","), "1,4", "pins")
    AetherGuideCharDB.skippedSteps[guide.id] = nil
    WorldMapFrame:Hide()
end)

test("a step with coordinates off the map gets no pin", function()
    local g = { id = "tracker_offmap", title = "Off map", faction = "Both",
        steps = { step({ x = 150, y = 50 }), step({ x = 40, y = 40 }) } }
    assert(Engine:RegisterGuide(g))
    Engine:SelectGuide(g.id, 1)
    WorldMapFrame:Show()
    Engine:RefreshWorldMapPins()
    local pinned = {}
    for _, pin in ipairs(_G.AetherGuideWorldMapOverlay.children) do
        if pin.shown and pin.stepIdx then pinned[#pinned + 1] = pin.stepIdx end
    end
    eq(table.concat(pinned, ","), "2", "pins")
    WorldMapFrame:Hide()
end)

assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
