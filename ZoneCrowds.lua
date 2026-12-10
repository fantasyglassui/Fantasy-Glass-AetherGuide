-- AetherGuide/ZoneCrowds.lua
-- (roadmap, 4.1: PvP realm and quiet-zone routes)
-- Busy zones, learned from what you see: while you're out in the world, the
-- other players whose nameplates show up are counted for the zone you're in,
-- in windows of a few minutes, by the realm's hour of the day (saved for the
-- whole account). When the zone of your next step has been busy at this hour
-- before, a line under the step says so: how many enemy players (or players of
-- either side) you saw there on average.
--
-- Nobody publishes when zones are busy or where the other faction camps, so
-- this only knows what your own characters have seen, and only through the
-- nameplates the game shows (enemy and friendly player plates; about 40 yards).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local ZC = {}
Engine.ZoneCrowds = ZC

ZC.WINDOW = 300          -- seconds counted as one look at a zone
ZC.MIN_WINDOW = 120      -- a shorter stay (passing through) isn't counted
ZC.MIN_SAMPLES = 2       -- looks at a zone and hour before saying anything
ZC.BUSY_ENEMIES = 3      -- enemy players seen on average: busy for a PvP realm
ZC.BUSY_PLAYERS = 10     -- players of either side seen on average: crowded
ZC.KEEP = 60             -- samples kept per zone and hour (older ones are averaged away)

Engine:RegisterSetting({
    key = "zoneCrowds", section = "travel",
    label = "Learn when zones are busy",
    tooltip = "Count the other players you see on nameplates in each zone, by hour, and say under the step when that zone has been busy at this hour before.",
    default = true,
    onChange = function() ZC:Refresh() end,
})

local function Store()
    if not AetherGuideDB then return nil end
    AetherGuideDB.zoneCrowdLog = AetherGuideDB.zoneCrowdLog or {}
    return AetherGuideDB.zoneCrowdLog
end
ZC.Store = Store

-- The realm's hour (0-23).
function ZC.Hour()
    if GetGameTime then
        local ok, h = pcall(GetGameTime)
        h = ok and tonumber(Engine.Plain(h))
        if h then return math.floor(h) % 24 end
    end
    local t = date and date("*t")
    return t and t.hour or 0
end

-- Add one look at a zone. Pure (works on the table given), for tests.
function ZC.Record(db, mapId, hour, players, enemies)
    if type(db) ~= "table" or not tonumber(mapId) then return end
    local zone = db[mapId] or {}
    db[mapId] = zone
    local slot = zone[hour] or { n = 0, players = 0, enemies = 0 }
    zone[hour] = slot
    if slot.n >= ZC.KEEP then
        -- Keep it a running average: the oldest looks fade out.
        local keep = (ZC.KEEP - 1) / slot.n
        slot.players, slot.enemies, slot.n = slot.players * keep, slot.enemies * keep, ZC.KEEP - 1
    end
    slot.n = slot.n + 1
    slot.players = slot.players + (tonumber(players) or 0)
    slot.enemies = slot.enemies + (tonumber(enemies) or 0)
end

-- { n, players, enemies } averages for a zone at an hour, or nil.
function ZC.Average(db, mapId, hour)
    local slot = type(db) == "table" and db[mapId] and db[mapId][hour]
    if not slot or (slot.n or 0) < 1 then return nil end
    return { n = slot.n, players = slot.players / slot.n, enemies = slot.enemies / slot.n }
end

-- The line under a step, or nil. Pure apart from the setting.
function ZC.Describe(avg)
    if not avg or avg.n < ZC.MIN_SAMPLES then return nil end
    local enemies, players = math.floor(avg.enemies + 0.5), math.floor(avg.players + 0.5)
    if enemies >= ZC.BUSY_ENEMIES then
        return (L["Busy at this hour: on past visits you saw about %d enemy players here every few minutes."]):format(enemies)
    end
    if players >= ZC.BUSY_PLAYERS then
        return (L["Busy at this hour: on past visits you saw about %d other players here every few minutes."]):format(players)
    end
    return nil
end

function ZC:NoteLine(step)
    if not Engine:GetSetting("zoneCrowds") or type(step) ~= "table" then return nil end
    local map = tonumber(step.zoneMapId)
    local text = map and ZC.Describe(ZC.Average(Store(), map, ZC.Hour()))
    return text and (AetherGuide:ThemeText(L["|cffffcc66Crowds:|r "]) .. text) or nil
end

Engine:RegisterNoteLine("zoneCrowds", function(step) return ZC:NoteLine(step) end, 16)

---------------------------------------------------------------------------
-- Counting: distinct players on nameplates during a window in one zone.
---------------------------------------------------------------------------
local seen, enemies = {}, {}
local window = { map = nil, start = nil }
ZC.window = window

local function Now() return (GetTime and GetTime()) or 0 end

local function OutInTheWorld()
    if IsInInstance then
        local inside = IsInInstance()
        if inside then return false end
    end
    return true
end

local function CurrentMap()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    return tonumber(Engine.Plain(C_Map.GetBestMapForUnit("player")))
end

-- A nameplate came up: count it if it's another player.
function ZC:Saw(unit)
    -- UnitIsPlayer can answer with a secret value, which can't be tested
    -- directly: only a plain true counts.
    if not (UnitIsPlayer and Engine.Plain(UnitIsPlayer(unit)) == true) then return end
    local guid = Engine.Plain(UnitGUID and UnitGUID(unit))
    if not guid or guid == Engine.Plain(UnitGUID and UnitGUID("player")) then return end
    seen[guid] = true
    local enemy = UnitIsEnemy and UnitIsEnemy("player", unit)
    if Engine.Plain(enemy) then enemies[guid] = true end
end

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- Close the window: record it if it was long enough, then start a new one here.
function ZC:Flush(now)
    now = now or Now()
    if window.map and window.start and now - window.start >= ZC.MIN_WINDOW then
        ZC.Record(Store(), window.map, ZC.Hour(), Count(seen), Count(enemies))
    end
    for k in pairs(seen) do seen[k] = nil end
    for k in pairs(enemies) do enemies[k] = nil end
    window.map = OutInTheWorld() and CurrentMap() or nil
    window.start = now
end

function ZC:Tick(now)
    now = now or Now()
    if not window.start then window.start = now end
    local map = OutInTheWorld() and CurrentMap() or nil
    if map ~= window.map or now - window.start >= ZC.WINDOW then self:Flush(now) end
end

local events = CreateFrame("Frame")
ZC.frame = events
local elapsed = 0
local function OnUpdate(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < 10 then return end
    elapsed = 0
    ZC:Tick()
end

function ZC:Refresh()
    local on = Engine:GetSetting("zoneCrowds")
    if on then
        AetherGuide.SafeRegister(events, "NAME_PLATE_UNIT_ADDED")
        AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
        if events.SetScript then events:SetScript("OnUpdate", OnUpdate) end
    else
        if events.UnregisterEvent then
            events:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
            events:UnregisterEvent("ZONE_CHANGED_NEW_AREA")
        end
        if events.SetScript then events:SetScript("OnUpdate", nil) end
        for k in pairs(seen) do seen[k] = nil end
        for k in pairs(enemies) do enemies[k] = nil end
        window.map, window.start = nil, nil
    end
end

events:SetScript("OnEvent", Engine:Guard("ZoneCrowds", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" then
        if window.map then ZC:Saw(unit) end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        ZC:Flush()
    end
end))

if Engine.RegisterCallback then
    Engine:RegisterCallback("ENGINE_READY", function() ZC:Refresh() end)
end
