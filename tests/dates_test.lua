-- Consistent dates and times (Dates.lua). Run from the repo root: lua5.1 tests/dates_test.lua
local H = dofile("tests/harness.lua")({ "Dates.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local D = Engine.Dates
print("Date and time tests")

-- 2026-12-09 14:05 local time.
local T = os.time({ year = 2026, month = 12, day = 9, hour = 14, min = 5, sec = 0 })
local h24, loc = false, "enUS"
function GetCVarBool(k) if k == "timeMgrUseMilitaryTime" then return h24 end end
function GetLocale() return loc end

test("English: month first, 12-hour clock", function()
    eq(D:Date(T), "Dec 9", "date")
    eq(D:Date(T, true), "Dec 9, 2026", "with year")
    eq(D:Time(T), "2:05 PM", "time")
    eq(D:DateTime(T), "Dec 9, 2:05 PM", "both")
end)

test("the game's 24-hour clock is followed", function()
    h24 = true
    eq(D:Time(T), "14:05", "24h")
    eq(D:Time(os.time({ year = 2026, month = 1, day = 1, hour = 0, min = 7 })), "00:07", "midnight")
    h24 = false
    eq(D:Time(os.time({ year = 2026, month = 1, day = 1, hour = 0, min = 7 })), "12:07 AM", "midnight, 12h")
end)

test("other languages put the day first, with the game's month names", function()
    loc = "deDE"
    CALENDAR_FULLDATE_MONTH_NAMES = { "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember" }
    eq(D:Date(T, true), "9 Dezember 2026", "German")
    loc, CALENDAR_FULLDATE_MONTH_NAMES = "enUS", nil
end)

test("no time: empty, never an error", function()
    eq(D:Date(nil), "", "date"); eq(D:Time("x"), "", "time")
end)

test("no file formats dates on its own", function()
    for _, f in ipairs({ "Pace.lua", "Race.lua", "HardcoreCompanion.lua", "GuideEvidence.lua" }) do
        local src = assert(io.open(f)):read("*a")
        eq(src:find("date%(%s*[\"']%%"), nil, f .. " formats a date itself")
    end
end)

H.done()
