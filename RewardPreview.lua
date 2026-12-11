-- AetherGuide/RewardPreview.lua
-- Reward preview on hover (4.0). Hovering a step (the "what's next" chips
-- under the tracker, or a step's pin on the world map) adds the quest's
-- rewards to the tooltip: from your quest log when you have the quest (exact),
-- otherwise the reward items AetherGuide's reward data lists for it (marked
-- as possibly different).
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local RP = {}
Engine.RewardPreview = RP

Engine:RegisterSetting({
    key = "rewardPreview", section = "quests", default = true,
    label = "Rewards when you hover a step",
    tooltip = "Hovering a step (the chips under the tracker or a pin on the world map) shows the quest's rewards.",
})

local function Names(ids)
    local out = {}
    for _, id in ipairs(ids) do out[#out + 1] = Engine:ItemName(id) end
    return table.concat(out, ", ")
end

-- From the quest log: { choices = {names}, items = {names}, money } or nil.
function RP:FromLog(qid)
    if not (GetQuestLogIndexByID and SelectQuestLogEntry and GetNumQuestLogChoices) then return nil end
    local idx = GetQuestLogIndexByID(qid)
    if not idx or idx <= 0 then return nil end
    local before = GetQuestLogSelection and GetQuestLogSelection()
    SelectQuestLogEntry(idx)
    local r = { choices = {}, items = {}, money = GetQuestLogRewardMoney and GetQuestLogRewardMoney() or 0 }
    for i = 1, GetNumQuestLogChoices() or 0 do
        local name, _, count = GetQuestLogChoiceInfo(i)
        if name then r.choices[#r.choices + 1] = (count and count > 1) and ("%s ×%d"):format(name, count) or name end
    end
    for i = 1, (GetNumQuestLogRewards and GetNumQuestLogRewards()) or 0 do
        local name, _, count = GetQuestLogRewardInfo(i)
        if name then r.items[#r.items + 1] = (count and count > 1) and ("%s ×%d"):format(name, count) or name end
    end
    if before then SelectQuestLogEntry(before) end
    return r
end

-- From AetherGuide's reward data: item ids, or nil.
function RP:FromData(qid)
    if not Engine.GuideRewardIndex and Engine.ReferenceWorld and not G.InCombat() then
        Engine.ReferenceWorld:Load("AetherGuide_Rewards")
    end
    local ids = Engine.GuideRewardIndex and Engine.GuideRewardIndex[qid]
    if ids and #ids > 0 then return ids end
end

-- Lines for a step's tooltip: { {text, r, g, b}, ... }.
function RP:Lines(step)
    if not Engine:GetSetting("rewardPreview") or type(step) ~= "table" or not step.questId or step.questId <= 0 then return {} end
    local out = {}
    local r = self:FromLog(step.questId)
    if r then
        if #r.choices > 0 then out[#out + 1] = { L["Choose one: %s"]:format(table.concat(r.choices, ", ")), 1, 0.82, 0 } end
        if #r.items > 0 then out[#out + 1] = { L["You get: %s"]:format(table.concat(r.items, ", ")), 1, 0.82, 0 } end
        if r.money and r.money > 0 then out[#out + 1] = { L["Money: %s"]:format(G.Money(r.money)), 1, 0.82, 0 } end
        if #out == 0 then out[1] = { L["No item or money reward."], 0.7, 0.7, 0.7 } end
        return RP.AddForecast(out, step.questId)
    end
    local ids = self:FromData(step.questId)
    if ids then
        out[1] = { L["Rewards (from our data, may differ): %s"]:format(Names(ids)), 0.8, 0.8, 0.6 }
    end
    return RP.AddForecast(out, step.questId)
end

-- 6.0: how the rewards compare with what you wear (QuestForecast.lua).
function RP.AddForecast(out, qid)
    local F = Engine.QuestForecast
    if #out == 0 or not (F and F.TooltipLines) then return out end
    local ok, lines = pcall(F.TooltipLines, F, qid)
    if ok then for _, l in ipairs(lines) do out[#out + 1] = l end end
    return out
end

function Engine:AddStepTooltip(tooltip, step)
    if not tooltip or not tooltip.AddLine then return end
    local ok, lines = pcall(RP.Lines, RP, step)
    if not ok then return self:ReportError("reward preview", lines) end
    for _, l in ipairs(lines) do tooltip:AddLine(l[1], l[2], l[3], l[4], true) end
    if #lines > 0 and tooltip.Show then tooltip:Show() end
end
