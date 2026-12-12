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
    Leg.cache = nil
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
-- Confidence of a whole record (9.0 F02). It's the least sure of the fields
-- that say what and where the thing is (Leg.KEY_FIELDS for its kind) that
-- the record has; a record with none of them is as sure as its least sure
-- field. So a record that only a 0.1-trust source knows (say, a recipe's
-- reagents) is 0.1 sure, never 1.
---------------------------------------------------------------------------
Leg.KEY_FIELDS = {
    quest = { "name", "map", "x", "y", "level" },
    npc = { "name", "map", "x", "y", "level" },
    item = { "name" },
    spell = { "name" },
    object = { "name", "map", "x", "y" },
    place = { "name", "map", "x", "y" },
    zone = { "name", "map" },
    recipe = { "name", "profession", "skill", "reagents", "makes" },
    faction = { "name" },
}
Leg.DEFAULT_KEY_FIELDS = { "name", "map", "x", "y", "level" }

function Leg.RecordConfidence(kind, fieldConfidence)
    local keys = Leg.KEY_FIELDS[kind] or Leg.DEFAULT_KEY_FIELDS
    local low
    for _, f in ipairs(keys) do
        local c = fieldConfidence[f]
        if c then low = math.min(low or 1, c) end
    end
    if low == nil then
        for _, c in pairs(fieldConfidence) do low = math.min(low or 1, c) end
    end
    return low or 0
end

local function Agree(field, a, b)
    if a == b then return true end
    if type(a) == "number" and type(b) == "number" then
        return math.abs(a - b) <= (Leg.SAME[field] or 0)
    end
    return false
end

function E:Entity(kind, id)
    if type(kind) ~= "string" or kind == "" or not Leg.ValidId(id) then return nil end
    Leg.cache = Leg.cache or {}
    local key = tostring(kind) .. ":" .. tostring(id)
    local hit = Leg.cache[key]
    if hit ~= nil then return hit or nil end
    local rec = { kind = kind, id = id, sources = {}, conflicts = {}, fieldConfidence = {} }
    local found, best = false, {}
    for _, sid in ipairs(Leg.order) do
        local s = Leg.sources[sid]
        if s and (not s.kinds or s.kinds[kind]) and Leg.BuildOK(s.build) then
            local ok, raw = pcall(s.get, kind, id)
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
    if not found then Leg.cache[key] = false; return nil end
    for field, list in pairs(rec.sources) do
        local top = best[field]
        for _, v in ipairs(list) do
            if not Agree(field, v.value, rec[field]) then rec.conflicts[field] = true end
        end
        local c = top
        if #list > 1 and not rec.conflicts[field] then c = math.min(1, top + 0.1 * (#list - 1)) end
        if rec.conflicts[field] then c = c * 0.6 end
        rec.fieldConfidence[field] = c
    end
    local low = Leg.RecordConfidence(kind, rec.fieldConfidence)
    rec.confidence = low
    rec.verified = low >= Leg.VERIFIED
    Leg.cache[key] = rec
    return rec
end

-- Forget merged records (a pack loaded, a source changed, a correction came in).
function E:ForgetEntities() Leg.cache = nil end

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
