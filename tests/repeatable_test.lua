-- Repeatable guides and starting over (Repeatable.lua).
-- Run from the repo root: lua5.1 tests/repeatable_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua",
    "StartAnywhere.lua", "Repeatable.lua" })
local test, eq, fire, Engine, player = H.test, H.eq, H.fire, H.Engine, H.player
print("AetherGuide repeatable guides")

-- Repeatable quests: the game doesn't keep them flagged as done.
local repeatableQuest = { [801] = true, [802] = true }
local flagged = C_QuestLog.IsQuestFlaggedCompleted
C_QuestLog.IsQuestFlaggedCompleted = function(q)
    if repeatableQuest[q] then return false end
    return flagged(q)
end
local function turnIn(q)
    H.onQuest[q], H.readyQuests[q] = nil, nil
    if not repeatableQuest[q] then H.completedQuests[q] = true end
    fire("QUEST_TURNED_IN", q)
end
local function walkTo(x, y)
    player.x, player.y = x / 100, y / 100
    Engine:EvaluateProgress()
end

local loop = H.newGuide({
    H.at("TRAVEL", { x = 10, y = 10 }),
    H.at("TRAVEL", { x = 30, y = 10 }),
    H.at("TURNIN", { questId = 801, x = 50, y = 10 }),
    H.at("TRAVEL", { x = 70, y = 10 }),
})
loop.repeatable = true

test("a repeatable loop starts over when finished, and its stops are walked again", function()
    walkTo(90, 90)
    Engine:SelectGuide(loop.id)
    eq(H.activeIdx(), 1, "starts at stop 1")
    walkTo(10, 10); walkTo(30, 10)
    H.onQuest[801], H.readyQuests[801] = true, true
    walkTo(50, 10)
    turnIn(801)
    eq(H.activeIdx(), 4, "last stop")
    walkTo(70, 10)
    -- Finished: the next lap starts at step 1 (not passed, though stop 1 is behind a done turn-in).
    eq(Engine.Repeatable:IsFinished(loop), false, "not left finished")
    eq(H.activeIdx(), 1, "lap 2 at stop 1")
    eq(Engine.Repeatable:Lap(loop.id), 2, "lap 2")
    walkTo(10, 10)
    eq(H.activeIdx(), 2, "stop 2 again")
end)

test("a turn-in from the last lap can be done again (repeatable quest)", function()
    eq(Engine:IsQuestDone(801), false, "not counted as done any more")
    H.onQuest[801], H.readyQuests[801] = true, true
    walkTo(30, 10)
    eq(H.activeIdx(), 3, "turn-in step is up again")
end)

test("picking a finished repeatable guide starts it over", function()
    local g = H.newGuide({ H.at("TRAVEL", { x = 20, y = 80 }), H.at("TRAVEL", { x = 40, y = 80 }) })
    g.repeatable = true
    AetherGuideCharDB.guideProgress[g.id] = #g.steps + 1
    walkTo(90, 90)
    Engine:SelectGuide(g.id)
    eq(Engine:GetActiveGuide().id, g.id, "selected")
    eq(H.activeIdx(), 1, "from the top")
end)

test("nothing to do yet: it says so instead of starting over forever", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 803 }), H.at("TURNIN", { questId = 803 }) })
    g.repeatable = true
    H.completedQuests[803] = true -- today's daily: the game still counts it as done
    Engine:SelectGuide(g.id)
    eq(Engine.Repeatable:IsFinished(g), true, "stays finished")
end)

test("any guide can be started over, with a notice when you finish one", function()
    local g = H.newGuide({ H.at("TRAVEL", { x = 60, y = 60 }), H.at("TRAVEL", { x = 61, y = 60 }) })
    walkTo(90, 90)
    Engine:SelectGuide(g.id)
    Engine:SkipStep()
    walkTo(61, 60)
    local n = Engine:GetRouteNotice()
    assert(n and n.id == "startover", "start over offered")
    walkTo(90, 90)
    n.buttons[1].fn()
    eq(H.activeIdx(), 1, "back to step 1")
    eq(not Engine:IsStepSkipped(g.id, 1), true, "skips forgotten")
    Engine.slashCommands.restart.fn("")
    eq(H.activeIdx(), 1, "/ag restart")
end)

H.done()
