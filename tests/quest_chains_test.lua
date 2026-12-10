-- Quest chain maps (#122): finding a chain (pack data or the route's own
-- links), where you are in it, the line under the step and the window.
-- Run from the repo root: lua5.1 tests/quest_chains_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Panels.lua", "RouteData.lua", "QuestChains.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local UI = dofile("tests/uistub.lua")
UI.install()
local QC = Engine.QuestChains
print("AetherGuide quest chains")

local g = H.newGuide({
    at("ACCEPT", { questId = 11 }), at("TURNIN", { questId = 11 }),
    at("ACCEPT", { questId = 12, pre = { 11 } }), at("TURNIN", { questId = 12 }),
    at("ACCEPT", { questId = 13, pre = { 12 } }), at("TURNIN", { questId = 13 }),
    at("ACCEPT", { questId = 14, pre = { 13 } }), at("TURNIN", { questId = 14 }),
    at("ACCEPT", { questId = 99 }),
})
Engine:SelectGuide(g.id, 1)

test("a chain from the route's own links", function()
    local c = QC.FromGuide(g, 13)
    eq(#c.quests, 4, "four quests"); eq(c.quests[1], 11, "first"); eq(c.quests[4], 14, "last")
    eq(QC.FromGuide(g, 99), nil, "a lone quest")
end)

test("pack data wins", function()
    Engine:RegisterRouteData({ chains = { { name = "The Long Road", quests = { 10, 11, 12, 13, 14, 15 } } } })
    local c = QC:ChainFor(12, g)
    eq(c.name, "The Long Road", "named"); eq(#c.quests, 6, "six")
end)

test("nodes: done, in your log, on the route, off it", function()
    local look = {
        done = function(q) return q <= 11 end,
        onQuest = function(q) return q == 12 end,
        routeStep = function(q) return q == 13 and 5 or nil end,
    }
    local nodes, done, current = QC.Nodes({ quests = { 10, 11, 12, 13, 15 } }, look)
    eq(done, 2, "two done"); eq(current, 3, "you're at the third")
    eq(nodes[3].state, "active", "in log"); eq(nodes[4].state, "route", "ahead"); eq(nodes[4].idx, 5, "step")
    eq(nodes[5].state, "off", "not on route")
end)

test("the line under a chain step", function()
    H.completedQuests[10], H.completedQuests[11] = true, true
    local found
    for _, l in ipairs(Engine:GetNoteLines(g.steps[3], g, 3)) do if l:find("Chain:", 1, true) then found = l end end
    assert(found and found:find("quest 3 of 6 (2 done", 1, true) and found:find("The Long Road", 1, true), tostring(found))
    for _, l in ipairs(Engine:GetNoteLines(g.steps[9], g, 9)) do assert(not l:find("Chain:", 1, true), "lone quest") end
end)

test("three-quest chains get the line too", function()
    local short = H.newGuide({
        at("ACCEPT", { questId = 31 }), at("TURNIN", { questId = 31 }),
        at("ACCEPT", { questId = 32, pre = { 31 } }), at("TURNIN", { questId = 32 }),
        at("ACCEPT", { questId = 33, pre = { 32 } }), at("TURNIN", { questId = 33 }),
    })
    local line = QC:Line(short.steps[3], short)
    assert(line and line:find("quest 2 of 3 (0 done", 1, true), tostring(line))
end)

test("the window draws the chain", function()
    local ok, nodes, done = QC:Show(12)
    assert(ok, "shown"); eq(#nodes, 6, "six nodes"); eq(done, 2, "done")
    assert(pcall(Engine.slashCommands.chain.fn, ""), "current step")
    assert(pcall(Engine.slashCommands.chain.fn, "99"), "not a chain")
end)

H.done()
