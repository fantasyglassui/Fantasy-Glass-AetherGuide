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
    if x ~= x then x = lo end -- not a number (NaN)
    if x < lo then return lo elseif x > hi then return hi end
    return x
end
local function finite(n) return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge end
Asc.Finite = finite

---------------------------------------------------------------------------
-- Provider diagnostics (9.0 F06, F10). Every registry here and in
-- DataLayer.lua (opportunity sources, knowledge providers, entity sources,
-- guide checks) and every extension provider notes what went wrong with a
-- provider: a second registration under an id that's taken ("duplicate"), a
-- provider that raised an error ("error"), records left out because they
-- were malformed ("rejected"). One entry per registry, id and problem, with
-- a count; at most Asc.MAX_DIAGNOSTICS entries (the oldest goes first).
-- Kept for the session only. E:ProviderDiagnostics() lists them, newest first.
---------------------------------------------------------------------------
Asc.MAX_DIAGNOSTICS = 40
Asc.MAX_DETAIL = 160
Asc.diagnostics = Asc.diagnostics or {}
Asc.diagIndex = Asc.diagIndex or {}
Asc.HINTS = {
    duplicate = "the id is already registered; the first registration was kept. Pick another id, or pass { replace = true } to replace it on purpose.",
    error = "the provider raised an error and was skipped; fix the error, or turn off the add-on it belongs to.",
    rejected = "records were left out because they were malformed; check ids, numbers and field types.",
    incompatible = "the extension asks for a newer AetherGuide or API version than this one; it stays off until AetherGuide is updated.",
    unmet = "the extension's requires list names a service or client feature that isn't here; it stays off. Move it to optional if you can do without it.",
    deprecated = "this part of the API is going away; see API.GetDeprecations() or docs/API.md for its replacement and when it goes.",
}

local function Detail(text)
    text = tostring(text == nil and "" or text):gsub("[%c]", " ")
    if #text > Asc.MAX_DETAIL then text = text:sub(1, Asc.MAX_DETAIL) .. "..." end
    return text
end

-- registry: "opportunity", "knowledge", "entity", "guideCheck", "widget",
-- "extension"; problem: "duplicate", "error", "rejected" or "incompatible".
-- Returns the entry.
function E:NoteProviderProblem(registry, id, problem, detail)
    registry, id, problem = tostring(registry), tostring(id), tostring(problem)
    local key = registry .. "\0" .. id .. "\0" .. problem
    local now = time and time() or 0
    local d = Asc.diagIndex[key]
    if d then
        d.count, d.last, d.detail = d.count + 1, now, Detail(detail)
        return d
    end
    local list = Asc.diagnostics
    while #list >= Asc.MAX_DIAGNOSTICS do
        local old = table.remove(list, 1)
        Asc.diagIndex[old.key] = nil
    end
    d = { key = key, registry = registry, id = id, problem = problem, detail = Detail(detail), count = 1,
        first = now, last = now, owner = id:match("^ext:([^:]+):"), hint = Asc.HINTS[problem] }
    list[#list + 1] = d
    Asc.diagIndex[key] = d
    return d
end

-- Copies, newest first. owner: only those of one extension (its name).
function E:ProviderDiagnostics(owner)
    local out = {}
    for i = #Asc.diagnostics, 1, -1 do
        local d = Asc.diagnostics[i]
        if owner == nil or d.owner == owner then
            out[#out + 1] = { registry = d.registry, id = d.id, problem = d.problem, detail = d.detail,
                count = d.count, first = d.first, last = d.last, owner = d.owner, hint = d.hint }
        end
    end
    return out
end

function E:ClearProviderDiagnostics()
    Asc.diagnostics, Asc.diagIndex = {}, {}
end

-- One plain line per entry (English: for the bug report and add-on authors).
function E:ProviderDiagnosticLines(max)
    local out = {}
    for _, d in ipairs(self:ProviderDiagnostics()) do
        if max and #out >= max then break end
        local line = ("%s %s: %s x%d"):format(d.registry, d.id, d.problem, d.count)
        if d.detail ~= "" then line = line .. " (" .. d.detail .. ")" end
        out[#out + 1] = line
    end
    return out
end

---------------------------------------------------------------------------
-- 9.0 (9283) Provider budgets: for every provider (opportunity sources,
-- knowledge providers, entity sources, and so every extension's), how often
-- it ran this session, how many results it gave and how long it took. One
-- entry per registry and id, at most Asc.MAX_BUDGETS (the one used longest
-- ago goes first). Session only; nothing is saved. E:ProviderBudgets()
-- lists them, most time first; API.GetProviderBudget gives an extension
-- its own.
---------------------------------------------------------------------------
Asc.MAX_BUDGETS = 80
Asc.budgets = Asc.budgets or {}
Asc.budgetIndex = Asc.budgetIndex or {}

function Asc.ClockMs()
    if debugprofilestop then
        local ok,ms=pcall(debugprofilestop)
        if ok and finite(ms) and ms>=0 then return ms end
        return 0
    end
    if GetTime then return GetTime() * 1000 end
    return os and os.clock and os.clock() * 1000 or 0
end

-- One run of a provider: results it gave (a count) and ms it took. Returns the entry.
function E:NoteProviderBudget(registry, id, results, ms)
    registry, id = tostring(registry), tostring(id)
    local key = registry .. "\0" .. id
    local b = Asc.budgetIndex[key]
    if not b then
        local list = Asc.budgets
        while #list >= Asc.MAX_BUDGETS do
            local oldest, at = 1, list[1].lastRun
            for i, e in ipairs(list) do if e.lastRun < at then oldest, at = i, e.lastRun end end
            Asc.budgetIndex[table.remove(list, oldest).key] = nil
        end
        b = { key = key, registry = registry, id = id, owner = id:match("^ext:([^:]+):"), calls = 0, results = 0, ms = 0, maxMs = 0, lastRun = 0 }
        list[#list + 1] = b
        Asc.budgetIndex[key] = b
    end
    Asc.budgetTick = (Asc.budgetTick or 0) + 1
    ms = math.max(0, tonumber(ms) or 0)
    b.calls, b.results, b.ms, b.lastRun = b.calls + 1, b.results + math.max(0, tonumber(results) or 0), b.ms + ms, Asc.budgetTick
    if ms > b.maxMs then b.maxMs = ms end
    return b
end

-- Copies, most time first. owner: only one extension's.
function E:ProviderBudgets(owner)
    local out = {}
    for _, b in ipairs(Asc.budgets) do
        if owner == nil or b.owner == owner then
            out[#out + 1] = { registry = b.registry, id = b.id, owner = b.owner, calls = b.calls, results = b.results,
                ms = b.ms, maxMs = b.maxMs, avgMs = b.calls > 0 and b.ms / b.calls or 0 }
        end
    end
    table.sort(out, function(a, b2)
        if a.ms ~= b2.ms then return a.ms > b2.ms end
        return a.registry .. a.id < b2.registry .. b2.id
    end)
    return out
end

function E:ClearProviderBudgets() Asc.budgets, Asc.budgetIndex = {}, {} end

-- The one rule for a second registration under a taken id: the first stays
-- unless the caller says replace. Returns true when the new one may go in.
function Asc.MayRegister(registry, list, id, value, opts)
    local old = list[id]
    if old == nil or old == value then return true end
    if type(opts) == "table" and opts.replace == true then return true end
    E:NoteProviderProblem(registry, id, "duplicate", "")
    return false
end

-- Ids under "ext:<extension>:" belong to that extension (PublicAPI.lua makes
-- them); nobody else may register one. "ext:" .. name .. ":" .. localId.
function Asc.ExtensionId(name, localId) return "ext:" .. tostring(name) .. ":" .. tostring(localId) end
function Asc.ReservedId(id, opts)
    if type(id) ~= "string" or id:sub(1, 4) ~= "ext:" then return false end
    local owner = id:match("^ext:([^:]+):.")
    return not (owner and type(opts) == "table" and opts.extension == owner)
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
-- opts.replace = true replaces a source already registered under id (9.0
-- F06: without it the first one stays and the duplicate is noted).
function E:RegisterOpportunitySource(id, fn, opts)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    if Asc.ReservedId(id, opts) then E:NoteProviderProblem("opportunity", id, "rejected", "ids starting ext: belong to extensions"); return false end
    if not Asc.MayRegister("opportunity", Asc.sources, id, fn, opts) then return false end
    local previous=Asc.sources[id]
    Asc.sources[id] = fn
    local director=E.AdventureDirector
    if director and director.Forget and previous~=fn then director:Forget() end
    return true
end

-- One opportunity, checked (9.0 F07): the record or nil and why. Optional
-- fields, when given, must have the right kind: an id that is text or a
-- finite number, minutes a finite number from 0 (at most 10080, a
-- week), difficulty, reward and relevance finite numbers.
Asc.MAX_MINUTES = 10080
local function OptionalNumber(o, field, lo, hi)
    local v = o[field]
    if v == nil then return true end
    return finite(v) and v >= lo and v <= hi
end
function Asc.ValidOpportunity(o)
    if type(o) ~= "table" then return nil, "not a table" end
    local title = o.title
    if type(title) == "number" and finite(title) then title = tostring(title) end
    if type(title) ~= "string" or title:match("^%s*$") then return nil, "no title" end
    local id = o.id
    if id ~= nil then
        if type(id) == "number" then
            if not finite(id) then return nil, "id is not a finite number" end
        elseif type(id) ~= "string" or id == "" then return nil, "id is not text or a number" end
    end
    local m = o.minutes
    if m ~= nil and not (finite(m) and m >= 0 and m <= Asc.MAX_MINUTES) then return nil, "minutes is not a duration" end
    if not OptionalNumber(o, "difficulty", 0, 10) then return nil, "difficulty is not a number" end
    if not OptionalNumber(o, "reward", -1000, 1000) then return nil, "reward is not a number" end
    if not OptionalNumber(o, "relevance", -1000, 1000) then return nil, "relevance is not a number" end
    if o.kind ~= nil and type(o.kind) ~= "string" then return nil, "kind is not text" end
    if o.command ~= nil and type(o.command) ~= "string" then return nil, "command is not text" end
    o.title = title
    return o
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

-- A provider may reuse its own records between calls. Ranking a later
-- request must never rewrite a previously displayed command or explanation.
local function offerCopy(raw)
    if type(raw)~="table" then return nil,"not a table" end
    local record,n={},0
    for k,v in next,raw do
        n=n+1
        if n>64 then return nil,"oversized record" end
        if type(k)=="string" then record[k]=v end
    end
    return Asc.ValidOpportunity(record)
end
local function sourceNames()
    local ids={}
    for id in pairs(Asc.sources) do ids[#ids+1]=id end
    table.sort(ids)
    return ids
end
function E:Opportunities(ctx)
    ctx = ctx or {}
    local out, seen = {}, {}
    for _,id in ipairs(sourceNames()) do
        local fn=Asc.sources[id]
        local began = Asc.ClockMs()
        local ok, list = pcall(fn, ctx)
        local took, before = math.max(0,Asc.ClockMs() - began), #out
        if not ok then
            E:NoteProviderProblem("opportunity", id, "error", type(list)=="string" and list or "provider failed")
        elseif type(list) == "table" then
            local bad, why = 0, nil
            -- Public providers also have their own smaller input cap.
            for i=1,64 do
                local raw=rawget(list,i)
                if raw==nil then break end
                local o,reason=offerCopy(raw)
                if not o then
                    bad, why = bad + 1, why or reason
                else
                    o.source = id
                    o.id = o.id or (id .. ":" .. tostring(o.title))
                    if not seen[o.id] and not (Asc.dismissed and Asc.dismissed[o.id]) then
                        seen[o.id] = true
                        o.score = Asc.Score(o)
                        out[#out + 1] = o
                    end
                end
            end
            if rawget(list,65)~=nil then
                E:NoteProviderProblem("opportunity",id,"rejected","more than 64 suggestions")
            end
            if bad > 0 then E:NoteProviderProblem("opportunity", id, "rejected", ("%d left out: %s"):format(bad, why)) end
        elseif list ~= nil then
            E:NoteProviderProblem("opportunity", id, "rejected", "returned " .. type(list) .. ", not a list")
        end
        E:NoteProviderBudget("opportunity", id, #out - before, took)
        -- 10.1.2: asked in the background (the Director's note line), a
        -- source a frame. Every source in one go took long enough to stall
        -- the tracker ("script ran too long").
        if ctx.stepwise and coroutine.running() then coroutine.yield() end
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
-- opts.replace = true replaces the provider already there for kind (9.0 F06).
function E:RegisterKnowledgeProvider(kind, provider, opts)
    if type(kind) ~= "string" or kind == "" or type(provider) ~= "table" or type(provider.search) ~= "function" then return false end
    if not Asc.MayRegister("knowledge", Asc.providers, kind, provider, opts) then return false end
    Asc.providers[kind] = provider
    return true
end

-- One search result, checked (9.0 F08): the record or nil and why. A title
-- (text or a finite number), an id that is text, a finite number or a small
-- table, a finite score when given, and text for kind, detail, command.
-- Scores are 0..1; providers nudge them a little either way (an exact tool
-- name +0.05, a guide for the other faction -0.3), so -1..2 is allowed and
-- anything past that (or NaN, or text) is a broken score.
Asc.SCORE_MIN, Asc.SCORE_MAX = -1, 2
function Asc.ValidResult(r, kind)
    if type(r) ~= "table" then return nil, "not a table" end
    local title = r.title
    if type(title) == "number" and finite(title) then title = tostring(title) end
    if type(title) ~= "string" or title:match("^%s*$") then return nil, "no title" end
    local id = r.id
    if id ~= nil then
        local t = type(id)
        if t == "number" then
            if not finite(id) then return nil, "id is not a finite number" end
        elseif t ~= "string" and t ~= "table" then return nil, "id is a " .. t end
    end
    local sc = r.score
    if sc ~= nil and not (finite(sc) and sc >= Asc.SCORE_MIN and sc <= Asc.SCORE_MAX) then return nil, "score is not a number from 0 to 1" end
    if r.kind ~= nil and type(r.kind) ~= "string" then return nil, "kind is not text" end
    if r.detail ~= nil and type(r.detail) ~= "string" then return nil, "detail is not text" end
    if r.command ~= nil and type(r.command) ~= "string" then return nil, "command is not text" end
    r.title = title
    return r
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
    local began, before = Asc.ClockMs(), #out
    local ok, list = pcall(p.search, query, limit)
    local took = Asc.ClockMs() - began
    if not ok then
        E:NoteProviderProblem("knowledge", kind, "error", list)
    elseif type(list) == "table" then
        local bad, why = 0, nil
        for _, raw in ipairs(list) do
            local r, reason = Asc.ValidResult(raw, kind)
            if not r then
                bad, why = bad + 1, why or reason
            else
                r.kind = r.kind or kind
                local t = r.title:lower()
                r.score = r.score or ((t == query and 1) or (t:sub(1, #query) == query and 0.8) or 0.5)
                out[#out + 1] = r
            end
        end
        if bad > 0 then E:NoteProviderProblem("knowledge", kind, "rejected", ("%d left out: %s"):format(bad, why)) end
    elseif list ~= nil then
        E:NoteProviderProblem("knowledge", kind, "rejected", "returned " .. type(list) .. ", not a list")
    end
    E:NoteProviderBudget("knowledge", kind, #out - before, took)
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
    if not ok then E:NoteProviderProblem("knowledge", kind, "error", lines); return nil end
    return lines
end
