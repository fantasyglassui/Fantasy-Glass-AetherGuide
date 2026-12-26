-- AetherGuide/Rares.lua
-- Rares worth a detour (roadmap #69). Rare monsters near you or near your
-- next step, at a level you can take on, from the reference NPC data (the
-- same data as /ag npc). Each new zone says which rares are close; /ag rares
-- lists them and /ag rares <n> points the arrow at one.
-- Rare encounter encyclopedia (6.0): the rares of each zone, where they
-- spawn, their level, what they drop (the Treasure pack's drop lists and
-- what you've looted from them), when they may be back (the timers
-- RareWatch.lua learns from sightings) and whether you've killed one.
--   /ag rares zone [zone]     the rares of your zone, or another
--   /ag rares about <name|n>  one rare in full
--   /ag rares go <name|n>     the arrow goes round its spawn spots
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Rares = {}
Engine.Rares = Rares

Engine:RegisterSetting({
    key = "rareAlerts", section = "quests",
    label = "Rares near your route",
    tooltip = "When you enter a zone, name rare monsters near you or your next step at a level you can take on. /ag rares lists them.",
    default = true,
})

Rares.RANGE = 600       -- yards from you or the step
Rares.BELOW, Rares.ABOVE = 4, 2 -- levels under and over yours that count

local function Data()
    local R = Engine.ReferenceWorld
    return R and R.Data and R:Data("npcs") or nil, R
end

-- 10.1.2: true when the monster data is loaded. If not, it's compiled a chunk
-- a frame in the background (all at once took long enough to stall the
-- tracker), then done() runs.
function Rares:DataReady(done)
    local R = Engine.ReferenceWorld
    if not (R and R.DataReady) then return true end
    return R:DataReady("npcs", done)
end

-- Rares on map `mid` within reach of any of `points` (world positions: { cont, x, y }).
function Rares:Near(mid, points, level)
    local npcs = Data()
    local out = {}
    if not (npcs and mid) then return out end
    level = level or ((UnitLevel and UnitLevel("player")) or 1)
    for id, n in pairs(npcs) do
        if n.rare and not n.elite and (n.maxLevel or 0) >= level - self.BELOW and (n.minLevel or 99) <= level + self.ABOVE then
            local best
            for m, x, y in (n.spawns or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
                if tonumber(m) == mid then
                    x, y = tonumber(x), tonumber(y)
                    local c, wx, wy = Engine:GetStepWorldPos({ zoneMapId = mid, x = x, y = y })
                    for _, p in ipairs(wx and points or {}) do
                        local yards = p.cont == c and math.sqrt((wx - p.x) ^ 2 + (wy - p.y) ^ 2) or nil
                        if yards and yards <= self.RANGE and (not best or yards < best.yards) then
                            best = { id = id, name = n.name, minLevel = n.minLevel, maxLevel = n.maxLevel, mapId = mid, x = x, y = y, yards = yards }
                        end
                    end
                end
            end
            if best then out[#out + 1] = best end
        end
    end
    table.sort(out, function(a, b) return a.yards < b.yards end)
    return out
end

-- Rares near you now and near the active step.
function Rares:Current(wait)
    if wait and not self:DataReady(wait ~= true and wait or nil) then return {} end
    local _, R = Data()
    local mid = R and R.PlayerPoint and R:PlayerPoint()
    if not mid then return {} end
    local points = {}
    local c, x, y = Engine:GetPlayerWorldPos()
    if x then points[#points + 1] = { cont = c, x = x, y = y } end
    local step = Engine:GetActiveStep()
    if step then
        c, x, y = Engine:GetStepWorldPos(step)
        if x then points[#points + 1] = { cont = c, x = x, y = y } end
    end
    return self:Near(mid, points)
end

local function LevelText(r)
    if r.minLevel == r.maxLevel then return tostring(r.minLevel) end
    return ("%d-%d"):format(r.minLevel, r.maxLevel)
end

function Rares:Line(r, i)
    return (L["%d. %s (level %s), about %d yards"]):format(i, r.name, LevelText(r), math.floor(r.yards / 10 + 0.5) * 10)
end

local function Say(msg) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg) end

local last = {}
function Rares:Announce()
    if not Engine:GetSetting("rareAlerts") then return end
    local list = self:Current(function() Rares:Announce() end)
    if #list == 0 then return end
    local names = {}
    for i = 1, math.min(3, #list) do names[#names + 1] = list[i].name end
    local key = table.concat(names, "|")
    if last.key == key then return end
    last.key, last.list = key, list
    Say((L["rares nearby: %s. /ag rares to see them, /ag rares 1 to point the way."]):format(table.concat(names, ", ")))
end

local events = AetherGuide:EventFrame("Rares")
AetherGuide.SafeRegister(events, "ZONE_CHANGED_NEW_AREA")
events:SetScript("OnEvent", Engine:Guard("rares", function()
    local run = function() Rares:Announce() end
    if C_Timer and C_Timer.After then C_Timer.After(3, run) else run() end
end))

---------------------------------------------------------------------------
-- The encyclopedia (6.0)
---------------------------------------------------------------------------
-- { byZone = { [map] = { npc, ... } }, all = { [npc] = true } } from the
-- reference NPC data and the Treasure pack's rare list; built once.
function Rares:Index()
    local npcs = Data()
    local spawns = Engine.PackData and Engine:PackData("rareSpawns") or {}
    local n = 0
    for _ in pairs(spawns) do n = n + 1 end
    if self.index and self.index.npcs == npcs and self.index.packRows == n then return self.index end
    local byZone, all = {}, {}
    local function Add(map, id)
        map = tonumber(map)
        if not map then return end
        local list = byZone[map] or {}
        byZone[map] = list
        for _, v in ipairs(list) do if v == id then return end end
        list[#list + 1] = id
        all[id] = true
    end
    for id, r in pairs(npcs or {}) do
        if r.rare then
            for m in (r.spawns or ""):gmatch("(%d+),[%d.]+,[%d.]+") do Add(m, id) end
        end
    end
    for id, r in pairs(spawns) do
        if type(r) == "table" and r.map then Add(r.map, tonumber(id)) end
    end
    for _, list in pairs(byZone) do table.sort(list) end
    self.index = { byZone = byZone, all = all, npcs = npcs, packRows = n }
    return self.index
end

function Rares:InZone(map)
    local idx = self:Index()
    return idx.byZone[map] or {}
end

-- Have you killed it? Your journal, or a kill RareWatch saw for you.
function Rares:Killed(id)
    local DJ = Engine.Discovery
    if DJ then
        for _, e in ipairs(DJ:Log()) do
            if e.kind == "rare" and e.npc == id and e.killed then return true end
        end
    end
    local RW = Engine.RareWatch
    local e = RW and RW.Log and RW:Log()[id]
    return e ~= nil and type(e.kills) == "table" and #e.kills > 0 and not e.by
end

-- Everything known about one rare.
function Rares:Entry(id)
    local npcs = Data()
    local r = npcs and npcs[id]
    local p = Engine.PackData and Engine:PackData("rareSpawns")[id]
    if not r and not p then return nil end
    local e = { id = id, name = (r and r.name) or (p and p.name) or ("#" .. id),
        minLevel = (r and r.minLevel) or (p and p.level) or 0, maxLevel = (r and r.maxLevel) or (p and p.level) or 0,
        elite = r and r.elite or false, points = {}, zones = {} }
    for m, x, y in ((r and r.spawns) or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
        m = tonumber(m)
        e.points[#e.points + 1] = { map = m, x = tonumber(x), y = tonumber(y) }
        e.zones[m] = (e.zones[m] or 0) + 1
    end
    if #e.points == 0 and p and p.map then
        e.points[1] = { map = p.map, x = p.x, y = p.y }
        e.zones[p.map] = 1
    end
    local RW = Engine.RareWatch
    local drops = {}
    if RW and RW.Drops then
        for item in pairs(RW:Drops(id)) do drops[#drops + 1] = item end
    else
        for _, item in ipairs(Engine.PackData and Engine:PackData("rareDrops")[id] or {}) do drops[#drops + 1] = item end
    end
    table.sort(drops)
    e.drops = drops
    local log = RW and RW.Log and RW:Log()[id]
    e.timer = log and RW:TimerText(log) or nil
    e.lastSeen = log and log.seen or nil
    e.killed = self:Killed(id)
    return e
end

-- Rares whose name has `text`, best match first: { ids }.
function Rares:Find(text)
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return {} end
    local exact, some = {}, {}
    local npcs = Data() or {}
    local spawns = Engine.PackData and Engine:PackData("rareSpawns") or {}
    for id in pairs(self:Index().all) do
        local name = ((npcs[id] and npcs[id].name) or (spawns[id] and spawns[id].name) or ""):lower()
        if name == text then exact[#exact + 1] = id
        elseif name:find(text, 1, true) then some[#some + 1] = id end
    end
    table.sort(exact); table.sort(some)
    for _, id in ipairs(some) do exact[#exact + 1] = id end
    return exact
end

local function ItemName(id)
    local name = GetItemInfo and Engine.Plain((GetItemInfo(id)))
    return type(name) == "string" and name or (L["item %d"]):format(id)
end

-- The zone list: one line per rare. Pure on the entries.
function Rares.ZoneLine(e, i)
    local text = (L["%d. %s (level %s%s)"]):format(i, e.name, LevelText(e), e.elite and (", " .. L["elite"]) or "")
    if #e.drops == 1 then text = text .. " - " .. L["1 known drop"]
    elseif #e.drops > 1 then text = text .. " - " .. (L["%d known drops"]):format(#e.drops) end
    if e.killed then text = text .. " - " .. L["killed"] end
    return text
end

-- The full card for one rare: lines. Pure on the entry (zone names and
-- item names come from the functions given).
function Rares.AboutLines(e, zoneName, itemName, now)
    local out = {}
    out[#out + 1] = (L["%s, level %s%s."]):format(e.name, LevelText(e), e.elite and (", " .. L["elite"]) or "")
    local zones = {}
    for m, n in pairs(e.zones) do
        zones[#zones + 1] = n == 1 and (L["%s (1 spawn spot)"]):format(zoneName(m) or ("#" .. m))
            or (L["%s (%d spawn spots)"]):format(zoneName(m) or ("#" .. m), n)
    end
    table.sort(zones)
    if #zones > 0 then out[#out + 1] = (L["Where: %s."]):format(table.concat(zones, ", ")) end
    if #e.drops > 0 then
        local names = {}
        for _, id in ipairs(e.drops) do names[#names + 1] = itemName(id) end
        out[#out + 1] = (L["Drops: %s."]):format(table.concat(names, ", "))
    else
        out[#out + 1] = L["Drops: none known yet. What you loot from it is noted."]
    end
    if e.timer then
        out[#out + 1] = (L["When: %s."]):format(e.timer)
    elseif e.lastSeen then
        out[#out + 1] = (L["When: last seen %s ago; no respawn time seen yet."]):format(Engine.Ago((now or Engine.Now()) - e.lastSeen))
    else
        out[#out + 1] = L["When: not seen yet. Seeing it die and come back teaches its respawn time."]
    end
    out[#out + 1] = e.killed and L["You've killed it."] or L["You haven't killed it yet."]
    return out
end

local function Pick(arg)
    local n = tonumber(arg)
    if n and Rares.lastZoneList then return Rares.lastZoneList[n] end
    return Rares:Find(arg)[1]
end

-- The Treasure pack's rare list and drop lists, if it's installed.
function Rares:EnsurePack()
    if Engine.WantPackData then
        Engine:WantPackData("rareDrops", "AetherGuide_Treasure")
        Engine:WantPackData("rareSpawns", "AetherGuide_Treasure")
    end
end

local function ZoneCommand(arg)
    local DJ = Engine.Discovery
    local map = DJ and ((arg ~= "" and DJ:FindZone(arg)) or (arg == "" and DJ:CurrentZone()))
    if not map then Say(L["no zone by that name."]); return end
    local list = {}
    for _, id in ipairs(Rares:InZone(map)) do
        local e = Rares:Entry(id)
        if e then list[#list + 1] = e end
    end
    table.sort(list, function(a, b) if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end; return a.name < b.name end)
    Rares.lastZoneList = {}
    local zone = DJ.ZoneName(map) or ("#" .. map)
    if #list == 0 then Say((L["no rares known in %s."]):format(zone)); return end
    local killed = 0
    for _, e in ipairs(list) do if e.killed then killed = killed + 1 end end
    Say((L["rares of %s: %d, %d killed. /ag rares about <n> for one in full."]):format(zone, #list, killed))
    for i, e in ipairs(list) do
        Rares.lastZoneList[i] = e.id
        if i <= 15 then AetherGuide.Out("  " .. Rares.ZoneLine(e, i)) end
    end
end

local function GoCommand(id)
    local e = id and Rares:Entry(id)
    if not e or #e.points == 0 then Say(L["no rare by that name. /ag rares zone lists the rares of your zone."]); return end
    local DJ, Trip = Engine.Discovery, Engine.Trip
    local map = DJ and DJ:CurrentZone()
    local pts = {}
    for _, p in ipairs(e.points) do if p.map == map then pts[#pts + 1] = p end end
    if #pts == 0 then pts = { e.points[1] } end
    local _, x, y = DJ.Here()
    pts = DJ.Order(pts, (x and pts[1].map == map) and { x = x, y = y } or nil)
    local stops = {}
    for i = 1, math.min(6, #pts) do
        stops[i] = { map = pts[i].map, x = pts[i].x, y = pts[i].y, label = (L["%s, spawn spot %d"]):format(e.name, i) }
    end
    if Trip and Trip:Start(e.name, stops, "rare") > 0 then
        if #stops == 1 then
            Say((L["pointing at %s. Rares don't always stand where they spawn last time."]):format(e.name))
        else
            Say((L["the arrow goes round %d spawn spots of %s. Rares don't always stand where they spawn last time."]):format(#stops, e.name))
        end
    else
        Engine:SetWaypoint({ action = "TRAVEL", zoneMapId = pts[1].map, x = pts[1].x, y = pts[1].y, note = e.name }, true)
        Say((L["pointing at %s. Rares don't always stand where they spawn last time."]):format(e.name))
    end
end

Engine:RegisterSlash("rares", function(rest)
    rest = tostring(rest or "")
    local word, arg = rest:lower():match("^%s*(%S*)%s*(.-)%s*$")
    if word == "zone" or word == "about" or word == "go" then Rares:EnsurePack() end
    if word == "zone" then return ZoneCommand(arg) end
    if word == "about" then
        local id = Pick(arg)
        local e = id and Rares:Entry(id)
        if not e then Say(L["no rare by that name. /ag rares zone lists the rares of your zone."]); return end
        local DJ = Engine.Discovery
        for i, line in ipairs(Rares.AboutLines(e, DJ and DJ.ZoneName or function() return nil end, ItemName)) do
            if i == 1 then Say(line) else AetherGuide.Out("  " .. line) end
        end
        return
    end
    if word == "go" then return GoCommand(Pick(arg)) end
    local n = tonumber((rest or ""):match("%d+"))
    local list = Rares:Current()
    if n then
        local r = list[n]
        if not r then Say(L["no rare with that number. Type /ag rares to see the list."]); return end
        Engine:SetWaypoint({ action = "TRAVEL", zoneMapId = r.mapId, x = r.x, y = r.y, note = r.name }, true)
        Say((L["pointing at %s. Rares don't always stand where they spawn last time."]):format(r.name))
        return
    end
    if #list == 0 then Say(L["no rares at your level close to you or your next step. /ag rares zone lists every rare of your zone."]); return end
    for i = 1, math.min(8, #list) do AetherGuide.Out("  " .. Rares:Line(list[i], i)) end
end, L["rare monsters near you or your next step; /ag rares <n> points the way; /ag rares zone, about <name> and go <name> for every rare of a zone"])
