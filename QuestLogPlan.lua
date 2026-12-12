-- AetherGuide/QuestLogPlan.lua
-- Quest log capacity planner (7.0, 7013), on top of /ag tidy: every quest in
-- your log gets a "keep" score with its reasons (ready to hand in, handed in
-- soon on your route, opens more quests, a reward upgrade, part of a chain;
-- or grey, not on your route, failed, slow for its XP), and the planner
-- plays your route forward to see how many slots the pickups ahead need
-- at the busiest point. When they won't fit, it names the quests to drop
-- first, the lowest scores, as many as it takes.
--   /ag tidy plan     the plan in chat
-- The tidy-up window's header says how many slots the route is short, the
-- side panel says it too, and the Adventure Director gets "make room" as
-- something to do now. Nothing is dropped without the game's own box.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Tidy = E.QuestLogTidy
if not Tidy then return end

local LP = {}
E.QuestLogPlan = LP

LP.LOOK_AHEAD = 60
LP.CACHE_SECONDS = 5

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end

---------------------------------------------------------------------------
-- Scores and the peak (pure)
---------------------------------------------------------------------------

-- f = { complete, failed, turnInIn (steps until the route hands it in, or
-- nil), onRoute, grey, opens, upgrade (slot words), chain, slow }. Returns
-- score (higher: keep) and the reasons (words). Pure.
function LP.Score(f)
    local s, why = 0, {}
    if f.failed then return -10, { L["failed: drop it and take it again"] } end
    if f.complete then s = s + 6; why[#why + 1] = L["ready to hand in"] end
    if f.turnInIn then
        if f.turnInIn <= 15 then s = s + 4; why[#why + 1] = (L["handed in soon (in %d steps)"]):format(f.turnInIn)
        else s = s + 2; why[#why + 1] = (L["your route hands it in (in %d steps)"]):format(f.turnInIn) end
    elseif f.onRoute then s = s + 2; why[#why + 1] = L["on your route"]
    elseif f.onRoute == false then s = s - 2; why[#why + 1] = L["not on your route"] end
    if (f.opens or 0) > 0 then s = s + math.min(2, f.opens); why[#why + 1] = (L["opens %d quests"]):format(f.opens) end
    if f.upgrade then s = s + 2; why[#why + 1] = (L["its reward is an upgrade for your %s"]):format(f.upgrade) end
    if f.chain then s = s + 1; why[#why + 1] = L["part of a chain"] end
    if f.grey then s = s - 3; why[#why + 1] = L["grey: gives little experience now"] end
    if f.slow then s = s - 1; why[#why + 1] = L["slow for its XP last time"] end
    return s, why
end

-- Plays the route forward like the log space warning (QuestLogSpace.lua),
-- without stopping where it overflows: the most quests your log holds on
-- the way. look = { applies(step, i), done(q), closed(step) }. Returns
-- { peak, short (slots missing at the peak), at (step of the peak) }. Pure.
function LP.Peak(guide, idx, inLog, count, max, look, lookAhead)
    local out = { peak = count, short = math.max(0, count - (max or count)), at = idx }
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or not max then return out end
    local have, n, seen = {}, count, 0
    for q in pairs(inLog) do have[q] = true end
    local i = idx or 1
    while i <= #guide.steps and seen < (lookAhead or LP.LOOK_AHEAD) do
        local s = guide.steps[i]
        if look.applies(s, i) then
            seen = seen + 1
            local q = tonumber(s.questId)
            if q and s.action == "ACCEPT" and not have[q] and not look.done(q) and not look.closed(s) then
                have[q], n = true, n + 1
                if n > out.peak then out.peak, out.at = n, i end
            elseif q and s.action == "TURNIN" and have[q] then
                have[q], n = nil, n - 1
            end
        end
        i = i + 1
    end
    out.short = math.max(0, out.peak - max)
    return out
end

-- The quests to drop: the lowest scores, as many as short, never one ready
-- to hand in. rows = { { score, ... } }. Pure.
function LP.DropFirst(rows, short)
    local list = {}
    for _, r in ipairs(rows) do if not r.complete then list[#list + 1] = r end end
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return (tonumber(a.level) or 0) < (tonumber(b.level) or 0)
    end)
    local out = {}
    for i = 1, math.min(short or 0, #list) do out[i] = list[i] end
    return out
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end

local function Failed(q, entry)
    if C_QuestLog and C_QuestLog.IsFailed then
        local ok, v = pcall(C_QuestLog.IsFailed, q)
        if ok and Plain(v) then return true end
    end
    return entry and entry.failed or false
end

function LP:Facts(e, guide, idx)
    local q = tonumber(Plain(e.questID))
    local QI, QF, QC, QR = E.QuestIntel, E.QuestForecast, E.QuestChains, E.QuestRate
    local f = { complete = e.complete, failed = Failed(q, e), grey = Tidy:IsGrey(e.level) }
    local _, at = E:GetRouteQuestStep(q, "TURNIN")
    if at and idx and at >= idx then f.turnInIn = at - idx end
    if not f.turnInIn and E:GetActiveGuide() then f.onRoute = Tidy:OnRoute(q) and true or false end
    f.opens = QI and QI.Opens and #QI:Opens(q) or 0
    f.upgrade = QF and QF.UpgradeSlot and QF:UpgradeSlot(q) or nil
    local chain = QC and QC.ChainFor and QC:ChainFor(q, guide)
    f.chain = chain and #chain.quests >= 3 or false
    local rec = QR and QR.Data and QR.Data()[q]
    local usual = QR and QR.UsualRate and QR:UsualRate()
    local pm = type(rec) == "table" and QR.PerMinute(rec.xp, rec.sec)
    f.slow = (pm and usual and pm < usual * (QR.SLOW_SHARE or 0.5)) and true or false
    return f
end

-- The plan: { count, max, peak, short, at, rows = { { questID, title,
-- level, index, complete, score, why } } (lowest score first), drop }.
function LP:Plan()
    local now = GetTime and GetTime() or 0
    if self.cache and now - self.cache.at < LP.CACHE_SECONDS then return self.cache.plan end
    local _, idx, guide = E:GetActiveStep()
    local log = Tidy:LogQuests()
    local max = Tidy:MaxQuests()
    local rows, inLog = {}, {}
    for _, e in ipairs(log) do
        local q = tonumber(Plain(e.questID))
        if q then
            inLog[q] = true
            local score, why = LP.Score(self:Facts(e, guide, idx))
            rows[#rows + 1] = { questID = q, title = e.title, level = e.level, index = e.index, complete = e.complete,
                score = score, why = why }
        end
    end
    table.sort(rows, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return (tonumber(a.level) or 0) < (tonumber(b.level) or 0)
    end)
    local look = {
        applies = function(s, i) return E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i) end,
        done = Done,
        closed = function(s) return E:QuestAvailability(s, guide) == "closed" end,
    }
    local peak = guide and LP.Peak(guide, idx, inLog, #log, max, look) or { peak = #log, short = math.max(0, #log - max) }
    local plan = { count = #log, max = max, peak = peak.peak, short = peak.short, at = peak.at, rows = rows }
    plan.drop = LP.DropFirst(rows, plan.short)
    -- 9.0 (9149): daily, repeatable, one time or unknown, each row and grouped.
    local QS = E.QuestState
    if QS and QS.GroupByRepeat then plan.byRepeat = QS.GroupByRepeat(rows, QS.Look()) end
    self.cache = { at = now, plan = plan }
    return plan
end

local function Forget() LP.cache = nil end
E:OnGameEvent("QUEST_ACCEPTED", "QuestLogPlan", Forget)
E:OnGameEvent("QUEST_TURNED_IN", "QuestLogPlan", Forget)
E:OnGameEvent("QUEST_REMOVED", "QuestLogPlan", Forget)
E:RegisterCallback("STEP_CHANGED", Forget)
E:RegisterCallback("ROUTE_CACHES_STALE", Forget)

-- One line on how the log fits the route ahead, or nil when it fits.
function LP:Headline(plan)
    plan = plan or self:Plan()
    if plan.short <= 0 then return nil end
    local names = {}
    for _, r in ipairs(plan.drop) do names[#names + 1] = r.title or E:QuestTitle(r.questID) or ("#" .. r.questID) end
    local text = (L["Your route needs %d more quest log slots by step %d."]):format(plan.short, plan.at or 0)
    if #names > 0 then text = text .. " " .. (L["Drop first: %s."]):format(table.concat(names, ", ")) end
    return text
end

function LP:Print()
    local plan = self:Plan()
    Say((L["Quest log plan: %d of %d slots used; the pickups ahead need %d at the most."]):format(plan.count, plan.max, plan.peak))
    local head = self:Headline(plan)
    if head then AetherGuide.Out("  " .. head) else AetherGuide.Out("  " .. L["Everything ahead fits."]) end
    local QS = E.QuestState
    local g = plan.byRepeat
    if g and #plan.rows > 0 then
        AetherGuide.Out("  " .. (L["Daily %d, repeatable %d, one time %d, unknown %d."]):format(#g.daily, #g.repeatable, #g.once, #g.unknown))
    end
    if #plan.rows > 0 then AetherGuide.Out("  " .. L["Your quests, the ones to drop first at the top:"]) end
    for i, r in ipairs(plan.rows) do
        if i > 25 then break end
        local kind = r.repeatKind and QS and QS.REPEAT_WORD[r.repeatKind]
        AetherGuide.Out(("  %d. [%s] %s%s (%+d: %s)"):format(i, tostring(r.level or "?"), r.title or ("#" .. r.questID),
            kind and (" (" .. kind .. ")") or "", r.score, #r.why > 0 and table.concat(r.why, ", ") or L["nothing either way"]))
    end
    Say(L["/ag tidy opens the window with a Drop button for each quest."])
end

-- The side panel: a line when the route is short of slots.
local SP = E.SidePanel
if SP and SP.AddRows then
    SP:AddRows(function(context)
        if context ~= "questing" or not E:GetSetting("logSpaceWarning") then return nil end
        local ok, plan = pcall(LP.Plan, LP)
        if not ok or not plan or plan.short <= 0 then return nil end
        return { { text = (L["Quest log: %d short for the pickups ahead"]):format(plan.short) },
                 { word = "tidy", rest = "plan", label = L["Log plan"] } }
    end)
end

-- The Adventure Director: making room is worth doing before the pickups.
E:RegisterOpportunitySource("questLogRoom", function()
    if not E:GetSetting("logSpaceWarning") then return {} end
    local plan = LP:Plan()
    if plan.short <= 0 then return {} end
    return { { id = "questLogRoom", kind = "quest", title = L["Make room in your quest log"],
        why = LP:Headline(plan), minutes = 2, difficulty = 1, reward = 0.4, relevance = 0.8, verified = true,
        command = "/ag tidy plan" } }
end)
