-- 8.2 phase 14 (8135, 8134): moving between workspaces (WorkspaceNav.lua)
-- and your own home rows (DashWidgets.lua).
-- Run from the repo root: lua5.1 tests/workspace_nav_test.lua
local H = dofile("tests/ui82_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local W, WN, DW = E.Workspaces, E.WorkspaceNav, E.DashWidgets
print("AetherGuide workspace navigation and home rows")
local function Cmd(text) E.slashCommands.workspace.fn(text) end

test("stepping through workspaces wraps round", function()
    local list = { { name = "A" }, { name = "B" }, { name = "C" } }
    eq(WN.Step(list, "A", 1).name, "B")
    eq(WN.Step(list, "C", 1).name, "A")
    eq(WN.Step(list, "A", -1).name, "C")
    eq(WN.Step(list, nil, 1).name, "A", "none in use: the first")
    eq(WN.Step({}, nil, 1), nil)
end)

test("a workspace can keep the tracker's setup, and puts it back when picked", function()
    AetherGuideCharDB.dashWorkspaces = nil
    H.capture()
    E:SetSetting("trackerUpcoming", 1)
    Cmd("save Dungeons for dungeon with tracker")
    eq(H.said():find("and the tracker's setup", 1, true) ~= nil, true)
    local w = W:Find("Dungeons")
    eq(w.activity, "dungeon")
    eq(w.tracker.trackerUpcoming, 1)
    E:SetSetting("trackerUpcoming", 5)
    Cmd("save Questing")
    eq(W:Find("Questing").tracker, nil, "only with 'with tracker'")
    Cmd("use Dungeons")
    eq(E:GetSetting("trackerUpcoming"), 1, "the tracker came back with it")
    E:SetSetting("trackerUpcoming", 5)
    W:Use("Dungeons", true)
    eq(E:GetSetting("trackerUpcoming"), 5, "switched by itself: the activity's tracker profile decides")
    H.release()
end)

test("next, prev and back", function()
    H.capture()
    W:Use("Questing")
    Cmd("next"); eq(W:Data().active, "Dungeons")
    Cmd("next"); eq(W:Data().active, "Questing")
    Cmd("prev"); eq(W:Data().active, "Dungeons")
    Cmd("back"); eq(W:Data().active, "Questing", "the one before")
    WN.history = {}
    Cmd("back"); eq(H.said():find("No workspace to go back to", 1, true) ~= nil, true)
    eq(E.Keys.actions.workspace ~= nil, true, "a key for it")
    H.release()
end)

test("damaged tracker setups are left alone", function()
    eq(WN.CleanTracker({ trackerUpcoming = "many", nosuch = 1 }), nil)
    eq(WN.CleanTracker("x"), nil)
    eq(WN.CleanTracker({ trackerUpcoming = 3 }).trackerUpcoming, 3)
end)

test("the workspaces page has next, back and your own rows", function()
    WN.history = { "Dungeons" }
    local rows = H.page("workspaces")
    eq(H.rowWith(rows, "Next workspace") ~= nil, true)
    eq(H.rowWith(rows, "Back to Dungeons") ~= nil, true)
    eq(H.rowWith(rows, "+ tracker") ~= nil, true, "marks the ones with a tracker setup")
    eq(H.rowWith(rows, "Your own home rows") ~= nil, true)
end)

-- Home rows -----------------------------------------------------------------
local sections = {}
E.Dashboard = { homeSections = sections, AddHomeSection = function(self, def)
    for i, old in ipairs(sections) do if old.id == def.id then table.remove(sections, i); break end end
    sections[#sections + 1] = def
end }

test("home rows: add from each source, each a home section after 93", function()
    AetherGuideCharDB.dashWidgets = nil
    if not E.slashCommands.town then E:RegisterSlash("town", function() end, "test town") end
    H.capture()
    Cmd("widget add commands Town: town, shoplist, nosuch, today")
    Cmd("widget add search Low quests: kind:quest level:1-5")
    Cmd("widget add goals")
    Cmd("widget add weather Sun")
    local s = H.said()
    H.release()
    eq(s:find("Sources: search", 1, true) ~= nil, true, "an unknown source")
    local list = DW:List()
    eq(#list, 3)
    eq(list[3].title, "Your goals", "no title: the source's name")
    eq(#sections, 3)
    eq(sections[1].id, "myWidget1"); eq(sections[1].order > 93 and sections[1].order < 94, true)
    local words = DW.CommandWords("town, /ag shoplist nosuch", E.slashCommands)
    eq(table.concat(words, ","), "town" .. (E.slashCommands.shoplist and ",shoplist" or ""))
    local items = sections[1].items()
    eq(items[1].text, "/ag town")
    E.questNames = { [11] = "Wolves", [12] = "Bandits" }
    E.questLevels = { [11] = { 2, 1 }, [12] = { 24, 18 } }
    E:ForgetEntities()
    local found = sections[2].items()
    eq(#found, 1); eq(found[1].text, "Wolves")
    eq(W.ValidPanelId(sections[1].id), true, "workspaces can keep them")
end)

test("home rows: sizes, deleting, limits and damaged saves", function()
    eq(DW:SetSize(1, 99), true); eq(DW:List()[1].size, DW.MAX_ITEMS)
    eq(DW:Delete(1), true); eq(#DW:List(), 2); eq(#sections, 2)
    eq(DW:Delete(9), false)
    local _, why = DW:Add("search", "Empty"); eq(why, "query")
    for i = 1, DW.MAX do DW:Add("ideas", "I" .. i) end
    eq(#DW:List(), DW.MAX); _, why = DW:Add("ideas", "x"); eq(why, "full")
    AetherGuideCharDB.dashWidgets = { { source = "goals", id = "myWidget1" }, { source = "goals", id = "myWidget1" }, { source = "bad" }, "x" }
    local l = DW:List()
    eq(#l, 2); eq(l[1].id ~= l[2].id, true, "ids made unique")
    local rows = H.page("widgets")
    eq(H.rowWith(rows, "Ideas for now") ~= nil, true)
end)

H.done()
