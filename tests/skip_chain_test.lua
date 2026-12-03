-- Skip and the route keeps up (#34): follow-ups dropped with a skipped quest,
-- Undo, and level-up stops that move up.
-- Run from the repo root: lua5.1 tests/skip_chain_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua" })
local test, eq, Engine, at, fire = H.test, H.eq, H.Engine, H.at, H.fire
local onQuest, completed, ready, player = H.onQuest, H.completedQuests, H.readyQuests, H.player
print("AetherGuide skip chain tests")

local function reset()
    for _, t in ipairs({ onQuest, completed, ready }) do for k in pairs(t) do t[k] = nil end end
    Engine.completedQuests = {}
    AetherGuideCharDB.skippedSteps, AetherGuideCharDB.skipGroups, AetherGuideCharDB.levelStopsDismissed = {}, {}, {}
    AetherGuideCharDB.guideProgress = {}
    Engine.knownLevel = nil
    player.level = 10
    Engine:HideRouteNotice()
end

-- Quest 10 opens 11, which opens 12. Quest 20 is unrelated. Quest 13 needs 11 or 20.
local function chainGuide()
    return H.newGuide({
        at("ACCEPT", { questId = 10, note = "Accept The First from Bob." }), -- 1
        at("ACCEPT", { questId = 20 }),                                      -- 2
        at("COMPLETE", { questId = 10 }),                                    -- 3
        at("COMPLETE", { questId = 20 }),                                    -- 4
        at("TURNIN", { questId = 10 }),                                      -- 5
        at("TURNIN", { questId = 20 }),                                      -- 6
        at("ACCEPT", { questId = 11, pre = { 10 }, note = "Accept The Second from Bob." }), -- 7
        at("ACCEPT", { questId = 13, pre = { 11, 20 }, preNeed = 1 }),      -- 8
        at("COMPLETE", { questId = 11 }),                                    -- 9
        at("TURNIN", { questId = 11 }),                                      -- 10
        at("ACCEPT", { questId = 12, pre = { 11 }, note = "Accept The Third from Bob." }), -- 11
        at("COMPLETE", { questId = 12 }),                                    -- 12
        at("TURNIN", { questId = 12 }),                                      -- 13
        at("COMPLETE", { questId = 13 }),                                    -- 14
        at("TURNIN", { questId = 13 }),                                      -- 15
    })
end

test("skipping a quest drops its steps and its follow-ups, not the rest", function()
    reset()
    local g = chainGuide()
    AetherGuideDB.smartOrder = false
    Engine:SelectGuide(g.id, 1)
    Engine:SkipStep()
    local s = AetherGuideCharDB.skippedSteps[g.id]
    for _, i in ipairs({ 1, 3, 5, 7, 9, 10, 11, 12, 13 }) do eq(s[i], true, "step " .. i .. " skipped") end
    for _, i in ipairs({ 2, 4, 6, 8, 14, 15 }) do eq(s[i], nil, "step " .. i .. " kept") end
    eq(H.activeIdx(), 2, "on to the next quest")
    local n = Engine:GetRouteNotice()
    eq(n and n.id, "skip", "says what was dropped")
    assert(n.text:find("The Second", 1, true) and n.text:find("The Third", 1, true), n.text)
    assert(n.text:find("2 quests", 1, true), n.text)
    AetherGuideDB.smartOrder = true
end)

test("Undo brings the whole group back", function()
    local g = Engine:GetActiveGuide()
    Engine:GetRouteNotice().buttons[1].fn() -- Undo
    eq(next(AetherGuideCharDB.skippedSteps[g.id]), nil, "nothing skipped")
    eq(H.activeIdx(), 1, "back on the skipped step")
    eq(Engine:GetRouteNotice(), nil, "notice gone")
end)

test("/ag unskip does the same", function()
    reset()
    local g = chainGuide()
    Engine:SelectGuide(g.id, 1)
    Engine:SkipStep()
    eq(AetherGuideCharDB.skippedSteps[g.id][11], true, "follow-up dropped")
    eq(Engine:UnskipStep(), true, "unskip")
    eq(next(AetherGuideCharDB.skippedSteps[g.id]), nil, "all back")
end)

test("a pickup that needs one of two quests stays while the other can still be done", function()
    reset()
    local g = chainGuide()
    Engine:SelectGuide(g.id, 1)
    Engine:SkipStep()
    eq(AetherGuideCharDB.skippedSteps[g.id][8], nil, "13 still possible through 20")
    -- Now skip 20 as well: 13 has nothing left.
    Engine:SelectGuide(g.id, 2)
    Engine:SkipStep()
    local s = AetherGuideCharDB.skippedSteps[g.id]
    eq(s[8], true, "13 dropped"); eq(s[14], true, "its objective"); eq(s[15], true, "its turn-in")
end)

test("skipping one objective of several drops only that step", function()
    reset()
    local g = H.newGuide({
        at("ACCEPT", { questId = 30 }),
        at("COMPLETE", { questId = 30, objective = "Wolf" }),
        at("COMPLETE", { questId = 30, objective = "Bear" }),
        at("TURNIN", { questId = 30 }),
    })
    onQuest[30] = true
    Engine:SelectGuide(g.id, 2)
    Engine:SkipStep()
    local s = AetherGuideCharDB.skippedSteps[g.id]
    eq(s[2], true, "wolf skipped"); eq(s[3], nil, "bear kept"); eq(s[4], nil, "turn-in kept")
    -- Skipping the last objective gives up the quest.
    Engine:SelectGuide(g.id, 3)
    Engine:SkipStep()
    eq(s[4], true, "turn-in dropped with the last objective")
end)

test("taking a dropped quest anyway brings it and its follow-ups back", function()
    reset()
    local g = chainGuide()
    Engine:SelectGuide(g.id, 1)
    Engine:SkipStep()
    eq(AetherGuideCharDB.skippedSteps[g.id][11], true, "dropped")
    onQuest[10] = true
    fire("QUEST_ACCEPTED", 10)
    local s = AetherGuideCharDB.skippedSteps[g.id]
    eq(s[1], nil, "pickup back"); eq(s[5], nil, "turn-in back"); eq(s[11], nil, "follow-up back")
end)

test("skips and groups are saved per character", function()
    eq(AetherGuideDB.skipGroups, nil, "not in account data")
    eq(AetherGuideDB.skippedSteps, nil, "not in account data")
end)

---------------------------------------------------------------------------
-- Level-up stops that move up
---------------------------------------------------------------------------
local function levelGuide()
    return H.newGuide({
        at("ACCEPT", { questId = 40 }),                                       -- 1
        at("TURNIN", { questId = 40 }),                                       -- 2
        at("ACCEPT", { questId = 41, minLevel = 14, note = "Accept Big One from Ann." }), -- 3
        at("COMPLETE", { questId = 41 }),                                     -- 4
        at("TURNIN", { questId = 41 }),                                       -- 5
        at("GRIND", { level = 16, x = 60, y = 60 }),                          -- 6
        at("TRAVEL", { zoneMapId = 1430 }),                                   -- 7
    })
end

test("held up by a pickup you're too low for: the level stop moves up", function()
    reset()
    local g = levelGuide()
    completed[40] = true
    Engine.completedQuests[40] = true
    player.level = 12
    Engine:SelectGuide(g.id)
    local step, idx = Engine:GetActiveStep()
    eq(idx, 3, "at the pickup")
    eq(step.action, "GRIND", "shown as a level-up stop")
    eq(step.level, 14, "to the level the pickup needs, not the stop's 16")
    eq(step.x, 60, "at the route's level-up spot (same zone)")
    assert(step.note:find("Big One", 1, true), step.note)
    -- Level up: the pickup is back.
    player.level = 14
    fire("PLAYER_LEVEL_UP", 14)
    step, idx = Engine:GetActiveStep()
    eq(step.action, "ACCEPT", "pickup again")
    eq(idx, 3, "same place")
end)

test("not while there's other work nearby, or when something else holds the pickup", function()
    reset()
    local g = H.newGuide({
        at("ACCEPT", { questId = 50, minLevel = 15 }),
        at("ACCEPT", { questId = 51 }),
        at("ACCEPT", { questId = 52, minLevel = 15, pre = { 53 } }),
        at("TURNIN", { questId = 53 }),
    })
    player.level = 12
    Engine:SelectGuide(g.id)
    local step = Engine:GetActiveStep()
    eq(step.virtual, nil, "quest 51 can still be done")
    eq(Engine.SkipChain:FindLevelStop(g, 3), nil, "52 waits on a quest, not only level")
end)

test("skipping the moved-up stop carries on without it", function()
    reset()
    local g = levelGuide()
    completed[40] = true
    Engine.completedQuests[40] = true
    player.level = 12
    Engine:SelectGuide(g.id)
    eq(Engine:GetActiveStep().virtual, true, "stop shown")
    Engine:SkipStep()
    local step, idx = Engine:GetActiveStep()
    eq(step.action, "ACCEPT", "the pickup")
    eq(idx, 3, "not skipped itself")
    eq(not Engine:IsStepSkipped(g.id, 3), true, "pickup not marked skipped")
end)

test("skipping the moved-up stop tells the tracker, which points at the pickup again", function()
    reset()
    local g = levelGuide()
    completed[40] = true
    Engine.completedQuests[40] = true
    player.level = 12
    Engine:SelectGuide(g.id)
    eq(Engine:GetActiveStep().virtual, true, "stop shown")
    local announced, pointed, listening = nil, nil, true
    Engine:RegisterCallback("STEP_CHANGED", function(_, step) if listening then announced = step end end)
    local setWaypoint = Engine.SetWaypoint
    Engine.SetWaypoint = function(_, step) pointed = step end
    Engine:SkipStep()
    Engine.SetWaypoint = setWaypoint
    listening = false
    assert(announced and announced.action == "ACCEPT", "STEP_CHANGED with the pickup")
    assert(pointed and pointed.action == "ACCEPT", "waypoint back on the pickup")
end)

test("in step-by-step order too", function()
    reset()
    AetherGuideDB.smartOrder = false
    local g = levelGuide()
    player.level = 12
    Engine:SelectGuide(g.id, 3)
    eq(Engine:GetActiveStep().level, 14, "stop shown")
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 3, "doesn't run off")
    AetherGuideDB.smartOrder = true
end)

H.done()
