-- AetherGuide/MoneyTrend.lua
-- Money trend (4.5): how much money you make an hour this session, and where
-- it came from: quest rewards, loot, selling to vendors, or anything else
-- (mail, trades, the auction house). Spending is counted too (vendors,
-- training, flights, anything else), so the hourly figure is what you are
-- really up or down.
--
-- Read from the game: every change of your money (PLAYER_MONEY) is put down
-- to what was going on at that moment (a quest just handed in, a loot window
-- or a merchant open, a trainer or flight master open). Kept per character
-- across /reload; a new session starts when you've been away 20 minutes.
--
-- Other features read it through Engine.MoneyTrend:
--   MT:Snapshot() -> { seconds, earned, spent, net, perHour (nil for the first
--                     5 minutes), earnedBy = { quests, loot, vendor, other },
--                     spentBy = { vendor, training, travel, other } }
--   MT:PerHour()  -> net copper an hour, or nil
--   MT:Line()     -> one short line for a panel, or nil
-- and Engine:RegisterCallback("MONEY_TREND_CHANGED", fn) hears every change.
-- /ag money prints it.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local MT = {}
Engine.MoneyTrend = MT

MT.EARN = { "quests", "loot", "vendor", "other" }
MT.SPEND = { "vendor", "training", "travel", "other" }
MT.MIN_SECONDS = 300     -- no hourly figure before five minutes of play
MT.NEW_SESSION = 1200    -- away this long (seconds): a new session
MT.QUEST_WINDOW = 3      -- seconds after a hand-in that money counts as its reward

local function Now() return (time and time()) or (os and os.time and os.time()) or 0 end
local function P(v) return Engine.Plain(v) end
local function Money() return tonumber(P(GetMoney and GetMoney())) end

-- "1g 20s", "-35s 10c": short, with a sign for losses. Pure.
function MT.Format(copper)
    copper = math.floor((tonumber(copper) or 0) + 0.5)
    local sign = copper < 0 and "-" or ""
    copper = math.abs(copper)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return ("%s%dg %ds"):format(sign, g, s) end
    if s > 0 then return ("%s%ds %dc"):format(sign, s, c) end
    return ("%s%dc"):format(sign, c)
end

-- Which source a change of money belongs to. Pure.
-- ctx = { now, questAt, quest, loot, merchant, trainer, taxi }
-- Returns "earn" or "spend", and the source.
function MT.Classify(delta, ctx)
    ctx = ctx or {}
    if delta >= 0 then
        if ctx.quest or (ctx.questAt and ctx.now and ctx.now - ctx.questAt <= MT.QUEST_WINDOW) then return "earn", "quests" end
        if ctx.loot then return "earn", "loot" end
        if ctx.merchant then return "earn", "vendor" end
        return "earn", "other"
    end
    if ctx.merchant then return "spend", "vendor" end
    if ctx.trainer then return "spend", "training" end
    if ctx.taxi then return "spend", "travel" end
    return "spend", "other"
end

local function Fresh(t)
    local s = { started = t, seen = t, earnedBy = {}, spentBy = {} }
    for _, k in ipairs(MT.EARN) do s.earnedBy[k] = 0 end
    for _, k in ipairs(MT.SPEND) do s.spentBy[k] = 0 end
    return s
end

-- The session record (per character, survives /reload).
function MT:State()
    local db = AetherGuideCharDB
    local s = db and db.moneyTrend or self.mem
    if type(s) ~= "table" or type(s.earnedBy) ~= "table" or type(s.spentBy) ~= "table" then
        s = Fresh(Now())
        if db then db.moneyTrend = s else self.mem = s end
    end
    return s
end

-- Start over (a new session, or /ag money reset).
function MT:Reset(t)
    local s = Fresh(t or Now())
    s.last = Money()
    if AetherGuideCharDB then AetherGuideCharDB.moneyTrend = s else self.mem = s end
    if Engine.FireEvent then Engine:FireEvent("MONEY_TREND_CHANGED", self:Snapshot()) end
    return s
end

MT.ctx = {}        -- { questAt }
MT.open = {}       -- quest reward, loot, merchant, trainer, taxi windows open now
MT.closedAt = {}   -- when each closed
MT.LINGER = 1      -- seconds a window still counts after it closes

-- What was going on at time t, for Classify.
function MT:Context(t)
    local ctx = { now = t, questAt = self.ctx.questAt }
    for _, k in ipairs({ "quest", "loot", "merchant", "trainer", "taxi" }) do
        ctx[k] = self.open[k] or (self.closedAt[k] and t - self.closedAt[k] <= MT.LINGER) or nil
    end
    return ctx
end

-- Money changed: put the difference down to a source.
function MT:Update(t)
    local now = Money()
    if not now then return end
    t = t or Now()
    local s = self:State()
    s.seen = t
    if not s.last then s.last = now return end
    local delta = now - s.last
    s.last = now
    if delta == 0 then return end
    local kind, source = MT.Classify(delta, self:Context(t))
    if kind == "earn" then
        s.earnedBy[source] = (s.earnedBy[source] or 0) + delta
    else
        s.spentBy[source] = (s.spentBy[source] or 0) - delta
    end
    if Engine.FireEvent then Engine:FireEvent("MONEY_TREND_CHANGED", self:Snapshot(t)) end
end

-- Logged in or reloaded: carry on, or start a new session after a break.
function MT:Resume(t)
    t = t or Now()
    local s = self:State()
    if not s.seen or t - s.seen > MT.NEW_SESSION then
        s = self:Reset(t)
    else
        -- Money that changed while we weren't looking (mail on another
        -- character, a reload mid-trade) isn't put down to anything.
        s.last = Money()
        s.seen = t
    end
end

local function Sum(t)
    local n = 0
    for _, v in pairs(t) do n = n + (tonumber(v) or 0) end
    return n
end

function MT:Snapshot(t)
    local s = self:State()
    t = t or Now()
    local seconds = math.max(0, t - (s.started or t))
    local earned, spent = Sum(s.earnedBy), Sum(s.spentBy)
    local out = { seconds = seconds, earned = earned, spent = spent, net = earned - spent,
                  earnedBy = {}, spentBy = {} }
    for k, v in pairs(s.earnedBy) do out.earnedBy[k] = v end
    for k, v in pairs(s.spentBy) do out.spentBy[k] = v end
    if seconds >= MT.MIN_SECONDS then out.perHour = out.net * 3600 / seconds end
    return out
end

function MT:PerHour(t) return self:Snapshot(t).perHour end

local EARN_NAMES = { quests = L["quests"], loot = L["loot"], vendor = L["vendor sales"], other = L["other"] }
local SPEND_NAMES = { vendor = L["vendors"], training = L["training"], travel = L["flights"], other = L["other"] }

-- "quests 60%, loot 30%, vendor sales 10%": the biggest first. Pure on a snapshot.
function MT.Shares(by, names, total)
    if not total or total <= 0 then return nil end
    local list = {}
    for k, v in pairs(by) do if v > 0 then list[#list + 1] = { k = k, v = v } end end
    table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.k < b.k end)
    local parts = {}
    for _, e in ipairs(list) do
        parts[#parts + 1] = ("%s %d%%"):format(names[e.k] or e.k, math.floor(e.v * 100 / total + 0.5))
    end
    return table.concat(parts, ", ")
end

-- One line for a panel: "About 1g 20s an hour (quests 60%, loot 40%)." or nil.
function MT:Line(t)
    local snap = self:Snapshot(t)
    if not snap.perHour then return nil end
    local shares = MT.Shares(snap.earnedBy, EARN_NAMES, snap.earned)
    if shares then
        return (L["About %s an hour (%s)."]):format(MT.Format(snap.perHour), shares)
    end
    return (L["About %s an hour."]):format(MT.Format(snap.perHour))
end

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSlash("money", function(rest)
    if (rest or ""):lower():match("^reset") then
        MT:Reset()
        return Say(L["money trend started over."])
    end
    local snap = MT:Snapshot()
    local minutes = math.floor(snap.seconds / 60)
    Say((L["this session (%d min): earned %s, spent %s, %s overall."]):format(minutes, MT.Format(snap.earned),
        MT.Format(snap.spent), MT.Format(snap.net)))
    local earned = MT.Shares(snap.earnedBy, EARN_NAMES, snap.earned)
    if earned then AetherGuide.Out("  " .. L["Earned from: "] .. earned) end
    local spent = MT.Shares(snap.spentBy, SPEND_NAMES, snap.spent)
    if spent then AetherGuide.Out("  " .. L["Spent on: "] .. spent) end
    if snap.perHour then
        AetherGuide.Out("  " .. (L["About %s an hour."]):format(MT.Format(snap.perHour)))
    else
        AetherGuide.Out("  " .. L["Play a few more minutes for an hourly figure."])
    end
end, L["money earned and spent this session, an hour and by source (/ag money reset starts over)"])

---------------------------------------------------------------------------
-- Events: what's going on when money changes.
---------------------------------------------------------------------------
local events = AetherGuide:EventFrame("MoneyTrend")
MT.frame = events
for _, e in ipairs({ "PLAYER_MONEY", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "QUEST_TURNED_IN", "QUEST_COMPLETE", "QUEST_FINISHED",
    "LOOT_OPENED", "LOOT_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "TRAINER_SHOW", "TRAINER_CLOSED",
    "TAXIMAP_OPENED", "TAXIMAP_CLOSED" }) do
    AetherGuide.SafeRegister(events, e)
end
local FLAGS = {
    QUEST_COMPLETE = { "quest", true }, QUEST_FINISHED = { "quest", false },
    LOOT_OPENED = { "loot", true }, LOOT_CLOSED = { "loot", false },
    MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
    TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer", false },
    TAXIMAP_OPENED = { "taxi", true }, TAXIMAP_CLOSED = { "taxi", false },
}
events:SetScript("OnEvent", Engine:Guard("moneyTrend", function(_, event)
    if event == "PLAYER_MONEY" then
        MT:Update()
    elseif event == "PLAYER_ENTERING_WORLD" then
        MT:Resume()
    elseif event == "PLAYER_LOGOUT" then
        MT:State().seen = Now() -- logging out or reloading: the break starts now
    elseif event == "QUEST_TURNED_IN" then
        MT.ctx.questAt = Now()
    elseif FLAGS[event] then
        local f = FLAGS[event]
        MT.open[f[1]] = f[2] or nil
        -- The money often lands just after the window closes: it still counts.
        if not f[2] then MT.closedAt[f[1]] = Now() end
    end
end))
