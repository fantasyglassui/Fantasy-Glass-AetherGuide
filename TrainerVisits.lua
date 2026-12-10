-- AetherGuide/TrainerVisits.lua
-- "Trainer visits" (Quests settings, off by default): the steps that send you
-- to your class trainer for new spells. Off, those steps don't apply to you,
-- the same as a step for another race: the route, the step count, the
-- progress bar, the time left and the step list all go past them. On, they
-- show as before. Profession training (a TRAIN step with a profession, or the
-- profession guides' own steps) is never touched.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local TV = {}
Engine.TrainerVisits = TV
TV.KEY = "trainerVisits"

-- A visit to your class trainer: a TRAIN step that isn't for a profession.
function TV.IsTrainerVisit(step)
    return type(step) == "table" and step.action == "TRAIN" and step.profession == nil
end

function TV.Enabled()
    return Engine:GetSetting(TV.KEY) == true
end

-- True when the step is a trainer visit and trainer visits are off.
function TV.Hidden(step)
    return TV.IsTrainerVisit(step) and not TV.Enabled()
end

-- After the switch: steps came or went, so re-check the route.
function TV.Apply()
    if Engine.InvalidateApplicableIndices then Engine:InvalidateApplicableIndices() end
    local guide = Engine.GetActiveGuide and Engine:GetActiveGuide()
    if guide and Engine.RefreshPassedPoint then pcall(Engine.RefreshPassedPoint, Engine, guide) end
    if Engine.EvaluateProgress then pcall(Engine.EvaluateProgress, Engine) end
    if Engine.FireEvent then Engine:FireEvent("TRAINER_VISITS_CHANGED", TV.Enabled()) end
end

Engine:RegisterSetting({
    key = TV.KEY, section = "quests",
    label = "Trainer visits",
    tooltip = "Adds steps that send you to your class trainer for new spells. Off, the route goes past them and you train when it suits you.",
    default = false,
    onChange = function() TV.Apply() end,
})
