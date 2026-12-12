-- AetherGuide/ClassTime.lua
-- Class time estimates (roadmap #167): how long the rest of this part of the
-- route, and the route to 60, should take you, tuned to your class.
--
-- Every step has a rough length from the same simple model the route
-- generators use (talking 0.3 minutes, a kill or collect objective 4, in a
-- dungeon 6, a flight 3, plus the walk between steps). Classes don't play the
-- same, so while you play, the real time each finished step took (not
-- counting time away) is set against the model's time, and saved for your
-- class across all your characters. Once there's half an hour of it, the
-- estimate is the model's time times your class's own factor. Until then the
-- estimate says it is still learning; nothing about classes is assumed.
--
-- /ag eta shows the estimates; "Time left in this part, for your class" adds a line.
-- Other features (short sessions, rested XP) use ClassTime:Minutes().
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local CT = {}
Engine.ClassTime = CT

CT.MIN_LEARNED = 1800     -- model seconds before your class's factor is used
CT.MAX_STEP = 1800        -- a step that took longer than this was a break
CT.MAX_JUMP = 5           -- steps passed at once that still count
CT.LOW, CT.HIGH = 0.4, 3  -- the factor stays in this range
CT.LOOK_AHEAD = 2000

Engine:RegisterSetting({
    key = "classTimeLine", section = "display", default = false,
    label = "Time left in this part, for your class",
    tooltip = "A line under the step with the time left in this part of the route, tuned to how fast your class goes.",
})

---------------------------------------------------------------------------
-- The step model (minutes)
---------------------------------------------------------------------------
local TALK = { ACCEPT = true, TURNIN = true, TRAIN = true, BUY = true }
function CT.ActionMinutes(step)
    local a = step and step.action
    if a == "TRAVEL" or a == "NOTE" then return 0 end
    if a == "FLY" then return step.learn and 0.3 or 3 end
    if a == "HEARTH" then return step.hearth == "SET" and 0.3 or 0.5 end
    if TALK[a] then return 0.3 end
    if a == "COMPLETE" or a == "KILL" or a == "COLLECT" then return step.dungeon and 6 or 4 end
    if a == "GRIND" then return 0 end -- counted from your XP pace instead
    return 1.5
end

local PATH = 1.3
local ZONE_HOP = 6
local function Speed(level) return (level or 1) >= 40 and 11 or 7 end

function CT.TravelMinutes(from, to, level, jumped)
    if jumped or not (from and to) then return 0 end
    if from.cont ~= to.cont then return ZONE_HOP end
    return math.sqrt((from.x - to.x) ^ 2 + (from.y - to.y) ^ 2) * PATH / Speed(level) / 60
end

local function World(step)
    local c, x, y = Engine:GetStepWorldPos(step)
    return x and { cont = c, x = x, y = y } or nil
end

local function Level() return UnitLevel and UnitLevel("player") or 1 end

-- Model minutes for a list of step indexes of a guide, walking from `here`.
function CT.ModelMinutes(guide, list, here, level)
    local total, prev, jumped = 0, here, false
    for _, i in ipairs(list) do
        local step = guide.steps[i]
        local w = World(step)
        total = total + CT.TravelMinutes(prev, w, level, jumped) + CT.ActionMinutes(step)
        jumped = (step.action == "FLY" and not step.learn) or (step.action == "HEARTH" and step.hearth ~= "SET")
        if w then prev = w end
    end
    return total
end

---------------------------------------------------------------------------
-- Your class's factor
---------------------------------------------------------------------------
local function ClassFile() return UnitClass and select(2, UnitClass("player")) or "WARRIOR" end

function CT:Store(classFile)
    if not AetherGuideDB then return { real = 0, model = 0 } end
    AetherGuideDB.classPace = AetherGuideDB.classPace or {}
    local c = classFile or ClassFile()
    AetherGuideDB.classPace[c] = AetherGuideDB.classPace[c] or { real = 0, model = 0 }
    return AetherGuideDB.classPace[c]
end

-- Factor (real / model) for a store, or nil while still learning.
function CT.FactorOf(rec)
    if not rec or (tonumber(rec.model) or 0) < CT.MIN_LEARNED or (tonumber(rec.real) or 0) <= 0 then return nil end
    return math.max(CT.LOW, math.min(CT.HIGH, rec.real / rec.model))
end

function CT:Factor(classFile) return CT.FactorOf(self:Store(classFile)) end

-- Adds one measured stretch: real and model seconds.
function CT:Learn(realSec, modelSec, classFile)
    if not (realSec and modelSec) or modelSec <= 0 or realSec <= 0 or realSec > self.MAX_STEP then return false end
    local rec = self:Store(classFile)
    rec.real, rec.model = rec.real + realSec, rec.model + modelSec
    return true
end

---------------------------------------------------------------------------
-- Estimates
---------------------------------------------------------------------------
local function Clock()
    if Engine.Away and Engine.Away.Clock then return Engine.Away.Clock() end
    return (GetTime and GetTime()) or os.clock()
end

-- Minutes for the next steps of a guide from fromIdx, tuned to your class.
-- Returns minutes, learned (true when your class's factor was used).
function CT:Minutes(guide, fromIdx, toIdx)
    if not (guide and guide.steps) then return 0, false end
    local list = Engine:GetUpcomingSteps(guide, fromIdx or 1, self.LOOK_AHEAD, self.LOOK_AHEAD)
    if toIdx then
        local cut = {}
        for _, i in ipairs(list) do if i <= toIdx then cut[#cut + 1] = i end end
        list = cut
    end
    local c, x, y = Engine:GetPlayerWorldPos()
    local m = CT.ModelMinutes(guide, list, x and { cont = c, x = x, y = y } or nil, Level())
    local f = self:Factor()
    return m * (f or 1), f ~= nil
end

-- Minutes for this part and every part after it (through nextGuideId).
function CT:MinutesToEnd(guide, fromIdx)
    local total, learned = self:Minutes(guide, fromIdx)
    local seen = { [guide.id] = true }
    local g = guide.nextGuideId and Engine:GetGuide(guide.nextGuideId)
    while g and not seen[g.id] do
        seen[g.id] = true
        total = total + self:Minutes(g, 1)
        g = g.nextGuideId and Engine:GetGuide(g.nextGuideId)
    end
    return total, learned
end

local function T(minutes)
    return Engine.Pace and Engine.Pace.FormatTime(minutes * 60) or (math.floor(minutes) .. "m")
end
CT.Format = T

function CT:Line(step, guide, idx)
    if not Engine:GetSetting("classTimeLine") or not guide or guide.repeatable then return nil end
    local m, learned = self:Minutes(guide, idx)
    if m <= 0 then return nil end
    local text = learned and (L["About %s left in this part at your class's pace."]):format(T(m))
        or (L["About %s left in this part (still learning your class's pace)."]):format(T(m))
    return AetherGuide:ThemeText("|cff99aabb") .. text .. "|r"
end
Engine:RegisterNoteLine("classTime", function(step, guide, idx) return CT:Line(step, guide, idx) end, 82)

---------------------------------------------------------------------------
-- Measuring each finished step
---------------------------------------------------------------------------
local mark -- { guideId, idx, t, here }
function CT:OnStep(guide, idx, now)
    now = now or Clock()
    if mark and guide and mark.guideId == guide.id and idx > mark.idx and idx - mark.idx <= self.MAX_JUMP
        and not Engine:IsStepSkipped(guide.id, mark.idx) then
        local list = {}
        for i = mark.idx, idx - 1 do
            if Engine:IsStepApplicable(guide.steps[i]) and not Engine:IsStepSkipped(guide.id, i) then list[#list + 1] = i end
        end
        local model = CT.ModelMinutes(guide, list, mark.here, Level()) * 60
        self:Learn(now - mark.t, model)
    end
    local c, x, y = Engine:GetPlayerWorldPos()
    mark = guide and { guideId = guide.id, idx = idx, t = now, here = x and { cont = c, x = x, y = y } or nil } or nil
end

Engine:RegisterCallback("STEP_CHANGED", function(guide, _, idx)
    if guide and tonumber(idx) then CT:OnStep(guide, idx) end
end)

---------------------------------------------------------------------------
-- /ag eta
---------------------------------------------------------------------------
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSlash("eta", function()
    local step, idx, guide = Engine:GetActiveStep()
    if not guide then return Say(L["pick a route first."]) end
    local part, learned = CT:Minutes(guide, idx)
    local all = CT:MinutesToEnd(guide, idx)
    local className = UnitClass and UnitClass("player") or ""
    Say((L["this part: about %s. To the end of the route: about %s."]):format(T(part), T(all)))
    local rec, f = CT:Store(), CT:Factor()
    if learned then
        AetherGuide.Out("  " .. (L["Tuned to your %s pace: %.2f times the route's estimate, from %s of play."])
            :format(className, f, T(rec.real / 60)))
    else
        AetherGuide.Out("  " .. (L["Still learning your %s pace (%s of %s measured); these use the route's estimate."])
            :format(className, T(rec.model / 60), T(CT.MIN_LEARNED / 60)))
    end
    AetherGuide.Out("  " .. L["Level-up stops aren't counted: they depend on your XP pace (/ag pace)."])
end, L["time left in this part and to the end of the route, tuned to your class"])
