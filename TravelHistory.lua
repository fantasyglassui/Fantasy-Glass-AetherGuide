-- AetherGuide/TravelHistory.lua
-- Travel history (6.0 #6007): where you've travelled, by zone and by route,
-- if you turn it on. Off until you do (/ag travels on, or the setting).
-- While on, it keeps for this character:
--   * each zone: time spent there, yards covered on foot or mounted, and
--     how many times you came in;
--   * each trip between zones: from where to where and how (on foot, a
--     flight, your Hearthstone, or a boat, zeppelin or portal), with the
--     time a flight took.
-- Time away (AFK) isn't counted. It stays in your saved variables, keeps the
-- last 200 trips and 150 zones (the oldest go first) and /ag travels clear
-- empties it. "Travel time in the session line" (TravelSummary.lua) is the
-- session's split; this is the longer story.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local TH = {}
E.TravelHistory = TH

TH.MAX_ROUTES = 200
TH.MAX_ZONES = 150
TH.TICK = 2
TH.MAX_DT = 5          -- seconds one tick may add
TH.JUMP = 120          -- yards in one tick: more is a teleport, not walking
TH.HEARTH_SPELL = 8690
TH.HEARTH_WINDOW = 30  -- seconds after the Hearthstone a zone change counts as it
TH.SHOW = 8

E:RegisterSetting({ key = "travelHistory", section = "travel", default = false,
    label = L["Keep a travel history"],
    tooltip = L["Keep where you travel: time and distance in each zone, and your trips between zones and how you made them. Stays on your computer; /ag travels shows it and /ag travels clear empties it."],
    onChange = function(v) if v then TH:Start() else TH.cur = nil end; TH:Listen(v == true) end })

function TH:On() return E:GetSetting("travelHistory") == true end

local function Data()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    local d = AetherGuideCharDB.travelLog
    if type(d) ~= "table" then d = {}; AetherGuideCharDB.travelLog = d end
    if type(d.zones) ~= "table" then d.zones = {} end
    if type(d.routes) ~= "table" then d.routes = {} end
    d.since = d.since or (time and time()) or 0
    return d
end
TH.Data = Data

local function Now() return GetTime and GetTime() or 0 end
local function Clock() return time and time() or 0 end

---------------------------------------------------------------------------
-- Pure: adding to the record
---------------------------------------------------------------------------
-- A zone's record, made when it's new, and the oldest zone dropped past the cap.
function TH.Zone(d, key, name, at)
    local z = d.zones[key]
    if not z then
        z = { name = name, secs = 0, yards = 0, visits = 0, last = at }
        d.zones[key] = z
        local n, oldest, age = 0, nil, nil
        for k, v in pairs(d.zones) do
            n = n + 1
            if k ~= key and (not age or (v.last or 0) < age) then oldest, age = k, v.last or 0 end
        end
        if n > TH.MAX_ZONES and oldest then d.zones[oldest] = nil end
    end
    if name then z.name = name end
    return z
end

function TH.AddRoute(d, r)
    d.routes[#d.routes + 1] = r
    while #d.routes > TH.MAX_ROUTES do table.remove(d.routes, 1) end
end

-- How a trip between zones was made, from what was seen. Pure.
-- seen = { taxi, hearth, jumped (a teleport-sized move), otherContinent }
function TH.How(seen)
    if seen.taxi then return "fly" end
    if seen.hearth then return "hearth" end
    if seen.otherContinent or seen.jumped then return "ship" end
    return "walk"
end

TH.HOW = { walk = L["on foot"], fly = L["by flight"], hearth = L["by Hearthstone"], ship = L["by boat, zeppelin or portal"] }

-- Top zones by time: { { key, z } }. Pure.
function TH.TopZones(d, n)
    local out = {}
    for k, z in pairs(d and d.zones or {}) do out[#out + 1] = { key = k, z = z } end
    table.sort(out, function(a, b) return (a.z.secs or 0) > (b.z.secs or 0) end)
    while n and #out > n do table.remove(out) end
    return out
end

-- Routes you take most: { { from, to, how, count, secs } }. Pure.
function TH.TopRoutes(d, n)
    local by, out = {}, {}
    for _, r in ipairs(d and d.routes or {}) do
        local k = tostring(r.from) .. ">" .. tostring(r.to) .. ">" .. tostring(r.how)
        local e = by[k]
        if not e then e = { from = r.from, to = r.to, how = r.how, count = 0, secs = 0 }; by[k] = e; out[#out + 1] = e end
        e.count = e.count + 1
        e.secs = e.secs + (r.secs or 0)
    end
    table.sort(out, function(a, b) return a.count > b.count end)
    while n and #out > n do table.remove(out) end
    return out
end

---------------------------------------------------------------------------
-- Watching (only while on)
---------------------------------------------------------------------------
local ZONE_TYPE = 3
local function ZoneOf(map)
    local guard = 0
    while map and C_Map and C_Map.GetMapInfo and guard < 8 do
        guard = guard + 1
        local info = C_Map.GetMapInfo(map)
        if type(info) ~= "table" then return map, nil end
        if (info.mapType or 99) <= ZONE_TYPE or not info.parentMapID or info.parentMapID == 0 then return map, E.Plain(info.name) end
        map = info.parentMapID
    end
    return map, nil
end
TH.ZoneOf = ZoneOf

local function BestMap()
    return C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player")) or nil
end

TH.cur = nil      -- { key, name, cont, x, y, at }
TH.flight = nil   -- { from, at }
TH.seen = {}

function TH:Start()
    self.cur, self.flight, self.seen = nil, nil, {}
end

function TH:Tick()
    if not self:On() then return end
    local d = Data()
    if not d then return end
    local now = Now()
    local taxi = UnitOnTaxi and E.Plain(UnitOnTaxi("player")) and true or false
    local cont, x, y = E:GetPlayerWorldPos()
    local key, name = ZoneOf(BestMap())
    local cur = self.cur

    -- Flights: from where you took off to where you land.
    if taxi and not self.flight then
        self.flight = { from = cur and cur.name or name, at = now }
    elseif not taxi and self.flight then
        if name then
            TH.AddRoute(d, { at = Clock(), from = self.flight.from, to = name, how = "fly", secs = math.floor(now - self.flight.at + 0.5) })
        end
        self.flight = nil
        self.seen = {}
        if key then
            local z = TH.Zone(d, key, name, Clock())
            if not (cur and cur.key == key) then z.visits = z.visits + 1 end
            z.last = Clock()
        end
        self.cur = key and { key = key, name = name, cont = cont, x = x, y = y, at = now } or nil
        return
    end
    if taxi then return end
    if not key then return end

    local away = E.Away and E.Away.IsAway and E.Away:IsAway()
    if not cur then
        local z = TH.Zone(d, key, name, Clock())
        z.visits = z.visits + 1
        z.last = Clock()
        self.cur = { key = key, name = name, cont = cont, x = x, y = y, at = now }
        return
    end

    local dt = math.min(TH.MAX_DT, math.max(0, now - cur.at))
    local moved
    if cont ~= nil and cont == cur.cont and x and cur.x then moved = math.sqrt((x - cur.x) ^ 2 + (y - cur.y) ^ 2) end
    if cont ~= nil and cur.cont ~= nil and cont ~= cur.cont then self.seen.otherContinent = true end
    if moved and moved > TH.JUMP then self.seen.jumped = true; moved = nil end
    if self.hearthAt and now - self.hearthAt <= TH.HEARTH_WINDOW then self.seen.hearth = true end

    local z = TH.Zone(d, cur.key, cur.name, Clock())
    if not away then z.secs = z.secs + dt end
    if moved then z.yards = z.yards + moved end

    if key ~= cur.key then
        TH.AddRoute(d, { at = Clock(), from = cur.name, to = name, how = TH.How(self.seen) })
        self.seen = {}
        self.hearthAt = nil
        local nz = TH.Zone(d, key, name, Clock())
        nz.visits = nz.visits + 1
        nz.last = Clock()
    else
        z.last = Clock()
    end
    self.cur = { key = key, name = name, cont = cont, x = x, y = y, at = now }
end

E:RegisterNavigationTask("travelHistory", TH.TICK, function() return TH:On() end, function() TH:Tick() end)
-- The Hearthstone event (every spell every unit casts) is only listened to while the history is on (6.0 final #29).
function TH:Listen(on)
    if on and not self.listening then
        self.listening = true
        E:OnGameEvent("UNIT_SPELLCAST_SUCCEEDED", "TravelHistory", function(_, unit, _, spell)
            if unit == "player" and TH:On() and E.Plain(spell) == TH.HEARTH_SPELL then TH.hearthAt = Now() end
        end, "player")
    elseif not on and self.listening then
        self.listening = false
        E:OffGameEvent("UNIT_SPELLCAST_SUCCEEDED", "TravelHistory")
    end
end
E:RegisterCallback("ENGINE_READY", function() TH:Listen(TH:On()) end)

---------------------------------------------------------------------------
-- /ag travels
---------------------------------------------------------------------------
local function FormatTime(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return ("%dm"):format(math.floor(s / 60 + 0.5))
end

local function Thousands(n)
    local s = tostring(math.floor(n + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function When(at)
    local ago = Clock() - (at or 0)
    if ago < 3600 then return L["this hour"] end
    if ago < 86400 then return (L["%d hours ago"]):format(math.floor(ago / 3600)) end
    return (L["%d days ago"]):format(math.floor(ago / 86400))
end

function TH:Lines()
    local d = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.travelLog
    local out = {}
    if type(d) ~= "table" or type(d.zones) ~= "table" or type(d.routes) ~= "table" then return out end
    local zones, yards, secs = 0, 0, 0
    for _, z in pairs(d.zones) do zones = zones + 1; yards = yards + (z.yards or 0); secs = secs + (z.secs or 0) end
    local flights = 0
    for _, r in ipairs(d.routes) do if r.how == "fly" then flights = flights + 1 end end
    if zones == 0 then return out end
    out[#out + 1] = (L["%d zones, %s yards on the ground, %d flights, %s in all."]):format(zones, Thousands(yards), flights, FormatTime(secs))
    out[#out + 1] = L["Where you spend your time:"]
    for i, r in ipairs(TH.TopZones(d, TH.SHOW)) do
        out[#out + 1] = ("  %d. %s: %s, %s yards, %s"):format(i, tostring(r.z.name or r.key), FormatTime(r.z.secs or 0),
            Thousands(r.z.yards or 0), (r.z.visits == 1 and L["1 visit"] or L["%d visits"]):format(r.z.visits or 0))
    end
    local top = TH.TopRoutes(d, 5)
    if #top > 0 then
        out[#out + 1] = L["Your usual routes:"]
        for _, r in ipairs(top) do
            local line = ("  %s - %s, %s: %s"):format(tostring(r.from), tostring(r.to), TH.HOW[r.how] or r.how,
                (r.count == 1 and L["once"] or L["%d times"]):format(r.count))
            if r.how == "fly" and r.secs > 0 then line = line .. " " .. (L["(about %s each)"]):format(FormatTime(r.secs / r.count)) end
            out[#out + 1] = line
        end
    end
    if #d.routes > 0 then
        out[#out + 1] = L["Last trips:"]
        for i = #d.routes, math.max(1, #d.routes - 4), -1 do
            local r = d.routes[i]
            out[#out + 1] = ("  %s - %s, %s (%s)"):format(tostring(r.from), tostring(r.to), TH.HOW[r.how] or r.how, When(r.at))
        end
    end
    return out
end

E:RegisterSlash("travels", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "on" then
        E:SetSetting("travelHistory", true)
        return E:Print(L["Travel history on. It stays on your computer; /ag travels off stops it."])
    elseif word == "off" then
        E:SetSetting("travelHistory", false)
        return E:Print(L["Travel history off. What it kept stays until /ag travels clear."])
    elseif word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.travelLog = nil end
        TH:Start()
        return E:Print(L["Travel history cleared."])
    end
    local lines = TH:Lines()
    if #lines == 0 then
        if TH:On() then return E:Print(L["Nothing in your travel history yet: it fills as you travel."]) end
        return E:Print(L["Travel history is off. /ag travels on starts it (kept on your computer, oldest dropped)."])
    end
    E:Print(TH:On() and L["Your travel history:"] or L["Your travel history (off now):"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end, L["where you've travelled, by zone and route, if you turn it on (on, off, clear)"])

if E.RegisterSettingAction then
    E:RegisterSettingAction({ id = "travelHistoryClear", section = "travel", label = "Clear the travel history",
        tooltip = "Empty this character's travel history.", button = "Clear",
        shown = function() local d = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.travelLog; return type(d) == "table" and next(d.zones or {}) ~= nil end,
        run = function() AetherGuideCharDB.travelLog = nil; TH:Start() end })
end

---------------------------------------------------------------------------
-- The dashboard's home: Where you've been
---------------------------------------------------------------------------
function TH.HomeItems()
    local out = {}
    local d = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.travelLog
    if type(d) ~= "table" then return out end
    for _, r in ipairs(TH.TopZones(d, 5)) do
        local z = r.z
        out[#out + 1] = {
            text = ("%s %s"):format(tostring(z.name or r.key), FormatTime(z.secs or 0)),
            icon = "Interface\\Icons\\INV_Misc_Map_01",
            tip = function()
                return tostring(z.name or r.key), { (L["%s yards on the ground"]):format(Thousands(z.yards or 0)),
                    (z.visits == 1 and L["1 visit"] or L["%d visits"]):format(z.visits or 0), (L["Last here: %s"]):format(When(z.last)) }
            end,
            click = function() local c = E.slashCommands and E.slashCommands.travels; if c then c.fn("") end end,
        }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "travels", order = 61, head = L["Where you've been"], items = TH.HomeItems })
end
