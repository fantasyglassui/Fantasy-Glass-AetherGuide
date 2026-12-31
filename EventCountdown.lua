-- AetherGuide/EventCountdown.lua
-- World event countdowns (roadmap, 4.0; World events pack). /ag events lists
-- the holidays the game's calendar shows for the next few months: the ones on
-- now with the time left, the others with how long until they start. Dates
-- only ever come from the game's calendar (C_Calendar); nothing is hard-coded.
-- When a guide has the event's name (the World events pack), it says so, and
-- lists the rewards the guide names as worth chasing (guide.rewards =
-- { { id = itemId, name = "..." } }). At login it says once a day which
-- events with a guide are on.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local EC = {}
Engine.EventCountdown = EC

EC.MONTHS = 3 -- this month and the next two

Engine:RegisterSetting({
    key = "eventReminders", section = "quests",
    label = "World event reminders",
    tooltip = "At login, once a day, say which world events with a guide are on now. /ag events lists every event on the calendar.",
    default = true,
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Plain(v) return Engine.Plain(v) end

-- Seconds since 1970 for a calendar time table ({ year, month, monthDay, hour, minute }).
-- Both sides of every difference use this, so the realm's time zone cancels out.
function EC.Stamp(t)
    if type(t) ~= "table" or not (t.year and t.month and (t.monthDay or t.day)) then return nil end
    local ok, s = pcall(time or (os and os.time), { year = t.year, month = t.month, day = t.monthDay or t.day, hour = t.hour or 0, min = t.minute or 0, sec = 0 })
    return ok and s or nil
end

-- "3 days 4 hours", "5 hours 10 minutes", "12 minutes". Pure.
function EC.Duration(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local d, h, m = math.floor(seconds / 86400), math.floor(seconds % 86400 / 3600), math.floor(seconds % 3600 / 60)
    if d > 0 then return (L["%dd %dh"]):format(d, h) end
    if h > 0 then return (L["%dh %dm"]):format(h, m) end
    return (L["%dm"]):format(m)
end

-- The holidays on the calendar: { { title, start, finish } }, one per run of
-- the event, from the game. Empty when the calendar has nothing (yet).
-- Setting the shown month makes the game fire CALENDAR_UPDATE_EVENT_LIST at once,
-- and many parts read the calendar (the Director, briefings, event cards). So a
-- read is kept for a minute, a read never starts while one is running, and the
-- month is only set when the calendar shows another one.
EC.CACHE_SECS = 60
local cache, cacheAt = nil, nil
function EC.ForgetCache() cache, cacheAt = nil, nil end

local function ClockNow() return (GetTime and GetTime()) or (os and os.time and os.time()) or 0 end

function EC.Read()
    local C = C_Calendar
    if not (C and C.GetNumDayEvents and C.GetDayEvent and C.GetMonthInfo) then return {} end
    if EC.reading then return cache or {} end
    local t0 = ClockNow()
    if cache and cacheAt and t0 - cacheAt < EC.CACHE_SECS then return cache end
    EC.reading = true
    local ok, out = pcall(EC.ReadNow, C)
    EC.reading = false
    if not ok then error(out, 0) end
    cache, cacheAt = out, t0
    return out
end

function EC.ReadNow(C)
    -- Offsets count from the month the calendar shows: start from this month
    -- (unless the player has the calendar open, or it shows this month already).
    if C.SetAbsMonth and C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and not (CalendarFrame and CalendarFrame:IsShown()) then
        local ok, t = pcall(C_DateAndTime.GetCurrentCalendarTime)
        if ok and type(t) == "table" and t.month and t.year then
            local okShown, shown = pcall(C.GetMonthInfo, 0)
            local same = okShown and type(shown) == "table" and shown.month == t.month and shown.year == t.year
            if not same and EC.setMonth ~= (t.year * 100 + t.month) then
                EC.setMonth = t.year * 100 + t.month
                pcall(C.SetAbsMonth, t.month, t.year)
            end
        end
    end
    local byKey, out = {}, {}
    for offset = 0, EC.MONTHS - 1 do
        local okInfo, info = pcall(C.GetMonthInfo, offset)
        local days = okInfo and type(info) == "table" and tonumber(info.numDays) or 0
        for day = 1, days do
            local okN, n = pcall(C.GetNumDayEvents, offset, day)
            for i = 1, (okN and tonumber(n) or 0) do
                local ok, e = pcall(C.GetDayEvent, offset, day, i)
                if ok and type(e) == "table" and Plain(e.calendarType) == "HOLIDAY" then
                    local title = Plain(e.title)
                    local start, finish = EC.Stamp(e.startTime), EC.Stamp(e.endTime)
                    if type(title) == "string" and start and finish then
                        local key = title .. "|" .. start
                        if not byKey[key] then
                            byKey[key] = { title = title, start = start, finish = finish }
                            out[#out + 1] = byKey[key]
                        end
                    end
                end
            end
        end
    end
    return out
end

-- Pure: events still to come or on now at `now`, soonest first; each gets on (bool)
-- and secs (seconds left when on, seconds until the start otherwise). One line per
-- title: the run that's on, or the next one.
function EC.Upcoming(list, now)
    local best = {}
    for _, e in ipairs(list or {}) do
        if e.finish > now then
            local on = e.start <= now
            local item = { title = e.title, on = on, secs = on and (e.finish - now) or (e.start - now), start = e.start, finish = e.finish }
            local cur = best[e.title]
            if not cur or (item.on and not cur.on) or (item.on == cur.on and item.secs < cur.secs) then best[e.title] = item end
        end
    end
    local out = {}
    for _, e in pairs(best) do out[#out + 1] = e end
    table.sort(out, function(a, b)
        if a.on ~= b.on then return a.on end
        return a.secs < b.secs
    end)
    return out
end

local function Norm(s) return (tostring(s or ""):lower():gsub("^the ", ""):gsub("[^%w]", "")) end

-- A guide for this event and your faction, loaded or listed before its pack loads.
function EC.GuideFor(title, guides, faction)
    local want = Norm(title)
    if want == "" then return nil end
    local found
    for id, g in pairs(guides or {}) do
        local name = Norm(g.eventTitle or g.title)
        if name ~= "" and (g.faction == nil or g.faction == "Both" or g.faction == faction)
            and (want == name or want:find(name, 1, true) or name:find(want, 1, true)) then
            -- A guide named exactly like the event beats one about part of it (the faire's decks).
            local exact = Norm(g.title) == want
            if not found or (exact and not found.exact) or (exact == found.exact and id < found.id) then
                found = { id = id, guide = g, exact = exact }
            end
        end
    end
    return found
end

local function AllGuides()
    local t = {}
    for id, g in pairs(Engine.GetUnloadedGuides and Engine:GetUnloadedGuides() or {}) do t[id] = g end
    for id, g in pairs(Engine:GetAllGuides()) do t[id] = g end
    return t
end

local function Faction() return UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil end

local function CalendarNow()
    if C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime then
        local ok, t = pcall(C_DateAndTime.GetCurrentCalendarTime)
        local s = ok and EC.Stamp(t)
        if s then return s end
    end
end
EC.CalendarNow=CalendarNow
local function Now()
    return CalendarNow() or (time and time()) or (os and os.time()) or 0
end

function EC:Lines(loadGuides)
    local list = EC.Upcoming(EC.Read(), Now())
    local guides, faction, lines = AllGuides(), Faction(), {}
    for _, e in ipairs(list) do
        local line = e.on and (L["%s: on now, %s left"]):format(e.title, EC.Duration(e.secs))
            or (L["%s: starts in %s"]):format(e.title, EC.Duration(e.secs))
        local match = EC.GuideFor(e.title, guides, faction)
        local g = match and match.guide
        if match and loadGuides and g.unloaded and Engine.EnsureGuideLoaded then
            Engine:EnsureGuideLoaded(match.id)
            g = Engine:GetGuide(match.id) or g
        end
        if g then line = (L["%s (guide: %s)"]):format(line, g.title) end
        lines[#lines + 1] = line
        if g and type(g.rewards) == "table" and #g.rewards > 0 then
            local names = {}
            for i = 1, math.min(5, #g.rewards) do
                local r = g.rewards[i]
                names[#names + 1] = type(r) == "table" and (r.name or ("item " .. tostring(r.id))) or tostring(r)
            end
            lines[#lines + 1] = "    " .. (L["worth chasing: %s"]):format(table.concat(names, ", "))
        end
    end
    return lines, list
end

local pending = false
function EC:Show()
    local lines = self:Lines(true)
    if #lines == 0 then
        if C_Calendar and C_Calendar.OpenCalendar and not pending then
            pending = true
            pcall(C_Calendar.OpenCalendar)
            return Say(L["asking the game's calendar; the list follows in a moment."])
        end
        pending = false
        return Say(L["the game's calendar shows no world events in the next few months."])
    end
    pending = false
    Say(L["world events from the game's calendar:"])
    for _, line in ipairs(lines) do AetherGuide.Out("  " .. line) end
end

Engine:RegisterSlash("events", function() EC:Show() end, L["world events from the game's calendar: what's on, what's next and the rewards worth chasing"])

-- Once a day at login: the events with a guide that are on now.
function EC:Remind()
    if not Engine:GetSetting("eventReminders") then return end
    local datefn = date or (os and os.date)
    local today = datefn and datefn("%Y-%m-%d") or nil
    if AetherGuideCharDB and today then
        if AetherGuideCharDB.eventReminderDay == today then return end
    end
    local guides, faction, on = AllGuides(), Faction(), {}
    local list = EC.Read()
    -- Once the calendar has answered, this session's reminder is settled.
    if #list > 0 then EC.remindDone = true end
    for _, e in ipairs(EC.Upcoming(list, Now())) do
        if e.on and EC.GuideFor(e.title, guides, faction) then on[#on + 1] = (L["%s (%s left)"]):format(e.title, EC.Duration(e.secs)) end
    end
    if #on == 0 then return end
    if AetherGuideCharDB and today then AetherGuideCharDB.eventReminderDay = today end
    Say((L["on now: %s. /ag events for more."]):format(table.concat(on, ", ")))
end

local events = AetherGuide:EventFrame("EventCountdown")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
AetherGuide.SafeRegister(events, "CALENDAR_UPDATE_EVENT_LIST")
local asked = false
EC.frame = events
events:SetScript("OnEvent", Engine:Guard("eventCountdown", function(_, event, initialLogin)
    if event == "PLAYER_ENTERING_WORLD" then
        if not asked and C_Calendar and C_Calendar.OpenCalendar then asked = true; pcall(C_Calendar.OpenCalendar) end
    elseif event == "CALENDAR_UPDATE_EVENT_LIST" then
        -- Fired by our own read setting the month: the read is still running.
        if EC.reading then return end
        EC.ForgetCache()
        if pending then EC:Show() end
        if not EC.remindDone then EC:Remind() end
    end
end))
