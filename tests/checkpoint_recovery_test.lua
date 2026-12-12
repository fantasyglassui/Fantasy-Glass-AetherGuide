-- 9.0 (9127): the session recovery checkpoint. After an interrupted session
-- that left the character with no guide, the guide comes back at its last
-- checkpoint, found by the step's content even after its steps moved; nothing
-- is taken, handed in or used for you, and a guide you stopped yourself
-- stays stopped.
-- Run from the repo root: lua5.1 tests/checkpoint_recovery_test.lua
local inCombat = false
InCombatLockdown = function() return inCombat end
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteCodec.lua", "GuideEngine.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local GE = Engine.GuideEngine
print("AetherGuide session recovery checkpoint")

local acted = {}
AcceptQuest = function() acted[#acted + 1] = "accept" end
CompleteQuest = function() acted[#acted + 1] = "complete" end
GetQuestReward = function() acted[#acted + 1] = "reward" end
UseContainerItem = function() acted[#acted + 1] = "use" end

local g = H.newGuide({
    at("ACCEPT", { questId = 11 }), at("ACCEPT", { questId = 12, x = 40 }),
    at("COMPLETE", { questId = 11, x = 60 }), at("TURNIN", { questId = 11, x = 61 }),
    at("TURNIN", { questId = 12, x = 62 }),
})

test("the recovery starts with the features, after its service", function()
    assert(Engine.featureDefs.CheckpointRecovery, "declared")
    eq(Engine.featureDefs.CheckpointRecovery.started, true, "started at login")
end)

test("a checkpoint keeps the step's content identity", function()
    Engine:SelectGuide(g.id, 3)
    GE:Checkpoint(g, 3, "test")
    local list = GE.Checkpoints()
    local cp = list[#list]
    eq(cp.ident, Engine:StableStepIdentity(g.steps[3]), "identity kept")
end)

test("an interrupted session comes back at the checkpoint, by content, without acting", function()
    -- The session ended part way: no guide, and the guide's steps moved since.
    AetherGuideCharDB.activeGuideId = nil
    AetherGuideCharDB.stepIndex = 1
    table.insert(g.steps, 1, at("TRAVEL", { x = 10 }))
    Engine.registryRevision = Engine.registryRevision + 1
    local said = {}
    local print0 = Engine.Print
    Engine.Print = function(_, t) said[#said + 1] = t end
    eq(GE:RecoverInterrupted(), true, "recovered")
    Engine.Print = print0
    eq(AetherGuideCharDB.activeGuideId, g.id, "the guide is back")
    eq(AetherGuideCharDB.stepIndex, 4, "at the same step, now one further down")
    assert(said[1] and said[1]:find("interrupted last time", 1, true), tostring(said[1]))
    eq(#acted, 0, "nothing taken, handed in or used")
end)

test("in combat the restore waits for the fight to end", function()
    AetherGuideCharDB.activeGuideId = nil
    inCombat = true
    GE:RecoverInterrupted()
    eq(AetherGuideCharDB.activeGuideId, nil, "not yet")
    inCombat = false
    H.fire("PLAYER_REGEN_ENABLED")
    eq(AetherGuideCharDB.activeGuideId, g.id, "after the fight")
end)

test("a guide you stopped yourself isn't brought back", function()
    AetherGuideCharDB.activeGuideId = nil
    Engine:FireEvent("STEP_CHANGED", nil, nil, 1)
    eq(GE:RecoverInterrupted(), false, "left stopped")
    eq(AetherGuideCharDB.activeGuideId, nil, "no guide")
end)

H.done()
