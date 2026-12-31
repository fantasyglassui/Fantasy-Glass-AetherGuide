-- AetherGuide 8.0 (8141, 8143, 8144, 8145, 8146, 8150): the public API other
-- add-ons call, AetherGuide.API. docs/API.md describes it for their authors.
--
--   * Versioned: API.VERSION goes up only when something is added; a name
--     that is here stays here and keeps its meaning within a major version.
--   * Safe: every function checks its arguments and returns nil (or false)
--     and a short reason instead of raising an error. Nothing returned is
--     one of AetherGuide's own tables (saved or not): it's always a copy, so
--     changing it changes nothing in AetherGuide.
--   * Isolated: everything another add-on hands in (data, suggestions, a home
--     row, a handler) belongs to an extension (Extensions.lua), runs only
--     while the player has it on, and a part that keeps failing is turned
--     off by itself.
--   * Honest: outside facts are trusted at most API.MAX_TRUST (never
--     "verified" on their own), and outside suggestions count as estimates
--     and say which add-on they came from.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local X = E.Extensions
local API = {}
E.API = API
API.VERSION = 3 -- 2 (9.0): GetDiagnostics, provider ids kept per extension, replace = true, CONTRACT
                -- 3 (9.0, 9281-9285): requires, CheckRequirements, GetProviderBudget, GetDeprecations, GetIsolationReport
API.MAX_TRUST = 0.6         -- outside facts never count as more than estimated
API.MAX_REWARD = 0.8        -- outside suggestions can't push everything else down
API.MAX_ITEMS = 10          -- suggestions per provider per ask
API.WIDGET_ITEMS = 6        -- chips per home row
API.WIDGET_ORDER = { 83, 99 } -- where outside home rows go (AetherGuide's own use up to 82)
API.KINDS = { quest = true, npc = true, item = true, spell = true, object = true, place = true, zone = true, recipe = true, faction = true }
API.EVENTS = { STEP_CHANGED = true, GUIDE_COMPLETED = true, EXTENSION_CHANGED = true }

local function clamp(x, lo, hi)
    x = tonumber(x)
    if not x or x ~= x then return nil end
    if x < lo then return lo elseif x > hi then return hi end
    return x
end
local function finite(n) return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge end
local Clean = X and X.Clean or function(s) return type(s) == "string" and s or nil end

-- An extension's own provider id: "ext:<extension>:<local id>" (9.0 F09).
-- Two extensions can both use the local id "main"; each gets its own.
local function ProviderId(name, localId)
    local Asc = E.Ascension
    return Asc and Asc.ExtensionId and Asc.ExtensionId(name, localId) or ("ext:" .. name .. ":" .. localId)
end
API.ProviderId = ProviderId
-- What a registration may say about replacing its own earlier one.
local function Opts(name, replace) return { extension = name, replace = replace == true } end

-- A deep copy of plain data (no functions), at most `depth` levels down.
local function Copy(v, depth)
    if type(v) ~= "table" then
        if type(v) == "function" or type(v) == "userdata" or type(v) == "thread" then return nil end
        return v
    end
    depth = depth or 6
    if depth <= 0 then return nil end
    local out = {}
    for k, val in pairs(v) do
        if type(k) == "string" or type(k) == "number" then out[k] = Copy(val, depth - 1) end
    end
    return out
end
API.Copy = Copy

-- Each public function takes its arguments with a dot (API.GetCurrentStep())
-- and with a colon (API:GetCurrentStep()) alike. 9.0 (9037): API.CONTRACT
-- names every one of them, in the order they come here; docs/API.md has a
-- row for each (tests/developer_platform_test.lua checks both ways). The
-- other functions on the table (API.INTERNAL) are AetherGuide's own helpers
-- and aren't promised to stay.
API.CONTRACT = {}
API.INTERNAL = { CleanFields = true, CleanOpportunity = true, CleanWidgetItem = true, Copy = true, ProviderId = true, Deprecate = true }

-- 9.0 (9284) Deprecations. API.DEPRECATED[name] = { since = "9.0",
-- replacement = "OtherName" (or a sentence), removal = "11.0", note }.
-- A deprecated function keeps working, unchanged, until its removal
-- version, which is never inside the major version it was deprecated in.
-- Each call is noted in the provider diagnostics as "deprecated" (registry
-- "api"), under the calling extension when the first argument names one
-- (GetDiagnostics(name) shows it), with the replacement and the removal.
-- GetDeprecations() lists them; docs/API.md has a row for each under
-- "Deprecations" (the test checks both ways).
API.DEPRECATED = API.DEPRECATED or {}

local function Major(v) return tonumber(tostring(v or ""):match("^(%d+)")) end

-- Marks a public function deprecated. true, or false and why.
function API.Deprecate(name, info)
    if type(name) ~= "string" or type(info) ~= "table" then return false, "Deprecate expects a name and { since, replacement, removal }" end
    local since, removal = Major(info.since), Major(info.removal)
    if not since or not removal then return false, "since and removal must be versions like \"9.0\"" end
    if removal <= since then return false, "removal must be in a later major version than since" end
    if type(info.replacement) ~= "string" or info.replacement == "" then return false, "say what to use instead" end
    API.DEPRECATED[name] = { since = tostring(info.since), replacement = info.replacement, removal = tostring(info.removal),
        note = type(info.note) == "string" and info.note or nil }
    return true
end

local function NoteDeprecated(name, d, first)
    if not E.NoteProviderProblem then return end
    local owner = type(first) == "string" and X and X:Get(first) and first or nil
    local id = owner and ProviderId(owner, name) or ("api:" .. name)
    E:NoteProviderProblem("api", id, "deprecated", ("%s is deprecated since %s and goes in %s; use %s"):format(name, d.since, d.removal, d.replacement))
end

local function Public(name, fn)
    if not API[name] then API.CONTRACT[#API.CONTRACT + 1] = name end
    API[name] = function(first, ...)
        local d = API.DEPRECATED[name]
        if first == API then
            if d then NoteDeprecated(name, d, (...)) end
            return fn(...)
        end
        if d then NoteDeprecated(name, d, first) end
        return fn(first, ...)
    end
end

-- The extension named owner: registered on first use when it isn't yet.
local function Ext(owner)
    if not X then return nil, "extensions are not available" end
    if type(owner) ~= "string" then return nil, "the first argument is your add-on's name" end
    local ext = X:Get(owner)
    if not ext then
        local why
        ext, why = X:Register({ name = owner }, true)
        if not ext then return nil, why end
    end
    -- 9.0 (9036): an extension that needs a newer AetherGuide adds nothing.
    if ext.blocked == "requires" then return nil, "this extension needs " .. tostring(ext.needs or "?") .. ", which isn't here, so nothing it adds is used" end
    if ext.blocked then return nil, "this extension needs a newer AetherGuide (" .. tostring(ext.needs or "?") .. "), so nothing it adds is used" end
    return ext
end

---------------------------------------------------------------------------
-- About AetherGuide (8150 too)
---------------------------------------------------------------------------
Public("GetVersion", function()
    return { api = API.VERSION, addon = E.PRODUCT_VERSION, build = E.BuildId and (E:BuildId()) or E.PRODUCT_VERSION,
        engine = E.ENGINE_VERSION, routeFormat = E.ROUTE_SCHEMA_VERSION }
end)

API.CAPABILITIES = { "guides", "steps", "progress", "opportunities", "knowledge", "entities", "confidence",
    "extensions", "dataProviders", "recommendationProviders", "homeWidgets", "guideValidation", "theme", "events", "diagnostics",
    "requirements", "budgets", "deprecations", "isolationReports" }

local function Theme()
    local cfg = E.GetGlassConfig and E.GetGlassConfig() or {}
    local bc, bg = cfg.borderColor or {}, cfg.bgColor or {}
    return { key = Clean(cfg.themeKey, 40), border = { bc[1], bc[2], bc[3], bc[4] }, background = { bg[1], bg[2], bg[3] },
        alpha = finite(cfg.bgAlpha) and cfg.bgAlpha or nil }
end
Public("GetTheme", Theme)

-- AetherGuide's side of the handshake: who it is and what it can do.
Public("GetProduct", function()
    local caps = {}
    for _, c in ipairs(API.CAPABILITIES) do caps[c] = true end
    return { name = "AetherGuide", title = "AetherGuide", version = E.PRODUCT_VERSION, build = E.BuildId and (E:BuildId()) or nil, api = API.VERSION,
        capabilities = caps, theme = Theme() }
end)

-- Another product says hello: { name, title, version, api, capabilities }.
-- Returns AetherGuide's side (GetProduct), or nil and a reason.
Public("Hello", function(info)
    if not X then return nil, "not available" end
    if type(info) ~= "table" or not X.ValidName(info.name) then return nil, "Hello expects { name = ..., version = ..., capabilities = { ... } }" end
    if not X:NoteProduct(info, "hello") then return nil, "too many products" end
    return API.GetProduct()
end)

Public("GetLinkedProducts", function() return X and X:Products() or {} end)

---------------------------------------------------------------------------
-- The guide and the step (8141)
---------------------------------------------------------------------------
local function GuideSummary(g)
    if type(g) ~= "table" then return nil end
    return { id = g.id, title = g.title, category = g.category, faction = g.faction, minLevel = g.minLevel,
        maxLevel = g.maxLevel, kind = g.kind, pack = g.pack, nextGuideId = g.nextGuideId,
        steps = type(g.steps) == "table" and #g.steps or 0, extension = g.extension }
end

Public("GetCurrentGuide", function()
    local g = E.GetActiveGuide and E:GetActiveGuide()
    local out = GuideSummary(g)
    if out and E.GetGuideProgressPercent then
        local ok, pct = pcall(E.GetGuideProgressPercent, E, g)
        out.percent = ok and pct or nil
    end
    return out
end)

local function StepInfo(step, idx, guide)
    if type(step) ~= "table" then return nil end
    local out = { index = idx, total = guide and #guide.steps or nil, guideId = guide and guide.id or nil,
        action = step.action, questId = step.questId, map = step.zoneMapId, x = step.x, y = step.y,
        note = step.note, optional = step.optional == true, itemId = step.itemId, level = step.level }
    if step.questId and E.QuestTitle then
        local ok, t = pcall(E.QuestTitle, E, step.questId)
        out.questName = ok and t or nil
    end
    if E.DescribeStep then
        local ok, t = pcall(E.DescribeStep, E, step)
        out.text = ok and t or nil
    end
    if E.StepConfidence then
        local ok, c = pcall(E.StepConfidence, E, step)
        if ok and c then out.confidence, out.confidenceLevel, out.confidenceLabel = c, E:ConfidenceLevel(c), E:ConfidenceLabel(c) end
    end
    return out
end

Public("GetCurrentStep", function()
    if not E.GetActiveStep then return nil end
    local ok, step, idx, guide = pcall(E.GetActiveStep, E)
    if not ok then return nil end
    return StepInfo(step, idx, guide)
end)

Public("GetProgress", function(guideId)
    local g
    if guideId == nil then g = E.GetActiveGuide and E:GetActiveGuide()
    elseif type(guideId) == "string" then g = E:GetGuide(guideId)
    else return nil, "GetProgress expects a guide id or nothing" end
    if not g then return nil, "no such guide" end
    local cdb = AetherGuideCharDB
    local idx = cdb and ((cdb.activeGuideId == g.id and cdb.stepIndex) or (type(cdb.guideProgress) == "table" and cdb.guideProgress[g.id])) or nil
    local pct = 0
    if E.GetGuideProgressPercent then local ok, p = pcall(E.GetGuideProgressPercent, E, g); pct = ok and p or 0 end
    return { guideId = g.id, step = tonumber(idx), steps = #g.steps, percent = pct, active = cdb and cdb.activeGuideId == g.id or false }
end)

Public("GetGuide", function(id, withSteps)
    if type(id) ~= "string" then return nil, "GetGuide expects a guide id" end
    local g = E:GetGuide(id)
    if not g then return nil, "no such guide" end
    local out = GuideSummary(g)
    if withSteps then out.stepList = Copy(g.steps, 6) end
    return out
end)

Public("ListGuides", function(filter)
    local out = {}
    local f = type(filter) == "table" and filter or {}
    for _, g in pairs(E:GetAllGuides() or {}) do
        if (not f.faction or g.faction == f.faction or g.faction == "Both")
            and (not f.level or ((g.minLevel or 1) <= f.level and (g.maxLevel or 255) >= f.level))
            and (not f.category or g.category == f.category) then
            out[#out + 1] = GuideSummary(g)
        end
    end
    table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return out
end)

---------------------------------------------------------------------------
-- What's worth doing, looking things up, facts and how sure they are
---------------------------------------------------------------------------
Public("GetOpportunities", function(limit)
    if not E.Opportunities then return {} end
    limit = clamp(limit, 1, 50) or 10
    local AD = E.AdventureDirector
    local list
    if AD and AD.List then
        local ok, l = pcall(AD.List, AD)
        list = ok and l or nil
    end
    if not list then local ok, l = pcall(E.Opportunities, E, { limit = limit }); list = ok and l or {} end
    local out = {}
    for i = 1, math.min(limit, #list) do
        local o = list[i]
        out[#out + 1] = { id = o.id, title = o.title, kind = o.kind, why = o.why, minutes = o.minutes,
            difficulty = o.difficulty, verified = o.verified, score = o.score, command = o.command, source = o.source,
            from = AD and AD.SOURCE_NAMES and AD.SOURCE_NAMES[o.source or ""] or o.source }
    end
    return out
end)

Public("Search", function(query, limit)
    if type(query) ~= "string" then return nil, "Search expects text" end
    if not E.KnowledgeSearch then return {} end
    local ok, list = pcall(E.KnowledgeSearch, E, query, clamp(limit, 1, 50) or 20)
    if not ok then return {} end
    local out = {}
    for _, r in ipairs(list) do
        out[#out + 1] = { kind = r.kind, id = Copy(r.id, 1), title = r.title, detail = r.detail,
            command = type(r.command) == "string" and r.command or nil, score = r.score }
    end
    return out
end)

Public("Inspect", function(kind, id)
    if type(kind) ~= "string" or id == nil then return nil, "Inspect expects a kind and an id" end
    return Copy(E.KnowledgeInspect and E:KnowledgeInspect(kind, id), 2)
end)

Public("GetEntity", function(kind, id)
    if not API.KINDS[kind] or id == nil then return nil, "GetEntity expects a kind (quest, npc, item, ...) and an id" end
    local r = E.Entity and E:Entity(kind, id)
    if not r then return nil end
    local out = Copy(r, 5)
    out.conflicts = nil
    local conflicts = {}
    for field in pairs(r.conflicts or {}) do conflicts[#conflicts + 1] = field end
    table.sort(conflicts)
    out.conflicts = conflicts
    out.confidenceLevel, out.confidenceLabel = E:ConfidenceLevel(r.confidence), E:ConfidenceLabel(r.confidence)
    return out
end)

-- How sure AetherGuide is about one thing: number 0..1, level word, words for players.
Public("GetConfidence", function(kind, id)
    if not API.KINDS[kind] or id == nil then return nil, "GetConfidence expects a kind and an id" end
    local c = E.EntityConfidence and E:EntityConfidence(kind, id)
    if not c then return nil end
    return c, E:ConfidenceLevel(c), E:ConfidenceLabel(c)
end)

Public("ConfidenceWords", function(c)
    if not finite(c) then return nil, "ConfidenceWords expects a number 0..1" end
    return E:ConfidenceLabel(c), E:ConfidenceLevel(c)
end)

---------------------------------------------------------------------------
-- Extensions (8142)
---------------------------------------------------------------------------
-- The handle an extension gets back: the same calls with its name filled in.
local function Handle(name)
    local h = { name = name }
    function h:IsOn() return X:IsOn(name) end
    function h:AddData(id, def) return API.RegisterDataProvider(name, id, def) end
    function h:AddRecommendations(id, fn, opts) return API.RegisterRecommendationProvider(name, id, fn, opts) end
    function h:AddHomeWidget(def) return API.RegisterHomeWidget(name, def) end
    function h:AddGuide(guide) return API.RegisterGuide(name, guide) end
    function h:On(event, fn) return API.OnEvent(name, event, fn) end
    function h:OnToggle(fn)
        if type(fn) ~= "function" then return false end
        local ext = X:Get(name)
        ext.toggles[#ext.toggles + 1] = fn
        return true
    end
    return h
end

Public("RegisterExtension", function(def)
    if not X then return nil, "extensions are not available" end
    local ext, why = X:Register(def)
    if not ext then return nil, why end
    return Handle(ext.name)
end)

Public("IsExtensionOn", function(name) return X and X:IsOn(name) or false end)

-- What went wrong with your providers this session (9.0 F10): newest first,
-- { registry, id, problem = "duplicate"|"error"|"rejected", detail, count,
--   first, last, hint }. Without a name: every extension's.
Public("GetDiagnostics", function(name)
    if not E.ProviderDiagnostics then return {} end
    if name ~= nil and type(name) ~= "string" then return nil, "GetDiagnostics expects your add-on's name or nothing" end
    local out = {}
    for _, d in ipairs(E:ProviderDiagnostics(name)) do
        if d.owner then out[#out + 1] = d end
    end
    return out
end)

Public("ListExtensions", function() return X and Copy(X:Rows(), 3) or {} end)

-- 9.0 (9281): what a requires list would find here, without registering:
-- { ok, missing = { names }, services, client, optional = { { name, ok } } }.
Public("CheckRequirements", function(requires)
    if not X then return nil, "extensions are not available" end
    if type(requires) ~= "table" then return nil, "CheckRequirements expects { services = { ... }, client = { ... }, optional = { ... } }" end
    local bad = X.CheckDef({ requires = requires })
    if bad then return nil, bad end
    return Copy(X.Manifest(requires), 3)
end)

-- 9.0 (9283): time and results per provider this session, most time first:
-- { registry, id, calls, results, ms, maxMs, avgMs }. Without a name: every
-- extension's (never AetherGuide's own).
Public("GetProviderBudget", function(name)
    if name ~= nil and type(name) ~= "string" then return nil, "GetProviderBudget expects your add-on's name or nothing" end
    if not E.ProviderBudgets then return {} end
    local out = {}
    for _, b in ipairs(E:ProviderBudgets(name)) do
        if b.owner then out[#out + 1] = { registry = b.registry, id = b.id, calls = b.calls, results = b.results, ms = b.ms, maxMs = b.maxMs, avgMs = b.avgMs } end
    end
    return out
end)

-- 9.0 (9284): every deprecated function: { { name, since, replacement, removal, note } }, by name.
Public("GetDeprecations", function()
    local out = {}
    for name, d in pairs(API.DEPRECATED) do
        out[#out + 1] = { name = name, since = d.since, replacement = d.replacement, removal = d.removal, note = d.note }
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end)

-- 9.0 (9285): your extension's isolation report, lines of plain text with
-- private values taken out, or nil and a reason.
Public("GetIsolationReport", function(name)
    if not X then return nil, "extensions are not available" end
    if type(name) ~= "string" then return nil, "GetIsolationReport expects your add-on's name" end
    local lines = X:IsolationReport(name)
    if not lines then return nil, "no extension called " .. name end
    return lines
end)

---------------------------------------------------------------------------
-- Facts from other add-ons (8143)
---------------------------------------------------------------------------
-- Fields whose kind is fixed; anything else may be text, a number or true/false.
API.FIELD_TYPES = { name = "string", map = "integer", x = "coord", y = "coord", level = "level",
    minLevel = "level", maxLevel = "level", zone = "string", faction = "string", npcId = "integer",
    questId = "integer", itemId = "integer" }
API.RESERVED = { kind = true, id = true, sources = true, conflicts = true, confidence = true, verified = true }

-- The fields of one record, checked: wrong kinds left out. Pure.
function API.CleanFields(fields)
    if type(fields) ~= "table" then return nil end
    local out, any = {}, false
    for k, v in pairs(fields) do
        if type(k) == "string" and #k <= 40 and not API.RESERVED[k] then
            local want, keep = API.FIELD_TYPES[k], nil
            if want == "string" then keep = Clean(v, 200)
            elseif want == "integer" then keep = finite(v) and v % 1 == 0 and v > 0 and v or nil
            elseif want == "coord" then keep = finite(v) and v >= 0 and v <= 100 and v or nil
            elseif want == "level" then keep = finite(v) and v % 1 == 0 and v >= 1 and v <= 255 and v or nil
            elseif type(v) == "string" then keep = Clean(v, 300)
            elseif finite(v) or type(v) == "boolean" then keep = v end
            if keep ~= nil then out[k] = keep; any = true end
        end
    end
    return any and out or nil
end

-- def = { kinds = { "quest", "npc" } or { quest = true }, get = function(kind, id), trust = 0..0.6,
--         replace = true to replace your own provider with this id }
Public("RegisterDataProvider", function(owner, id, def)
    local ext, why = Ext(owner)
    if not ext then return false, why end
    if type(id) ~= "string" or not X.ValidName(id) then return false, "the provider id must be 1-48 letters, digits, spaces, _ - or ." end
    if type(def) ~= "table" or type(def.get) ~= "function" then return false, "RegisterDataProvider expects { kinds = { ... }, get = function(kind, id) }" end
    local kinds, n = {}, 0
    if type(def.kinds) ~= "table" then return false, "kinds must list what you know: quest, npc, item, spell, object, place, zone, recipe or faction" end
    for k, v in pairs(def.kinds) do
        local kind = type(k) == "number" and v or (v and k)
        if not API.KINDS[kind] then return false, "unknown kind: " .. tostring(kind) end
        kinds[kind] = true; n = n + 1
    end
    if n == 0 then return false, "kinds is empty" end
    local trust = clamp(def.trust, 0, API.MAX_TRUST) or 0.5
    local sid = ProviderId(ext.name, id)
    local get = X:Wrap(ext.name, def.get, { "entity", sid })
    local ok = E:RegisterEntitySource(sid, {
        kinds = kinds, trust = trust, build = def.build,
        get = function(kind, eid) return API.CleanFields(get(kind, eid)) end,
    }, Opts(ext.name, def.replace))
    if not ok then return false, "you already have a data provider called " .. id .. "; pass replace = true to replace it" end
    ext.provides.data = ext.provides.data + 1
    return true
end)

---------------------------------------------------------------------------
-- Suggestions from other add-ons (8144)
---------------------------------------------------------------------------
-- One suggestion, checked, with its add-on named. Pure apart from the wrap.
function API.CleanOpportunity(o, name, sid)
    if type(o) ~= "table" then return nil end
    local title = Clean(o.title, 120)
    if not title then return nil end
    local out = { title = title, why = Clean(o.why, 200), source = sid, addon = name, verified = false }
    out.id = sid .. ":" .. (Clean(o.id, 80) or title)
    local kind = type(o.kind) == "string" and o.kind:match("^%l[%l_]*$") and #o.kind <= 24 and o.kind or "other"
    out.kind = kind
    out.minutes = clamp(o.minutes, 1, 600)
    out.difficulty = clamp(o.difficulty, 1, 3)
    out.reward = clamp(o.reward, 0, API.MAX_REWARD) or 0.4
    out.relevance = clamp(o.relevance, 0, API.MAX_REWARD) or 0.4
    if type(o.command) == "string" and o.command:match("^%s*/ag%s+%S") and #o.command <= 120 then out.command = o.command end
    if type(o.onClick) == "function" then out.act = X:Wrap(name, o.onClick) end
    return out
end

-- fn(ctx) returns a list of { title, why, kind, minutes, difficulty, reward,
-- relevance, id, command = "/ag ...", onClick = function() }.
-- opts = { replace = true } replaces your own provider with this id.
Public("RegisterRecommendationProvider", function(owner, id, fn, opts)
    local ext, why = Ext(owner)
    if not ext then return false, why end
    if type(id) ~= "string" or not X.ValidName(id) then return false, "the provider id must be 1-48 letters, digits, spaces, _ - or ." end
    if type(fn) ~= "function" then return false, "RegisterRecommendationProvider expects a function(ctx)" end
    if not E.RegisterOpportunitySource then return false, "suggestions are not available" end
    local name = ext.name
    local sid = ProviderId(name, id)
    local call = X:Wrap(name, fn, { "opportunity", sid })
    local ok = E:RegisterOpportunitySource(sid, function(ctx)
        local c = type(ctx) == "table" and { level = ctx.level, map = ctx.map, x = ctx.x, y = ctx.y, minutes = ctx.minutes, limit = ctx.limit } or {}
        local list = call(c)
        local out = {}
        if type(list) ~= "table" then return out end
        -- Count input positions too. A long invalid prefix must not keep the
        -- next provider waiting indefinitely.
        for i=1,64 do
            if #out>=API.MAX_ITEMS then break end
            local o=rawget(list,i)
            if o==nil then break end
            local clean = API.CleanOpportunity(o, name, sid)
            if clean then out[#out + 1] = clean end
        end
        return out
    end, Opts(name, type(opts) == "table" and opts.replace))
    if not ok then return false, "you already have a recommendation provider called " .. id .. "; pass { replace = true } to replace it" end
    local AD = E.AdventureDirector
    if AD and AD.SOURCE_NAMES then AD.SOURCE_NAMES[sid] = (L["%s (another add-on)"]):format(ext.title) end
    ext.provides.recommendations = ext.provides.recommendations + 1
    return true
end)

---------------------------------------------------------------------------
-- A row on the dashboard's home (8145)
---------------------------------------------------------------------------
local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_Gear_01"

function API.CleanWidgetItem(item, name)
    if type(item) == "string" or type(item) == "number" then item = { text = item } end
    if type(item) ~= "table" then return nil end
    local text = Clean(item.text, 48)
    if not text then return nil end
    local lines = {}
    if type(item.tip) == "string" then lines[1] = Clean(item.tip, 200)
    elseif type(item.tip) == "table" then
        for i = 1, math.min(6, #item.tip) do lines[#lines + 1] = Clean(item.tip[i], 200) end
    end
    local icon = type(item.icon) == "string" and item.icon:match("^Interface[\\/][%w_\\/%-]+$") and item.icon or DEFAULT_ICON
    local out = { text = text, icon = icon, addon = name }
    out.tip = function() return text, lines end
    local cmd = type(item.command) == "string" and item.command:match("^%s*/ag%s+%S") and item.command or nil
    if type(item.onClick) == "function" then
        out.click = X:Wrap(name, item.onClick)
    elseif cmd then
        -- A row still on screen after its add-on was turned off does nothing (9038).
        out.click = function()
            if not X:IsOn(name) then return end
            local KC = E.KnowledgeCenter
            if KC and KC.RunCommand then KC.RunCommand(cmd) end
        end
    end
    return out
end

-- def = { id, title, order = 83..99, items = function() return { "text" or { text, tip, icon, command, onClick }, ... } end,
--         replace = true to replace your own row with this id }
Public("RegisterHomeWidget", function(owner, def)
    local ext, why = Ext(owner)
    if not ext then return false, why end
    if type(def) ~= "table" or type(def.items) ~= "function" then return false, "RegisterHomeWidget expects { id = ..., title = ..., items = function() }" end
    local id = def.id or "main"
    if type(id) ~= "string" or not X.ValidName(id) then return false, "the widget id must be 1-48 letters, digits, spaces, _ - or ." end
    local title = Clean(def.title, 40)
    if not title then return false, "the widget needs a title" end
    local D = E.Dashboard
    if not (D and D.AddHomeSection) then return false, "the dashboard is not available" end
    local name = ext.name
    local wid = ProviderId(name, id)
    ext.widgets = ext.widgets or {}
    if ext.widgets[id] and def.replace ~= true then
        if E.NoteProviderProblem then E:NoteProviderProblem("widget", wid, "duplicate", "") end
        return false, "you already have a home row called " .. id .. "; pass replace = true to replace it"
    end
    local items = X:Wrap(name, def.items, { "widget", wid })
    local order = math.floor(clamp(def.order, API.WIDGET_ORDER[1], API.WIDGET_ORDER[2]) or 95)
    local fresh = not ext.widgets[id]
    ext.widgets[id] = true
    ext.widgetDefs = ext.widgetDefs or {}
    local section = { id = wid, order = order, head = title, addon = name,
        items = function(entries)
            local list = items()
            local out = {}
            if type(list) ~= "table" then return out end
            for _, item in ipairs(list) do
                if #out >= API.WIDGET_ITEMS then break end
                local clean = API.CleanWidgetItem(item, name)
                if clean then out[#out + 1] = clean end
            end
            return out
        end }
    ext.widgetDefs[id] = section
    -- On the home only while the extension is on (9038): see EXTENSION_CHANGED below.
    if X:IsOn(name) or not D.RemoveHomeSection then D:AddHomeSection(section) end
    if fresh then ext.provides.widget = ext.provides.widget + 1 end
    return true
end)

-- An extension turned off takes its rows off the home (and out of
-- Customize); turned back on, they come back where they were.
if E.RegisterCallback then
    E:RegisterCallback("EXTENSION_CHANGED", function(name, on)
        local ext = X and X:Get(name)
        local D = E.Dashboard
        if not (ext and ext.widgetDefs and D and D.AddHomeSection) then return end
        for _, section in pairs(ext.widgetDefs) do
            if on then D:AddHomeSection(section)
            elseif D.RemoveHomeSection then D:RemoveHomeSection(section.id) end
        end
    end)
end

---------------------------------------------------------------------------
-- Guides from other add-ons, and checking a guide (8146)
---------------------------------------------------------------------------
-- The report of GuideFormat.lua, plus the shared guide checks (DataLayer.lua)
-- as notes and warnings.
Public("ValidateGuide", function(guide)
    local GF = E.GuideFormat
    if not GF then return nil, "not available" end
    local report = GF.Validate(guide)
    if report.ok and E.CheckGuide and type(guide) == "table" then
        local ok, findings = pcall(E.CheckGuide, E, guide)
        if ok then
            for _, f in ipairs(findings) do
                local sev = math.min(2, f.severity or 1)
                if sev == 2 then report.warnings = report.warnings + 1 else report.notes = report.notes + 1 end
                report.problems[#report.problems + 1] = { severity = sev, step = f.idx, text = tostring(f.text), check = f.check }
            end
        end
    end
    return report
end)

-- A guide from another add-on: checked, copied, and listed with the
-- extension. Returns true, report; or false, report (or a reason).
Public("RegisterGuide", function(owner, guide)
    local ext, why = Ext(owner)
    if not ext then return false, why end
    local report = API.ValidateGuide(guide)
    if not report or not report.ok then return false, report end
    if E:GetGuide(guide.id) and not ext.guides[guide.id] then return false, "a guide with this id is already there" end
    local copy = E.CopyRouteData and E:CopyRouteData(guide) or Copy(guide, 12)
    copy.extension = ext.name
    ext.guides[guide.id] = copy
    if X:IsOn(ext.name) and not E:GetGuide(copy.id) then
        local ok, res = pcall(E.RegisterGuide, E, copy)
        if not ok or res == false then ext.guides[guide.id] = nil; return false, tostring(res) end
    end
    ext.provides.guides = ext.provides.guides + 1
    return true, report
end)

-- An extension's guides come and go with it.
if E.RegisterCallback then
    E:RegisterCallback("EXTENSION_CHANGED", function(name, on)
        local ext = X and X:Get(name)
        if not ext then return end
        for id, g in pairs(ext.guides) do
            if on and not E:GetGuide(id) then pcall(E.RegisterGuide, E, g)
            elseif not on and E:GetGuide(id) == g then E:UnregisterGuide(id) end
        end
    end)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local handlers = {}   -- event -> { { name, fn }, ... }

local function Dispatch(event, ...)
    local list = handlers[event]
    if not list or #list == 0 then return end
    -- Fix the delivery boundary before calling extensions. Give each one
    -- its own copy so an edit cannot change the next extension's view.
    for i=1,#list do
        local h=list[i]
        if event=="STEP_CHANGED" then E:Deliver(X.Owner(h[1]),h[2],Copy((...),3))
        else E:Deliver(X.Owner(h[1]),h[2],...) end
    end
end

-- fn gets: STEP_CHANGED (step info as in GetCurrentStep), GUIDE_COMPLETED
-- (guide id), EXTENSION_CHANGED (name, on).
Public("OnEvent", function(owner, event, fn)
    local ext, why = Ext(owner)
    if not ext then return false, why end
    if not API.EVENTS[event] then return false, "unknown event: " .. tostring(event) end
    if type(fn) ~= "function" then return false, "OnEvent expects a function" end
    handlers[event] = handlers[event] or {}
    local list = handlers[event]
    for _,h in ipairs(list) do
        if h[1]==ext.name and h[3]==fn then return true end
    end
    if #list >= 100 then return false, "too many handlers" end
    list[#list + 1] = { ext.name, X:Wrap(ext.name, fn), fn }
    ext.provides.events = ext.provides.events + 1
    return true
end)

if E.RegisterCallback then
    E:RegisterCallback("STEP_CHANGED", function(guide, step, idx)
        if not handlers.STEP_CHANGED or #handlers.STEP_CHANGED == 0 then return end
        Dispatch("STEP_CHANGED", StepInfo(step, idx, guide))
    end)
    E:RegisterCallback("GUIDE_COMPLETED", function(guide)
        Dispatch("GUIDE_COMPLETED", type(guide) == "table" and guide.id or guide)
    end)
    E:RegisterCallback("EXTENSION_CHANGED", function(name, on) Dispatch("EXTENSION_CHANGED", name, on) end)
end
