-- AetherGuide/WorldIndex.lua
-- 9.0 world exploration: the location alias directory (9227) and the
-- offline world atlas index (9230). Builds on WorldBook.lua (names and
-- matching), Places.lua (areas and notes), MapSecrets.lua, Settlements.lua
-- and Discovery.lua (finding a zone by name).
--
-- Aliases: other names for a place - another language's name, an old name,
-- a short form - each tied to a stable id: a map id for a zone, a place id
-- ("area:<map>:<area>", "town:<key>", "secret:<map>:<n>") for the rest.
-- Packs give them (AetherGuide:RegisterLocationAliases); the names the
-- data already has (areas, towns, secrets, zones) count too. A name tied
-- to two different ids is ambiguous and is never picked for you.
--   /ag places alias <name>   what a name stands for
--
-- The index: every place the add-on's data knows for the maps it supports,
-- with its words, gathered once into one searchable table with a version
-- (format and a signature of the data it was built from). Searching it asks
-- the game for nothing; it is built again when the data changes.
--   /ag places index          its version and what it holds
--   /ag places find <words>   search it
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local WX = {}
E.WorldIndex = WX

WX.FORMAT = 1
WX.MAX_ALIASES = 4000
WX.SEARCH_LIMIT = 12

local function WI() return E.World end

---------------------------------------------------------------------------
-- 9227: aliases
---------------------------------------------------------------------------
-- Names compare in lower case, with punctuation as spaces. Pure.
function WX.Norm(s)
    s = tostring(s or ""):lower():gsub("[%p%c]", " "):gsub("%s+", " ")
    return (s:gsub("^ ", ""):gsub(" $", ""))
end

WX.aliases = {}   -- [norm] = { { kind = "zone"|"place", id }, ... }
WX.aliasCount = 0

local function ValidTarget(kind, id)
    if kind == "zone" then return type(id) == "number" and id > 0 and id == math.floor(id) end
    if kind == "place" then return type(id) == "string" and (id:match("^area:%d+:%d+$") or id:match("^secret:%d+:%d+$") or id:match("^town:%d+:%d+$")) ~= nil end
    return false
end

-- Tie a name to an id. Returns true when it was added.
function WX.AddAlias(name, kind, id, from)
    local n = WX.Norm(name)
    if n == "" or #n > 80 or not ValidTarget(kind, id) then return false end
    local list = WX.aliases[n]
    if not list then
        if WX.aliasCount >= WX.MAX_ALIASES then return false end
        list = {}
        WX.aliases[n] = list
        WX.aliasCount = WX.aliasCount + 1
    end
    for _, t in ipairs(list) do if t.kind == kind and t.id == id then return false end end
    list[#list + 1] = { kind = kind, id = id, from = from }
    WX.cache = nil
    return true
end

-- t = { { name = "...", map = 1453 } or { name = "...", place = "area:1429:87" } }
-- or { ["name"] = mapId }. Returns how many were added.
function AetherGuide:RegisterLocationAliases(t)
    if type(t) ~= "table" then return 0 end
    local n = 0
    for k, v in pairs(t) do
        if type(k) == "string" and type(v) == "number" then
            if WX.AddAlias(k, "zone", v, "pack") then n = n + 1 end
        elseif type(v) == "table" and type(v.name) == "string" then
            if v.map and WX.AddAlias(v.name, "zone", tonumber(v.map), "pack") then n = n + 1
            elseif v.place and WX.AddAlias(v.name, "place", tostring(v.place), "pack") then n = n + 1 end
        end
    end
    return n
end

-- What a name stands for: { { kind, id, from } } from the aliases and the
-- names the data has. Several different ids: ambiguous.
function WX.Resolve(name)
    local n = WX.Norm(name)
    local out, seen = {}, {}
    local function Add(kind, id, from)
        local key = kind .. ":" .. tostring(id)
        if not seen[key] then seen[key] = true; out[#out + 1] = { kind = kind, id = id, from = from } end
    end
    for _, t in ipairs(WX.aliases[n] or {}) do Add(t.kind, t.id, t.from) end
    local idx = WX:Index()
    for _, i in ipairs(idx and idx.byName[n] or {}) do
        local e = idx.entries[i]
        Add(e.kind == "zone" and "zone" or "place", e.kind == "zone" and e.map or e.id, "data")
    end
    return out
end

-- The one zone a name stands for, or nil (none, or ambiguous).
function WX.ZoneFor(name)
    local zone
    for _, t in ipairs(WX.Resolve(name)) do
        local map = t.kind == "zone" and t.id or nil
        if t.kind == "place" then map = tonumber(tostring(t.id):match("^%a+:(%d+):")) end
        if t.kind == "zone" then
            if zone and zone ~= map then return nil end
            zone = map
        end
    end
    return zone
end

-- Finding a zone by name tries the aliases first (an alias is a whole name).
local D = E.Discovery
if D and D.FindZone then
    local find = D.FindZone
    function D:FindZone(text)
        local map = WX.ZoneFor(text)
        if map then return map end
        return find(self, text)
    end
end

---------------------------------------------------------------------------
-- 9230: the offline index
---------------------------------------------------------------------------
local function Adler(a, b, s)
    for i = 1, #s do a = (a + s:byte(i)) % 65521; b = (b + a) % 65521 end
    return a, b
end

-- The sources the index is built from, gathered: { zones, areas, secrets, towns }.
local function Gather()
    local P, MS, ST = E.Places, E.MapSecrets, E.Settlements
    if P and P.EnsureData then pcall(P.EnsureData, P) end
    local g = { zones = {}, areas = {}, secrets = {}, towns = {} }
    local maps = {}
    for map in pairs(P and P.areas or {}) do maps[map] = true end
    for map in pairs(P and P.notes or {}) do maps[map] = true end
    for map in pairs(MS and MS.spots or {}) do maps[map] = true end
    local ids = {}
    for map in pairs(maps) do ids[#ids + 1] = map end
    table.sort(ids)
    g.maps = ids
    for _, map in ipairs(ids) do
        for _, a in ipairs(P and P.areas[map] or {}) do g.areas[#g.areas + 1] = { map = map, a = a } end
        for i, s in ipairs(MS and MS.spots[map] or {}) do g.secrets[#g.secrets + 1] = { map = map, i = i, s = s } end
    end
    local R = E.ReferenceWorld
    if ST and R and R.services then
        local ok, all = pcall(ST.All, ST)
        for _, t in ipairs(ok and all or {}) do g.towns[#g.towns + 1] = t end
    end
    return g
end

-- The data's signature: counts and a checksum of every name and id. Pure on a gather.
function WX.Signature(g)
    local a, b = 1, 0
    for _, map in ipairs(g.maps) do a, b = Adler(a, b, tostring(map) .. ";") end
    for _, r in ipairs(g.areas) do a, b = Adler(a, b, ("%d:%d:%s;"):format(r.map, r.a.area, tostring(r.a.name))) end
    for _, r in ipairs(g.secrets) do a, b = Adler(a, b, ("%d:%d:%s;"):format(r.map, r.i, tostring(r.s.name))) end
    for _, t in ipairs(g.towns) do a, b = Adler(a, b, tostring(t.key) .. ":" .. tostring(t.name) .. ";") end
    for n, list in pairs(WX.aliases) do a, b = (a + #n * 7 + #list) % 65521, (b + #n) % 65521 end
    return ("%d-%d-%d-%d-%04x%04x"):format(#g.maps, #g.areas, #g.secrets, #g.towns, b, a)
end

local function Words(text)
    local out = {}
    for w in WX.Norm(text):gmatch("%S+") do out[#out + 1] = w end
    return out
end

-- Build the index from a gather. Pure apart from zone names (asked here,
-- at build time, never when searching).
function WX.Build(g, zoneName)
    zoneName = zoneName or function(map) return WI() and WI().ZoneName(map) or ("#" .. map) end
    local idx = { format = WX.FORMAT, signature = WX.Signature(g), entries = {}, terms = {}, byName = {}, maps = {} }
    idx.version = ("%d.%s"):format(idx.format, idx.signature)
    local function Add(e)
        idx.entries[#idx.entries + 1] = e
        local i = #idx.entries
        local n = WX.Norm(e.name)
        idx.byName[n] = idx.byName[n] or {}
        table.insert(idx.byName[n], i)
        for _, w in ipairs(Words(e.name)) do
            idx.terms[w] = idx.terms[w] or {}
            local t = idx.terms[w]
            if t[#t] ~= i then t[#t + 1] = i end
        end
        local m = idx.maps[e.map]
        if m then m[e.kind] = (m[e.kind] or 0) + 1 end
    end
    for _, map in ipairs(g.maps) do
        local name = zoneName(map)
        idx.maps[map] = { name = name }
        Add({ kind = "zone", id = "zone:" .. map, map = map, name = name, x = 50, y = 50 })
    end
    for _, r in ipairs(g.areas) do
        if r.a.name then Add({ kind = "area", id = ("area:%d:%d"):format(r.map, r.a.area), map = r.map, name = r.a.name, x = r.a.x, y = r.a.y }) end
    end
    for _, r in ipairs(g.secrets) do
        Add({ kind = "secret", id = ("secret:%d:%d"):format(r.map, r.i), map = r.map, name = r.s.name, x = r.s.x, y = r.s.y })
    end
    for _, t in ipairs(g.towns) do
        if not idx.maps[t.map] then idx.maps[t.map] = { name = zoneName(t.map) } end
        local ST = E.Settlements
        Add({ kind = "town", id = "town:" .. t.key, map = t.map, name = ST and ST.Name(t) or t.name or t.key, x = t.x, y = t.y })
    end
    -- Alias words find their targets too.
    for n, list in pairs(WX.aliases) do
        for _, t in ipairs(list) do
            for _, w in ipairs(Words(n)) do
                idx.aliasTerms = idx.aliasTerms or {}
                idx.aliasTerms[w] = idx.aliasTerms[w] or {}
                table.insert(idx.aliasTerms[w], t)
            end
        end
    end
    return idx
end

-- The index, built again only when the data's signature changed.
function WX:Index(fresh)
    local g = Gather()
    local sig = WX.Signature(g)
    if not fresh and self.cache and self.cache.signature == sig then return self.cache end
    self.cache = WX.Build(g)
    return self.cache
end

-- Search the index: every word must start a word of the name (or of an
-- alias of it). Asks the game for nothing. Returns entries, best first.
function WX.SearchIndex(idx, text, limit)
    local words = Words(text)
    if #words == 0 or not idx then return {} end
    local hits
    for _, w in ipairs(words) do
        local set = {}
        for term, list in pairs(idx.terms) do
            if term:sub(1, #w) == w then for _, i in ipairs(list) do set[i] = (set[i] or 0) + (term == w and 2 or 1) end end
        end
        for term, list in pairs(idx.aliasTerms or {}) do
            if term:sub(1, #w) == w then
                for _, t in ipairs(list) do
                    local id = t.kind == "zone" and ("zone:" .. t.id) or t.id
                    for i, e in ipairs(idx.entries) do if e.id == id then set[i] = (set[i] or 0) + 2 end end
                end
            end
        end
        if not hits then hits = set
        else
            for i in pairs(hits) do if set[i] then hits[i] = hits[i] + set[i] else hits[i] = nil end end
        end
    end
    local out = {}
    for i, score in pairs(hits or {}) do out[#out + 1] = { e = idx.entries[i], score = score } end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.e.name ~= b.e.name then return a.e.name < b.e.name end
        return a.e.id < b.e.id
    end)
    local list = {}
    for i = 1, math.min(limit or WX.SEARCH_LIMIT, #out) do list[i] = out[i].e end
    return list
end

function WX:Find(text, limit) return WX.SearchIndex(self:Index(), text, limit) end

-- A summary: version, counts by kind, maps.
function WX:Summary()
    local idx = self:Index()
    local counts, maps = { zone = 0, area = 0, secret = 0, town = 0 }, 0
    for _, e in ipairs(idx.entries) do counts[e.kind] = (counts[e.kind] or 0) + 1 end
    for _ in pairs(idx.maps) do maps = maps + 1 end
    return { version = idx.version, maps = maps, counts = counts, aliases = WX.aliasCount }
end

WX.KIND_LABEL = { zone = L["Zone"], area = L["Area"], secret = L["World secret"], town = L["Town"] }

-- /ag places alias|index|find: WorldBook's /ag places hands these words here.
function WX.Command(word, arg)
    if word == "index" then
        local s = WX:Summary()
        E:Print((L["World index %s: %d maps, %d zones, %d areas, %d towns, %d world secrets, %d other names. Built from the add-on's data; searching it asks the game for nothing."]):format(
            s.version, s.maps, s.counts.zone, s.counts.area, s.counts.town, s.counts.secret, s.aliases))
        return true
    elseif word == "find" then
        local list = WX:Find(arg)
        if #list == 0 then E:Print(L["Nothing in the world index by that name."]); return true end
        E:Print((L["In the world index (%s):"]):format(WX:Index().version))
        for i, e in ipairs(list) do
            AetherGuide.Out(("  %d. %s - %s, %s (%.0f, %.0f)"):format(i, e.name, WX.KIND_LABEL[e.kind] or e.kind,
                WX:Index().maps[e.map] and WX:Index().maps[e.map].name or ("#" .. e.map), e.x or 0, e.y or 0))
        end
        return true
    elseif word == "alias" then
        local list = WX.Resolve(arg)
        if #list == 0 then E:Print(L["No place goes by that name."]); return true end
        if #list > 1 then E:Print((L["%s could mean %d places, so it isn't picked for you:"]):format(arg, #list))
        else E:Print((L["%s stands for:"]):format(arg)) end
        for _, t in ipairs(list) do
            local text
            if t.kind == "zone" then text = (L["the zone %s (map %d)"]):format(WI().ZoneName(t.id), t.id)
            else
                local p = WI().Place(t.id)
                text = p and (L["%s in %s (%s)"]):format(p.name, WI().ZoneName(p.map), t.id) or t.id
            end
            AetherGuide.Out("  " .. text)
        end
        return true
    end
    return false
end
