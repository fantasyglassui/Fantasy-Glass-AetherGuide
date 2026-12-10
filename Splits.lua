-- AetherGuide/Splits.lua
-- Split timer (roadmap #66): time played at each level and in each zone,
-- for players racing their own best time. /ag splits shows them; with
-- "Split times on level up" on, each level up says how long that level took
-- and how it compares with your best.
--
-- Times are counted here while you play (not from /played, which prints to
-- chat), per character in AetherGuideCharDB.splits. Your best time for each
-- level, across all your characters, is kept in AetherGuideDB.splitBests.
-- A level you were already part-way through when splits started counting is
-- marked partial and never counts as a best.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Splits = {}
Engine.Splits = Splits

Splits.clock = function() return GetTime and GetTime() or os.clock() end

Engine:RegisterSetting({
    key = "splitAnnounce", section = "display",
    label = "Split times on level up",
    tooltip = "When you level, say how long that level took and how it compares with your best. /ag splits shows every level and zone.",
    default = false,
})

local function Data()
    if not AetherGuideCharDB then return nil end
    local d = AetherGuideCharDB.splits
    if type(d) ~= "table" then
        d = { levels = {}, zones = {}, partial = {} }
        AetherGuideCharDB.splits = d
    end
    d.levels, d.zones, d.partial = d.levels or {}, d.zones or {}, d.partial or {}
    return d
end
Splits.Data = Data

local function Bests()
    if not AetherGuideDB then return {} end
    AetherGuideDB.splitBests = AetherGuideDB.splitBests or {}
    return AetherGuideDB.splitBests
end
Splits.Bests = Bests

local function Level() return (UnitLevel and UnitLevel("player")) or 1 end
local function Zone() return (GetRealZoneText and GetRealZoneText()) or nil end

-- What's being timed right now.
local current -- { level, zone, levelFrom, zoneFrom }

-- Add the time since the last tick to the current level and zone.
function Splits:Tick()
    local d = Data()
    if not (d and current) then return end
    local now = self.clock()
    local lv, z = current.level, current.zone
    d.levels[lv] = (d.levels[lv] or 0) + math.max(0, now - current.levelFrom)
    if z then d.zones[z] = (d.zones[z] or 0) + math.max(0, now - current.zoneFrom) end
    current.levelFrom, current.zoneFrom = now, now
end

function Splits:Start()
    local d = Data()
    if not d then return end
    local lv = Level()
    -- Starting part-way through a level we have no time for: it can't be a best.
    if d.levels[lv] == nil and (UnitXP and (UnitXP("player") or 0) > 0) then d.partial[lv] = true end
    local now = self.clock()
    current = { level = lv, zone = Zone(), levelFrom = now, zoneFrom = now }
end

-- A level finished: returns its seconds and the best before it.
function Splits:LevelDone(newLevel)
    self:Tick()
    local d = Data()
    if not (d and current) then return end
    local done = current.level
    local seconds = d.levels[done] or 0
    local bests = Bests()
    local prev = bests[done] and bests[done].seconds
    if not d.partial[done] and seconds > 0 and (not prev or seconds < prev) then
        bests[done] = { seconds = math.floor(seconds), who = Engine.CharacterKey and Engine:CharacterKey() or nil }
    end
    current.level = newLevel or (done + 1)
    return seconds, prev, d.partial[done]
end

function Splits:ZoneChanged()
    self:Tick()
    if current then current.zone = Zone() end
end

local function T(seconds)
    return Engine.Pace and Engine.Pace.FormatTime(seconds) or (math.floor(seconds) .. "s")
end

function Splits:LevelLine(level, seconds, best, partial)
    local line = (L["level %d took %s"]):format(level, T(seconds))
    if partial then
        line = line .. L[" (started part-way, so it doesn't count as a best)"]
    elseif best then
        local diff = seconds - best
        if diff < 0 then
            line = line .. (L[", a new best by %s!"]):format(T(-diff))
        else
            line = line .. (L[", %s slower than your best (%s)"]):format(T(diff), T(best))
        end
    else
        line = line .. L[", your first time for this level"]
    end
    return line .. "."
end

local function Say(msg)
    print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg)
end

-- The /ag splits table, as lines.
function Splits:Report()
    self:Tick()
    local d = Data() or { levels = {}, zones = {}, partial = {} }
    local bests = Bests()
    local lines = {}
    local levels = {}
    for lv in pairs(d.levels) do levels[#levels + 1] = lv end
    table.sort(levels)
    local total = 0
    for _, lv in ipairs(levels) do
        local s = d.levels[lv]
        total = total + s
        local b = bests[lv] and bests[lv].seconds
        local mark = (current and lv == current.level) and L[" (now)"] or (d.partial[lv] and L[" (partial)"] or "")
        lines[#lines + 1] = ("  %2d  %s%s%s"):format(lv, T(s), b and ((L["  best %s"]):format(T(b))) or "", mark)
    end
    if #lines == 0 then lines[1] = L["  No splits yet: they start counting now."] end
    table.insert(lines, 1, (L["Splits, %s in all:"]):format(T(total)))
    local zones = {}
    for z, s in pairs(d.zones) do zones[#zones + 1] = { z = z, s = s } end
    table.sort(zones, function(a, b) return a.s > b.s end)
    if #zones > 0 then
        lines[#lines + 1] = L["Most time in:"]
        for i = 1, math.min(5, #zones) do lines[#lines + 1] = ("  %s  %s"):format(T(zones[i].s), zones[i].z) end
    end
    return lines
end

local events = CreateFrame("Frame")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
events:SetScript("OnEvent", Engine:Guard("splits", function(_, event, arg1)
    if event == "PLAYER_LEVEL_UP" then
        local done = current and current.level
        local seconds, best, partial = Splits:LevelDone(tonumber(arg1))
        if done and seconds and Engine:GetSetting("splitAnnounce") then Say(Splits:LevelLine(done, seconds, best, partial)) end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        Splits:ZoneChanged()
    elseif event == "PLAYER_LOGOUT" then
        Splits:Tick()
    end
end))
-- Saved every minute too, so a lost connection keeps the time.
local elapsed = 0
events:SetScript("OnUpdate", function(_, e)
    elapsed = elapsed + (e or 0)
    if elapsed >= 60 then elapsed = 0; pcall(Splits.Tick, Splits) end
end)

Engine:RegisterCallback("ENGINE_READY", function() Splits:Start() end)

Engine:RegisterSlash("splits", function(rest)
    rest = (rest or ""):lower()
    if rest == "reset" then
        if AetherGuideCharDB then AetherGuideCharDB.splits = nil end
        Splits:Start()
        Say(L["splits cleared for this character. Your best times stay."])
        return
    elseif rest == "on" or rest == "off" then
        Engine:SetSetting("splitAnnounce", rest == "on")
        Say(rest == "on" and L["each level up will show its split time."] or L["level ups won't show split times."])
        return
    end
    for _, line in ipairs(Splits:Report()) do print(line) end
end, "time at each level and in each zone, with your bests; /ag splits on||off||reset")
