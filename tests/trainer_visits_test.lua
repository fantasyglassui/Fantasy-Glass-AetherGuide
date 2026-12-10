-- "Trainer visits" (TrainerVisits.lua): off by default, class trainer steps
-- don't apply, so the route, the step count and progress go past them; on,
-- they're back. Profession training is never touched.
-- Run from the repo root: lua5.1 tests/trainer_visits_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "SkipChain.lua", "Why.lua", "TrainerVisits.lua" })
local test, eq, fire, Engine, at = H.test, H.eq, H.fire, H.Engine, H.at
local TV = Engine.TrainerVisits
print("AetherGuide trainer visits")

local function route()
    return H.newGuide({
        at("ACCEPT", { questId = 501 }),
        at("TRAIN", { class = "WARRIOR" }),
        at("TRAIN", { class = "MAGE" }),
        at("TRAIN", { profession = "Mining" }),
        at("ACCEPT", { questId = 502 }),
    })
end

local function count(g)
    local _, total = Engine:GetApplicableProgress(g, 1)
    return total
end

test("off by default, in the Quests section", function()
    AetherGuideDB.trainerVisits = nil
    eq(Engine:GetSetting("trainerVisits"), false, "default off")
    local def
    for _, d in ipairs(Engine.settingDefs) do if d.key == "trainerVisits" then def = d end end
    assert(def, "registered")
    eq(def.section, "quests", "section")
    eq(def.label, "Trainer visits", "label")
end)

test("off: class trainer steps don't apply, profession training does", function()
    AetherGuideDB.trainerVisits = nil
    local g = route()
    eq(Engine:IsStepApplicable(g.steps[2]), false, "own class trainer skipped")
    eq(Engine:IsStepApplicable(g.steps[3]), false, "other class still skipped")
    eq(Engine:IsStepApplicable(g.steps[4]), true, "profession training kept")
    eq(count(g), 3, "two accepts and the profession step")
    eq(Engine:FindApplicableStep(g, 2, 1), 4, "the route goes past the trainer")
end)

test("off: the route flows past the trainer", function()
    AetherGuideDB.trainerVisits = nil
    local g = H.newGuide({ at("ACCEPT", { questId = 511 }), at("TRAIN"), at("ACCEPT", { questId = 512 }) })
    Engine:SelectGuide(g.id, 1)
    H.onQuest[511] = true
    fire("QUEST_ACCEPTED", 1, 511)
    fire("QUEST_LOG_UPDATE")
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 3, "straight to the next quest")
    H.onQuest[511] = nil
end)

test("on: the trainer steps are back and counted", function()
    Engine:SetSetting("trainerVisits", true)
    local g = route()
    eq(Engine:IsStepApplicable(g.steps[2]), true, "own class trainer")
    eq(Engine:IsStepApplicable(g.steps[3]), false, "other class still filtered")
    eq(count(g), 4, "trainer counted")
    eq(Engine:FindApplicableStep(g, 2, 1), 2, "stops at the trainer")
    local g2 = H.newGuide({ at("TRAIN"), at("ACCEPT", { questId = 521 }) })
    Engine:SelectGuide(g2.id, 1)
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 1, "waits at the trainer")
    fire("TRAINER_CLOSED")
    eq(H.activeIdx(), 2, "done when the trainer window closes")
end)

test("switching updates cached step counts both ways", function()
    Engine:SetSetting("trainerVisits", true)
    local g = route()
    eq(count(g), 4, "on")
    Engine:SetSetting("trainerVisits", false)
    eq(count(g), 3, "off")
    Engine:SetSetting("trainerVisits", true)
    eq(count(g), 4, "on again")
    Engine:SetSetting("trainerVisits", false)
end)

test("turning it off moves you off a trainer step you're on", function()
    Engine:SetSetting("trainerVisits", true)
    local g = H.newGuide({ at("TRAIN"), at("ACCEPT", { questId = 531 }) })
    Engine:SelectGuide(g.id, 1)
    eq(H.activeIdx(), 1, "at the trainer")
    Engine:SetSetting("trainerVisits", false)
    eq(H.activeIdx(), 2, "moved on")
end)

test("turning it on doesn't send you back to a trainer you've passed", function()
    AetherGuideDB.trainerVisits = nil
    local g = H.newGuide({ at("ACCEPT", { questId = 541 }), at("TRAIN"), at("ACCEPT", { questId = 542 }), at("ACCEPT", { questId = 543 }) })
    Engine:SelectGuide(g.id, 1)
    for _, q in ipairs({ 541, 542 }) do
        H.onQuest[q] = true
        fire("QUEST_ACCEPTED", 1, q)
    end
    fire("QUEST_LOG_UPDATE")
    Engine:EvaluateProgress()
    eq(H.activeIdx(), 4, "two quests taken")
    Engine:SetSetting("trainerVisits", true)
    eq(H.activeIdx(), 4, "stays put")
    Engine:SetSetting("trainerVisits", false)
    H.onQuest[541], H.onQuest[542] = nil, nil
end)

test("why: says trainer visits are off", function()
    AetherGuideDB.trainerVisits = nil
    local g = route()
    local done, reasons = Engine.Why:Explain(g, 2)
    eq(done, true, "done")
    assert((reasons[1] or ""):find("Trainer visits are off", 1, true), tostring(reasons[1]))
    eq(TV.IsTrainerVisit(g.steps[4]), false, "profession training isn't a visit")
end)

H.done()
