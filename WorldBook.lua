-- AetherGuide/WorldBook.lua
-- 7.0 world intelligence: the shared part and the interactive world
-- encyclopedia (7021).
--
-- Shared: zone names and continents, matching a name you type, and the
-- arrow to a spot. The other 7.0 world files (Settlements, Regions,
-- Passport, Environment, Resources, WorldDiscover, ExpeditionThemes,
-- WorldFeats, WorldEventIntel, WorldHome) use these.
--
-- The encyclopedia: search zones, towns, named places, world secrets,
-- factions and NPCs by name. Nothing is written by the add-on: zones and
-- places come from the Explorer pack's areas and notes, towns from the
-- service data (Settlements.lua), secrets from MapSecrets.lua, NPCs from
-- the NPC data and factions from the game's own reputation list. The
-- search goes through the shared knowledge providers (Ascension.lua), so
-- universal search finds the same things.
--   /ag places <name>     search
--   /ag places <n>        everything known about result n
--   /ag places go <n>     point the arrow at result n
--   /ag places type:town side:friendly seen:no <name>   9.0 (9222): filters
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local WI = {}
E.World = WI

WI.SEARCH_LIMIT = 12
WI.NPC_SCAN = 40000 -- NPC records looked at per search at most

---------------------------------------------------------------------------
-- Shared helpers
---------------------------------------------------------------------------
local function DJ() return E.Discovery end

function WI.Level() return Plain(UnitLevel and UnitLevel("player")) or 1 end
function WI.Side()
    local f = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    return (f == "Horde" or f == "Alliance") and f or nil
end

function WI.ZoneName(map)
    local D = DJ()
    local n = D and D.ZoneName(map)
    if n then return n end
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    n = type(info) == "table" and Plain(info.name) or nil
    return type(n) == "string" and n or ("#" .. tostring(map))
end

-- The continent a map is on (its map ID), or 0 when the game can't say.
local CONTINENT = 2
local contCache = {}
function WI.Continent(map)
    if not map then return 0 end
    if contCache[map] then return contCache[map] end
    local at, guard, found = map, 0, 0
    while at and guard < 6 do
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(at)
        if type(info) ~= "table" then break end
        if Plain(info.mapType) == CONTINENT then found = at; break end
        local parent = Plain(info.parentMapID)
        if not parent or parent == 0 then break end
        at, guard = parent, guard + 1
    end
    if found == 0 and type(C_Map) == "table" and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(map)
        local parent = type(info) == "table" and Plain(info.parentMapID) or nil
        if parent and parent ~= 0 then found = parent end
    end
    E.BoundedSet(contCache, map, found, 512)
    return found
end

-- Lower-case plain text without spaces at either end. Pure.
function WI.Norm(s)
    return (tostring(s or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""))
end

-- How well a name fits what you typed: 1 the same, 0.8 starts with it,
-- 0.7 a word starts with it, 0.5 has it somewhere; nil not at all. Pure.
function WI.Match(name, query)
    local n, q = WI.Norm(name), WI.Norm(query)
    if n == "" or q == "" then return nil end
    if n == q then return 1 end
    if n:sub(1, #q) == q then return 0.8 end
    local at = n:find(q, 1, true)
    if not at then return nil end
    local before = n:sub(at - 1, at - 1)
    if before == " " or before == "-" or before == "'" or before == "(" then return 0.7 end
    return 0.5
end

-- Yards between two map points (0-100) on a map w by h yards. Pure.
function WI.Dist(ax, ay, bx, by, w, h)
    w, h = tonumber(w) or 1000, tonumber(h) or tonumber(w) or 1000
    local dx, dy = (ax - bx) / 100 * w, (ay - by) / 100 * h
    return math.sqrt(dx * dx + dy * dy)
end

function WI.MapYards(map)
    local G = E.Guidance
    if G and G.MapYards then
        local ok, w, h = pcall(G.MapYards, map)
        if ok and tonumber(w) then return w, h or w end
    end
    return 1000, 1000
end

-- Where you are: map, x, y (0-100), or nil.
function WI.Here()
    local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return map end
    local x, y = pos.x, pos.y
    if pos.GetXY then x, y = pos:GetXY() end
    x, y = Plain(x), Plain(y)
    if type(x) ~= "number" or type(y) ~= "number" then return map end
    return map, x * 100, y * 100
end

-- Point the arrow at a spot (map, x and y in 0-100). True when it could.
function WI.Point(map, x, y, label)
    if not (map and tonumber(x) and tonumber(y)) then return false end
    local n = E.Trip and E.Trip.Start and E.Trip:Start(label or L["Place"], { { map = map, x = x, y = y, label = label } }, "place") or 0
    if n > 0 then return true end
    if E.SetWaypoint then
        E:SetWaypoint({ action = "TRAVEL", zoneMapId = map, x = x, y = y, note = label }, true)
        return true
    end
    return false
end

-- Run another /ag command.
function WI.Run(word, rest)
    local c = E.slashCommands and E.slashCommands[word]
    if not c then return false end
    local ok, err = pcall(c.fn, rest or "", word)
    if not ok then E:ReportError("/ag " .. word, err) end
    return ok
end

-- Ask once for data that loads on demand (outside combat only).
function WI.NpcData(load)
    local R = E.ReferenceWorld
    if not R then return nil end
    if R.npcs then return R.npcs end
    if not load or (InCombatLockdown and InCombatLockdown()) then return nil end
    return R.Data and R:Data("npcs") or nil
end

local function Trim(text, max)
    text = tostring(text or "")
    if #text > max then text = text:sub(1, max - 3):gsub("%s+%S*$", "") .. "..." end
    return text
end
WI.Trim = Trim

---------------------------------------------------------------------------
-- Zones
---------------------------------------------------------------------------
-- Every zone the add-on knows: { [map] = name }.
function WI.ZoneNames()
    local out = {}
    local D = DJ()
    for map in pairs(D and D:KnownZones() or {}) do
        local n = D.ZoneName(map)
        if n then out[map] = n end
    end
    return out
end

-- Everything known about a zone, as lines. Pulls from every 6.0/7.0 feature
-- that has something to say; a feature that isn't loaded is left out.
function WI.ZoneCard(map)
    local lines = {}
    local name = WI.ZoneName(map)
    local ZL = E.ZoneLevels
    local low, high
    if ZL and ZL.Range then low, high = ZL:Range(map) end
    local cont = WI.Continent(map)
    local head = name
    if cont ~= 0 then head = ("%s (%s)"):format(name, WI.ZoneName(cont)) end
    if low then head = (L["%s, levels %s"]):format(head, ZL.Text(low, high)) end
    lines[#lines + 1] = head .. "."
    local P = E.Places
    if P then
        P:EnsureData()
        if P.notes[map] then lines[#lines + 1] = Trim(P.notes[map], 240) end
    end
    local AT = E.Atlas
    local z = AT and AT:Zone(map)
    if z and z.reported > 0 then lines[#lines + 1] = (L["Areas: %d of %d explored."]):format(z.explored, z.reported)
    elseif P and P.areas[map] then lines[#lines + 1] = (L["Areas: %d named."]):format(#P.areas[map]) end
    local ST = E.Settlements
    if ST then
        local towns = ST:ForMap(map)
        if #towns > 0 then
            local names = {}
            for i = 1, math.min(5, #towns) do names[#names + 1] = ST.Name(towns[i]) end
            if #towns > 5 then names[#names + 1] = (L["%d more"]):format(#towns - 5) end
            lines[#lines + 1] = (L["Towns: %s (/ag directory list)."]):format(table.concat(names, ", "))
        end
    end
    local bits = {}
    local R = E.Rares
    if R and R.InZone and WI.NpcData(false) then
        local list = R:InZone(map)
        if #list > 0 then
            local killed = 0
            for _, id in ipairs(list) do if R:Killed(id) then killed = killed + 1 end end
            bits[#bits + 1] = (L["%d rares (%d killed)"]):format(#list, killed)
        end
    end
    local MS = E.MapSecrets
    local secrets = MS and #MS:For(map) or 0
    if secrets > 0 then bits[#bits + 1] = (L["%d world secrets"]):format(secrets) end
    local EX = E.Expeditions
    local chests = EX and EX.ChestSpots and EX:ChestSpots()[map]
    if chests and #chests > 0 then bits[#bits + 1] = (L["%d chest spots"]):format(#chests) end
    if #bits > 0 then lines[#lines + 1] = (L["Finds: %s."]):format(table.concat(bits, ", ")) end
    local LO = E.Lore
    if LO and LO.Chains then
        local n, done = 0, 0
        for _, c in ipairs(LO:Chains()) do
            if c.map == map then
                n = n + 1
                if #c.quests > 0 and c.done >= #c.quests then done = done + 1 end
            end
        end
        if n > 0 then lines[#lines + 1] = (L["Story chains: %d (%d finished). /ag lore tells them."]):format(n, done) end
    end
    local RS = E.Resources
    if RS and RS.ZoneLine then
        local line = RS:ZoneLine(map)
        if line then lines[#lines + 1] = line end
    end
    local EN = E.Environment
    if EN and EN.ZoneLine then
        local line = EN:ZoneLine(map)
        if line then lines[#lines + 1] = line end
    end
    local PP = E.Passport
    if PP and PP.ZoneLine then
        local line = PP:ZoneLine(map)
        if line then lines[#lines + 1] = line end
    end
    return lines
end

E:RegisterKnowledgeProvider("zone", {
    search = function(query, limit)
        local out = {}
        for map, name in pairs(WI.ZoneNames()) do
            local s = WI.Match(name, query)
            if s then
                local ZL = E.ZoneLevels
                local low, high
                if ZL and ZL.Range then low, high = ZL:Range(map) end
                out[#out + 1] = { kind = "zone", id = map, title = name, score = s, map = map,
                    detail = low and (L["Zone, levels %s"]):format(ZL.Text(low, high)) or L["Zone"],
                    command = "/ag places " .. name }
            end
        end
        table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end; return a.title < b.title end)
        for i = #out, (limit or 20) + 1, -1 do out[i] = nil end
        return out
    end,
    inspect = function(id) return WI.ZoneCard(tonumber(id)) end,
})

---------------------------------------------------------------------------
-- Places: towns, named areas and world secrets
---------------------------------------------------------------------------
-- Keys: "town:<settlement key>", "area:<map>:<area>", "secret:<map>:<n>".
function WI.Place(id)
    local kind, rest = tostring(id or ""):match("^(%a+):(.+)$")
    if kind == "town" then
        local ST = E.Settlements
        local s = ST and ST:ByKey(rest)
        if s then return { kind = "town", name = ST.Name(s), map = s.map, x = s.x, y = s.y, town = s } end
    elseif kind == "area" then
        local map, area = rest:match("^(%d+):(%d+)$")
        map, area = tonumber(map), tonumber(area)
        local P = E.Places
        for _, a in ipairs(P and map and P.areas[map] or {}) do
            if a.area == area then return { kind = "area", name = a.name or tostring(area), map = map, x = a.x, y = a.y, area = a } end
        end
    elseif kind == "secret" then
        local map, n = rest:match("^(%d+):(%d+)$")
        map, n = tonumber(map), tonumber(n)
        local MS = E.MapSecrets
        local s = MS and map and MS:For(map)[n]
        if s then return { kind = "secret", name = s.name, map = map, x = s.x, y = s.y, note = s.note, secret = s } end
    end
    return nil
end

WI.PLACE_LABEL = { town = L["Town"], area = L["Area"], secret = L["World secret"] }

function WI.PlaceCard(id)
    local p = WI.Place(id)
    if not p then return nil end
    local lines = { (L["%s: %s in %s, at %.1f, %.1f."]):format(p.name, WI.PLACE_LABEL[p.kind] or p.kind, WI.ZoneName(p.map), p.x, p.y) }
    if p.kind == "town" then
        local ST = E.Settlements
        for _, l in ipairs(ST and ST.SummaryLines(p.town) or {}) do lines[#lines + 1] = l end
        lines[#lines + 1] = (L["/ag directory %s lists its services."]):format(p.name)
    elseif p.kind == "area" then
        local P = E.Places
        local seen = P and P:IsExplored(p.map, p.area)
        if seen ~= nil then lines[#lines + 1] = seen and L["You've explored it."] or L["You haven't explored it yet."] end
    elseif p.kind == "secret" then
        if p.note then lines[#lines + 1] = p.note end
        local D = DJ()
        if D and D:FoundSecret(p.map, p.secret) then lines[#lines + 1] = L["You've found it."] end
    end
    local PP = E.Passport
    if PP and PP.HasStamp and PP:HasStamp(id) then lines[#lines + 1] = L["Stamped in your passport."] end
    return lines, p
end

function WI.SearchPlaces(query, limit, all)
    local out = {}
    local match = WI.Match
    if all then match = function() return 0.5 end end
    local function Add(id, name, kind, map, s, x, y)
        out[#out + 1] = { kind = "place", id = id, title = name, score = s, map = map, x = x, y = y,
            detail = (L["%s in %s"]):format(WI.PLACE_LABEL[kind] or kind, WI.ZoneName(map)) }
    end
    local ST = E.Settlements
    for _, t in ipairs(ST and ST:All() or {}) do
        local name = ST.Name(t)
        local s = match(name, query)
        if s then Add("town:" .. t.key, name, "town", t.map, math.min(1, s + 0.05), t.x, t.y) end
    end
    local P = E.Places
    if P then
        P:EnsureData()
        for map, list in pairs(P.areas) do
            for _, a in ipairs(list) do
                local s = a.name and match(a.name, query)
                if s then Add(("area:%d:%d"):format(map, a.area), a.name, "area", map, s, a.x, a.y) end
            end
        end
    end
    local MS = E.MapSecrets
    for map, list in pairs(MS and MS.spots or {}) do
        for i, sp in ipairs(list) do
            local s = match(sp.name, query)
            if s then Add(("secret:%d:%d"):format(map, i), sp.name, "secret", map, s, sp.x, sp.y) end
        end
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end; return a.title < b.title end)
    for i = #out, (limit or 20) + 1, -1 do out[i] = nil end
    return out
end

E:RegisterKnowledgeProvider("place", {
    search = function(query, limit) return WI.SearchPlaces(query, limit) end,
    inspect = function(id) return (WI.PlaceCard(id)) end,
})

---------------------------------------------------------------------------
-- 9.0 (9222): filters for places by category, side and evidence
---------------------------------------------------------------------------
-- /ag places type:town side:friendly seen:no goldshire
--   type:     town, area, secret (several with commas)
--   side:     friendly (open to your side), hostile (only the other side's)
--   seen:     yes (you have a record: a stamp, the game says explored, the
--             journal has it), no (only the data has it), unknown (the
--             game can't report it)
WI.FILTER_KEYS = { type = "category", kind = "category", side = "access", access = "access", seen = "evidence", evidence = "evidence" }
WI.FILTER_WORDS = {
    category = { town = "town", towns = "town", area = "area", areas = "area", secret = "secret", secrets = "secret" },
    access = { friendly = "friendly", open = "friendly", mine = "friendly", hostile = "hostile", enemy = "hostile", closed = "hostile" },
    evidence = { yes = "observed", seen = "observed", observed = "observed", visited = "observed",
        no = "documented", documented = "documented", unseen = "documented", unknown = "unknown" },
}
WI.FACET_LABEL = { observed = L["seen by you"], documented = L["from the data only"], unknown = L["the game can't report it"],
    friendly = L["open to your side"], hostile = L["not open to your side"] }

-- query -> words, filters ({ category = set, access = set, evidence = set }
-- or nil when there are none), bad tokens. Pure.
function WI.ParsePlaceFilters(query)
    local SQ = E.SearchSyntax
    local tokens = {}
    if SQ and SQ.Tokens then tokens = SQ.Tokens(query) else for w in tostring(query or ""):gmatch("%S+") do tokens[#tokens + 1] = w end end
    local words, filters, bad = {}, nil, {}
    for _, tok in ipairs(tokens) do
        local k, v = tok:match("^(%a+):(.*)$")
        local facet = k and WI.FILTER_KEYS[k:lower()]
        if facet and v ~= "" then
            local set = {}
            for w in v:lower():gmatch("[^,]+") do
                local m = WI.FILTER_WORDS[facet][WI.Norm(w)]
                if m then set[m] = true else bad[#bad + 1] = tok end
            end
            if next(set) then
                filters = filters or {}
                filters[facet] = filters[facet] or {}
                for m in pairs(set) do filters[facet][m] = true end
            end
        else
            words[#words + 1] = tok
        end
    end
    return table.concat(words, " "), filters, bad
end

-- A place's facets: { category, access, evidence }.
function WI.PlaceFacets(id)
    local p = WI.Place(id)
    if not p then return nil end
    local f = { category = p.kind, access = "friendly", evidence = "documented" }
    local PP = E.Passport
    local stamped = PP and PP.HasStamp and PP:HasStamp(id)
    if p.kind == "town" then
        local ST = E.Settlements
        if ST and not ST.Friendly(p.town, WI.Side()) then f.access = "hostile" end
        if stamped then f.evidence = "observed" end
    elseif p.kind == "area" then
        local P = E.Places
        local seen = P and P:IsExplored(p.map, p.area)
        if seen == true or stamped then f.evidence = "observed" elseif seen == nil then f.evidence = "unknown" end
    elseif p.kind == "secret" then
        local D = DJ()
        if stamped or (D and D:FoundSecret(p.map, p.secret)) then f.evidence = "observed" end
    end
    return f
end

function WI.FacetsMatch(f, filters)
    if not f then return false end
    for facet, set in pairs(filters or {}) do
        if not set[f[facet]] then return false end
    end
    return true
end

-- The places matching words and filters, best first, at most `limit`.
function WI.FilteredPlaces(words, filters, limit)
    local list = WI.SearchPlaces(words, 5000, WI.Norm(words) == "")
    local out = {}
    for _, r in ipairs(list) do
        local f = WI.PlaceFacets(r.id)
        if WI.FacetsMatch(f, filters) then
            r.facets = f
            r.detail = ("%s; %s"):format(r.detail or "", WI.FACET_LABEL[f.evidence] or f.evidence)
            if f.access == "hostile" then r.detail = r.detail .. "; " .. WI.FACET_LABEL.hostile end
            out[#out + 1] = r
            if #out >= (limit or WI.SEARCH_LIMIT) then break end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- NPCs (the NPC data: AetherGuide_NPC)
---------------------------------------------------------------------------
function WI.NpcCard(id)
    id = tonumber(id)
    local npcs = WI.NpcData(true)
    local n = npcs and id and npcs[id]
    if not n then return nil end
    local lvl = (n.minLevel == n.maxLevel) and tostring(n.minLevel) or ("%s-%s"):format(tostring(n.minLevel), tostring(n.maxLevel))
    local what = {}
    if n.elite then what[#what + 1] = L["elite"] end
    if n.rare then what[#what + 1] = L["rare"] end
    local head = (L["%s, level %s"]):format(n.name, lvl)
    if type(n.subName) == "string" and n.subName ~= "" then head = ("%s <%s>"):format(head, n.subName) end
    if #what > 0 then head = head .. ", " .. table.concat(what, ", ") end
    local lines = { head .. "." }
    local f = tostring(n.friendlyToFaction or "")
    if f:find("A", 1, true) and f:find("H", 1, true) then lines[#lines + 1] = L["Friendly to both sides."]
    elseif f:find("A", 1, true) then lines[#lines + 1] = L["Friendly to the Alliance."]
    elseif f:find("H", 1, true) then lines[#lines + 1] = L["Friendly to the Horde."] end
    local zones, order = {}, {}
    for m in (n.spawns or ""):gmatch("(%d+),[%d.]+,[%d.]+") do
        m = tonumber(m)
        if not zones[m] then zones[m] = 0; order[#order + 1] = m end
        zones[m] = zones[m] + 1
    end
    if #order > 0 then
        local names = {}
        for i = 1, math.min(4, #order) do
            local m = order[i]
            names[#names + 1] = zones[m] == 1 and WI.ZoneName(m) or (L["%s (%d spots)"]):format(WI.ZoneName(m), zones[m])
        end
        if #order > 4 then names[#names + 1] = (L["%d more"]):format(#order - 4) end
        lines[#lines + 1] = (L["Where: %s."]):format(table.concat(names, ", "))
    else
        lines[#lines + 1] = L["Where: no spawn spot in the data."]
    end
    local starts, ends = #(n.questStarts or {}), #(n.questEnds or {})
    if starts + ends > 0 then lines[#lines + 1] = (L["Quests: gives %d, takes %d."]):format(starts, ends) end
    lines[#lines + 1] = L["From the reference NPC data; spots are where it can be, not where it is now."]
    return lines, n
end

-- The first spawn spot: map, x, y.
function WI.NpcPoint(n, preferMap)
    local first
    for m, x, y in ((n and n.spawns) or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
        m, x, y = tonumber(m), tonumber(x), tonumber(y)
        if not first then first = { m, x, y } end
        if preferMap and m == preferMap then return m, x, y end
    end
    if first then return first[1], first[2], first[3] end
end

E:RegisterKnowledgeProvider("npc", {
    search = function(query, limit)
        local npcs = WI.NpcData(true)
        if not npcs or #query < 3 then return {} end
        local out, seen, looked = {}, {}, 0
        for id, n in pairs(npcs) do
            looked = looked + 1
            if looked > WI.NPC_SCAN then break end
            local s = type(n) == "table" and n.spawns ~= "" and WI.Match(n.name, query)
            if s and not seen[n.name] then
                seen[n.name] = true
                local m = WI.NpcPoint(n)
                out[#out + 1] = { kind = "npc", id = id, title = n.name, score = s * 0.95, map = m,
                    detail = (n.subName and n.subName ~= "") and ("<" .. n.subName .. ">") or L["NPC"],
                    command = "/ag world npc " .. id }
            end
        end
        table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end; return a.title < b.title end)
        for i = #out, (limit or 20) + 1, -1 do out[i] = nil end
        return out
    end,
    inspect = function(id) return (WI.NpcCard(id)) end,
}, { replace = true }) -- richer than the Knowledge Center's own "npc" search (cards, spawns), which it replaces

---------------------------------------------------------------------------
-- Factions: the game's own reputation list (only the ones you've met).
-- Registered only when no other feature offers factions.
---------------------------------------------------------------------------
function WI.Factions()
    local out = {}
    if not (GetNumFactions and GetFactionInfo) then return out end
    local n = Plain(GetNumFactions()) or 0
    for i = 1, n do
        local name, _, standing, _, _, _, _, _, isHeader, _, _, _, _, id = GetFactionInfo(i)
        name, isHeader = Plain(name), Plain(isHeader)
        if type(name) == "string" and not isHeader then
            out[#out + 1] = { name = name, standing = Plain(standing), id = Plain(id) }
        end
    end
    return out
end

local factionProvider = {
    search = function(query, limit)
        local out = {}
        for _, f in ipairs(WI.Factions()) do
            local s = WI.Match(f.name, query)
            if s then
                local RP = E.RepProgress
                local standing = RP and RP.NAMES and RP.NAMES[f.standing or 0]
                out[#out + 1] = { kind = "faction", id = f.name, title = f.name, score = s,
                    detail = standing and (L["Faction, %s"]):format(standing) or L["Faction"] }
            end
        end
        return out
    end,
    inspect = function(id)
        for _, f in ipairs(WI.Factions()) do
            if f.name == id then
                local RP = E.RepProgress
                local standing = RP and RP.NAMES and RP.NAMES[f.standing or 0] or "?"
                return { (L["%s: you're %s with them."]):format(f.name, standing) }
            end
        end
    end,
}
if not (E.Ascension and E.Ascension.providers and E.Ascension.providers.faction) then
    E:RegisterKnowledgeProvider("faction", factionProvider)
end

---------------------------------------------------------------------------
-- /ag places
---------------------------------------------------------------------------
WI.KINDS = { zone = true, place = true, npc = true, faction = true, worldevent = true, gathering = true }
WI.KIND_LABEL = { zone = L["Zone"], place = L["Place"], npc = L["NPC"], faction = L["Faction"],
    worldevent = L["World event"], gathering = L["Gathering"] }

-- Where a result is: map, x, y (towns, places, NPCs and zones).
function WI.ResultPoint(r)
    if r.kind == "place" then
        local p = WI.Place(r.id)
        if p then return p.map, p.x, p.y, p.name end
    elseif r.kind == "npc" then
        local npcs = WI.NpcData(true)
        local here = WI.Here()
        local m, x, y = WI.NpcPoint(npcs and npcs[tonumber(r.id)], here)
        if m then return m, x, y, r.title end
    elseif r.kind == "zone" then
        return tonumber(r.id), 50, 50, r.title
    end
end

function WI:Search(text)
    local list = E:KnowledgeSearch(text, WI.SEARCH_LIMIT, WI.KINDS)
    self.last = list
    return list
end

E:RegisterSlash("places", function(rest)
    rest = tostring(rest or "")
    local word, arg = rest:lower():match("^%s*(%S*)%s*(.-)%s*$")
    if word == "" then
        E:Print(L["Name a zone, town, place, faction or NPC: /ag places <name>. Then /ag places <n> for one in full."])
        return
    end
    -- 9.0: /ag places alias|index|find (WorldIndex.lua, 9227 and 9230).
    if E.WorldIndex and E.WorldIndex.Command(word, rest:match("^%s*%S+%s*(.-)%s*$") or "") then return end
    if word == "go" then
        local r = WI.last and WI.last[tonumber(arg) or 0]
        if not r then E:Print(L["No result with that number. Search first: /ag places <name>."]); return end
        local m, x, y, label = WI.ResultPoint(r)
        if m and WI.Point(m, x, y, label) then
            E:Print((L["The arrow points at %s in %s. /ag trip stop ends it."]):format(label or r.title, WI.ZoneName(m)))
        else
            E:Print(L["That one has no spot to point at."])
        end
        return
    end
    local n = tonumber(word)
    if n and arg == "" then
        local r = WI.last and WI.last[n]
        if not r then E:Print(L["No result with that number. Search first: /ag places <name>."]); return end
        local lines = E:KnowledgeInspect(r.kind, r.id)
        if not lines or #lines == 0 then E:Print(r.title .. (r.detail and (" - " .. r.detail) or "")); return end
        E:Print(lines[1])
        for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
        if WI.ResultPoint(r) then AetherGuide.Out("  " .. (L["/ag places go %d points the arrow there."]):format(n)) end
        return
    end
    local words, filters = WI.ParsePlaceFilters(rest)
    local list
    if filters then
        list = WI.FilteredPlaces(words, filters, WI.SEARCH_LIMIT)
        WI.last = list
        if #list == 0 then E:Print(L["No place matches those filters."]); return end
    else
        list = WI:Search(rest)
    end
    if #list == 0 then E:Print((L["Nothing known by the name %s."]):format(WI.Trim(rest, 40))); return end
    E:Print((L["Found for %s (/ag places <n> for one in full):"]):format(WI.Trim(rest, 40)))
    for i, r in ipairs(list) do
        AetherGuide.Out(("  %d. %s - %s%s"):format(i, r.title, WI.KIND_LABEL[r.kind] or r.kind, r.detail and (", " .. r.detail) or ""))
    end
end, L["the world encyclopedia: search zones, towns, places, factions and NPCs by name"])
