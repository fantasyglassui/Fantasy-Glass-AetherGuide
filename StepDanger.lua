-- AetherGuide/StepDanger.lua
-- Danger score per step (4.5): low, medium or high for each step, from the
-- add-on's data: the levels of the monsters linked to the step's quest and
-- whether any are elite (the reference risk data, from QuestieDB), dungeons,
-- group quests and the route's own warning. Medium and high show as a line
-- under the step with the reasons ("Danger: high (elite monsters, monsters up
-- to level 25)"); low isn't shown. It takes the place of the older
-- "Reference risk" line while it's on. Other features can add reasons
-- through SD:AddSource(fn) (patrols, for one).
-- The data isn't complete: a low score doesn't mean a step is safe.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SD = {}
Engine.StepDanger = SD

SD.HIGH = 5
SD.MEDIUM = 2
SD.sources = {}   -- fn(step, level) -> points, reason (or nil)

Engine:RegisterSetting({
    key = "stepDanger", section = "safety", default = true,
    label = "Danger score under the step",
    tooltip = "Rate each step low, medium or high from its monsters' levels, elites, group size and the route's warnings, and show medium and high under the step. The data isn't complete: low doesn't mean safe.",
})

local function P(v) return Engine.Plain(v) end
local function Level() return math.max(P(UnitLevel and UnitLevel("player")) or 1, Engine.knownLevel or 0) end

function SD:AddSource(fn) self.sources[#self.sources + 1] = fn end

-- Points and reasons for a step. Pure apart from the sources.
-- risk = the reference risk record { maxLevel, elite } or nil.
-- 9.0 (9213): the third return is each factor with its points and where it
-- comes from: { { points, reason, source = "route"|"quest"|"check" } }.
function SD.Score(step, level, risk)
    local points, why, factors = 0, {}, {}
    local function add(p, reason, source)
        points = points + p
        if reason then why[#why + 1] = reason end
        factors[#factors + 1] = { points = p, reason = reason, source = source or "check" }
    end
    if type(step) ~= "table" then return 0, why, factors end
    level = tonumber(level) or 1
    if step.dungeon then add(3, (L["dungeon: %s"]):format(tostring(step.dungeon)), "route") end
    local group = tonumber(step.groupSize) or 1
    if group > 1 then add(2, (L["meant for %d players"]):format(group), "route") end
    if risk then
        if risk.elite then add(3, L["elite monsters"], "quest") end
        local top = tonumber(risk.maxLevel)
        if top and top >= level + 3 then add(3, (L["monsters up to level %d"]):format(top), "quest")
        elseif top and top >= level + 1 then add(1, (L["monsters up to level %d"]):format(top), "quest") end
    end
    if Engine.GetStepWarning and Engine:GetStepWarning(step) then add(2, L["the route warns about it"], "route") end
    for _, fn in ipairs(SD.sources) do
        local ok, p, reason = pcall(fn, step, level)
        if ok and tonumber(p) and p > 0 then add(p, reason, "check") end
    end
    return points, why, factors
end

-- "low", "medium" or "high". Pure.
function SD.Rating(points)
    if points >= SD.HIGH then return "high" end
    if points >= SD.MEDIUM then return "medium" end
    return "low"
end

function SD:Risk(step)
    local R = Engine.ReferenceWorld
    local G = Engine.Guidance
    if not (R and R.Risk and step and tonumber(step.questId) and step.questId > 0) then return nil end
    if G and G.InCombat and G.InCombat() and not R.risks then return nil end -- don't load data in a fight
    local ok, r = pcall(R.Risk, R, step.questId)
    return ok and r or nil
end

-- rating, points, reasons for a step.
function SD:Rate(step)
    local points, why = SD.Score(step, Level(), self:Risk(step))
    return SD.Rating(points), points, why
end

local COLORS = { medium = "|cffffcc66", high = "|cffff6666" }
local NAMES = { low = L["low"], medium = L["medium"], high = L["high"] }

function SD:Line(step, evidenceAlreadyShown)
    if not Engine:GetSetting("stepDanger") or type(step) ~= "table" or step.virtual then return nil end
    local rating, _, why = self:Rate(step, evidenceAlreadyShown)
    if rating == "low" or (evidenceAlreadyShown and #why == 0) then return nil end
    local text = (L["Danger: %s (%s)."]):format(NAMES[rating], table.concat(why, ", "))
    return AetherGuide:ThemeText(COLORS[rating]) .. text .. "|r"
end

Engine:RegisterNoteLine("stepDanger", function(step) return SD:Line(step) end, 7)
