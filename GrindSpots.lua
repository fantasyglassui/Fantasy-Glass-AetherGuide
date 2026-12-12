-- AetherGuide/GrindSpots.lua
-- Grinding spots (roadmap #117): when the quests run out, where to kill
-- monsters for your level and class.
--
-- Spots come from guide packs (AetherGuide:RegisterRouteData, RouteData.lua):
-- the campaign works them out from where monsters live in its data. Each spot
-- has a map, a position, the monsters' levels and how many spawn there.
-- Ranking is by level first (a level under yours for most classes; pet
-- classes can take monsters up to two over), then how busy the spot is, then
-- how far away it is. While you grind near a spot the experience you get
-- there is saved for your class (across your characters); once a spot has
-- enough of it, your class's real XP an hour ranks it too.
--
-- On a level-up stop the best spot is named under the step. /ag grind lists
-- the best three; /ag grind go points the arrow at the best.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GS = {}
Engine.GrindSpots = GS

GS.NEAR = 200          -- yards: you're grinding at a spot when this close
GS.MAX_GAP = 180       -- seconds between kills that still count as grinding
GS.MIN_LEARNED = 300   -- seconds of grinding before a spot's own rate counts
GS.MAX_N = 30          -- more spawns than this doesn't make a spot better

Engine:RegisterSetting({
    key = "grindSpots", section = "quests", default = true,
    label = "Grinding spots",
    tooltip = "On a level-up stop, names the best place to kill monsters for your level and class. /ag grind lists more.",
})

-- How far over and under your level a spot may be, and the level to aim for
-- (relative to yours), by class. Pet classes can take monsters a little higher.
local PET = { HUNTER = true, WARLOCK = true }
function GS.Window(classFile)
    if PET[classFile] then return 2, 3, 0 end
    return 1, 3, -1
end

function GS.Key(s) return ("%d:%d:%d"):format(s.m, math.floor(s.x), math.floor(s.y)) end

-- XP an hour your class has made at a spot, or nil if not enough yet.
function GS.LearnedRate(rates, s)
    local r = rates and rates[GS.Key(s)]
    if type(r) ~= "table" or (tonumber(r.sec) or 0) < GS.MIN_LEARNED then return nil end
    return (tonumber(r.xp) or 0) * 3600 / r.sec
end

-- Spots that suit this level and class, best first. here = { cont, x, y }
-- (yards) or nil; toWorld(spot) gives a spot's world position or nil;
-- rates are the class's learned rates by spot key.
function GS.Rank(spots, level, classFile, here, toWorld, rates)
    local up, down, aim = GS.Window(classFile)
    local out = {}
    for _, s in ipairs(spots or {}) do
        if s.hi >= level - down and s.lo <= level + up then
            local mid = (s.lo + s.hi) / 2
            local score = 10 * math.min(tonumber(s.n) or 1, GS.MAX_N) / GS.MAX_N - 6 * math.abs(mid - (level + aim))
            local yards
            local w = here and toWorld and toWorld(s)
            if w and here and w.cont == here.cont then
                yards = math.sqrt((w.x - here.x) ^ 2 + (w.y - here.y) ^ 2)
                score = score - yards / 250
            else
                score = score - 20
            end
            local rate = GS.LearnedRate(rates, s)
            if rate then score = score + rate / 1000 end
            out[#out + 1] = { spot = s, score = score, yards = yards, rate = rate }
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

---------------------------------------------------------------------------
-- In game
---------------------------------------------------------------------------
local function ClassFile() return UnitClass and select(2, UnitClass("player")) or "WARRIOR" end
local function PlayerLevel() return math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0) end

local function ToWorld(s)
    return Engine.RouteAhead and Engine.RouteAhead.ToWorld(s.m, s.x / 100, s.y / 100) or nil
end
GS.ToWorld = ToWorld

local function Here()
    local c, x, y = Engine:GetPlayerWorldPos()
    return x and { cont = c, x = x, y = y } or nil
end

function GS:Rates(classFile)
    if not AetherGuideDB then return {} end
    AetherGuideDB.grindRates = AetherGuideDB.grindRates or {}
    local c = classFile or ClassFile()
    AetherGuideDB.grindRates[c] = AetherGuideDB.grindRates[c] or {}
    return AetherGuideDB.grindRates[c]
end

function GS:Best(n, level)
    local spots = Engine.RouteData and Engine.RouteData.grindSpots or {}
    if #spots == 0 then return {} end
    local list = GS.Rank(spots, level or PlayerLevel(), ClassFile(), Here(), ToWorld, self:Rates())
    local out = {}
    for i = 1, math.min(n or 3, #list) do out[i] = list[i] end
    return out
end

local function ZoneName(m)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return info and info.name or ("map " .. tostring(m))
end

function GS.Describe(r)
    local s = r.spot
    local text = (L["%s in %s (%.0f, %.0f), levels %d-%d"]):format(s.mobs or L["monsters"], ZoneName(s.m), s.x, s.y, s.lo, s.hi)
    if r.rate then text = text .. (L[", about %s XP an hour for your class here"]):format(
        Engine.Pace and Engine.Pace.FormatXP(math.floor(r.rate)) or tostring(math.floor(r.rate))) end
    return text
end

-- The line under a level-up stop.
function GS:Line(step)
    if not Engine:GetSetting("grindSpots") or not step or step.action ~= "GRIND" then return nil end
    local best = self:Best(1)[1]
    if not best then return nil end
    return AetherGuide:ThemeText("|cffb6e3a1") .. L["Grinding spot: "] .. GS.Describe(best) .. ". /ag grind go|r"
end
Engine:RegisterNoteLine("grindSpots", function(step) return GS:Line(step) end, 45)

---------------------------------------------------------------------------
-- Learning your class's rate at a spot
---------------------------------------------------------------------------
local last -- { key, t, xp, level }
local function Now() return (GetTime and GetTime()) or os.clock() end

function GS:NearSpot(here)
    here = here or Here()
    if not here then return nil end
    for _, s in ipairs(Engine.RouteData and Engine.RouteData.grindSpots or {}) do
        local w = ToWorld(s)
        if w and w.cont == here.cont and math.sqrt((w.x - here.x) ^ 2 + (w.y - here.y) ^ 2) <= self.NEAR then return s end
    end
    return nil
end

-- Called on each XP change: experience gained near a spot, with the time
-- since the last gain there (only while it's steady grinding), is saved.
function GS:OnXP(xp, level, t, spot)
    if not spot then last = nil; return end
    local key = GS.Key(spot)
    if last and last.key == key and last.level == level and xp > last.xp and t - last.t <= self.MAX_GAP then
        local r = self:Rates()
        r[key] = r[key] or { xp = 0, sec = 0 }
        r[key].xp = r[key].xp + (xp - last.xp)
        r[key].sec = r[key].sec + (t - last.t)
    end
    last = { key = key, t = t, xp = xp, level = level }
end

local events = AetherGuide:EventFrame("GrindSpots")
AetherGuide.SafeRegister(events, "PLAYER_XP_UPDATE")
events:SetScript("OnEvent", Engine:Guard("grind spots", function()
    if #(Engine.RouteData and Engine.RouteData.grindSpots or {}) == 0 then return end
    local xp = UnitXP and AetherGuide.Plain(UnitXP("player")) or 0
    GS:OnXP(xp, PlayerLevel(), Now(), GS:NearSpot())
end))

---------------------------------------------------------------------------
-- /ag grind
---------------------------------------------------------------------------
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSlash("grind", function(rest)
    rest = (rest or ""):lower()
    local best = GS:Best(3)
    if #best == 0 then
        return Say(L["no grinding spots for your level yet. Spots come with the campaign."])
    end
    if rest == "go" then
        local s = best[1].spot
        Engine:SetWaypoint({ action = "TRAVEL", zoneMapId = s.m, x = s.x, y = s.y, note = GS.Describe(best[1]) }, true)
        return Say(L["the arrow points at "] .. GS.Describe(best[1]) .. ".")
    end
    Say(L["best grinding spots for your level:"])
    for i, r in ipairs(best) do AetherGuide.Out(("  %d. %s"):format(i, GS.Describe(r))) end
    AetherGuide.Out("  " .. L["/ag grind go points the arrow at the first."])
end, L["best places to kill monsters for your level and class (go: point the arrow)"])
