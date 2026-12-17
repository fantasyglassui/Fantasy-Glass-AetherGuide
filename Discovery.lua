-- AetherGuide/Discovery.lua
-- 6.0 exploration and discovery, the shared part and the discovery journal.
--
--  * Zones: names, the zone you're in and finding a zone by the name you type,
--    from the game's map info and the data the add-on already has (the
--    Explorer pack's areas, zone levels).
--  * Trips: a short list of stops the arrow takes you through (an expedition,
--    a scenic way, the nearest unexplored area). Reaching a stop moves on to
--    the next one; after the last, the arrow is back on your step.
--      /ag trip          where the trip is
--      /ag trip next     skip to the next stop
--      /ag trip stop     end it
--  * Discovery journal (6017): with "Keep a discovery journal" on, each area
--    you discover, rare you meet or kill, chest you open on a known chest spot
--    and world secret you reach is written down with where and when, per
--    character (AetherGuideCharDB.discoveryLog, the newest DJ.MAX kept).
--      /ag journal            the latest finds
--      /ag journal <zone>     what you've found in a zone
--      /ag journal on||off    start or stop keeping it
--      /ag journal clear      forget it
--      /ag journal export [zone] [kind:secret,rare] [where:exact|rough|zone|hidden]
--                             9.0 (9229): a card of your finds to share
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local DJ = {}
E.Discovery = DJ

DJ.MAX = 300          -- journal entries kept; the oldest go first
DJ.SECRET_NEAR = 20   -- yards: this close to a world secret counts as finding it
DJ.CHEST_NEAR = 25    -- yards: a chest opened this close to a known chest spot

E:RegisterSetting({
    key = "discoveryJournal", section = "map", default = false,
    label = L["Keep a discovery journal"],
    tooltip = L["Write down each area you discover, rare you meet, chest you open and world secret you reach, with where and when. Kept on this computer for this character. /ag journal shows it."],
})

local function Now() return E.Now and E.Now() or ((time and time()) or 0) end
local function On() return E:GetSetting("discoveryJournal") == true end
DJ.On = On

---------------------------------------------------------------------------
-- Zones
---------------------------------------------------------------------------
local ZONE_TYPE = 3 -- Enum.UIMapType.Zone

function DJ.ZoneName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local name = type(info) == "table" and Plain(info.name) or nil
    return type(name) == "string" and name or nil
end

-- Walk up from a cave level or city district to its zone.
function DJ.ZoneOf(map)
    local guard = 0
    while map and guard < 5 do
        local P = E.Places
        if P and (P.areas[map] or P.notes[map]) then return map end
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
        if type(info) ~= "table" then return map end
        if info.mapType == ZONE_TYPE or info.mapType == nil then return map end
        local parent = Plain(info.parentMapID)
        if not parent or parent == 0 then return map end
        map, guard = parent, guard + 1
    end
    return map
end

function DJ:CurrentZone()
    local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    return map and DJ.ZoneOf(map) or nil
end

-- Every zone the add-on knows something about: { [map] = true }.
function DJ:KnownZones()
    local out = {}
    local P = E.Places
    for map in pairs(P and P.areas or {}) do out[map] = true end
    for map in pairs(P and P.notes or {}) do out[map] = true end
    local G = E.Guidance
    local d = G and G.Data and G:Data()
    for map in pairs(d and d.zoneLevels or {}) do out[map] = true end
    return out
end

-- The zone whose name matches what you typed: an exact name first, then a
-- name that starts with it, then one that has it. Pure on names.
function DJ.MatchZone(text, names)
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local starts, has
    local ids = {}
    for map in pairs(names) do ids[#ids + 1] = map end
    table.sort(ids)
    for _, map in ipairs(ids) do
        local n = tostring(names[map]):lower()
        if n == text then return map end
        if not starts and n:sub(1, #text) == text then starts = map end
        if not has and n:find(text, 1, true) then has = map end
    end
    return starts or has
end

function DJ:FindZone(text)
    local names = {}
    for map in pairs(self:KnownZones()) do
        local n = DJ.ZoneName(map)
        if n then names[map] = n end
    end
    return DJ.MatchZone(text, names)
end

-- Map point (0-100) to the world, or nil.
function DJ.World(map, x, y)
    local T = E.Travel
    return T and T.ToWorld and T.ToWorld(map, x / 100, y / 100) or nil
end

function DJ.Yards(a, b)
    if not (a and b) or a.cont ~= b.cont then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

function DJ.Me()
    return E.Travel and E.Travel.PlayerWorld and E.Travel:PlayerWorld() or nil
end

-- Stops in a sensible order: always the nearest one left next, from `start`
-- ({ x, y } in the stops' units; nil starts at the first stop). Pure.
function DJ.Order(stops, start)
    local left, out = {}, {}
    for i, s in ipairs(stops or {}) do left[i] = s end
    local at = start
    if not at and #left > 0 then at = table.remove(left, 1); out[1] = at end
    while #left > 0 do
        local best, bestD = 1, math.huge
        for i, s in ipairs(left) do
            local d = (s.x - at.x) ^ 2 + (s.y - at.y) ^ 2
            if d < bestD then best, bestD = i, d end
        end
        at = table.remove(left, best)
        out[#out + 1] = at
    end
    return out
end

---------------------------------------------------------------------------
-- Trips: stops for the arrow
---------------------------------------------------------------------------
local Trip = {}
E.Trip = Trip
Trip.ARRIVE = 25

-- stops = { { map, x, y (0-100), label } }. Stops that can't be placed in
-- the world are left out. Returns the number of stops.
function Trip:Start(title, stops, kind)
    local list = {}
    for _, s in ipairs(stops or {}) do
        local w = s.world or DJ.World(s.map, s.x, s.y)
        if w then list[#list + 1] = { map = s.map, x = s.x, y = s.y, label = s.label, world = w } end
    end
    if #list == 0 then self.cur = nil; return 0 end
    self.cur = { title = title, kind = kind, stops = list, i = 1 }
    E:FireEvent("TRIP_CHANGED", self.cur)
    return #list
end

function Trip:Stop()
    local had = self.cur ~= nil
    self.cur = nil
    if had then E:FireEvent("TRIP_CHANGED", nil) end
    return had
end

function Trip:Current()
    local t = self.cur
    if not t then return nil end
    return t.stops[t.i], t.i, #t.stops, t
end

-- Move on: the next stop, or nil when the trip is over.
function Trip:Next()
    local t = self.cur
    if not t then return nil end
    t.i = t.i + 1
    if t.i > #t.stops then
        self:Stop()
        E:Print(L["That was the last stop. The arrow is back on your step."])
        return nil
    end
    local s = t.stops[t.i]
    E:Print((L["Stop %d of %d: %s."]):format(t.i, #t.stops, s.label or "?"))
    E:FireEvent("TRIP_CHANGED", t)
    return s
end

-- The arrow follows the trip's stop while one is going (after your body,
-- when you're a ghost: the corpse arrow comes first).
local getHint = E.GetTravelHint
function E:GetTravelHint(step)
    local s, i, n, t = Trip:Current()
    local ghost = UnitIsDeadOrGhost and Plain(UnitIsDeadOrGhost("player"))
    if s and not ghost then
        local me = DJ.Me()
        local d = DJ.Yards(s.world, me)
        if d and d <= Trip.ARRIVE then
            s = Trip:Next()
            if s then i = i + 1 end
        end
        if s then
            return { kind = "trip", target = s.world,
                text = (L["%s: stop %d of %d, %s (/ag trip stop ends it)"]):format(t.title or L["Trip"], i, n, s.label or "?") }
        end
    end
    if getHint then return getHint(self, step) end
    return nil
end

-- /ag trip (Itinerary.lua) hands over to this while one of these trips is going.
function Trip.Slash(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "stop" or word == "off" then
        if Trip:Stop() then E:Print(L["Trip ended. The arrow is back on your step."]) else E:Print(L["No trip going."]) end
        return
    end
    if not Trip:Current() then
        E:Print(L["No trip going. /ag expedition, /ag scenic and /ag atlas next start one."])
        return
    end
    if word == "next" or word == "skip" then Trip:Next(); return end
    local _, i, n, t = Trip:Current()
    E:Print((L["%s: stop %d of %d."]):format(t.title or L["Trip"], i, n))
    for k = i, math.min(n, i + 7) do
        local s = t.stops[k]
        AetherGuide.Out(("  %d. %s (%s %.1f, %.1f)"):format(k, s.label or "?", DJ.ZoneName(s.map) or "", s.x, s.y))
    end
end

---------------------------------------------------------------------------
-- Discovery journal (6017)
---------------------------------------------------------------------------
function DJ:Log()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.discoveryLog) ~= "table" then AetherGuideCharDB.discoveryLog = {} end
    return AetherGuideCharDB.discoveryLog
end

-- 9.0 (9228): one find is one entry, however often the game says so.
-- Keys compare without case, and an area found where the map couldn't be
-- read ("area:0:<name>") is the same find as that area on its map.
DJ.SEEN_MAX = 3000    -- finds remembered after they leave the journal, so they aren't new again

function DJ.KeyOf(key) return tostring(key or ""):lower() end

local function AreaParts(key)
    local map, name = DJ.KeyOf(key):match("^area:(%d+):(.+)$")
    return map, name
end

function DJ.SameFind(a, b)
    local ka, kb = DJ.KeyOf(a), DJ.KeyOf(b)
    if ka == kb then return true end
    local ma, na = AreaParts(ka)
    local mb, nb = AreaParts(kb)
    return na ~= nil and na == nb and (ma == "0" or mb == "0")
end

-- Add an entry { kind, key, name, map, x, y, at, level } unless one with the
-- same key is there, or was (`seen`: keys of finds that have left the
-- journal). A rare's later kill marks the entry killed. Drops the oldest
-- past `cap` (remembering its key in `seen`). Returns the entry when it's
-- new. Pure on the tables.
function DJ.Add(list, entry, cap, seen)
    if type(entry) ~= "table" or not entry.key then return nil end
    for _, e in ipairs(list) do
        if DJ.SameFind(e.key, entry.key) then
            if entry.killed and not e.killed then e.killed, e.killedAt = true, entry.at end
            if not e.map and entry.map then e.map, e.x, e.y = entry.map, entry.x, entry.y end
            return nil
        end
    end
    if type(seen) == "table" then
        local k = DJ.KeyOf(entry.key)
        if seen[k] then return nil end
        local _, name = AreaParts(k)
        if name then
            for old in pairs(seen) do if DJ.SameFind(old, k) then return nil end end
        end
    end
    list[#list + 1] = entry
    while #list > (cap or DJ.MAX) do
        local gone = table.remove(list, 1)
        if type(seen) == "table" and type(gone) == "table" and gone.key then seen[DJ.KeyOf(gone.key)] = gone.at or true end
    end
    return entry
end

function DJ:Seen()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    if type(AetherGuideCharDB.discoverySeen) ~= "table" then AetherGuideCharDB.discoverySeen = {} end
    return AetherGuideCharDB.discoverySeen
end

local function Here()
    local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    local x, y
    if pos then
        x, y = pos.x, pos.y
        if pos.GetXY then x, y = pos:GetXY() end
        x, y = Plain(x), Plain(y)
    end
    if type(x) == "number" and type(y) == "number" then
        x, y = math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10
    else
        x, y = nil, nil
    end
    return map and DJ.ZoneOf(map) or nil, x, y
end
DJ.Here = Here

DJ.KIND_LABEL = {
    area = L["Area"], rare = L["Rare"], treasure = L["Treasure"], secret = L["Secret"],
}

-- Write a find down (only with the journal on). Says so in chat.
function DJ:Record(kind, key, name, extra)
    if not On() or not key then return nil end
    local map, x, y = Here()
    local entry = { kind = kind, key = kind .. ":" .. tostring(key), name = tostring(name or "?"):gsub("[%c|]", " "):sub(1, 80),
        map = map, x = x, y = y, at = Now(), level = Plain(UnitLevel and UnitLevel("player")) }
    for k, v in pairs(extra or {}) do entry[k] = v end
    local added = DJ.Add(self:Log(), entry, nil, self:Seen())
    if added then
        E:Print((L["New in your journal: %s (%s)."]):format(added.name, DJ.KIND_LABEL[kind] or kind))
        E:FireEvent("DISCOVERY_ADDED", added)
    end
    return added
end

-- "Discovered: %s" (and "Discovered %s: %d experience gained") as patterns.
function DJ.Pattern(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local p = fmt:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    p = p:gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
    p = p:gsub("\1", "(.+)"):gsub("\2", "%%d+")
    return "^" .. p .. "$"
end

function DJ.ExploredName(msg, formats)
    if type(msg) ~= "string" then return nil end
    for _, fmt in ipairs(formats or {}) do
        local p = DJ.Pattern(fmt)
        local name = p and msg:match(p)
        if name then return name end
    end
end

local function Formats()
    return { ERR_ZONE_EXPLORED_XP or "Discovered %s: %d experience gained", ERR_ZONE_EXPLORED or "Discovered: %s" }
end

function DJ:OnMessage(msg)
    if not On() then return end
    msg = Plain(msg)
    local name = DJ.ExploredName(msg, Formats())
    if name then
        local map = Here()
        self:Record("area", (map or 0) .. ":" .. name, name)
    end
end

-- Rares: what RareWatch sees for you (not your guild's sightings).
local RW = E.RareWatch
function DJ:HookRares()
    RW = RW or E.RareWatch
    if self.raresHooked or not (RW and RW.Sighting) then return end
    self.raresHooked = true
    local base = RW.Sighting
    RW.Sighting = function(rw, npc, name, alive, t, where, from)
        local e, learned = base(rw, npc, name, alive, t, where, from)
        if not from and On() and tonumber(npc) then
            local ok, err = pcall(DJ.Record, DJ, "rare", tonumber(npc), name or (e and e.name), { npc = tonumber(npc), killed = not alive or nil })
            if not ok then E:ReportError("discovery journal", err) end
        end
        return e, learned
    end
end

-- Chests: a loot window from a game object on a known chest spot (the
-- Treasure pack's chest routes). Herbs and ore are game objects too, so a
-- chest only counts on a chest spot.
function DJ:OnLoot()
    if not On() or not (GetNumLootItems and GetLootSourceInfo) then return end
    local fromObject = false
    for slot = 1, (Plain(GetNumLootItems()) or 0) do
        local ok, guid = pcall(GetLootSourceInfo, slot)
        guid = ok and Plain(guid) or nil
        if type(guid) == "string" and guid:match("^GameObject") then fromObject = true; break end
    end
    if not fromObject then return end
    local X = E.Expeditions
    local spot = X and X.ChestSpotNear and X:ChestSpotNear(DJ.Me(), DJ.CHEST_NEAR)
    if spot then
        self:Record("treasure", ("%d:%.0f:%.0f"):format(spot.map, spot.x, spot.y), spot.label or L["Chest"])
    end
end

-- World secrets: standing by one (checked every few seconds, only with the
-- journal on and secrets in the zone).
function DJ:CheckSecrets()
    local MS = E.MapSecrets
    if not (On() and MS) then return end
    local map = MS.CurrentZone and MS:CurrentZone()
    local list = map and MS:For(map) or {}
    if #list == 0 then return end
    local me = DJ.Me()
    if not me then return end
    for _, s in ipairs(list) do
        local d = DJ.Yards(DJ.World(map, s.x, s.y), me)
        if d and d <= DJ.SECRET_NEAR then
            self:Record("secret", ("%d:%.1f:%.1f"):format(map, s.x, s.y), s.name)
        end
    end
end

-- Did you find this secret? (journal or not: only the journal knows)
function DJ:FoundSecret(map, s)
    local key = ("secret:%d:%.1f:%.1f"):format(map, s.x, s.y)
    for _, e in ipairs(self:Log()) do if e.key == key then return true end end
    return false
end

-- Counts by kind, for a zone or all: { area = n, rare = n, ... }, total.
function DJ.Counts(list, map)
    local out, total = { area = 0, rare = 0, treasure = 0, secret = 0 }, 0
    for _, e in ipairs(list or {}) do
        if not map or e.map == map then
            out[e.kind] = (out[e.kind] or 0) + 1
            total = total + 1
        end
    end
    return out, total
end

function DJ.Line(e, now)
    local where = DJ.ZoneName(e.map) or ""
    if e.x and e.y then where = ("%s %.1f, %.1f"):format(where, e.x, e.y) end
    local what = DJ.KIND_LABEL[e.kind] or e.kind
    if e.kind == "rare" and e.killed then what = L["Rare, killed"] end
    return ("%s (%s) - %s, %s"):format(e.name or "?", what, where, (L["%s ago"]):format(E.Ago((now or Now()) - (e.at or 0))))
end

---------------------------------------------------------------------------
-- 9.0 (9229): discovery cards to share
---------------------------------------------------------------------------
-- A plain-text card of the finds you pick (a zone, kinds), with as much of
-- where as you choose to show:
--   exact   zone and spot (one decimal)
--   rough   zone and a spot rounded to the nearest 10
--   zone    the zone only (the default)
--   hidden  no zone and no spot
-- The journal holds no other players, so neither does a card.
DJ.REDACT = { exact = true, rough = true, zone = true, hidden = true }
DJ.CARD_MAX = 40
DJ.KIND_WORDS = { area = "area", areas = "area", rare = "rare", rares = "rare", chest = "treasure", chests = "treasure",
    treasure = "treasure", secret = "secret", secrets = "secret" }

-- "<zone words> kind:secret,rare where:rough" -> { zone text, kinds = set or nil, redact }. Pure.
function DJ.ParseExport(text)
    local words, opts = {}, { redact = "zone" }
    for tok in tostring(text or ""):gmatch("%S+") do
        local k, v = tok:lower():match("^(%a+):(.+)$")
        if k == "kind" or k == "type" then
            opts.kinds = opts.kinds or {}
            for w in v:gmatch("[^,]+") do if DJ.KIND_WORDS[w] then opts.kinds[DJ.KIND_WORDS[w]] = true end end
        elseif (k == "where" or k == "redact") and DJ.REDACT[v] then
            opts.redact = v
        else
            words[#words + 1] = tok
        end
    end
    opts.zone = table.concat(words, " ")
    return opts
end

-- The entries picked: newest first, at most DJ.CARD_MAX. Pure on the list.
function DJ.Pick(list, map, kinds)
    local out = {}
    for i = #(list or {}), 1, -1 do
        local e = list[i]
        if (not map or e.map == map) and (not kinds or kinds[e.kind]) then
            out[#out + 1] = e
            if #out >= DJ.CARD_MAX then break end
        end
    end
    return out
end

local function Where(e, redact)
    if redact == "hidden" then return nil end
    local zone = DJ.ZoneName(e.map) or L["Unknown zone"]
    if redact == "exact" and e.x and e.y then return ("%s %.1f, %.1f"):format(zone, e.x, e.y) end
    if redact == "rough" and e.x and e.y then
        return (L["%s, near %d, %d"]):format(zone, math.floor(e.x / 10 + 0.5) * 10, math.floor(e.y / 10 + 0.5) * 10)
    end
    return zone
end

DJ.REDACT_LABEL = { exact = L["Places: exact spots."], rough = L["Places: rounded to the nearest 10."],
    zone = L["Places: zone only."], hidden = L["Places: left out."] }

-- The card's text. Pure apart from zone names.
function DJ.Card(entries, title, redact)
    redact = DJ.REDACT[redact] and redact or "zone"
    local lines = { (L["AetherGuide discoveries: %s (%d)"]):format(title or L["All zones"], #entries) }
    for _, e in ipairs(entries) do
        local name = tostring(e.name or "?"):gsub("[%c|]", " ")
        local what = DJ.KIND_LABEL[e.kind] or e.kind
        local where = Where(e, redact)
        lines[#lines + 1] = where and ("- %s (%s) - %s"):format(name, what, where) or ("- %s (%s)"):format(name, what)
    end
    lines[#lines + 1] = DJ.REDACT_LABEL[redact]
    return table.concat(lines, "\n")
end

function DJ:ExportCard(text)
    local o = DJ.ParseExport(text)
    local map
    if o.zone ~= "" then
        map = self:FindZone(o.zone)
        if not map then return nil, L["No zone by that name."] end
    end
    local picked = DJ.Pick(self:Log(), map, o.kinds)
    if #picked == 0 then return nil, L["Nothing in your journal matches."] end
    return DJ.Card(picked, map and DJ.ZoneName(map) or nil, o.redact), #picked, o.redact
end

E:RegisterSlash("journal", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(%S*)")
    if word == "export" or word == "card" then
        local card, n = DJ:ExportCard(rest:gsub("^%s*%S+%s*", ""))
        if not card then E:Print(n); return end
        if E.OpenCopyText then E.OpenCopyText(L["Discoveries to share"], card) else AetherGuide.Out(card) end
        return
    end
    if word == "on" or word == "off" then
        E:SetSetting("discoveryJournal", word == "on")
        E:Print(word == "on" and L["Discovery journal on: new places, rares, chests and secrets are written down."]
            or L["Discovery journal off. What's in it stays until /ag journal clear."])
        return
    end
    local log = DJ:Log()
    if word == "clear" then
        for i = #log, 1, -1 do log[i] = nil end
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.discoverySeen = nil end
        E:Print(L["Discovery journal cleared."])
        return
    end
    local map
    if word ~= "" then
        map = DJ:FindZone(rest)
        if not map then E:Print(L["No zone by that name."]); return end
    end
    local counts, total = DJ.Counts(log, map)
    if total == 0 then
        if not On() then E:Print(L["Your discovery journal is empty. /ag journal on starts it."])
        else E:Print(L["Nothing in your journal yet. Discover an area, meet a rare or open a chest."]) end
        return
    end
    E:Print((L["Your journal%s: %d areas, %d rares, %d chests, %d secrets."]):format(map and (" - " .. (DJ.ZoneName(map) or "")) or "",
        counts.area, counts.rare, counts.treasure, counts.secret))
    local now, shown = Now(), 0
    for i = #log, 1, -1 do
        local e = log[i]
        if not map or e.map == map then
            AetherGuide.Out("  " .. DJ.Line(e, now))
            shown = shown + 1
            if shown >= 10 then break end
        end
    end
    if not On() then E:Print(L["The journal is off: /ag journal on to keep adding to it."]) end
end, L["your discovery journal: places, rares, chests and secrets you found (/ag journal on starts it)"])

E:OnGameEvent("UI_INFO_MESSAGE", "Discovery", function(_, a, b) DJ:OnMessage(type(b) == "string" and b or a) end)
E:OnGameEvent("CHAT_MSG_SYSTEM", "Discovery", function(_, msg) DJ:OnMessage(msg) end)
E:OnGameEvent("LOOT_OPENED", "Discovery", function() DJ:OnLoot() end)
E:OnGameEvent("PLAYER_LOGIN", "Discovery", function() DJ:HookRares() end)
DJ:HookRares()
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("discoverySecrets", 5, On, function() DJ:CheckSecrets() end)
end
