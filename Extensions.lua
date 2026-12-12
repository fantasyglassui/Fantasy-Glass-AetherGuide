-- AetherGuide 8.0 (8142, 8150): add-ons that extend AetherGuide, and the
-- products it works with.
--
--   Extensions   another add-on registers itself (AetherGuide.API.RegisterExtension,
--                PublicAPI.lua) with a name, a version and what it adds. Each
--                one is listed in /ag extensions and on the "Add-ons that
--                extend AetherGuide" page (settings > Other, or the Knowledge
--                Center), where the player turns it off or on. Everything an
--                extension hands AetherGuide (data, suggestions, home rows,
--                guides, event handlers) runs through X:Wrap: it does nothing
--                while the extension is off, and errors count against it
--                (Foundation.lua's feature isolation), so one that keeps
--                failing is turned off by itself and the rest keeps working.
--                Extensions are on unless they say they record play
--                (recordsPlay = true): those stay off until the player turns
--                them on. The player's own choices are saved in
--                AetherGuideDB.extensionChoices (name -> true/false, capped).
--   Products     AetherGuide and Fantasy Glass UI (and any later product) find
--                each other with a small handshake: each says its name,
--                version, API version and what it can do. Never a hard
--                dependency: without the other product nothing here runs.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local X = E.Extensions or {}
E.Extensions = X
X.list = X.list or {}
X.order = X.order or {}
X.products = X.products or {}
X.MAX = 50              -- extensions at most
X.MAX_CHOICES = 64      -- saved on/off choices at most (HistoryBounds rule)
X.MAX_PRODUCTS = 10

-- What an extension can say it adds, with the words players see.
X.ADDS = {
    data = L["facts about quests, people and places"],
    recommendations = L["suggestions for what to do next"],
    widget = L["a row on the dashboard's home"],
    guides = L["guides"],
    events = L["reacts to your progress"],
}

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------
-- Text from another add-on, made safe to show: no control characters, no
-- colour or texture codes, at most max characters. nil when it isn't text.
function X.Clean(s, max)
    if type(s) == "number" then s = tostring(s) end
    if type(s) ~= "string" then return nil end
    s = s:gsub("[%c]", " "):gsub("|", "/"):gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    max = max or 120
    if #s > max then s = s:sub(1, max):gsub("[\192-\255][\128-\191]*$", "") end
    return s
end

-- A name another add-on can be known by: letters, digits, space, _ - . (1-48).
function X.ValidName(name)
    return type(name) == "string" and #name >= 1 and #name <= 48 and name:match("^[%w][%w _%-%.]*$") ~= nil
end

function X.Owner(name) return "ext:" .. tostring(name) end

---------------------------------------------------------------------------
-- Registering
---------------------------------------------------------------------------
-- 9.0 (9036): what an extension registers is checked before anything is
-- kept. A field given with the wrong kind is refused (title, version,
-- author and description are text; adds a list; recordsPlay true or false;
-- api a whole number from 1; needs a version like "9.0.0"), and so is a
-- second registration of a name already registered, unless it says
-- replace = true. Each refusal, and an extension that needs a newer
-- AetherGuide or API, is noted in the provider diagnostics under
-- "ext:<name>:extension" (GetDiagnostics(name) lists it).
X.TEXT_FIELDS = { title = 60, version = 20, author = 60, description = 200 }

function X.Problem(name, problem, detail)
    if E.NoteProviderProblem and X.ValidName(name) then
        E:NoteProviderProblem("extension", X.Owner(name) .. ":extension", problem, detail)
    end
end

-- nil when def is well formed, else the reason (English, for the author). Pure.
function X.CheckDef(def)
    for field in pairs(X.TEXT_FIELDS) do
        local v = def[field]
        if v ~= nil and type(v) ~= "string" and type(v) ~= "number" then return field .. " must be text" end
    end
    if def.adds ~= nil and type(def.adds) ~= "table" then return "adds must be a list, like { \"data\", \"widget\" }" end
    if def.recordsPlay ~= nil and type(def.recordsPlay) ~= "boolean" then return "recordsPlay must be true or false" end
    local api = def.api
    if api ~= nil and not (type(api) == "number" and api == api and api >= 1 and api % 1 == 0 and api < 1000) then
        return "api must be a whole number from 1 (the API version you were written for)"
    end
    local needs = def.needs
    if needs ~= nil then
        local n = type(needs) == "number" and needs or (type(needs) == "string" and E.VersionNumber and E.VersionNumber(needs)) or nil
        if not (type(n) == "number" and n == n and n >= 0 and n < math.huge) then return "needs must be an AetherGuide version, like \"9.0.0\"" end
    end
    if def.replace ~= nil and type(def.replace) ~= "boolean" then return "replace must be true or false" end
    if def.requires ~= nil then
        if type(def.requires) ~= "table" then return "requires must be a table, like { services = { \"dataProviders\" } }" end
        for field, list in pairs(def.requires) do
            if not X.REQUIRE_FIELDS[field] then return "requires." .. tostring(field) .. " isn't known: use services, client or optional" end
            if type(list) ~= "table" or #list > X.MAX_REQUIRES then return ("requires.%s must be a list of at most %d names"):format(field, X.MAX_REQUIRES) end
            for _, v in ipairs(list) do
                if type(v) ~= "string" or not v:match("^[%a_][%w_%.]*$") or #v > 64 then return "requires." .. field .. " must list names" end
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- 9.0 (9281) The capability manifest: what an extension needs before it is
-- turned on, said when it registers:
--   requires = { services = { "dataProviders", "homeWidgets" },  -- AetherGuide.API.CAPABILITIES (or a service)
--                client = { "C_Map", "C_QuestLog.GetQuestObjectives" }, -- the client's interface
--                optional = { "FantasyGlassUI" } }               -- add-ons it uses when they're there
-- A missing service or client feature keeps the extension off ("unmet":
-- nothing it adds is used) and is noted in the provider diagnostics; a
-- missing optional add-on is only listed. Nothing is called to find out:
-- the client's tables and functions are only looked up.
---------------------------------------------------------------------------
X.REQUIRE_FIELDS = { services = true, client = true, optional = true }
X.MAX_REQUIRES = 20

local function HasClient(name)
    local top, sub = name:match("^([^%.]+)%.?(.*)$")
    local t = rawget(_G, top)
    if t == nil then return false end
    if sub == "" then return true end
    return type(t) == "table" and rawget(t, sub) ~= nil
end

local function HasService(word)
    local API = E.API
    for _, c in ipairs(API and API.CAPABILITIES or {}) do if c == word then return true end end
    return E.HasService and E:HasService(word) or false
end

local function AddOnThere(name)
    if X.list[name] or X.products[name] then return true end
    local A = E.AddOns or rawget(_G, "C_AddOns")
    local is = A and A.IsAddOnLoaded
    if is then local ok, v = pcall(is, name); if ok and v then return true end end
    return false
end

-- { services = { { name, ok } }, client = {...}, optional = {...}, missing =
-- { names of required ones not there }, ok = all required there }. Pure but
-- for looking things up.
function X.Manifest(requires)
    local out = { services = {}, client = {}, optional = {}, missing = {} }
    requires = type(requires) == "table" and requires or {}
    for _, n in ipairs(type(requires.services) == "table" and requires.services or {}) do
        local ok = HasService(n)
        out.services[#out.services + 1] = { name = n, ok = ok }
        if not ok then out.missing[#out.missing + 1] = n end
    end
    for _, n in ipairs(type(requires.client) == "table" and requires.client or {}) do
        local ok = HasClient(n)
        out.client[#out.client + 1] = { name = n, ok = ok }
        if not ok then out.missing[#out.missing + 1] = n end
    end
    for _, n in ipairs(type(requires.optional) == "table" and requires.optional or {}) do
        out.optional[#out.optional + 1] = { name = n, ok = AddOnThere(n) }
    end
    out.ok = #out.missing == 0
    return out
end

-- def = { name, title, version, author, description, adds = { "data", ... },
--         recordsPlay = bool, needs = "8.0.0" (AetherGuide version), api = 1,
--         replace = true to register a name again on purpose }
-- implicit: registered by the API on first use (PublicAPI.lua); one explicit
-- registration may still fill it in.
-- Returns the record, or nil and a reason (English, for the add-on's author).
function X:Register(def, implicit)
    if type(def) ~= "table" then return nil, "RegisterExtension expects a table" end
    if not X.ValidName(def.name) then return nil, "name must be 1-48 letters, digits, spaces, _ - or ." end
    local bad = X.CheckDef(def)
    if bad then X.Problem(def.name, "rejected", bad); return nil, bad end
    local ext = self.list[def.name]
    if ext and implicit then return ext end
    if ext and ext.declared and def.replace ~= true then
        X.Problem(def.name, "duplicate", "RegisterExtension was called again for this name")
        return nil, "an extension called " .. def.name .. " is already registered; pass replace = true to register it again on purpose"
    end
    if not ext then
        if #self.order >= self.MAX then X.Problem(def.name, "rejected", "too many extensions"); return nil, "too many extensions" end
        ext = { name = def.name, provides = { data = 0, recommendations = 0, widget = 0, guides = 0, events = 0 }, guides = {}, toggles = {} }
        self.list[def.name] = ext
        self.order[#self.order + 1] = def.name
    end
    ext.declared = ext.declared or not implicit
    ext.title = X.Clean(def.title, 60) or def.name
    ext.version = X.Clean(def.version, 20)
    ext.author = X.Clean(def.author, 60)
    ext.description = X.Clean(def.description, 200)
    ext.recordsPlay = def.recordsPlay == true
    ext.adds = {}
    if type(def.adds) == "table" then
        for _, a in ipairs(def.adds) do if X.ADDS[a] then ext.adds[#ext.adds + 1] = a end end
    end
    ext.blocked, ext.needs = nil, nil
    local needs = def.needs ~= nil and (tonumber(def.needs) or (E.VersionNumber and E.VersionNumber(def.needs))) or nil
    if needs and needs > (E.ENGINE_VERSION or 0) then
        ext.blocked = "needs"; ext.needs = tostring(def.needs)
        X.Problem(def.name, "incompatible", "needs AetherGuide " .. tostring(def.needs))
    end
    local api = tonumber(def.api)
    local mine = E.API and E.API.VERSION or 1
    if api and api > mine then
        ext.blocked = "api"; ext.needs = ext.needs or ("API " .. api)
        X.Problem(def.name, "incompatible", ("needs API version %d; this AetherGuide has %d"):format(api, mine))
    end
    ext.manifest = X.Manifest(def.requires)
    if not ext.blocked and not ext.manifest.ok then
        ext.blocked = "requires"; ext.needs = table.concat(ext.manifest.missing, ", ")
        X.Problem(def.name, "unmet", "needs " .. ext.needs .. ", which this client or AetherGuide doesn't have")
    end
    E:FireEvent("EXTENSION_REGISTERED", ext.name)
    return ext
end

function X:Get(name) return self.list[name] end

local function Choices(create)
    local db = AetherGuideDB
    if type(db) ~= "table" then return nil end
    if type(db.extensionChoices) ~= "table" then
        if not create then return nil end
        db.extensionChoices = {}
    end
    return db.extensionChoices
end

-- "on", "off" (the player turned it off), "waiting" (records play: off
-- until the player turns it on), "failed" (turned off after errors),
-- "needs" (needs a newer AetherGuide) or "missing".
function X:State(name)
    local ext = self.list[name]
    if not ext then return "missing" end
    if ext.blocked == "requires" then return "unmet" end
    if ext.blocked then return "needs" end
    if E.disabledFeatures and E.disabledFeatures[X.Owner(name)] then return "failed" end
    local c = Choices(false)
    local choice = c and c[name]
    if choice == false then return "off" end
    if choice == true then return "on" end
    return ext.recordsPlay and "waiting" or "on"
end

function X:IsOn(name) return self:State(name) == "on" end

-- Something an extension gave changed: the merged facts, the suggestions
-- and the home rows are built again.
local function Changed(name, on)
    if E.ForgetEntities then E:ForgetEntities() end
    local AD = E.AdventureDirector
    if AD and AD.Forget then AD:Forget() end
    E:FireEvent("EXTENSION_CHANGED", name, on)
end

-- The player's choice. on = true/false. Returns true when it was taken.
function X:SetOn(name, on)
    local ext = self.list[name]
    if not ext or ext.blocked then return false end
    local c = Choices(true)
    if not c then return false end
    local default = not ext.recordsPlay
    if on == default then c[name] = nil
    else
        local n = 0
        for _ in pairs(c) do n = n + 1 end
        if c[name] == nil and n >= self.MAX_CHOICES then
            -- Forget a choice about an add-on that isn't here now.
            for k in pairs(c) do if not self.list[k] then c[k] = nil; break end end
        end
        c[name] = on and true or false
    end
    if on and E.EnableFeature and E.disabledFeatures and E.disabledFeatures[X.Owner(name)] then E:EnableFeature(X.Owner(name)) end
    for _, fn in ipairs(ext.toggles) do pcall(fn, on and true or false) end
    Changed(name, on and true or false)
    return true
end

-- fn wrapped for the extension: nothing while it's off, and its errors
-- count against it (five within a minute turn it off). where = { registry,
-- id } (optional): an error is also noted in the provider diagnostics
-- (Ascension.lua, 9.0 F10), with the extension's provider id.
function X:Wrap(name, fn, where)
    local owner = X.Owner(name)
    if type(where) == "table" and E.NoteProviderProblem then
        local inner = fn
        fn = function(...)
            local res = { pcall(inner, ...) }
            if not res[1] then
                E:NoteProviderProblem(where[1], where[2], "error", res[2])
                error(res[2], 0)
            end
            return unpack(res, 2, table.maxn(res))
        end
    end
    local isolated = E.Isolate and E:Isolate(owner, fn) or function(...)
        local ok, a, b, c = pcall(fn, ...)
        if ok then return a, b, c end
    end
    return function(...)
        if not X:IsOn(name) then return nil end
        return isolated(...)
    end
end

-- A failing extension turned off: tell the rest (the line in chat is Foundation's).
if E.RegisterCallback then
    E:RegisterCallback("FEATURE_DISABLED", function(owner)
        local name = type(owner) == "string" and owner:match("^ext:(.+)$")
        if name and X.list[name] then Changed(name, false) end
    end)
end

-- Rows for the list: { name, title, version, state, adds = "words", provides }.
function X:Rows()
    local out = {}
    for _, name in ipairs(self.order) do
        local ext = self.list[name]
        local adds = {}
        for _, a in ipairs(ext.adds) do adds[#adds + 1] = X.ADDS[a] end
        out[#out + 1] = { name = name, title = ext.title, version = ext.version, author = ext.author,
            description = ext.description, state = self:State(name), adds = table.concat(adds, ", "),
            recordsPlay = ext.recordsPlay, needs = ext.needs }
    end
    table.sort(out, function(a, b) return a.title:lower() < b.title:lower() end)
    return out
end

X.STATE_WORDS = {
    on = L["on"], off = L["off"], waiting = L["off until you turn it on (it records your play)"],
    failed = L["turned off after errors"], needs = L["needs a newer AetherGuide"], missing = L["not installed"],
    unmet = L["off: something it needs is missing here"],
}

-- One line about an extension. Pure.
function X.Line(r)
    local head = r.version and ("%s %s"):format(r.title, r.version) or r.title
    local text = ("%s: %s"):format(head, X.STATE_WORDS[r.state] or r.state)
    if (r.state == "needs" or r.state == "unmet") and r.needs then text = text .. " (" .. r.needs .. ")" end
    if r.adds ~= "" then text = text .. ". " .. (L["Adds %s."]):format(r.adds) end
    return text
end

---------------------------------------------------------------------------
-- Products (8150): AetherGuide and Fantasy Glass UI find each other
---------------------------------------------------------------------------
-- What Fantasy Glass UI can do, from the functions its public table has.
X.FGUI_CAPABILITIES = {
    theme = "GetColor", fonts = "GetFonts", style = "GetStyle", themeEvents = "OnThemeChanged",
    infoBar = "RegisterInfoPiece", commands = "RegisterCommand", toolWindow = "RegisterToolWindow",
    guideTopics = "RegisterGuideTopic", movePanels = "RegisterPanel", toasts = "Toast", speech = "Speak",
}

-- Note a product that said hello. info = { name, version, api, capabilities = { word = true } or { "word", ... } }.
function X:NoteProduct(info, how)
    if type(info) ~= "table" then return nil end
    local name = X.ValidName(info.name) and info.name or nil
    if not name then return nil end
    local known = self.products[name]
    if not known then
        local n = 0
        for _ in pairs(self.products) do n = n + 1 end
        if n >= self.MAX_PRODUCTS then return nil end
    end
    local caps = {}
    if type(info.capabilities) == "table" then
        local count = 0
        for k, v in pairs(info.capabilities) do
            local word = type(k) == "string" and v and k or (type(v) == "string" and v) or nil
            word = word and X.Clean(word, 32)
            if word and count < 30 then caps[word] = true; count = count + 1 end
        end
    end
    local p = { name = name, title = X.Clean(info.title, 60) or name, version = X.Clean(info.version, 20),
        api = tonumber(info.api), capabilities = caps, how = how or "hello" }
    self.products[name] = p
    E:FireEvent("PRODUCT_LINKED", name)
    return p
end

-- Greet Fantasy Glass UI through its public table: note what it can do,
-- and if it has a Hello of its own, hand it AetherGuide's side.
function X:GreetFantasyGlass(fg)
    if type(fg) ~= "table" then return nil end
    local caps = {}
    for word, fn in pairs(X.FGUI_CAPABILITIES) do
        if type(rawget(fg, fn)) == "function" then caps[word] = true end
    end
    local info = { name = "FantasyGlassUI", title = "Fantasy Glass UI", version = rawget(fg, "addonVersion"),
        api = rawget(fg, "version"), capabilities = caps }
    local hello = rawget(fg, "Hello")
    if type(hello) == "function" and E.API and E.API.GetProduct then
        local ok, reply = pcall(hello, E.API.GetProduct())
        if ok and type(reply) == "table" and type(reply.capabilities) == "table" then
            for k, v in pairs(reply.capabilities) do
                local word = type(k) == "string" and v and k or (type(v) == "string" and v) or nil
                if word then caps[word] = true end
            end
        end
    end
    return self:NoteProduct(info, "found")
end

function X:Products()
    local out = {}
    for _, p in pairs(self.products) do
        local caps = {}
        for k in pairs(p.capabilities) do caps[#caps + 1] = k end
        table.sort(caps)
        out[#out + 1] = { name = p.name, title = p.title, version = p.version, api = p.api, capabilities = caps }
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

---------------------------------------------------------------------------
-- 9.0 (9285) The isolation report: everything that went wrong this session
-- that belongs to one extension, as plain lines its author can be sent:
-- its state, what its manifest is missing, its provider problems, whether
-- it was turned off after errors, and the time and results each of its
-- providers took (9283). Only that extension's entries are in it, never
-- another add-on's or AetherGuide's own, and the text is redacted: the
-- character's name and realm (and the bug report's other private values,
-- Resilience.lua), group members' names and the folders of your computer
-- become <you>, <realm>, <name> and <folder>.
---------------------------------------------------------------------------
local function Escape(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end

function X.Redact(text, names)
    text = tostring(text == nil and "" or text):gsub("[%c]", " ")
    local R = E.Resilience
    if R and R.Redact then text = R.Redact(text) end
    local me = E.Plain and E.Plain(UnitName and UnitName("player")) or nil
    local realm = E.Plain and E.Plain(GetRealmName and GetRealmName()) or nil
    if type(me) == "string" and me ~= "" then text = text:gsub("%f[%w]" .. Escape(me) .. "%f[%W]", "<you>") end
    if type(realm) == "string" and realm ~= "" then text = text:gsub(Escape(realm), "<realm>") end
    for _, n in ipairs(type(names) == "table" and names or {}) do
        if type(n) == "string" and n ~= "" then text = text:gsub("%f[%w]" .. Escape(n) .. "%f[%W]", "<name>") end
    end
    -- A path into someone's own folders: C:\Users\Me\..., /home/me/..., /Users/me/...
    text = text:gsub("%a:[\\/][Uu]sers[\\/][^\\/%s]+", "<folder>"):gsub("/home/[^/%s]+", "<folder>"):gsub("/Users/[^/%s]+", "<folder>")
    return text
end

-- Lines (English, for the extension's author), or nil when there's no such extension.
function X:IsolationReport(name, names)
    local ext = self.list[name]
    if not ext then return nil end
    local out = {}
    local function add(t) out[#out + 1] = X.Redact(t, names) end
    add(("Extension %s %s (API %s): %s"):format(ext.name, ext.version or "?", tostring(E.API and E.API.VERSION or "?"), self:State(name)))
    if ext.manifest and #ext.manifest.missing > 0 then add("Missing requirements: " .. table.concat(ext.manifest.missing, ", ")) end
    local off = E.disabledFeatures and E.disabledFeatures[X.Owner(name)]
    if type(off) == "table" then add("Turned off after errors: " .. tostring(off.error or "?")) end
    local diags = E.ProviderDiagnostics and E:ProviderDiagnostics(name) or {}
    add(("Problems: %d"):format(#diags))
    for _, d in ipairs(diags) do
        add(("  %s %s: %s x%d%s"):format(d.registry, d.id, d.problem, d.count, d.detail ~= "" and (" (" .. d.detail .. ")") or ""))
    end
    local budgets = E.ProviderBudgets and E:ProviderBudgets(name) or {}
    if #budgets > 0 then add("Provider time this session:") end
    for _, b in ipairs(budgets) do
        add(("  %s %s: %d runs, %d results, %.1f ms (longest %.1f ms)"):format(b.registry, b.id, b.calls, b.results, b.ms, b.maxMs))
    end
    local p = ext.provides
    add(("Adds: %d data, %d suggestion, %d home row, %d guide, %d event providers"):format(p.data, p.recommendations, p.widget, p.guides, p.events))
    return out
end

---------------------------------------------------------------------------
-- /ag extensions, the page and the settings button
---------------------------------------------------------------------------
local function Say(text) E:Print(text) end

X.PROBLEM_WORDS = {
    incompatible = L["needs a newer AetherGuide"],
    duplicate = L["registered twice, the first one kept"],
    error = L["raised an error and was skipped"],
    rejected = L["sent records that were left out"],
    unmet = L["needs something this client doesn't have"],
    deprecated = L["uses a part of the API that is going away"],
}

local function Find(word)
    word = tostring(word or ""):lower()
    for _, name in ipairs(X.order) do
        local ext = X.list[name]
        if name:lower() == word or ext.title:lower() == word then return name end
    end
end

function X:Command(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local verb, arg = rest:match("^(%S+)%s*(.-)$")
    verb = verb and verb:lower()
    if verb == "on" or verb == "off" then
        local name = Find(arg)
        if not name then Say((L["No add-on called %s extends AetherGuide."]):format(arg)); return end
        if X:SetOn(name, verb == "on") then
            Say(verb == "on" and (L["%s is on."]):format(X.list[name].title) or (L["%s is off."]):format(X.list[name].title))
        else
            Say((L["%s needs a newer AetherGuide, so it can't be turned on."]):format(X.list[name].title))
        end
        return
    end
    if verb == "problems" then
        local list = E.ProviderDiagnostics and E:ProviderDiagnostics() or {}
        if #list == 0 then Say(L["No problems with add-on providers this session."]); return end
        Say(L["Problems with providers this session (newest first):"])
        for i, d in ipairs(list) do
            if i > 15 then break end
            local what = X.PROBLEM_WORDS[d.problem] or d.problem
            local line = (L["%s (%s): %s. Count: %d."]):format(d.id, d.registry, what, d.count)
            if d.detail ~= "" then line = line .. " " .. d.detail end
            Say("  " .. line)
        end
        return
    end
    if verb == "report" then
        local name = Find(arg)
        local lines = name and X:IsolationReport(name)
        if not lines then Say((L["No add-on called %s extends AetherGuide."]):format(arg)); return end
        Say(L["What went wrong with this add-on this session (names and folders taken out):"])
        for _, l in ipairs(lines) do Say("  " .. l) end
        return
    end
    if verb == "budget" then
        local list = E.ProviderBudgets and E:ProviderBudgets(arg ~= "" and Find(arg) or nil) or {}
        if #list == 0 then Say(L["No provider has run yet this session."]); return end
        Say(L["Time and results by provider this session (most time first):"])
        for i, b in ipairs(list) do
            if i > 15 then break end
            Say("  " .. (L["%s (%s): %d runs, %d results, %.1f ms"]):format(b.id, b.registry, b.calls, b.results, b.ms))
        end
        return
    end
    if verb == "check" then
        local g = arg ~= "" and E:GetGuide(arg) or select(3, E:GetActiveStep())
        if not g then Say(L["Pick a guide first, or name one: /ag extensions check <guide id>."]); return end
        local report = E.API and E.API.ValidateGuide(g)
        if not report then return end
        Say((L["%s: %d errors, %d warnings, %d notes."]):format(tostring(g.title), report.errors, report.warnings, report.notes))
        for _, line in ipairs(E.GuideFormat.Lines(report, 15)) do Say("  " .. line) end
        return
    end
    local rows = X:Rows()
    if #rows == 0 then
        Say(L["No other add-ons extend AetherGuide right now."])
    else
        Say(L["Add-ons that extend AetherGuide:"])
        for _, r in ipairs(rows) do Say("  " .. X.Line(r)) end
        Say(L["/ag extensions off <name> turns one off; /ag extensions on <name> turns it back on."])
    end
    for _, p in ipairs(X:Products()) do
        Say((L["Works with %s %s."]):format(p.title, p.version or ""))
    end
end

if E.RegisterSlash then
    E:RegisterSlash("extensions", function(rest) X:Command(rest) end,
        L["add-ons that extend AetherGuide: list them, off or on <name>, check a guide, problems, report <name>, budget"])
end

E.ActivityPages = E.ActivityPages or {}
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

E.ActivityPages.extensions = function(_, rows, open)
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    Row(rows, E:ThemeText("|cffffd966") .. L["Add-ons that extend AetherGuide"] .. "|r", nil,
        L["Other add-ons can add facts, suggestions, guides and rows on the dashboard. Click one to turn it off or on."])
    local list = X:Rows()
    if #list == 0 then Row(rows, "  " .. L["No other add-ons extend AetherGuide right now."]) end
    for _, r in ipairs(list) do
        local name, on = r.name, r.state == "on"
        local tip = r.description or nil
        Row(rows, "  " .. X.Line(r), r.state ~= "needs" and r.state ~= "unmet" and function()
            X:SetOn(name, not on)
            open("extensions")
        end or nil, tip)
    end
    local products = X:Products()
    if #products > 0 then
        Row(rows, E:ThemeText("|cffffd966") .. L["Works with"] .. "|r")
        for _, p in ipairs(products) do Row(rows, ("  %s %s"):format(p.title, p.version or "")) end
    end
end

local function OpenPage()
    local KC = E.KnowledgeCenter
    if not (KC and KC:OpenPage("extensions")) then X:Command("") end
end
X.OpenPage = OpenPage

if E.RegisterSettingAction then
    E:RegisterSettingAction({ id = "extensions", section = "other", label = "Add-ons that extend AetherGuide",
        tooltip = L["See which other add-ons add to AetherGuide, and turn any of them off."], button = "Show",
        run = OpenPage })
end

if E.KnowledgeCenter and E.KnowledgeCenter.TOOLS then
    table.insert(E.KnowledgeCenter.TOOLS, { id = "extensions", title = "Add-ons that extend AetherGuide",
        detail = "Other add-ons that add to AetherGuide, and turning them off.", page = "extensions",
        words = "extensions plugins addons add-ons" })
end
