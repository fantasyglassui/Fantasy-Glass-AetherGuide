-- Danger score per step: low, medium or high from the data.
-- Run from the repo root: lua5.1 tests/step_danger_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Danger.lua", "StepDanger.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SD = Engine.StepDanger
print("AetherGuide danger score per step")

test("points and reasons", function()
    eq((SD.Score({}, 20, nil)), 0, "nothing known")
    eq((SD.Score({}, 20, { maxLevel = 21 })), 1, "a level over you")
    eq((SD.Score({}, 20, { maxLevel = 24 })), 3, "well over you")
    eq((SD.Score({}, 20, { maxLevel = 20, elite = true })), 3, "elites")
    local p, why = SD.Score({ groupSize = 3, warn = "Ogres patrol here." }, 20, { maxLevel = 25, elite = true })
    eq(p, 10, "all of it"); eq(#why, 4, "four reasons")
end)

test("ratings", function()
    eq(SD.Rating(0), "low", "low"); eq(SD.Rating(2), "medium", "medium"); eq(SD.Rating(6), "high", "high")
end)

test("the line shows medium and high only", function()
    local risks = { [10] = { maxLevel = 30, elite = true }, [11] = { maxLevel = 10 } }
    Engine.ReferenceWorld = { Risk = function(_, q) return risks[q] end, risks = risks }
    H.player.level = 20
    local line = SD:Line({ questId = 10 })
    assert(line and line:find("high", 1, true) and line:find("elite monsters", 1, true), tostring(line))
    eq(SD:Line({ questId = 11 }), nil, "low isn't shown")
    Engine:SetSetting("stepDanger", false)
    eq(SD:Line({ questId = 10 }), nil, "off")
    Engine:SetSetting("stepDanger", true)
end)

test("other features add reasons", function()
    SD:AddSource(function(step) if step.patrolTest then return 2, "a patrol" end end)
    local p, why = SD.Score({ patrolTest = true }, 20, nil)
    eq(p, 2, "points"); eq(why[1], "a patrol", "reason")
end)

H.done()
