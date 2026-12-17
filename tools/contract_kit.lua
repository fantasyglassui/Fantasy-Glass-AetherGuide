-- The extension contract test kit (9.0, 9282): test an add-on that extends
-- AetherGuide without the game and without AetherGuide. It has a minimal
-- stand-in for AetherGuide.API with one fixture for every function in the
-- public contract (docs/API.md, "The contract"): an example call that must
-- work, the shape of what it gives back, and a call that must be refused.
--
--   local Kit = dofile("tools/contract_kit.lua")
--   Kit.install()                        -- AetherGuide.API is the stand-in
--   dofile("MyExtension.lua")            -- your add-on registers itself
--   assert(Kit.registered.data[1].id == "npcs")
--   local failures = Kit.Check(AetherGuide.API)   -- {} when every contract holds
--
-- Kit.Check runs the same fixtures against any API: the stand-in, or the
-- real one in a test (tests/developer_kit_test.lua runs both, so the kit
-- can't drift from AetherGuide). Kit.registered lists what was registered:
-- extensions, data, recommendations, widgets, guides, events. Kit.reset()
-- empties it. The stand-in only checks arguments and gives back fixed,
-- plain sample data; it never calls a provider you hand it unless you ask
-- (Kit.run("recommendations", ctx) calls your suggestion functions,
-- Kit.run("data", kind, id) your data providers, Kit.fire(event, ...) your
-- event handlers). WoW: Forever only, like AetherGuide.
local Kit = { VERSION = 1, API_VERSION = 3 }

local function Copy(v)
    if type(v) ~= "table" then return v end
    local o = {}
    for k, x in pairs(v) do o[k] = Copy(x) end
    return o
end
local function str(x) return type(x) == "string" and x ~= "" end
local function fn(x) return type(x) == "function" end
local function tbl(x) return type(x) == "table" end
local function name(x) return type(x) == "string" and #x >= 1 and #x <= 48 and x:match("^[%w][%w _%-%.]*$") ~= nil end
local KINDS = { quest = true, npc = true, item = true, spell = true, object = true, place = true, zone = true, recipe = true, faction = true }
local EVENTS = { STEP_CHANGED = true, GUIDE_COMPLETED = true, EXTENSION_CHANGED = true }

local GUIDE = { id = "contract_kit_tour", title = "Contract kit tour", category = "Add-ons", faction = "Both", minLevel = 1, maxLevel = 10,
    steps = { { action = "TRAVEL", zoneMapId = 1429, x = 41.2, y = 66.0, note = "Walk to the lake.", stepId = "lake" } } }
Kit.GUIDE = GUIDE
local EXT = "ContractKit"
local function noop() end

-- name -> { call = { args }, returns = shape, refuse = { args } or nil, sample = what the stand-in gives back }
-- A shape: "table", "list", "boolean", "number", "string", "true", "any"; a ? after it allows nil;
-- { "table", fields = { field = shape } } checks fields too. A refusal is nil or false plus a reason
-- (text, or the guide report for ValidateGuide and RegisterGuide).
Kit.FIXTURES = {
    GetVersion = { call = {}, returns = { "table", fields = { api = "number", routeFormat = "any" } },
        sample = { api = 3, addon = "9.0.0", build = "9.0.0", engine = 90000, routeFormat = 2 } },
    GetTheme = { call = {}, returns = "table", sample = { key = "glass", border = { 1, 1, 1, 1 }, background = { 0, 0, 0 }, alpha = 0.8 } },
    GetProduct = { call = {}, returns = { "table", fields = { name = "string", api = "number", capabilities = "table" } },
        sample = { name = "AetherGuide", title = "AetherGuide", version = "9.0.0", api = 3, capabilities = { guides = true } } },
    Hello = { call = { { name = "ContractKitProduct", version = "1.0", capabilities = { "theme" } } }, refuse = { 5 },
        returns = { "table", fields = { name = "string" } }, check = function(info) return tbl(info) and name(info.name) end,
        sample = { name = "AetherGuide", title = "AetherGuide", version = "9.0.0", api = 3, capabilities = { guides = true } } },
    GetLinkedProducts = { call = {}, returns = "list", sample = {} },
    GetCurrentGuide = { call = {}, returns = "table?", sample = { id = GUIDE.id, title = GUIDE.title, steps = 1, percent = 0 } },
    GetCurrentStep = { call = {}, returns = "table?", sample = { index = 1, total = 1, guideId = GUIDE.id, action = "TRAVEL", map = 1429, x = 41.2, y = 66.0 } },
    GetProgress = { call = { GUIDE.id }, refuse = { 5 }, returns = "table?", check = function(id) return id == nil or str(id) end,
        sample = { guideId = GUIDE.id, step = 1, steps = 1, percent = 0, active = true } },
    GetGuide = { call = { GUIDE.id }, refuse = { 5 }, returns = "table?", check = str, sample = { id = GUIDE.id, title = GUIDE.title, steps = 1 } },
    ListGuides = { call = { { faction = "Both" } }, returns = "list", sample = { { id = GUIDE.id, title = GUIDE.title, steps = 1 } } },
    GetOpportunities = { call = { 3 }, returns = "list", sample = {} },
    Search = { call = { "lake", 5 }, refuse = { 5 }, returns = "list", check = str, sample = {} },
    Inspect = { call = { "quest", 1 }, refuse = { 5 }, returns = "any", check = function(k, id) return str(k) and id ~= nil end, sample = nil },
    GetEntity = { call = { "npc", 424242 }, refuse = { "nope", 1 }, returns = "table?", check = function(k, id) return KINDS[k] and id ~= nil end,
        sample = { kind = "npc", id = 424242, name = "Sample Fisher", confidence = 0.5, conflicts = {} } },
    GetConfidence = { call = { "npc", 424242 }, refuse = { "nope", 1 }, returns = "number?", check = function(k, id) return KINDS[k] and id ~= nil end, sample = 0.5 },
    ConfidenceWords = { call = { 0.9 }, refuse = { "x" }, returns = "string", check = function(c) return type(c) == "number" and c == c end, sample = "Verified" },
    RegisterExtension = { call = { { name = EXT, version = "1.0.0", api = 3, replace = true } }, refuse = { 5 }, returns = "table",
        check = function(def) return tbl(def) and name(def.name) end },
    IsExtensionOn = { call = { EXT }, returns = "boolean", sample = true },
    GetDiagnostics = { call = { EXT }, refuse = { 5 }, returns = "list", check = function(n) return n == nil or str(n) end, sample = {} },
    ListExtensions = { call = {}, returns = "list", sample = {} },
    CheckRequirements = { call = { { services = { "guides" } } }, refuse = { 5 }, returns = { "table", fields = { ok = "boolean", missing = "list" } },
        check = tbl, sample = { ok = true, missing = {}, services = { { name = "guides", ok = true } }, client = {}, optional = {} } },
    GetProviderBudget = { call = { EXT }, refuse = { 5 }, returns = "list", check = function(n) return n == nil or str(n) end, sample = {} },
    GetDeprecations = { call = {}, returns = "list", sample = {} },
    GetIsolationReport = { call = { EXT }, refuse = { 5 }, returns = "list", check = str, sample = { "Extension ContractKit 1.0.0 (API 3): on" } },
    RegisterDataProvider = { call = { EXT, "kit", { kinds = { "npc" }, get = noop, replace = true } }, refuse = { EXT, "kit", {} }, returns = "true",
        check = function(o, id, def) return name(o) and name(id) and tbl(def) and fn(def.get) and tbl(def.kinds) end },
    RegisterRecommendationProvider = { call = { EXT, "kit", function() return {} end, { replace = true } }, refuse = { EXT, "kit", 5 }, returns = "true",
        check = function(o, id, f) return name(o) and name(id) and fn(f) end },
    RegisterHomeWidget = { call = { EXT, { id = "kit", title = "Kit", items = function() return {} end, replace = true } }, refuse = { EXT, 5 }, returns = "true",
        check = function(o, def) return name(o) and tbl(def) and fn(def.items) and str(def.title) end },
    ValidateGuide = { call = { GUIDE }, refuse = { 5 }, refusal = "report", returns = { "table", fields = { ok = "boolean", errors = "number", problems = "list" } },
        check = function(g) return tbl(g) and str(g.id) and tbl(g.steps) end, sample = { ok = true, errors = 0, warnings = 0, notes = 0, problems = {} } },
    RegisterGuide = { call = { EXT, GUIDE }, refuse = { EXT, 5 }, returns = "true", check = function(o, g) return name(o) and tbl(g) and str(g.id) and tbl(g.steps) end },
    OnEvent = { call = { EXT, "STEP_CHANGED", noop }, refuse = { EXT, "NOPE", noop }, returns = "true",
        check = function(o, ev, f) return name(o) and EVENTS[ev] and fn(f) end },
}

-- Is v the shape? true, or false and why. Pure.
function Kit.Shape(v, shape)
    local spec = type(shape) == "table" and shape[1] or shape
    local optional = spec:sub(-1) == "?"
    if optional then spec = spec:sub(1, -2) end
    if v == nil then return optional or spec == "any", "nil" end
    if spec == "any" then return true end
    if spec == "true" then return v == true, tostring(v) end
    if spec == "list" then
        if type(v) ~= "table" then return false, type(v) end
        local n = 0
        for _ in pairs(v) do n = n + 1 end
        return n == #v, "not a list"
    end
    if type(v) ~= spec then return false, type(v) end
    if type(shape) == "table" and shape.fields then
        for f, s in pairs(shape.fields) do
            local ok, why = Kit.Shape(v[f], s)
            if not ok then return false, f .. ": " .. tostring(why) end
        end
    end
    return true
end

-- Runs every fixture against api: a list of "Name: what went wrong" ({} when all hold).
function Kit.Check(api)
    local out = {}
    for _, n in ipairs(Kit.Names()) do
        local fx, f = Kit.FIXTURES[n], api and api[n]
        if type(f) ~= "function" then out[#out + 1] = n .. ": missing"
        else
            local ok, a = pcall(f, unpack(fx.call))
            if not ok then out[#out + 1] = n .. ": raised " .. tostring(a)
            else
                local good, why = Kit.Shape(a, fx.returns)
                if not good then out[#out + 1] = n .. ": gave back " .. tostring(why) end
            end
            if fx.refuse then
                local ok2, r1, r2 = pcall(f, unpack(fx.refuse))
                if not ok2 then out[#out + 1] = n .. ": raised on a wrong argument: " .. tostring(r1)
                elseif fx.refusal == "report" then
                    if not (type(r1) == "table" and r1.ok == false) then out[#out + 1] = n .. ": a wrong argument wasn't refused with a report" end
                elseif r1 then out[#out + 1] = n .. ": a wrong argument wasn't refused"
                elseif not (type(r2) == "string" or type(r2) == "table") then out[#out + 1] = n .. ": refused without a reason" end
            end
            local ok3, err = pcall(f, f, nil)
            if not ok3 then out[#out + 1] = n .. ": raised on junk: " .. tostring(err) end
        end
    end
    return out
end

-- Sorted, but RegisterExtension first: the calls after it use the extension it registers.
function Kit.Names()
    local out = {}
    for n in pairs(Kit.FIXTURES) do out[#out + 1] = n end
    table.sort(out, function(a, b)
        if (a == "RegisterExtension") ~= (b == "RegisterExtension") then return a == "RegisterExtension" end
        return a < b
    end)
    return out
end

---------------------------------------------------------------------------
-- The stand-in API
---------------------------------------------------------------------------
Kit.registered = {}
function Kit.reset()
    Kit.registered = { extensions = {}, data = {}, recommendations = {}, widgets = {}, guides = {}, events = {} }
end
Kit.reset()

local RECORD = { RegisterExtension = "extensions", RegisterDataProvider = "data", RegisterRecommendationProvider = "recommendations",
    RegisterHomeWidget = "widgets", RegisterGuide = "guides", OnEvent = "events" }

function Kit.Mock()
    local api = { VERSION = Kit.API_VERSION, MAX_TRUST = 0.6, CONTRACT = Kit.Names(), KINDS = Copy(KINDS), EVENTS = Copy(EVENTS) }
    local function handle(n)
        local h = { name = n }
        function h:IsOn() return true end
        function h:AddData(id, def) return api.RegisterDataProvider(n, id, def) end
        function h:AddRecommendations(id, f, opts) return api.RegisterRecommendationProvider(n, id, f, opts) end
        function h:AddHomeWidget(def) return api.RegisterHomeWidget(n, def) end
        function h:AddGuide(g) return api.RegisterGuide(n, g) end
        function h:On(ev, f) return api.OnEvent(n, ev, f) end
        function h:OnToggle(f) return type(f) == "function" end
        return h
    end
    for n, fx in pairs(Kit.FIXTURES) do
        local function impl(...)
            if fx.check and not fx.check(...) then
                if fx.refusal == "report" then return { ok = false, errors = 1, warnings = 0, notes = 0, problems = { { severity = 3, text = "not a guide" } } } end
                if fx.returns == "true" or fx.returns == "boolean" then return false, n .. ": wrong arguments (see docs/API.md)" end
                return nil, n .. ": wrong arguments (see docs/API.md)"
            end
            local list = RECORD[n]
            if list then
                local a, b, c = ...
                local entry = n == "RegisterExtension" and { name = a.name, def = Copy(a) }
                    or n == "RegisterHomeWidget" and { owner = a, id = b.id or "main", def = b }
                    or n == "RegisterGuide" and { owner = a, id = b.id, guide = Copy(b) }
                    or { owner = a, id = b, def = c }
                table.insert(Kit.registered[list], entry)
                if n == "RegisterExtension" then return handle(a.name) end
                if n == "RegisterGuide" then return true, Copy(Kit.FIXTURES.ValidateGuide.sample) end
                return true
            end
            return Copy(fx.sample)
        end
        api[n] = function(first, ...)
            if first == api then return impl(...) end
            return impl(first, ...)
        end
    end
    return api
end

-- Puts the stand-in where an add-on looks for it: AetherGuide.API.
function Kit.install(env)
    env = env or _G
    local api = Kit.Mock()
    env.AetherGuide = { API = api }
    Kit.api = api
    return api
end

-- Calls what was registered: "recommendations" (ctx), "data" (kind, id), "widgets" ().
function Kit.run(list, ...)
    local out = {}
    for _, e in ipairs(Kit.registered[list] or {}) do
        local f = list == "recommendations" and e.def or (list == "data" and e.def and e.def.get) or (list == "widgets" and e.def and e.def.items)
        if type(f) == "function" then out[#out + 1] = { owner = e.owner, id = e.id, result = f(...) } end
    end
    return out
end

function Kit.fire(event, ...)
    local n = 0
    for _, e in ipairs(Kit.registered.events) do
        if e.id == event and type(e.def) == "function" then e.def(...); n = n + 1 end
    end
    return n
end

return Kit
