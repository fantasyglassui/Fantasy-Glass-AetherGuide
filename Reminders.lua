-- AetherGuide/Reminders.lua
-- Small reminders under the step (roadmap, 4.0):
--   * Rested XP on the tracker: how much rested experience is left.
--   * Repair reminder: when your gear is wearing out.
--   * Quest timer alerts: a timed quest running out (a line, and a chat
--     warning at 5 minutes and at 1 minute).
--   * Level-up screenshots: a screenshot at each level-up, if you turn it on.
--   * Time to reach the step: about how long the trip takes at your speed.
--   * Pause guide (/ag pause): the line that says the guide is paused.
-- Each has its own setting.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local R = {}
Engine.Reminders = R

R.REPAIR_AT = 20          -- percent: warn when any piece is at or under this
R.TIMER_WARN = { 300, 60 } -- seconds left when a timed quest warns in chat
R.SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 } -- equipment slots that wear

Engine:RegisterSetting({
    key = "restedLine", section = "quests", default = true,
    label = "Show rested XP",
    tooltip = "Under the step, how much rested experience you have left while leveling.",
})
Engine:RegisterSetting({
    key = "repairReminder", section = "gear", default = true,
    label = "Remind me to repair",
    tooltip = "Under the step, a reminder when a piece of your gear is nearly broken.",
})
Engine:RegisterSetting({
    key = "questTimerAlerts", section = "quests", default = true,
    label = "Warn when a timed quest runs low",
    tooltip = "Show the time left on timed quests under the step, and warn in chat at 5 minutes and 1 minute.",
})
Engine:RegisterSetting({
    key = "timeToStep", section = "display", default = true,
    label = "Time to reach the step",
    tooltip = "Under the step, about how long it takes to get there on foot or mounted.",
})
Engine:RegisterSetting({
    key = "levelScreenshots", section = "display", default = false,
    label = "Screenshot each level-up",
    tooltip = "Take a screenshot when you reach a new level.",
})

---------------------------------------------------------------------------
-- Pure helpers (tested)
---------------------------------------------------------------------------
-- Rested XP as a share of the level, rounded, capped at 150%.
function R.RestedPercent(rested, maxXP)
    rested, maxXP = tonumber(rested), tonumber(maxXP)
    if not rested or rested <= 0 or not maxXP or maxXP <= 0 then return 0 end
    return math.min(150, math.floor(rested * 100 / maxXP + 0.5))
end

-- Lowest durability among worn gear, as a percent, or nil (nothing that wears).
-- read(slot) returns current, maximum (the game's GetInventoryItemDurability).
function R.LowestDurability(read)
    local lowest
    for _, slot in ipairs(R.SLOTS) do
        local cur, max = read(slot)
        cur, max = tonumber(cur), tonumber(max)
        if cur and max and max > 0 then
            local pct = cur * 100 / max
            if not lowest or pct < lowest then lowest = pct end
        end
    end
    return lowest and math.floor(lowest + 0.5) or nil
end

-- Which warnings a timer crosses between two readings (seconds left).
function R.CrossedWarnings(before, now)
    local out = {}
    for _, at in ipairs(R.TIMER_WARN) do
        if before and now and before > at and now <= at then out[#out + 1] = at end
    end
    return out
end

R.RUN_SPEED = 7        -- yards a second on foot
R.TIME_FROM = 30       -- seconds: shorter trips need no line

-- Seconds to cover yards at speed (yards a second). Pure.
function R.TravelSeconds(yards, speed)
    yards, speed = tonumber(yards), tonumber(speed)
    if not yards or not speed or speed <= 0 then return nil end
    return yards / speed
end

local function Format(seconds)
    if Engine.Pace and Engine.Pace.FormatTime then return Engine.Pace.FormatTime(seconds) end
    return ("%dm"):format(math.floor((seconds or 0) / 60 + 0.5))
end

---------------------------------------------------------------------------
-- Lines under the step
---------------------------------------------------------------------------
function R:RestedLine()
    if not Engine:GetSetting("restedLine") then return nil end
    local level = UnitLevel and UnitLevel("player") or 0
    if level >= 60 or not GetXPExhaustion or not UnitXPMax then return nil end
    local rested = GetXPExhaustion()
    local pct = R.RestedPercent(rested, AetherGuide.Plain(UnitXPMax("player")))
    if pct <= 0 then return nil end
    return AetherGuide:ThemeText("|cff7fb2ff") .. (L["Rested: %d%% of a level (%s XP)."]):format(pct, Engine.Pace and Engine.Pace.FormatXP(rested) or tostring(rested)) .. "|r"
end

function R:RepairLine()
    if not Engine:GetSetting("repairReminder") or not GetInventoryItemDurability then return nil end
    local lowest = R.LowestDurability(function(slot) return GetInventoryItemDurability(slot) end)
    if not lowest or lowest > R.REPAIR_AT then return nil end
    if lowest <= 0 then
        return AetherGuide:ThemeText(L["|cffff6666Broken gear:|r a piece of your gear is broken and does nothing until you repair it."])
    end
    return AetherGuide:ThemeText(L["|cffffd966Repair soon:|r a piece of your gear is down to %d%%."]):format(lowest)
end

-- Timed quests in your log: { { title, seconds }, ... }.
function R:Timers()
    local list = {}
    if not GetQuestTimers then return list end
    local timers = { GetQuestTimers() }
    for i, seconds in ipairs(timers) do
        local title
        if GetQuestIndexForTimer and GetQuestLogTitle then
            local idx = GetQuestIndexForTimer(i)
            title = idx and GetQuestLogTitle(idx)
        end
        list[#list + 1] = { title = title or L["A timed quest"], seconds = tonumber(seconds) or 0 }
    end
    return list
end

function R:TimerLine()
    if not Engine:GetSetting("questTimerAlerts") then return nil end
    local parts = {}
    for _, t in ipairs(self:Timers()) do parts[#parts + 1] = (L["%s: %s left"]):format(t.title, Format(t.seconds)) end
    if #parts == 0 then return nil end
    return AetherGuide:ThemeText("|cffffd966") .. table.concat(parts, ", ") .. "|r"
end

-- Your speed now if you're moving, else your known riding speed when
-- mounted, else running speed.
function R:CurrentSpeed()
    local P = AetherGuide.Plain
    local moving = GetUnitSpeed and P(GetUnitSpeed("player"))
    if moving and moving > 0 and not (UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player"))) then return moving end
    if IsMounted and AetherGuide.Plain(IsMounted()) and Engine.Travel and Engine.Travel.Speed then return Engine.Travel:Speed() end
    return R.RUN_SPEED
end

function R:TimeLine(step)
    if not Engine:GetSetting("timeToStep") or not step then return nil end
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then return nil end
    local yards = Engine:GetDistanceToStep(step)
    local seconds = R.TravelSeconds(yards, self:CurrentSpeed())
    if not seconds or seconds < R.TIME_FROM then return nil end
    return AetherGuide:ThemeText("|cff99aabb") .. (L["About %s to get there."]):format(Format(seconds)) .. "|r"
end

Engine:RegisterNoteLine("paused", function()
    if Engine:IsPaused() then
        return AetherGuide:ThemeText(L["|cffffd966Paused:|r steps won't tick off and quests won't be taken for you. Type |cffffd966/ag pause|r to carry on."])
    end
end, 1)
Engine:RegisterSlash("pause", function()
    if Engine.RunOwnsReturn and Engine:RunOwnsReturn() then
        Engine:Print(L["Review the saved run and its return first. Use /ag journey trip recover."])
        return
    end
    Engine:SetPaused(not Engine:IsPaused())
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (Engine:IsPaused() and L["paused. Type /ag pause again to carry on."] or L["carrying on from where you were."]))
end, L["pause the guide without losing your place, or carry on"])

Engine:RegisterNoteLine("timeToStep", function(step) return R:TimeLine(step) end, 3)
Engine:RegisterNoteLine("questTimers", function() return R:TimerLine() end, 8)
Engine:RegisterNoteLine("repair", function() return R:RepairLine() end, 60)
Engine:RegisterNoteLine("rested", function() return R:RestedLine() end, 90)

---------------------------------------------------------------------------
-- Chat warnings for timers, and level-up screenshots
---------------------------------------------------------------------------
local lastSeen = {}
function R:CheckTimers()
    if not Engine:GetSetting("questTimerAlerts") then return end
    local seen = {}
    for _, t in ipairs(self:Timers()) do
        for _, at in ipairs(R.CrossedWarnings(lastSeen[t.title], t.seconds)) do
            AetherGuide.Out(AetherGuide:ThemeText("|cffff6666AetherGuide:|r ") .. (L["%s has %s left."]):format(t.title, Format(at)))
            if Engine.PlayWarningSound then Engine.PlayWarningSound() end
        end
        seen[t.title] = t.seconds
    end
    lastSeen = seen
end

if Engine.RegisterNavigationTask then
    Engine:RegisterNavigationTask("questTimers", 1, function() return GetQuestTimers ~= nil and (select("#", GetQuestTimers())) > 0 end,
        function() R:CheckTimers() end)
end

local events = AetherGuide:EventFrame("Reminders")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
events:SetScript("OnEvent", Engine:Guard("reminders", function(_, event)
    if event == "PLAYER_LEVEL_UP" and Engine:GetSetting("levelScreenshots") and Screenshot then
        -- A moment later, so the level-up glow is on screen.
        if C_Timer and C_Timer.After then C_Timer.After(1, Screenshot) else Screenshot() end
    end
end))
