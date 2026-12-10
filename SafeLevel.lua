-- AetherGuide/SafeLevel.lua
-- Safe level check (4.5): on a hardcore character, a line under the step
-- when the step's zone is above your level: the zone's lowest quest level
-- (the zone level ranges shown on the world map, ZoneLevels.lua) is higher
-- than yours, or the step's own monsters are three or more levels above you
-- (the reference risk data). "Falling behind" (LevelCheck.lua) still covers
-- every character; this is the stricter hardcore version, per zone.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SL = {}
Engine.SafeLevel = SL

SL.MONSTERS_ABOVE = 3

Engine:RegisterSetting({
    key = "safeLevelCheck", section = "safety", default = true,
    label = "Warn when a zone is above your level (Hardcore)",
    tooltip = "On a hardcore character, say under the step when its zone or its monsters are above your level, so you can level up somewhere safer first.",
})

local function P(v) return Engine.Plain(v) end

-- What's too high for you here, or nil. Pure.
-- Returns "zone", low, high or "monsters", maxLevel.
function SL.Check(level, zoneLow, zoneHigh, monsterMax)
    level = tonumber(level) or 1
    if zoneLow and zoneLow > level then return "zone", zoneLow, zoneHigh end
    if monsterMax and monsterMax >= level + SL.MONSTERS_ABOVE then return "monsters", monsterMax end
    return nil
end

local function Hardcore()
    local SW = Engine.SafeWay
    return SW and SW.IsHardcore and SW:IsHardcore() or false
end

function SL:Line(step)
    if not Engine:GetSetting("safeLevelCheck") or type(step) ~= "table" or step.virtual or not Hardcore() then return nil end
    local level = math.max(P(UnitLevel and UnitLevel("player")) or 1, Engine.knownLevel or 0)
    local ZL = Engine.ZoneLevels
    local low, high
    if ZL and ZL.Range and tonumber(step.zoneMapId) then low, high = ZL:Range(tonumber(step.zoneMapId)) end
    local risk = Engine.StepDanger and Engine.StepDanger:Risk(step) or nil
    local what, a, b = SL.Check(level, low, high, risk and tonumber(risk.maxLevel))
    local text
    if what == "zone" then
        local range = (ZL and ZL.Text) and ZL.Text(a, b or a) or tostring(a)
        text = (L["Hardcore: this zone is level %s and you're %d. Gain a level or two somewhere safer first."]):format(range, level)
    elseif what == "monsters" then
        text = (L["Hardcore: this step's monsters go up to level %d and you're %d. Gain a level or two first, or skip it."]):format(a, level)
    end
    return text and (AetherGuide:ThemeText("|cffff6666") .. text .. "|r") or nil
end

Engine:RegisterNoteLine("safeLevel", function(step) return SL:Line(step) end, 6)
