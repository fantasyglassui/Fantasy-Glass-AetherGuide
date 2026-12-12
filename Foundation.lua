-- AetherGuide/Foundation.lua (5.0, phase 1): the ground the rest stands on.
--
--   Versions      one place that knows every version: the engine, the
--                 product, the content folder, each module and the saved
--                 data, and what doesn't fit together (/ag version)
--   Capabilities  what this game client can do (AetherGuide:Can("tts")),
--                 checked once, so features ask instead of guessing
--   Services      the big parts of the add-on offer their functions by name
--                 (AetherGuide:Provide / AetherGuide:Service); asking for a
--                 service that isn't there gives a stand-in that does nothing
--   Game events   one frame for game events (AetherGuide:OnGameEvent); each
--                 feature's handler runs on its own, and a feature that keeps
--                 failing is turned off by itself, so it can't take the
--                 tracker or anything else down with it (/ag features)
--   Module check  every module's dependencies, loops and engine needs,
--                 checked before anything loads (AetherGuide:CheckModules)
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

-- One chat line, with AetherGuide's name in front (88 files had their own copy).
function E:Print(text)
    if print then AetherGuide.Out(self:ThemeText("|cff66d9ffAetherGuide:|r ") .. tostring(text)) end
end

---------------------------------------------------------------------------
-- Versions
---------------------------------------------------------------------------

-- "5.0.1" -> 50001; "4.5.0-test3" -> 40500. nil when it isn't a version.
function E.VersionNumber(text)
    local a, b, c = tostring(text or ""):match("^v?(%d+)%.(%d+)%.?(%d*)")
    if not a then return nil end
    return tonumber(a) * 10000 + tonumber(b) * 100 + (tonumber(c) or 0)
end

local function Meta(name, field)
    local A = E.AddOns
    local get = A and A.GetAddOnMetadata
    if not get then return nil end
    local ok, v = pcall(get, name, field)
    return ok and v or nil
end

-- The exact build installed (9.0 F01), told apart from the product version:
-- the version the packager wrote into AetherGuide.toc, without its "v"
-- ("v8.0.0-test13" -> "8.0.0-test13"). A copy straight from the source tree
-- (the TOC still says @project-version@) is "<product>-source". Pure but
-- for the TOC: installed may be passed in.
function E.BuildIdFrom(installed, product)
    product = tostring(product or "?")
    installed = type(installed) == "string" and installed:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if installed == "" or installed:find("@", 1, true) then return product .. "-source", false end
    return (installed:gsub("^[vV]", "")), true
end
function E:BuildId()
    return E.BuildIdFrom(Meta("AetherGuide", "Version"), self.PRODUCT_VERSION)
end

-- Every version AetherGuide knows about, as rows { what, version, needs }.
function E:Versions()
    local rows = {
        { what = "AetherGuide", version = self.PRODUCT_VERSION, number = self.ENGINE_VERSION, build = (self:BuildId()) },
        { what = "Saved data", version = tostring(self.SAVE_SCHEMA_VERSION), saved = AetherGuideDB and AetherGuideDB.developmentSaveSchema },
    }
    local content = Meta("AetherGuide_Content", "Version")
    if content then
        rows[#rows + 1] = { what = "AetherGuide_Content", version = content,
            needs = tonumber(Meta("AetherGuide_Content", "X-AetherGuide-MinEngine")) }
    end
    for _, name in ipairs(self.moduleOrder or {}) do
        local m = self.modules[name]
        if m and m.meta and m.meta.Version and not m.meta.Version:find("@", 1, true) then
            rows[#rows + 1] = { what = name, version = m.meta.Version, needs = tonumber(m.meta["X-AetherGuide-MinEngine"]), module = true }
        end
    end
    return rows
end

-- What doesn't fit together, as plain sentences (empty when all is well).
function E:VersionProblems()
    local out = {}
    local engine = self.ENGINE_VERSION or 0
    local fromProduct = E.VersionNumber(self.PRODUCT_VERSION)
    if fromProduct and fromProduct ~= engine then
        out[#out + 1] = (L["The add-on's version numbers disagree (%s and %d). Reinstall AetherGuide."]):format(tostring(self.PRODUCT_VERSION), engine)
    end
    -- The TOC says one version and the code another: old files were left behind.
    local installed = Meta("AetherGuide", "Version")
    local fromToc = E.VersionNumber(installed)
    if fromToc and fromToc ~= engine then
        out[#out + 1] = (L["The add-on's version numbers disagree (%s and %d). Reinstall AetherGuide."]):format(tostring(installed), engine)
    end
    for _, r in ipairs(self:Versions()) do
        if r.needs and r.needs > engine then
            out[#out + 1] = (L["%s needs a newer AetherGuide (%s or later). Update the free add-on."]):format(r.what,
                ("%d.%d.%d"):format(math.floor(r.needs / 10000), math.floor(r.needs / 100) % 100, r.needs % 100))
        end
        if r.saved and tonumber(r.saved) and tonumber(r.saved) > (self.SAVE_SCHEMA_VERSION or 0) then
            out[#out + 1] = L["Your saved data is from a newer AetherGuide. Update the add-on, or some settings may not load."]
        end
    end
    for _, p in ipairs(self:CheckModules()) do out[#out + 1] = p end
    for _, p in ipairs(self:FeatureGraphProblems()) do out[#out + 1] = p end
    return out
end

---------------------------------------------------------------------------
-- Capabilities: what this client can do
---------------------------------------------------------------------------

local CAPS = {
    eventCheck   = function() return C_EventUtils and C_EventUtils.IsEventValid end,
    unitEvents   = function() return CreateFrame and CreateFrame("Frame").RegisterUnitEvent end,
    timers       = function() return C_Timer and C_Timer.After end,
    mapPosition  = function() return C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition end,
    waypoints    = function() return C_Map and C_Map.SetUserWaypoint end,
    superTrack   = function() return C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint end,
    questLog     = function() return C_QuestLog and C_QuestLog.IsOnQuest end,
    nameplates   = function() return C_NamePlate and C_NamePlate.GetNamePlateForUnit end,
    tts          = function() return C_VoiceChat and C_VoiceChat.SpeakText end,
    tooltipData  = function() return TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall end,
    compartment  = function() return AddonCompartmentFrame end,
    auctions     = function() return C_AuctionHouse or GetNumAuctionItems end,
    secretValues = function() return issecretvalue end,
    profiling    = function() return debugprofilestop end,
    memory       = function() return UpdateAddOnMemoryUsage and GetAddOnMemoryUsage end,
    -- 9.0 (9121): the parts of a client that differ most between builds.
    -- The combat log is closed to add-ons where values can be secret
    -- (Registry.lua's EventClosed); WoW: Forever's talents are nodes in a
    -- config (C_Traits), the older clients' are tabs (GetTalentInfo).
    combatLog    = function() return CombatLogGetCurrentEventInfo and not E.EventClosed("COMBAT_LOG_EVENT_UNFILTERED") end,
    traitTalents = function() return C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetNodeInfo end,
    classicTalents = function() return GetTalentInfo and GetNumTalentTabs end,
    secureHooks  = function() return hooksecurefunc end,
}
E.CAPABILITIES = CAPS
local capCache = {}

function E:Can(name)
    if capCache[name] == nil then
        local test = CAPS[name]
        local ok, v = false, nil
        if test then ok, v = pcall(test) end
        capCache[name] = (ok and v) and true or false
    end
    return capCache[name]
end

-- Every capability with whether this client has it, sorted by name.
function E:Capabilities()
    local out = {}
    for name in pairs(CAPS) do out[#out + 1] = { name = name, has = self:Can(name) } end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Ask again (after a part of the game's interface loads later).
function E:RecheckCapabilities()
    for k in pairs(capCache) do capCache[k] = nil end
    self:ApplyCapabilityNeeds()
end

-- 9.0 (9121): what a feature needs from the client. A feature declares it
-- once, AetherGuide:NeedsCapabilities(owner, { "combatLog" }); an entry that
-- is a list means any one of them will do ({ { "traitTalents",
-- "classicTalents" } }). When something is missing, only that feature is
-- turned off (its events and timers skip it, as after repeated errors) and
-- /ag features says what this client lacks; everything else runs.
E.featureNeeds = E.featureNeeds or {}
function E:NeedsCapabilities(owner, needs)
    assert(owner ~= nil and type(needs) == "table", "NeedsCapabilities expects an owner and a list")
    self.featureNeeds[owner] = needs
    self:ApplyCapabilityNeeds(owner)
end

-- The capabilities owner needs that this client doesn't have (empty: none missing).
function E:MissingCapabilities(owner)
    local out = {}
    for _, need in ipairs(self.featureNeeds[owner] or {}) do
        if type(need) == "table" then
            local any = false
            for _, name in ipairs(need) do if self:Can(name) then any = true; break end end
            if not any then out[#out + 1] = table.concat(need, "/") end
        elseif not self:Can(need) then
            out[#out + 1] = need
        end
    end
    return out
end

-- Whether owner can run on this client (its needs are met).
function E:FeatureAvailable(owner) return #self:MissingCapabilities(owner) == 0 end

function E:ApplyCapabilityNeeds(only)
    for owner in pairs(self.featureNeeds) do
        if only == nil or owner == only then
            local missing = self:MissingCapabilities(owner)
            local d = self.disabledFeatures[owner]
            if #missing > 0 then
                if not d or (type(d) == "table" and d.capability) then
                    self.disabledFeatures[owner] = { capability = true, missing = missing }
                end
            elseif type(d) == "table" and d.capability then
                self.disabledFeatures[owner] = nil
            end
        end
    end
end

-- Features off because this client lacks something: { { owner, missing } }, sorted.
function E:CapabilityReport()
    local out = {}
    for owner, d in pairs(self.disabledFeatures) do
        if type(d) == "table" and d.capability then out[#out + 1] = { owner = tostring(owner), missing = d.missing } end
    end
    table.sort(out, function(a, b) return a.owner < b.owner end)
    return out
end

---------------------------------------------------------------------------
-- Services: the parts of the add-on offer functions by name
---------------------------------------------------------------------------

E.services = E.services or {}
E.serviceMisses = E.serviceMisses or {}

-- api: a table of functions. Offering a name again replaces it (a reload).
function E:Provide(name, api, version)
    assert(type(name) == "string" and type(api) == "table", "Provide expects a name and a table")
    self.services[name] = { api = api, version = version or 1 }
    self:FireEvent("SERVICE_READY", name)
    return api
end

-- A stand-in for a service that isn't there: every call does nothing and
-- returns nil, so a missing part never breaks the part asking for it.
local NULL = setmetatable({}, { __index = function() return function() return nil end end })

-- The service, or the stand-in and false when it isn't there (or is older than minVersion).
function E:Service(name, minVersion)
    local s = self.services[name]
    if s and (not minVersion or (s.version or 0) >= minVersion) then return s.api, true end
    self.serviceMisses[name] = true
    return NULL, false
end

function E:HasService(name) return self.services[name] ~= nil end

---------------------------------------------------------------------------
-- Game events: one frame, each feature on its own
---------------------------------------------------------------------------

local subscribers = {}          -- event -> { { owner, fn }, ... }
local failures = {}             -- owner -> { count, first }
E.disabledFeatures = E.disabledFeatures or {}
E.FEATURE_FAIL_LIMIT = 5        -- errors ...
E.FEATURE_FAIL_WINDOW = 60      -- ... within this many seconds turn a feature off
local hub = CreateFrame and CreateFrame("Frame")
local registered = {}

local function Now() return (GetTime and GetTime()) or os.time() end

-- A feature failed: report it, and turn it off when it keeps failing.
-- where (optional) is the name the error is reported under when it differs
-- from the feature's own key (a navigation timer: "navigation <id>").
function E:FeatureFailed(owner, err, where)
    self:ReportError(where or tostring(owner), err)
    local f = failures[owner]
    local now = Now()
    if not f or now - f.first > self.FEATURE_FAIL_WINDOW then f = { count = 0, first = now }; failures[owner] = f end
    f.count = f.count + 1
    if f.count >= self.FEATURE_FAIL_LIMIT and not self.disabledFeatures[owner] then
        self.disabledFeatures[owner] = { at = now, error = tostring(err) }
        self:Print((L["%s kept failing, so it's turned off for now. Everything else keeps working. /ag features turns it back on."]):format(tostring(owner)))
        self:FireEvent("FEATURE_DISABLED", owner)
    end
end

-- A table used as a cache, kept to at most cap keys (6.0 final #27). Put a
-- value in with AetherGuide.BoundedSet(t, key, value, cap); when a new key
-- would be the cap + 1st the table is emptied first, so a cache keyed by
-- something the player keeps meeting (maps, guides, quests) can't grow all
-- session. Replacing a key already there never empties it. Returns value.
local boundedCount = setmetatable({}, { __mode = "k" })
function E.BoundedSet(t, key, value, cap)
    cap = math.max(1, math.floor(tonumber(cap) or 256))
    local n = boundedCount[t]
    if not n then n = 0; for _ in pairs(t) do n = n + 1 end end
    if t[key] == nil then
        if n >= cap then for k in pairs(t) do t[k] = nil end; n = 0 end
        n = n + 1
    end
    t[key] = value
    boundedCount[t] = n
    return value
end

function E:FeatureEnabled(owner) return not self.disabledFeatures[owner] end

function E:EnableFeature(owner)
    -- Off because the client lacks what it needs (9121): turning it on can't help.
    local d = self.disabledFeatures[owner]
    if type(d) == "table" and d.capability then return false end
    self.disabledFeatures[owner] = nil
    failures[owner] = nil
    self:FireEvent("FEATURE_ENABLED", owner)
    return true
end

-- fn wrapped so its errors count against owner and a turned-off feature does
-- nothing. (AetherGuide:Guard, in Registry.lua, only reports and never turns off.)
-- essential: the tracker's own parts. Their errors are reported, but they're
-- never turned off (that would leave you without the guide).
function E:Isolate(owner, fn, essential)
    if essential then
        return function(...)
            local ok, a, b, c = pcall(fn, ...)
            if not ok then E:ReportError(tostring(owner), a); return end
            return a, b, c
        end
    end
    return function(...)
        if E.disabledFeatures[owner] then return end
        AetherGuide.NoteRun(owner)
        local ok, a, b, c = pcall(fn, ...)
        if not ok then E:FeatureFailed(owner, a); return end
        return a, b, c
    end
end

-- Game events reach features through one hub frame. Each subscription is
-- { key, owner, fn, units }: key tells subscriptions apart (a feature's name,
-- or one of its frames), owner is the feature isolation counts errors for,
-- units limits a unit event to those units (RegisterUnitEvent).
-- A feature turned off because the client lacked something at load is asked
-- again when another part of the game's interface loads, and at login, before
-- the event reaches it (what it needs may have been filled in since).
local function CapabilityOff()
    for _, d in pairs(E.disabledFeatures) do if type(d) == "table" and d.capability then return true end end
    return false
end
if hub then
    hub:SetScript("OnEvent", function(_, event, ...)
        local list = subscribers[event]
        if not list then return end
        if (event == "ADDON_LOADED" or event == "PLAYER_LOGIN") and CapabilityOff() then E:RecheckCapabilities() end
        local unit = ...
        for i = 1, #list do
            local s = list[i]
            if s and not E.disabledFeatures[s[2]] and (not s[4] or s[4][unit]) then
                AetherGuide.NoteRun(s[2])
                local ok, err = pcall(s[3], event, ...)
                if not ok then E:FeatureFailed(s[2], err) end
            end
        end
    end)
end

local function Subscribe(event, key, owner, fn, units)
    if not hub then return false end
    if not registered[event] then
        if not E.SafeRegister(hub, event) then return false end
        registered[event] = true
    end
    local list = subscribers[event] or {}
    subscribers[event] = list
    for _, s in ipairs(list) do
        if s[1] == key then s[2], s[3], s[4] = owner, fn, units; return true end
    end
    list[#list + 1] = { key, owner, fn, units }
    -- Made while a module loads: undone if that module fails (Registry.lua's
    -- EndModuleTransaction calls RollbackSubscriptions).
    local tx = E.moduleTransaction
    if tx then tx.subscriptions = tx.subscriptions or {}; tx.subscriptions[#tx.subscriptions + 1] = { event, key } end
    return true
end

local function Unsubscribe(event, key)
    local list = subscribers[event]
    if not list then return end
    for i = #list, 1, -1 do if list[i][1] == key then table.remove(list, i) end end
    if #list == 0 and hub and registered[event] then
        pcall(hub.UnregisterEvent, hub, event); registered[event] = nil; subscribers[event] = nil
    end
end

function E:RollbackSubscriptions(tx)
    for _, sub in ipairs(tx and tx.subscriptions or {}) do Unsubscribe(sub[1], sub[2]) end
end

-- Calls fn(event, ...) for a game event, on behalf of owner (a feature's name).
-- Returns false when the client doesn't have the event.
-- units (6.0 final #29, optional): "player" or a list of units; a unit event
-- for any other unit never reaches fn (the hub drops it before calling anything).
function E:OnGameEvent(event, owner, fn, units)
    assert(type(event) == "string" and owner ~= nil and type(fn) == "function", "OnGameEvent expects event, owner, function")
    local set
    if type(units) == "string" then set = { [units] = true }
    elseif type(units) == "table" then
        set = {}
        for _, u in ipairs(units) do set[u] = true end
        if next(set) == nil then set = nil end
    end
    return Subscribe(event, owner, owner, fn, set)
end

function E:OffGameEvent(event, owner) Unsubscribe(event, owner) end

---------------------------------------------------------------------------
-- Route caches (6.0 final #02, #03). Features keep short-lived results about
-- the route: arrow targets, the next steps' points, the way back, the journey
-- ahead, quest combos, previews. Each such cache is keyed on E.routeRevision
-- (or listens for ROUTE_CACHES_STALE), which goes up whenever something they
-- are built from changes: the step or guide, the guide list or a pack, route
-- data, route choices, filters and skips, a setting, the zone, or the
-- character's level or spec. Nothing is rebuilt here: each cache rebuilds
-- itself the next time it's asked.
---------------------------------------------------------------------------
E.routeRevision = 0
E.ROUTE_CACHE_CALLBACKS = {
    STEP_CHANGED = "step", GUIDE_COMPLETED = "guide",
    GUIDE_REGISTERED = "guides", GUIDE_UNREGISTERED = "guides", GUIDES_CHANGED = "guides",
    PACK_REGISTERED = "pack", ROUTE_DATA_REGISTERED = "routeData",
    ROUTE_FILTER_CHANGED = "route", ROUTE_CHOICE_CHANGED = "route", ROUTE_LAYOUT_CHANGED = "route",
    TRAINER_VISITS_CHANGED = "route", SETTING_CHANGED = "setting", TALENT_SPEC_CHANGED = "character",
}
E.ROUTE_CACHE_GAME_EVENTS = {
    ZONE_CHANGED_NEW_AREA = "zone", PLAYER_ENTERING_WORLD = "zone", PLAYER_LEVEL_UP = "character",
}
local lastRouteGuide
-- Something the route caches are built from changed. reason: "step",
-- "guide" (another guide is active), "guides", "pack", "routeData", "route",
-- "setting", "zone" or "character".
-- Reasons that mean a guide's own content may have changed (a route
-- revision), not just where the player is on it: E.routeContentRevision goes
-- up for these only, so caches of a whole guide's shape (EngineeringAudit's
-- geometry, GuideQuality's preparation) can key on it.
E.ROUTE_CONTENT_REASONS = { guides = true, pack = true, routeData = true, route = true, edit = true }
E.routeContentRevision = 0
function E:RouteChanged(reason)
    self.routeRevision = (self.routeRevision or 0) + 1
    if self.ROUTE_CONTENT_REASONS[reason or "route"] then self.routeContentRevision = (self.routeContentRevision or 0) + 1 end
    self:FireEvent("ROUTE_CACHES_STALE", reason or "route", self.routeRevision)
end

-- An editor changed a guide's steps (9.0 F04): every cache of that guide is
-- built again. Editors call this; E:GuideStamp catches edits that don't.
function E:GuideEdited(guide)
    self:RouteChanged("edit")
    self:FireEvent("GUIDE_EDITED", guide)
end

-- A number that changes when any step's content changes, even when the steps
-- are edited in place (same tables, same count): the fields that place a
-- step and say what it is. Cheap: no tables or strings made per step.
E.STAMP_FIELDS = { "action", "questId", "zoneMapId", "x", "y", "coordUnit", "gameWaypoint", "optional", "itemId",
    "count", "skillName", "skillTarget", "stageTarget", "skillCap", "note", "radius", "stepId", "minLevel", "choice" }
local STAMP_MOD = 2147483629
local stampStrings = {}
local function StampValue(v)
    local t = type(v)
    if v == nil then return 0 elseif v == true then return 1 elseif v == false then return 2 end
    if t == "number" then
        if v ~= v then return 3 end
        if v == math.huge or v == -math.huge then return 4 end
        return math.floor(v * 1000 + 0.5) % STAMP_MOD + 5
    end
    if t == "string" then
        local h = stampStrings[v]
        if not h then
            h = #v
            for i = 1, #v do h = (h * 31 + v:byte(i)) % STAMP_MOD end
            E.BoundedSet(stampStrings, v, h + 7, 4096)
            h = h + 7
        end
        return h
    end
    if t == "table" then
        local h = 11
        for i = 1, #v do h = (h * 17 + StampValue(v[i])) % STAMP_MOD end
        return h
    end
    return 13
end
function E:GuideStamp(guide)
    local steps = type(guide) == "table" and guide.steps
    if type(steps) ~= "table" then return 0 end
    local fields, h = E.STAMP_FIELDS, #steps
    for i = 1, #steps do
        local s = steps[i]
        if type(s) == "table" then
            for f = 1, #fields do h = (h * 31 + StampValue(s[fields[f]])) % STAMP_MOD end
        else
            h = (h * 31 + 17) % STAMP_MOD
        end
    end
    return h
end
for event, reason in pairs(E.ROUTE_CACHE_CALLBACKS) do
    E:RegisterCallback(event, function(guide)
        if event == "STEP_CHANGED" then
            local id = type(guide) == "table" and guide.id or nil
            if id ~= lastRouteGuide then lastRouteGuide = id; return E:RouteChanged("guide") end
        end
        E:RouteChanged(reason)
    end)
end
for event, reason in pairs(E.ROUTE_CACHE_GAME_EVENTS) do
    E:OnGameEvent(event, "RouteCaches", function() E:RouteChanged(reason) end)
end

-- Which features listen to which events (for /ag features and the tests).
function E:GameEventOwners()
    local out = {}
    for event, list in pairs(subscribers) do
        for _, s in ipairs(list) do
            out[s[2]] = out[s[2]] or {}
            table.insert(out[s[2]], event)
        end
    end
    return out
end

-- How many features listen to each event (the hub calls each in turn).
function E:GameEventCounts()
    local out = {}
    for event, list in pairs(subscribers) do out[event] = #list end
    return out
end

-- A frame for a feature's game events and updates: the same as
-- CreateFrame("Frame"), with two differences. Its game events come through
-- the hub (one game frame for the whole add-on instead of one per feature),
-- and its OnEvent and OnUpdate scripts run isolated, so the feature turns
-- itself off when it keeps failing (see Isolate). The tracker's own parts
-- (ESSENTIAL_FEATURES) are only reported, never turned off.
local GUARDED = { OnEvent = true, OnUpdate = true }
E.ESSENTIAL_FEATURES = { Core = true, UI = true, Modules = true, CampaignLoader = true, ArrowWindow = true }
function E:EventFrame(owner, ...)
    local f = CreateFrame("Frame", ...)
    if not hub then return f end
    local set = f.SetScript
    local essential = self.ESSENTIAL_FEATURES[owner]
    local onEvent                       -- the feature's OnEvent, called by the hub
    local events = {}
    local isolation = essential and ("essential:" .. tostring(owner)) or owner
    local function deliver(event, ...)
        if onEvent then return onEvent(f, event, ...) end
    end
    f.SetScript = function(frame, script, fn)
        if script == "OnEvent" then
            onEvent = type(fn) == "function" and E:Isolate(owner, fn, essential) or nil
            return
        end
        if GUARDED[script] and type(fn) == "function" then fn = E:Isolate(owner, fn, essential) end
        return set(frame, script, fn)
    end
    local get = f.GetScript
    f.GetScript = function(frame, script)
        if script == "OnEvent" then return onEvent end
        return get and get(frame, script) or nil
    end
    f.RegisterEvent = function(_, event)
        if Subscribe(event, f, isolation, deliver) then events[event] = true; return true end
        return false
    end
    f.RegisterUnitEvent = function(_, event, ...)
        local units = {}
        for i = 1, select("#", ...) do local u = select(i, ...); if u then units[u] = true end end
        if Subscribe(event, f, isolation, deliver, next(units) and units or nil) then events[event] = true; return true end
        return false
    end
    f.UnregisterEvent = function(_, event) Unsubscribe(event, f); events[event] = nil end
    f.UnregisterAllEvents = function() for event in pairs(events) do Unsubscribe(event, f) end; events = {} end
    f.IsEventRegistered = function(_, event) return events[event] == true end
    return f
end

---------------------------------------------------------------------------
-- Jobs: big work done a little at a time, within a time budget per frame
---------------------------------------------------------------------------
-- AetherGuide:AddJob(name, step, opts): step() does one small piece of work
-- and returns true when the job is finished. Jobs share a budget each frame
-- that follows the game's frame rate: about 4 ms when the game runs fast,
-- 2 ms normally and 0.5 ms when it's struggling (below 30 frames a second),
-- so background work never makes the game stutter. opts.noCombat waits
-- out combat; opts.owner is the feature charged if the job keeps failing.

local jobs = {}
local jobFrame
local lastFrame, frameMs = nil, 16
E.JOB_BUDGET = { fast = 4, normal = 2, slow = 0.5 }

local function clockMs() return debugprofilestop and debugprofilestop() or ((GetTime and GetTime() or os.clock()) * 1000) end

-- The time background work may take this frame, from how long frames take.
function E:JobBudget()
    if frameMs > 1000 / 30 then return self.JOB_BUDGET.slow end
    if frameMs < 1000 / 90 then return self.JOB_BUDGET.fast end
    return self.JOB_BUDGET.normal
end

local function RunJobs(_, elapsed)
    if elapsed then frameMs = frameMs * 0.8 + elapsed * 1000 * 0.2 end
    if #jobs == 0 then if jobFrame and jobFrame.Hide then jobFrame:Hide() end; return end
    local start, budget = clockMs(), E:JobBudget()
    local combat = InCombatLockdown and InCombatLockdown()
    -- Take turns: one step of each job, round and round, until this frame's
    -- time is used up, so a long first job can't hold up the ones behind it.
    local ranAny, progressed = false, true
    while #jobs > 0 and progressed do
        progressed = false
        local count = #jobs
        for _ = 1, count do
            local j = table.remove(jobs, 1)
            if not j then break end
            if combat and j.noCombat then
                jobs[#jobs + 1] = j
            else
                E.runningJobName = j.name
                local ok, done = pcall(j.step)
                E.runningJobName = nil
                ranAny, progressed = true, true
                j.steps = j.steps + 1
                if not ok then
                    E:FeatureFailed(j.owner, done)
                elseif done then
                    if j.done then pcall(j.done) end
                else
                    jobs[#jobs + 1] = j
                end
                if clockMs() - start >= budget then progressed = false; break end
            end
        end
        -- Without a clock, one step per job per frame.
        if not debugprofilestop then break end
    end
    if not ranAny and #jobs == 0 and jobFrame and jobFrame.Hide then jobFrame:Hide() end
end

function E:AddJob(name, step, opts)
    assert(type(name) == "string" and type(step) == "function", "AddJob expects a name and a function")
    opts = opts or {}
    -- A running job is out of the list for a moment; don't let it be added twice.
    if self.runningJobName == name then return false end
    for _, j in ipairs(jobs) do if j.name == name then return false end end
    jobs[#jobs + 1] = { name = name, step = step, owner = opts.owner or name, noCombat = opts.noCombat, done = opts.done, steps = 0 }
    if CreateFrame then
        if not jobFrame then
            jobFrame = CreateFrame("Frame")
            jobFrame:SetScript("OnUpdate", RunJobs)
        end
        if jobFrame.Show then jobFrame:Show() end
    end
    return true
end

function E:JobsPending()
    local out = {}
    for _, j in ipairs(jobs) do out[#out + 1] = { name = j.name, steps = j.steps } end
    return out
end

-- For tests: run the job frame once, as if elapsed seconds had passed.
function E:RunJobsOnce(elapsed) RunJobs(jobFrame, elapsed) end

---------------------------------------------------------------------------
-- 9.0 (9122): after combat. Changing a secure button (an attribute, its
-- place, showing it) is blocked while you fight. AetherGuide:OutOfCombat(key,
-- fn) runs fn now out of combat, or once when the fight ends; a second call
-- with the same key while waiting replaces the first, so only the latest
-- state is applied. Plain frames never need this: they update in combat.
---------------------------------------------------------------------------
E.COMBAT_WAIT_MAX = 32
E.combatWaiting = E.combatWaiting or {}       -- key -> { fn, since }
local combatOrder = {}
local function InCombat() return InCombatLockdown and E.Plain(InCombatLockdown()) == true or false end

function E:OutOfCombat(key, fn)
    assert(key ~= nil and type(fn) == "function", "OutOfCombat expects a key and a function")
    if not InCombat() then
        self.combatWaiting[key] = nil
        local ok, err = pcall(fn)
        if not ok then self:ReportError("after combat " .. tostring(key), err) end
        return true
    end
    if not self.combatWaiting[key] then
        if #combatOrder >= self.COMBAT_WAIT_MAX then return false end
        combatOrder[#combatOrder + 1] = key
    end
    self.combatWaiting[key] = { fn = fn, since = Now() }
    if not self.combatHooked then
        self.combatHooked = true
        self:OnGameEvent("PLAYER_REGEN_ENABLED", "CombatWait", function() E:RunCombatWaiting() end)
    end
    return false
end

-- Run what waited for the fight to end, oldest first (each key once).
function E:RunCombatWaiting()
    if InCombat() then return 0 end
    local list = combatOrder
    combatOrder = {}
    local n = 0
    for _, key in ipairs(list) do
        local w = self.combatWaiting[key]
        self.combatWaiting[key] = nil
        if w then
            n = n + 1
            local ok, err = pcall(w.fn)
            if not ok then self:ReportError("after combat " .. tostring(key), err) end
        end
    end
    return n
end

-- What's waiting for the fight to end: the keys, oldest first.
function E:CombatWaitingKeys()
    local out = {}
    for _, key in ipairs(combatOrder) do if self.combatWaiting[key] then out[#out + 1] = tostring(key) end end
    return out
end

---------------------------------------------------------------------------
-- 9.0 (9125): event storms. Some game events come dozens of times in a
-- moment (bags, the quest log, nameplates). AetherGuide:Coalesce(key, fn,
-- delay) gives a function to call on each one: the calls in one burst become
-- a single run of fn, with the arguments of the latest call, delay seconds
-- after the first. A burst that never stops still runs at least every
-- maxWait seconds (default 4 x delay), so the state shown is never older.
-- At most COALESCE_MAX keys wait at once; past that a call runs at once.
-- Without game timers every call runs at once.
---------------------------------------------------------------------------
E.COALESCE_MAX = 64
local coalesce = {}          -- key -> { pending, args, n, first, calls, runs }
local coalesceWaiting = 0
E.coalesceStats = coalesce

function E:Coalesce(key, fn, delay, maxWait)
    assert(key ~= nil and type(fn) == "function", "Coalesce expects a key and a function")
    delay = tonumber(delay) or 0.2
    maxWait = tonumber(maxWait) or delay * 4
    local c = coalesce[key] or { calls = 0, runs = 0 }
    coalesce[key] = c
    local function run()
        if not c.pending then return end
        c.pending = false
        coalesceWaiting = math.max(0, coalesceWaiting - 1)
        c.runs = c.runs + 1
        local args, n = c.args, c.n
        c.args = nil
        local ok, err = pcall(fn, unpack(args or {}, 1, n or 0))
        if not ok then E:FeatureFailed(tostring(key), err) end
    end
    return function(...)
        c.calls = c.calls + 1
        c.args, c.n = { ... }, select("#", ...)
        local after = C_Timer and C_Timer.After
        if not after or (not c.pending and coalesceWaiting >= E.COALESCE_MAX) then
            c.pending = true; coalesceWaiting = coalesceWaiting + 1
            return run()
        end
        if c.pending then
            -- A storm that goes on: don't let what's shown fall behind.
            if Now() - (c.first or 0) >= maxWait then return run() end
            return
        end
        c.pending, c.first = true, Now()
        coalesceWaiting = coalesceWaiting + 1
        after(delay, run)
    end
end

-- { key = { calls, runs } } for /ag perf and the tests.
function E:CoalesceCounts()
    local out = {}
    for key, c in pairs(coalesce) do out[tostring(key)] = { calls = c.calls, runs = c.runs } end
    return out
end

---------------------------------------------------------------------------
-- 9.0 (9123): features that start in order. A feature that needs others
-- (services, or other features) declares it:
--   AetherGuide:DeclareFeature("Checkpoints", { needs = { "GuideEngine" }, start = fn })
-- AetherGuide:FeatureGraph() finds needs nobody offers and features that need
-- each other in a loop, before anything starts. StartFeatures() then starts
-- the rest in dependency order; an affected feature (and whatever needs it)
-- doesn't start and is listed by /ag features and /ag version. Everything
-- else starts as usual.
---------------------------------------------------------------------------
E.featureDefs = E.featureDefs or {}
E.featureDefOrder = E.featureDefOrder or {}

function E:DeclareFeature(name, def)
    assert(type(name) == "string" and type(def) == "table", "DeclareFeature expects a name and a table")
    if not self.featureDefs[name] then self.featureDefOrder[#self.featureDefOrder + 1] = name end
    self.featureDefs[name] = { needs = def.needs or {}, start = def.start, started = false }
    return self.featureDefs[name]
end

-- { order = { names in start order }, missing = { { feature, need } },
--   loops = { { names } }, blocked = { name = { kind = loop|needs|missing, what } } }
function E:FeatureGraph()
    local defs, out = self.featureDefs, { order = {}, missing = {}, loops = {}, blocked = {} }
    local state = {}
    local function visit(name, path)
        if state[name] == "done" then return not out.blocked[name] end
        if state[name] == "visiting" then
            local loop, from = {}, nil
            for i, p in ipairs(path) do if p == name then from = i end end
            for i = from or 1, #path do loop[#loop + 1] = path[i] end
            loop[#loop + 1] = name
            out.loops[#out.loops + 1] = loop
            for _, p in ipairs(loop) do out.blocked[p] = out.blocked[p] or { kind = "loop" } end
            return false
        end
        state[name] = "visiting"
        path[#path + 1] = name
        local ok = true
        for _, need in ipairs(defs[name].needs) do
            if defs[need] then
                if not visit(need, path) then ok = false; out.blocked[name] = out.blocked[name] or { kind = "needs", what = need } end
            elseif not self.services[need] then
                ok = false
                out.missing[#out.missing + 1] = { feature = name, need = need }
                out.blocked[name] = out.blocked[name] or { kind = "missing", what = need }
            end
        end
        path[#path] = nil
        state[name] = "done"
        if ok and not out.blocked[name] then out.order[#out.order + 1] = name end
        return ok and not out.blocked[name]
    end
    for _, name in ipairs(self.featureDefOrder) do visit(name, {}) end
    -- A feature visited before a loop was found may still have been listed.
    local order = {}
    for _, name in ipairs(out.order) do if not out.blocked[name] then order[#order + 1] = name end end
    out.order = order
    return out
end

-- Starts every declared feature that can start, in order. Returns the graph.
function E:StartFeatures()
    local g = self:FeatureGraph()
    for _, name in ipairs(g.order) do
        local d = self.featureDefs[name]
        if not d.started then
            d.started = true
            if d.start then
                local ok, err = pcall(d.start)
                if not ok then self:FeatureFailed(name, err) end
            end
        end
    end
    for name, why in pairs(g.blocked) do
        if not self.disabledFeatures[name] then self.disabledFeatures[name] = { startup = true, why = why } end
    end
    self.featureGraph = g
    return g
end

if E.RegisterCallback then E:RegisterCallback("ENGINE_READY", function() E:StartFeatures() end) end

-- The graph's problems as sentences (for /ag version).
function E:FeatureGraphProblems()
    local out, g = {}, self:FeatureGraph()
    for _, m in ipairs(g.missing) do
        out[#out + 1] = (L["%s needs %s, which isn't installed."]):format(m.feature, m.need)
    end
    for _, loop in ipairs(g.loops) do
        out[#out + 1] = (L["Features depend on each other in a loop: %s."]):format(table.concat(loop, " > "))
    end
    return out
end

---------------------------------------------------------------------------
-- Module check: dependencies, loops and engine needs, before anything loads
---------------------------------------------------------------------------

function E:CheckModules()
    local out, modules = {}, self.modules or {}
    local state = {}
    local function visit(name, path)
        if state[name] == "done" then return end
        if state[name] == "visiting" then
            out[#out + 1] = (L["Modules depend on each other in a loop: %s."]):format(table.concat(path, " > ") .. " > " .. name)
            return
        end
        state[name] = "visiting"
        local m = modules[name]
        path[#path + 1] = name
        for _, dep in ipairs(m and m.deps or {}) do
            if modules[dep] then visit(dep, path) end
        end
        path[#path] = nil
        state[name] = "done"
    end
    for _, name in ipairs(self.moduleOrder or {}) do
        local m = modules[name]
        for _, dep in ipairs(m.deps or {}) do
            if not modules[dep] and not (self.AddOns and self.AddOns.IsAddOnLoaded and self.AddOns.IsAddOnLoaded(dep)) then
                out[#out + 1] = (L["%s needs %s, which isn't installed."]):format(name, dep)
            end
        end
        visit(name, {})
    end
    return out
end

---------------------------------------------------------------------------
-- /ag version and /ag features
---------------------------------------------------------------------------

local function Say(line) E:Print(line) end

if E.RegisterSlash then
    E:RegisterSlash("version", function()
        local rows = E:Versions()
        Say((L["AetherGuide %s (build %s, engine %d), saved data %s."]):format(tostring(E.PRODUCT_VERSION), (E:BuildId()), E.ENGINE_VERSION or 0, tostring(E.SAVE_SCHEMA_VERSION)))
        local mods = 0
        for _, r in ipairs(rows) do
            if r.what == "AetherGuide_Content" then Say((L["Content: %s."]):format(r.version)) end
            if r.module then mods = mods + 1 end
        end
        if mods > 0 then Say((L["%d modules with versions."]):format(mods)) end
        local problems = E:VersionProblems()
        if #problems == 0 then Say(L["Everything fits together."]) else for _, p in ipairs(problems) do Say(p) end end
    end, "every version: the add-on, the content and the saved data, and anything that doesn't fit")

    E:RegisterSlash("features", function(rest)
        -- 9.0 (9128): this client's interface as kinds only, to copy for offline tests.
        if tostring(rest or ""):lower():match("^%s*api") then
            local R = E.Resilience
            if R and E.OpenCopyText then E.OpenCopyText(L["This game client's interface"], R.CompatText()) end
            return
        end
        local word = tostring(rest or ""):match("^%s*on%s+(.+)$")
        if word then
            word = word:gsub("%s+$", "")
            local d = E.disabledFeatures[word]
            -- 8.2 (8242): turned off with its system (/ag setup tools), not after errors.
            if type(d) == "table" and d.chosen then Say((L["%s is off because you turned off a part of AetherGuide. /ag setup tools turns it back on."]):format(word))
            elseif type(d) == "table" and d.capability then Say((L["%s can't run in this game client: it has no %s."]):format(word, table.concat(d.missing or {}, ", ")))
            elseif d then E:EnableFeature(word); Say((L["%s is back on."]):format(word))
            else Say((L["%s isn't turned off."]):format(word)) end
            return
        end
        local any = false
        local chosen = 0
        for owner, info in pairs(E.disabledFeatures) do
            if type(info) == "table" and info.chosen then
                chosen = chosen + 1
            elseif type(info) == "table" and info.startup then
                local why = type(info.why) == "table" and info.why or {}
                if why.kind == "loop" then Say((L["%s didn't start: it and other features need each other."]):format(tostring(owner)))
                elseif why.kind == "needs" then Say((L["%s didn't start: it needs %s, which didn't start."]):format(tostring(owner), tostring(why.what)))
                else Say((L["%s didn't start: it needs %s, which isn't installed."]):format(tostring(owner), tostring(why.what))) end
            elseif type(info) == "table" and info.capability then
                Say((L["%s can't run in this game client: it has no %s."]):format(tostring(owner), table.concat(info.missing or {}, ", ")))
            else
                any = true
                Say((L["%s is off after repeated errors (/ag features on %s turns it back on)."]):format(owner, owner))
                if info.error then Say("  " .. tostring(info.error):sub(1, 160)) end
            end
        end
        if not any then Say(L["Every feature is working."]) end
        if chosen > 0 then Say((L["%d more are off because you turned their part of AetherGuide off (/ag setup tools)."]):format(chosen)) end
        local missing = {}
        for _, c in ipairs(E:Capabilities()) do if not c.has then missing[#missing + 1] = c.name end end
        if #missing > 0 then Say((L["Not in this game client: %s."]):format(table.concat(missing, ", "))) end
    end, "features turned off after errors, and what this game client can't do")
end
