-- 8.2 phase 14: the whole add-on loaded with the stand-in interface, and every
-- new window drawn: the knowledge graph, the inspector, the road ahead, the
-- tracker's right-click menu, and the Knowledge Center pages.
-- Run from the repo root: lua5.1 tests/interface_windows82_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
print("AetherGuide 8.2 interface windows")
UI.login()
local realPrint = print
local function Quiet(fn) print = function() end; local ok, err = pcall(fn); print = realPrint; if not ok then error(err, 2) end end

test("loads with no errors, every file in the TOC", function()
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "\n"))
    for _, m in ipairs({ "SearchSyntax", "Workflows", "EntityGraph", "EntityInspector", "QuickActions", "Roadmap", "AccessProfiles",
        "WorkspaceNav", "DashWidgets", "ToolFinder" }) do
        assert(E[m], m)
    end
    eq(next(E.slashWordsRegisteredTwice or {}), nil, "no slash word twice")
end)

test("the knowledge graph draws in its window", function()
    Quiet(function() E.EntityGraph:Show("zone", 1429) end)
    local f = E.EntityGraph.win
    assert(f, "a window")
    eq(UI.shown(f), true)
    Quiet(function() E.EntityGraph:Command("") end)
end)

test("the inspector window shows an NPC", function()
    E:SetSetting("entityInspector", true)
    E.EntityInspector:ShowThing("npc", 197)
    assert(E.EntityInspector.win, "a window")
    eq(UI.shown(E.EntityInspector.win), true)
    E:SetSetting("entityInspector", false)
    eq(UI.shown(E.EntityInspector.win), false, "switching it off hides it")
end)

test("the road ahead draws lanes", function()
    local map
    Quiet(function() map = E.Roadmap:Show() end)
    assert(map, "a map")
    if #map.lanes > 0 then eq(UI.shown(E.Roadmap.win), true) end
    local f = E.Roadmap.Window()
    assert(f, "a window")
    E.Roadmap.Draw(f, E.Roadmap.Build({ step = { text = "Accept: A" }, guide = { title = "G", left = 3, minLevel = 1, maxLevel = 10 },
        chain = { { title = "H", minLevel = 10, maxLevel = 20 } },
        goals = { { name = "Level 20", kind = "level", share = 0.2,
            milestones = { { at = 15, text = "Level 15: on the way" }, { at = 20, text = "Level 20: your goal" } } } } }))
    eq(UI.shown(f), true)
end)

test("right-clicking the tracker opens the quick menu", function()
    local items
    Quiet(function() items = E.QuickActions:Open() end)
    assert(type(items) == "table", "items")
    local frame = E.trackerParts and E.trackerParts.frame
    if frame and frame.scripts and frame.scripts.OnMouseUp then frame.scripts.OnMouseUp(frame, "RightButton") end
end)

test("the Knowledge Center pages open", function()
    for _, page in ipairs({ "workflows", "tools", "seeprofiles", "widgets", "workspaces", "knowledge" }) do
        local rows = {}
        E.ActivityPages[page:match("^[^:]+")](page, rows, function() end)
        assert(#rows > 1, page)
    end
end)

test("the home's 'Your tools' row is empty until you make something", function()
    eq(#E.ToolFinder.HomeItems(), 0)
    E.Workflows:New("Mine"); E.Workflows:AddStep("Mine", "/ag today")
    eq(#E.ToolFinder.HomeItems(), 1)
    E.Workflows:Delete("Mine")
end)

test("nothing went wrong along the way", function()
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
