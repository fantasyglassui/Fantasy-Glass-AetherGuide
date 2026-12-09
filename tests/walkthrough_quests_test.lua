-- Dungeon walkthroughs keep their written order and list objectives and
-- turn-ins for quests picked up elsewhere. One for a quest you don't have is
-- passed instead of holding the walkthrough, and comes back if you pick the
-- quest up later (an item that drops inside). Routes keep their own rules.
-- Run from the repo root: lua5.1 tests/walkthrough_quests_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua" })
local test, eq, Engine, onQuest, readyQuests, completedQuests = H.test, H.eq, H.Engine, H.onQuest, H.readyQuests, H.completedQuests
print("AetherGuide walkthrough quest steps")

local function step(action, q, extra)
    local s = { action = action, questId = q, zoneMapId = 291, gameWaypoint = true }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end
local wt = {
    id = "pack_dc_dungeon_quests_test", title = "Test walkthrough", kind = "walkthrough", pack = "dungeons_classes",
    faction = "Both", dungeon = "The Deadmines", instanceId = 36, mapIds = { 291 },
    steps = {
        step("COMPLETE", 601, { note = "Red Silk Bandanas." }),            -- 1: picked up outside
        step("COMPLETE", 602, { note = "Underground Assault." }),          -- 2: picked up outside
        step("ACCEPT", 603, { note = "A quest given inside." }),           -- 3
        step("COMPLETE", 603, { note = "Its objective." }),                -- 4
        step("TURNIN", 603, { note = "Hand it in inside." }),              -- 5
        step("COMPLETE", 604, { note = "Started by an item that drops inside." }), -- 6
        step("TURNIN", 604, { note = "Hand it in inside." }),              -- 7
    },
}
assert(Engine:RegisterGuide(wt))

local function reset()
    for _, t in ipairs({ onQuest, readyQuests, completedQuests }) do for k in pairs(t) do t[k] = nil end end
    Engine.completedQuests = {}
    AetherGuideCharDB.guideProgress, AetherGuideCharDB.skippedSteps, AetherGuideCharDB.unheldPassed = {}, {}, nil
end
local function at() return select(2, Engine:GetActiveStep()) end

test("walkthroughs keep their written order", function()
    reset()
    Engine:SelectGuide(wt.id)
    eq(Engine:IsSmartOrderOn(), false, "smart order")
end)

test("a step for a quest you have waits until it's done", function()
    reset()
    onQuest[601], onQuest[602] = true, true
    Engine:SelectGuide(wt.id)
    eq(at(), 1, "waits at the first objective")
    readyQuests[601] = true
    Engine:EvaluateProgress()
    eq(at(), 2, "moves on once it's done")
end)

test("a step for a quest you don't have is passed", function()
    reset()
    onQuest[602] = true
    Engine:SelectGuide(wt.id)
    eq(at(), 2, "passes the quest you don't have, stops at the one you do")
end)

test("a quest given inside: the pickup holds, its steps follow it", function()
    reset()
    Engine:SelectGuide(wt.id)
    eq(at(), 3, "stops at the pickup")
    onQuest[603] = true
    Engine:EvaluateProgress()
    eq(at(), 4, "then its objective")
    readyQuests[603] = true
    Engine:EvaluateProgress()
    eq(at(), 5, "then its turn-in")
end)

test("a pickup you skip passes its objective and turn-in", function()
    reset()
    Engine:SelectGuide(wt.id)
    eq(at(), 3, "at the pickup")
    Engine:SkipStep()
    Engine:EvaluateProgress()
    assert(at() > 5, "past the quest's steps, at " .. tostring(at()))
end)

test("picking the quest up later brings its step back", function()
    reset()
    Engine:SelectGuide(wt.id)
    Engine:SkipStep()                                  -- skip the inside pickup (603)
    Engine:EvaluateProgress()
    eq(at(), #wt.steps + 1, "nothing left to do")
    onQuest[604] = true                                -- the item dropped and you took its quest
    Engine:EvaluateProgress()
    eq(at(), 6, "back at its objective")
    readyQuests[604] = true
    Engine:EvaluateProgress()
    eq(at(), 7, "then its turn-in")
    onQuest[604], readyQuests[604], completedQuests[604] = nil, nil, true
    Engine:EvaluateProgress()
    eq(at(), #wt.steps + 1, "and done")
end)

test("a step you picked by hand stays", function()
    reset()
    Engine:SelectGuide(wt.id)
    Engine:SkipStep()
    Engine:EvaluateProgress()
    Engine:JumpToStep(7)
    onQuest[601] = true
    Engine:EvaluateProgress()
    eq(at(), 7, "your pick stays")
end)

test("Next onto a step for a quest you don't have passes it too", function()
    reset()
    onQuest[601] = true
    Engine:SelectGuide(wt.id)
    eq(at(), 1, "at the first objective")
    Engine:NextStep()                                  -- done by hand (a boss you confirm, say)
    Engine:EvaluateProgress()
    eq(at(), 3, "past 602, which you don't have, to the pickup")
end)

test("routes keep their own rules", function()
    reset()
    local route = H.newGuide({ H.at("COMPLETE", { questId = 611 }), H.at("ACCEPT", { questId = 612 }) })
    AetherGuideDB.smartOrder = false
    Engine:SelectGuide(route.id)
    eq(at(), 1, "a route in step-by-step order still waits")
    eq(Engine:IsUnheldQuestStep(route, 1), false, "not passed on a route")
    AetherGuideDB.smartOrder = nil
end)

H.done()
