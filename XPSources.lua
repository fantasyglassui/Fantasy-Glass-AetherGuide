-- AetherGuide/XPSources.lua
-- Experience source breakdown (8.0, 8152): where the experience you earn
-- comes from: quests, monsters, monsters in dungeons, exploring, and how
-- much of it was the rested bonus.
--
--   * Quests: the experience the game reports for each hand-in (QUEST_TURNED_IN).
--   * Monsters: the game's "X dies, you gain N experience" lines; inside a
--     dungeon they count as dungeon experience.
--   * Exploring: the game's "Discovered <place>: N experience gained" line.
--   * Rested bonus: how far your rested pool went down (GetXPExhaustion).
--   * Anything else your experience bar shows (escort events, other lines)
--     is "other": the bar's total minus what the lines above explain.
-- Kept per character as one small summary per level (at most 60 entries of
-- six numbers), nothing else: no names, places or times. On by default for
-- that reason ("Experience breakdown" in the Quests settings).
-- /ag lab xp shows it. The leveling lab uses your own monster share instead
-- of the route planner's assumption once there's enough of it.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local XS = {}
E.XPSources = XS

XS.KEYS = { "q", "k", "d", "e", "r", "t" } -- quests, monsters, dungeon monsters, exploring, rested bonus, bar total
XS.MAX_LEVELS = 60
XS.MIN_QUEST_XP = 20000  -- quest XP seen before your monster share is used
XS.MAX_RATIO = 3

E:RegisterSetting({
    key = "xpBreakdown", section = "quests", default = true,
    label = "Experience breakdown",
    tooltip = "Counts where your experience comes from (quests, monsters, dungeons, exploring, rested bonus), one small total per level, kept on this character only. /ag lab xp shows it.",
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function On() return E:GetSetting("xpBreakdown") ~= false end

---------------------------------------------------------------------------
-- Reading the game's lines (pure)
---------------------------------------------------------------------------

-- A game format string ("%s dies, you gain %d experience.") as a pattern
-- that captures its numbers. Pure.
function XS.Pattern(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local p = fmt:gsub("%%%d?%$?s", "\001")
    p = p:gsub("%%%d?%$?d", "\002")
    p = p:gsub("([%(%)%.%[%]%*%+%-%?%^%$%%])", "%%%1")
    p = p:gsub("\001", ".-")
    p = p:gsub("\002", "(%%d+)")
    return p
end

XS.KILL = XS.Pattern(rawget(_G, "COMBATLOG_XPGAIN_FIRSTPERSON")) or ".- dies, you gain (%d+) experience"
XS.EXPLORE = XS.Pattern(rawget(_G, "ERR_ZONE_EXPLORED_XP")) or "Discovered .-: (%d+) experience gained"
-- The pattern ends where the format's first number is captured: the rest of
-- the line (bonuses) may differ.
local function Head(p) return p and (p:match("^(.-%(%%d%+%))") or p) end
XS.KILL, XS.EXPLORE = Head(XS.KILL), Head(XS.EXPLORE)

-- "kill", n or "explore", n or nil for one chat line. Pure on the patterns.
function XS.Parse(msg)
    msg = Plain(msg)
    if type(msg) ~= "string" then return nil end
    local n = msg:match(XS.EXPLORE)
    if n then return "explore", tonumber(n) end
    n = msg:match(XS.KILL)
    if n then return "kill", tonumber(n) end
    return nil
end

-- Experience between two readings of the bar, across level-ups. Pure.
-- a = { level, xp, max } before, b after.
function XS.Gained(a, b)
    if not (a and b and a.level and b.level) then return 0 end
    if b.level == a.level then return math.max(0, (b.xp or 0) - (a.xp or 0)) end
    if b.level < a.level then return 0 end
    return math.max(0, (a.max or 0) - (a.xp or 0)) + (b.xp or 0)
end

-- Adds a summary into `into` (key -> number). Pure.
function XS.Add(into, rec)
    for _, k in ipairs(XS.KEYS) do into[k] = (into[k] or 0) + (tonumber(rec and rec[k]) or 0) end
    return into
end

-- Shares of a summary: { quests, monsters, dungeons, exploring, other, rested, total }. Pure.
function XS.Shares(rec)
    local q, k, d, e, r, t = rec.q or 0, rec.k or 0, rec.d or 0, rec.e or 0, rec.r or 0, rec.t or 0
    local named = q + k + d + e
    local total = math.max(t, named)
    local other = math.max(0, total - named)
    if total <= 0 then return nil end
    local function pct(x) return math.floor(x * 100 / total + 0.5) end
    return { quests = pct(q), monsters = pct(k), dungeons = pct(d), exploring = pct(e), other = pct(other),
        rested = pct(r), total = total, q = q, k = k, d = d, e = e, r = r, o = other }
end

---------------------------------------------------------------------------
-- Saved summary
---------------------------------------------------------------------------
XS.session = {}

function XS:Store()
    if not AetherGuideCharDB then return nil end
    local s = AetherGuideCharDB.xpSources
    if type(s) ~= "table" then s = {}; AetherGuideCharDB.xpSources = s end
    return s
end

local function Level() return math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end

function XS:Record(kind, amount, level)
    amount = tonumber(amount)
    if not On() or not amount or amount <= 0 then return end
    level = math.max(1, math.min(XS.MAX_LEVELS, tonumber(level) or Level()))
    local store = self:Store()
    if store then
        local rec = store[level]
        if type(rec) ~= "table" then rec = {}; store[level] = rec end
        rec[kind] = (rec[kind] or 0) + amount
    end
    self.session[kind] = (self.session[kind] or 0) + amount
end

-- Everything for the character (or one level): a summary table.
function XS:Total(level)
    local out = {}
    for l, rec in pairs(self:Store() or {}) do
        if type(rec) == "table" and (not level or l == level) then XS.Add(out, rec) end
    end
    return out
end

-- Your monsters' experience next to your quests' (dungeons included), once
-- you've handed in enough quests, or nil.
function XS:KillRatio()
    local t = self:Total()
    if (t.q or 0) < XS.MIN_QUEST_XP then return nil end
    return math.min(XS.MAX_RATIO, ((t.k or 0) + (t.d or 0)) / t.q)
end

---------------------------------------------------------------------------
-- The game's events
---------------------------------------------------------------------------
local function Bar()
    return { level = Level(), xp = tonumber(Plain(UnitXP and UnitXP("player"))) or 0,
        max = tonumber(Plain(UnitXPMax and UnitXPMax("player"))) or 0 }
end
local function Pool() return tonumber(Plain(GetXPExhaustion and GetXPExhaustion())) or 0 end
local function InDungeon()
    if not IsInInstance then return false end
    local inside, kind = IsInInstance()
    return Plain(inside) and (Plain(kind) == "party" or Plain(kind) == "raid") or false
end

XS.last, XS.pool = nil, nil
function XS:OnBar()
    local now, pool = Bar(), Pool()
    if self.last then
        local got = XS.Gained(self.last, now)
        if got > 0 then self:Record("t", got, self.last.level) end
        if self.pool and pool < self.pool and got > 0 then self:Record("r", math.min(got, self.pool - pool), self.last.level) end
    end
    self.last, self.pool = now, pool
end

function XS:OnChat(msg)
    local kind, n = XS.Parse(msg)
    if kind == "explore" then self:Record("e", n)
    elseif kind == "kill" then self:Record(InDungeon() and "d" or "k", n) end
end

E:OnGameEvent("PLAYER_ENTERING_WORLD", "XPSources", function() XS.last, XS.pool = Bar(), Pool() end)
E:OnGameEvent("PLAYER_XP_UPDATE", "XPSources", function() XS:OnBar() end)
E:OnGameEvent("UPDATE_EXHAUSTION", "XPSources", function()
    -- The pool grows while resting: only a drop with experience gained counts.
    local pool = Pool()
    if XS.pool == nil or pool > XS.pool then XS.pool = pool end
end)
E:OnGameEvent("CHAT_MSG_COMBAT_XP_GAIN", "XPSources", function(_, msg) XS:OnChat(msg) end)
E:OnGameEvent("CHAT_MSG_SYSTEM", "XPSources", function(_, msg) XS:OnChat(msg) end)
E:OnGameEvent("QUEST_TURNED_IN", "XPSources", function(_, _, xp) XS:Record("q", tonumber(Plain(xp))) end)

---------------------------------------------------------------------------
-- In words
---------------------------------------------------------------------------
function XS.Lines(rec)
    local s = XS.Shares(rec or {})
    if not s then return nil end
    local F = E.LevelingLab and E.LevelingLab.FormatXP or tostring
    local lines = {
        (L["Quests %d%%, monsters %d%%, dungeons %d%%, exploring %d%%, other %d%% (of %s XP)."])
            :format(s.quests, s.monsters, s.dungeons, s.exploring, s.other, F(s.total)),
    }
    if s.r > 0 then lines[#lines + 1] = (L["Rested bonus: %s XP (%d%%)."]):format(F(s.r), s.rested) end
    return lines, s
end

local function XPCommand(rest)
    if not On() then return Say(L["The experience breakdown is off (Quests settings, Experience breakdown)."]) end
    local level = Level()
    local want = tonumber(rest)
    local groups = {
        { L["This session"], XS.session },
        { (L["Level %d"]):format(want or level), XS:Total(want or level) },
        { L["This character"], XS:Total() },
    }
    local any = false
    for _, g in ipairs(groups) do
        local lines = XS.Lines(g[2])
        if lines then
            any = true
            Say(g[1] .. ": " .. lines[1])
            for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
        end
    end
    if not any then return Say(L["No experience counted yet. Play a little and look again."]) end
    local ratio = XS:KillRatio()
    if ratio then
        AetherGuide.Out("  " .. (L["The leveling lab uses your own monster share: %d%% of your quest experience."]):format(math.floor(ratio * 100 + 0.5)))
    end
end

if E.LevelingLab and E.LevelingLab.AddSub then
    E.LevelingLab:AddSub("xp", XPCommand, L["where your experience comes from: quests, monsters, dungeons, exploring"])
end
XS.Command = XPCommand
