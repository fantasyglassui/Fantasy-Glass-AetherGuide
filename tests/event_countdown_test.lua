-- World event countdowns from the game's calendar.
-- Run from the repo root: lua5.1 tests/event_countdown_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "EventCountdown.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local EC = Engine.EventCountdown
print("AetherGuide world event countdowns")

local function T(y, m, d, h) return { year = y, month = m, monthDay = d, hour = h or 0, minute = 0 } end
-- The calendar: Darkmoon Faire on from the 5th to the 11th, Winter Veil from the 15th,
-- a holiday shown on several days (one event), and a player event that isn't a holiday.
local days = {
    [5] = { { title = "Darkmoon Faire", calendarType = "HOLIDAY", startTime = T(2026, 12, 5, 4), endTime = T(2026, 12, 11, 23) } },
    [6] = { { title = "Darkmoon Faire", calendarType = "HOLIDAY", startTime = T(2026, 12, 5, 4), endTime = T(2026, 12, 11, 23) } },
    [9] = { { title = "Raid night", calendarType = "PLAYER", startTime = T(2026, 12, 9, 20), endTime = T(2026, 12, 9, 23) } },
    [15] = { { title = "Feast of the Winter Veil", calendarType = "HOLIDAY", startTime = T(2026, 12, 15, 6), endTime = T(2027, 1, 2, 6) } },
}
C_Calendar = {
    GetMonthInfo = function(offset) return { numDays = offset == 0 and 31 or 0 } end,
    GetNumDayEvents = function(offset, day) return offset == 0 and days[day] and #days[day] or 0 end,
    GetDayEvent = function(offset, day, i) return days[day][i] end,
    OpenCalendar = function() end,
}
C_DateAndTime = { GetCurrentCalendarTime = function() return T(2026, 12, 9, 12) end }

test("holidays come from the calendar, once each", function()
    local list = EC.Read()
    eq(#list, 2, "two holidays, the player event left out")
end)

test("what's on and what's next", function()
    local now = EC.Stamp(T(2026, 12, 9, 12))
    local up = EC.Upcoming(EC.Read(), now)
    eq(up[1].title, "Darkmoon Faire", "the faire is on"); eq(up[1].on, true, "on")
    eq(up[1].secs, 2 * 86400 + 11 * 3600, "2 days 11 hours left")
    eq(up[2].title, "Feast of the Winter Veil", "Winter Veil next"); eq(up[2].on, false, "not yet")
    eq(EC.Duration(2 * 86400 + 11 * 3600), "2d 11h", "readable")
    eq(#EC.Upcoming(EC.Read(), EC.Stamp(T(2027, 2, 1))), 0, "all over by February")
end)

test("a guide with the event's name, for your faction", function()
    local guides = {
        events_alliance_darkmoon_faire = { title = "Darkmoon Faire", faction = "Alliance" },
        events_horde_darkmoon_faire = { title = "Darkmoon Faire", faction = "Horde" },
        events_horde_darkmoon_decks = { title = "Darkmoon Faire decks", eventTitle = "Darkmoon Faire", faction = "Horde" },
        events_alliance_winter = { title = "Feast of the Winter Veil", faction = "Alliance" },
    }
    eq(EC.GuideFor("Darkmoon Faire", guides, "Horde").id, "events_horde_darkmoon_faire", "Horde's")
    eq(EC.GuideFor("Darkmoon Faire: Elwynn Forest", guides, "Alliance").id, "events_alliance_darkmoon_faire", "a longer calendar title")
    eq(EC.GuideFor("Noblegarden", guides, "Alliance"), nil, "no guide")
end)

test("the list names the guide and its rewards", function()
    Engine:RegisterGuide({ id = "events_alliance_darkmoon_faire", title = "Darkmoon Faire", faction = "Alliance",
        rewards = { { id = 19288, name = "Darkmoon Card: Blue Dragon" } },
        steps = { { action = "TRAVEL", zoneMapId = 1429, x = 40, y = 70, note = "x" } } })
    local lines = EC:Lines(false)
    assert(lines[1]:find("Darkmoon Faire: on now", 1, true), lines[1])
    assert(lines[1]:find("guide: Darkmoon Faire", 1, true), lines[1])
    assert(lines[2]:find("Blue Dragon", 1, true), lines[2])
    assert(pcall(Engine.slashCommands.events.fn, ""), "command")
    AetherGuideCharDB = {}
    EC.remindDone = nil
    EC:Remind(); eq(AetherGuideCharDB.eventReminderDay ~= nil, true, "reminded today")
end)

test("the calendar event a read sets off doesn't read again and again", function()
    -- The game fires CALENDAR_UPDATE_EVENT_LIST straight away when the shown month
    -- is set; the add-on's handler reads the calendar again. That looped until the
    -- stack overflowed (C stack overflow, 7.0.0).
    local frame = EC.frame
    local fire = function() if frame and frame:GetScript("OnEvent") then frame:GetScript("OnEvent")(frame, "CALENDAR_UPDATE_EVENT_LIST") end end
    local sets, depth, deepest = 0, 0, 0
    local saved = C_Calendar
    C_Calendar = setmetatable({ SetAbsMonth = function()
        sets = sets + 1; depth = depth + 1; if depth > deepest then deepest = depth end
        if depth < 200 then fire() end
        depth = depth - 1
    end }, { __index = saved })
    C_DateAndTime = { GetCurrentCalendarTime = function() return T(2027, 1, 9, 12) end }
    AetherGuideCharDB = {}
    EC.ForgetCache(); EC.setMonth = nil; EC.remindDone = nil
    local ok, err = pcall(function() EC.Read(); fire(); fire() end)
    assert(ok, tostring(err))
    eq(deepest <= 1, true, "never re-entered: " .. deepest)
    for _ = 1, 20 do EC.Read() end
    eq(sets <= 2, true, "the month isn't set again on every read: " .. sets)
    C_Calendar = saved
    C_DateAndTime = { GetCurrentCalendarTime = function() return T(2026, 12, 9, 12) end }
    EC.ForgetCache()
end)

test("no calendar: no events, no error", function()
    C_Calendar = nil
    eq(#EC.Read(), 0, "nothing")
    assert(pcall(Engine.slashCommands.events.fn, ""), "command")
end)

H.done()
