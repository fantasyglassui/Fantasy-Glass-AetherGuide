-- 6.0 guide creation studio, drawn: the route editor's new parts (Only for,
-- drag and drop, Place on map, Test run, Versions), map marks, the test run
-- and compare windows, against the whole add-on loaded.
-- Run from the repo root: lua5.1 tests/guide_studio_ui_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: guide studio windows")

local ED, GS = Engine.RouteEditor, Engine.GuideStudio
local win


test("the editor opens with the studio row", function()
    assert(ED:Open(nil), "opens")
    win = _G.AetherGuideRouteEditor
    assert(win and win.shown, "shown")
    for _, k in ipairs({ "map", "test", "versions", "undo" }) do assert(ED.studioButtons[k], k) end
    assert(ED:IsOpen(), "open")
end)

test("place on map adds steps from clicks and marks them on the map", function()
    local btn = ED.studioButtons.map
    btn.scripts.OnClick(btn)
    assert(GS.mapPlacing, "on")
    WorldMapFrame.shown = true
    local sc = WorldMapFrame.ScrollContainer
    function sc:GetNormalizedCursorPosition() return 0.4, 0.6 end
    for _, f in ipairs(sc.hooks.OnMouseUp or {}) do f(sc, "LeftButton") end
    assert(#ED.work.steps == 1, "a step from the click: " .. #ED.work.steps)
    assert(ED.work.steps[1].x == 40, "x")
    GS:RefreshMapMarks()
    win:Hide()
    assert(not GS.mapPlacing, "closing the editor stops placing")
    ED:Open(false)
end)

test("rows drag and Only for applies", function()
    ED:Add(); ED:Add()
    ED:Set(3, "note", "last")
    ED.Refresh()
    local rows = {}
    for _, c in ipairs(win.children) do if c.scripts and c.scripts.OnDragStart then rows[#rows + 1] = c end end
    assert(#rows > 0, "draggable rows")
    rows[3].scripts.OnDragStart(rows[3])
    rows[1].IsMouseOver = function() return true end
    rows[3].scripts.OnDragStop(rows[3])
    assert(ED.work.steps[1].note == "last", "dragged to the top")
    assert(ED:SetWho(1, "horde"))
    ED.Refresh()
    -- The Undo button takes the drag back.
    local undo = ED.studioButtons.undo
    undo.scripts.OnClick(undo)
    assert(ED.work.steps[3].note == "last", "the drag is undone")
end)

test("test run, versions and step compare open without errors", function()
    local btn = ED.studioButtons.test
    btn.scripts.OnClick(btn)
    assert(GS.sim, "a test run")
    local w = _G.AetherGuideTestRun
    assert(w and w.shown, "test window")
    for _, b in ipairs(w.buttons) do b.scripts.OnClick(b) end
    Engine.slashCommands.versions.fn("")
    Engine.slashCommands.tryroute.fn("")
    local ok, g = ED:Save()
    assert(ok, tostring(g))
    GS:ShowDiff(g, g)
    local cw = _G.AetherGuideStepCompare
    assert(cw and cw.shown, "compare window")
    Engine.Recorder:Command("")
end)

test("nothing reported an error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
