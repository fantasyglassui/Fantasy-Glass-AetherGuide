-- AetherGuide/ActivityLog.lua
-- The adventure log (6.0, gameplay analytics): one shared, opt-in log of
-- your play that the reports in AdventureStats.lua read.
--
--   * Off until you turn on "Adventure log" (Other). Nothing is listened to
--     or saved while it's off. /ag activity clear empties it.
--   * Saved per character in AetherGuideCharDB.adventureLog:
--       events  the latest KEEP_EVENTS things that happened (quests handed
--               in, levels, deaths, guides finished, dungeon runs, and what
--               other features log), oldest dropped first;
--       days    one small roll-up per day (KEEP_DAYS, oldest dropped): time
--               played split into travel / combat / questing / idle, XP by
--               source, quests, levels, deaths and gold in and out. Days
--               older than DETAIL_DAYS keep only their numbers (zones and
--               guides are dropped), so a year fits in a small file;
--       zoneYear time in each zone per year (top KEEP_ZONE_YEAR), for the
--               year in review;
--       records your bests that aren't in the day roll-ups.
--   * How a second is counted (AL.Classify): fighting is combat; a flight
--     path is travel; moving with nothing done for TRAVEL_AFTER seconds is
--     travel; standing still with nothing done for IDLE_AFTER seconds, or
--     the game's away flag, is idle; anything else (killing, looting,
--     talking, moving between quest monsters) is questing. "Something done"
--     is a game event: XP, loot, a quest update, a quest giver, a vendor,
--     the end of a fight, a step ticked off.
--   * Other features log their own events with
--       AetherGuide:LogActivity(kind, value, info)
--     kind: a short word ("closecall", "discovery", "craft"...), value: a
--     number or nil, info: a short text or nil. It does nothing (returns
--     false) while the log is off. Kinds the log knows ("quest", "level",
--     "death", "guide", "dungeon") also count in the day's roll-up; any
--     other kind is counted per day under extra[kind] = { n, sum }.
-- Ticks run on the shared navigation scheduler (every TICK seconds), never
-- every frame.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AL = {}
E.ActivityLog = AL

AL.SCHEMA = 1
AL.KEEP_EVENTS = 300
AL.KEEP_DAYS = 400
AL.DETAIL_DAYS = 35       -- days kept with zones and guides
AL.KEEP_ZONES = 4         -- zones per day
AL.KEEP_GUIDES = 3        -- guides per day
AL.KEEP_EXTRA = 12        -- other features' kinds per day
AL.KEEP_ZONE_YEAR = 20    -- zones per year
AL.TICK = 2               -- seconds between ticks
AL.MAX_DT = 10            -- most one tick may add (no catch-up after a loading screen)
AL.MOVE_YARDS = 1.5       -- yards a second: slower is standing still
AL.TRAVEL_AFTER = 30      -- moving this long with nothing done is travel
AL.IDLE_AFTER = 120       -- standing this long with nothing done is idle
AL.INFO_LEN = 80

AL.clock = function() return (GetTime and GetTime()) or os.clock() end
AL.now = function() return (time and time()) or os.time() end
local function Date(fmt, t) return (date or os.date)(fmt, t) end

local function finite(n) return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge end

E:RegisterSetting({
    key = "adventureLogging", section = "other", default = false,
    label = L["Adventure log"],
    tooltip = L["Keep a log of your play on this computer: time spent traveling, fighting, questing and idle, XP, quests, deaths and gold, day by day. It feeds /ag activity: your timeline, XP an hour, travel, pace, week, forecast, records and year in review. /ag activity clear empties it."],
    onChange = function(v) AL:SetOn(v == true) end,
})

function AL:On() return E:GetSetting("adventureLogging") == true end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
function AL.Log()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    local log = AetherGuideCharDB.adventureLog
    if type(log) ~= "table" or log.schema ~= AL.SCHEMA then
        log = { schema = AL.SCHEMA, events = {}, days = {}, zoneYear = {}, records = {} }
        AetherGuideCharDB.adventureLog = log
    end
    log.events = type(log.events) == "table" and log.events or {}
    log.days = type(log.days) == "table" and log.days or {}
    log.zoneYear = type(log.zoneYear) == "table" and log.zoneYear or {}
    log.records = type(log.records) == "table" and log.records or {}
    return log
end

-- The log as saved, without making one (reports read it while it's off).
function AL.Peek()
    local log = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.adventureLog
    if type(log) ~= "table" or log.schema ~= AL.SCHEMA then return nil end
    return AL.Log()
end

function AL:Clear()
    if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.adventureLog = nil end
    self.session = nil
    self.last = {}
    if self:On() then self:StartSession() end
end

-- 20261210 for a time. Pure.
function AL.DayKey(t) return tonumber(Date("%Y%m%d", t or AL.now())) end
-- The time at noon of a day key (for dates and weeks). Pure.
function AL.DayTime(key)
    key = tonumber(key)
    if not key then return nil end
    local y, m, d = math.floor(key / 10000), math.floor(key / 100) % 100, key % 100
    return ((time and time({ year = y, month = m, day = d, hour = 12 })) or os.time({ year = y, month = m, day = d, hour = 12 }))
end

-- Keep the largest n entries of a { key = number } table. Pure (in place).
function AL.Trim(t, n)
    local count = 0
    for _ in pairs(t) do count = count + 1 end
    while count > n do
        local low, lowKey
        for k, v in pairs(t) do
            local s = type(v) == "table" and (v.s or 0) or v
            if not low or s < low then low, lowKey = s, k end
        end
        t[lowKey] = nil
        count = count - 1
    end
end

-- Runs when a new day starts: drops the oldest days past KEEP_DAYS, the
-- detail of days past DETAIL_DAYS, trims finished days to their top zones
-- and guides, and past years to their top zones. (Today and this year grow
-- freely, so a zone you've just entered can catch up.) Pure on the log.
function AL.Compact(log, today)
    local keys = {}
    for k in pairs(log.days) do keys[#keys + 1] = k end
    table.sort(keys)
    while #keys > AL.KEEP_DAYS do log.days[table.remove(keys, 1)] = nil end
    local todayAt = AL.DayTime(today)
    local cut = todayAt and (todayAt - AL.DETAIL_DAYS * 86400)
    for _, k in ipairs(keys) do
        local d = log.days[k]
        if k ~= today then
            if cut and (AL.DayTime(k) or 0) < cut then
                d.zones, d.travelZones, d.guides, d.extra = nil, nil, nil, nil
            else
                if d.zones then AL.Trim(d.zones, AL.KEEP_ZONES) end
                if d.travelZones then AL.Trim(d.travelZones, AL.KEEP_ZONES) end
                if d.guides then AL.Trim(d.guides, AL.KEEP_GUIDES) end
            end
        end
    end
    local year = today and math.floor(today / 10000)
    for y, zy in pairs(log.zoneYear) do
        if y ~= year and type(zy) == "table" then AL.Trim(zy, AL.KEEP_ZONE_YEAR) end
    end
end

-- Today's roll-up (made when the first thing happens on a new day).
function AL.Day(log, t)
    t = t or AL.now()
    local key = AL.DayKey(t)
    local d = log.days[key]
    if not d then
        d = { at = t }
        log.days[key] = d
        AL.Compact(log, key)
    end
    return d, key
end

local function Add(d, field, n)
    if finite(n) and n ~= 0 then d[field] = (d[field] or 0) + n end
end
AL.Add = Add

---------------------------------------------------------------------------
-- Counting time (pure parts first)
---------------------------------------------------------------------------
-- f = { combat, taxi, away, yards, dt, sinceAction }. Returns "combat",
-- "travel", "idle" or "questing".
function AL.Classify(f)
    f = f or {}
    if f.combat then return "combat" end
    if f.taxi then return "travel" end
    if f.away then return "idle" end
    local since = tonumber(f.sinceAction) or math.huge
    local moving = tonumber(f.yards) and tonumber(f.dt) and f.dt > 0 and f.yards / f.dt >= AL.MOVE_YARDS
    if moving then
        return since >= AL.TRAVEL_AFTER and "travel" or "questing"
    end
    if since >= AL.IDLE_AFTER then return "idle" end
    return "questing"
end

-- Add dt seconds of a kind to a day. where = { zone, guide, flight }.
function AL.AddTime(log, d, kind, dt, where, year)
    if not (finite(dt) and dt > 0) then return end
    where = where or {}
    Add(d, "play", dt)
    Add(d, kind, dt)
    if kind == "travel" and where.flight then Add(d, "flight", dt) end
    local zone = where.zone and tostring(where.zone)
    if zone then
        d.zones = d.zones or {}
        d.zones[zone] = (d.zones[zone] or 0) + dt
        if kind == "travel" then
            d.travelZones = d.travelZones or {}
            d.travelZones[zone] = (d.travelZones[zone] or 0) + dt
        end
        if year then
            local zy = log.zoneYear[year] or {}
            log.zoneYear[year] = zy
            zy[zone] = (zy[zone] or 0) + dt
        end
    end
    if where.guide and kind ~= "idle" then
        d.guides = d.guides or {}
        local g = d.guides[where.guide] or { s = 0, x = 0 }
        d.guides[where.guide] = g
        g.s = g.s + dt
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local KNOWN = { quest = "quests", level = "levels", death = "deaths", guide = "guides finished", dungeon = "dungeon runs" }
AL.KNOWN = KNOWN

-- Write one event: the timeline entry and the day's roll-up. Pure on the log.
function AL.Record(log, t, kind, value, info)
    if type(kind) ~= "string" or not kind:match("^[%a_][%w_]*$") or #kind > 24 then return false end
    if value ~= nil and not finite(value) then value = nil end
    if type(info) == "number" then info = tostring(info) end
    if type(info) ~= "string" then info = nil end
    if info and #info > AL.INFO_LEN then info = info:sub(1, AL.INFO_LEN) end
    local ev = log.events
    ev[#ev + 1] = { at = t, kind = kind, value = value, info = info }
    while #ev > AL.KEEP_EVENTS do table.remove(ev, 1) end
    local d = AL.Day(log, t)
    if kind == "quest" then Add(d, "quests", 1)
    elseif kind == "level" then Add(d, "levels", 1)
    elseif kind == "death" then Add(d, "deaths", 1)
    elseif kind == "guide" then Add(d, "guidesDone", 1)
    elseif kind == "dungeon" then Add(d, "runs", 1)
    else
        d.extra = d.extra or {}
        local x = d.extra[kind]
        if not x then
            local n = 0
            for _ in pairs(d.extra) do n = n + 1 end
            if n >= AL.KEEP_EXTRA then return true end
            x = { n = 0, v = 0 }
            d.extra[kind] = x
        end
        x.n = x.n + 1
        if value then x.v = x.v + value end
    end
    return true
end

-- The shared API: AetherGuide:LogActivity(kind, value, info). True when
-- it was written (the log is on and the kind is a word).
function AL:LogEvent(kind, value, info)
    if not self:On() then return false end
    local log = AL.Log()
    if not log then return false end
    return AL.Record(log, AL.now(), kind, value, info)
end
function E:LogActivity(kind, value, info) return AL:LogEvent(kind, value, info) end
function E:ActivityLogging() return AL:On() end

-- Experience gained between two looks, across level-ups. Pure.
-- a, b = { level, xp, max }
function AL.XPGained(a, b, xpFor)
    if not (a and b and a.level and b.level) then return 0 end
    if b.level == a.level then return math.max(0, (b.xp or 0) - (a.xp or 0)) end
    if b.level < a.level then return 0 end
    local gained = math.max(0, (a.max or 0) - (a.xp or 0)) + (b.xp or 0)
    for l = a.level + 1, b.level - 1 do gained = gained + ((xpFor and xpFor(l)) or 0) end
    return gained
end

-- The experience in a "Kobold dies, you gain 45 experience" line. Pure.
-- Returns xp, killed (a monster died, not a bonus or a group share).
local XP_FORMATS = { "COMBATLOG_XPGAIN_EXHAUSTION1", "COMBATLOG_XPGAIN_EXHAUSTION2", "COMBATLOG_XPGAIN_EXHAUSTION4",
    "COMBATLOG_XPGAIN_EXHAUSTION5", "COMBATLOG_XPGAIN_FIRSTPERSON" }
local patterns
local function ToPattern(fmt)
    local p = fmt:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%s", ".-"):gsub("%%%%d", "(%%d+)")
    return "^" .. p
end
function AL.ParseKillXP(msg)
    if type(msg) ~= "string" then return nil end
    if not patterns then
        patterns = {}
        for _, name in ipairs(XP_FORMATS) do
            local f = _G[name]
            if type(f) == "string" and f:find("%d", 1, true) then patterns[#patterns + 1] = ToPattern(f) end
        end
    end
    for _, p in ipairs(patterns) do
        local n = msg:match(p)
        if n then return tonumber(n), true end
    end
    local n = msg:match("(%d+) experience")
    if n then return tonumber(n), msg:find(" dies", 1, true) ~= nil end
    return nil
end

---------------------------------------------------------------------------
-- Live: the session, the tick and the game events
---------------------------------------------------------------------------
AL.last = {}
AL.lastAction = nil

local function P(v) return E.Plain(v) end
local function PlayerXP()
    return { level = tonumber(P(UnitLevel and UnitLevel("player"))) or 1,
             xp = tonumber(P(UnitXP and UnitXP("player"))) or 0,
             max = tonumber(P(UnitXPMax and UnitXPMax("player"))) or 0 }
end
local function Money() return tonumber(P(GetMoney and GetMoney())) end
local function XPFor(l) return E.Pace and E.Pace.XPForLevel and E.Pace.XPForLevel(l) or 0 end

function AL:Acted() self.lastAction = self.clock() end

-- The session: kept in the log too, so a /reload carries on with it.
AL.RESUME = 10 * 60
function AL:StartSession()
    local log = AL.Log()
    if not log then return nil end
    local t = self.now()
    local cur = log.current
    if type(cur) == "table" and finite(cur.seen) and t - cur.seen <= AL.RESUME then
        self.session = cur
    else
        self.session = { start = t, seen = t, play = 0, active = 0, xp = 0 }
        log.current = self.session
    end
    self.xpLook = PlayerXP()
    self.money = Money()
    local d = AL.Day(log, t)
    d.firstLevel = d.firstLevel or self.xpLook.level
    d.lastLevel = self.xpLook.level
    self:Acted()
    return self.session
end

function AL:Where()
    local zone = C_Map and C_Map.GetBestMapForUnit and tonumber(P(C_Map.GetBestMapForUnit("player")))
    local _, _, guide = E:GetActiveStep()
    return { zone = zone, guide = guide and guide.id }
end

function AL:Tick()
    local log = AL.Log()
    if not log then return end
    if not self.session then self:StartSession() end
    local now = self.clock()
    local cont, x, y = E:GetPlayerWorldPos()
    local last = self.last
    local yards
    if last.cont ~= nil and cont == last.cont and x and last.x then
        yards = math.sqrt((x - last.x) ^ 2 + (y - last.y) ^ 2)
    end
    local dt = last.at and (now - last.at) or 0
    last.at, last.cont, last.x, last.y = now, cont, x, y
    if dt <= 0 then return end
    dt = math.min(dt, AL.MAX_DT)
    local taxi = UnitOnTaxi and P(UnitOnTaxi("player")) and true or false
    local kind = AL.Classify({
        combat = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and P(UnitAffectingCombat("player"))),
        taxi = taxi,
        away = (E.Away and E.Away:IsAway()) or (UnitIsAFK and P(UnitIsAFK("player"))),
        yards = yards, dt = dt,
        sinceAction = self.lastAction and (now - self.lastAction) or math.huge,
    })
    local t = self.now()
    local d, key = AL.Day(log, t)
    local where = self:Where()
    where.flight = taxi
    AL.AddTime(log, d, kind, dt, where, math.floor(key / 10000))
    local s = self.session
    s.play = s.play + dt
    if kind ~= "idle" then s.active = s.active + dt end
    s.seen = t
end

function AL:OnXP()
    local log = AL.Log()
    if not (log and self.xpLook) then self.xpLook = PlayerXP(); return end
    local now = PlayerXP()
    local gained = AL.XPGained(self.xpLook, now, XPFor)
    self.xpLook = now
    if gained <= 0 then return end
    local d = AL.Day(log)
    Add(d, "xp", gained)
    d.lastLevel = now.level
    if self.session then self.session.xp = self.session.xp + gained end
    local _, _, guide = E:GetActiveStep()
    local g = guide and d.guides and d.guides[guide.id]
    if g then g.x = (g.x or 0) + gained end
    self:Acted()
end

function AL:OnMoney()
    local log = AL.Log()
    local m = Money()
    if not (log and m) then return end
    if self.money then
        local delta = m - self.money
        local d = AL.Day(log)
        if delta > 0 then Add(d, "goldIn", delta) elseif delta < 0 then Add(d, "goldOut", -delta) end
    end
    self.money = m
    local r = log.records
    if not r.peakMoney or m > r.peakMoney.v then r.peakMoney = { v = m, at = self.now() } end
end

-- The game events the log listens to while it's on.
local function Zone() return GetRealZoneText and P(GetRealZoneText()) or nil end
AL.HANDLERS = {
    PLAYER_XP_UPDATE = function() AL:OnXP() end,
    PLAYER_LEVEL_UP = function(_, level)
        local log = AL.Log()
        if not log then return end
        AL.Record(log, AL.now(), "level", tonumber(P(level)))
    end,
    QUEST_TURNED_IN = function(_, questId, xp)
        local log = AL.Log()
        if not log then return end
        AL.Record(log, AL.now(), "quest", tonumber(P(questId)))
        Add(AL.Day(log), "questXP", tonumber(P(xp)))
        AL:Acted()
    end,
    CHAT_MSG_COMBAT_XP_GAIN = function(_, msg)
        local log = AL.Log()
        local xp, killed = AL.ParseKillXP(P(msg))
        if not (log and xp) then return end
        local d = AL.Day(log)
        Add(d, "killXP", xp)
        if killed then Add(d, "kills", 1) end
    end,
    PLAYER_DEAD = function()
        local log = AL.Log()
        if log then AL.Record(log, AL.now(), "death", nil, Zone()) end
    end,
    PLAYER_MONEY = function() AL:OnMoney() end,
}
for _, ev in ipairs({ "LOOT_OPENED", "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "UI_INFO_MESSAGE", "GOSSIP_SHOW",
    "QUEST_DETAIL", "QUEST_PROGRESS", "MERCHANT_SHOW", "TAXIMAP_OPENED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "BAG_UPDATE_DELAYED" }) do
    AL.HANDLERS[ev] = function() AL:Acted() end
end

local listening = false
function AL:SetOn(on)
    if on and not listening then
        listening = true
        for ev, fn in pairs(AL.HANDLERS) do
            E:OnGameEvent(ev, "ActivityLog", function(...)
                local ok, err = pcall(fn, ...)
                if not ok and E.ReportError then E:ReportError("adventure log", err) end
            end)
        end
        self.last = {}
        self:StartSession()
    elseif not on and listening then
        listening = false
        for ev in pairs(AL.HANDLERS) do E:OffGameEvent(ev, "ActivityLog") end
        self.session = nil
    end
end

E:RegisterNavigationTask("adventureLog", AL.TICK, function() return listening end, function()
    local ok, err = pcall(AL.Tick, AL)
    if not ok and E.ReportError then E:ReportError("adventure log", err) end
end)

E:RegisterCallback("STEP_CHANGED", function() if listening then AL:Acted() end end)
E:RegisterCallback("GUIDE_COMPLETED", function(guide)
    if listening and type(guide) == "table" then AL:LogEvent("guide", nil, tostring(guide.title or guide.id)) end
end)
E:RegisterCallback("DUNGEON_RUN_FINISHED", function(entry)
    if listening and type(entry) == "table" then AL:LogEvent("dungeon", tonumber(entry.seconds), entry.name) end
end)
E:RegisterCallback("ENGINE_READY", function() AL:SetOn(AL:On()) end)
