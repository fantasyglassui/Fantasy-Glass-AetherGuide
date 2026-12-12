-- AetherGuide/WorldDiscover.lua
-- 7.0 world discovery recommendations (7028): where to explore next, from
-- what you've explored so far. For each zone near your level it counts
-- what's still new to you: areas you haven't explored (Atlas.lua), world
-- secrets you haven't found, towns you haven't stamped (Passport.lua),
-- story chains you haven't finished (Lore.lua), rares at your level you
-- haven't killed and chest spots (Expeditions.lua). Your history steers it:
-- the kinds of finds your discovery journal holds most count for more,
-- zones you've never set foot in get a bonus, and near beats far.
--   /ag discover        the best places to explore now, with why
--   /ag discover <n>    go: the arrow takes you round what's new there
-- The picks go to the Adventure Director too (opportunity source
-- "worldDiscovery").
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local WD = {}
E.WorldDiscover = WD

WD.TOO_HIGH = 3          -- zones whose lowest level is this far over yours are left out
WD.LOW_PENALTY = 10      -- zones whose top is this far under yours count for less
WD.OTHER_CONTINENT = 20000
WD.KEEP = 30
WD.WEIGHT = { areas = 1, secrets = 3, towns = 2, stories = 3, rares = 2, chests = 1 }

local function WI() return E.World end
local function DJ() return E.Discovery end

---------------------------------------------------------------------------
-- Your history: which kinds of find you go for
---------------------------------------------------------------------------
-- Weights from the journal: a kind you've found much of counts up to
-- twice. Pure on the counts ({ area, rare, treasure, secret }).
function WD.Taste(counts)
    local total = 0
    for _, n in pairs(counts or {}) do total = total + n end
    local w = {}
    for k, v in pairs(WD.WEIGHT) do w[k] = v end
    if total < 5 then return w end
    local map = { areas = "area", rares = "rare", chests = "treasure", secrets = "secret" }
    for key, kind in pairs(map) do
        local share = (counts[kind] or 0) / total
        w[key] = w[key] * (1 + share)
    end
    return w
end

-- A zone's score. row = { areas, secrets, towns, stories, rares, chests,
-- yards, visited, low, high }; level; weights. Pure.
function WD.Score(row, level, weights)
    weights = weights or WD.WEIGHT
    local value = 0
    for key, w in pairs(weights) do value = value + (row[key] or 0) * w end
    if value <= 0 then return 0 end
    if row.low and row.low > level + WD.TOO_HIGH then return 0 end
    local s = value
    if row.high and row.high < level - WD.LOW_PENALTY then s = s * 0.6 end
    if not row.visited then s = s * 1.3 end
    s = s / (1 + (row.yards or 0) / 4000)
    return s
end

-- The reasons, most first: "6 areas you haven't seen, 2 secrets". Pure.
function WD.Why(row)
    local bits = {}
    local function Add(n, one, many) if (n or 0) > 0 then bits[#bits + 1] = n == 1 and one or many:format(n) end end
    Add(row.areas, L["1 area you haven't seen"], L["%d areas you haven't seen"])
    Add(row.secrets, L["1 world secret"], L["%d world secrets"])
    Add(row.stories, L["1 story to follow"], L["%d stories to follow"])
    Add(row.towns, L["1 town without a stamp"], L["%d towns without a stamp"])
    Add(row.rares, L["1 rare at your level"], L["%d rares at your level"])
    Add(row.chests, L["1 chest spot"], L["%d chest spots"])
    if not row.visited then bits[#bits + 1] = L["new to you"] end
    return table.concat(bits, ", ")
end

---------------------------------------------------------------------------
-- Counting
---------------------------------------------------------------------------
function WD:Visited()
    local out = {}
    for _, e in ipairs(DJ() and DJ():Log() or {}) do if e.map then out[e.map] = true end end
    local PP = E.Passport
    for _, s in ipairs(PP and PP:Stamps() or {}) do if s.map then out[s.map] = true end end
    local seen = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.placeNotesSeen
    for map in pairs(type(seen) == "table" and seen or {}) do out[map] = true end
    return out
end

function WD:Rows()
    local level = WI().Level()
    local D = DJ()
    if not D then return {} end
    local zones = D:KnownZones()
    local visited = self:Visited()
    local me = D.Me()
    local AT, MS, LO, EX, R = E.Atlas, E.MapSecrets, E.Lore, E.Expeditions, E.Rares
    local PP, ST = E.Passport, E.Settlements
    local got = PP and PP:GotSet() or {}
    local passportOn = PP and PP.On()
    local stories = {}
    for _, c in ipairs(LO and LO.Chains and LO:Chains() or {}) do
        if c.map and #c.quests > 0 and c.done < #c.quests then stories[c.map] = (stories[c.map] or 0) + 1 end
    end
    local npcIn = WI().NpcData(false) ~= nil
    local atlas = {}
    local okA, zrows = pcall(function() return AT and AT:Zones() or {} end)
    for _, z in ipairs(okA and zrows or {}) do atlas[z.map] = z end
    local ZL = E.ZoneLevels
    local rows = {}
    for map in pairs(zones) do
        local row = { map = map, areas = 0, secrets = 0, towns = 0, stories = stories[map] or 0, rares = 0, chests = 0 }
        if ZL and ZL.Range then row.low, row.high = ZL:Range(map) end
        local z = atlas[map]
        if z then row.areas = #z.left; if z.explored > 0 then visited[map] = true end end
        for _, s in ipairs(MS and MS:For(map) or {}) do if not D:FoundSecret(map, s) then row.secrets = row.secrets + 1 end end
        if passportOn and ST then
            for _, t in ipairs(ST:ForMap(map)) do
                if ST.Friendly(t, WI().Side()) and not got["town:" .. t.key] then row.towns = row.towns + 1 end
            end
        end
        if EX and EX.ChestSpots then row.chests = #(EX:ChestSpots()[map] or {}) end
        if npcIn and R and R.InZone and EX and EX.ZoneFinds then
            local ok, f = pcall(EX.ZoneFinds, EX, map, level)
            if ok and f then row.rares = #f.rares end
        end
        row.visited = visited[map] or false
        local centre = D.World(map, 50, 50)
        row.yards = D.Yards(centre, me) or WD.OTHER_CONTINENT
        rows[#rows + 1] = row
    end
    return rows
end

-- The best zones now: rows with .score and .why, best first.
function WD:Best(n, fresh)
    local now = (GetTime and GetTime()) or 0
    if not fresh and self.cache and now - self.cache.at < WD.KEEP then
        local out = {}
        for i = 1, math.min(n or 5, #self.cache.list) do out[i] = self.cache.list[i] end
        return out
    end
    local level = WI().Level()
    local counts = DJ() and DJ().Counts(DJ():Log()) or {}
    local weights = WD.Taste(counts)
    local list = {}
    for _, row in ipairs(self:Rows()) do
        row.score = WD.Score(row, level, weights)
        if row.score > 0 then row.why = WD.Why(row); list[#list + 1] = row end
    end
    table.sort(list, function(a, b) if a.score ~= b.score then return a.score > b.score end; return a.map < b.map end)
    while #list > 10 do table.remove(list) end
    self.cache = { at = now, list = list }
    local out = {}
    for i = 1, math.min(n or 5, #list) do out[i] = list[i] end
    return out
end

function WD:Forget() self.cache = nil end

-- Go: areas left first (the atlas trip), else a treasure expedition there.
function WD:Go(row)
    local AT, EX = E.Atlas, E.Expeditions
    if row.areas > 0 and AT then
        local n = AT:Next(row.map)
        if n then return n, L["areas"] end
    end
    if EX and EX.Plan then
        local n = EX:Plan(row.map)
        if n and n > 0 then return n, L["finds"] end
    end
    return 0
end

local function Far(yards)
    if yards >= WD.OTHER_CONTINENT then return L["across the sea"] end
    return (L["about %d yards away"]):format(math.floor(yards / 100 + 0.5) * 100)
end

E:RegisterSlash("discover", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    local n = tonumber(word)
    if n then
        local row = WD.last and WD.last[n]
        if not row then E:Print(L["No place with that number. /ag discover lists them."]); return end
        local stops = WD:Go(row)
        if stops > 0 then
            E:Print((L["Off to %s: the arrow goes round %d stops, nearest first. /ag trip stop ends it."]):format(WI().ZoneName(row.map), stops))
        else
            E:Print((L["Nothing to point at in %s yet: head there and look round. /ag lore %s tells its story."]):format(WI().ZoneName(row.map), WI().ZoneName(row.map)))
        end
        return
    end
    local best = WD:Best(5, true)
    WD.last = best
    if #best == 0 then
        E:Print(L["Nothing new known near your level. Exploration data comes with the Explorer and achievements pack."])
        return
    end
    E:Print(L["Worth exploring next (/ag discover <n> to go):"])
    for i, r in ipairs(best) do
        AetherGuide.Out("  " .. (L["%d. %s: %s; %s."]):format(i, WI().ZoneName(r.map), r.why, Far(r.yards)))
    end
    local counts, total = DJ().Counts(DJ():Log())
    if total < 5 then AetherGuide.Out("  " .. L["Picked from the data. With your discovery journal on, picks follow the finds you go for."]) end
end, L["world discovery: where to explore next, from what you've explored so far"])

E:RegisterOpportunitySource("worldDiscovery", function(ctx)
    local out = {}
    local ok, best = pcall(WD.Best, WD, 3)
    for _, r in ipairs(ok and best or {}) do
        local stops = r.areas + r.secrets + r.chests + r.rares
        out[#out + 1] = { id = "discover:" .. r.map, kind = "exploration",
            title = (L["Explore %s"]):format(WI().ZoneName(r.map)), why = r.why,
            minutes = math.max(10, math.min(90, stops * 3 + (r.yards < WD.OTHER_CONTINENT and r.yards / 420 or 20))),
            difficulty = (r.low and r.low > WI().Level()) and 2 or 1,
            reward = math.min(1, 0.3 + r.score / 40), relevance = r.visited and 0.5 or 0.7,
            verified = false, command = "/ag discover" }
    end
    return out
end)

E:RegisterCallback("DISCOVERY_ADDED", function() WD:Forget() end)
E:RegisterCallback("PASSPORT_STAMP", function() WD:Forget() end)
