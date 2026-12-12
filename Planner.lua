-- AetherGuide/Planner.lua
-- Planning your play (roadmap, 4.0):
--   * Session goal: /ag goal 30 sets a level to reach; the tracker shows how
--     long it should take at your pace, and says so when you get there.
--     /ag goal clears it.
--   * Level-up card: at each new level, a short card in chat with talent
--     points to spend, whether training is due and quests ready to hand in.
--   * Reset planner: /ag resets lists your raid and dungeon lockouts and
--     when each one resets.
--   * Weekly recap: /ag week shows levels, quests and time played this week
--     on this character (time only counts while you're not away).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local P = {}
Engine.Planner = P

P.WEEK = 7 * 24 * 3600

Engine:RegisterSetting({
    key = "levelUpCard", section = "quests", default = true,
    label = "Level-up card",
    tooltip = "At each new level, a short note in chat: talent points to spend, training, and quests ready to hand in.",
})

local function Now() return (time and time()) or (os and os.time and os.time()) or 0 end
local function Format(s) return Engine.Pace and Engine.Pace.FormatTime(s) or tostring(math.floor((s or 0) / 60)) .. "m" end
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Level() return math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0) end

---------------------------------------------------------------------------
-- Session goal
---------------------------------------------------------------------------
function P:Goal() return AetherGuideCharDB and AetherGuideCharDB.goalLevel end

function P:SetGoal(level)
    if not AetherGuideCharDB then return end
    AetherGuideCharDB.goalLevel = level
end

function P:GoalLine()
    local goal = self:Goal()
    if not goal then return nil end
    local text = Engine.Pace and Engine.Pace:TimeToLevelText(goal)
    if text then return AetherGuide:ThemeText("|cff7fd1ff") .. (L["Goal: level %d, %s at your pace."]):format(goal, text) .. "|r" end
    return AetherGuide:ThemeText("|cff7fd1ff") .. (L["Goal: level %d."]):format(goal) .. "|r"
end

Engine:RegisterNoteLine("goal", function() return P:GoalLine() end, 85)

Engine:RegisterSlash("goal", function(rest)
    local n = tonumber((rest or ""):match("%d+"))
    if not n then
        P:SetGoal(nil)
        return Say(L["goal cleared. /ag goal <level> sets one."])
    end
    if n <= Level() or n > 60 then return Say(L["pick a level above yours, up to 60."]) end
    P:SetGoal(n)
    Say((L["goal set: level %d."]):format(n))
end, L["set a level to reach this session (/ag goal 30), or clear it (/ag goal)"])

---------------------------------------------------------------------------
-- Level-up card
---------------------------------------------------------------------------
-- New spells come at every even level for every class. Pure.
function P.TrainingDue(level) return level >= 2 and level % 2 == 0 end

function P:CardLines(level)
    local lines = { (L["Level %d!"]):format(level) }
    -- Talent reminders say the points themselves, with a suggestion.
    local points = (Engine:GetSetting("talentReminder") ~= true and Engine.Talents) and Engine.Talents:Unspent() or 0
    if points > 0 then lines[#lines + 1] = (L["%d talent points to spend."]):format(points) end
    if P.TrainingDue(level) then lines[#lines + 1] = L["New spells are waiting at your class trainer."] end
    local F = Engine.FieldNotes
    if F then
        local xp, n = F.ReadyXP(F:FinishedQuests())
        if n > 0 then lines[#lines + 1] = (L["%d quests ready to hand in."]):format(n) end
    end
    local goal = self:Goal()
    if goal and level >= goal then
        lines[#lines + 1] = (L["You reached your goal of level %d."]):format(goal)
        self:SetGoal(nil)
    end
    return lines
end

function P:OnLevelUp(level)
    self:Week().levels = self:Week().levels + 1
    if not Engine:GetSetting("levelUpCard") then
        local goal = self:Goal()
        if goal and level >= goal then self:SetGoal(nil) end
        return
    end
    local lines = self:CardLines(level)
    if #lines < 2 then return end -- just "Level 5!": the game says that already
    AetherGuide.Out(AetherGuide:ThemeText("|cffffd966AetherGuide:|r ") .. table.concat(lines, " "))
end

---------------------------------------------------------------------------
-- Reset planner
---------------------------------------------------------------------------
function P:Lockouts()
    local list = {}
    if not (GetNumSavedInstances and GetSavedInstanceInfo) then return list end
    for i = 1, GetNumSavedInstances() do
        local name, _, reset, _, locked = GetSavedInstanceInfo(i)
        if name and locked ~= false and (tonumber(reset) or 0) > 0 then list[#list + 1] = { name = name, reset = reset } end
    end
    table.sort(list, function(a, b) return a.reset < b.reset end)
    return list
end

Engine:RegisterSlash("resets", function()
    local list = P:Lockouts()
    if #list == 0 then return Say(L["you have no raid or dungeon lockouts right now."]) end
    Say(L["your lockouts:"])
    for _, l in ipairs(list) do AetherGuide.Out(("  %s: %s"):format(l.name, (L["resets in %s"]):format(Format(l.reset)))) end
end, L["your raid and dungeon lockouts, and when each resets"])

---------------------------------------------------------------------------
-- Weekly recap
---------------------------------------------------------------------------
-- The week a time falls in (weeks start Tuesday 00:00 UTC, as resets do on
-- most realms). Pure: returns the start time.
function P.WeekStart(t)
    local epochTuesday = 5 * 24 * 3600 -- 1970-01-06 was a Tuesday
    return t - ((t - epochTuesday) % P.WEEK)
end

function P:Week()
    local db = AetherGuideCharDB
    if not db then return { levels = 0, quests = 0, seconds = 0 } end
    local start = P.WeekStart(Now())
    if type(db.week) ~= "table" or db.week.start ~= start then
        db.lastWeek = type(db.week) == "table" and db.week or db.lastWeek
        db.week = { start = start, levels = 0, quests = 0, seconds = 0 }
    end
    return db.week
end

function P.WeekLine(w)
    return (L["%d levels, %d quests, %s played"]):format(w.levels or 0, w.quests or 0, Format(w.seconds or 0))
end

Engine:RegisterSlash("week", function()
    Say((L["this week: %s."]):format(P.WeekLine(P:Week())))
    local last = AetherGuideCharDB and AetherGuideCharDB.lastWeek
    if last then AetherGuide.Out("  " .. (L["Last week: %s."]):format(P.WeekLine(last))) end
    -- 6.0: the adventure log's summary (split, best day, against last week).
    local AS = Engine.AdventureStats
    if AS and Engine.ActivityLog and Engine.ActivityLog:On() then
        for _, l in ipairs(AS:WeekLines(0)) do AetherGuide.Out("  " .. l) end
    end
end, L["levels, quests and time played this week on this character"])

-- Time played, counted with the away-aware clock.
local clock = function() return (Engine.Away and Engine.Away.Clock or GetTime or os.clock)() end
local lastTick
function P:Tick()
    local now = clock()
    if lastTick and now >= lastTick then self:Week().seconds = self:Week().seconds + (now - lastTick) end
    lastTick = now
end
if Engine.RegisterNavigationTask then
    Engine:RegisterNavigationTask("planner", 5, function() return true end, function() P:Tick() end)
end

local events = AetherGuide:EventFrame("Planner")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(events, "QUEST_TURNED_IN")
AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
events:SetScript("OnEvent", Engine:Guard("planner", function(_, event, a)
    if event == "PLAYER_LEVEL_UP" then P:OnLevelUp(tonumber(a) or Level())
    elseif event == "QUEST_TURNED_IN" then P:Week().quests = P:Week().quests + 1
    elseif event == "PLAYER_LOGOUT" then P:Tick() end
end))
