-- AetherGuide/TrainingCost.lua
-- Training gold forecast (4.0). Your class trainer lists the spells you'll
-- learn at later levels with their prices; every time you open it, the price
-- of each level's spells is saved (per class, for all your characters). Then
-- AetherGuide warns you when you're close to a training level and short of
-- the gold for it, and says what training costs on "train" steps.
-- Prices come only from trainers you've opened; nothing is guessed.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local TC = {}
Engine.TrainingCost = TC

Engine:RegisterSetting({
    key = "trainingForecast", section = "gear", default = true,
    label = "Training gold forecast",
    tooltip = "Warn when your next training is close and you don't have the gold for it. Prices are learned from your class trainer's list.",
})

local function Class()
    if not UnitClass then return nil end
    local _, class = UnitClass("player")
    return class
end

-- Saved prices: [class][level] = copper.
function TC:Costs(class)
    local all = G:Learned("training")
    class = class or Class()
    if not class then return {} end
    all[class] = all[class] or {}
    return all[class]
end

-- Read the trainer window. Returns how many levels were saved.
function TC:Record()
    if not (GetNumTrainerServices and GetTrainerServiceInfo and GetTrainerServiceCost and GetTrainerServiceLevelReq) then return 0 end
    if IsTradeskillTrainer and IsTradeskillTrainer() then return 0 end
    local sums = {}
    for i = 1, GetNumTrainerServices() or 0 do
        local _, _, category = GetTrainerServiceInfo(i)
        if category == "available" or category == "unavailable" then
            local level, cost = tonumber(GetTrainerServiceLevelReq(i)), tonumber(GetTrainerServiceCost(i))
            if level and level > 0 and cost and cost >= 0 then sums[level] = (sums[level] or 0) + cost end
        end
    end
    local costs, n = self:Costs(), 0
    for level, cost in pairs(sums) do costs[level] = cost; n = n + 1 end
    return n
end

-- The next level with saved training, from your level on: level, copper.
function TC:Next(level)
    level = level or (UnitLevel and UnitLevel("player")) or 1
    local best
    for l in pairs(self:Costs()) do
        if l > level and (not best or l < best) then best = l end
    end
    if best then return best, self:Costs()[best] end
end

-- The warning, or nil. Shown from one level before the training level.
function TC:Warning(level, money)
    level = level or (UnitLevel and UnitLevel("player")) or 1
    money = money or (GetMoney and GetMoney()) or 0
    local at, cost = self:Next(level)
    if not at or at - level > 1 or cost <= money then return nil end
    return L["Training at level %d costs about %s. You have %s."]:format(at, G.Money(cost), G.Money(money))
end

Engine:RegisterNoteLine("trainingForecast", function(step)
    if not Engine:GetSetting("trainingForecast") then return nil end
    local level = (UnitLevel and UnitLevel("player")) or 1
    local money = (GetMoney and GetMoney()) or 0
    if step and step.action == "TRAIN" then
        local cost = TC:Costs()[level]
        if cost and cost > 0 then
            local text = L["Training at level %d costs about %s."]:format(level, G.Money(cost))
            if cost > money then return Engine:ColorText("warning", text .. " " .. L["You have %s."]:format(G.Money(money))) end
            return text
        end
    end
    local w = TC:Warning(level, money)
    if w then return Engine:ColorText("warning", w) end
end, 9)

local events = AetherGuide:EventFrame("TrainingCost")
AetherGuide.SafeRegister(events, "TRAINER_SHOW")
AetherGuide.SafeRegister(events, "TRAINER_UPDATE")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
events:SetScript("OnEvent", Engine:Guard("trainingCost", function(_, event, arg1)
    if event == "PLAYER_LEVEL_UP" then
        if not Engine:GetSetting("trainingForecast") then return end
        local level = tonumber(arg1) or (UnitLevel and UnitLevel("player")) or 1
        local cost = TC:Costs()[level]
        local money = (GetMoney and GetMoney()) or 0
        if cost and cost > money then
            G.Say(L["training at level %d costs about %s and you have %s."]:format(level, G.Money(cost), G.Money(money)))
        end
    else
        TC:Record()
    end
end))

Engine:RegisterSlash("training", function()
    local level = (UnitLevel and UnitLevel("player")) or 1
    local costs, list = TC:Costs(), {}
    for l, c in pairs(costs) do if l >= level then list[#list + 1] = { l, c } end end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    if #list == 0 then return G.Say(L["no training prices yet. Open your class trainer once and they're saved."]) end
    G.Say(L["training ahead (you have %s):"]:format(G.Money((GetMoney and GetMoney()) or 0)))
    for i = 1, math.min(#list, 6) do
        G.Say(L["level %d: %s"]:format(list[i][1], G.Money(list[i][2])))
    end
end, L["what your next trainings cost, learned from your class trainer"])
