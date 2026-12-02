-- The "already passed" point only counts turn-ins that apply to this
-- character, with the engine's own RefreshPassedPoint and with the sturdier
-- one from StartAnywhere.lua; route choices are a registered step condition.
-- Run from the repo root: lua5.1 tests/passed_point_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide passed point")

local function guide()
    return H.newGuide({
        H.at("ACCEPT", { questId = 1 }), H.at("TURNIN", { questId = 1 }),
        H.at("ACCEPT", { questId = 2 }), H.at("TURNIN", { questId = 2 }),
        -- Another class's quest, and the other path's quest, both done far ahead.
        H.at("ACCEPT", { questId = 3, class = "MAGE" }), H.at("TURNIN", { questId = 3, class = "MAGE" }),
        H.at("ACCEPT", { questId = 4, choice = "west" }), H.at("TURNIN", { questId = 4, choice = "west" }),
        H.at("ACCEPT", { questId = 5 }), H.at("TURNIN", { questId = 5 }),
    })
end

test("route choices are a registered step condition", function()
    assert(type(Engine.stepConditions.choice) == "function", "choice")
    assert(type(Engine.stepConditions.profession) == "function", "profession")
    assert(type(Engine.stepConditions.rep) == "function", "rep")
end)

test("the engine's passed point ignores turn-ins that aren't for you", function()
    local g = guide()
    g.choices = { { group = "path", options = { { id = "east" }, { id = "west" } } } }
    H.completedQuests[1] = true
    H.completedQuests[3] = true
    H.completedQuests[4] = true
    Engine:RefreshPassedPoint(g)
    eq(Engine.passedPoint[g.id], 2, "only quest 1's turn-in counts")
end)

-- Now with StartAnywhere's sturdier version loaded on top.
assert(loadfile("SkipChain.lua"))("AetherGuide", {})
assert(loadfile("PerCharacter.lua"))("AetherGuide", {})
assert(loadfile("StartAnywhere.lua"))("AetherGuide", {})

test("the sturdier passed point ignores them too", function()
    local g = guide()
    g.choices = { { group = "path", options = { { id = "east" }, { id = "west" } } } }
    for q = 1, 5 do H.completedQuests[q] = nil end
    H.completedQuests[2] = true
    H.completedQuests[3] = true
    H.completedQuests[4] = true
    Engine:RefreshPassedPoint(g)
    eq(Engine.passedPoint[g.id], 4, "quest 2's turn-in, not the mage or west ones")
end)

H.done()
