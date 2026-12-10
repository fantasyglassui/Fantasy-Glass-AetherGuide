-- Turn-in batching (TurnInBatch.lua).
-- Run from the repo root: lua5.1 tests/turnin_batch_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "TurnInBatch.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local TB = Engine.TurnInBatch
print("Turn-in batching")

local titles = { [1] = "One", [2] = "Two", [3] = "Three", [4] = "Four" }
C_QuestLog.GetTitleForQuestID = function(q) return titles[q] end

local g = H.newGuide({
    at("TURNIN", { questId = 1, x = 42.1, y = 68.3 }),
    at("ACCEPT", { questId = 9, x = 42.1, y = 68.3 }),
    at("TURNIN", { questId = 2, x = 42.3, y = 68.2 }),
    at("TURNIN", { questId = 5, x = 42.1, y = 68.3, class = "MAGE" }),
    at("TURNIN", { questId = 3, x = 42.1, y = 68.3 }),
    at("TURNIN", { questId = 4, x = 60, y = 20 }),
    at("TURNIN", { questId = 6, x = 60, y = 20, npcId = 11 }),
    at("TURNIN", { questId = 7, x = 60.1, y = 20, npcId = 12 }),
})

test("same quest giver: same npc, else the same spot", function()
    eq(TB.SamePlace(g.steps[1], g.steps[3]), true, "a step apart")
    eq(TB.SamePlace(g.steps[1], g.steps[6]), false, "far away")
    eq(TB.SamePlace(g.steps[7], g.steps[8]), false, "different npcs")
end)

test("the group skips steps for other classes and stops at another spot", function()
    local list = TB.Group(g, 3)
    eq(#list, 3, "three turn-ins")
    eq(list[1], 1, "first"); eq(list[3], 5, "last")
    eq(TB.Group(g, 8), nil, "alone")
end)

test("the line counts the quests in your log", function()
    H.onQuest[1], H.onQuest[2], H.onQuest[3] = true, true, true
    local line = TB:Line(g.steps[1], g, 1)
    assert(line and line:find("Hand in 3 quests here: One, Two, Three%."), tostring(line))
    H.onQuest[1] = nil
    line = TB:Line(g.steps[3], g, 3)
    assert(line:find("Hand in 2 quests here: Two, Three%."), line)
    H.onQuest[2] = nil
    eq(TB:Line(g.steps[5], g, 5), nil, "one left: nothing to say")
    eq(TB:Line(g.steps[2], g, 2), nil, "not a turn-in")
    H.onQuest[2] = true
    Engine:SetSetting("turnInBatch", false)
    eq(TB:Line(g.steps[3], g, 3), nil, "setting off")
    Engine:SetSetting("turnInBatch", true)
end)

H.done()
