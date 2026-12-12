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

function Asc.Normalize(query) return (tostring(query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")) end

-- One provider's results for a query, added to out.
function Asc.Collect(kind, p, query, limit, out)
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

-- Best first, cut to limit.
function Asc.Rank(out, limit)
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.kind ~= b.kind then return tostring(a.kind) < tostring(b.kind) end
        return tostring(a.title) < tostring(b.title)
    end)
    for i = #out, limit + 1, -1 do out[i] = nil end
    return out
end

-- The providers a search asks, in a fixed order.
function Asc.Kinds(kinds)
    local list = {}
    for kind in pairs(Asc.providers) do
        if not kinds or kinds[kind] then list[#list + 1] = kind end
    end
    table.sort(list)
    return list
end

function E:KnowledgeSearch(query, limit, kinds)
    query = Asc.Normalize(query)
    if query == "" then return {} end
    limit = tonumber(limit) or 20
    local out = {}
    for _, kind in ipairs(Asc.Kinds(kinds)) do Asc.Collect(kind, Asc.providers[kind], query, limit, out) end
    return Asc.Rank(out, limit)
end

---------------------------------------------------------------------------
-- 9043 Incremental search: the same search, one provider a step through the
-- background jobs (Foundation.lua's AddJob, within each frame's budget), so
-- typing in a search box never stops the game for the whole search.
--   local h = E:KnowledgeSearchAsync(query, limit, kinds, function(results, h) ... end, channel)
-- A new search on the same channel (default "search") cancels the one still
-- running there: its done function is never called. h:Cancel() stops it by
-- hand; h.done, h.cancelled, h.steps say where it is. The results are the
-- ones E:KnowledgeSearch gives for the same query (same providers, same
-- order, same ranking). Without background jobs it runs at once.
---------------------------------------------------------------------------
Asc.running = Asc.running or {}
Asc.searchStats = Asc.searchStats or { started = 0, cancelled = 0, finished = 0 }

function E:KnowledgeSearchAsync(query, limit, kinds, done, channel)
    channel = tostring(channel or "search")
    local old = Asc.running[channel]
    if old and not old.done then old:Cancel() end
    local h = { query = Asc.Normalize(query), channel = channel, steps = 0, results = {} }
    function h:Cancel()
        if self.done or self.cancelled then return end
        self.cancelled = true
        Asc.searchStats.cancelled = Asc.searchStats.cancelled + 1
        if Asc.running[self.channel] == self then Asc.running[self.channel] = nil end
    end
    Asc.running[channel] = h
    Asc.searchStats.started = Asc.searchStats.started + 1
    limit = tonumber(limit) or 20
    local list, i = Asc.Kinds(kinds), 0
    local function finish()
        h.done = true
        Asc.Rank(h.results, limit)
        if Asc.running[channel] == h then Asc.running[channel] = nil end
        Asc.searchStats.finished = Asc.searchStats.finished + 1
        if type(done) == "function" then pcall(done, h.results, h) end
    end
    if h.query == "" then finish(); return h end
    local function step()
        if h.cancelled then return true end
        i = i + 1
        h.steps = h.steps + 1
        local kind = list[i]
        if not kind then finish(); return true end
        local p = Asc.providers[kind]
        if p then Asc.Collect(kind, p, h.query, limit, h.results) end
        return false
    end
    Asc.serial = (Asc.serial or 0) + 1
    -- Each search is its own job; a cancelled one ends at its next step.
    if not (E.AddJob and E:AddJob("knowledgeSearch:" .. channel .. ":" .. Asc.serial, step, { owner = "Ascension" })) then
        while not step() do end
    end
    return h
end

function E:KnowledgeInspect(kind, id)
    local p = Asc.providers[kind]
    if not (p and p.inspect) then return nil end
    local ok, lines = pcall(p.inspect, id)
    return ok and lines or nil
end
