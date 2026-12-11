-- AetherGuide/Dates.lua
-- Consistent dates and times (roadmap 4.0): every date and clock time
-- AetherGuide shows comes from here, in one format that follows your game:
-- the 24-hour clock when the game's clock is set to it, and the day and
-- month in your language's order ("Dec 9" in English, "9 Dec" elsewhere),
-- with the game's own month names when it has them.
-- Lengths of time ("2h 5m") stay with Pace.FormatTime.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Dates = {}
Engine.Dates = Dates

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
-- Languages that write the month before the day.
Dates.MONTH_FIRST = { enUS = true, enGB = false, koKR = true, zhCN = true, zhTW = true }

local function Now() return time and time() or os.time() end
local function Parts(t)
    local d = (date or os.date)("*t", t or Now())
    return d
end

function Dates.Uses24h()
    if GetCVarBool then
        local ok, v = pcall(GetCVarBool, "timeMgrUseMilitaryTime")
        if ok then return v == true end
    end
    return false
end

function Dates.MonthName(m)
    local game = _G.CALENDAR_FULLDATE_MONTH_NAMES
    local name = type(game) == "table" and game[m]
    if type(name) == "string" and name ~= "" then return name end
    return L[MONTHS[m] or "?"]
end

local function MonthFirst()
    -- English clients keep their own order (enGB: day first); other
    -- languages follow the text language (Locales.lua TextLocale).
    local E = AetherGuide
    local loc = E and E.CLIENT_LOCALE == "enGB" and "enGB"
        or (E and E.TextLocale and E:TextLocale()) or (GetLocale and GetLocale()) or "enUS"
    return Dates.MONTH_FIRST[loc] == true
end

-- "Dec 9" (or "9 Dec"); with year, "Dec 9, 2026" (or "9 Dec 2026").
function Dates:Date(t, withYear)
    if not tonumber(t) then return "" end
    local d = Parts(tonumber(t))
    local m = Dates.MonthName(d.month)
    local s = MonthFirst() and (m .. " " .. d.day) or (d.day .. " " .. m)
    if withYear then s = MonthFirst() and (s .. ", " .. d.year) or (s .. " " .. d.year) end
    return s
end

-- "14:05" or "2:05 PM", as the game's clock is set.
function Dates:Time(t)
    if not tonumber(t) then return "" end
    local d = Parts(tonumber(t))
    if Dates.Uses24h() then return ("%02d:%02d"):format(d.hour, d.min) end
    local h = d.hour % 12
    if h == 0 then h = 12 end
    return ("%d:%02d %s"):format(h, d.min, d.hour < 12 and L["AM"] or L["PM"])
end

-- "Dec 9, 14:05".
function Dates:DateTime(t, withYear)
    if not tonumber(t) then return "" end
    return self:Date(t, withYear) .. ", " .. self:Time(t)
end
