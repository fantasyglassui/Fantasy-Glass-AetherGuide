-- AetherGuide/StepIcons.lua
-- Step text icons (4.5): a small icon before what a step asks of you, so you
-- can tell at a glance whether to kill, loot, talk or use something. The
-- tracker's objectives get kill (a creature), loot (an item) or use (an
-- object in the world); the "what's next" chips get talk for steps where
-- you pick up or hand in a quest. The kind comes from the game's own
-- objective type, so nothing is guessed. With "Words instead of icons" on,
-- the word shows instead ("[Kill] ").
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local SI = {}
Engine.StepIcons = SI

SI.SIZE = 12
-- The game's objective type -> our icon.
SI.KIND = { monster = "kill", item = "loot", object = "use" }
-- Step actions where you talk to someone.
SI.TALK = { ACCEPT = true, TURNIN = true, HANDIN = true }

Engine:RegisterSetting({
    key = "stepIcons", section = "display", default = true,
    label = "Step text icons",
    tooltip = "A small icon before each objective and upcoming step: kill, loot, talk or use.",
    onChange = function() if Engine.RefreshObjectives then Engine.RefreshObjectives() end end,
})

function SI:On() return Engine:GetSetting("stepIcons") ~= false end

-- The icon's name for an objective, or nil. Pure.
function SI.ForObjective(obj)
    if type(obj) ~= "table" then return nil end
    return SI.KIND[Engine.Plain(obj.type) or ""]
end

local function Markup(name)
    if not name then return "" end
    return Engine.Icons:Markup(name, SI.SIZE, 0)
end

-- Inline icon (or word) for an objective, "" when there's none or it's off.
function SI:Prefix(obj)
    if not self:On() then return "" end
    return Markup(SI.ForObjective(obj))
end

-- The icon's name for a whole step, or nil: talk for pickups and hand-ins,
-- use when the step's item has to be used, else the first unfinished
-- objective's kind when the quest is in your log.
function SI.NameForStep(step)
    if type(step) ~= "table" then return nil end
    if SI.TALK[step.action] then return "talk" end
    local util = Engine.GetStepUtilityInfo and Engine:GetStepUtilityInfo(step)
    if util and util.kind == "ITEM" then return "use" end
    if step.action == "COMPLETE" and step.questId and C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, list = pcall(C_QuestLog.GetQuestObjectives, step.questId)
        for _, obj in ipairs(ok and type(list) == "table" and list or {}) do
            if not obj.finished then return SI.ForObjective(obj) end
        end
    end
    return nil
end

function SI:ForStep(step)
    if not self:On() then return "" end
    return Markup(SI.NameForStep(step))
end
