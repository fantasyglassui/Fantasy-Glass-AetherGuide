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

local function Nonnegative(v)
    v = tonumber(v)
    if v and v >= 0 and v < math.huge then return v end
end
local function Level(v)
    v = Nonnegative(v)
    if v and v >= 1 and v % 1 == 0 then return v end
end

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
    if diff ~= diff or math.abs(diff) == math.huge then diff = 0 end
    diff = math.floor(diff)
    if diff <= 5 then return 1 end
    if diff == 6 then return 0.8 end
    if diff == 7 then return 0.6 end
    if diff == 8 then return 0.4 end
    if diff == 9 then return 0.2 end
    return 0.1
end

-- A quest's full amount from one hand-in: rec = { xp, level (yours then) }. Pure.
function QXP.Base(rec, questLevel)
    if type(rec) ~= "table" then return nil end
    local xp, observed, ql = Nonnegative(rec.xp), Level(rec.level), Level(questLevel)
    if not xp or (ql and not observed) then return nil end
    local f = (ql and observed) and QXP.Factor(observed - ql) or 1
    return Nonnegative(xp / f)
end

-- The middle full amount of your hand-ins of quests within NEAR levels of
-- questLevel, or nil with too few. data = QuestRate's records; levelOf(q)
-- gives a quest's level. Pure on its inputs.
function QXP.Usual(data, questLevel, levelOf)
    questLevel = Level(questLevel)
    if not questLevel then return nil end
    local list = {}
    for q, rec in pairs(data or {}) do
        local ql = Level(levelOf(q))
        if ql and math.abs(ql - questLevel) <= QXP.NEAR then
            local b = QXP.Base(rec, ql)
            if b then list[#list + 1] = b end
        end
    end
    return QXP.MedianReward(list)
end

-- Sort only private sample lists.
function QXP.MedianReward(list)
    if #list < QXP.MIN_SAMPLES then return nil end
    table.sort(list)
    local n = #list
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- What a quest gives at your level: xp, how ("learned", "estimate") or nil. Pure.
function QXP.Estimate(q, level, data, levelOf, usual)
    local ql = Level(levelOf(q))
    level = Level(level)
    if not level then return nil end
    local rec = data and data[q]
    local base, how = QXP.Base(rec, ql), "learned"
    if not base then
        if usual then base = usual(ql) else base = QXP.Usual(data, ql, levelOf) end
        how = "estimate"
    end
    if not base then return nil end
    local f = ql and QXP.Factor(level - ql) or 1
    return math.floor(base * f + 0.5), how
end

-- One lazy history index per analytics render. Never reuse it after a hand-in.
function QXP.NewEstimator(data, levelOf, reference)
    local buckets, medians, levels = nil, {}, {}
    local function lookup(id)
        if levels[id] == nil then levels[id] = Level(levelOf(id)) or false end
        return levels[id] or nil
    end
    local function usual(ql)
        if not ql then return nil end
        if medians[ql] == nil then
            if not buckets then
                buckets = {}
                for id, rec in pairs(data) do
                    local l = lookup(id)
                    local base = l and QXP.Base(rec, l)
                    if base then
                        local group = buckets[l] or {}
                        group[#group+1] = base
                        buckets[l] = group
                    end
                end
            end
            local samples = {}
            for offset = -QXP.NEAR, QXP.NEAR do
                local group = buckets[ql + offset]
                if group then
                    for _, value in ipairs(group) do samples[#samples+1] = value end
                end
            end
            medians[ql] = QXP.MedianReward(samples) or false
        end
        return medians[ql] or nil
    end
    local function noEstimate() return nil end
    return function(id, level)
        local learned, how = QXP.Estimate(id, level, data, lookup, noEstimate)
        if learned ~= nil then return learned, how end
        local row = reference and reference[id]
        local questLevel = type(row) == "table" and Level(row[1])
        local reward = questLevel and Nonnegative(row[2])
        if reward and Level(level) then
            return math.floor(reward * QXP.Factor(level - questLevel) + 0.5), "reference"
        end
        return QXP.Estimate(id, level, data, lookup, usual)
    end
end

-- Plays the hand-ins forward. quests = { ids in order }; start = { level,
-- xp, max }; estimate(q, level) -> xp, how; xpFor(level) -> xp a level
-- takes. Returns { total, learned, estimated, unknown, level, xp, max,
-- rows = { { quest, xp, how, level } } }. Pure.
function QXP.Forecast(quests, start, estimate, xpFor)
    local level = math.min(QXP.MAX_LEVEL, Level(start.level) or 1)
    local xp, max = Nonnegative(start.xp) or 0, Nonnegative(start.max)
    if level < QXP.MAX_LEVEL and (not max or max == 0) then max = Nonnegative(xpFor(level)) end
    if level == QXP.MAX_LEVEL then xp, max = 0, nil end
    local out = { total = 0, learned = 0, estimated = 0, unknown = 0, rows = {} }
    local missingThreshold = level < QXP.MAX_LEVEL and (not max or max <= 0)
    for _, q in ipairs(quests) do
        local gain, how
        if level >= QXP.MAX_LEVEL then gain, how = 0, "capped"
        else
            gain, how = estimate(q, level); gain = Nonnegative(gain)
            -- Reject unrepresentable totals without poisoning subsequent forecasts.
            if gain and (not Nonnegative(out.total + gain) or not Nonnegative(xp + gain)) then
                gain, how = nil, "overflow"
            end
        end
        out.rows[#out.rows + 1] = { quest = q, xp = gain, how = how, level = level }
        if not gain then
            out.unknown = out.unknown + 1
        else
            if how == "capped" then out.capped = (out.capped or 0) + 1
            elseif how == "learned" then out.learned = out.learned + 1
            else out.estimated = out.estimated + 1 end
            out.total = out.total + gain
            if level < QXP.MAX_LEVEL then
                xp = xp + gain
                while max and max > 0 and xp >= max and level < QXP.MAX_LEVEL do
                    xp, level = xp - max, level + 1
                    max = level < QXP.MAX_LEVEL and Nonnegative(xpFor(level)) or nil
                    if level < QXP.MAX_LEVEL and (not max or max <= 0) then missingThreshold = true end
                    if level >= QXP.MAX_LEVEL then xp, max = 0, nil end
                end
            end
        end
    end
    out.level, out.xp, out.max = level, xp, max
    out.progressionIncomplete = missingThreshold or out.unknown > 0
    return out
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function Data()
    local QR = E.QuestRate
    if not QR then return {} end
    local timed = QR.Data and QR.Data() or {}
    local observed = QR.RewardData and QR.RewardData() or {}
    if not next(observed) then return timed end
    if not next(timed) then return observed end
    local merged = {}
    for id, rec in pairs(timed) do merged[id] = rec end
    for id, rec in pairs(observed) do
        if type(rec) == "table" and Level(rec.level) and Nonnegative(rec.xp) then merged[id] = rec end
    end
    return merged
end

local function LevelOf(q) return (E:QuestLevel(q)) end

local function PlayerLevel()
    return math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0)
end

function QXP:ForQuest(q, level)
    local id = tonumber(q)
    if not id then return nil end
    return self:RenderEstimator()(id, level or PlayerLevel())
end

-- The hand-ins in the next steps of your route: { ids }.
function QXP.RouteTurnIns(guide, idx, steps)
    local out, pending, accepted = {}, {}, {}
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return out end
    idx = math.max(1, math.floor(Nonnegative(idx) or 1))
    steps = math.floor(Nonnegative(steps) or QXP.STEPS)
    local stop = math.min(#guide.steps, idx + steps - 1)
    if stop < idx then return out end
    -- Limit expensive prerequisite checks to quests with a reward in view.
    for i=idx,stop do
        local s=guide.steps[i]
        local q=type(s)=="table" and s.action=="TURNIN" and Nonnegative(s.questId)
        if q and q>0 and q%1==0 and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id,i)
            and not (E.IsQuestDone and E:IsQuestDone(q)) then
            pending[q]=true
        end
    end
    if not next(pending) then return out end
    -- Reconstruct pickup eligibility before the visible window. A skipped
    -- duplicate cannot cancel another valid pickup or a quest held off route.
    for i=1,stop do
        local s=guide.steps[i]
        local q=type(s)=="table" and Nonnegative(s.questId)
        if q and pending[q] then
            if s.action=="ACCEPT" and not accepted[q] and E:IsStepApplicable(s) then
                accepted[q]=not E:IsStepSkipped(guide.id,i)
                    and not (E.QuestAvailability and E:QuestAvailability(s,guide)=="closed")
            elseif i>=idx and s.action=="TURNIN" and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id,i) then
                if accepted[q]~=false or (C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q))) then
                    out[#out+1]=q
                    pending[q]=nil
                end
            end
        end
    end
    return out
end

function QXP:RenderEstimator()
    return QXP.NewEstimator(Data(), LevelOf, E.RouteData and E.RouteData.questXP)
end

function QXP:Route(steps, estimate)
    local _, idx, guide = E:GetActiveStep()
    local quests = QXP.RouteTurnIns(guide, idx, steps)
    local Pace = E.Pace
    local xpFor = function(l) return Pace and Pace.XPForLevel and Pace.XPForLevel(l) or nil end
    local level = PlayerLevel()
    local start = { level = level, xp = tonumber(Plain(UnitXP and UnitXP("player"))) or 0,
        max = tonumber(Plain(UnitXPMax and UnitXPMax("player"))) or xpFor(level) }
    return QXP.Forecast(quests, start, estimate or self:RenderEstimator(), xpFor), start
end

-- Chapter-wide reward-only pacing. Never treat unknown rewards or thresholds
-- as zero, and never promise that a modeled deficit requires grinding.
function QXP.ChapterBalance(quests, start, target, estimate, xpFor)
    target = Level(target)
    if not target or target > QXP.MAX_LEVEL or not Level(start.level) then return nil end
    local f = QXP.Forecast(quests, start, estimate, xpFor)
    local out = { target=target, forecast=f, status="unknown" }
    if start.level >= target then out.status="already";out.remaining=0;return out end
    local required=0
    local xp=Nonnegative(start.xp)
    if xp==nil then return out end
    for l=start.level,target-1 do
        local threshold=Nonnegative(l==start.level and start.max or nil)
        if not threshold or threshold==0 then threshold=Nonnegative(xpFor(l)) end
        if not threshold or threshold<=0 then return out end
        required=required+threshold
    end
    out.required=math.max(0,required-xp)
    if f.progressionIncomplete then return out end
    out.remaining=math.max(0,out.required-f.total)
    out.status=out.remaining==0 and "modeled_met" or "modeled_gap"
    return out
end

local function CampaignSample(guide)
    local db = AetherGuideCharDB
    if not db or not guide or (not guide.nextGuideId and not guide.campaignLevelGoal) then return end
    local level = Level(Plain(UnitLevel and UnitLevel("player")))
    local xp = Nonnegative(Plain(UnitXP and UnitXP("player")))
    if not level or xp == nil then return end
    if type(db.campaignXPCheckpoints) ~= "table" then db.campaignXPCheckpoints = {} end
    return db.campaignXPCheckpoints, {
        level = level, xp = xp, max = Nonnegative(Plain(UnitXPMax and UnitXPMax("player"))),
    }
end

function QXP:RecordCampaignEntry(guide, index)
    local checkpoints, sample = CampaignSample(guide)
    if not checkpoints then return end
    local row = checkpoints[guide.id]
    if type(row) ~= "table" then row = {}; checkpoints[guide.id] = row end
    local restarting = E.Repeatable and E.Repeatable.restarting == guide.id
    if restarting or not row.pendingEntry then
        sample.step = index
        row.pendingEntry = sample
    end
end

-- Save one compact checkpoint per completed campaign chapter on this character.
-- Capture before chaining so a successful handoff is recorded too.
function QXP:RecordCampaignFinish(guide)
    local checkpoints, sample = CampaignSample(guide)
    if not checkpoints then return end
    local destination = guide.nextGuideId and E.CampaignDestination and E:CampaignDestination(guide.nextGuideId)
    sample.nextGuideId = guide.nextGuideId
    sample.target = destination and Level(destination.minLevel) or guide.campaignLevelGoal
    local previous = checkpoints[guide.id]
    sample.entry = type(previous) == "table" and previous.pendingEntry or nil
    local db = AetherGuideCharDB
    local choices = db.routeChoices and db.routeChoices[guide.id]
    local snapshot = {}
    if type(choices) == "table" then
        for group, option in pairs(choices) do
            if type(group) == "string" and type(option) == "string" then snapshot[group] = option end
        end
    end
    sample.choices = snapshot
    checkpoints[guide.id] = sample
end

function QXP:Chapter(estimate)
    local _,idx,guide=E:GetActiveStep()
    if type(guide)~="table" or type(guide.steps)~="table" or (not guide.nextGuideId and not guide.campaignLevelGoal) then return nil end
    local nextGuide, source
    if guide.campaignLevelGoal and not guide.nextGuideId then
        nextGuide, source = { minLevel = guide.campaignLevelGoal }, "goal"
    elseif E.CampaignDestination then
        nextGuide, source = E:CampaignDestination(guide.nextGuideId)
    else
        nextGuide, source = E:GetGuide(guide.nextGuideId), "loaded"
    end
    -- Do not load a module as a side effect of rendering analytics.
    if not nextGuide or not Level(nextGuide.minLevel) then return nil end
    idx=math.max(1,math.floor(Nonnegative(idx) or 1))
    local quests=QXP.RouteTurnIns(guide,idx,#guide.steps-idx+1)
    local pace=E.Pace
    local xpFor=function(l) return pace and pace.XPForLevel and pace.XPForLevel(l) end
    local level=PlayerLevel()
    local start={level=level,xp=tonumber(Plain(UnitXP and UnitXP("player"))),max=tonumber(Plain(UnitXPMax and UnitXPMax("player")))}
    if start.xp==nil then return nil end
    local result = QXP.ChapterBalance(quests, start, nextGuide.minLevel, estimate or self:RenderEstimator(), xpFor)
    if result then result.source, result.guideId = source, guide.nextGuideId end
    return result
end

local function FormatXP(n)
    local Pace = E.Pace
    return Pace and Pace.FormatXP and Pace.FormatXP(n) or tostring(math.floor((n or 0) + 0.5))
end
QXP.FormatXP = FormatXP

-- One quest as words (for the knowledge center), or nil.
function QXP:PrintCampaignCheckpoints()
    local checkpoints = AetherGuideCharDB and AetherGuideCharDB.campaignXPCheckpoints
    local ids = {}
    for id, row in pairs(type(checkpoints) == "table" and checkpoints or {}) do
        if type(id) == "string" and type(row) == "table" and Level(row.level) and Nonnegative(row.xp) then
            ids[#ids + 1] = id
        end
    end
    if #ids == 0 then return Say(L["No campaign chapter XP checkpoints recorded."]) end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local row = checkpoints[id]
        local entry = row.entry
        local result = L["%s — ended level %d with %s XP"]:format(id, row.level, FormatXP(row.xp))
        if type(entry) == "table" and Level(entry.level) and Nonnegative(entry.xp) and Level(entry.step) then
            result = result .. (L["; entered at step %d, level %d with %s XP"]):format(entry.step, entry.level, FormatXP(entry.xp))
        else
            result = result .. L["; entry XP unavailable"]
        end
        if Level(row.target) then result = result .. (L["; target level %d"]):format(row.target) end
        Say(result)
    end
end

function QXP:Line(q)
    local xp, how = self:ForQuest(q)
    if not xp then return nil end
    if how == "learned" then return (L["About %s XP at your level (from your own hand-in)."]):format(FormatXP(xp)) end
    if how == "reference" then return (L["About %s XP at your level (from bundled quest data)."]):format(FormatXP(xp)) end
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
    if f.progressionIncomplete then
        Say(L["Level forecast incomplete: missing XP rewards or level requirements."])
    elseif f.level > start.level then
        local into = (f.max and f.max > 0) and math.floor(f.xp / f.max * 100) or 0
        AetherGuide.Out("  " .. (L["That takes you to level %d (%d%% into it)."]):format(f.level, into))
    elseif start.max and start.max > 0 then
        AetherGuide.Out("  " .. (L["That's %d%% of your level."]):format(math.floor(f.total / start.max * 100 + 0.5)))
    end
    local shown = 0
    for _, r in ipairs(f.rows) do
        if r.xp and shown < 8 then
            shown = shown + 1
            AetherGuide.Out(("    %s: %s%s"):format(Title(r.quest), FormatXP(r.xp), (r.how == "estimate" or r.how == "reference") and (" " .. L["(estimate)"]) or ""))
        end
    end
    if (f.capped or 0) > 0 then Say((L["%d hand-ins after reaching the level cap give no leveling XP."]):format(f.capped)) end
    if f.unknown > 0 then Say(L["Hand in quests with a guide running and the forecast learns them (Quest XP per minute)."]) end
end
