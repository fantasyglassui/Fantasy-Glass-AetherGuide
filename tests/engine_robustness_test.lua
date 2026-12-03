-- Engine robustness: where a step points, progress counted from the steps
-- that are for you, and picking or jumping to steps that don't exist or
-- don't apply.
-- Run from the repo root: lua5.1 tests/engine_robustness_test.lua
local H = dofile("tests/harness.lua")({ "Branches.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local player, completed, onQuest = H.player, H.completedQuests, H.onQuest
print("AetherGuide engine robustness tests")

-- Steps away from where the player stands, so travel stops don't tick off.
local function at(action, extra)
    local s = H.at(action, extra)
    if not (extra and extra.x) then s.x, s.y = 5, 5 end
    return s
end

local function reset()
    for _, t in ipairs({ completed, onQuest }) do for k in pairs(t) do t[k] = nil end end
    Engine.completedQuests = {}
    AetherGuideCharDB.skippedSteps, AetherGuideCharDB.guideProgress = {}, {}
    AetherGuideDB.smartOrder = false
    Engine.holdFocus = false
    player.class = "WARRIOR"
end

---------------------------------------------------------------------------
-- Where a step points
---------------------------------------------------------------------------
local function point(step)
    local m, x, y = Engine:GetStepPoint(step)
    return m, x, y
end
local function near(a, b) return a and math.abs(a - b) < 1e-9 end

test("route coordinates are percent by default", function()
    local m, x, y = point({ zoneMapId = 1429, x = 50, y = 25 })
    eq(m, 1429, "map"); assert(near(x, 0.5) and near(y, 0.25), ("got %s, %s"):format(tostring(x), tostring(y)))
end)

test("percent coordinates below 1 stay percent (0.5% is near the map edge)", function()
    local _, x, y = point({ zoneMapId = 1429, x = 0.5, y = 0.8 })
    assert(near(x, 0.005) and near(y, 0.008), ("got %s, %s"):format(tostring(x), tostring(y)))
end)

test("coordUnit = normalized takes 0-1 coordinates as they are", function()
    local _, x, y = point({ zoneMapId = 1429, x = 0.5, y = 0.25, coordUnit = "normalized" })
    assert(near(x, 0.5) and near(y, 0.25), ("got %s, %s"):format(tostring(x), tostring(y)))
end)

test("out-of-range, missing or unknown-unit coordinates point nowhere", function()
    eq(point({ zoneMapId = 1429, x = 150, y = 50 }), nil, "x over 100")
    eq(point({ zoneMapId = 1429, x = -1, y = 50 }), nil, "negative x")
    eq(point({ zoneMapId = 1429, x = 1.5, y = 0.5, coordUnit = "normalized" }), nil, "normalized over 1")
    eq(point({ zoneMapId = 1429, x = 50 }), nil, "no y")
    eq(point({ zoneMapId = 0, x = 50, y = 50 }), nil, "map 0")
    eq(point({ zoneMapId = 1429, x = 50, y = 50, coordUnit = "yards" }), nil, "unknown unit")
    eq(point({ zoneMapId = 1429, x = "fifty", y = 50 }), nil, "not a number")
end)

test("a game waypoint outside the map falls back to the step's own spot", function()
    local saved = C_QuestLog.GetNextWaypoint
    C_QuestLog.GetNextWaypoint = function() return 1429, 5, 0.5 end
    local m, x = point({ gameWaypoint = true, questId = 7, zoneMapId = 1430, x = 10, y = 10 })
    C_QuestLog.GetNextWaypoint = saved
    eq(m, 1430, "map"); assert(near(x, 0.1), "x " .. tostring(x))
end)

---------------------------------------------------------------------------
-- Progress counts only the steps that are for you
---------------------------------------------------------------------------
local function mixedGuide()
    return H.newGuide({
        at("TRAVEL"),                          -- 1
        at("TRAVEL", { class = "MAGE" }),      -- 2 not for a warrior
        at("TRAVEL", { class = "MAGE" }),      -- 3 not for a warrior
        at("TRAVEL"),                          -- 4
        at("TRAVEL"),                          -- 5
    })
end

test("progress is counted from the steps that apply to you", function()
    reset()
    local g = mixedGuide()
    AetherGuideCharDB.guideProgress[g.id] = 4          -- steps 1 (and 2, 3 not yours) done
    local done, total = Engine:GetApplicableProgress(g)
    eq(total, 3, "applicable steps"); eq(done, 1, "done")
    eq(Engine:GetGuideProgressPercent(g), 33, "percent")
end)

test("skipped steps ahead count as done; a finished guide is 100%", function()
    reset()
    local g = mixedGuide()
    AetherGuideCharDB.guideProgress[g.id] = 4
    AetherGuideCharDB.skippedSteps[g.id] = { [5] = true }
    local done = Engine:GetApplicableProgress(g)
    eq(done, 2, "done with the skip")
    AetherGuideCharDB.guideProgress[g.id] = #g.steps + 1
    eq(Engine:GetGuideProgressPercent(g), 100, "finished")
end)

test("a guide with no steps for you is 0%, not an error", function()
    reset()
    local g = H.newGuide({ at("TRAVEL", { class = "MAGE" }) })
    eq(Engine:GetGuideProgressPercent(g), 0, "percent")
    local list = Engine:GetApplicableIndices(mixedGuide())
    eq(table.concat(list, ","), "1,4,5", "applicable indices")
end)

---------------------------------------------------------------------------
-- Picking and jumping
---------------------------------------------------------------------------
test("picking a guide whose saved place is past the end shows it finished", function()
    reset()
    local g = H.newGuide({ at("TRAVEL"), at("TRAVEL") })
    AetherGuideCharDB.guideProgress[g.id] = 9
    assert(Engine:SelectGuide(g.id))
    local step, idx = Engine:GetActiveStep()
    eq(step, nil, "no step"); eq(idx, 3, "one past the end")
end)

test("picking a guide where no step after your place applies shows it finished", function()
    reset()
    local g = H.newGuide({ at("TRAVEL"), at("TRAVEL", { class = "MAGE" }), at("TRAVEL", { class = "MAGE" }) })
    AetherGuideCharDB.guideProgress[g.id] = 2
    Engine:SelectGuide(g.id)
    eq(H.activeIdx(), 4, "not stuck on another class's step")
end)

test("jumping to a fractional, text or negative step is clamped", function()
    reset()
    local g = H.newGuide({ at("TRAVEL"), at("TRAVEL"), at("TRAVEL") })
    Engine:SelectGuide(g.id, 1)
    assert(Engine:JumpToStep(2.7)); eq(H.activeIdx(), 2, "fraction")
    assert(Engine:JumpToStep("3")); eq(H.activeIdx(), 3, "text")
    assert(Engine:JumpToStep(-4)); eq(H.activeIdx(), 1, "negative")
    eq(Engine:JumpToStep(nil), false, "nothing")
end)

test("a finished guide doesn't re-check progress", function()
    reset()
    local g = H.newGuide({ at("TRAVEL") })
    AetherGuideCharDB.guideProgress[g.id] = 2
    local orig, calls = Engine.EvaluateProgress, 0
    Engine.EvaluateProgress = function(...) calls = calls + 1; return orig(...) end
    Engine:SelectGuide(g.id)
    Engine.EvaluateProgress = orig
    eq(calls, 0, "evaluations")
end)

test("step by step, a step that stopped applying to you is moved past", function()
    reset()
    local g = H.newGuide({ at("TRAVEL", { class = "WARRIOR" }), at("TRAVEL") })
    Engine:SelectGuide(g.id, 1)
    player.class = "MAGE"                              -- e.g. a route choice changed
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 2, "moved on")
end)

test("step by step, a skipped step in focus is moved past", function()
    reset()
    local g = H.newGuide({ at("TRAVEL"), at("TRAVEL") })
    Engine:SelectGuide(g.id, 1)
    AetherGuideCharDB.skippedSteps[g.id] = { [1] = true }
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 2, "moved on")
end)

test("a saved place past a shortened guide is brought back on login", function()
    reset()
    local g = H.newGuide({ at("TRAVEL"), at("TRAVEL") })
    AetherGuideCharDB.activeGuideId, AetherGuideCharDB.stepIndex = g.id, 40
    H.fire("PLAYER_LOGIN")
    eq(AetherGuideCharDB.stepIndex, 3, "one past the end")
end)

---------------------------------------------------------------------------
-- Pickups that wait for a profession skill
---------------------------------------------------------------------------
test("a pickup waiting for profession skill is 'wait'", function()
    reset()
    local B = Engine.Branches
    local origSkill = B.GetProfessionSkill
    B.GetProfessionSkill = function(_, name) return name == "Mining" and 40 or nil end
    local step = at("ACCEPT", { questId = 900, profession = "Mining", minSkill = 75 })
    eq(Engine:QuestAvailability(step), "wait", "pickup")
    eq(Engine:QuestAvailability(at("TRAIN", { profession = "Mining", minSkill = 75 })), "wait", "trainer")
    B.GetProfessionSkill = function() return 80 end
    eq(Engine:QuestAvailability(step), "ok", "skill reached")
    B.GetProfessionSkill = origSkill
end)

---------------------------------------------------------------------------
-- Zone suggestions
---------------------------------------------------------------------------
test("a zone's guide is found by its first step for you", function()
    reset()
    local g = H.newGuide({ at("TRAVEL", { class = "MAGE", zoneMapId = 9 }), at("TRAVEL", { zoneMapId = 4242 }) })
    g.faction = "Both"
    player.map = 4242
    local found = Engine:FindGuideForCurrentZone()
    player.map = 1429
    eq(found and found.id, g.id, "guide")
end)

test("dungeon quest guides are only followed on purpose", function()
    assert(Engine:IsSideGuide({ category = "Dungeon quests" }), "dungeon quests category")
    assert(not Engine:IsSideGuide({ category = "Complete Campaign (12-60)" }), "campaign")
end)

---------------------------------------------------------------------------
-- Quests taken for you
---------------------------------------------------------------------------
test("a pickup the route has closed off isn't taken for you", function()
    reset()
    local g = H.newGuide({ at("ACCEPT", { questId = 950, excl = { 951 } }), at("ACCEPT", { questId = 952 }) })
    Engine:SelectGuide(g.id, 1)
    onQuest[951] = true                                  -- took the other option
    eq(Engine:WantsToAccept(950), false, "closed off")
    eq(Engine:WantsToAccept(952), true, "open pickup")
end)

H.done()
