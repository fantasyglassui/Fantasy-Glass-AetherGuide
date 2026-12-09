-- AetherGuide/QuestSummary.lua
-- One-line quest summary (4.0): "Kill 7 more Kobold Vermin, north of where
-- you got the quest." built from the quest's objectives in your quest log
-- (in your language, with what's left) and where the step is compared with
-- the step that gave you the quest. Shown under "do the quest" steps.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local QS = {}
Engine.QuestSummary = QS

Engine:RegisterSetting({
    key = "questSummary", section = "quests", default = true,
    label = "One-line quest summary",
    tooltip = "Under a quest's steps, say in one line what's left to do and which way it is, like \"Kill 7 more Kobold Vermin, north of where you got the quest\".",
})

QS.FAR = 120 -- yards: closer than this, the direction isn't worth saying

-- An objective's name without the count the game puts in its text.
function QS.Name(text)
    text = tostring(text or "")
        :gsub("^%s*%d+%s*/%s*%d+%s+", "")
        :gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
        :gsub("%s+[Ss]lain$", ""):gsub("%s+[Kk]illed$", "")
        :gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

-- One objective in a few words, or nil when it's done.
function QS.Part(obj)
    if type(obj) ~= "table" or obj.finished then return nil end
    local name = QS.Name(obj.text)
    if name == "" then return nil end
    local need, have = tonumber(obj.numRequired) or 0, tonumber(obj.numFulfilled) or 0
    local left = need - have
    if obj.type == "monster" and left > 0 then
        return (have > 0 and L["kill %d more %s"] or L["kill %d %s"]):format(left, name)
    elseif obj.type == "item" and left > 0 then
        return (have > 0 and L["collect %d more %s"] or L["collect %d %s"]):format(left, name)
    elseif obj.type == "object" then
        return L["use %s"]:format(name)
    end
    return name
end

-- "a, b and c", first letter up.
local function Join(parts)
    local text
    if #parts == 1 then text = parts[1]
    else text = table.concat(parts, ", ", 1, #parts - 1) .. " " .. L["and"] .. " " .. parts[#parts] end
    return text:sub(1, 1):upper() .. text:sub(2)
end

-- The step in the guide that gives you this quest.
local function AcceptStep(guide, qid)
    if type(guide) ~= "table" or not guide.steps then return nil end
    for _, s in ipairs(guide.steps) do
        if s.action == "ACCEPT" and s.questId == qid then return s end
    end
end

-- Which way the step is from where you got the quest, or nil.
function QS:Direction(step, guide)
    local from = AcceptStep(guide, step.questId)
    if not from then return nil end
    local m1, x1, y1 = Engine:GetStepPoint(from)
    local m2, x2, y2 = Engine:GetStepPoint(step)
    if not m1 or m1 ~= m2 then return nil end
    local yards = G.Yards(G.World(m1, x1, y1), G.World(m2, x2, y2))
    if not yards or yards < self.FAR then return nil end
    return G.Compass(x1, y1, x2, y2)
end

-- The summary for a step, or nil when the quest isn't in your log.
function QS:For(step, guide)
    if type(step) ~= "table" or not step.questId or step.questId <= 0 then return nil end
    if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
    local ok, objectives = pcall(C_QuestLog.GetQuestObjectives, step.questId)
    if not ok or type(objectives) ~= "table" or #objectives == 0 then return nil end
    local parts = {}
    for _, obj in ipairs(objectives) do
        local p = QS.Part(obj)
        if p then parts[#parts + 1] = p end
    end
    if #parts == 0 then return nil end
    local text = Join(parts)
    local dir = self:Direction(step, guide)
    if dir then text = text .. ", " .. L["%s of where you got the quest"]:format(dir) end
    return text .. "."
end

Engine:RegisterNoteLine("questSummary", function(step, guide)
    if not Engine:GetSetting("questSummary") or not step or step.action ~= "COMPLETE" then return nil end
    return QS:For(step, guide)
end, 3)
