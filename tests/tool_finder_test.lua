-- 8.2 phase 14 (8137): tools for what you're doing (ToolFinder.lua).
-- Run from the repo root: lua5.1 tests/tool_finder_test.lua
local H = dofile("tests/ui82_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local TF = E.ToolFinder
print("AetherGuide tools for now")

local ALL = {}
for _, r in ipairs(TF.RULES) do ALL[r.cmd:match("^/ag%s+(%S+)")] = { help = "x" } end
local function Ids(list) local t = {} for _, p in ipairs(list) do t[#t + 1] = p.rule.id end return table.concat(t, ",") end

test("in a dungeon: dungeon tools first", function()
    local list = TF.Pick({ activity = "dungeon" }, ALL, {})
    eq(list[1].rule.id, "instance")
    eq(Ids(list):find("bosses", 1, true) ~= nil, true)
    eq(Ids(list):find("workshop", 1, true), nil, "not crafting tools")
    eq(#list <= TF.SHOW, true)
end)

test("the situation decides: hardcore, full bags, a group", function()
    local ids = Ids(TF.Pick({ activity = "questing", hardcore = true, bags = 2, group = true }, ALL, {}, 20))
    for _, want in ipairs({ "risk", "survival", "trash", "party", "nearby" }) do eq(ids:find(want, 1, true) ~= nil, true, want .. " in " .. ids) end
    eq(TF.Pick({ activity = "questing", bags = 2 }, ALL, {}, 1)[1].rule.id, "trash", "full bags matter most")
    ids = Ids(TF.Pick({ activity = "questing", hardcore = false, bags = 20 }, ALL, {}, 20))
    eq(ids:find("risk", 1, true), nil)
    eq(ids:find("trash", 1, true), nil)
end)

test("tools that aren't there, and ones you hid, are left out", function()
    eq(#TF.Pick({ activity = "dungeon" }, {}, {}), 0, "no commands")
    local ids = Ids(TF.Pick({ activity = "dungeon" }, ALL, { instance = true }))
    eq(ids:find("instance", 1, true), nil)
    AetherGuideDB.toolHintsDismissed = nil
    for i = 1, TF.MAX_DISMISSED do TF:Dismiss("r" .. i) end
    eq(TF:Dismiss("one more"), false, "capped")
    H.capture(); E.KnowledgeCenter:Command("tools reset"); H.release()
    eq(AetherGuideDB.toolHintsDismissed, nil)
end)

test("the page shows what fits now", function()
    for w in pairs(ALL) do if not E.slashCommands[w] then E:RegisterSlash(w, function() end, "test " .. w) end end
    local rows = H.page("tools")
    eq(H.rowWith(rows, "Tools for now: Questing") ~= nil, true)
    eq(H.rowWith(rows, "What else is near") ~= nil, true)
    eq(H.rowWith(rows, "Right-click the tracker") ~= nil, true)
end)

test("the home row: nothing until you make workflows or workspaces", function()
    AetherGuideDB.agWorkflows, AetherGuideCharDB.dashWorkspaces = nil, nil
    eq(#TF.HomeItems(), 0)
    E.Workflows:New("Town"); E.Workflows:AddStep("Town", "/ag nearby")
    eq(#TF.HomeItems(), 1)
    E.Workspaces:Save("A"); E.Workspaces:Save("B")
    local items = TF.HomeItems()
    eq(#items, 2, "the workflow and the workspace not in use")
    eq(items[2].text, "Layout: A")
end)

H.done()
