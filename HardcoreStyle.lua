-- AetherGuide/HardcoreStyle.lua
-- 5.0 phase 9: hardcore. Danger ratings, nearby elites, the safe way out,
-- escape hints, close calls, the zone skip and hardcore travel were already
-- there; this adds:
--
--   * Hardcore style (#89): careful, balanced or bolder. It sets when the
--     other safety features speak up: how much higher an enemy must be to
--     count, how low your health goes before the way out and escape hints
--     show, and how far ahead the danger rating looks.
--   * Gear check (#87): before a step for a quest above your level, a line
--     when your gear is badly worn or well behind your level.
--   * Danger ahead (#86, #90): close calls are noted with where they
--     happened (a setting turns that off); when a step is near one, a line
--     says so.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local HS = {}
E.HardcoreStyle = HS

-- What each style sets. Balanced is how the features shipped.
HS.STYLES = {
    careful  = { levelsAbove = 3, eliteBelow = 3, safeAlert = 0.40, escapeLow = 0.45, closeLow = 0.30, ahead = 45 },
    balanced = { levelsAbove = 4, eliteBelow = 2, safeAlert = 0.30, escapeLow = 0.35, closeLow = 0.20, ahead = 30 },
    bold     = { levelsAbove = 6, eliteBelow = 1, safeAlert = 0.20, escapeLow = 0.25, closeLow = 0.15, ahead = 20 },
}

E:RegisterSetting({ key = "hardcoreStyle", section = "safety", default = "balanced",
    choices = { { value = "careful", label = L["Careful"] }, { value = "balanced", label = L["Balanced"] },
        { value = "bold", label = L["Bolder"] } },
    label = L["Hardcore style"],
    tooltip = L["Careful speaks up early and often; bolder only when it matters. Sets the danger warnings, the way out and the escape hints."],
    onChange = function() HS:Apply() end })
E:RegisterSetting({ key = "recordCloseCalls", section = "safety", default = true,
    label = L["Note close calls and where they happen"],
    tooltip = L["When your health drops very low and you live, note where, so steps near there warn you next time."] })
E:RegisterSetting({ key = "gearCheck", section = "safety", default = true,
    label = L["Check my gear before hard quests"],
    tooltip = L["Before a quest above your level, say when your gear is badly worn or well behind your level."] })

function HS:Style()
    local s = E:GetSetting("hardcoreStyle")
    return self.STYLES[s] and s or "balanced"
end

-- Set the other features' thresholds from the style.
function HS:Apply()
    local v = self.STYLES[self:Style()]
    local D, SW, EH, HC = E.Danger, E.SafeWay, E.EscapeHints, E.HardcoreCompanion
    if D then D.LEVELS_ABOVE, D.ELITE_BELOW = v.levelsAbove, v.eliteBelow end
    if SW then SW.ALERT = v.safeAlert end
    if EH then EH.LOW = v.escapeLow end
    if HC then HC.LOW, HC.AHEAD = v.closeLow, v.ahead end
    return v
end

E:RegisterCallback("ENGINE_READY", function() HS:Apply() end)

---------------------------------------------------------------------------
-- Gear check (87)
---------------------------------------------------------------------------

HS.WORN = 0.25           -- durability share that counts as badly worn
HS.BEHIND = 8            -- item levels under your level that count as behind

-- Average durability share of what you wear, or nil.
function HS.Durability()
    if not GetInventoryItemDurability then return nil end
    local cur, max = 0, 0
    for slot = 1, 18 do
        local c, m = GetInventoryItemDurability(slot)
        c, m = Plain(c), Plain(m)
        if c and m and m > 0 then cur, max = cur + c, max + m end
    end
    if max == 0 then return nil end
    return cur / max
end

-- What's wrong for a hard step: { "worn" , "behind" }. Pure on its inputs.
function HS.GearProblems(durability, avgItemLevel, level)
    local out = {}
    if durability and durability < HS.WORN then out[#out + 1] = "worn" end
    if avgItemLevel and level and avgItemLevel < level - HS.BEHIND then out[#out + 1] = "behind" end
    return out
end

local function HardStep(step)
    if type(step) ~= "table" or not (step.action == "ACCEPT" or step.action == "COMPLETE") or not step.questId then return false end
    local level = (UnitLevel and UnitLevel("player")) or 1
    local ql = E.QuestLevel and E:QuestLevel(step.questId)
    return (ql and ql >= level + 2) or step.warn ~= nil or step.elite == true
end

E:RegisterNoteLine("gearCheck", function(step)
    if E:GetSetting("gearCheck") == false or not HardStep(step) then return nil end
    local RR = E.RaidReady
    local avg = RR and RR.AverageItemLevel and RR:AverageItemLevel()
    local problems = HS.GearProblems(HS.Durability(), avg, (UnitLevel and UnitLevel("player")) or 1)
    if #problems == 0 then return nil end
    if problems[1] == "worn" then return L["Your gear is badly worn: repair before this one."] end
    return L["Your gear is well behind your level for this one: /ag dungeongear shows what you can get."]
end, 18)

---------------------------------------------------------------------------
-- Danger ahead (86)
---------------------------------------------------------------------------

HS.NEAR = 6              -- map units (about 100 yards in most zones)

-- The close call nearest a step on its map, within HS.NEAR, or nil. Pure.
function HS.NearCloseCall(step, log)
    if type(step) ~= "table" or not (step.zoneMapId and step.x and step.y) then return nil end
    local best, bestD
    for _, c in ipairs(log or {}) do
        if c.map == step.zoneMapId and c.x and c.y then
            local d = math.sqrt((c.x - step.x) ^ 2 + (c.y - step.y) ^ 2)
            if d <= HS.NEAR and (not bestD or d < bestD) then best, bestD = c, d end
        end
    end
    return best
end

E:RegisterNoteLine("dangerAhead", function(step)
    local c = HS.NearCloseCall(step, AetherGuideCharDB and AetherGuideCharDB.closeCalls)
    if not c then return nil end
    local ago = E.Ago and c.at and E.Ago((time and time() or 0) - c.at) or nil
    if ago then return (L["You had a close call near here %s ago: go carefully."]):format(ago) end
    return L["You had a close call near here: go carefully."]
end, 17)
