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

function E:RegisterEntitySource(id, source)
    if type(id) ~= "string" or type(source) ~= "table" or type(source.get) ~= "function" then return false end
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

local function Agree(field, a, b)
    if a == b then return true end
    if type(a) == "number" and type(b) == "number" then
        return math.abs(a - b) <= (Leg.SAME[field] or 0)
    end
    return false
end

function E:Entity(kind, id)
    if kind == nil or id == nil then return nil end
    Leg.cache = Leg.cache or {}
    local key = tostring(kind) .. ":" .. tostring(id)
    local hit = Leg.cache[key]
    if hit ~= nil then return hit or nil end
    local rec = { kind = kind, id = id, sources = {}, conflicts = {}, fieldConfidence = {} }
    local found, best = false, {}
    for _, sid in ipairs(Leg.order) do
        local s = Leg.sources[sid]
        if s and (not s.kinds or s.kinds[kind]) and Leg.BuildOK(s.build) then
            local ok, fields = pcall(s.get, kind, id)
            if ok and type(fields) == "table" and Leg.BuildOK(fields.build) then
                found = true
                local trust = clamp(s.trust or 0.6, 0, 1)
                for field, value in pairs(fields) do
                    if field ~= "kind" and field ~= "id" and field ~= "build" then
                        local list = rec.sources[field] or {}
                        rec.sources[field] = list
                        list[#list + 1] = { source = sid, value = value, trust = trust }
                        if not best[field] or trust > best[field] then best[field] = trust; rec[field] = value end
                    end
                end
            end
        end
    end
    if not found then Leg.cache[key] = false; return nil end
    local low = 1
    for field, list in pairs(rec.sources) do
        local top = best[field]
        for _, v in ipairs(list) do
            if not Agree(field, v.value, rec[field]) then rec.conflicts[field] = true end
        end
        local c = top
        if #list > 1 and not rec.conflicts[field] then c = math.min(1, top + 0.1 * (#list - 1)) end
        if rec.conflicts[field] then c = c * 0.6 end
        rec.fieldConfidence[field] = c
        if field == "name" or field == "map" or field == "x" or field == "y" or field == "level" then low = math.min(low, c) end
    end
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
function E:RegisterGuideCheck(id, fn, info)
    if type(id) ~= "string" or type(fn) ~= "function" then return false end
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
