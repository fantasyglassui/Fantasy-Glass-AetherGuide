-- AetherGuide 7.0 (Ascension): the shared plug-in points every 7.0 feature uses.
--
--   Opportunities: anything worth doing now (a quest, a farm, a reputation turn-in,
--   a dungeon, a collection item) comes from a source registered here. The
--   Adventure Director ranks them all together, so features don't each build
--   their own "what next" list.
--
--   Knowledge: anything that can be looked up (a quest, an NPC, an item, a
--   recipe, a zone, a tool) comes from a provider registered here. Universal
--   search and the Knowledge Center ask every provider, so lookups aren't
--   duplicated per feature.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end

local Asc = E.Ascension or {}
E.Ascension = Asc
Asc.sources = Asc.sources or {}
Asc.providers = Asc.providers or {}

local function clamp(x, lo, hi)
    x = tonumber(x) or lo
    if x < lo then return lo elseif x > hi then return hi end
    return x
end

---------------------------------------------------------------------------
-- Opportunities
--
-- E:RegisterOpportunitySource(id, fn)
--   fn(ctx) returns a list of opportunities:
--   { id = "unique", kind = "quest"|"dungeon"|"farm"|"reputation"|"collection"|...,
--     title = "short text", why = "one line reason" (optional),
--     minutes = time it takes (optional), difficulty = 1 easy .. 3 hard (optional),
--     reward = 0..1, relevance = 0..1 (how well it fits the player's goals),
--     verified = true when it rests on checked data, false for an estimate,
--     command = "/ag word args" to act on it (optional), source = filled in here }
--   ctx is { level, map, x, y, goals = E.Goals list or nil, limit }.
-- A source that errors is skipped, never breaks the list.
---------------------------------------------------------------------------
function E:RegisterOpportunitySource(id, fn)
    if type(id) ~= "string" or type(fn) ~= "function" then return false end
    Asc.sources[id] = fn
    return true
end

-- The score that ranks opportunities: reward and fit, against time and difficulty.
-- Feedback (7.0 #96) can raise or lower a kind or an id: Asc.feedback[key] = -1..1.
function Asc.Score(o)
    local reward = clamp(o.reward or 0.5, 0, 1)
    local fit = clamp(o.relevance or 0.5, 0, 1)
    local minutes = clamp(o.minutes or 15, 1, 600)
    local hard = clamp(o.difficulty or 1, 1, 3)
    local s = (0.55 * reward + 0.45 * fit) / (1 + minutes / 60) / (0.75 + hard / 4)
    if o.verified == false then s = s * 0.9 end
    local fb = Asc.feedback
    if fb then
        local adj = (fb[o.id or ""] or 0) + (fb["kind:" .. tostring(o.kind)] or 0)
        s = s * (1 + clamp(adj, -1, 1) * 0.5)
    end
    return s
end

function E:Opportunities(ctx)
    ctx = ctx or {}
    local out, seen = {}, {}
    for id, fn in pairs(Asc.sources) do
        local ok, list = pcall(fn, ctx)
        if ok and type(list) == "table" then
            for _, o in ipairs(list) do
                if type(o) == "table" and o.title then
                    o.source = id
                    o.id = o.id or (id .. ":" .. tostring(o.title))
                    if not seen[o.id] and not (Asc.dismissed and Asc.dismissed[o.id]) then
                        seen[o.id] = true
                        o.score = Asc.Score(o)
                        out[#out + 1] = o
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return tostring(a.id) < tostring(b.id)
    end)
    local limit = tonumber(ctx.limit)
    if limit and #out > limit then for i = #out, limit + 1, -1 do out[i] = nil end end
    return out
end

---------------------------------------------------------------------------
-- Knowledge
--
-- E:RegisterKnowledgeProvider(kind, provider)
--   provider.search(query, limit) returns a list of
--     { kind = kind, id = any, title = "text", detail = "one line" (optional),
--       command = "/ag ..." (optional), score = 0..1 (optional) }
--   provider.inspect(id) (optional) returns a list of lines about one entry.
-- Queries are lower-cased plain text; providers do their own matching.
---------------------------------------------------------------------------
function E:RegisterKnowledgeProvider(kind, provider)
    if type(kind) ~= "string" or type(provider) ~= "table" or type(provider.search) ~= "function" then return false end
    Asc.providers[kind] = provider
    return true
end

function E:KnowledgeKinds()
    local out = {}
    for kind in pairs(Asc.providers) do out[#out + 1] = kind end
    table.sort(out)
    return out
end

function E:KnowledgeSearch(query, limit, kinds)
    query = tostring(query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if query == "" then return {} end
    limit = tonumber(limit) or 20
    local out = {}
    for kind, p in pairs(Asc.providers) do
        if not kinds or kinds[kind] then
            local ok, list = pcall(p.search, query, limit)
            if ok and type(list) == "table" then
                for _, r in ipairs(list) do
                    if type(r) == "table" and r.title then
                        r.kind = r.kind or kind
                        local t = tostring(r.title):lower()
                        r.score = r.score or ((t == query and 1) or (t:sub(1, #query) == query and 0.8) or 0.5)
                        out[#out + 1] = r
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.kind ~= b.kind then return tostring(a.kind) < tostring(b.kind) end
        return tostring(a.title) < tostring(b.title)
    end)
    for i = #out, limit + 1, -1 do out[i] = nil end
    return out
end

function E:KnowledgeInspect(kind, id)
    local p = Asc.providers[kind]
    if not (p and p.inspect) then return nil end
    local ok, lines = pcall(p.inspect, id)
    return ok and lines or nil
end
