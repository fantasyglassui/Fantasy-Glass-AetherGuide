-- AetherGuide/BoatTimes.lua
-- Boat and zeppelin times, learned as you travel (4.0). No timetable is
-- built in. When you ride a boat or zeppelin, the moment you left the dock
-- is saved as a departure (for all characters, per realm); you can also note
-- one you watch leave with /ag boat left. Once two departures from a dock are
-- known, the time between sailings is worked out and AetherGuide says when
-- the next one leaves: near the dock, and when the route sends you to it.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local BT = {}
Engine.BoatTimes = BT

BT.AT_DOCK = 60        -- yards: you're at the dock
BT.TRIP_MAX = 20 * 60  -- seconds: a ride takes less than this
BT.KEEP = 12           -- departures kept per dock
BT.MIN_GAP, BT.MAX_GAP = 60, 30 * 60 -- seconds between sailings we'll believe
BT.FIT_WITHIN = 4 * 3600 -- departures further apart than this aren't compared
BT.SLACK = 25          -- seconds: how far off a departure may be noted

Engine:RegisterSetting({
    key = "boatTimes", section = "travel", default = true,
    label = "Boat and zeppelin times",
    tooltip = "Say when the next boat or zeppelin leaves. Learned from the ones you ride (or note with /ag boat left), never from a built-in timetable.",
})

local function Realm() return (GetRealmName and Engine.Plain(GetRealmName())) or "realm" end

-- Docks: { key, ship, other (key of the far end), name, toName, kind, world }.
local docks
function BT:Docks()
    if docks then return docks end
    local list = {}
    for i, s in ipairs((Engine.Travel and Engine.Travel.SHIPS) or {}) do
        local a, b = G.World(s.a.map, s.a.x, s.a.y), G.World(s.b.map, s.b.x, s.b.y)
        if a and b then
            list[#list + 1] = { key = i .. "a", other = i .. "b", name = s.a.name, toName = s.b.name, kind = s.kind, world = a }
            list[#list + 1] = { key = i .. "b", other = i .. "a", name = s.b.name, toName = s.a.name, kind = s.kind, world = b }
        end
    end
    if #list > 0 then docks = list end
    return list
end

function BT:Dock(key) for _, d in ipairs(self:Docks()) do if d.key == key then return d end end end

-- The docks you're at (a zeppelin tower can have more than one).
function BT:AtDocks(me)
    me = me or G.Me()
    local out = {}
    for _, d in ipairs(self:Docks()) do
        local y = G.Yards(me, d.world)
        if y and y <= self.AT_DOCK then out[#out + 1] = d end
    end
    return out
end
function BT:AtDock(me) return self:AtDocks(me)[1] end

local function Departures(key)
    local t = G:Learned("boats")
    local realm = Realm()
    t[realm] = t[realm] or {}
    t[realm][key] = t[realm][key] or {}
    return t[realm][key]
end

function BT:Record(key, when)
    local list = Departures(key)
    for _, t in ipairs(list) do if math.abs(t - when) < 30 then return false end end
    list[#list + 1] = when
    table.sort(list)
    while #list > self.KEEP do table.remove(list, 1) end
    return true
end

-- The time between sailings from a list of departures (seconds), or nil. Pure.
-- Every gap must be a whole number of sailings; the longest period that fits wins.
function BT.Period(times)
    if #times < 2 then return nil end
    local gaps = {}
    for i = 2, #times do
        local g = times[i] - times[i - 1]
        if g > 0 and g <= BT.FIT_WITHIN then gaps[#gaps + 1] = g end
    end
    local best
    for _, g in ipairs(gaps) do
        for k = 1, 30 do
            local p = g / k
            if p < BT.MIN_GAP then break end
            if p <= BT.MAX_GAP then
                local fits = true
                for _, other in ipairs(gaps) do
                    local n = math.floor(other / p + 0.5)
                    if n < 1 or math.abs(other - n * p) > BT.SLACK then fits = false; break end
                end
                if fits and (not best or p > best) then best = p end
            end
        end
    end
    return best
end

-- Seconds until the next sailing from a dock, the period, and how many departures it's from.
function BT:Next(key, now)
    local list = Departures(key)
    local p = BT.Period(list)
    if not p then return nil end
    now = now or G.ServerTime()
    local last = list[#list]
    local n = math.ceil((now - last) / p)
    if n < 0 then n = 0 end
    return last + n * p - now, p, #list
end

function BT:Line(dock, now)
    local wait, _, n = self:Next(dock.key, now)
    if not wait then return nil end
    local fmt = dock.kind == "zeppelin" and L["Next zeppelin to %s in about %s (learned from %d departures)."] or L["Next boat to %s in about %s (learned from %d departures)."]
    return fmt:format(dock.toName, G.Duration(wait), n)
end

-- Twice a second: remember when you were last at each dock; reaching the
-- other end of the same ship soon after means you rode it.
local lastAt = {} -- dock key -> server time last seen there
BT.lastAt = lastAt
function BT:Tick(now, me)
    now = now or G.ServerTime()
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then return end
    for _, d in ipairs(self:AtDocks(me)) do
        local from = lastAt[d.other]
        if from and now - from <= self.TRIP_MAX and now - from > 30 then
            self:Record(d.other, from)
            lastAt[d.other] = nil
        end
        lastAt[d.key] = now
    end
end

Engine:RegisterNavigationTask("boatTimes", 0.5, function() return Engine:GetSetting("boatTimes") ~= false end, function() BT:Tick() end)

Engine:RegisterNoteLine("boatTimes", function(step)
    if not Engine:GetSetting("boatTimes") then return nil end
    local dock = BT:AtDock()
    if not dock and step and Engine.GetTravelHint then
        local ok, hint = pcall(Engine.GetTravelHint, Engine, step)
        if ok and hint and hint.kind == "ship" and hint.target then
            for _, d in ipairs(BT:Docks()) do
                local y = G.Yards(hint.target, d.world)
                if y and y <= BT.AT_DOCK then dock = d; break end
            end
        end
    end
    return dock and BT:Line(dock)
end, 17)

Engine:RegisterSlash("boat", function(rest)
    local dock = BT:AtDock()
    if (rest or ""):lower():match("left") then
        if not dock then return G.Say(L["stand at a boat or zeppelin dock first."]) end
        BT:Record(dock.key, G.ServerTime())
        return G.Say(L["noted: one just left %s for %s."]:format(dock.name, dock.toName))
    end
    if dock then
        return G.Say(BT:Line(dock) or L["no times for this dock yet. Ride it, or type /ag boat left when you see one leave."])
    end
    G.Say(L["at a dock, /ag boat says when the next one leaves; /ag boat left notes one leaving now."])
end, L["when the next boat or zeppelin leaves (/ag boat left notes one leaving)"])
