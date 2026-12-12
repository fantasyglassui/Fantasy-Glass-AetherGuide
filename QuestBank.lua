-- AetherGuide/QuestBank.lua
-- Quest banking (roadmap #118): finished quests whose hand-in is further
-- along the route are "banked" experience. Handed in together they can jump
-- you a level or two at the right moment, so this works out what the bank
-- is worth and says when it matters:
--
--   * On a level-up stop: when your banked quests already cover the levels
--     the stop asks for, so you can skip the grind and hand them in instead.
--   * Before a pickup you're too low for: when handing in the bank gets you
--     there.
--
-- /ag bank lists the banked quests, their XP and where the route hands them
-- in, and the level you'd be after handing them all in. Experience comes
-- from the game (the quest log's reward XP), so it is exact for your level.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local QB = {}
Engine.QuestBank = QB

QB.LOOKAHEAD = 40 -- steps looked at for a pickup you're too low for

Engine:RegisterSetting({
    key = "questBank", section = "quests", default = true,
    label = "Quest banking",
    tooltip = "Says when the finished quests you're carrying would level you enough to skip a level-up stop, or to take a quest you're too low for. /ag bank lists them.",
})

---------------------------------------------------------------------------
-- Pure helpers (tested)
---------------------------------------------------------------------------
local function XPFor(level)
    return Engine.Pace and Engine.Pace.XPForLevel and Engine.Pace.XPForLevel(level) or nil
end

-- Level and XP into it after gaining `gain` XP. maxXP is this level's total.
function QB.LevelAfter(level, xp, maxXP, gain, cap)
    cap = cap or 60
    xp = (xp or 0) + (gain or 0)
    local need = maxXP
    while level < cap do
        need = need or XPFor(level)
        if not need or need <= 0 or xp < need then break end
        xp, level, need = xp - need, level + 1, nil
    end
    return level, xp
end

-- Sum of banked XP. quests = { { id, xp }, ... }
function QB.Total(quests)
    local total = 0
    for _, q in ipairs(quests) do total = total + (tonumber(q.xp) or 0) end
    return total
end

---------------------------------------------------------------------------
-- The bank
---------------------------------------------------------------------------
local function RewardXP(id)
    if GetQuestLogRewardXP then
        local ok, xp = pcall(GetQuestLogRewardXP, id)
        if ok and tonumber(xp) then return tonumber(xp) end
    end
    return nil
end

local function LogQuestIds()
    local ids = {}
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
        if id then ids[#ids + 1] = id end
    end
    return ids
end
QB.LogQuestIds = LogQuestIds

-- Finished quests whose route hand-in is at or after the current step.
-- { { id, xp, idx, step }, ... } in route order.
function QB:Banked()
    local _, cur = Engine:GetActiveStep()
    cur = cur or 1
    local out = {}
    for _, id in ipairs(LogQuestIds()) do
        local ready = C_QuestLog and C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(id)
        if ready then
            local step, idx = Engine:GetRouteQuestStep(id, "TURNIN")
            if step and idx and idx >= cur then
                out[#out + 1] = { id = id, xp = RewardXP(id) or 0, idx = idx, step = step }
            end
        end
    end
    table.sort(out, function(a, b) return a.idx < b.idx end)
    return out
end

local function Player()
    local level = UnitLevel and UnitLevel("player") or 1
    return level, UnitXP and AetherGuide.Plain(UnitXP("player")) or 0, UnitXPMax and AetherGuide.Plain(UnitXPMax("player")) or 0
end

-- The first pickup ahead that needs a higher level than yours: idx, step.
local function NextGatedPickup(guide, from, level)
    for _, i in ipairs(Engine:GetUpcomingSteps(guide, from, QB.LOOKAHEAD, QB.LOOKAHEAD * 2)) do
        local s = guide.steps[i]
        if s.action == "ACCEPT" and (tonumber(s.minLevel) or 0) > level then return i, s end
    end
    return nil
end

function QB:Line(step, guide, idx)
    if not Engine:GetSetting("questBank") or not step or not guide then return nil end
    local level, xp, maxXP = Player()
    if level >= 60 or maxXP <= 0 then return nil end
    local bank = self:Banked()
    if #bank == 0 then return nil end
    local total = QB.Total(bank)
    if total <= 0 then return nil end
    local after = QB.LevelAfter(level, xp, maxXP, total)
    local green = AetherGuide:ThemeText("|cffb6e3a1")
    if step.action == "GRIND" and tonumber(step.level) and level < step.level then
        if after >= step.level then
            return green .. (L["Your %d finished quests (%s XP) take you to level %d when you hand them in: you can skip this stop."])
                :format(#bank, Engine.Pace.FormatXP(total), after) .. "|r"
        end
        return nil
    end
    local _, gated = NextGatedPickup(guide, idx or 1, level)
    if gated and after >= gated.minLevel and after > level then
        local name = Engine:QuestTitle(gated.questId) or L["the next quest"]
        return green .. (L["Hand in your %d finished quests first: they take you to level %d, enough for %s."])
            :format(#bank, after, name) .. "|r"
    end
    return nil
end
Engine:RegisterNoteLine("questBank", function(step, guide, idx) return QB:Line(step, guide, idx) end, 42)

---------------------------------------------------------------------------
-- /ag bank
---------------------------------------------------------------------------
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSlash("bank", function()
    local bank = QB:Banked()
    if #bank == 0 then return Say(L["no finished quests waiting for a later hand-in on your route."]) end
    local level, xp, maxXP = Player()
    local total = QB.Total(bank)
    Say((L["%d finished quests banked, %s XP:"]):format(#bank, Engine.Pace.FormatXP(total)))
    for _, q in ipairs(bank) do
        local where = Engine.GetStepWhere and Engine:GetStepWhere(q.step)
        local zone = where and where.zone and (" (" .. where.zone .. ")") or ""
        AetherGuide.Out(("  %s: %s XP, %s"):format(Engine:QuestTitle(q.id) or ("#" .. q.id),
            Engine.Pace.FormatXP(q.xp), (L["handed in at step %d%s"]):format(q.idx, zone)))
    end
    if maxXP > 0 and level < 60 then
        local after, left = QB.LevelAfter(level, xp, maxXP, total)
        local need = XPFor(after)
        local pct = need and need > 0 and math.floor(left * 100 / need) or 0
        AetherGuide.Out("  " .. (L["After handing them all in: level %d and %d%% of the way to %d."]):format(after, pct, after + 1))
    end
end, L["finished quests you're carrying for a later hand-in, and the level they'd take you to"])
