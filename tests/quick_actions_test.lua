-- 8.2 phase 14 (8138): the tracker's right-click menu (QuickActions.lua).
-- Run from the repo root: lua5.1 tests/quick_actions_test.lua
local H = dofile("tests/ui82_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local QA = E.QuickActions
print("AetherGuide quick actions")

for _, w in ipairs({ "quest", "chain", "risk", "nearby", "flights", "shoplist" }) do
    if not E.slashCommands[w] then E:RegisterSlash(w, function() end, "test " .. w) end
end
local function Texts(items) local t = {} for _, i in ipairs(items) do t[#t + 1] = i.text end return table.concat(t, " | ") end

test("a quest step gets the quest's tools", function()
    local items = QA.Items({ action = "ACCEPT", questId = 783 }, { guide = {}, idx = 1, quest = 783 })
    local s = Texts(items)
    for _, want in ipairs({ "Explain this step", "Everything about this quest", "How this quest links", "Its quest chain", "Skip this step" }) do
        eq(s:find(want, 1, true) ~= nil, true, want .. " in " .. s)
    end
    eq(s:find("Flight paths", 1, true), nil, "not a flight step")
end)

test("what fits the step: flights for travel, shopping for buying", function()
    eq(Texts(QA.Items({ action = "FLY" }, {})):find("Flight paths", 1, true) ~= nil, true)
    eq(Texts(QA.Items({ action = "BUY" }, {})):find("Shopping list", 1, true) ~= nil, true)
    eq(Texts(QA.Items({ action = "TRAVEL" }, {})):find("Everything about this quest", 1, true), nil, "no quest, no quest tools")
end)

test("no step: only what doesn't need one", function()
    local s = Texts(QA.Items(nil, {}))
    eq(s:find("Skip", 1, true), nil)
    eq(s:find("Tools for what you're doing", 1, true) ~= nil, true)
end)

test("workflows are on the menu, and other files add their own", function()
    AetherGuideDB.agWorkflows = nil
    E.Workflows:New("Town run"); E.Workflows:AddStep("Town run", "/ag nearby")
    eq(Texts(QA.Items({ action = "ACCEPT" }, {})):find("Run workflow: Town run", 1, true) ~= nil, true)
    local did
    eq(E:RegisterQuickAction("mine", { order = 1, label = function() return "Mine first" end, run = function() did = true end }), true)
    eq(E:RegisterQuickAction("bad", { label = "x" }), false, "needs functions")
    E:RegisterQuickAction("broken", { label = function() error("x") end, run = function() end })
    local items = QA.Items({ action = "ACCEPT" }, {})
    eq(items[1].text, "Mine first", "by order")
    items[1].run(); eq(did, true)
end)

test("the menu holds at most QA.MAX", function()
    for i = 1, 20 do E:RegisterQuickAction("extra" .. i, { label = function() return "x" .. i end, run = function() end }) end
    eq(#QA.Items({ action = "ACCEPT", questId = 1 }, {}), QA.MAX)
end)

test("in combat the menu doesn't open", function()
    InCombatLockdown = function() return true end
    eq(QA:Open(), nil)
    InCombatLockdown = function() return false end
end)

H.done()
