-- Catch-up from any level (4.1): joining a route late or from another guide starts
-- where it fits your level, never past a quest in your log, and keeps you on the
-- kind of route you picked. Run from the repo root: lua5.1 tests/catch_up_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local onQuest, completed, player = H.onQuest, H.completedQuests, H.player
local SA = Engine.StartAnywhere
print("AetherGuide catch-up tests")

local function reset(level)
    for _, t in ipairs({ onQuest, completed, H.readyQuests }) do for k in pairs(t) do t[k] = nil end end
    Engine.completedQuests = {}
    AetherGuideCharDB.skippedSteps, AetherGuideCharDB.guideProgress = {}, {}
    AetherGuideCharDB.activeGuideId, AetherGuideCharDB.stepIndex, AetherGuideCharDB.startOffer = nil, 1, nil
    Engine.knownLevel = nil
    player.level, player.map, player.faction = level or 10, 1429, "Alliance"
    SA.askedThisSession = false
    Engine:HideRouteNotice()
end

local function questGuide(id, base, n, lo, hi, map, extra)
    local steps = {}
    for k = 1, n do
        local q = base + k
        steps[#steps + 1] = { action = "ACCEPT", questId = q, zoneMapId = map, x = 50, y = 50, minLevel = lo + math.floor((hi - lo) * (k - 1) / n) }
        steps[#steps + 1] = { action = "COMPLETE", questId = q, zoneMapId = map, x = 50, y = 50 }
        steps[#steps + 1] = { action = "TURNIN", questId = q, zoneMapId = map, x = 50, y = 50 }
    end
    local g = { id = id, title = id, category = "Complete Campaign (12-60)", faction = "Alliance", minLevel = lo, maxLevel = hi, steps = steps }
    for k, v in pairs(extra or {}) do g[k] = v end
    assert(Engine:RegisterGuide(g))
    return g
end

local B = questGuide("cu_b_12_20", 2000, 20, 12, 20, 1436, { nextGuideId = "cu_c_20_30" })
local C = questGuide("cu_c_20_30", 3000, 20, 20, 30, 1431)
-- A route you only get by picking it (its category isn't one the engine picks for you).
local NG1 = questGuide("cu_ng_20_30", 6000, 20, 20, 30, 1431, { category = "No-grind route (12-60)", nextGuideId = "cu_ng_30_40" })
local NG2 = questGuide("cu_ng_30_40", 7000, 20, 30, 40, 1440, { category = "No-grind route (12-60)" })
questGuide("cu_c2_30_40", 8000, 20, 30, 40, 1440)

test("expected levels in one pass match ExpectedLevel", function()
    reset(20)
    local all = SA:ExpectedLevels(C)
    for _, i in ipairs({ 1, 7, 30, 59, 60 }) do eq(all[i], SA:ExpectedLevel(C, i), "step " .. i) end
end)

test("joining late: steps well under your level are passed by", function()
    reset(28)
    local r = SA:Evaluate(C)
    assert(r.idx > 1, "starts part-way: " .. r.idx)
    assert(SA:ExpectedLevel(C, r.idx) > 28 - 6, "starts where the route fits")
    assert(SA:ExpectedLevel(C, r.idx - 1) <= 28 - 6, "not later than it needs")
    eq(r.passedBy, r.idx - 1, "counted")
    local said = table.concat(r.why, ", ")
    assert(said:find("under your level skipped", 1, true), said)
end)

test("a few levels over: nothing passed by (quests still give full XP)", function()
    reset(24)
    local r = SA:Evaluate(C)
    eq(r.idx, 1, "from the start")
    eq(r.passedBy, 0, "nothing passed by")
end)

test("a quest in your log keeps its steps: the start doesn't jump past them", function()
    reset(28)
    onQuest[3002] = true
    local r = SA:Evaluate(C)
    eq(r.idx, 5, "the objective of the quest you have")
end)

test("a guide wholly under your level isn't offered", function()
    reset(40)
    for _, r in ipairs(SA:Rank()) do assert(r.guide.id ~= "cu_b_12_20", "12-20 offered at 40") end
end)

test("on a route you picked: its next guide is weighed, and preferred", function()
    reset(33)
    Engine:SelectGuide("cu_ng_20_30")
    eq(Engine:GetActiveGuide().id, "cu_ng_20_30", "on the no-grind route")
    local s = SA:Suggest()
    eq(s.guide.id, "cu_ng_30_40", "the no-grind route's next part, not the campaign's")
    local said = table.concat(s.why, ", ")
    assert(said:find("the route you're on", 1, true), said)
end)

test("not on such a route: its guides aren't offered", function()
    reset(33)
    Engine:SelectGuide("cu_c_20_30")
    for _, r in ipairs(SA:Rank()) do assert(r.guide.category ~= "No-grind route (12-60)", "picked-only route offered") end
end)

H.done()
