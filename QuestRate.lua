-- AetherGuide/QuestRate.lua
-- Quest XP per minute (4.5). While a guide is active, the time each step is
-- current goes to that step's quest (pickup, objectives and hand-in alike).
-- When you hand the quest in, the experience the game gave for it
-- (QUEST_TURNED_IN) and that time are kept for your account:
--   AetherGuideDB.questRate[questId] = { xp, sec, level }
-- Next time a step for that quest comes up (on any character), the step
-- says what it gave last time and how much that was a minute, and marks it
-- slow when it gave less than half your usual rate. Nothing is guessed: a
-- quest you haven't handed in with AetherGuide running has no line.
-- /ag xprate lists your slowest quests.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local QR = {}
Engine.QuestRate = QR

QR.AFK_SECONDS = 15 * 60 -- a step current longer than this was time away
QR.MIN_SECONDS = 20      -- quicker hand-ins (picked up and handed in at once) aren't timed
QR.SLOW_SHARE = 0.5      -- slower than half your usual rate is "slow"
QR.MIN_FOR_USUAL = 5     -- quests timed before "usual" means anything
QR.clock = function() return GetTime and GetTime() or os.clock() end

Engine:RegisterSetting({
    key = "questXpRate", section = "quests", default = true,
    label = "Quest XP per minute",
    tooltip = "Under a quest's steps, the experience it gave you last time and how much that was a minute, so slow quests stand out. Learned from the quests you hand in.",
})

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
function QR.Data()
    if not AetherGuideDB then return {} end
    if type(AetherGuideDB.questRate) ~= "table" then AetherGuideDB.questRate = {} end
    return AetherGuideDB.questRate
end

-- Reward observations are useful even when there is no reliable quest timer.
function QR.RewardData()
    if not AetherGuideDB then return {} end
    if type(AetherGuideDB.questXPRewards) ~= "table" then AetherGuideDB.questXPRewards = {} end
    return AetherGuideDB.questXPRewards
end

-- Seconds spent so far on quests not handed in yet (per character, so a
-- reload or logout doesn't lose them).
local function Open()
    local cdb = AetherGuideCharDB
    if not cdb then return {} end
    if type(cdb.questRateOpen) ~= "table" then cdb.questRateOpen = {} end
    return cdb.questRateOpen
end

-- XP a minute. Pure.
function QR.PerMinute(xp, sec)
    xp, sec = tonumber(xp), tonumber(sec)
    if not xp or not sec or xp <= 0 or sec <= 0 then return nil end
    return xp * 60 / sec
end

-- The middle rate of every timed quest, or nil with too few. Pure over a table.
function QR.Usual(data)
    local rates = {}
    for _, r in pairs(data or {}) do
        local pm = type(r) == "table" and QR.PerMinute(r.xp, r.sec)
        if pm then rates[#rates + 1] = pm end
    end
    if #rates < QR.MIN_FOR_USUAL then return nil end
    table.sort(rates)
    local n = #rates
    if n % 2 == 1 then return rates[(n + 1) / 2] end
    return (rates[n / 2] + rates[n / 2 + 1]) / 2
end

---------------------------------------------------------------------------
-- Timing
---------------------------------------------------------------------------
QR.current = nil -- { quest, started }

function QR:Close()
    local cur = self.current
    self.current = nil
    if not cur then return end
    local elapsed = self.clock() - cur.started
    if elapsed < 0 or elapsed > self.AFK_SECONDS then return end
    local open = Open()
    open[cur.quest] = (tonumber(open[cur.quest]) or 0) + elapsed
end

function QR:Begin(step)
    local q = step and tonumber(step.questId)
    if self.current and q and self.current.quest == q then return end
    self:Close()
    if q and AetherGuideCharDB then self.current = { quest = q, started = self.clock() } end
end

-- The game handed a quest in and gave xp for it.
function QR:TurnedIn(questId, xp)
    questId, xp = tonumber(questId), tonumber(xp)
    if not questId or questId <= 0 or questId % 1 ~= 0 then return nil end
    if self.current and self.current.quest == questId then
        self:Close()
        self.current = { quest = questId, started = self.clock() }
    end
    local open = Open()
    local sec = tonumber(open[questId])
    open[questId] = nil
    if not xp or xp <= 0 or xp >= math.huge or xp ~= xp then return nil end
    local level = UnitLevel and Engine.Plain(UnitLevel("player"))
    if type(level) == "number" and level >= 1 and level < math.huge and level % 1 == 0 then
        self.RewardData()[questId] = { xp = xp, level = level }
    end
    if not sec or sec < self.MIN_SECONDS then return nil end
    local rec = { xp = xp, sec = math.floor(sec + 0.5), level = type(level) == "number" and level or nil }
    self.Data()[questId] = rec
    return rec
end

---------------------------------------------------------------------------
-- The line under the step
---------------------------------------------------------------------------
local function FormatXP(n) return Engine.Pace and Engine.Pace.FormatXP and Engine.Pace.FormatXP(n) or tostring(math.floor(n + 0.5)) end
local function FormatTime(s)
    local m = math.floor(s / 60 + 0.5)
    if m < 1 then return L["under a minute"] end
    return (L["%d min"]):format(m)
end

local usualCache, usualAt
function QR:UsualRate()
    local now = self.clock()
    if usualAt and now - usualAt < 30 then return usualCache end
    usualCache, usualAt = QR.Usual(self.Data()), now
    return usualCache
end

function QR:Line(step)
    if not Engine:GetSetting("questXpRate") or not step then return nil end
    local q = tonumber(step.questId)
    local rec = q and self.Data()[q]
    if type(rec) ~= "table" then return nil end
    local pm = QR.PerMinute(rec.xp, rec.sec)
    if not pm then return nil end
    local text = (L["Last time: %s XP in %s (%s XP a minute)."]):format(FormatXP(rec.xp), FormatTime(rec.sec), FormatXP(pm))
    local usual = self:UsualRate()
    if usual and pm < usual * QR.SLOW_SHARE then
        text = text .. " " .. (L["Slow: your usual is %s a minute."]):format(FormatXP(usual))
        return AetherGuide:ThemeText("|cffffb366") .. text .. "|r"
    end
    return AetherGuide:ThemeText("|cff99aabb") .. text .. "|r"
end
Engine:RegisterNoteLine("questXpRate", function(step) return QR:Line(step) end, 42)

-- Slowest timed quests first: { { id, xp, sec, pm } }.
function QR:Slowest(n)
    local list = {}
    for id, r in pairs(self.Data()) do
        local pm = type(r) == "table" and QR.PerMinute(r.xp, r.sec)
        if pm then list[#list + 1] = { id = id, xp = r.xp, sec = r.sec, pm = pm } end
    end
    table.sort(list, function(a, b) return a.pm < b.pm end)
    while n and #list > n do table.remove(list) end
    return list
end

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSlash("xprate", function(rest)
    -- 7.0 (7015): /ag xprate next [steps], the experience forecast (QuestXP.lua).
    if tostring(rest or ""):match("^%s*campaign%s*$") and Engine.QuestXP then
        return Engine.QuestXP:PrintCampaignCheckpoints()
    end
    local nextWord = tostring(rest or ""):match("^%s*next%s*(%d*)")
    if nextWord and Engine.QuestXP then return Engine.QuestXP:Print(tonumber(nextWord)) end
    local list = QR:Slowest(10)
    if #list == 0 then return Say(L["no quests timed yet. Hand in quests with a guide running and they show here."]) end
    Say(L["your slowest quests for the XP (from your own hand-ins):"])
    for _, r in ipairs(list) do
        AetherGuide.Out(("  %s: %s XP in %s (%s a minute)"):format(Engine:QuestTitle(r.id) or ("#" .. r.id),
            FormatXP(r.xp), FormatTime(r.sec), FormatXP(r.pm)))
    end
end, L["your slowest quests for the experience they give"])

Engine:RegisterCallback("STEP_CHANGED", function() QR:Begin((Engine:GetActiveStep())) end)
Engine:RegisterCallback("GUIDE_COMPLETED", function() QR:Close() end)

if CreateFrame then
    local events = AetherGuide:EventFrame("QuestRate")
    AetherGuide.SafeRegister(events, "QUEST_TURNED_IN")
    AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
    AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
    events:SetScript("OnEvent", Engine:Guard("questXpRate", function(_, event, a1, a2)
        if event == "QUEST_TURNED_IN" then
            QR:TurnedIn(Engine.Plain(a1), Engine.Plain(a2))
        elseif event == "PLAYER_LOGOUT" then
            QR:Close()
        elseif not QR.current then
            QR:Begin((Engine:GetActiveStep()))
        end
    end))
end
