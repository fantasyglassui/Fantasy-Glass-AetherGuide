-- AetherGuide/AdventureStats.lua
-- Gameplay analytics (6.0), read from the adventure log (ActivityLog.lua)
-- and what 5.0 already keeps (pace sessions, the pace log, quest XP rates,
-- splits, dungeon runs, /agcal calibration sessions, milestones):
--
--   * Activity timeline: /ag activity timeline, day by day: time played,
--     XP, quests, levels, deaths and gold, and what happened.
--   * XP efficiency: /ag activity xp, XP an hour (time away left out), what
--     the XP came from (quests, monsters, the rest) and the guides and
--     quests that gave the most.
--   * Travel efficiency: /ag activity travel, how much of your time is
--     travel, how much of it on flights, and the zones it goes to.
--   * Guide pace: /ag activity pace, your pace on this guide against your
--     usual pace: time a step (the 5.0 pace log), XP an hour (the adventure
--     log) and your /agcal sessions. Optional line under the step.
--   * Weekly summary: /ag week adds the week's split, best day and how it
--     compares with the week before; on your first login of a new week a
--     short summary of last week.
--   * Progression forecast: /ag forecast [level], hours of play to a level
--     at your pace and, from how much you play a day, about which day.
--   * Personal records: /ag records, your bests: most XP, quests and gold
--     in a day, best XP an hour, fastest levels and fastest dungeon runs.
--     A line in chat when you beat one.
--   * Year in review: /ag activity year [year], your year in one summary.
-- The dashboard's home has a "Your adventure" row with the same.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AL = E.ActivityLog
if not AL then return end

local S = {}
E.AdventureStats = S

S.MIN_ACTIVE = 600        -- seconds of play before an XP an hour means anything
S.MIN_GUIDE_STEPS = 10    -- pace log steps on a guide before comparing
S.MIN_USUAL_STEPS = 30
S.SAME = 10               -- within this many percent is "about your usual"
S.FORECAST_DAYS = 14
S.RECORD_DAYS = 3         -- days logged before new records are announced

E:RegisterSetting({
    key = "adventureWeekly", section = "other", default = true,
    label = L["Weekly adventure summary"],
    tooltip = L["On your first login of a new week, a short summary of last week in chat. Needs the adventure log."],
})
E:RegisterSetting({
    key = "adventureRecords", section = "other", default = true,
    label = L["New personal records"],
    tooltip = L["A line in chat when you beat one of your records, like most quests in a day. Needs the adventure log."],
})
E:RegisterSetting({
    key = "adventurePaceNote", section = "display", default = false,
    label = L["Guide pace under the step"],
    tooltip = L["A line under the step: your pace on this guide compared with your usual pace."],
})

local function Now() return AL.now() end
local function FT(s) return E.Pace and E.Pace.FormatTime(s) or tostring(math.floor((s or 0) / 60)) .. "m" end
local function FX(n) return E.Pace and E.Pace.FormatXP(n) or tostring(math.floor((n or 0) + 0.5)) end
local function Money(c)
    c = math.floor(c or 0)
    if E.Alts and E.Alts.FormatMoney then return E.Alts.FormatMoney(c) end
    return tostring(c) .. "c"
end
local function Pct(part, whole)
    if not whole or whole <= 0 then return 0 end
    return math.floor((part or 0) * 100 / whole + 0.5)
end
local function DayDate(key) return E.Dates and E.Dates:Date(AL.DayTime(key)) or tostring(key) end

function S.ZoneName(id)
    id = tonumber(id)
    local info = id and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
    local name = info and E.Plain(info.name)
    if type(name) == "string" and name ~= "" then return name end
    return (L["map %s"]):format(tostring(id))
end

function S.GuideName(id)
    local g = E.GetGuide and E:GetGuide(id)
    local c = E.AdaptiveCatalog and E.AdaptiveCatalog[id]
    return tostring((g and g.title) or (c and c.title) or id)
end

---------------------------------------------------------------------------
-- Sums (pure)
---------------------------------------------------------------------------
S.FIELDS = { "play", "travel", "flight", "combat", "questing", "idle", "xp", "questXP", "killXP", "kills", "quests",
    "levels", "deaths", "goldIn", "goldOut", "guidesDone", "runs" }

-- Everything in the days from key a to key b (inclusive).
function S.Sum(days, a, b)
    local t = { days = 0, zones = {}, travelZones = {}, guides = {}, extra = {} }
    for _, f in ipairs(S.FIELDS) do t[f] = 0 end
    for k, d in pairs(days or {}) do
        if type(d) == "table" and (not a or k >= a) and (not b or k <= b) then
            if (d.play or 0) > 0 then t.days = t.days + 1 end
            for _, f in ipairs(S.FIELDS) do t[f] = t[f] + (tonumber(d[f]) or 0) end
            if d.firstLevel and (not t.firstLevel or d.firstLevel < t.firstLevel) then t.firstLevel = d.firstLevel end
            if d.lastLevel and (not t.lastLevel or d.lastLevel > t.lastLevel) then t.lastLevel = d.lastLevel end
            for z, s in pairs(d.zones or {}) do t.zones[z] = (t.zones[z] or 0) + s end
            for z, s in pairs(d.travelZones or {}) do t.travelZones[z] = (t.travelZones[z] or 0) + s end
            for id, g in pairs(d.guides or {}) do
                local o = t.guides[id] or { s = 0, x = 0 }
                o.s, o.x = o.s + (g.s or 0), o.x + (g.x or 0)
                t.guides[id] = o
            end
            for kind, x in pairs(d.extra or {}) do
                local o = t.extra[kind] or { n = 0, v = 0 }
                o.n, o.v = o.n + (x.n or 0), o.v + (x.v or 0)
                t.extra[kind] = o
            end
        end
    end
    t.active = math.max(0, t.play - t.idle)
    t.otherXP = math.max(0, t.xp - t.questXP - t.killXP)
    t.rate = t.active >= S.MIN_ACTIVE and t.xp > 0 and t.xp * 3600 / t.active or nil
    return t
end

-- The keys of a table of numbers, largest first: { { key, value } }. Pure.
function S.Top(t, n)
    local out = {}
    for k, v in pairs(t or {}) do out[#out + 1] = { key = k, value = type(v) == "table" and (v.s or 0) or v } end
    table.sort(out, function(a, b) if a.value ~= b.value then return a.value > b.value end return tostring(a.key) < tostring(b.key) end)
    while n and #out > n do table.remove(out) end
    return out
end

-- The keys from n days before t to t's day.
function S.Range(t, back)
    return AL.DayKey(t - back * 86400), AL.DayKey(t)
end

-- Your pace here against your usual. Returns percent faster (negative is
-- slower) and a word. higher: a bigger number is faster (XP an hour);
-- otherwise smaller is faster (seconds a step). Pure.
function S.Compare(here, usual, higher)
    if not (tonumber(here) and tonumber(usual)) or here <= 0 or usual <= 0 then return nil end
    local r = higher and here / usual or usual / here
    local pct = math.floor((r - 1) * 100 + 0.5)
    if math.abs(pct) < S.SAME then return pct, L["about your usual pace"] end
    if pct > 0 then return pct, (L["%d%% faster than your usual"]):format(pct) end
    return pct, (L["%d%% slower than your usual"]):format(-pct)
end

-- Hours of play to a level, and about which day. Pure.
-- need: XP to go, rate: XP an hour, perDay: seconds you play a day.
function S.ForecastFrom(need, rate, perDay, now)
    if not need then return nil end
    if need <= 0 then return { seconds = 0 } end
    if not rate or rate <= 0 then return nil end
    local out = { seconds = need / rate * 3600 }
    if perDay and perDay >= 60 then
        out.days = out.seconds / perDay
        out.at = (now or 0) + math.max(0, math.ceil(out.days - 1)) * 86400
    end
    return out
end

-- The best day for a field (or a function of the day): value, key. Pure.
function S.BestDay(days, field, except)
    local best, bestKey
    for k, d in pairs(days or {}) do
        if k ~= except and type(d) == "table" then
            local v = type(field) == "function" and field(d) or tonumber(d[field])
            if v and v > 0 and (not best or v > best) then best, bestKey = v, k end
        end
    end
    return best, bestKey
end
local function Net(d) return (d.goldIn or 0) - (d.goldOut or 0) end
S.Net = Net

---------------------------------------------------------------------------
-- Lines (what the commands print)
---------------------------------------------------------------------------
local function Off() return L["The adventure log is off. /ag activity on turns it on; it stays on this computer."] end

local function Days()
    local log = AL.Peek()
    return log and log.days or {}, log
end

-- "1h 20m played, 4.5k XP, 12 quests" and what else happened.
function S.DayLine(t)
    local parts = { (L["%s played"]):format(FT(t.play or 0)) }
    if (t.xp or 0) > 0 then parts[#parts + 1] = (L["%s XP"]):format(FX(t.xp)) end
    if (t.quests or 0) > 0 then parts[#parts + 1] = (L["%d quests"]):format(t.quests) end
    if (t.levels or 0) > 0 then parts[#parts + 1] = (L["%d levels"]):format(t.levels) end
    if (t.deaths or 0) > 0 then parts[#parts + 1] = (L["%d deaths"]):format(t.deaths) end
    local net = Net(t)
    if net > 0 then parts[#parts + 1] = "+" .. Money(net) elseif net < 0 then parts[#parts + 1] = "-" .. Money(-net) end
    return table.concat(parts, ", ")
end

-- "40% questing, 25% fighting, 30% traveling, 5% idle".
function S.SplitLine(t)
    local play = t.play or 0
    if play <= 0 then return nil end
    return (L["%d%% questing, %d%% fighting, %d%% traveling, %d%% idle"]):format(Pct(t.questing, play),
        Pct(t.combat, play), Pct(t.travel, play), Pct(t.idle, play))
end

function S.EventText(e)
    local k, v, info = e.kind, e.value, e.info
    if k == "quest" then
        local title = v and E:QuestTitle(v)
        return (L["Handed in %s"]):format(title or ("#" .. tostring(v or "?")))
    elseif k == "level" then return (L["Reached level %s"]):format(tostring(v or "?"))
    elseif k == "death" then return info and (L["Died in %s"]):format(info) or L["Died"]
    elseif k == "guide" then return (L["Finished %s"]):format(info or "?")
    elseif k == "dungeon" then return (L["%s run in %s"]):format(info or "?", FT(v or 0))
    end
    local bits = { k }
    if info then bits[#bits + 1] = info end
    if v then bits[#bits + 1] = tostring(v) end
    return table.concat(bits, ": ")
end

-- 6057: the last few days, newest first, with what happened.
S.TIMELINE_DAYS = 3
S.TIMELINE_EVENTS = 8
function S:RecentEvents(limit)
    if not AL:On() and not (AetherGuideCharDB and AetherGuideCharDB.adventureLog) then return {} end
    local _, log = Days()
    local events, out = log and log.events or {}, {}
    limit = math.max(0, math.min(S.TIMELINE_EVENTS, math.floor(tonumber(limit) or 5)))
    for i = #events, math.max(1, #events - limit + 1), -1 do
        local event = events[i]
        if type(event) == "table" and type(event.kind) == "string" and type(event.at) == "number" then
            out[#out + 1] = event
        end
    end
    return out
end

function S:TimelineLines(nDays)
    if not AL:On() and not (AetherGuideCharDB and AetherGuideCharDB.adventureLog) then return { Off() } end
    local days, log = Days()
    nDays = math.max(1, math.min(tonumber(nDays) or S.TIMELINE_DAYS, 14))
    local keys = {}
    for k, d in pairs(days) do if (d.play or 0) > 0 or (d.quests or 0) > 0 then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return a > b end)
    local byDay = {}
    for i = #(log and log.events or {}), 1, -1 do
        local e = log.events[i]
        local k = AL.DayKey(e.at)
        byDay[k] = byDay[k] or {}
        if #byDay[k] < S.TIMELINE_EVENTS then byDay[k][#byDay[k] + 1] = e end
    end
    local out = {}
    for i = 1, math.min(nDays, #keys) do
        local k = keys[i]
        local d = days[k]
        local level = (d.firstLevel and d.lastLevel and d.lastLevel > d.firstLevel)
            and (" " .. (L["(level %d to %d)"]):format(d.firstLevel, d.lastLevel)) or ""
        out[#out + 1] = (AetherGuide:ThemeText("|cffffd966%s|r  %s%s")):format(DayDate(k), S.DayLine(d), level)
        for _, e in ipairs(byDay[k] or {}) do
            out[#out + 1] = ("    %s  %s"):format(E.Dates and E.Dates:Time(e.at) or "", S.EventText(e))
        end
    end
    if #out == 0 then out[1] = L["Nothing logged yet. Play a while and look again."] end
    return out
end

-- 6058: XP an hour and where it comes from, last 7 days.
function S:XPLines()
    local out = {}
    local days = Days()
    local t = S.Sum(days, S.Range(Now(), 6))
    if not AL:On() and t.play == 0 then out[#out + 1] = Off() end
    if t.xp > 0 then
        out[#out + 1] = (L["Last 7 days: %s XP in %s of play (time away left out)."]):format(FX(t.xp), FT(t.active))
        if t.rate then out[#out + 1] = (L["XP an hour: %s."]):format(FX(t.rate)) end
        local src = { { L["quests"], t.questXP }, { L["monsters"], t.killXP }, { L["other (exploring, bonuses)"], t.otherXP } }
        table.sort(src, function(a, b) return a[2] > b[2] end)
        local bits = {}
        local attributed = t.questXP + t.killXP + t.otherXP
        local overlap = attributed > t.xp
        for _, s in ipairs(src) do
            if s[2] > 0 then
                bits[#bits + 1] = overlap and ("%s (%s)"):format(s[1], FX(s[2]))
                    or ("%s %d%% (%s)"):format(s[1], Pct(s[2], t.xp), FX(s[2]))
            end
        end
        if overlap then
            out[#out + 1] = L["Recorded XP sources exceed total XP; source shares and averages are unavailable."]
            out[#out + 1] = table.concat(bits, ", ")
        else
            out[#out + 1] = (L["Most of it came from: %s."]):format(table.concat(bits, ", "))
        end
        if not overlap and t.kills > 0 then out[#out + 1] = (L["%d monsters killed, %s XP each on average."]):format(t.kills, FX(t.killXP / t.kills)) end
        if not overlap and t.quests > 0 and t.questXP > 0 then out[#out + 1] = (L["%d quests, %s XP each on average."]):format(t.quests, FX(t.questXP / t.quests)) end
    elseif AL:On() then
        out[#out + 1] = L["No XP logged in the last 7 days."]
    end
    -- Guides, last 35 days (the days that keep their detail).
    local g = S.Sum(days, S.Range(Now(), AL.DETAIL_DAYS))
    local best = {}
    for id, v in pairs(g.guides) do
        if v.s >= S.MIN_ACTIVE and v.x > 0 then best[#best + 1] = { id = id, rate = v.x * 3600 / v.s } end
    end
    table.sort(best, function(a, b) return a.rate > b.rate end)
    for i = 1, math.min(3, #best) do
        out[#out + 1] = (L["On %s: %s XP an hour."]):format(S.GuideName(best[i].id), FX(best[i].rate))
    end
    -- Quests that gave the most a minute (QuestRate.lua, your own hand-ins).
    local QR = E.QuestRate
    if QR and QR.Slowest then
        local list = QR:Slowest()
        local bits = {}
        for i = #list, math.max(1, #list - 2), -1 do
            local r = list[i]
            bits[#bits + 1] = ("%s (%s/min)"):format(E:QuestTitle(r.id) or ("#" .. r.id), FX(r.pm))
        end
        if #bits > 0 then out[#out + 1] = (L["Best quests for the time: %s."]):format(table.concat(bits, ", ")) end
    end
    if #out == 0 then out[1] = L["Nothing logged yet. Play a while and look again."] end
    return out
end

-- 6059: how much of your time is travel, and where it goes.
function S:TravelLines()
    local out = {}
    local days = Days()
    local now = Now()
    local t = S.Sum(days, S.Range(now, 6))
    if t.play == 0 then
        out[#out + 1] = AL:On() and L["Nothing logged yet. Play a while and look again."] or Off()
        return out
    end
    local active = t.active
    out[#out + 1] = (L["Last 7 days: %s traveling of %s active play (%d%%)."]):format(FT(t.travel), FT(active), Pct(t.travel, active))
    if t.travel > 0 then
        out[#out + 1] = (L["On flights: %s. On foot or mounted: %s."]):format(FT(t.flight), FT(t.travel - t.flight))
    end
    local zones = S.Top(t.travelZones, 3)
    if #zones > 0 then
        local bits = {}
        for _, z in ipairs(zones) do bits[#bits + 1] = ("%s %s"):format(S.ZoneName(z.key), FT(z.value)) end
        out[#out + 1] = (L["Most travel in: %s."]):format(table.concat(bits, ", "))
    end
    local a, b = S.Range(now - 7 * 86400, 6)
    local before = S.Sum(days, a, b)
    if before.active >= S.MIN_ACTIVE and active >= S.MIN_ACTIVE then
        local was, is = Pct(before.travel, before.active), Pct(t.travel, active)
        if is ~= was then
            out[#out + 1] = (L["The week before: %d%% travel (%s now)."]):format(was, is < was and L["less"] or L["more"])
        end
    end
    -- Advice from settings you already have, only when travel is a big share.
    if Pct(t.travel, active) >= 35 then
        if AetherGuideDB and AetherGuideDB.smartTravel == false then
            out[#out + 1] = L["Smart travel is off: /ag travel on lets the route use flights, boats and your Hearthstone when they're quicker."]
        elseif t.flight < (t.travel - t.flight) / 4 then
            out[#out + 1] = L["Most of it is on foot: /ag flights shows the flight paths you know and the ones to learn."]
        end
    end
    return out
end

-- 6060: your pace on a guide against your usual.
function S.StepPace(guideId)
    local log = AetherGuideDB and AetherGuideDB.paceLog
    if type(log) ~= "table" then return nil end
    local hs, hn, us, un = 0, 0, 0, 0
    for gid, zones in pairs(log) do
        if type(zones) == "table" then
            for _, e in pairs(zones) do
                if type(e) == "table" then
                    if gid == guideId then hs, hn = hs + (e.seconds or 0), hn + (e.steps or 0)
                    else us, un = us + (e.seconds or 0), un + (e.steps or 0) end
                end
            end
        end
    end
    if hn < S.MIN_GUIDE_STEPS or un < S.MIN_USUAL_STEPS then return nil end
    return hs / hn, us / un, hn
end

function S.XPPace(guideId)
    local days = Days()
    local g = S.Sum(days)
    local here = g.guides[guideId]
    if not (here and here.s >= S.MIN_ACTIVE and here.x > 0 and g.rate) then return nil end
    return here.x * 3600 / here.s, g.rate
end

function S:PaceLines(g)
    if not g then local _, _, guide = E:GetActiveStep(); g = guide end
    if not g then return { L["Pick a guide first."] } end
    local out = { (L["Your pace on %s:"]):format(tostring(g.title or g.id)) }
    local here, usual, n = S.StepPace(g.id)
    if here then
        local _, word = S.Compare(here, usual, false)
        out[#out + 1] = (L["Time a step: %ds here, %ds usually (%s, %d steps)."]):format(math.floor(here + 0.5), math.floor(usual + 0.5), word, n)
    end
    local xh, xu = S.XPPace(g.id)
    if xh then
        local _, word = S.Compare(xh, xu, true)
        out[#out + 1] = (L["XP an hour: %s here, %s usually (%s)."]):format(FX(xh), FX(xu), word)
    end
    local O = E.GuideOptimization
    local build = GetBuildInfo and select(2, GetBuildInfo())
    local cal = O and O.ObservedPace and O:ObservedPace(g, AetherGuideCalibrationDB and AetherGuideCalibrationDB.sessions, build)
    if cal then
        local usualRate = xu or (E.Pace and E.Pace:EstimateRate())
        local _, word = S.Compare(cal.rate, usualRate, true)
        out[#out + 1] = (L["Your /agcal sessions here: %s XP an hour%s."]):format(FX(cal.rate), word and (" (" .. word .. ")") or "")
    end
    if #out == 1 then
        out[#out + 1] = L["Not enough timing yet. Follow this guide a while (and turn on the adventure log for XP an hour)."]
    end
    return out
end

local paceCache = {}
function S:PaceNote(g)
    if not (g and g.id) then return nil end
    local now = AL.clock()
    local c = paceCache[g.id]
    if c and now - c.at < 30 then return c.text end
    local text
    local here, usual = S.StepPace(g.id)
    local _, word = S.Compare(here, usual, false)
    if not word then
        local xh, xu = S.XPPace(g.id)
        _, word = S.Compare(xh, xu, true)
    end
    if word then text = E:ThemeText("|cff99aabb") .. (L["Pace on this guide: %s"]):format(word) .. "|r" end
    E.BoundedSet(paceCache, g.id, { at = now, text = text }, 64)
    return text
end

E:RegisterNoteLine("adventurePace", function(_, g)
    if E:GetSetting("adventurePaceNote") ~= true then return nil end
    return S:PaceNote(g)
end, 81)

-- 6061: a week's summary. back = 0 this week, 1 last week.
function S.WeekKeys(back, now)
    local start = (E.Planner and E.Planner.WeekStart) and E.Planner.WeekStart(now) or (now - 6 * 86400)
    start = start - (back or 0) * 7 * 86400
    return AL.DayKey(start), AL.DayKey(start + 6 * 86400 + 43200), start
end

function S:WeekLines(back)
    local days = Days()
    local now = Now()
    local a, b = S.WeekKeys(back, now)
    local t = S.Sum(days, a, b)
    if t.play == 0 then return {} end
    local out = {}
    out[#out + 1] = (L["%s over %d days."]):format(S.DayLine(t), t.days)
    if t.firstLevel and t.lastLevel and t.lastLevel > t.firstLevel then
        out[#out + 1] = (L["Level %d to %d."]):format(t.firstLevel, t.lastLevel)
    end
    local split = S.SplitLine(t)
    if split then out[#out + 1] = (L["Time: %s."]):format(split) end
    if t.rate then out[#out + 1] = (L["XP an hour: %s."]):format(FX(t.rate)) end
    local zone = S.Top(t.zones, 1)[1]
    if zone then out[#out + 1] = (L["Most time in: %s."]):format(S.ZoneName(zone.key)) end
    local inWeek = {}
    for k, d in pairs(days) do if k >= a and k <= b then inWeek[k] = d end end
    local bestPlay, bestKey = S.BestDay(inWeek, "play")
    if bestKey and t.days > 1 then out[#out + 1] = (L["Best day: %s, %s played."]):format(DayDate(bestKey), FT(bestPlay)) end
    local pa, pb = S.WeekKeys((back or 0) + 1, now)
    local p = S.Sum(days, pa, pb)
    if p.play > 0 then
        local bits = {}
        local diff = t.play - p.play
        if math.abs(diff) >= 600 then
            bits[#bits + 1] = (diff > 0 and L["%s more played"] or L["%s less played"]):format(FT(math.abs(diff)))
        end
        local pct = t.rate and p.rate and S.Compare(t.rate, p.rate, true)
        if pct and math.abs(pct) >= S.SAME then
            bits[#bits + 1] = (pct > 0 and L["XP an hour up %d%%"] or L["XP an hour down %d%%"]):format(math.abs(pct))
        end
        if #bits > 0 then out[#out + 1] = (L["Against the week before: %s."]):format(table.concat(bits, ", ")) end
    end
    return out
end

-- On your first login of a new week: last week, once.
function S:MaybeWeekly()
    if not (AL:On() and E:GetSetting("adventureWeekly") ~= false) then return false end
    local log = AL.Log()
    if not log then return false end
    local _, _, start = S.WeekKeys(0, Now())
    if log.weekShown == start then return false end
    log.weekShown = start
    local lines = self:WeekLines(1)
    if #lines == 0 then return false end
    E:Print(L["your last week:"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
    return true
end

-- 6062: when you'll reach a level.
function S.DefaultTarget(level)
    local P = E.Planner
    local goal = P and P.Goal and tonumber(P:Goal())
    if goal and goal > level then return goal end
    for _, g in ipairs(AetherGuideCharDB and type(AetherGuideCharDB.goals) == "table" and AetherGuideCharDB.goals or {}) do
        if type(g) == "table" and g.kind == "level" and tonumber(g.target) and g.target > level then return g.target end
    end
    return math.min(60, (math.floor(level / 10) + 1) * 10)
end

function S:Forecast(target)
    local Pace = E.Pace
    if not Pace then return nil end
    local level = tonumber(E.Plain(UnitLevel and UnitLevel("player"))) or 1
    local xp = tonumber(E.Plain(UnitXP and UnitXP("player"))) or 0
    local maxXP = tonumber(E.Plain(UnitXPMax and UnitXPMax("player"))) or 0
    target = tonumber(target) or S.DefaultTarget(level)
    if target <= level then return { target = target, level = level, seconds = 0 } end
    local need = Pace.XPToReach(level, xp, maxXP, target)
    local now = Now()
    local t = S.Sum(Days(), S.Range(now, S.FORECAST_DAYS - 1))
    local rate, basis = t.rate, L["your last two weeks"]
    if not rate then rate, basis = Pace:EstimateRate() end
    local perDay = t.days >= 2 and t.active / S.FORECAST_DAYS or nil
    local f = S.ForecastFrom(need, rate, perDay, now)
    if not f then return { target = target, level = level } end
    f.target, f.level, f.rate, f.basis, f.perDay, f.need = target, level, rate, basis, perDay, need
    return f
end

function S:ForecastLines(target)
    local f = self:Forecast(target)
    if not f then return { L["Not enough to go on yet. Play a few minutes and look again."] } end
    if f.seconds == 0 then return { (L["You're already level %d."]):format(f.target) } end
    if not f.seconds then return { L["Not enough to go on yet. Play a few minutes and look again."] } end
    local out = { (L["Level %d: about %s of play (%s XP to go at %s XP an hour, from %s)."]):format(f.target, FT(f.seconds),
        FX(f.need), FX(f.rate), tostring(f.basis)) }
    if f.at then
        out[#out + 1] = (L["At your usual %s a day, around %s."]):format(FT(f.perDay), E.Dates and E.Dates:Date(f.at) or "")
    elseif not AL:On() then
        out[#out + 1] = L["Turn on the adventure log (/ag activity on) to see about which day."]
    end
    if f.target < 60 and f.level < 60 then
        local to60 = self:Forecast(60)
        if to60 and to60.seconds then out[#out + 1] = (L["Level 60: about %s of play."]):format(FT(to60.seconds)) end
    end
    return out
end

-- 6063: your personal bests.
function S:Records()
    local out = {}
    local days, log = Days()
    local function add(text, at) out[#out + 1] = { text = text, at = at } end
    local v, k = S.BestDay(days, "xp")
    if v then add((L["Most XP in a day: %s (%s)"]):format(FX(v), DayDate(k)), AL.DayTime(k)) end
    v, k = S.BestDay(days, "quests")
    if v then add((L["Most quests in a day: %d (%s)"]):format(v, DayDate(k)), AL.DayTime(k)) end
    v, k = S.BestDay(days, Net)
    if v then add((L["Most gold made in a day: %s (%s)"]):format(Money(v), DayDate(k)), AL.DayTime(k)) end
    v, k = S.BestDay(days, "play")
    if v then add((L["Longest day of play: %s (%s)"]):format(FT(v), DayDate(k)), AL.DayTime(k)) end
    local r = log and log.records or {}
    if r.xpHour then add((L["Best XP an hour in a session: %s (%s)"]):format(FX(r.xpHour.v), E.Dates and E.Dates:Date(r.xpHour.at) or ""), r.xpHour.at) end
    if r.session then add((L["Longest session: %s (%s)"]):format(FT(r.session.v), E.Dates and E.Dates:Date(r.session.at) or ""), r.session.at) end
    if r.peakMoney then add((L["Most gold held: %s (%s)"]):format(Money(r.peakMoney.v), E.Dates and E.Dates:Date(r.peakMoney.at) or ""), r.peakMoney.at) end
    -- Fastest level in each ten levels (Splits.lua; part-counted levels left out).
    local Sp = E.Splits and E.Splits.Data and E.Splits.Data()
    if Sp then
        local level = tonumber(E.Plain(UnitLevel and UnitLevel("player"))) or 1
        local bands = {}
        for l, sec in pairs(Sp.levels or {}) do
            l = tonumber(l)
            if l and l < level and not (Sp.partial or {})[l] and tonumber(sec) and sec > 0 then
                local b = math.floor(l / 10)
                if not bands[b] or sec < bands[b].sec then bands[b] = { level = l, sec = sec } end
            end
        end
        for b = 0, 5 do
            local x = bands[b]
            if x then add((L["Fastest level %d-%d: level %d in %s"]):format(math.max(1, b * 10), b * 10 + 9, x.level, FT(x.sec))) end
        end
    end
    -- Fastest run in each dungeon (RunHistory.lua), the three quickest.
    local runs = AetherGuideCharDB and AetherGuideCharDB.dungeonRuns
    if type(runs) == "table" then
        local best = {}
        for _, e in ipairs(runs) do
            if type(e) == "table" and e.name and tonumber(e.seconds) and (not best[e.name] or e.seconds < best[e.name].seconds) then best[e.name] = e end
        end
        local list = {}
        for _, e in pairs(best) do list[#list + 1] = e end
        table.sort(list, function(a, b) return a.seconds < b.seconds end)
        for i = 1, math.min(3, #list) do
            local e = list[i]
            add((L["Fastest %s run: %s (%s)"]):format(e.name, FT(e.seconds), E.Dates and E.Dates:Date(e.at) or ""), e.at)
        end
    end
    return out
end

function S:RecordLines()
    local out = {}
    for _, r in ipairs(self:Records()) do out[#out + 1] = r.text end
    if #out == 0 then out[1] = AL:On() and L["No records yet. They come as you play."] or Off() end
    return out
end

-- New records today (pure on the log): { { kind, text } }. Only once a day
-- for each kind, and only once there are a few days to beat.
function S.NewRecords(log, today)
    local out = {}
    local n = 0
    for _ in pairs(log.days) do n = n + 1 end
    if n < S.RECORD_DAYS then return out end
    local d = log.days[today]
    if not d then return out end
    log.announced = type(log.announced) == "table" and log.announced or {}
    local checks = {
        { "quests", function(x) return x.quests end, L["most quests in a day (%s)"], function(v) return tostring(v) end },
        { "xp", function(x) return x.xp end, L["most XP in a day (%s)"], FX },
        { "gold", Net, L["most gold made in a day (%s)"], Money },
    }
    for _, c in ipairs(checks) do
        local kind, get, fmt, show = c[1], c[2], c[3], c[4]
        local v = get(d)
        local best = S.BestDay(log.days, get, today)
        if v and best and v > best and log.announced[kind] ~= today then
            log.announced[kind] = today
            out[#out + 1] = { kind = kind, text = fmt:format(show(v)) }
        end
    end
    return out
end

-- Session records, then today's: called every minute while logging.
function S:CheckRecords()
    local log = AL.Log()
    local s = AL.session
    if not (log and s) then return end
    local r = log.records
    local t = Now()
    local news = {}
    if s.play > 0 and (not r.session or s.play > r.session.v) then
        local had = r.session and r.session.start ~= s.start
        r.session = { v = math.floor(s.play), at = t, start = s.start }
        if had and not s.toldSession then s.toldSession = true; news[#news + 1] = (L["your longest session (%s)"]):format(FT(s.play)) end
    end
    if s.active >= 20 * 60 and s.xp > 0 then
        local rate = s.xp * 3600 / s.active
        if not r.xpHour or rate > r.xpHour.v then
            local had = r.xpHour and r.xpHour.start ~= s.start
            r.xpHour = { v = math.floor(rate), at = t, start = s.start }
            if had and not s.toldRate then s.toldRate = true; news[#news + 1] = (L["your best XP an hour (%s)"]):format(FX(rate)) end
        end
    end
    for _, x in ipairs(S.NewRecords(log, AL.DayKey(t))) do news[#news + 1] = x.text end
    if #news > 0 and E:GetSetting("adventureRecords") ~= false then
        for _, text in ipairs(news) do E:Print((L["new record: %s."]):format(text)) end
    end
    return news
end

E:RegisterNavigationTask("adventureRecords", 60, function() return AL:On() end, function()
    local ok, err = pcall(S.CheckRecords, S)
    if not ok and E.ReportError then E:ReportError("adventure records", err) end
end)

-- 6064: your year in one summary.
function S:YearLines(year)
    local now = Now()
    year = tonumber(year) or math.floor(AL.DayKey(now) / 10000)
    local days, log = Days()
    local t = S.Sum(days, year * 10000 + 101, year * 10000 + 1231)
    local out = { (L["Your %d in AetherGuide:"]):format(year) }
    if t.play == 0 then
        out[#out + 1] = AL:On() and L["Nothing logged for that year."] or Off()
        return out
    end
    local months = {}
    for k, d in pairs(days) do
        if math.floor(k / 10000) == year then
            local m = math.floor(k / 100) % 100
            months[m] = (months[m] or 0) + (d.play or 0)
        end
    end
    local top = S.Top(months, 1)[1]
    local monthName = top and (E.Dates and E.Dates.MonthName(top.key) or tostring(top.key)) or "?"
    out[#out + 1] = (L["%s played over %d days. Busiest month: %s (%s)."]):format(FT(t.play), t.days, monthName, FT(top and top.value or 0))
    local split = S.SplitLine(t)
    if split then out[#out + 1] = (L["Time: %s."]):format(split) end
    if t.firstLevel and t.lastLevel then
        out[#out + 1] = (L["Level %d to %d, %s XP, %d quests handed in."]):format(t.firstLevel, t.lastLevel, FX(t.xp), t.quests)
    end
    out[#out + 1] = (L["Deaths: %d. Dungeon runs: %d. Guides finished: %d."]):format(t.deaths, t.runs, t.guidesDone)
    out[#out + 1] = (L["Gold: %s made, %s spent."]):format(Money(t.goldIn), Money(t.goldOut))
    local zones = S.Top(log and log.zoneYear and log.zoneYear[year] or {}, 3)
    if #zones > 0 then
        local bits = {}
        for _, z in ipairs(zones) do bits[#bits + 1] = ("%s (%s)"):format(S.ZoneName(z.key), FT(z.value)) end
        out[#out + 1] = (L["Most time in: %s."]):format(table.concat(bits, ", "))
    end
    local inYear = {}
    for k, d in pairs(days) do if math.floor(k / 10000) == year then inYear[k] = d end end
    local bp, bk = S.BestDay(inYear, "play")
    if bk then out[#out + 1] = (L["Best day: %s, %s played."]):format(DayDate(bk), FT(bp)) end
    -- Milestones reached this year (Session.lua keeps when).
    local Ses = E.Session
    local got = AetherGuideCharDB and AetherGuideCharDB.milestones
    if Ses and type(got) == "table" then
        local names = {}
        for _, id in ipairs(Ses.ORDER or {}) do
            local at = tonumber(got[id])
            if at and at > 0 and math.floor(AL.DayKey(at) / 10000) == year then names[#names + 1] = L[Ses.MILESTONES[id]] end
        end
        if #names > 0 then out[#out + 1] = (L["Milestones: %s."]):format(table.concat(names, ", ")) end
    end
    local recs = {}
    for _, r in ipairs(self:Records()) do
        if r.at and math.floor(AL.DayKey(r.at) / 10000) == year then recs[#recs + 1] = r.text end
    end
    if #recs > 0 then
        out[#out + 1] = L["Records set this year:"]
        for i = 1, math.min(5, #recs) do out[#out + 1] = "  " .. recs[i] end
    end
    return out
end

-- The last day you played before today, for the welcome back card.
function S:LastPlayedLine(now)
    local days = Days()
    local today = AL.DayKey(now or Now())
    local best
    for k, d in pairs(days) do
        if k < today and (d.play or 0) >= 60 and (not best or k > best) then best = k end
    end
    if not best then return nil end
    return (L["Last time you played (%s): %s."]):format(DayDate(best), S.DayLine(days[best]))
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
local function Show(head, lines)
    E:Print(head)
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

function S:StatusLines()
    if not AL:On() then return { Off() } end
    local days, log = Days()
    local n = 0
    for _ in pairs(days) do n = n + 1 end
    local out = { (L["The adventure log is on: %d days and %d events kept."]):format(n, #(log and log.events or {})) }
    local today = days[AL.DayKey(Now())]
    if today then
        out[#out + 1] = (L["Today: %s."]):format(S.DayLine(today))
        local split = S.SplitLine(today)
        if split then out[#out + 1] = (L["Time: %s."]):format(split) end
    end
    out[#out + 1] = L["/ag activity timeline, xp, travel, pace, week, forecast, records or year. /ag activity off stops it, /ag activity clear empties it."]
    return out
end

local SUB = {
    timeline = function(arg) Show(L["your adventure, day by day:"], S:TimelineLines(arg)) end,
    xp = function() Show(L["your XP:"], S:XPLines()) end,
    travel = function() Show(L["your travel:"], S:TravelLines()) end,
    pace = function() Show(L["your guide pace:"], S:PaceLines()) end,
    week = function()
        local lines = S:WeekLines(0)
        Show(L["this week:"], #lines > 0 and lines or { AL:On() and L["Nothing logged yet. Play a while and look again."] or Off() })
    end,
    forecast = function(arg) Show(L["your forecast:"], S:ForecastLines(arg)) end,
    records = function() Show(L["your records:"], S:RecordLines()) end,
    year = function(arg) Show(L["your year in review:"], S:YearLines(arg)) end,
}
S.SUB = SUB

E:RegisterSlash("activity", function(rest)
    local word, arg = (rest or ""):lower():match("^(%S*)%s*(.-)$")
    if word == "on" or word == "off" then
        E:SetSetting("adventureLogging", word == "on")
        return E:Print(word == "on" and L["adventure log on. It stays on this computer; /ag activity clear empties it."] or L["adventure log off. What's kept stays until you clear it."])
    elseif word == "clear" then
        AL:Clear()
        return E:Print(L["adventure log cleared."])
    elseif SUB[word] then
        return SUB[word](arg)
    end
    Show(L["adventure log:"], S:StatusLines())
end, L["your adventure log: timeline, XP, travel, pace, week, forecast, records and year (on, off, clear)"])
E:RegisterSlash("forecast", function(rest) SUB.forecast(rest) end, L["when you'll reach a level at your pace: /ag forecast 40"])
E:RegisterSlash("records", function() SUB.records() end, L["your personal bests: XP, quests and gold in a day, fastest levels and runs"])

E:RegisterSettingAction({ id = "adventureClear", section = "other", label = L["Clear the adventure log"],
    tooltip = L["Empties the adventure log for this character: the timeline, the days and your records."],
    button = L["Clear"],
    shown = function() return type(AetherGuideCharDB) == "table" and AetherGuideCharDB.adventureLog ~= nil end,
    run = function() AL:Clear(); E:Print(L["adventure log cleared."]) end })

---------------------------------------------------------------------------
-- The dashboard's home: Your adventure
---------------------------------------------------------------------------
local function Tip(title, lines)
    return function()
        local out = {}
        for _, l in ipairs(lines()) do out[#out + 1] = { text = l } end
        return title, out
    end
end

function S.HomeItems()
    if not AL:On() then
        return { { text = L["Turn on the adventure log"],
            tip = function() return L["Adventure log"], { { text = L["Your timeline, XP an hour, travel, pace, week, forecast, records and year in review. It stays on this computer."] } } end,
            click = function() E:SetSetting("adventureLogging", true); E:Print(L["adventure log on. It stays on this computer; /ag activity clear empties it."]) end } }
    end
    local items = {}
    local today = Days()[AL.DayKey(Now())]
    items[#items + 1] = { text = (L["Today: %s"]):format(FT(today and today.play or 0)),
        tip = Tip(L["Your adventure, day by day"], function() return S:TimelineLines(1) end), click = SUB.timeline }
    local t = S.Sum(Days(), S.Range(Now(), 6))
    if t.rate then
        items[#items + 1] = { text = (L["%s XP an hour"]):format(FX(t.rate)), tip = Tip(L["Your XP"], function() return S:XPLines() end), click = SUB.xp }
    end
    local f = S:Forecast()
    if f and f.seconds and f.seconds > 0 then
        local when = f.at and E.Dates and E.Dates:Date(f.at) or FT(f.seconds)
        items[#items + 1] = { text = (L["Level %d: %s"]):format(f.target, when), tip = Tip(L["Your forecast"], function() return S:ForecastLines() end), click = SUB.forecast }
    end
    items[#items + 1] = { text = L["This week"], tip = Tip(L["This week"], function() return S:WeekLines(0) end), click = SUB.week }
    items[#items + 1] = { text = L["Travel"], tip = Tip(L["Your travel"], function() return S:TravelLines() end), click = SUB.travel }
    items[#items + 1] = { text = L["Records"], tip = Tip(L["Your records"], function() return S:RecordLines() end), click = SUB.records }
    items[#items + 1] = { text = L["Year in review"], tip = Tip(L["Your year in review"], function() return S:YearLines() end), click = SUB.year }
    return items
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "adventure", order = 55, head = L["Your adventure"], items = function() return S.HomeItems() end })
end

E:RegisterCallback("ENGINE_READY", function()
    if C_Timer and C_Timer.After then
        C_Timer.After(10, function() pcall(S.MaybeWeekly, S) end)
    else
        pcall(S.MaybeWeekly, S)
    end
end)
