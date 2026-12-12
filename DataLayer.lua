-- AetherGuide 8.0 (Legacy): the shared plug-in points every 8.0 feature uses (DataLayer.lua).
--
--   Entities: one record for each quest, NPC, item, spell, object or place,
--   merged from every source that knows it (the route packs, the game, what
--   the player saw). Each field remembers where it came from; sources that
--   disagree are kept as conflicts, and every record has a confidence.
--   Features read E:Entity(kind, id) instead of each digging through packs.
--
--   Confidence: one scale for "how sure are we" (0..1) and one set of words
--   for it (verified, estimated, unverified), so every screen says it the
--   same way and anything built from unsure data stays unsure.
--
--   9.0 (work order 03): each kind of entity has its own rules for how sure
--   a record is (Leg.KIND_RULES, 9012); tables and numbers written
--   differently but meaning the same agree (Leg.Same, 9013); merged records
--   are kept in a bounded cache that drops a kind's records when one of its
--   sources changes (9014); and a source that names a dataset is used only
--   when the dataset says where it comes from, its version, scope and
--   licence, and applies to this client (E:RegisterDataset, 9015).
--
--   Guide checks: anything that can find a problem in a guide (a step with no
--   place, a quest taken twice, a long walk back) registers a check here.
--   Quality scores, repair proposals, the author dashboard and the regression
--   simulator all run the same checks.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local Leg = E.DataLayer or {}
E.DataLayer = Leg
Leg.sources = Leg.sources or {}
Leg.order = Leg.order or {}
Leg.checks = Leg.checks or {}
Leg.checkOrder = Leg.checkOrder or {}

local function clamp(x, lo, hi)
    x = tonumber(x) or lo
    if x ~= x then x = lo end -- not a number (NaN)
    if x < lo then return lo elseif x > hi then return hi end
    return x
end

---------------------------------------------------------------------------
-- Confidence
---------------------------------------------------------------------------
Leg.VERIFIED, Leg.ESTIMATED = 0.8, 0.4

-- "verified", "estimated" or "unverified" for a confidence 0..1.
function E:ConfidenceLevel(c)
    c = clamp(c, 0, 1)
    if c >= Leg.VERIFIED then return "verified" elseif c >= Leg.ESTIMATED then return "estimated" end
    return "unverified"
end

-- The word players see for it.
function E:ConfidenceLabel(c)
    local level = self:ConfidenceLevel(c)
    if level == "verified" then return L["Verified"] elseif level == "estimated" then return L["Estimated"] end
    return L["Unverified"]
end

-- Something built from several inputs is only as sure as its least sure one.
function E:CombineConfidence(...)
    local low, any = 1, false
    for i = 1, select("#", ...) do
        local c = select(i, ...)
        if c ~= nil then low = math.min(low, clamp(c, 0, 1)); any = true end
    end
    return any and low or nil
end

---------------------------------------------------------------------------
-- Entities
--
-- E:RegisterEntitySource(id, source)
--   source.kinds  = { quest = true, npc = true, ... } (kinds it knows)
--   source.get(kind, id) returns a table of fields or nil, for example
--     { name = "Highland Hides", map = 1437, x = 47.8, y = 56.2, level = 24 }
--   source.trust  = 0..1, how far to trust it (default 0.6): game API 1,
--                   checked pack data 0.9, imported reference data 0.6,
--                   one player's own sighting 0.5
--   source.build  = optional data profile it applies to ("forever", a list of
--                   them, or "any"); a record may carry its own `build` too.
--                   Sources and records for another profile than the client's
--                   (Leg.profile, set by DataSources.lua) are left out.
-- Kinds: quest, npc, item, spell, object, place, zone, recipe, faction.
--
-- E:Entity(kind, id) returns the merged record or nil:
--   { kind, id, <fields>, sources = { field = { {source, value, trust}, ... } },
--     conflicts = { field = true }, fieldConfidence = { field = 0..1 },
--     confidence = 0..1, verified = bool }
-- The value of a field is the one from the most trusted source; numbers
-- within Leg.SAME (positions within 1 map unit) count as agreeing.
---------------------------------------------------------------------------
Leg.SAME = { x = 1, y = 1, endX = 1, endY = 1 }

-- Does data for profile b apply to this client? (nil or "any": always.)
function Leg.BuildOK(b)
    if b == nil or b == "any" or Leg.profile == nil then return true end
    if type(b) == "table" then
        for _, v in ipairs(b) do if v == "any" or tostring(v) == Leg.profile then return true end end
        return false
    end
    return tostring(b) == Leg.profile
end

-- Notes a provider problem when Ascension.lua's diagnostics are there.
local function Note(registry, id, problem, detail)
    if E.NoteProviderProblem then E:NoteProviderProblem(registry, id, problem, detail) end
end
local function MayRegister(registry, list, id, value, opts)
    local old = list[id]
    if old == nil or old == value or (type(opts) == "table" and opts.replace == true) then return true end
    Note(registry, id, "duplicate", "")
    return false
end
local function Reserved(registry, id, opts)
    local Asc = E.Ascension
    if Asc and Asc.ReservedId and Asc.ReservedId(id, opts) then
        Note(registry, id, "rejected", "ids starting ext: belong to extensions")
        return true
    end
end

-- opts.replace = true replaces a source already registered under id (9.0
-- F06: without it the first one stays and the duplicate is noted).
function E:RegisterEntitySource(id, source, opts)
    if type(id) ~= "string" or id == "" or type(source) ~= "table" or type(source.get) ~= "function" then return false end
    if source.kinds ~= nil and type(source.kinds) ~= "table" then return false end
    if Reserved("entity", id, opts) then return false end
    if not MayRegister("entity", Leg.sources, id, source, opts) then return false end
    if not Leg.sources[id] then Leg.order[#Leg.order + 1] = id end
    Leg.sources[id] = source
    Leg.admitted = nil
    Leg.revSeen[id] = Leg.SourceRevision(source)
    Leg.Invalidate(source.kinds)
    return true
end

function E:EntitySources()
    local out = {}
    for _, id in ipairs(Leg.order) do out[#out + 1] = id end
    return out
end

---------------------------------------------------------------------------
-- Checking ids and records (9.0 F03). An id is a whole number over 0 or
-- text (1-200 characters, no control characters). A field name is text; a
-- value is text, true/false, a finite number or a table of plain data.
-- Fields whose kind is fixed (Leg.FIELD_TYPES) must have that kind. A bad
-- field is left out on its own; a record with nothing good left is no
-- record. Nothing here raises an error.
---------------------------------------------------------------------------
local function finite(n) return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge end
Leg.Finite = finite

function Leg.ValidId(id)
    if type(id) == "number" then return finite(id) and id > 0 and id % 1 == 0 end
    if type(id) == "string" then return #id >= 1 and #id <= 200 and not id:find("%c") end
    return false
end

Leg.FIELD_TYPES = { name = "text", map = "id", endMap = "id", level = "level", minLevel = "level", maxLevel = "level",
    x = "coord", y = "coord", endX = "coord", endY = "coord", npcId = "id", questId = "id", itemId = "id" }
Leg.MAX_FIELDS = 64

local function PlainTable(v, depth)
    if depth > 4 then return false end
    for k, val in pairs(v) do
        local tk, tv = type(k), type(val)
        if not (tk == "string" or (tk == "number" and finite(k))) then return false end
        if tv == "table" then
            if not PlainTable(val, depth + 1) then return false end
        elseif not (tv == "string" or tv == "boolean" or (tv == "number" and finite(val))) then return false end
    end
    return true
end

function Leg.ValidValue(field, v)
    local want, t = Leg.FIELD_TYPES[field], type(v)
    if want == "text" then return t == "string" and v ~= "" end
    if want == "id" then return finite(v) and v > 0 and v % 1 == 0 end
    if want == "level" then return finite(v) and v >= 0 and v <= 255 end
    if want == "coord" then return finite(v) and v >= 0 and v <= 100 end
    if t == "string" or t == "boolean" then return true end
    if t == "number" then return finite(v) end
    if t == "table" then return next(v) ~= nil and PlainTable(v, 1) end
    return false
end

-- The good fields of a record from a source: a new table, or nil when there
-- are none (an empty or wholly malformed record), and how many were bad.
function Leg.CleanRecord(fields)
    if type(fields) ~= "table" then return nil, 0 end
    local out, n, bad = {}, 0, 0
    for field, value in pairs(fields) do
        if type(field) == "string" and field ~= "" and field ~= "kind" and field ~= "id" and field ~= "build" then
            if n < Leg.MAX_FIELDS and Leg.ValidValue(field, value) then out[field] = value; n = n + 1 else bad = bad + 1 end
        elseif field ~= "kind" and field ~= "id" and field ~= "build" then bad = bad + 1 end
    end
    return n > 0 and out or nil, bad
end

---------------------------------------------------------------------------
-- 9013 Comparing values. Leg.Same(field, a, b) is true when two sources say
-- the same thing, however they write it:
--   numbers within Leg.SAME[field] (0 for most fields), a number and the same
--   number as text ("12" and 12), never NaN;
--   text the same apart from spaces at the ends and runs of spaces;
--   tables with the same keys whose values are the same (nested ones too,
--   to Leg.DEPTH levels; a number inside uses the tolerance of its own key,
--   so { x = 47.8 } and { x = 48.2 } agree); a list of plain values counts
--   as a set ({ 2, 1 } and { 1, 2 } agree).
-- It is symmetric: Same(f, a, b) == Same(f, b, a). Anything else, such as a
-- table and a number, disagrees. Leg.Describe(v) is the short text the
-- conflict screens show for a value (tables in a fixed order).
---------------------------------------------------------------------------
Leg.DEPTH = 6

local function Finite(n) return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge end

local function NumberOf(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then
        local t = v:match("^%s*(.-)%s*$")
        if t:match("^[-+]?%d+%.?%d*$") or t:match("^[-+]?%.%d+$") then return tonumber(t) end
    end
    return nil
end

local function SquashText(v) return (v:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")) end

-- A list of plain values (1..n, nothing else, no tables): its sorted text.
local function ScalarSet(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    if n ~= #t then return nil end
    local out = {}
    for i = 1, n do
        local v = t[i]
        local num = NumberOf(v)
        if num then
            if not Finite(num) then return nil end
            out[i] = "n" .. ("%.6g"):format(num)
        elseif type(v) == "string" then out[i] = "s" .. SquashText(v)
        elseif type(v) == "boolean" then out[i] = "b" .. tostring(v)
        else return nil end
    end
    table.sort(out)
    return out
end

function Leg.Same(field, a, b, depth)
    if a == b then return a == a end           -- NaN is never the same as itself
    depth = depth or 0
    local na, nb = NumberOf(a), NumberOf(b)
    if na and nb and (type(a) == "number" or type(b) == "number") then
        if not (Finite(na) and Finite(nb)) then return false end
        return math.abs(na - nb) <= (Leg.SAME[field] or 0)
    end
    local ta, tb = type(a), type(b)
    if ta == "string" and tb == "string" then return SquashText(a) == SquashText(b) end
    if ta ~= "table" or tb ~= "table" or depth >= Leg.DEPTH then return false end
    local sa, sb = ScalarSet(a), ScalarSet(b)
    if sa or sb then
        if not (sa and sb) or #sa ~= #sb then
            -- A list against a list with tables in it: compare place by place.
            if not (sa and sb) and #a == #b and #a > 0 then
                for i = 1, #a do if not Leg.Same(field, a[i], b[i], depth + 1) then return false end end
                local n = 0
                for _ in pairs(a) do n = n + 1 end
                local m = 0
                for _ in pairs(b) do m = m + 1 end
                return n == #a and m == #b
            end
            return false
        end
        for i = 1, #sa do if sa[i] ~= sb[i] then return false end end
        return true
    end
    for k, v in pairs(a) do
        local sub = type(k) == "string" and k or field
        if b[k] == nil or not Leg.Same(sub, v, b[k], depth + 1) then return false end
    end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function Describe(v, depth)
    local t = type(v)
    if t == "number" then
        if v ~= v then return "NaN" end
        return v % 1 == 0 and tostring(v) or ("%.2f"):format(v):gsub("0+$", "")
    end
    if t == "string" then return SquashText(v) end
    if t ~= "table" then return tostring(v) end
    if depth >= 2 then return "{...}" end
    local set = ScalarSet(v)
    if set then
        local parts = {}
        for i = 1, #set do parts[i] = set[i]:sub(2) end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
    local parts = {}
    for i, k in ipairs(keys) do
        if i > 8 then parts[#parts + 1] = "..."; break end
        parts[#parts + 1] = tostring(k) .. "=" .. Describe(v[k], depth + 1)
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end
function Leg.Describe(v)
    local text = Describe(v, 0)
    if #text > 80 then text = text:sub(1, 77) .. "..." end
    return text
end

local Agree = Leg.Same

---------------------------------------------------------------------------
-- 9012 How sure a record is, by kind. Each kind names its key fields; a
-- group ("place" = map, x and y; "endPlace" = the hand-in spot) counts only
-- when all its fields are there, and "a|b" when either is. A record is as
-- sure as its least sure key field (and the `also` fields it has). Missing
-- key fields make it less sure: one missing caps it at Leg.SPARSE, all of
-- them at Leg.MISSING, so a record with nothing but side facts (a list of
-- reagents, a reward list) from a weak source stays as weak as that source.
-- An NPC that stands in many places (spawnCount above 1) needs no single
-- spot. Kinds without rules use Leg.DEFAULT_RULE.
---------------------------------------------------------------------------
Leg.SPARSE, Leg.MISSING = 0.5, 0.2
Leg.GROUPS = { place = { "map", "x", "y" }, endPlace = { "endMap", "endX", "endY" } }
Leg.KIND_RULES = {
    quest = { key = { "name", "place" }, also = { "level", "minLevel" } },
    npc = { key = { "name", "place" }, also = { "level" }, roams = true },
    item = { key = { "name" }, also = { "quality" } },
    object = { key = { "name", "map" } },
    place = { key = { "place" } },
    zone = { key = { "name|map" } },
    spell = { key = { "name" } },
    recipe = { key = { "name" }, also = { "profession" } },
    faction = { key = { "name" } },
}
Leg.DEFAULT_RULE = { key = { "name" } }

-- How sure one key is: its confidence, or nil when the record lacks it.
local function KeyConfidence(rec, key)
    local fc = rec.fieldConfidence
    if key:find("|", 1, true) then
        local best
        for alt in key:gmatch("[^|]+") do
            local c = KeyConfidence(rec, alt)
            if c and (not best or c > best) then best = c end
        end
        return best
    end
    local group = Leg.GROUPS[key]
    if not group then return fc[key] end
    local low
    for _, f in ipairs(group) do
        if fc[f] == nil then return nil end
        low = math.min(low or 1, fc[f])
    end
    return low
end

-- The record's confidence 0..1 and the key fields it lacks (a list).
function Leg.RecordConfidence(rec)
    local rule = Leg.KIND_RULES[rec.kind] or Leg.DEFAULT_RULE
    local low, missing, keys = 1, {}, 0
    for _, key in ipairs(rule.key) do
        local skip = rule.roams and key == "place" and (tonumber(rec.spawnCount) or 0) > 1
        if not skip then
            keys = keys + 1
            local c = KeyConfidence(rec, key)
            if c then low = math.min(low, c) else missing[#missing + 1] = key end
        end
    end
    for _, f in ipairs(rule.also or {}) do
        local c = rec.fieldConfidence[f]
        if c then low = math.min(low, c) end
    end
    if #missing > 0 then
        if #missing >= keys then
            -- Nothing that names or places it: as sure as its best source, at most Leg.MISSING.
            local top = 0
            for _, c in pairs(rec.fieldConfidence) do if c > top then top = c end end
            low = math.min(top, Leg.MISSING)
        else
            low = math.min(low, Leg.SPARSE)
        end
    end
    return low, missing
end

---------------------------------------------------------------------------
-- 9014 The cache of merged records: at most Leg.CACHE_MAX records (two
-- halves; when the newer half fills up, the older one is dropped, and a
-- record read from the older half moves back to the newer one). A record is
-- kept with the generation of its kind; when a source changes (registered
-- again, E:EntitySourceChanged(id), or its `revision` moves) the kinds it
-- knows get a new generation and their records are merged again. Leg.generation
-- goes up on every change, for callers that keep things made from records.
---------------------------------------------------------------------------
Leg.CACHE_MAX = 2048
Leg.REVISION_POLL = 1        -- seconds between looks at the sources' revision values
Leg.cache, Leg.cacheOld, Leg.cacheCount = {}, {}, 0
Leg.kindGen = Leg.kindGen or {}
Leg.allGen = Leg.allGen or 0
Leg.generation = Leg.generation or 0
Leg.revSeen = Leg.revSeen or {}
Leg.stats = { hits = 0, misses = 0, evictions = 0, stale = 0 }

-- A source's revision: a number or text it gives, or nil.
function Leg.SourceRevision(source)
    local r = source and source.revision
    if type(r) == "function" then
        local ok, v = pcall(r)
        return ok and v or nil
    end
    return r
end

-- Records of these kinds (a set, or nil for every kind) are out of date.
function Leg.Invalidate(kinds)
    Leg.generation = Leg.generation + 1
    if type(kinds) == "table" then
        for k, on in pairs(kinds) do if on then Leg.kindGen[k] = (Leg.kindGen[k] or 0) + 1 end end
    else
        Leg.allGen = Leg.allGen + 1
    end
end

local function Gen(kind) return Leg.allGen * 65536 + (Leg.kindGen[kind] or 0) end

-- Has a source's revision value moved? Looked at most once per Leg.REVISION_POLL.
function Leg.PollRevisions()
    local now = (GetTime and GetTime()) or os.time()
    if Leg.polledAt and now - Leg.polledAt < Leg.REVISION_POLL then return end
    Leg.polledAt = now
    for _, sid in ipairs(Leg.order) do
        local s = Leg.sources[sid]
        if s and s.revision ~= nil then
            local r = Leg.SourceRevision(s)
            if r ~= Leg.revSeen[sid] then Leg.revSeen[sid] = r; Leg.Invalidate(s.kinds) end
        end
    end
end

-- One source's data changed: its kinds' records are merged again when asked.
function E:EntitySourceChanged(id)
    local s = Leg.sources[id]
    if not s then return false end
    Leg.revSeen[id] = Leg.SourceRevision(s)
    Leg.Invalidate(s.kinds)
    return true
end

local function CacheGet(key, kind)
    local e = Leg.cache[key]
    if e == nil then
        e = Leg.cacheOld[key]
        if e ~= nil then
            Leg.cacheOld[key] = nil
            if e.gen == Gen(kind) then
                Leg.cache[key] = e
                Leg.cacheCount = Leg.cacheCount + 1
            end
        end
    end
    if e == nil then return nil end
    if e.gen ~= Gen(kind) then Leg.stats.stale = Leg.stats.stale + 1; return nil end
    return e
end

local function CachePut(key, kind, rec)
    if Leg.cache[key] == nil then
        if Leg.cacheCount >= Leg.CACHE_MAX / 2 then
            local dropped = 0
            for _ in pairs(Leg.cacheOld) do dropped = dropped + 1 end
            Leg.stats.evictions = Leg.stats.evictions + dropped
            Leg.cacheOld, Leg.cache, Leg.cacheCount = Leg.cache, {}, 0
        end
        Leg.cacheCount = Leg.cacheCount + 1
    end
    Leg.cache[key] = { rec = rec, gen = Gen(kind) }
end

-- How many merged records are kept now.
function Leg.CacheSize()
    local n = 0
    for _ in pairs(Leg.cache) do n = n + 1 end
    for k in pairs(Leg.cacheOld) do if Leg.cache[k] == nil then n = n + 1 end end
    return n
end

---------------------------------------------------------------------------
-- 9015 Datasets: where reference data comes from. E:RegisterDataset(id, {
--   source = "QuestieDB data/Forever", version = "blob 7940d46...",
--   scope = "NPC names, levels and spawns", licence = "GPL-3.0",
--   build = "forever" (optional: the data profiles it applies to) })
-- A source names its dataset (source.dataset, or Leg.sourceDataset[id] for
-- sources registered elsewhere). A source with a dataset is used only when
-- the dataset is registered with all four of source, version, scope and
-- licence, and applies to this client; otherwise it is quarantined (left out
-- of every record and listed by E:QuarantinedSources()). A source marked
-- reference = true must name a dataset. Sources without one (your own
-- observations, other add-ons' facts) are used as before.
---------------------------------------------------------------------------
Leg.datasets = Leg.datasets or {}
Leg.sourceDataset = Leg.sourceDataset or {}
Leg.PROVENANCE = { "source", "version", "scope", "licence" }

function E:RegisterDataset(id, info)
    if type(id) ~= "string" or id == "" or type(info) ~= "table" then return false end
    Leg.datasets[id] = info
    Leg.admitted = nil
    Leg.Invalidate(nil)
    return true
end

function E:Dataset(id) return Leg.datasets[id] end

-- One provenance field; a field may be a function (a pack's version, read
-- when it's asked for).
function Leg.DatasetField(d, f)
    local v = d[f]
    if type(v) == "function" then
        local ok, r = pcall(v)
        v = ok and r or nil
    end
    return v
end

-- Is this source used? true, or false and why: "noDataset", "unknownDataset",
-- "noSource", "noVersion", "noScope", "noLicence", "otherBuild".
function Leg.Admit(sid, s)
    local did = s.dataset or Leg.sourceDataset[sid]
    if did == nil then
        if s.reference then return false, "noDataset" end
        return true
    end
    local d = Leg.datasets[did]
    if type(d) ~= "table" then return false, "unknownDataset", did end
    for _, f in ipairs(Leg.PROVENANCE) do
        local v = Leg.DatasetField(d, f)
        if type(v) ~= "string" or not v:match("%S") then
            return false, "no" .. f:sub(1, 1):upper() .. f:sub(2), did
        end
    end
    if not Leg.BuildOK(d.build) then return false, "otherBuild", did end
    return true, nil, did
end

-- { [sourceId] = true } for the sources in use, worked out once per change.
local function Admitted()
    local a = Leg.admitted
    if a and a.profile == Leg.profile then return a.ok end
    local ok, out = {}, {}
    for _, sid in ipairs(Leg.order) do
        local s = Leg.sources[sid]
        local yes, why, did = Leg.Admit(sid, s)
        if yes then ok[sid] = true else out[#out + 1] = { source = sid, dataset = did, reason = why } end
    end
    Leg.admitted = { profile = Leg.profile, ok = ok, out = out }
    return ok
end

-- The sources left out: { { source, dataset, reason }, ... }.
function E:QuarantinedSources()
    Admitted()
    local out = {}
    for _, q in ipairs(Leg.admitted.out) do out[#out + 1] = { source = q.source, dataset = q.dataset, reason = q.reason } end
    return out
end

---------------------------------------------------------------------------
-- 9.0 (9287) Reference adapter conformance: one registered source (an
-- adapter between a data set and the entity layer) checked the way the
-- layer will use it. E:CheckEntitySource(id, samples) returns findings
-- { check, ok, detail } for:
--   kinds       it says which kinds it knows (a list of known kinds)
--   provenance  its data set is registered with source, version, scope and
--               licence (Leg.Admit); a source with no data set passes only
--               when it isn't marked reference = true
--   build       it, or its data set, names the client profile it applies to
--               ("forever", a list, or "any"), and that profile is this one
--   errors      no sample raises an error
--   schema      every field of every sample record is valid (Leg.CleanRecord
--               leaves nothing out), and a record that names its kind or id
--               names the one asked for
--   stable      asking twice for the same id gives the same record
-- samples = { { kind, id }, ... } (ids the adapter should know). Nothing
-- is cached or noted; the source's own get is called, twice per sample.
---------------------------------------------------------------------------
Leg.KNOWN_KINDS = { quest = true, npc = true, item = true, spell = true, object = true, place = true, zone = true, recipe = true, faction = true }

local function SameRecord(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if b[k] == nil or not Leg.Same(type(k) == "string" and k or "", v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

function E:CheckEntitySource(sid, samples)
    local s = Leg.sources[sid]
    if type(s) ~= "table" then return nil, "no such source" end
    local out = {}
    local function add(check, ok, detail) out[#out + 1] = { check = check, ok = ok and true or false, detail = detail or "" } end
    -- kinds
    local kinds, badKind = 0, nil
    for k, v in pairs(type(s.kinds) == "table" and s.kinds or {}) do
        local kind = type(k) == "number" and v or (v and k)
        if Leg.KNOWN_KINDS[kind] then kinds = kinds + 1 else badKind = tostring(kind) end
    end
    add("kinds", kinds > 0 and not badKind, badKind and ("unknown kind " .. badKind) or (kinds == 0 and "no kinds listed" or nil))
    -- provenance
    local admitted, why, did = Leg.Admit(sid, s)
    local reasonOk = admitted or why == "otherBuild"
    add("provenance", reasonOk, (not reasonOk) and (tostring(why) .. (did and (" (" .. did .. ")") or "")) or (did and ("data set " .. did) or "not reference data"))
    -- build
    local d = did and Leg.datasets[did]
    local b = s.build
    if b == nil and type(d) == "table" then b = d.build end
    local shaped = type(b) == "string" and b ~= "" or (type(b) == "table" and #b > 0)
    if type(b) == "table" then for _, v in ipairs(b) do if type(v) ~= "string" then shaped = false end end end
    if b == nil and not did and not s.reference then
        add("build", true, "not reference data")
    else
        add("build", shaped and Leg.BuildOK(b), not shaped and "no build scope named" or (not Leg.BuildOK(b) and "for another client" or nil))
    end
    -- errors, schema, stable
    local errors, bad, unstable = {}, {}, {}
    for _, smp in ipairs(type(samples) == "table" and samples or {}) do
        local kind, id = smp[1] or smp.kind, smp[2] or smp.id
        local label = tostring(kind) .. " " .. tostring(id)
        local ok1, r1 = pcall(s.get, kind, id)
        local ok2, r2 = pcall(s.get, kind, id)
        if not (ok1 and ok2) then errors[#errors + 1] = label .. ": " .. tostring(ok1 and r2 or r1)
        else
            if r1 ~= nil and type(r1) ~= "table" then bad[#bad + 1] = label .. ": not a record"
            elseif type(r1) == "table" then
                local _, nbad = Leg.CleanRecord(r1)
                if nbad > 0 then bad[#bad + 1] = ("%s: %d bad fields"):format(label, nbad) end
                if (r1.kind ~= nil and r1.kind ~= kind) or (r1.id ~= nil and not Leg.Same("id", r1.id, id)) then bad[#bad + 1] = label .. ": names another entity" end
            end
            if not SameRecord(r1, r2) then unstable[#unstable + 1] = label end
        end
    end
    add("errors", #errors == 0, table.concat(errors, "; "))
    add("schema", #bad == 0, table.concat(bad, "; "))
    add("stable", #unstable == 0, #unstable > 0 and ("changed between two asks: " .. table.concat(unstable, ", ")) or nil)
    return out
end

-- True when every finding passed.
function Leg.Conforms(findings)
    if type(findings) ~= "table" then return false end
    for _, f in ipairs(findings) do if not f.ok then return false end end
    return true
end

function E:Entity(kind, id)
    if type(kind) ~= "string" or kind == "" or not Leg.ValidId(id) then return nil end
    local key = tostring(kind) .. ":" .. tostring(id)
    Leg.PollRevisions()
    local hit = CacheGet(key, kind)
    if hit then
        Leg.stats.hits = Leg.stats.hits + 1
        return hit.rec or nil
    end
    Leg.stats.misses = Leg.stats.misses + 1
    local admitted = Admitted()
    local Asc = E.Ascension
    local rec = { kind = kind, id = id, sources = {}, conflicts = {}, fieldConfidence = {} }
    local found, best = false, {}
    for _, sid in ipairs(Leg.order) do
        local s = Leg.sources[sid]
        if s and admitted[sid] and (not s.kinds or s.kinds[kind]) and Leg.BuildOK(s.build) then
            local began = Asc and Asc.ClockMs and Asc.ClockMs()
            local ok, raw = pcall(s.get, kind, id)
            if began and E.NoteProviderBudget then
                E:NoteProviderBudget("entity", sid, (ok and type(raw) == "table") and 1 or 0, Asc.ClockMs() - began)
            end
            if not ok then
                Note("entity", sid, "error", raw)
            elseif type(raw) == "table" and Leg.BuildOK(raw.build) then
                local fields, bad = Leg.CleanRecord(raw)
                if bad > 0 then Note("entity", sid, "rejected", ("%s %s: %d bad fields"):format(kind, tostring(id), bad)) end
                if fields then
                    found = true
                    local trust = clamp(s.trust == nil and 0.6 or s.trust, 0, 1)
                    for field, value in pairs(fields) do
                        local list = rec.sources[field] or {}
                        rec.sources[field] = list
                        list[#list + 1] = { source = sid, value = value, trust = trust }
                        if not best[field] or trust > best[field] then best[field] = trust; rec[field] = value end
                    end
                end
            elseif raw ~= nil and type(raw) ~= "table" then
                Note("entity", sid, "rejected", "returned " .. type(raw) .. ", not a record")
            end
        end
    end
    if not found then CachePut(key, kind, false); return nil end
    for field, list in pairs(rec.sources) do
        local top = best[field]
        for _, v in ipairs(list) do
            if not Agree(field, v.value, rec[field]) then rec.conflicts[field] = true end
        end
        -- Sources that agree add to each other; the same source twice doesn't.
        local others = {}
        for _, v in ipairs(list) do others[v.source] = true end
        local n = 0
        for _ in pairs(others) do n = n + 1 end
        local c = top
        if n > 1 and not rec.conflicts[field] then c = math.min(1, top + 0.1 * (n - 1)) end
        if rec.conflicts[field] then c = c * 0.6 end
        rec.fieldConfidence[field] = c
    end
    rec.confidence, rec.missing = Leg.RecordConfidence(rec)
    rec.verified = rec.confidence >= Leg.VERIFIED
    CachePut(key, kind, rec)
    return rec
end

-- Forget merged records (a pack loaded, a source changed, a correction came in).
function E:ForgetEntities()
    Leg.cache, Leg.cacheOld, Leg.cacheCount = {}, {}, 0
    Leg.admitted = nil
    Leg.Invalidate(nil)
end

-- How sure we are about one entity: a number, or nil when nobody knows it.
function E:EntityConfidence(kind, id)
    local r = self:Entity(kind, id)
    return r and r.confidence or nil
end

-- How sure we are about one guide step: its quest and its place. A pickup is
-- as sure as where the quest is given, a hand-in as where it's handed in.
Leg.STEP_PLACE = { ACCEPT = "x", TURNIN = "endX" }
function E:StepConfidence(step)
    if type(step) ~= "table" then return nil end
    if step.verified == true then return 1 end
    local r = step.questId and self:Entity("quest", step.questId)
    local q = r and r.confidence
    local place = r and Leg.STEP_PLACE[step.action]
    if place and r.fieldConfidence[place] then q = r.fieldConfidence[place] end
    local c = self:CombineConfidence(q, step.confidence)
    if c == nil and step.x and step.y then c = 0.6 end
    return c
end

---------------------------------------------------------------------------
-- Guide checks
--
-- E:RegisterGuideCheck(id, fn, info)
--   fn(guide, ctx) returns a list of findings:
--     { idx = step number (optional), severity = 1 note | 2 warning | 3 error,
--       text = "plain words", evidence = "where this comes from" (optional),
--       fix = { field = value, ... } (optional proposed change to that step) }
--   info = { label = "short name", weight = how much it counts in a score (default 1) }
-- E:CheckGuide(guide, ctx) runs them all: findings sorted by step, each with
-- .check set. A check that errors is skipped.
-- E:GuideScore(guide, findings) is 0..100: 100 minus weighted findings per step.
---------------------------------------------------------------------------
-- info.replace = true replaces a check already registered under id (9.0 F06).
function E:RegisterGuideCheck(id, fn, info)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    local old = Leg.checks[id]
    if old and old.fn ~= fn and not (type(info) == "table" and info.replace == true) then
        Note("guideCheck", id, "duplicate", "")
        return false
    end
    if not Leg.checks[id] then Leg.checkOrder[#Leg.checkOrder + 1] = id end
    Leg.checks[id] = { fn = fn, info = info or {} }
    return true
end

function E:GuideChecks()
    local out = {}
    for _, id in ipairs(Leg.checkOrder) do out[#out + 1] = { id = id, label = Leg.checks[id].info.label or id } end
    return out
end

function E:CheckGuide(guide, ctx)
    local out = {}
    if type(guide) ~= "table" then return out end
    for _, id in ipairs(Leg.checkOrder) do
        local c = Leg.checks[id]
        local ok, list = pcall(c.fn, guide, ctx or {})
        if not ok then Note("guideCheck", id, "error", list) end
        if ok and type(list) == "table" then
            for _, f in ipairs(list) do
                if type(f) == "table" and f.text then
                    f.check = id
                    f.severity = clamp(f.severity or 1, 1, 3)
                    out[#out + 1] = f
                end
            end
        end
    end
    table.sort(out, function(a, b)
        local ia, ib = a.idx or 0, b.idx or 0
        if ia ~= ib then return ia < ib end
        if a.severity ~= b.severity then return a.severity > b.severity end
        return tostring(a.check) < tostring(b.check)
    end)
    return out
end

function E:GuideScore(guide, findings)
    findings = findings or self:CheckGuide(guide)
    local steps = type(guide) == "table" and type(guide.steps) == "table" and #guide.steps or 0
    if steps == 0 then return 0 end
    local cost = 0
    for _, f in ipairs(findings) do
        local c = Leg.checks[f.check]
        local w = c and tonumber(c.info.weight) or 1
        cost = cost + w * ({ 0.5, 2, 6 })[f.severity]
    end
    return math.floor(clamp(100 - 100 * cost / (steps * 2), 0, 100) + 0.5)
end
