-- A quest that appears in two route choices: steps for the path you didn't
-- pick must not hold up the one you're on.
-- Run from the repo root: lua5.1 tests/choice_quest_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
print("AetherGuide choice quest tests")

test("an optional quest in two choices: the other path's pickup doesn't hold you", function()
    local steps = { at("ACCEPT", { questId = 700 }) }
    local function add(s) steps[#steps + 1] = s; return #steps end
    add(at("ACCEPT", { questId = 701, choice = "west", optional = true }))
    add(at("COMPLETE", { questId = 701, choice = "west", optional = true }))
    add(at("TURNIN", { questId = 701, choice = "west", optional = true }))
    -- A long west-only stretch, longer than the engine's look-ahead.
    for i = 1, 50 do add(at("ACCEPT", { questId = 800 + i, choice = "west" })) end
    add(at("ACCEPT", { questId = 701, choice = "east", optional = true }))
    local eastObjective = add(at("COMPLETE", { questId = 701, choice = "east", optional = true }))
    local eastTurnin = add(at("TURNIN", { questId = 701, choice = "east", optional = true }))
    add(at("ACCEPT", { questId = 702, choice = "east" }))
    add(at("TURNIN", { questId = 702, choice = "east" }))
    local g = H.newGuide(steps)
    g.choices = { { group = "stage", text = "Where to go", options = { { id = "west", text = "West" }, { id = "east", text = "East" } } } }
    Engine:SelectGuide(g.id, 1)
    Engine.Branches:SetChoice(g, "stage", "east")
    -- You took 700 and moved on to the later east quest 702, leaving the optional 701.
    H.onQuest[700], H.onQuest[702] = true, true
    eq(Engine.IsStepDone(Engine, g, eastObjective), true, "objective of the optional quest you passed is passed")
    eq(Engine.IsStepDone(Engine, g, eastTurnin), true, "its turn-in is passed")
    -- Before moving on, the east pickup is still ahead: the objective waits for it.
    H.onQuest[702] = nil
    eq(Engine.IsStepDone(Engine, g, eastObjective), false, "still available: not passed")
    H.onQuest[700] = nil
end)

H.done()
