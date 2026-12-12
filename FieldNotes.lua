-- AetherGuide/FieldNotes.lua
-- Small notes while you're out questing (roadmap, 4.0):
--   * Hand-in preview: XP your finished quests will give once handed in.
--   * Running low warning: food, water or ammo down to a quarter of the
--     amounts you set for shopping stops (/ag shop).
-- Each has its own setting.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local F = {}
Engine.FieldNotes = F

F.LOW_SHARE = 0.25      -- warn below this share of the shopping target

Engine:RegisterSetting({
    key = "handInPreview", section = "quests", default = true,
    label = "XP waiting to be handed in",
    tooltip = "Under the step, how much experience your finished quests will give once you hand them in.",
})
Engine:RegisterSetting({
    key = "runningLow", section = "gear", default = true,
    label = "Warn when supplies run low",
    tooltip = "Under the step, a warning when food, water or ammo drops to a quarter of the amounts set for shopping stops.",
})

---------------------------------------------------------------------------
-- Pure helpers (tested)
---------------------------------------------------------------------------
-- Sum of XP over finished quests. quests = { { id, ready, xp }, ... }
function F.ReadyXP(quests)
    local total, n = 0, 0
    for _, q in ipairs(quests) do
        if q.ready and (tonumber(q.xp) or 0) > 0 then
            total, n = total + q.xp, n + 1
        end
    end
    return total, n
end

-- Kinds that are below their share of the target. have/targets/wants by kind.
function F.LowKinds(have, targets, wants)
    local out = {}
    for _, kind in ipairs({ "food", "water", "ammo" }) do
        local target = tonumber(targets[kind]) or 0
        if wants[kind] and target > 0 and (have[kind] or 0) < target * F.LOW_SHARE then
            out[#out + 1] = kind
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Hand-in preview
---------------------------------------------------------------------------
local function QuestXP(id)
    if GetQuestLogRewardXP then
        local ok, xp = pcall(GetQuestLogRewardXP, id)
        if ok and tonumber(xp) then return tonumber(xp) end
    end
    return nil
end

function F:FinishedQuests()
    local list = {}
    local num = C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries()
        or (GetNumQuestLogEntries and GetNumQuestLogEntries()) or 0
    for i = 1, num do
        local id
        if C_QuestLog and C_QuestLog.GetInfo then
            local info = C_QuestLog.GetInfo(i)
            id = info and not info.isHeader and info.questID
        elseif GetQuestLogTitle then
            local _, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
            id = not isHeader and questID
        end
        if id then
            local ready = C_QuestLog and C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(id)
            list[#list + 1] = { id = id, ready = ready, xp = ready and QuestXP(id) or nil }
        end
    end
    return list
end

function F:HandInLine()
    if not Engine:GetSetting("handInPreview") then return nil end
    if (UnitLevel and UnitLevel("player") or 0) >= 60 then return nil end
    local xp, n = F.ReadyXP(self:FinishedQuests())
    if n == 0 then return nil end
    local text = n == 1 and L["1 finished quest is worth %s XP when you hand it in."]
        or (L["%d finished quests are worth %s XP when you hand them in."]):format(n, "%s")
    local fmt = Engine.Pace and Engine.Pace.FormatXP or tostring
    local pct = ""
    local max = UnitXPMax and AetherGuide.Plain(UnitXPMax("player"))
    if tonumber(max) and max > 0 then pct = (L[" (%d%% of a level)"]):format(math.floor(xp * 100 / max + 0.5)) end
    return AetherGuide:ThemeText("|cffb6e3a1") .. text:format(fmt(xp)) .. pct .. "|r"
end

---------------------------------------------------------------------------
-- Running low
---------------------------------------------------------------------------
local KIND_NAMES = { food = L["food"], water = L["water"], ammo = L["ammo"] }

function F:LowLine()
    local Shop = Engine.Shopping
    if not Engine:GetSetting("runningLow") or not Shop then return nil end
    local targets = Shop:Targets()
    local ammoKind = Shop:AmmoKind()
    local have, wants = {}, {}
    for _, kind in ipairs({ "food", "water", "ammo" }) do
        wants[kind] = Shop:Wants(kind)
        if wants[kind] then have[kind] = Shop:Have(kind, ammoKind) end
    end
    local low = F.LowKinds(have, targets, wants)
    if #low == 0 then return nil end
    local names = {}
    for _, k in ipairs(low) do names[#names + 1] = (L["%s (%d left)"]):format(KIND_NAMES[k], have[k] or 0) end
    return AetherGuide:ThemeText(L["|cffffd966Running low:|r %s. Stock up at the next vendor."]):format(table.concat(names, ", "))
end

Engine:RegisterNoteLine("handInPreview", function() return F:HandInLine() end, 40)
Engine:RegisterNoteLine("runningLow", function() return F:LowLine() end, 55)
