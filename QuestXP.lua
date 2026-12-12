-- AetherGuide/QuestXP.lua
-- Quest experience forecasting (7.0, 7015): how much experience the next
-- hand-ins on your route give, and the level they take you to.
--
-- Each quest's experience comes from your own hand-ins (QuestRate.lua keeps
-- what each quest gave and your level then, for the account): it's turned
-- into the quest's full amount with the game's rule for quests below your
-- level (full up to 5 levels under you, then 80%, 60%, 40%, 20% and 10%),
-- then back into what it gives at your level now. A quest you haven't
-- handed in is estimated from your hand-ins of quests of about the same
-- level, and says so. A quest neither covers is counted as unknown.
--   /ag xprate next [steps]   the forecast for the next steps (default 60)
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QXP = {}
E.QuestXP = QXP

QXP.STEPS = 60       -- route steps the forecast looks at
QXP.NEAR = 2         -- quest levels either side that count as "about the same"
QXP.MIN_SAMPLES = 3  -- hand-ins needed before an estimate is made
QXP.MAX_LEVEL = 60

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end

---------------------------------------------------------------------------
-- The arithmetic (pure)
---------------------------------------------------------------------------

-- The share of a quest's experience you get, by how many levels the quest
-- is under you. Pure.
function QXP.Factor(diff)
    diff = tonumber(diff) or 0
    if diff <= 5 then return 1 end
    if diff == 6 then return 0.8 end
    if diff == 7 then return 0.6 end
    if diff == 8 then return 0.4 end
    if diff == 9 then return 0.2 end
    return 0.1
end

-- A quest's full amount from one hand-in: rec = { xp, level (yours then) }. Pure.
function QXP.Base(rec, questLevel)
    if type(rec) ~= "table" or not tonumber(rec.xp) then return nil end
    local f = (questLevel and rec.level) and QXP.Factor(rec.level - questLevel) or 1
    return tonumber(rec.xp) / f
end

-- The middle full amount of your hand-ins of quests within NEAR levels of
-- questLevel, or nil with too few. data = QuestRate's records; levelOf(q)
-- gives a quest's level. Pure on its inputs.
function QXP.Usual(data, questLevel, levelOf)
    if not questLevel then return nil end
    local list = {}
    for q, rec in pairs(data or {}) do
        local ql = levelOf(q)
        if ql and math.abs(ql - questLevel) <= QXP.NEAR then
            local b = QXP.Base(rec, ql)
            if b then list[#list + 1] = b end
        end
    end
    if #list < QXP.MIN_SAMPLES then return nil end
    table.sort(list)
    local n = #list
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- What a quest gives at your level: xp, how ("learned", "estimate") or nil. Pure.
function QXP.Estimate(q, level, data, levelOf)
    local ql = levelOf(q)
    local rec = data and data[q]
    local base, how = QXP.Base(rec, ql), "learned"
    if not base then base, how = QXP.Usual(data, ql, levelOf), "estimate" end
    if not base then return nil end
    local f = ql and QXP.Factor(level - ql) or 1
    return math.floor(base * f + 0.5), how
end

-- Plays the hand-ins forward. quests = { ids in order }; start = { level,
-- xp, max }; estimate(q, level) -> xp, how; xpFor(level) -> xp a level
-- takes. Returns { total, learned, estimated, unknown, level, xp, max,
-- rows = { { quest, xp, how, level } } }. Pure.
function QXP.Forecast(quests, start, estimate, xpFor)
    local level, xp, max = start.level, start.xp or 0, start.max
    local out = { total = 0, learned = 0, estimated = 0, unknown = 0, rows = {} }
    for _, q in ipairs(quests) do
        local gain, how = estimate(q, level)
        out.rows[#out.rows + 1] = { quest = q, xp = gain, how = how, level = level }
        if not gain then
            out.unknown = out.unknown + 1
        else
            if how == "learned" then out.learned = out.learned + 1 else out.estimated = out.estimated + 1 end
            out.total = out.total + gain
            if level < QXP.MAX_LEVEL then
                xp = xp + gain
                while max and max > 0 and xp >= max and level < QXP.MAX_LEVEL do
                    xp, level = xp - max, level + 1
                    max = xpFor(level)
                end
            end
        end
    end
    out.level, out.xp, out.max = level, xp, max
    return out
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function Data()
    local QR = E.QuestRate
    return QR and QR.Data and QR.Data() or {}
end

local function LevelOf(q) return (E:QuestLevel(q)) end

local function PlayerLevel()
    return math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0)
end

function QXP:ForQuest(q, level)
    return QXP.Estimate(tonumber(q), level or PlayerLevel(), Data(), LevelOf)
end

-- The hand-ins in the next steps of your route: { ids }.
function QXP.RouteTurnIns(guide, idx, steps)
    local out, seen = {}, {}
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return out end
    for i = math.max(1, idx or 1), math.min(#guide.steps, (idx or 1) + (steps or QXP.STEPS) - 1) do
        local s = guide.steps[i]
        local q = tonumber(s.questId)
        if q and s.action == "TURNIN" and not seen[q] and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i)
            and not (E.IsQuestDone and E:IsQuestDone(q)) then
            seen[q] = true
            out[#out + 1] = q
        end
    end
    return out
end

function QXP:Route(steps)
    local _, idx, guide = E:GetActiveStep()
    local quests = QXP.RouteTurnIns(guide, idx, steps)
    local Pace = E.Pace
    local xpFor = function(l) return Pace and Pace.XPForLevel and Pace.XPForLevel(l) or nil end
    local level = PlayerLevel()
    local start = { level = level, xp = tonumber(Plain(UnitXP and UnitXP("player"))) or 0,
        max = tonumber(Plain(UnitXPMax and UnitXPMax("player"))) or xpFor(level) }
    local data = Data()
    return QXP.Forecast(quests, start, function(q, l) return QXP.Estimate(q, l, data, LevelOf) end, xpFor), start
end

local function FormatXP(n)
    local Pace = E.Pace
    return Pace and Pace.FormatXP and Pace.FormatXP(n) or tostring(math.floor((n or 0) + 0.5))
end
QXP.FormatXP = FormatXP

-- One quest as words (for the knowledge center), or nil.
function QXP:Line(q)
    local xp, how = self:ForQuest(q)
    if not xp then return nil end
    if how == "learned" then return (L["About %s XP at your level (from your own hand-in)."]):format(FormatXP(xp)) end
    return (L["About %s XP at your level (estimated from quests of its level you've handed in)."]):format(FormatXP(xp))
end

function QXP:Print(steps)
    local f, start = self:Route(steps)
    local n = #f.rows
    if n == 0 then return Say(L["No hand-ins in the next steps of your route."]) end
    if f.unknown == n then
        Say((L["The next %d hand-ins on your route: we don't know their experience yet."]):format(n))
        return Say(L["Hand in quests with a guide running and the forecast learns them (Quest XP per minute)."])
    end
    Say((L["The next %d hand-ins on your route: about %s XP."]):format(n, FormatXP(f.total)))
    AetherGuide.Out("  " .. (L["%d from your own hand-ins, %d estimated, %d unknown."]):format(f.learned, f.estimated, f.unknown))
    if f.level > start.level then
        local into = (f.max and f.max > 0) and math.floor(f.xp / f.max * 100) or 0
        AetherGuide.Out("  " .. (L["That takes you to level %d (%d%% into it)."]):format(f.level, into))
    elseif start.max and start.max > 0 then
        AetherGuide.Out("  " .. (L["That's %d%% of your level."]):format(math.floor(f.total / start.max * 100 + 0.5)))
    end
    local shown = 0
    for _, r in ipairs(f.rows) do
        if r.xp and shown < 8 then
            shown = shown + 1
            AetherGuide.Out(("    %s: %s%s"):format(Title(r.quest), FormatXP(r.xp), r.how == "estimate" and (" " .. L["(estimate)"]) or ""))
        end
    end
    if f.unknown > 0 then Say(L["Hand in quests with a guide running and the forecast learns them (Quest XP per minute)."]) end
end
