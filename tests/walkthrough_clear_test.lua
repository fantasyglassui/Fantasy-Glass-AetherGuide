-- A dungeon walkthrough with none of your quests left doesn't finish while
-- you're inside: it shows a "clear the dungeon" step with the boss list and
-- tips, finishes when every boss is down or when you leave (back to your
-- route), and goes back to a quest's step if you pick the quest up.
-- Run from the repo root: lua5.1 tests/walkthrough_clear_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua",
    "StartAnywhere.lua", "Danger.lua", "Repeatable.lua", "Walkthrough.lua" })
local test, eq, fire, Engine, player = H.test, H.eq, H.fire, H.Engine, H.player
local onQuest, readyQuests, completedQuests = H.onQuest, H.readyQuests, H.completedQuests
local WT = Engine.Walkthrough
print("AetherGuide walkthrough: clear the dungeon")

local where = { inside = false, kind = "none", instanceId = nil }
IsInInstance = function() return where.inside, where.kind end
GetInstanceInfo = function() return "Dungeon", where.kind, 1, "Normal", 5, 0, false, where.instanceId end
InCombatLockdown = function() return false end
local combatLog
CombatLogGetCurrentEventInfo = function() return unpack(combatLog) end

local route = H.newGuide({
    H.at("ACCEPT", { questId = 701 }), H.at("TURNIN", { questId = 701 }),
})
local wt = {
    id = "pack_dc_dungeon_clear_test", title = "Deadmines walkthrough", kind = "walkthrough", pack = "dungeons_classes",
    faction = "Both", dungeon = "The Deadmines", instanceId = 36, mapIds = { 291 }, entrance = { zoneMapId = 1436, x = 42, y = 72 },
    bosses = { { name = "Rhahk'Zor", npcId = 644, where = "behind the first door" }, { name = "Edwin VanCleef", npcId = 639 } },
    tips = { { text = "Pull the casters around corners." } },
    steps = {
        { action = "COMPLETE", questId = 711, zoneMapId = 291, gameWaypoint = true, note = "Red Silk Bandanas." },
        { action = "TRAVEL", zoneMapId = 1436, x = 42, y = 72, radius = 40, optional = true, note = "The entrance is here." },
        { action = "COMPLETE", questId = 712, zoneMapId = 291, gameWaypoint = true, note = "The Defias Brotherhood." },
    },
}
assert(Engine:RegisterGuide(wt))

local completed = 0
Engine:RegisterCallback("GUIDE_COMPLETED", function(g) if g == wt then completed = completed + 1 end end)

local function enter()
    where.inside, where.kind, where.instanceId = true, "party", 36
    player.map = 291
    fire("PLAYER_ENTERING_WORLD")
end
local function leave()
    where.inside, where.kind, where.instanceId = false, "none", nil
    player.map = 1429
    fire("PLAYER_ENTERING_WORLD")
end
local function kill(npcId)
    combatLog = { 0, "UNIT_DIED", false, "", "", 0, 0, ("Creature-0-1-36-1-%d-0001"):format(npcId), "Boss" }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
end
local function fresh()
    for _, t in ipairs({ onQuest, readyQuests, completedQuests }) do for k in pairs(t) do t[k] = nil end end
    Engine.completedQuests = {}
    AetherGuideCharDB.guideProgress, AetherGuideCharDB.skippedSteps = {}, {}
    AetherGuideCharDB.unheldPassed, AetherGuideCharDB.walkthroughHold = nil, nil
    AetherGuideCharDB.walkthroughRuns, AetherGuideCharDB.walkthroughVisit = nil, nil
    completed = 0
    Engine:SelectGuide(route.id, 1)
end
local function shown() local s, i = Engine:GetActiveStep(); return s, i end
local function note(step, idx)
    local out = {}
    for _, p in ipairs(Engine.noteProviders or {}) do
        local ok, line = pcall(p.fn, step, wt, idx)
        if ok and line then out[#out + 1] = line end
    end
    return table.concat(out, "\n")
end

test("no quests of yours: inside, it shows the bosses instead of finishing", function()
    fresh()
    enter()
    eq(Engine:GetActiveGuide().id, wt.id, "switched in")
    local step, idx = shown()
    assert(step and step.walkthroughClear, "a clear-the-dungeon step, got " .. tostring(step and step.action))
    assert(step.note:find("Rhahk'Zor", 1, true) and step.note:find("behind the first door", 1, true), step.note)
    eq(completed, 0, "not completed")
    assert((AetherGuideCharDB.guideProgress[wt.id] or 0) <= #wt.steps, "progress not stored as finished")
    eq(WT:BossLine(wt) ~= nil, true, "the boss line is there")
    Engine:EvaluateProgress()
    eq(completed, 0, "still not completed after another look")
    assert(Engine:GetActiveStep().walkthroughClear, "still the clear step")
    if Engine.noteProviders then
        local text = note(step, idx)
        assert(text:find("Bosses left", 1, true), "boss line under the step: " .. text)
    end
end)

test("bosses tick off; the step names the next one; all down finishes it", function()
    fresh()
    enter()
    kill(644)
    local step = Engine:GetActiveStep()
    assert(step.walkthroughClear and step.note:find("Edwin VanCleef", 1, true), "next boss named: " .. tostring(step.note))
    eq(completed, 0, "one boss left")
    kill(639)
    eq(completed, 1, "finished when every boss is down")
    assert(AetherGuideCharDB.guideProgress[wt.id] > #wt.steps, "now stored as finished")
    leave()
end)

test("leaving goes back to your route without marking the walkthrough done", function()
    fresh()
    enter()
    assert(Engine:GetActiveStep().walkthroughClear, "held")
    leave()
    eq(Engine:GetActiveGuide().id, route.id, "back on the route")
    eq(completed, 0, "not completed")
    assert((AetherGuideCharDB.guideProgress[wt.id] or 0) <= #wt.steps, "not stored as finished")
    eq(WT:IsHeld(wt), false, "hold ended")
    enter()
    assert(Engine:GetActiveGuide().id == wt.id and Engine:GetActiveStep().walkthroughClear, "held again on coming back")
    leave()
end)

test("leaving a walkthrough you opened yourself finishes it", function()
    fresh()
    AetherGuideCharDB.activeGuideId = nil
    enter()
    AetherGuideCharDB.walkthroughReturn = nil
    leave()
    eq(completed, 1, "completed on leaving")
end)

test("picking up a quest later goes back to its step", function()
    fresh()
    enter()
    assert(Engine:GetActiveStep().walkthroughClear, "held")
    onQuest[712] = true
    Engine:EvaluateProgress()
    eq(select(2, Engine:GetActiveStep()), 3, "back at The Defias Brotherhood")
    eq(Engine:GetActiveStep().walkthroughClear, nil, "a real step")
    readyQuests[712] = true
    Engine:EvaluateProgress()
    assert(Engine:GetActiveStep().walkthroughClear, "then back to clearing the dungeon")
    onQuest[711] = true
    Engine:EvaluateProgress()
    eq(select(2, Engine:GetActiveStep()), 1, "an earlier step comes back too")
    leave()
end)

test("Skip on the clear step finishes the walkthrough", function()
    fresh()
    enter()
    Engine:SkipStep()
    eq(completed, 1, "done")
    leave()
end)

test("a walkthrough with steps left still waits on them", function()
    fresh()
    onQuest[711] = true
    enter()
    eq(select(2, Engine:GetActiveStep()), 1, "on the quest you have")
    eq(Engine:GetActiveStep().walkthroughClear, nil, "not the clear step")
    leave()
end)

H.done()
