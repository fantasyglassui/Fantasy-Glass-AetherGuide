-- AetherGuide/RiskReward.lua
-- 6.0 #6030 Risk-versus-reward comparison: for each quest ahead on your
-- route, its risk against what it gives, so the bad deals stand out.
--
--   risk    the danger score (StepDanger.lua), with your own deaths and close
--           calls blended in (DangerEvidence.lua) and your personal
--           calibration (DangerCalibration.lua) when it's on
--   reward  the experience it gave last time (QuestRate.lua, learned from
--           your hand-ins) or the exact amount for a quest in your log,
--           against your usual quest at your level; its reward items (an
--           upgrade for you counts more, Gear.lua); and the quests it opens
--           on this route (their `pre`)
-- Nothing is guessed: a quest with no known experience says so.
--   /ag riskreward [all]   the quests ahead, worst deal first
-- On a Hardcore character a line under a step that's a bad deal: rated
-- deadly for little reward.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RW = {}
E.RiskReward = RW

RW.LOOK = 200         -- steps looked at ahead
RW.SHOW = 8
RW.BAD = 3            -- reward under this on a high-risk quest: a bad deal
RW.NEAR_LEVEL = 3     -- quests within this many levels count for "your usual"
RW.MIN_USUAL = 3      -- quests needed to know your usual

E:RegisterSetting({ key = "riskReward", section = "safety", default = false, hardcoreOnly = true,
    label = L["Point out risky quests that give little"],
    tooltip = L["Under a quest rated deadly that gives little (experience you learned from your hand-ins, items, follow-up quests), say it's a bad deal. On by itself for Hardcore characters. /ag riskreward compares every quest ahead."] })

local function P(v) return E.Plain(v) end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- Your usual quest experience near a level: the middle of the quests you
-- handed in within RW.NEAR_LEVEL levels. data: QuestRate's { [q] = { xp, level } }.
function RW.Usual(data, level)
    local list = {}
    for _, r in pairs(data or {}) do
        if type(r) == "table" and tonumber(r.xp) and r.xp > 0 and (not level or not r.level or math.abs(r.level - level) <= RW.NEAR_LEVEL) then
            list[#list + 1] = r.xp
        end
    end
    if #list < RW.MIN_USUAL then return nil end
    table.sort(list)
    local n = #list
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- Reward points (0-10) from what's known: xp and usual (either may be nil),
-- items (count), upgrade (true when one is better than what you wear),
-- opens (quests it leads to). Returns points and whether the xp was known.
function RW.Reward(xp, usual, items, upgrade, opens)
    local pts, known = 0, false
    if tonumber(xp) and tonumber(usual) and usual > 0 then
        pts, known = math.min(6, 3 * xp / usual), true
    elseif tonumber(xp) then
        known = true
        pts = 3
    else
        pts = 2 -- unknown: neither good nor bad
    end
    if upgrade then pts = pts + 3 elseif (tonumber(items) or 0) > 0 then pts = pts + 1 end
    pts = pts + math.min(3, 1.5 * (tonumber(opens) or 0))
    return math.min(10, pts), known
end

-- "bad", "fair" or "good". Pure.
function RW.Deal(rating, risk, reward)
    if rating == "high" and reward < RW.BAD then return "bad" end
    if reward >= (risk or 0) then return "good" end
    return "fair"
end

-- How many quests on the route need this one first. Pure over a guide.
function RW.Opens(guide, q)
    local n, seen = 0, {}
    for _, s in ipairs(guide and guide.steps or {}) do
        if s.action == "ACCEPT" and s.questId and not seen[s.questId] and type(s.pre) == "table" then
            for _, p in ipairs(s.pre) do
                if p == q then n = n + 1; seen[s.questId] = true; break end
            end
        end
    end
    return n
end

---------------------------------------------------------------------------
-- Reading what's known
---------------------------------------------------------------------------
local function LogXP(q)
    if not GetQuestLogRewardXP then return nil end
    local onQuest = C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q)
    if not onQuest then return nil end
    local ok, xp = pcall(GetQuestLogRewardXP, q)
    xp = ok and tonumber(P(xp))
    return xp and xp > 0 and xp or nil
end

-- The quest's experience: from your log (exact), else what it gave last time.
function RW:XP(q)
    local xp = LogXP(q)
    if xp then return xp, "log" end
    local QR = E.QuestRate
    local r = QR and QR.Data and QR.Data()[q]
    if type(r) == "table" and tonumber(r.xp) and r.xp > 0 then return r.xp, "last" end
    return nil
end

-- Reward items (ids from the reward data) and whether one is an upgrade.
function RW:Items(q)
    local ids = E.GuideRewardIndex and E.GuideRewardIndex[q]
    if type(ids) ~= "table" then
        local RP = E.RewardPreview
        ids = RP and RP.FromData and RP:FromData(q) or {}
    end
    local upgrade = false
    local G = E.Gear
    if G and G.Compare then
        local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        for _, id in ipairs(ids) do
            local link = get and select(2, get(id))
            if link then
                local ok, c = pcall(G.Compare, G, P(link))
                if ok and type(c) == "table" and (tonumber(c.gain) or 0) > 0 then upgrade = true; break end
            end
        end
    end
    return #ids, upgrade
end

-- One quest's comparison: { questId, idx, rating, risk, reward, deal, xp, xpFrom, items, upgrade, opens, why }.
function RW:Compare(step, guide, idx, usual)
    local DE = E.DangerEvidence
    local rating, risk, why
    if DE and DE.RateStep then rating, risk, why = DE:RateStep(step)
    elseif E.StepDanger then rating, risk, why = E.StepDanger:Rate(step) end
    local q = step.questId
    local xp, from = self:XP(q)
    local items, upgrade = self:Items(q)
    local opens = RW.Opens(guide, q)
    local reward, known = RW.Reward(xp, usual, items, upgrade, opens)
    risk = tonumber(risk) or 0
    return { questId = q, idx = idx, rating = rating or "low", risk = risk, reward = reward, xpKnown = known,
        deal = RW.Deal(rating, risk, reward), xp = xp, xpFrom = from, items = items, upgrade = upgrade, opens = opens, why = why }
end

function RW:MyUsual()
    local QR = E.QuestRate
    return RW.Usual(QR and QR.Data and QR.Data() or {}, P(UnitLevel and UnitLevel("player")) or nil)
end

-- The quests ahead, worst deal first.
function RW:Ahead(guide, idx)
    local out, seen = {}, {}
    if not (guide and guide.steps) then return out end
    local usual = self:MyUsual()
    local list = E.GetUpcomingSteps and E:GetUpcomingSteps(guide, idx or 1, RW.LOOK, RW.LOOK * 2) or {}
    for _, i in ipairs(list) do
        local s = guide.steps[i]
        if s.questId and not seen[s.questId] and (s.action == "ACCEPT" or s.action == "COMPLETE") then
            seen[s.questId] = true
            out[#out + 1] = self:Compare(s, guide, i, usual)
        end
    end
    local order = { bad = 1, fair = 2, good = 3 }
    table.sort(out, function(a, b)
        if order[a.deal] ~= order[b.deal] then return order[a.deal] < order[b.deal] end
        local da, db = a.risk - a.reward, b.risk - b.reward
        if da ~= db then return da > db end
        return a.idx < b.idx
    end)
    return out
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local DEAL = { bad = L["bad deal"], fair = L["fair"], good = L["worth it"] }
local RATING = { low = L["low"], medium = L["medium"], high = L["high"] }

local function FormatXP(n)
    if E.Pace and E.Pace.FormatXP then return E.Pace.FormatXP(n) end
    return tostring(math.floor(n + 0.5))
end

-- What it gives, in words: "1,200 XP, an upgrade, opens 2 quests". Pure apart from L.
function RW.Gives(c)
    local parts = {}
    if c.xp then parts[#parts + 1] = (L["%s XP"]):format(FormatXP(c.xp)) else parts[#parts + 1] = L["XP not known yet"] end
    if c.upgrade then parts[#parts + 1] = L["an upgrade"]
    elseif (c.items or 0) > 0 then parts[#parts + 1] = L["an item"]
    else parts[#parts + 1] = L["no item"] end
    if c.opens == 1 then parts[#parts + 1] = L["leads to 1 more quest"]
    elseif (c.opens or 0) > 1 then parts[#parts + 1] = (L["leads to %d more quests"]):format(c.opens) end
    return table.concat(parts, ", ")
end

local function QuestName(guide, q)
    local SC = E.SkipChain
    return SC and SC.QuestName and SC.QuestName(guide, q) or (E.QuestTitle and E:QuestTitle(q)) or ("#" .. tostring(q))
end

E:RegisterSlash("riskreward", function(rest)
    local _, idx, guide = E:GetActiveStep()
    if not guide then return E:Print(L["No guide is active."]) end
    local all = tostring(rest or ""):lower():match("all") ~= nil
    local list = RW:Ahead(guide, idx)
    if #list == 0 then return E:Print(L["No quests ahead on your route."]) end
    E:Print(L["Risk against reward for the quests ahead, worst deal first:"])
    local shown = 0
    for _, c in ipairs(list) do
        if all or c.deal ~= "good" or shown < 3 then
            shown = shown + 1
            AetherGuide.Out(("  %s (step %d): %s. %s: %s. %s"):format(QuestName(guide, c.questId), c.idx, DEAL[c.deal],
                L["Risk"], RATING[c.rating] or c.rating, (L["Gives %s."]):format(RW.Gives(c))))
            if shown >= (all and 40 or RW.SHOW) then break end
        end
    end
    AetherGuide.Out("  " .. L["/ag danger skip leaves out the step's quest; /ag riskreward all lists every quest."])
end, L["risk against reward for each quest ahead, so you can skip the bad deals"])

local cache = setmetatable({}, { __mode = "k" })
E:RegisterNoteLine("riskReward", function(step, guide, idx)
    if not E:HardcoreOnly("riskReward") or type(step) ~= "table" or not step.questId then return nil end
    if not (step.action == "ACCEPT" or step.action == "COMPLETE") then return nil end
    if cache[step] ~= nil then return cache[step] or nil end
    guide = guide or E:GetActiveGuide()
    local c = RW:Compare(step, guide, idx or 0, RW:MyUsual())
    local text
    if c.deal == "bad" then
        text = E:ThemeText("|cffffcc66") .. (L["Bad deal: rated deadly, and it gives %s. /ag danger skip leaves it out."]):format(RW.Gives(c)) .. "|r"
    end
    cache[step] = text or false
    return text
end, 21)

local function Reset() cache = setmetatable({}, { __mode = "k" }) end
-- The step, the guide, your level, a danger setting or skip (6.0 final #03).
E:RegisterCallback("ROUTE_CACHES_STALE", Reset)
E:RegisterCallback("SURVIVAL_INCIDENT", Reset)
