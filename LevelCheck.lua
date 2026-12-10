-- AetherGuide/LevelCheck.lua
-- Falling behind or ahead (roadmap #61): a line under the step note when
-- you're under-leveled for the quests coming up, or far enough ahead of this
-- part of the route that you could skip on to the next one.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local LevelCheck = {}
Engine.LevelCheck = LevelCheck

local LOOKAHEAD_PICKUPS = 6 -- upcoming pickups looked at
local LOOKAHEAD_STEPS = 40
local BEHIND_BY = 2         -- this many levels under an upcoming pickup = behind
local AHEAD_BY = 2          -- this many levels over the part's top level = ahead

Engine:RegisterSetting({
    key = "levelHeadsUp", section = "quests",
    label = "Level check under the step",
    tooltip = "A line under the step when you're behind the level the next quests need, or far enough ahead to skip on.",
    default = true,
})

local function PlayerLevel()
    return math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0)
end

-- The highest level the next few pickups need, and the first quest that needs it.
function LevelCheck:UpcomingNeed(guide, idx)
    local need, needStep, seen = nil, nil, 0
    for i = idx, math.min(#guide.steps, idx + LOOKAHEAD_STEPS) do
        local s = guide.steps[i]
        if s.action == "ACCEPT" and Engine:IsStepApplicable(s) and not Engine.IsStepDone(Engine, guide, i) then
            seen = seen + 1
            local l = tonumber(s.minLevel)
            if l and (not need or l > need) then need, needStep = l, s end
            if seen >= LOOKAHEAD_PICKUPS then break end
        end
    end
    return need, needStep
end

-- The line to show, or nil.
function LevelCheck:Line(step, guide, idx)
    if not guide or not step or not idx or step.virtual then return nil end
    if Engine.GetSetting and Engine:GetSetting("levelHeadsUp") == false then return nil end
    local level = PlayerLevel()

    local need = self:UpcomingNeed(guide, idx)
    if need and need - level >= BEHIND_BY then
        return (AetherGuide:ThemeText(L["|cffffb366Falling behind:|r the next quests need level %d and you're %d. Kill what you pass on the way, or do a dungeon at your level."]))
            :format(need, level)
    end

    local SA = Engine.StartAnywhere
    local top = SA and select(2, SA:LevelRange(guide)) or tonumber(guide.maxLevel)
    local nextGuide = guide.nextGuideId and Engine:GetGuide(guide.nextGuideId)
    local remaining = #guide.steps - idx
    if top and level - top >= AHEAD_BY and remaining > #guide.steps * 0.1 then
        if nextGuide then
            return (AetherGuide:ThemeText(L["|cff66ff99Ahead of the route:|r you're level %d and this part is made for up to %d. You could skip on to %s (/ag start)."])):format(
                level, top, nextGuide.title or nextGuide.id)
        end
        return (AetherGuide:ThemeText(L["|cff66ff99Ahead of the route:|r you're level %d and this part is made for up to %d. Type /ag start to find a better place."])):format(level, top)
    end
    return nil
end

Engine:RegisterNoteLine("levelCheck", function(step, guide, idx)
    return LevelCheck:Line(step, guide, idx)
end, 40)
