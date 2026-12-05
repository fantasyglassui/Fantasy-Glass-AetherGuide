-- Hardcore companion: risk rating ahead and close calls.
-- Run from the repo root: lua5.1 tests/hardcore_companion_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "HardcoreCompanion.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local HC = Engine.HardcoreCompanion
print("AetherGuide hardcore companion")

test("step risk points", function()
    eq((HC.StepRisk({}, 20, nil)), 0, "plain step")
    eq((HC.StepRisk({ warn = "Ogres" }, 20, nil)), 3, "warned")
    eq((HC.StepRisk({ groupSize = 3 }, 20, nil)), 2, "group")
    eq((HC.StepRisk({}, 20, { maxLevel = 25 })), 2, "monsters 5 over")
    eq((HC.StepRisk({}, 20, { maxLevel = 21 })), 0, "monsters close to your level")
end)

test("ratings", function()
    eq(HC.Rating(0), "low", "low"); eq(HC.Rating(8), "medium", "medium"); eq(HC.Rating(20), "high", "high")
end)

test("the route ahead is rated and the worst step named", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 1 }), H.at("COMPLETE", { questId = 1, warn = "Elite ogre camp", groupSize = 3 }),
        H.at("TURNIN", { questId = 1 }) })
    local rating, total, worst = HC:Rate(g, 1)
    eq(total, 5, "warn 3 + group 2"); eq(rating, "low", "still low"); eq(worst, 2, "step 2")
end)

test("a close call is noted once you're safe again", function()
    local s, done = HC.Watch(nil, 0.15, { zone = "Duskwood" })
    eq(done, nil, "not yet"); eq(s.zone, "Duskwood", "remembered where")
    s, done = HC.Watch(s, 0.3, { zone = "elsewhere" })
    eq(done, nil, "still low-ish")
    s, done = HC.Watch(s, 0.6, nil)
    eq(s, nil, "safe"); eq(done.zone, "Duskwood", "the close call")
end)

test("health events log it", function()
    local hp = 100
    UnitHealth = function() return hp end
    UnitHealthMax = function() return 100 end
    UnitIsDeadOrGhost = function() return false end
    GetRealZoneText = function() return "Westfall" end
    hp = 10; HC:OnHealth()
    hp = 80; HC:OnHealth()
    eq(#AetherGuideCharDB.closeCalls, 1, "one")
    eq(AetherGuideCharDB.closeCalls[1].zone, "Westfall", "where")
    assert(pcall(Engine.slashCommands.closecalls.fn, ""), "/ag closecalls runs")
    assert(pcall(Engine.slashCommands.risk.fn, ""), "/ag risk runs")
end)

H.done()
