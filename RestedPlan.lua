-- AetherGuide/RestedPlan.lua
-- Rested XP and your session (roadmap #164): plans the session around your
-- rested experience and says where to stop.
--
--   * While you have rested XP, how much is left, and (once it has been seen
--     going down this session) about how long it lasts at the rate you're
--     using it.
--   * Where to stop: the first step on your route near an inn after your
--     rested XP should run out, with the time to it (ClassTime.lua's
--     estimate), so you log out rested for next time.
--   * The moment it runs out during a session, one line under the step says
--     so and names that stop.
--
-- Rested XP itself comes from the game (GetXPExhaustion). /ag rested shows
-- the plan.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RP = {}
Engine.RestedPlan = RP

RP.MIN_SECONDS = 600   -- watch rested XP go down this long before saying how long it lasts
RP.INN_RANGE = 250     -- yards from a step to an inn
RP.LOOK_AHEAD = 400

Engine:RegisterSetting({
    key = "restedPlan", section = "quests", default = true,
    label = "Rested XP plan",
    tooltip = "Says when your rested XP runs out and the first stop on your route near an inn after that, so you log out rested. /ag rested shows the plan.",
})

---------------------------------------------------------------------------
-- Pure helpers (tested)
---------------------------------------------------------------------------
-- Minutes until the pool runs out at the rate it has gone down, or nil.
function RP.MinutesLeft(pool, used, seconds)
    if not pool or pool <= 0 or not used or used <= 0 or not seconds or seconds < RP.MIN_SECONDS then return nil end
    return pool / (used / seconds) / 60
end

---------------------------------------------------------------------------
-- This session
---------------------------------------------------------------------------
local function Now()
    if Engine.Away and Engine.Away.Clock then return Engine.Away.Clock() end
    return (GetTime and GetTime()) or os.clock()
end
local function Pool() return tonumber(GetXPExhaustion and GetXPExhaustion()) or 0 end

RP.session = { start = nil, used = 0, last = nil, hadRest = false, ranOut = false }

function RP:Observe(pool, t)
    local s = self.session
    t = t or Now()
    if not s.start then s.start = t end
    if pool > 0 then s.hadRest = true end
    if s.last and pool < s.last then s.used = s.used + (s.last - pool) end
    if s.hadRest and pool <= 0 and s.last and s.last > 0 then s.ranOut = true; s.ranOutAt = t end
    s.last = pool
end

function RP:MinutesLeftNow()
    local s = self.session
    if not s.start then return nil end
    return RP.MinutesLeft(Pool(), s.used, Now() - s.start)
end

-- 8.0 leveling lab (8153): before rested XP has been seen going down this
-- session, an estimate from your pace (XP an hour) and the share of it that
-- comes from monsters (XPSources.lua, or the route planner's assumption):
-- rested XP only doubles monster experience, so that share uses it up. Pure.
function RP.EstimateMinutes(pool, pace, monsterShare)
    if not pool or pool <= 0 or not pace or pace <= 0 or not monsterShare or monsterShare <= 0 then return nil end
    return pool / (pace * monsterShare / 60)
end

-- Rested XP built while logged out in an inn or a city: 5% of a level every
-- 8 hours, up to a level and a half (the game's rule). Pure.
function RP.BuiltWhileAway(pool, levelXP, hours)
    if not levelXP or levelXP <= 0 then return pool or 0 end
    return math.min(levelXP * 1.5, (pool or 0) + levelXP * 0.05 * (hours or 0) / 8)
end

function RP:EstimateNow(pool)
    local P = Engine.Pace
    local pace = P and P.EstimateRate and (P:EstimateRate())
    local XS, Lab = Engine.XPSources, Engine.LevelingLab
    local share
    local t = XS and XS.Total and XS:Total()
    if t and (t.t or 0) >= (XS.MIN_QUEST_XP or 20000) then
        share = ((t.k or 0) + (t.d or 0)) / t.t
    elseif Lab and Lab.KILL_RATIO then
        share = Lab.KILL_RATIO / (1 + Lab.KILL_RATIO)
    end
    return RP.EstimateMinutes(pool, pace, share)
end

---------------------------------------------------------------------------
-- Where to stop
---------------------------------------------------------------------------
local function InnNear(step)
    local R = Engine.ReferenceWorld
    local mid = tonumber(step and step.zoneMapId)
    if not (R and R.Services and mid) then return nil end
    if step.action == "HEARTH" and step.hearth == "SET" then return { name = step.npcName, mapId = mid, x = step.x, y = step.y } end
    local c, sx, sy = Engine:GetStepWorldPos(step)
    if not sx then return nil end
    local side = UnitFactionGroup and UnitFactionGroup("player") or nil
    local best, bestYards
    for _, s in ipairs(R:Services(mid, "inn", side) or {}) do
        local ic, ix, iy = Engine:GetStepWorldPos({ zoneMapId = mid, x = s[5], y = s[6] })
        if ix and ic == c then
            local yards = math.sqrt((ix - sx) ^ 2 + (iy - sy) ^ 2)
            if yards <= RP.INN_RANGE and (not bestYards or yards < bestYards) then
                best, bestYards = { name = s[2], mapId = mid, x = s[5], y = s[6] }, yards
            end
        end
    end
    return best
end
RP.InnNear = InnNear

-- The first route step near an inn at least `afterMinutes` from now:
-- { idx, step, inn, minutes }, or the last one found before the look-ahead ends.
function RP:StopAfter(afterMinutes)
    local CT = Engine.ClassTime
    local step, idx, guide = Engine:GetActiveStep()
    if not (guide and idx and CT) then return nil end
    local list = Engine:GetUpcomingSteps(guide, idx, self.LOOK_AHEAD, self.LOOK_AHEAD * 2)
    local last
    for _, i in ipairs(list) do
        local inn = InnNear(guide.steps[i])
        if inn then
            local minutes = CT:Minutes(guide, idx, i)
            last = { idx = i, step = guide.steps[i], inn = inn, minutes = minutes }
            if minutes >= (afterMinutes or 0) then return last end
        end
    end
    return last
end

local function InnText(stop)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(stop.inn.mapId)
    local zone = info and info.name
    local name = stop.inn.name or L["the inn"]
    return zone and (L["%s in %s"]):format(name, zone) or name
end

local function T(m) return Engine.ClassTime and Engine.ClassTime.Format(m) or (math.floor(m) .. "m") end

-- The plan as lines of text.
function RP:Plan()
    local lines = {}
    local level = UnitLevel and UnitLevel("player") or 1
    local max = UnitXPMax and AetherGuide.Plain(UnitXPMax("player")) or 0
    local pool = Pool()
    if level >= 60 or max <= 0 then return { L["Rested XP doesn't matter at the top level."] } end
    local left = self:MinutesLeftNow()
    if pool > 0 then
        lines[#lines + 1] = (L["Rested XP: %s (%d%% of a level). Monsters give double XP until it's used."])
            :format(Engine.Pace and Engine.Pace.FormatXP(pool) or tostring(pool), math.floor(pool * 100 / max + 0.5))
        if left then
            lines[#lines + 1] = (L["At the rate you're using it, it lasts about %s more."]):format(T(left))
        else
            local guess = self:EstimateNow(pool)
            if guess then
                left = guess
                lines[#lines + 1] = (L["At your pace it should last about %s more (%s)."]):format(T(guess),
                    Engine.ConfidenceLabel and Engine:ConfidenceLabel(0.5):lower() or "")
            end
        end
    else
        lines[#lines + 1] = L["No rested XP right now."]
    end
    local stop = self:StopAfter(left or 0)
    if stop then
        lines[#lines + 1] = (L["Good place to stop: %s, at step %d (about %s from here)."]):format(InnText(stop), stop.idx, T(stop.minutes))
    end
    lines[#lines + 1] = L["Log out in an inn or a city and rested XP builds up while you're away."]
    local after = RP.BuiltWhileAway(pool, max, 8)
    if after > pool then
        lines[#lines + 1] = (L["Eight hours there gives you about %s (5%% of a level every 8 hours, up to a level and a half)."])
            :format(Engine.Pace and Engine.Pace.FormatXP(after) or tostring(math.floor(after)))
    end
    return lines, stop
end

---------------------------------------------------------------------------
-- The line when it runs out
---------------------------------------------------------------------------
RP.told = false
function RP:Line()
    if not Engine:GetSetting("restedPlan") or not self.session.ranOut or self.told then return nil end
    local now = Now()
    if now - (self.session.ranOutAt or now) > 300 then self.told = true; return nil end
    local stop = self:StopAfter(0)
    local text = L["Your rested XP is used up."]
    if stop then text = text .. " " .. (L["Good place to stop: %s (about %s)."]):format(InnText(stop), T(stop.minutes)) end
    return AetherGuide:ThemeText("|cffffd966") .. text .. "|r"
end
Engine:RegisterNoteLine("restedPlan", function() return RP:Line() end, 90)

local events = AetherGuide:EventFrame("RestedPlan")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
AetherGuide.SafeRegister(events, "UPDATE_EXHAUSTION")
AetherGuide.SafeRegister(events, "PLAYER_XP_UPDATE")
events:SetScript("OnEvent", Engine:Guard("rested plan", function() RP:Observe(Pool()) end))

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
function RP.PrintPlan()
    local lines = RP:Plan()
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end
Engine:RegisterSlash("rested", RP.PrintPlan, L["your rested XP, how long it lasts and a good place to stop"])
