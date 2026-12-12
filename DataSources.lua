-- AetherGuide/DataSources.lua
-- 8.0 phase 24 (8231, 8233): every place the add-on already knows a quest, an
-- NPC, an item, an object, a spell or a spot from, registered as an entity
-- source of the shared data layer (DataLayer.lua), and the relationships
-- between them, so the rest of 8.0 asks one question: E:Entity(kind, id).
--
-- Sources (trust in brackets; the most trusted value of a field wins):
--   routes        the loaded guides' steps (0.9): where each quest is taken
--                 and handed in, objects and items steps name, the spots of
--                 flight, inn and trainer steps ("place"), the zones used.
--                 Your own routes are not reference data and are left out.
--   questnames    the shipped quest names and levels (0.8).
--   npcdata       the NPC reference module, when it's loaded (0.6): names,
--                 levels, where unique NPCs stand, who gives and takes which
--                 quest.
--   pointref      the reviewed giver and hand-in spots (0.6).
--   rewards       the reward candidates (0.5).
--   dungeons      the Dungeons and classes pack: bosses and their loot (0.7).
--   professions   the Professions pack: recipes, recipe items, vendors (0.7).
--   verification  hand-in spots the game returned to /ag verifyquest (0.9).
--   game          the game itself, asked at run time (1): names of quests,
--                 items, spells and zones. Answers are kept for the session.
--   seen          where you met NPCs and who gave or took which quest
--                 (0.5). Off until you turn on "Learn where NPCs stand";
--                 kept on this computer, at most DS.SEEN_CAP spots.
--
-- Relationships: E:EntityLinks(kind, id) lists { kind, id, rel } for one
-- entity: a quest's giver and hand-in NPCs, its items, objects, zone and the
-- quests before it; an NPC's quests and loot; an item's quests, droppers,
-- sellers and recipe; a zone's quests.
--
-- Data profiles (8233): records say which client they apply to (source.build
-- or a record's build: "forever", a list, or "any"). The client's
-- interface number picks the profile (E:DataProfile()); data for another
-- profile is left out. E:RegisterDataProfile adds one.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local DS = E.DataSources or {}
E.DataSources = DS
local Leg = E.DataLayer
if not Leg then return end

DS.SEEN_CAP = 400
DS.TRUST = { routes = 0.9, questnames = 0.8, npcdata = 0.6, pointref = 0.6, rewards = 0.5, dungeons = 0.7,
             professions = 0.7, verification = 0.9, game = 1, seen = 0.5 }
DS.NEAR = 3          -- map units: spots of one kind this close are one place
DS.PLACE_ACTIONS = { FLY = true, HEARTH = true, TRAIN = true }
DS.GAME_CACHE_MAX = 3000

local function Plain(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function Round(v) return math.floor((tonumber(v) or 0) * 10 + 0.5) / 10 end

---------------------------------------------------------------------------
-- Data profiles (8233)
---------------------------------------------------------------------------
DS.PROFILES = {
    -- AetherGuide is for WoW: Forever only.
    { id = "forever", label = "WoW: Forever", min = 16000, max = 16999 },
}

function E:RegisterDataProfile(def)
    if type(def) ~= "table" or type(def.id) ~= "string" then return false end
    for i, p in ipairs(DS.PROFILES) do
        if p.id == def.id then DS.PROFILES[i] = def; DS.profile = nil; return true end
    end
    DS.PROFILES[#DS.PROFILES + 1] = def
    DS.profile = nil
    return true
end

function DS.Interface()
    if not GetBuildInfo then return nil end
    local ok, _, build, _, iface = pcall(GetBuildInfo)
    if not ok then return nil end
    return tonumber(iface), build
end

-- The profile for this client: { id, label, interface }. An interface no
-- profile covers gets its own ("build-NNNNN") so nothing is mixed up.
function E:DataProfile()
    if DS.profile then return DS.profile end
    local iface, build = DS.Interface()
    local pick
    for _, p in ipairs(DS.PROFILES) do
        if iface and p.min and p.max and iface >= p.min and iface <= p.max then pick = p; break end
    end
    if pick then
        DS.profile = { id = pick.id, label = pick.label, interface = iface, build = build }
    elseif iface then
        DS.profile = { id = "build-" .. iface, label = L["This game version"], interface = iface, build = build }
    else
        DS.profile = { id = "any", label = L["Any game version"] }
    end
    return DS.profile
end

-- Pick a profile by hand (the studio's "data profile <id>"); nil goes back
-- to the client's own.
function E:SetDataProfile(id)
    DS.profile = nil
    if id then
        for _, p in ipairs(DS.PROFILES) do
            if p.id == id then DS.profile = { id = p.id, label = p.label, manual = true } end
        end
        if not DS.profile then return false end
    end
    local prof = E:DataProfile()
    Leg.profile = prof.id ~= "any" and prof.id or nil
    E:ForgetEntities()
    return true
end

---------------------------------------------------------------------------
-- Datasets (9015): where each source's data comes from, its version, what it
-- covers and its licence, as docs/DATA_SOURCES.md lists them. A source whose
-- dataset lacks one of these, or is for another client, is quarantined
-- (DataLayer.lua). Runtime sources (the game, your own checks and sightings)
-- name the client as their dataset.
---------------------------------------------------------------------------
local function ClientBuild()
    local iface, build = DS.Interface()
    if not iface then return nil end
    return ("interface %d, build %s"):format(iface, tostring(build or "?"))
end
-- A pack's version, from the pack itself (its module or add-on Version).
local function PackVersion(name)
    return function()
        local A = E.AddOns or C_AddOns
        local v = A and A.GetAddOnMetadata and A.GetAddOnMetadata(name, "Version")
        v = Plain(v)
        if type(v) ~= "string" or v == "" or v:find("@", 1, true) then
            for id, meta in pairs(E.GetPacks and E:GetPacks() or {}) do
                if type(meta) == "table" and tostring(id):find(name:gsub("^AetherGuide_", ""), 1, true) and meta.version then
                    return tostring(meta.version)
                end
            end
            return "installed pack " .. name
        end
        return v
    end
end
local function EngineVersion() return "AetherGuide " .. tostring(E.PRODUCT_VERSION or E.VERSION or "this release") end

DS.DATASETS = {
    aetherguide = { source = "AetherGuide (own work): the guides and the route packs", version = EngineVersion,
        scope = "Quest pickup and hand-in spots, objects, items, flight, inn and trainer spots the loaded guides use",
        licence = "MIT (LICENSE); route packs: their THIRD_PARTY_NOTICES.txt", build = "forever" },
    questnames = { source = "QuestieDB data/Forever and WoW: Forever game data",
        version = "AetherGuide_QuestNames (campaign tools/quest_names.py)", scope = "Quest names and levels",
        licence = "MIT (engine LICENSE); names from the game", build = "forever" },
    questiedb = { source = "QuestieDB data/Forever (https://github.com/Questie/QuestieDB)",
        version = "foreverNpcDB.lua blob 7940d463751b2e0ecffed4f63a7f75c807140e1e",
        scope = "NPC names, levels and spawns, who gives and takes each quest, quest facts",
        licence = "GPL-3.0 (LICENSE-GPL-3.txt); used with the Questie team's permission", build = "forever" },
    pointref = { source = "forever-xp gamedata/quests.json and QuestieDB data/Forever",
        version = "forever-xp blob 1fcb6684dd1cecfea439a421f5537f0a0c4de5b9", scope = "Reviewed quest giver and hand-in spots",
        licence = "MIT (engine LICENSE); used with permission", build = "forever" },
    foreverxp = { source = "forever-xp gamedata/quests.json (https://github.com/Jweyant/forever-xp)",
        version = "blob 1fcb6684dd1cecfea439a421f5537f0a0c4de5b9", scope = "Quest rewards and reward candidates",
        licence = "GPL-3.0 (AetherGuide_Rewards/LICENSE-GPL-3.txt); used with permission", build = "forever" },
    dungeonspack = { source = "AetherGuide Dungeons and classes pack", version = PackVersion("AetherGuide_DungeonsAndClasses"),
        scope = "Dungeon bosses, their loot and item levels",
        licence = "AetherGuide pack; third-party data per the pack's THIRD_PARTY_NOTICES.txt", build = "forever" },
    professionspack = { source = "AetherGuide Professions pack", version = PackVersion("AetherGuide_Professions"),
        scope = "Recipes, recipe items, trainers and vendors",
        licence = "AetherGuide pack; third-party data per the pack's THIRD_PARTY_NOTICES.txt", build = "forever" },
    routepacks = { source = "AetherGuide route packs (RouteData.questXP)", version = EngineVersion,
        scope = "Experience each quest gives", licence = "Route packs: their THIRD_PARTY_NOTICES.txt", build = "forever" },
    client = { source = "The WoW: Forever client, asked while you play", version = function() return ClientBuild() end,
        scope = "Names of quests, items, spells and zones; spots your own checks and sightings saw",
        licence = "Game data, names and spots only, kept on this computer", build = "forever" },
}
DS.SOURCE_DATASET = { routes = "aetherguide", questnames = "questnames", npcdata = "questiedb", pointref = "pointref",
    rewards = "foreverxp", dungeons = "dungeonspack", professions = "professionspack", verification = "client",
    game = "client", seen = "client", routeXP = "routepacks" }

for id, d in pairs(DS.DATASETS) do E:RegisterDataset(id, d) end
for sid, did in pairs(DS.SOURCE_DATASET) do Leg.sourceDataset[sid] = did end

-- Every dataset and the sources that use it: { { id, source, version, scope,
-- licence, build, sources = {...}, quarantined = reason or nil } }, and the
-- quarantined sources.
function E:DataProvenance()
    local q = {}
    for _, row in ipairs(E:QuarantinedSources()) do q[row.source] = row end
    local by = {}
    for _, sid in ipairs(E:EntitySources()) do
        local did = Leg.sources[sid].dataset or Leg.sourceDataset[sid] or ""
        by[did] = by[did] or {}
        table.insert(by[did], sid)
    end
    local out = {}
    for _, id in ipairs(DS.SortedKeys and DS.SortedKeys(Leg.datasets) or {}) do
        local d = Leg.datasets[id]
        local row = { id = id, sources = by[id] or {} }
        for _, f in ipairs(Leg.PROVENANCE) do row[f] = Leg.DatasetField(d, f) end
        row.build = d.build
        for _, sid in ipairs(row.sources) do if q[sid] then row.quarantined = q[sid].reason end end
        out[#out + 1] = row
    end
    return out, E:QuarantinedSources()
end

---------------------------------------------------------------------------
-- The route index: what the loaded guides say about each entity. Built in
-- the background when the guide list changes (E:AddJob), or at once when a
-- screen asks for it (DS:Index(true)).
---------------------------------------------------------------------------
function DS.IsOwnRoute(id)
    local db = AetherGuideDB
    if type(db) ~= "table" then return false end
    return (type(db.importedGuides) == "table" and db.importedGuides[id] ~= nil)
        or (type(db.recordedGuides) == "table" and db.recordedGuides[id] ~= nil)
end

-- Guides in a fixed order (by id), so results don't change from run to run.
function DS.GuideList(includeOwn)
    local out = {}
    for id, g in pairs(E:GetAllGuides() or {}) do
        if type(g) == "table" and type(g.steps) == "table" and (includeOwn or not DS.IsOwnRoute(id)) then
            out[#out + 1] = g
        end
    end
    table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return out
end

-- Add one spot to a list of spots: the same spot (within 0.05) for the same
-- side counts up. side: "A", "H" or "B" (both), since a quest both sides
-- share can be given by a different NPC to each (class quests).
local function AddSpot(list, map, x, y, ref, side)
    for _, p in ipairs(list) do
        if p.map == map and p.side == side and math.abs(p.x - x) <= 0.05 and math.abs(p.y - y) <= 0.05 then
            p.n = p.n + 1
            return p
        end
    end
    local p = { map = map, x = x, y = y, n = 1, ref = ref, side = side }
    list[#list + 1] = p
    return p
end
DS.AddSpot = AddSpot

-- The spot most steps use (ties: the first one seen).
function DS.TopSpot(list)
    local best
    for _, p in ipairs(list or {}) do if not best or p.n > best.n then best = p end end
    return best
end

local function NewIndex()
    return { quests = {}, objects = {}, items = {}, places = {}, zones = {}, steps = 0, guides = 0 }
end

local function Bucket(t, id) local b = t[id]; if not b then b = {}; t[id] = b end; return b end

function DS.IndexGuide(ix, g)
    ix.guides = ix.guides + 1
    local side = g.faction == "Alliance" and "A" or (g.faction == "Horde" and "H" or "B")
    for i, s in ipairs(g.steps) do
        if type(s) == "table" then
            ix.steps = ix.steps + 1
            local map, x, y = tonumber(s.zoneMapId), tonumber(s.x), tonumber(s.y)
            local placed = map and x and y
            local ref = { guide = g.id, idx = i }
            if map then
                local z = Bucket(ix.zones, map)
                z.steps = (z.steps or 0) + 1
                if s.questId then z.quests = z.quests or {}; z.quests[s.questId] = true end
            end
            local qid = tonumber(s.questId)
            if qid and qid > 0 then
                local q = Bucket(ix.quests, qid)
                q.uses = (q.uses or 0) + 1
                q.zone = q.zone or map
                if s.action == "ACCEPT" then
                    q.accept = q.accept or {}
                    if placed then AddSpot(q.accept, map, x, y, ref, side) end
                    if s.minLevel and not q.minLevel then q.minLevel = tonumber(s.minLevel) end
                elseif s.action == "TURNIN" then
                    q.turnin = q.turnin or {}
                    if placed then AddSpot(q.turnin, map, x, y, ref, side) end
                end
                if type(s.pre) == "table" then
                    q.pre = q.pre or {}
                    for _, p in ipairs(s.pre) do q.pre[tonumber(p) or p] = true end
                end
                local item = tonumber(s.item) or tonumber(s.itemId)
                if item then q.items = q.items or {}; q.items[item] = true end
                local obj = tonumber(s.object)
                if obj then q.objects = q.objects or {}; q.objects[obj] = true end
            end
            local obj = tonumber(s.object)
            if obj then
                local o = Bucket(ix.objects, obj)
                o.uses = (o.uses or 0) + 1
                o.name = o.name or (type(s.objectName) == "string" and s.objectName or nil)
                o.maps = o.maps or {}
                if map then o.maps[map] = (o.maps[map] or 0) + 1 end
                if qid then o.quests = o.quests or {}; o.quests[qid] = true end
            end
            local item = tonumber(s.item) or tonumber(s.itemId)
            if item then
                local it = Bucket(ix.items, item)
                it.uses = (it.uses or 0) + 1
                it.name = it.name or (type(s.itemName) == "string" and s.itemName or nil)
                if qid then it.quests = it.quests or {}; it.quests[qid] = true end
            end
            if DS.PLACE_ACTIONS[s.action] and placed then
                -- One place per action, zone, side and class (trainers);
                -- spots far apart are different places (two flight masters).
                local key = s.action .. ":" .. map .. ":" .. side
                local class = s.class
                if type(class) == "table" then
                    local c = {}
                    for _, v in ipairs(class) do c[#c + 1] = tostring(v) end
                    table.sort(c)
                    class = table.concat(c, "-")
                end
                if type(class) == "string" and class ~= "" then key = key .. ":" .. class:upper() end
                local list = Bucket(ix.places, key)
                local home
                for _, pl in ipairs(list) do
                    local top = pl.spots[1]
                    if math.abs(top.x - x) <= DS.NEAR and math.abs(top.y - y) <= DS.NEAR then home = pl; break end
                end
                if not home then
                    home = { id = key .. ":" .. math.floor(x) .. "," .. math.floor(y), action = s.action, spots = {}, uses = 0 }
                    list[#list + 1] = home
                end
                home.uses = home.uses + 1
                AddSpot(home.spots, map, x, y, ref, side)
            end
        end
    end
end

-- "TRAIN:1453:A:ROGUE:77,65" -> { action, map, side, class, x, y } or nil.
function DS.ParsePlace(id)
    local parts = {}
    for part in tostring(id):gmatch("[^:]+") do parts[#parts + 1] = part end
    if #parts < 4 or #parts > 5 then return nil end
    local x, y = parts[#parts]:match("^(%d+),(%d+)$")
    if not (x and tonumber(parts[2])) then return nil end
    return { action = parts[1], map = tonumber(parts[2]), side = parts[3], class = #parts == 5 and parts[4] or nil,
             x = tonumber(x), y = tonumber(y) }
end

-- Places by id, made once per index.
local function PlaceById(ix)
    if ix.placeById then return ix.placeById end
    local out = {}
    for _, list in pairs(ix.places) do for _, pl in ipairs(list) do out[pl.id] = pl end end
    ix.placeById = out
    return out
end
DS.PlaceById = PlaceById

function DS:BuildIndexNow()
    local ix = NewIndex()
    for _, g in ipairs(DS.GuideList(false)) do DS.IndexGuide(ix, g) end
    self:SetIndex(ix)
    return ix
end

function DS:SetIndex(ix)
    self.index, self.indexRev = ix, E.registryRevision or 0
    self.reverse = nil
    E:ForgetEntities()
end

-- The index; build = true builds it now if it's missing or old, otherwise
-- an old one starts building in the background and nil comes back.
function DS:Index(build)
    local rev = E.registryRevision or 0
    if self.index and self.indexRev == rev then
        if build then self:Reverse(true) end      -- a screen wants everything now
        return self.index
    end
    if build then
        local ix = self:BuildIndexNow()
        self:Reverse(true)
        return ix
    end
    self:ScheduleIndex()
    return nil
end

function DS:ScheduleIndex()
    if not E.AddJob or self.building then return end
    local list, i, ix = nil, 0, NewIndex()
    local rev = E.registryRevision or 0
    self.building = true
    local added = E:AddJob("dataIndex", function()
        if not list then list = DS.GuideList(false) end
        for _ = 1, 1 do
            i = i + 1
            if not list[i] then
                DS.building = nil
                if (E.registryRevision or 0) == rev then DS:SetIndex(ix) end
                return true
            end
            DS.IndexGuide(ix, list[i])
        end
        return false
    end, { owner = "DataSources" })
    if not added then self.building = nil end
end

---------------------------------------------------------------------------
-- NPC reference data (loaded on demand; never loaded from here in combat)
---------------------------------------------------------------------------
function DS.NpcData(load)
    local R = E.ReferenceWorld
    if not R then return nil end
    if R.npcs then return R.npcs end
    if not load or (InCombatLockdown and InCombatLockdown()) or not R.Data then return nil end
    local ok, t = pcall(R.Data, R, "npcs")
    return ok and (t or R.npcs) or R.npcs
end

-- "1431,25.06,38.2;1431,25.37,36.04" -> { {map, x, y}, ... } (at most max).
function DS.ParseSpawns(text, max)
    local out = {}
    if type(text) ~= "string" then return out end
    for m, x, y in text:gmatch("(%d+),([%d%.]+),([%d%.]+)") do
        out[#out + 1] = { map = tonumber(m), x = tonumber(x), y = tonumber(y) }
        if max and #out >= max then break end
    end
    return out
end

function DS.SpawnCount(text)
    if type(text) ~= "string" or text == "" then return 0 end
    local n = 1
    for _ in text:gmatch(";") do n = n + 1 end
    return n
end

-- quest -> { givers = {npc ids}, enders = {npc ids} }, npc -> quests, from
-- the NPC data's questStarts and questEnds. Rebuilt when the data appears.
-- now = true builds it at once (the data screens); otherwise (the tracker's
-- step marks) it's built in the background, DS.REVERSE_STEP NPCs a step
-- (9042: the 10,000 NPCs took one 7 ms step), and until then the last one
-- (or an empty one) answers; the NPC data's records are merged again after.
DS.REVERSE_STEP = 800
local function AddReverse(rv, id, n)
    if type(n) ~= "table" then return end
    for _, q in ipairs(n.questStarts or {}) do local b = Bucket(rv.givers, q); b[#b + 1] = id end
    for _, q in ipairs(n.questEnds or {}) do local b = Bucket(rv.enders, q); b[#b + 1] = id end
end
local function SortReverse(rv)
    for _, list in pairs(rv.givers) do table.sort(list) end
    for _, list in pairs(rv.enders) do table.sort(list) end
end
DS.emptyReverse = { givers = {}, enders = {} }

function DS:Reverse(now)
    local npcs = DS.NpcData(false)
    if self.reverse and self.reverse.npcs == npcs then return self.reverse end
    if npcs and not now and E.AddJob then
        self:ScheduleReverse(npcs)
        return self.reverse or DS.emptyReverse
    end
    local rv = { npcs = npcs, givers = {}, enders = {} }
    if npcs then
        for id, n in pairs(npcs) do AddReverse(rv, id, n) end
        SortReverse(rv)
    end
    self.reverse, self.reverseFor = rv, nil
    if npcs and E.EntitySourceChanged then E:EntitySourceChanged("npcdata") end
    return rv
end

function DS:ScheduleReverse(npcs)
    if self.reverseFor == npcs then return end
    self.reverseFor = npcs
    local rv, key, started = { npcs = npcs, givers = {}, enders = {} }, nil, false
    local added = E:AddJob("dataReverse", function()
        if DS.reverseFor ~= npcs then return true end           -- the data changed again
        if DS.reverse and DS.reverse.npcs == npcs then DS.reverseFor = nil; return true end
        for _ = 1, DS.REVERSE_STEP do
            local id, n = next(npcs, key)
            if id == nil and started then
                SortReverse(rv)
                DS.reverse, DS.reverseFor = rv, nil
                if E.EntitySourceChanged then E:EntitySourceChanged("npcdata") end
                return true
            end
            started = true
            if id == nil then break end
            key = id
            AddReverse(rv, id, n)
        end
        return false
    end, { owner = "DataSources" })
    if not added then self.reverseFor = nil end
end

-- Where a unique NPC stands: its only spawn (several spawns on one spot count
-- as one). NPCs that stand in many places get no single spot.
function DS.NpcSpot(n)
    if type(n) ~= "table" then return nil end
    local spots = DS.ParseSpawns(n.spawns, 4)
    if #spots == 0 or #spots > 3 then return nil end
    local a = spots[1]
    for i = 2, #spots do
        local b = spots[i]
        if b.map ~= a.map or math.abs(b.x - a.x) > 1 or math.abs(b.y - a.y) > 1 then return nil end
    end
    return a
end

---------------------------------------------------------------------------
-- The sources
---------------------------------------------------------------------------
local function QuestFromRoutes(id)
    local ix = DS:Index(false)
    local q = ix and ix.quests[tonumber(id)]
    if not q then return nil end
    local out = { zone = q.zone }
    local a = DS.TopSpot(q.accept)
    if a then out.map, out.x, out.y = a.map, a.x, a.y end
    local t = DS.TopSpot(q.turnin)
    if t then out.endMap, out.endX, out.endY = t.map, t.x, t.y end
    if q.minLevel then out.minLevel = q.minLevel end
    return out
end

E:RegisterEntitySource("routes", {
    kinds = { quest = true, object = true, item = true, place = true, zone = true }, trust = DS.TRUST.routes,
    get = function(kind, id)
        if kind == "quest" then return QuestFromRoutes(id) end
        local ix = DS:Index(false)
        if not ix then return nil end
        if kind == "object" then
            local o = ix.objects[tonumber(id)]
            if not o then return nil end
            local best, bn
            for m, n in pairs(o.maps or {}) do if not bn or n > bn or (n == bn and m < best) then best, bn = m, n end end
            return { name = o.name, map = best }
        elseif kind == "item" then
            local it = ix.items[tonumber(id)]
            return it and { name = it.name } or nil
        elseif kind == "place" then
            local pl = PlaceById(ix)[id]
            local top = pl and DS.TopSpot(pl.spots)
            return top and { map = top.map, x = top.x, y = top.y, action = pl.action } or nil
        elseif kind == "zone" then
            return ix.zones[tonumber(id)] and { map = tonumber(id) } or nil
        end
    end,
})

E:RegisterEntitySource("questnames", {
    kinds = { quest = true }, trust = DS.TRUST.questnames,
    get = function(_, id)
        id = tonumber(id)
        local name = id and E.questNames and E.questNames[id]
        local lv = id and E.questLevels and E.questLevels[id]
        if not name and type(lv) ~= "table" then return nil end
        local out = { name = name }
        if type(lv) == "table" then out.level, out.minLevel = tonumber(lv[1]), tonumber(lv[2]) end
        return out
    end,
})

E:RegisterEntitySource("npcdata", {
    kinds = { npc = true, quest = true }, trust = DS.TRUST.npcdata,
    get = function(kind, id)
        local npcs = DS.NpcData(false)
        if not npcs then return nil end
        id = tonumber(id)
        if kind == "npc" then
            local n = npcs[id]
            if type(n) ~= "table" then return nil end
            local out = { name = n.name, level = tonumber(n.minLevel), side = n.friendlyToFaction,
                          spawnCount = DS.SpawnCount(n.spawns) }
            local spot = DS.NpcSpot(n)
            if spot then out.map, out.x, out.y = spot.map, spot.x, spot.y end
            return out
        end
        local rv = DS:Reverse()
        local givers, enders = rv.givers[id], rv.enders[id]
        if not givers and not enders then return nil end
        local out = {}
        if givers and #givers == 1 then
            out.giver = givers[1]
            local spot = DS.NpcSpot(npcs[givers[1]])
            if spot then out.map, out.x, out.y = spot.map, spot.x, spot.y end
        end
        if enders and #enders == 1 then
            out.turnIn = enders[1]
            local spot = DS.NpcSpot(npcs[enders[1]])
            if spot then out.endMap, out.endX, out.endY = spot.map, spot.x, spot.y end
        end
        return next(out) and out or nil
    end,
})

E:RegisterEntitySource("pointref", {
    kinds = { quest = true, npc = true }, trust = DS.TRUST.pointref,
    get = function(kind, id)
        local ref = E.GuidePointReference
        if type(ref) ~= "table" then return nil end
        if kind == "quest" then
            local out
            local a, t = ref[tostring(id) .. ":ACCEPT"], ref[tostring(id) .. ":TURNIN"]
            if type(a) == "table" then out = { map = a[1], x = a[2], y = a[3], giver = a[4] } end
            if type(t) == "table" then
                out = out or {}
                out.endMap, out.endX, out.endY, out.turnIn = t[1], t[2], t[3], t[4]
            end
            return out
        end
        for _, v in pairs(ref) do
            if type(v) == "table" and v[4] == tonumber(id) then return { name = v[5], map = v[1], x = v[2], y = v[3] } end
        end
    end,
})

E:RegisterEntitySource("rewards", {
    kinds = { quest = true, item = true }, trust = DS.TRUST.rewards,
    get = function(kind, id)
        id = tonumber(id)
        if kind == "quest" then
            local list = E.GuideRewardIndex and E.GuideRewardIndex[id]
            return type(list) == "table" and { rewards = list } or nil
        end
        for _, c in ipairs(E.EndgameRewardCandidates or {}) do
            if c.itemId == id then return { name = c.name } end
        end
    end,
})

E:RegisterEntitySource("dungeons", {
    kinds = { npc = true, item = true }, trust = DS.TRUST.dungeons,
    get = function(kind, id)
        local X = E.DungeonExtras
        if type(X) ~= "table" then return nil end
        id = tonumber(id)
        if kind == "item" then
            local it = X.items and X.items[id]
            return type(it) == "table" and { quality = it[1], level = it[2] } or nil
        end
        for _, bosses in pairs(X.loot or {}) do
            for _, b in ipairs(bosses) do
                if b.npc == id then return { name = b.name } end
            end
        end
    end,
})

E:RegisterEntitySource("professions", {
    kinds = { npc = true, item = true, recipe = true, spell = true }, trust = DS.TRUST.professions,
    get = function(kind, id)
        local PD = E.ProfData
        local d = PD and PD.data
        if not d then return nil end
        id = tonumber(id)
        if kind == "npc" then
            local n = d.npcs[id]
            return type(n) == "table" and { name = n.name, map = n.map, x = n.x, y = n.y, side = n.side } or nil
        elseif kind == "item" then
            local out
            local ri = d.recipeItems[id]
            if type(ri) == "table" then out = { profession = ri.profession, teaches = ri.spell, skill = ri.skill } end
            if d.itemNames[id] then out = out or {}; out.name = d.itemNames[id] end
            return out
        end
        local r = d.recipes[id]
        return type(r) == "table" and { name = r.name, profession = r.profession, makes = r.makes, skill = r.from } or nil
    end,
})

E:RegisterEntitySource("verification", {
    kinds = { quest = true }, trust = DS.TRUST.verification,
    get = function(_, id)
        local d = type(AetherGuideDB) == "table" and AetherGuideDB.questVerification
        if type(d) ~= "table" or type(d.observations) ~= "table" then return nil end
        id = tonumber(id)
        for _, o in pairs(d.observations) do
            if type(o) == "table" and o.questId == id and o.action == "TURNIN" and o.mapId and o.x and o.y then
                return { endMap = o.mapId, endX = Round(o.x * 100), endY = Round(o.y * 100) }
            end
        end
    end,
})

-- The game: asked once per entity per session (answers kept, at most
-- DS.GAME_CACHE_MAX). Only what the game says for sure: names.
DS.gameCache, DS.gameCount = {}, 0
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return Plain(a), Plain(b), Plain(c), Plain(d) end
end
function DS.AskGame(kind, id)
    id = tonumber(id)
    if not id then return nil end
    if kind == "quest" then
        local t = C_QuestLog and call(C_QuestLog.GetTitleForQuestID, id)
        return type(t) == "string" and t ~= "" and { name = t } or nil
    elseif kind == "item" then
        local name = C_Item and call(C_Item.GetItemNameByID, id)
        local quality = C_Item and call(C_Item.GetItemQualityByID, id)
        if not name and GetItemInfo then
            local n, _, q = call(GetItemInfo, id)
            name, quality = n, quality or q
        end
        return type(name) == "string" and name ~= "" and { name = name, quality = tonumber(quality) } or nil
    elseif kind == "spell" or kind == "recipe" then
        local name = C_Spell and call(C_Spell.GetSpellName, id)
        if not name and GetSpellInfo then name = call(GetSpellInfo, id) end
        return type(name) == "string" and name ~= "" and { name = name } or nil
    elseif kind == "zone" then
        local info = C_Map and call(C_Map.GetMapInfo, id)
        return type(info) == "table" and type(info.name) == "string" and { name = info.name } or nil
    end
end

E:RegisterEntitySource("game", {
    kinds = { quest = true, item = true, spell = true, recipe = true, zone = true }, trust = DS.TRUST.game,
    get = function(kind, id)
        local key = kind .. ":" .. tostring(id)
        local hit = DS.gameCache[key]
        if hit then return hit end
        local out = DS.AskGame(kind, id)
        if out then
            if DS.gameCount >= DS.GAME_CACHE_MAX then DS.gameCache, DS.gameCount = {}, 0 end
            DS.gameCache[key], DS.gameCount = out, DS.gameCount + 1
        end
        return out
    end,
})

---------------------------------------------------------------------------
-- What you saw (off by default): where NPCs stood when you talked to them,
-- and which NPC gave or took a quest. AetherGuideDB.dataSightings, keyed
-- "npc:<id>", "qs:<quest>" (given) and "qe:<quest>" (handed in); each
-- { m, x, y, n, at, b = profile, npc, name }.
---------------------------------------------------------------------------
function DS.Sightings(create)
    if type(AetherGuideDB) ~= "table" then return nil end
    if type(AetherGuideDB.dataSightings) ~= "table" then
        if not create then return nil end
        AetherGuideDB.dataSightings = {}
    end
    return AetherGuideDB.dataSightings
end

function DS.SightingsOn() return E.GetSetting and E:GetSetting("learnNpcPlaces") == true end

-- Keep one sighting: the same spot again (on that map, within DS.NEAR) moves
-- the average; somewhere else starts over. The oldest goes past the cap.
function DS:AddSighting(key, rec)
    local t = DS.Sightings(true)
    if not t or type(rec) ~= "table" or not (rec.m and rec.x and rec.y) then return nil end
    local old = t[key]
    local now = Now()
    if type(old) == "table" and old.m == rec.m and math.abs(old.x - rec.x) <= DS.NEAR and math.abs(old.y - rec.y) <= DS.NEAR then
        local n = math.min(old.n or 1, 19)
        old.x = Round((old.x * n + rec.x) / (n + 1))
        old.y = Round((old.y * n + rec.y) / (n + 1))
        old.n, old.at = (old.n or 1) + 1, now
        old.name, old.npc = rec.name or old.name, rec.npc or old.npc
    else
        local count = 0
        for _ in pairs(t) do count = count + 1 end
        if not old and count >= DS.SEEN_CAP then
            local oldestKey, oldestAt
            for k, v in pairs(t) do
                local at = type(v) == "table" and tonumber(v.at) or 0
                if not oldestAt or at < oldestAt then oldestKey, oldestAt = k, at end
            end
            if oldestKey then t[oldestKey] = nil end
        end
        t[key] = { m = rec.m, x = Round(rec.x), y = Round(rec.y), n = 1, at = now, b = E:DataProfile().id,
                   npc = rec.npc, name = rec.name }
    end
    E:ForgetEntities()
    return t[key]
end

E:RegisterEntitySource("seen", {
    kinds = { npc = true, quest = true }, trust = DS.TRUST.seen,
    get = function(kind, id)
        local t = DS.Sightings(false)
        if not t then return nil end
        if kind == "npc" then
            local s = t["npc:" .. tostring(id)]
            return type(s) == "table" and { name = s.name, map = s.m, x = s.x, y = s.y, build = s.b } or nil
        end
        local a, e = t["qs:" .. tostring(id)], t["qe:" .. tostring(id)]
        local out
        if type(a) == "table" then out = { map = a.m, x = a.x, y = a.y, giver = a.npc, build = a.b } end
        if type(e) == "table" then
            out = out or { build = e.b }
            out.endMap, out.endX, out.endY, out.turnIn = e.m, e.x, e.y, e.npc
        end
        return out
    end,
})

---------------------------------------------------------------------------
-- Relationships (8231)
---------------------------------------------------------------------------
local function SortedKeys(t)
    local out = {}
    for k in pairs(t or {}) do out[#out + 1] = k end
    table.sort(out, function(a, b)
        if type(a) == type(b) then return a < b end
        return tostring(a) < tostring(b)
    end)
    return out
end
DS.SortedKeys = SortedKeys

-- { { kind, id, rel }, ... } for one entity; rel is one of "giver",
-- "turnIn", "item", "object", "zone", "after", "reward", "gives", "takes",
-- "drops", "droppedBy", "usedBy", "rewardOf", "sells", "soldBy", "teaches",
-- "taughtBy", "makes", "madeBy", "quest", "in".
function E:EntityLinks(kind, id)
    local out, seen = {}, {}
    local function add(k, i, rel)
        if i == nil then return end
        local key = k .. ":" .. tostring(i) .. ":" .. rel
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = { kind = k, id = i, rel = rel }
    end
    local ix = DS:Index(false) or {}
    local num = tonumber(id)
    if kind == "quest" then
        local rv = DS:Reverse(true)
        local r = self:Entity("quest", num)
        for _, n in ipairs(rv.givers[num] or {}) do add("npc", n, "giver") end
        for _, n in ipairs(rv.enders[num] or {}) do add("npc", n, "turnIn") end
        if r and r.giver then add("npc", r.giver, "giver") end
        if r and r.turnIn then add("npc", r.turnIn, "turnIn") end
        local q = ix.quests and ix.quests[num]
        if q then
            for _, it in ipairs(SortedKeys(q.items)) do add("item", it, "item") end
            for _, o in ipairs(SortedKeys(q.objects)) do add("object", o, "object") end
            for _, p in ipairs(SortedKeys(q.pre)) do add("quest", p, "after") end
            if q.zone then add("zone", q.zone, "zone") end
        end
        if r and type(r.rewards) == "table" then for _, it in ipairs(r.rewards) do add("item", it, "reward") end end
    elseif kind == "npc" then
        local npcs = DS.NpcData(false)
        local n = npcs and npcs[num]
        if type(n) == "table" then
            for _, q in ipairs(n.questStarts or {}) do add("quest", q, "gives") end
            for _, q in ipairs(n.questEnds or {}) do add("quest", q, "takes") end
        end
        local X = E.DungeonExtras
        for _, iid in ipairs(SortedKeys(X and X.loot)) do
            for _, b in ipairs(X.loot[iid]) do
                if b.npc == num then for _, it in ipairs(b.items or {}) do add("item", it, "drops") end end
            end
        end
        local d = E.ProfData and E.ProfData.data
        local rv = d and d.recipeVendors and d.recipeVendors[num]
        if type(rv) == "table" then
            for _, it in ipairs(rv.items or rv) do if tonumber(it) then add("item", tonumber(it), "sells") end end
        end
        local r = self:Entity("npc", num)
        if r and r.map then add("zone", r.map, "in") end
    elseif kind == "item" then
        local it = ix.items and ix.items[num]
        for _, q in ipairs(SortedKeys(it and it.quests)) do add("quest", q, "usedBy") end
        for _, q in ipairs(SortedKeys(E.GuideRewardIndex)) do
            for _, v in ipairs(E.GuideRewardIndex[q]) do if v == num then add("quest", q, "rewardOf") end end
        end
        local X = E.DungeonExtras
        for _, iid in ipairs(SortedKeys(X and X.loot)) do
            for _, b in ipairs(X.loot[iid]) do
                for _, v in ipairs(b.items or {}) do if v == num then add("npc", b.npc, "droppedBy") end end
            end
        end
        local d = E.ProfData and E.ProfData.data
        if d then
            local ri = d.recipeItems[num]
            if type(ri) == "table" and ri.spell then add("recipe", ri.spell, "teaches") end
            for _, sid in ipairs(SortedKeys(d.recipes)) do
                if d.recipes[sid].makes == num then add("recipe", sid, "madeBy") end
            end
            for _, nid in ipairs(SortedKeys(d.recipeVendors)) do
                local v = d.recipeVendors[nid]
                for _, x in ipairs(type(v) == "table" and (v.items or v) or {}) do if tonumber(x) == num then add("npc", nid, "soldBy") end end
            end
        end
    elseif kind == "object" then
        local o = ix.objects and ix.objects[num]
        for _, q in ipairs(SortedKeys(o and o.quests)) do add("quest", q, "quest") end
        for _, m in ipairs(SortedKeys(o and o.maps)) do add("zone", m, "in") end
    elseif kind == "recipe" or kind == "spell" then
        local d = E.ProfData and E.ProfData.data
        local r = d and d.recipes[num]
        if type(r) == "table" and r.makes then add("item", r.makes, "makes") end
        for _, iid in ipairs(SortedKeys(d and d.recipeItems)) do
            if d.recipeItems[iid].spell == num then add("item", iid, "taughtBy") end
        end
    elseif kind == "zone" then
        local z = ix.zones and ix.zones[num]
        for _, q in ipairs(SortedKeys(z and z.quests)) do add("quest", q, "quest") end
    end
    return out
end

-- A short name for any entity: its name, or "quest 123".
function E:EntityName(kind, id)
    local r = self:Entity(kind, id)
    if r and type(r.name) == "string" and r.name ~= "" then return r.name end
    if kind == "place" then
        local p = DS.ParsePlace(id)
        local action, map = p and p.action, p and p.map
        local z = map and self:Entity("zone", tonumber(map))
        local what = ({ FLY = L["Flight master"], HEARTH = L["Innkeeper"], TRAIN = L["Trainer"] })[action] or L["Place"]
        return z and z.name and (what .. ", " .. z.name) or what
    end
    local DV = E.DataIntelView
    return (DV and DV.KindWord(kind) or tostring(kind)) .. " " .. tostring(id)
end

---------------------------------------------------------------------------
-- Keeping it fresh
---------------------------------------------------------------------------
-- Drop merged records when something they're made of changes: the guide list
-- (the index rebuilds), the NPC data or a pack's tables appearing.
function DS:Fresh(build)
    local npcs = DS.NpcData(false)
    local marks = (npcs and 1 or 0) + (E.DungeonExtras and 2 or 0) + (E.ProfData and next(E.ProfData.packs or {}) and 4 or 0)
    if marks ~= self.marks then self.marks = marks; E:ForgetEntities() end
    return self:Index(build)
end

do
    local prof = E:DataProfile()
    Leg.profile = prof.id ~= "any" and prof.id or nil
end
