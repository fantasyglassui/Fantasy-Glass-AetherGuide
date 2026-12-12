-- AetherGuide/QuestRewardChains.lua
-- Quest reward progression chains (7.0, 7016): chains that lead to gear
-- worth having, or open many more quests. From the quests you have, the
-- pickups ahead on your route and the quests you can take nearby, it walks
-- on through the quests each one opens (the quest reference and the
-- guides' links, QuestGraph.lua) and weighs every reward on the way with
-- the reward forecast (QuestForecast.lua: your log when you have the quest,
-- the reward reference otherwise, marked as maybe different).
--   /ag questrewards chains   the best ones: where to start, how many
--                             quests it takes, and what's at the end
-- The Adventure Director gets them too (as estimates: the reward data may
-- differ and the time is a rough guess).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RC = {}
E.QuestRewardChains = RC

RC.DEPTH = 6           -- quests followed on from a start
RC.MAX_JUDGE = 80      -- quests whose rewards one search weighs
RC.MAX_STARTS = 40
RC.HUB = 3             -- a quest that opens this many is worth reaching
RC.CACHE_SECONDS = 60
RC.SHOW = 8

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end

---------------------------------------------------------------------------
-- Finding the chains (pure)
---------------------------------------------------------------------------

-- starts = { ids }; opens(q) -> { ids }; judge(q) -> { gain, text, exact }
-- or nil; done(q) -> bool. For each quest worth reaching, the shortest way
-- from a start: { { start, target, path = { ids }, left (quests not done on
-- the way, the target included), gain, text, exact, kind = "gear" or
-- "unlock", unlocks } }, best first (more gain for fewer quests). Pure.
function RC.Find(starts, opens, judge, done, opts)
    opts = opts or {}
    local depth, maxJudge = opts.depth or RC.DEPTH, opts.maxJudge or RC.MAX_JUDGE
    local best, judged = {}, 0
    local verdicts = {}
    local function Judge(q)
        if verdicts[q] == nil then
            if judged >= maxJudge then return nil end
            judged = judged + 1
            verdicts[q] = judge(q) or false
        end
        return verdicts[q] or nil
    end
    for _, s in ipairs(starts) do
        -- Breadth first: the first way found to a quest is the shortest.
        local queue, head, prev = { s }, 1, { [s] = false }
        local dist = { [s] = 0 }
        while head <= #queue do
            local q = queue[head]; head = head + 1
            local path
            local function Path()
                if path then return path end
                path = {}
                local c = q
                while c do table.insert(path, 1, c); c = prev[c] or nil end
                return path
            end
            if not done(q) then
                local j = Judge(q)
                local n = #(opens(q) or {})
                local row
                if j then
                    row = { kind = "gear", gain = j.gain or 0, text = j.text, exact = j.exact }
                elseif n >= RC.HUB and q ~= s then
                    row = { kind = "unlock", gain = 0, unlocks = n }
                end
                if row then
                    local p = Path()
                    local left = 0
                    for _, c in ipairs(p) do if not done(c) then left = left + 1 end end
                    row.start, row.target, row.path, row.left = s, q, p, left
                    local old = best[q]
                    if not old or left < old.left then best[q] = row end
                end
            end
            if dist[q] < depth then
                for _, o in ipairs(opens(q) or {}) do
                    o = tonumber(o)
                    if o and prev[o] == nil and o ~= s then
                        prev[o], dist[o] = q, dist[q] + 1
                        queue[#queue + 1] = o
                    end
                end
            end
        end
    end
    local out = {}
    for _, r in pairs(best) do out[#out + 1] = r end
    local function Value(r)
        local v = r.kind == "gear" and (0.2 + (r.gain or 0)) or (0.05 * (r.unlocks or 0))
        return v / math.max(1, r.left)
    end
    table.sort(out, function(a, b)
        local va, vb = Value(a), Value(b)
        if va ~= vb then return va > vb end
        return a.target < b.target
    end)
    return out
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end

function RC:Starts()
    local out, seen = {}, {}
    local function Add(q)
        q = tonumber(q)
        if q and not seen[q] and #out < RC.MAX_STARTS then seen[q] = true; out[#out + 1] = q end
    end
    local Tidy = E.QuestLogTidy
    for _, e in ipairs(Tidy and Tidy.LogQuests and Tidy:LogQuests() or {}) do Add(Plain(e.questID)) end
    local _, idx, guide = E:GetActiveStep()
    if guide and idx then
        for i = idx, math.min(#guide.steps, idx + 60) do
            local s = guide.steps[i]
            if s.action == "ACCEPT" and E:IsStepApplicable(s) then Add(s.questId) end
        end
    end
    local QI = E.QuestIntel
    for _, r in ipairs(QI and QI.Nearby and QI:Nearby(false) or {}) do Add(r.quest) end
    return out
end

function RC.Judge(q)
    local QF = E.QuestForecast
    local f = QF and QF.Forecast and QF:Forecast(q)
    if not f then return nil end
    local all = {}
    for _, j in ipairs(f.choices) do all[#all + 1] = j end
    for _, j in ipairs(f.items) do all[#all + 1] = j end
    local best = QF.Best(all)
    if not best then return nil end
    return { gain = best.gain or 0.1, text = QF.Text(best), exact = f.exact }
end

function RC:List()
    local now = GetTime and GetTime() or 0
    if self.cache and now - self.cache.at < RC.CACHE_SECONDS then return self.cache.list end
    if InCombatLockdown and InCombatLockdown() then return self.cache and self.cache.list or {} end
    local QG = E.QuestGraph
    local look = QG and QG:Look()
    if not look then return {} end
    local list = RC.Find(self:Starts(), look.opens, RC.Judge, Done)
    self.cache = { at = now, list = list }
    return list
end

local function Forget() RC.cache = nil end
E:OnGameEvent("QUEST_TURNED_IN", "QuestRewardChains", Forget)
E:OnGameEvent("PLAYER_EQUIPMENT_CHANGED", "QuestRewardChains", Forget)
E:OnGameEvent("PLAYER_LEVEL_UP", "QuestRewardChains", Forget)

function RC.RowText(r)
    local what
    if r.kind == "gear" then
        what = r.text .. (r.exact and "" or (" " .. L["(from our data, may differ)"]))
    else
        what = (L["%s opens %d quests"]):format(Title(r.target), r.unlocks or 0)
    end
    if r.start == r.target then
        return (L["%s: %s"]):format(Title(r.target), what)
    end
    return (L["Start with %s, %d quests to %s: %s"]):format(Title(r.start), r.left, Title(r.target), what)
end

-- Chains through one quest (for the knowledge center): { texts }.
function RC:Through(q)
    q = tonumber(q)
    local out = {}
    for _, r in ipairs(self:List()) do
        for _, c in ipairs(r.path) do
            if c == q and r.target ~= q then out[#out + 1] = RC.RowText(r); break end
        end
        if #out >= 2 then break end
    end
    return out
end

function RC:Print()
    local list = self:List()
    if #list == 0 then return Say(L["No chain from your quests leads to an upgrade or many more quests that we know of."]) end
    Say(L["Chains worth following (from your quests, your route and quests near you):"])
    for i, r in ipairs(list) do
        if i > RC.SHOW then break end
        AetherGuide.Out(("  %d. %s"):format(i, RC.RowText(r)))
    end
    Say(L["/ag chain graph <quest> maps any of them."])
end

E:RegisterOpportunitySource("questRewardChains", function(ctx)
    if not E:GetSetting("rewardForecast") then return {} end
    local out = {}
    for i, r in ipairs(RC:List()) do
        if i > 5 then break end
        out[#out + 1] = {
            id = "questChain:" .. r.target, kind = "quest",
            title = r.kind == "gear" and (L["Quest chain to a gear upgrade: %s"]):format(Title(r.target))
                or (L["Quest chain that opens %d quests: %s"]):format(r.unlocks or 0, Title(r.target)),
            why = RC.RowText(r) .. " " .. L["(about 10 minutes a quest)"],
            minutes = 10 * math.max(1, r.left), difficulty = 2,
            reward = r.kind == "gear" and math.min(1, 0.5 + (r.gain or 0)) or 0.4, relevance = 0.6,
            verified = false, command = "/ag chain graph " .. r.target,
        }
    end
    return out
end)
