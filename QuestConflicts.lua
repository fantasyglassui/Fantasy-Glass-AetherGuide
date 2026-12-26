-- AetherGuide/QuestConflicts.lua
-- Quest conflict detector (7.0, 7012): quests whose requirements get in
-- each other's way, before they cost you a quest.
--   * Quests that rule each other out (the guides' pickups say so with
--     excl): taking one closes the other. Checked across your quest log and
--     the pickups ahead on your route.
--   * Two escort quests in your log: they can only be done one at a time.
--   * Timed quests: two at once, or one with an escort (escorts are slow).
--   * Quests that lowered a standing when you handed them in before
--     (learned in game, QuestLearn.lua): they may work against a
--     reputation you're building.
-- Under a pickup step that would rule out another quest, a line says so.
-- /ag clashes lists every conflict now. Nothing is recorded here.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QX = {}
E.QuestConflicts = QX

QX.LOOK_AHEAD = 120   -- route steps looked at for pickups ahead
QX.CACHE_SECONDS = 5

E:RegisterSetting({
    key = "questConflicts", section = "quests", default = true,
    label = L["Quest conflicts"],
    tooltip = L["Under a pickup step, say when taking the quest rules out another one in your log or on your route. /ag clashes lists every conflict."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end

---------------------------------------------------------------------------
-- Finding conflicts (pure)
---------------------------------------------------------------------------

-- facts = { log = { ids }, ahead = { { quest, idx } } (route pickups not
-- taken yet), rulesOut(q) -> { ids }, escort(q) -> bool, timed = { ids in
-- your log with a timer }, losses(q) -> { { name, amount < 0 } } }.
-- Returns { { kind, a, b, idx, idxB, name, amount } }:
--   kind "rulesOut": a (in your log) rules out b (ahead at idx)
--   kind "eitherOr": a (ahead at idx) and b (ahead at idxB) rule each other out
--   kind "escorts":  a and b are both escorts in your log
--   kind "timed":    a and b both have timers running
--   kind "timedEscort": a has a timer, b is an escort
--   kind "repLoss":  a lowered your standing with name by amount
function QX.Find(facts)
    local out = {}
    local inLog, aheadAt = {}, {}
    for _, q in ipairs(facts.log or {}) do inLog[q] = true end
    for _, r in ipairs(facts.ahead or {}) do
        if not aheadAt[r.quest] then aheadAt[r.quest] = r.idx end
    end
    local seen = {}
    local function Pair(a, b) return a < b and (a .. ":" .. b) or (b .. ":" .. a) end
    for _, a in ipairs(facts.log or {}) do
        for _, b in ipairs(facts.rulesOut(a) or {}) do
            if aheadAt[b] and not inLog[b] and not seen[Pair(a, b)] then
                seen[Pair(a, b)] = true
                out[#out + 1] = { kind = "rulesOut", a = a, b = b, idx = aheadAt[b] }
            end
        end
    end
    for _, r in ipairs(facts.ahead or {}) do
        local a = r.quest
        for _, b in ipairs(facts.rulesOut(a) or {}) do
            if aheadAt[b] and not inLog[a] and not inLog[b] and not seen[Pair(a, b)] then
                seen[Pair(a, b)] = true
                local first, second = a, b
                if aheadAt[b] < aheadAt[a] then first, second = b, a end
                out[#out + 1] = { kind = "eitherOr", a = first, b = second, idx = aheadAt[first], idxB = aheadAt[second] }
            end
        end
    end
    local escorts = {}
    for _, q in ipairs(facts.log or {}) do if facts.escort(q) then escorts[#escorts + 1] = q end end
    for i = 2, #escorts do out[#out + 1] = { kind = "escorts", a = escorts[1], b = escorts[i] } end
    local timed = facts.timed or {}
    for i = 2, #timed do out[#out + 1] = { kind = "timed", a = timed[1], b = timed[i] } end
    for _, t in ipairs(timed) do
        for _, e in ipairs(escorts) do
            if e ~= t then out[#out + 1] = { kind = "timedEscort", a = t, b = e } end
        end
    end
    local checked = {}
    local function Losses(q)
        if checked[q] then return end
        checked[q] = true
        for _, l in ipairs(facts.losses and facts.losses(q) or {}) do
            if (tonumber(l.amount) or 0) < 0 then
                out[#out + 1] = { kind = "repLoss", a = q, name = l.name, amount = tonumber(l.amount), idx = aheadAt[q] }
            end
        end
    end
    for _, q in ipairs(facts.log or {}) do Losses(q) end
    for _, r in ipairs(facts.ahead or {}) do Losses(r.quest) end
    return out
end

-- One conflict as words. title(q) names a quest. Pure.
function QX.Text(c, title)
    title = title or Title
    if c.kind == "rulesOut" then
        return (L["You have %s, which rules out %s (your route takes it at step %d)."]):format(title(c.a), title(c.b), c.idx or 0)
    elseif c.kind == "eitherOr" then
        return (L["%s (step %d) and %s (step %d) rule each other out: you can only do one."]):format(
            title(c.a), c.idx or 0, title(c.b), c.idxB or 0)
    elseif c.kind == "escorts" then
        return (L["%s and %s are both escorts: do them one at a time."]):format(title(c.a), title(c.b))
    elseif c.kind == "timed" then
        return (L["%s and %s both have timers running."]):format(title(c.a), title(c.b))
    elseif c.kind == "timedEscort" then
        return (L["%s has a timer, and the escort %s is slow: finish the timed one first."]):format(title(c.a), title(c.b))
    elseif c.kind == "repLoss" then
        return (L["%s lowered your standing with %s by %d last time."]):format(title(c.a), tostring(c.name), math.abs(c.amount or 0))
    end
    return nil
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function LogIds()
    local Tidy = E.QuestLogTidy
    local out = {}
    for _, e in ipairs(Tidy and Tidy.LogQuests and Tidy:LogQuests() or {}) do
        local q = tonumber(Plain(e.questID))
        if q then out[#out + 1] = q end
    end
    return out
end

-- Quests in your log with a timer running: { ids }.
function QX.TimedIds()
    local out = {}
    if not (GetQuestTimers and GetQuestIndexForTimer and GetQuestLogTitle) then return out end
    local timers = { GetQuestTimers() }
    for i = 1, #timers do
        local idx = tonumber(Plain(GetQuestIndexForTimer(i)))
        if idx then
            local qid = select(8, GetQuestLogTitle(idx))
            qid = tonumber(Plain(qid))
            if qid then out[#out + 1] = qid end
        end
    end
    return out
end

-- Route pickups ahead of the step you're on that you haven't taken.
function QX.Ahead(guide, idx)
    local out = {}
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return out end
    for i = math.max(1, idx or 1), math.min(#guide.steps, (idx or 1) + QX.LOOK_AHEAD) do
        local s = guide.steps[i]
        local q = tonumber(s.questId)
        if q and s.action == "ACCEPT" and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i)
            and not (E.IsQuestDone and E:IsQuestDone(q)) then
            out[#out + 1] = { quest = q, idx = i }
        end
    end
    return out
end

local function Losses(q)
    local store = AetherGuideDB and AetherGuideDB.questLearn
    local e = type(store) == "table" and store[q]
    local out = {}
    if type(e) == "table" and type(e.rep) == "table" then
        for name, n in pairs(e.rep) do
            if (tonumber(n) or 0) < 0 then out[#out + 1] = { name = name, amount = tonumber(n) } end
        end
        table.sort(out, function(a, b) return a.name < b.name end)
    end
    return out
end
QX.Losses = Losses

function QX:Facts()
    local QG = E.QuestGraph
    local ES = E.Escorts
    local _, idx, guide = E:GetActiveStep()
    return {
        log = LogIds(),
        ahead = QX.Ahead(guide, idx),
        rulesOut = function(q) return QG and QG:RulesOut(q) or {} end,
        escort = function(q) return ES and ES.IsEscort and ES:IsEscort(q) or false end,
        timed = QX.TimedIds(),
        losses = Losses,
    }
end

function QX:Now()
    local now = GetTime and GetTime() or 0
    if self.cache and now - self.cache.at < QX.CACHE_SECONDS then return self.cache.list end
    local list = QX.Find(self:Facts())
    self.cache = { at = now, list = list }
    return list
end

local function Forget() QX.cache = nil end
E:OnGameEvent("QUEST_ACCEPTED", "QuestConflicts", Forget)
E:OnGameEvent("QUEST_TURNED_IN", "QuestConflicts", Forget)
E:RegisterCallback("STEP_CHANGED", Forget)
E:RegisterCallback("ROUTE_CACHES_STALE", Forget)

-- Conflicts that involve one quest (for the knowledge center): { texts }.
function QX:About(q)
    q = tonumber(q)
    local out = {}
    for _, c in ipairs(self:Now()) do
        if c.a == q or c.b == q then out[#out + 1] = QX.Text(c) end
    end
    -- Quests it rules out, even when neither is in your log or on your route.
    local QG = E.QuestGraph
    local others = QG and QG:RulesOut(q) or {}
    if #others > 0 then
        local names = {}
        for i, o in ipairs(others) do
            if i > 4 then break end
            names[#names + 1] = Title(o)
        end
        out[#out + 1] = (L["Taking it rules out: %s."]):format(table.concat(names, ", "))
    end
    return out
end

-- The line under a pickup step: what taking it rules out, or nil.
function QX:Line(step, guide, idx)
    if not E:GetSetting("questConflicts") or type(step) ~= "table" or step.action ~= "ACCEPT" then return nil end
    local q = tonumber(step.questId)
    if not q then return nil end
    local QG = E.QuestGraph
    local others = QG and QG:RulesOut(q, true) or {} -- not built yet: none this time (10.1.2)
    if #others == 0 then return nil end
    local OnQuest = function(x) return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(x)) and true or false end
    local hit = {}
    for _, o in ipairs(others) do
        if OnQuest(o) then
            hit[#hit + 1] = (L["%s in your log"]):format(Title(o))
        else
            local _, at = E:GetRouteQuestStep(o, "ACCEPT")
            if at and at ~= idx then hit[#hit + 1] = (L["%s at step %d"]):format(Title(o), at) end
        end
    end
    if #hit == 0 then return nil end
    return E:ColorText("warning", (L["Taking this rules out %s. Pick one."]):format(table.concat(hit, ", ")))
end
E:RegisterNoteLine("questConflicts", function(step, guide, idx) return QX:Line(step, guide, idx) end, 13)

E:RegisterSlash("clashes", function()
    local list = QX:Now()
    if #list == 0 then return Say(L["No quest conflicts in your log or on your route ahead."]) end
    Say(L["Quest conflicts:"])
    for i, c in ipairs(list) do
        if i > 12 then AetherGuide.Out("  " .. (L["... and %d more."]):format(#list - 12)); break end
        AetherGuide.Out(("  %d. %s"):format(i, QX.Text(c)))
    end
end, L["quests that rule each other out, escorts and timers that clash, and quests that lowered a standing"])
