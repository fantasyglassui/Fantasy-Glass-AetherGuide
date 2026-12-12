-- AetherGuide/Race.lua
-- Race to 60 (roadmap #31): /ag race prints a race card to screenshot and
-- post in the Discord's race thread: character, realm, level, time played
-- (asked from the game, the same as /played) and the split times so far.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Race = {}
Engine.Race = Race

local function T(seconds)
    return Engine.Pace and Engine.Pace.FormatTime(seconds) or (math.floor(seconds) .. "s")
end

local function Say(msg) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg) end

-- The card's lines, for a total time played in seconds.
function Race:Card(total)
    local name = UnitName and UnitName("player") or "?"
    local realm = GetRealmName and GetRealmName() or "?"
    local level = UnitLevel and UnitLevel("player") or 0
    local _, class = UnitClass and UnitClass("player")
    local lines = {
        AetherGuide:ThemeText(L["|cffffd966AetherGuide race card|r"]),
        (L["%s of %s, level %d %s"]):format(name, realm, level, class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class) or ""),
        (L["Time played: %s"]):format(total and T(total) or L["unknown"]),
        (L["Card made %s"]):format(Engine.Dates and Engine.Dates:DateTime(time and time() or os.time(), true) or ""),
    }
    local S = Engine.Splits
    local d = S and S.Data and S.Data()
    if d and d.levels then
        local ls = {}
        for lv in pairs(d.levels) do ls[#ls + 1] = lv end
        table.sort(ls)
        local parts = {}
        for _, lv in ipairs(ls) do parts[#parts + 1] = ("%d %s"):format(lv, T(d.levels[lv])) end
        if #parts > 0 then lines[#lines + 1] = L["Splits: "] .. table.concat(parts, ", ") end
    end
    return lines
end

local waiting = false
local events = AetherGuide:EventFrame("Race")
AetherGuide.SafeRegister(events, "TIME_PLAYED_MSG")
events:SetScript("OnEvent", Engine:Guard("race", function(_, _, total)
    if not waiting then return end
    waiting = false
    for _, line in ipairs(Race:Card(tonumber(total))) do AetherGuide.Out(line) end
end))

Engine:RegisterSlash("race", function()
    if RequestTimePlayed then
        waiting = true
        RequestTimePlayed()
    else
        for _, line in ipairs(Race:Card(nil)) do AetherGuide.Out(line) end
    end
    Say(L["take a screenshot of your race card for the race thread."])
end, "your race card for the Race to 60: time played and splits")
