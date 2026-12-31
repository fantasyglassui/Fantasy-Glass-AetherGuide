-- AetherGuide/HardcoreSafeWay.lua
-- Hardcore companion, the safe way out (roadmap #121). When a fight goes
-- badly (your health drops under 30% in combat), say where to run:
--   * the way you came: a spot you passed through a little earlier, out of
--     combat and with good health. AetherGuide remembers your last few
--     hundred yards of travel while you play (only in memory, never saved).
--   * the zone's town: the nearest inn or flight master of your faction on
--     this map, from the reference data.
-- Roads aren't in the data, so they aren't offered. /ag safe asks any time
-- and puts a waypoint on the best one (hardcore guides keep waypoints off).
-- Advice only: it never moves you.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SW = {}
Engine.SafeWay = SW

-- A setting that is on by itself only for Hardcore characters: until the
-- player sets it, it follows SW:IsHardcore(); once set, their choice wins.
function Engine:HardcoreOnly(key)
    local v = AetherGuideDB and AetherGuideDB[key]
    if v ~= nil then return v and true or false end
    return SW:IsHardcore()
end

SW.ALERT = 0.30      -- health share that counts as a fight going badly
SW.GOOD = 0.50       -- health share for a spot to count as safe
SW.EVERY = 2         -- seconds between trail points
SW.STEP = 12         -- yards you must move for a new trail point
SW.KEEP = 40         -- trail points kept
SW.BACK_MIN = 35     -- the way back must be at least this far (yards)...
SW.BACK_MAX = 400    -- ...and no further than this
SW.trail = {}        -- { cont, wx, wy, map, x, y (0-1), at }
SW.alerted = false   -- said it in this fight already

Engine:RegisterSetting({
    key = "safeWayOut", section = "safety",
    label = "Safe way out (Hardcore)",
    tooltip = "On a hardcore character, when a fight goes badly, say where to run: back the way you came, or the zone's town. /ag safe asks any time.",
    default = true,
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
-- The low-health alert gets through focus mode (6.0 final #35).
local function SayCritical(text) Engine:PrintCritical(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function P(v) return AetherGuide.Plain(v) end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------
local function Yards(a, b)
    if not (a and b) or a.cont ~= b.cont then return math.huge end
    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
end
SW.Yards = Yards

-- Add a point to the trail when you've moved far enough. Returns true if added.
function SW.AddPoint(trail, point)
    local last = trail[#trail]
    if last and Yards(last, point) < SW.STEP then return false end
    trail[#trail + 1] = point
    while #trail > SW.KEEP do table.remove(trail, 1) end
    return true
end

-- The newest trail point far enough back to be out of this fight. Pure.
function SW.WayBack(trail, here)
    if not here then return nil end
    for i = #trail, 1, -1 do
        local p = trail[i]
        local d = Yards(p, here)
        if d >= SW.BACK_MIN and d <= SW.BACK_MAX then return p, d end
    end
    return nil
end

-- One of eight compass words for a move on a map (x grows east, y south).
local COMPASS = { "east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east" }
function SW.Compass(dx, dy)
    if math.abs(dx) < 1e-9 and math.abs(dy) < 1e-9 then return nil end
    local angle = math.atan2(dy, dx) -- 0 = east, pi/2 = south
    local i = math.floor(angle / (math.pi / 4) + 0.5) % 8
    return L[COMPASS[i + 1]]
end

local function Round(y) return math.max(10, math.floor(y / 10 + 0.5) * 10) end

---------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------
function SW:IsHardcore()
    if Engine.IsHardcoreProfile and Engine:IsHardcoreProfile() then return true end
    if C_GameRules and C_GameRules.IsHardcoreActive then
        local ok, on = pcall(C_GameRules.IsHardcoreActive)
        if ok and P(on) == true then return true end
    end
    return false
end

function SW:Here()
    local cont, wx, wy = Engine:GetPlayerWorldPos()
    local R = Engine.ReferenceWorld
    local mid, x, y
    if R and R.PlayerPoint then mid, x, y = R:PlayerPoint() end
    if not (cont and wx and wy) then return nil end
    return { cont = cont, wx = wx, wy = wy, map = mid, x = x, y = y, at = GetTime and GetTime() or 0 }
end

local function HealthShare()
    local hp, max = P(UnitHealth and UnitHealth("player")), P(UnitHealthMax and UnitHealthMax("player"))
    if not hp or not max or max <= 0 then return nil end
    return hp / max
end

local function InCombat() return P(UnitAffectingCombat and UnitAffectingCombat("player")) and true or false end
local function Dead() return P(UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) and true or false end

-- Called every few seconds: remember where you've been while it was safe.
function SW:Track()
    if InCombat() or Dead() then return end
    local share = HealthShare()
    if share and share < self.GOOD then return end
    local here = self:Here()
    if here then SW.AddPoint(self.trail, here) end
end

-- The nearest inn or flight master of your faction on this map.
function SW:Town(here)
    local R = Engine.ReferenceWorld
    if not (here and here.map and R and R.Nearest) then return nil end
    local side = UnitFactionGroup and UnitFactionGroup("player") or nil
    local best, bestYards
    for _, kind in ipairs({ "inn", "flight" }) do
        local s = R:Nearest(here.map, here.x, here.y, kind, side)
        if s then
            local yards = Engine:GetDistanceToStep({ zoneMapId = here.map, x = s[5], y = s[6] })
            if yards and (not bestYards or yards < bestYards) then
                best, bestYards = { name = s[2], kind = kind, map = here.map, x = s[5] / 100, y = s[6] / 100 }, yards
            end
        end
    end
    if best then best.yards = bestYards end
    return best
end

-- Ways out, best first: { { kind, text, map, x, y, yards } }.
function SW:Options()
    local here = self:Here()
    if not here then return {} end
    local out = {}
    local back, yards = SW.WayBack(self.trail, here)
    if back then
        local dir = (back.map and back.map == here.map and here.x) and SW.Compass(back.x - here.x, back.y - here.y)
        out[#out + 1] = { kind = "back", map = back.map, x = back.x, y = back.y, yards = yards,
            text = dir and (L["back the way you came, about %d yards %s"]):format(Round(yards), dir)
                or (L["back the way you came, about %d yards"]):format(Round(yards)) }
    end
    local town = self:Town(here)
    if town then
        local dir = here.x and SW.Compass(town.x - here.x, town.y - here.y)
        local what = town.kind == "inn" and L["the inn (%s)"] or L["the flight master (%s)"]
        local place = what:format(town.name or "?")
        out[#out + 1] = { kind = "town", map = town.map, x = town.x, y = town.y, yards = town.yards,
            text = dir and (L["%s, about %d yards %s"]):format(place, Round(town.yards), dir)
                or (L["%s, about %d yards"]):format(place, Round(town.yards)) }
    end
    return out
end

function SW:Line(options)
    options = options or self:Options()
    if #options == 0 then return nil end
    local parts = {}
    for _, o in ipairs(options) do parts[#parts + 1] = o.text end
    return (L["Safe way out: %s."]):format(table.concat(parts, L[", or "]))
end

-- Health changed: in a fight that's going badly, say it once.
function SW:OnHealth()
    -- Outside combat only a pending alert can need a death reset.
    if not self.alerted and not InCombat() then return end
    if not Engine:GetSetting("safeWayOut") or not self:IsHardcore() then return end
    if Dead() then self.alerted = false return end
    local share = HealthShare()
    if not share or self.alerted or share > self.ALERT then return end
    local line = self:Line()
    if not line then return end
    self.alerted = true
    SayCritical(AetherGuide:ThemeText("|cffff7777") .. line .. "|r")
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
end

-- Load the reference data out of combat, so it's there when a fight starts.
function SW:Preload()
    if not Engine:GetSetting("safeWayOut") or InCombat() then return end
    local R = Engine.ReferenceWorld
    if R and R.Data and self:IsHardcore() then pcall(R.Data, R, "services") end
end

Engine:RegisterNoteLine("safeWayOut", function()
    if not (SW.alerted and InCombat()) then return nil end
    return SW:Line()
end, 6)

Engine:RegisterNavigationTask("safeWayTrail", SW.EVERY, function()
    return Engine:GetSetting("safeWayOut") and true or false
end, function() SW:Track() end)

local events = AetherGuide:EventFrame("HardcoreSafeWay")
-- The hub filters units, records the owner and isolates listener errors.
Engine:OnPlayerHealth("HardcoreSafeWay", function(_, unit)
    if not Engine.saveBlocked and Engine.Plain(unit) == "player" then SW:OnHealth() end
end, function(share) return SW.alerted or share <= SW.ALERT end)
AetherGuide.SafeRegister(events, "PLAYER_REGEN_ENABLED")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
events:SetScript("OnEvent", Engine:Guard("safeWayOut", function(_, event, unit)
    if event == "PLAYER_REGEN_ENABLED" then
        SW.alerted = false
    else
        if event == "ZONE_CHANGED_NEW_AREA" then SW.trail = {} end
        SW:Preload()
    end
end))

Engine:RegisterSlash("safe", function()
    local options = SW:Options()
    local line = SW:Line(options)
    if not line then
        return Say(L["no safe way out known here yet. Walk a little and AetherGuide remembers the way you came."])
    end
    Say(line)
    local best = options[1]
    if best and best.map and best.x then
        Engine:SetWaypoint({ action = "TRAVEL", zoneMapId = best.map, x = best.x * 100, y = best.y * 100, note = L["Safe way out"] }, true)
    end
end, "where to run if a fight goes badly: back the way you came, or the zone's town")
