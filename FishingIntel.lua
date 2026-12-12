-- AetherGuide/FishingIntel.lua
-- 8.2 World Progression, phase 08 (Gathering Intelligence 2.0), fishing.
-- Built on the catches Economy.lua already notes (/ag fishing <fish>: zone,
-- fish and your skill for every catch) and the Professions pack's sources.
--
--   * Fishing collection atlas (8076): /ag fishing atlas [zone|missing]:
--     every fish you've caught with the zones you caught it in and at what
--     skill, and the fish the Professions pack documents from fishing pools
--     (the pools named in its sources) that you haven't caught yet.
--   * Fishing sessions (8077, setting "Compare my fishing sessions", off
--     until you turn it on, kept on this computer): catches close together
--     in one zone make a session; /ag fishing sessions compares them by zone:
--     catches an hour and what the catch is worth an hour at the prices
--     you've seen. At most FI.KEEP sessions per character.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local FI = {}
E.FishingIntel = FI

FI.KEEP = 20          -- sessions kept per character
FI.GAP = 900          -- seconds without a catch that end a session
FI.MAX_ITEMS = 30     -- kinds of item kept in a session
FI.MIN_CATCHES = 3    -- a session needs this many catches to be compared
FI.POOL_WORDS = { "School", "Swarm", "Wreckage", "Oil Spill", "Elemental Water", "Pool", "Floating Debris" }
FI.SHOW = 10

local function Say(text) E:Print(text) end
local function Plain(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function Name(id)
    local PD = E.ProfData
    if GetItemInfo then
        local n = Plain(GetItemInfo(id))
        if type(n) == "string" then return n end
    end
    return PD and PD.ItemName and PD:ItemName(id) or ("#" .. tostring(id))
end
local function Money(c)
    local EC = E.Economy
    if EC and EC.Money then return EC.Money(c) end
    return tostring(math.floor((c or 0) + 0.5)) .. "c"
end

E:RegisterSetting({
    key = "fishingSessions", section = "professions", default = false,
    label = L["Compare my fishing sessions"],
    tooltip = L["Note how many fish you catch and what they're worth in each fishing session, so you can compare places. Kept on this computer only."],
})

---------------------------------------------------------------------------
-- 8076 The atlas. Pure.
---------------------------------------------------------------------------
-- book = { [zone] = { [id] = { n, lo, hi } } } -> { { id, total, lo, hi,
-- zones = { { zone, n, share } } } }, most caught first. share: of all
-- your catches in that zone.
function FI.Species(book)
    local by = {}
    for zone, fish in pairs(book or {}) do
        local total = 0
        for _, e in pairs(type(fish) == "table" and fish or {}) do total = total + (tonumber(type(e) == "table" and e.n) or 0) end
        for id, e in pairs(type(fish) == "table" and fish or {}) do
            local n = tonumber(type(e) == "table" and e.n) or 0
            if n > 0 then
                local s = by[id]
                if not s then s = { id = id, total = 0, zones = {} }; by[id] = s end
                s.total = s.total + n
                if e.lo and (not s.lo or e.lo < s.lo) then s.lo = e.lo end
                if e.hi and (not s.hi or e.hi > s.hi) then s.hi = e.hi end
                s.zones[#s.zones + 1] = { zone = zone, n = n, share = total > 0 and n / total or 0 }
            end
        end
    end
    local out = {}
    for _, s in pairs(by) do
        table.sort(s.zones, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.zone < b.zone end)
        out[#out + 1] = s
    end
    table.sort(out, function(a, b) if a.total ~= b.total then return a.total > b.total end return a.id < b.id end)
    return out
end

function FI.IsPool(name)
    name = tostring(name or "")
    for _, w in ipairs(FI.POOL_WORDS) do if name:find(w, 1, true) then return true end end
    return false
end

-- Fish the pack documents from fishing pools: { [id] = { pools = {...}, zone } }. Pure.
function FI.Documented(sources)
    local out = {}
    for id, src in pairs(sources or {}) do
        local pools = {}
        for _, o in ipairs(type(src) == "table" and src.objects or {}) do
            if FI.IsPool(o) then pools[#pools + 1] = o end
        end
        if #pools > 0 then out[id] = { pools = pools, zone = src.dropZone } end
    end
    return out
end

-- { caught, documented, have (documented you caught), missing = { {id, pools} } }. Pure.
function FI.Collection(species, documented)
    local caught = {}
    for _, s in ipairs(species or {}) do caught[s.id] = true end
    local out = { caught = #(species or {}), documented = 0, have = 0, missing = {} }
    for id, d in pairs(documented or {}) do
        out.documented = out.documented + 1
        if caught[id] then out.have = out.have + 1 else out.missing[#out.missing + 1] = { id = id, pools = d.pools, zone = d.zone } end
    end
    table.sort(out.missing, function(a, b) return a.id < b.id end)
    return out
end

---------------------------------------------------------------------------
-- 8077 Sessions. Pure on state = { cur, list }.
---------------------------------------------------------------------------
-- End the current session into the list. Returns it (or nil).
function FI.Close(state)
    local s = state.cur
    state.cur = nil
    if type(s) ~= "table" or (s.catches or 0) == 0 then return nil end
    state.list = state.list or {}
    table.insert(state.list, 1, s)
    while #state.list > FI.KEEP do table.remove(state.list) end
    return s
end

-- One catch: items = { [id] = n }. A new zone or a long gap starts a new
-- session. Returns the session it went into, and the one it closed.
function FI.Catch(state, zone, items, now)
    if type(zone) ~= "string" or zone == "" then return nil end
    now = tonumber(now) or 0
    local closed
    local s = state.cur
    if type(s) == "table" and (s.zone ~= zone or now - (s.last or 0) > FI.GAP) then closed = FI.Close(state); s = nil end
    if type(s) ~= "table" then
        s = { zone = zone, at = now, last = now, catches = 0, items = {} }
        state.cur = s
    end
    s.catches = s.catches + 1
    s.last = now
    for id, n in pairs(items or {}) do
        id, n = tonumber(id), tonumber(n)
        if id and n and n > 0 and (s.items[id] or #FI.Keys(s.items) < FI.MAX_ITEMS) then s.items[id] = (s.items[id] or 0) + n end
    end
    return s, closed
end

function FI.Keys(t) local out = {}; for k in pairs(t or {}) do out[#out + 1] = k end; return out end

-- A session's numbers: { zone, minutes, catches, perHour, value, valuePerHour, unknown }.
-- The first cast before the first catch isn't timed, so the time is the
-- span between catches stretched by one average gap. nil when too short.
function FI.Summary(s, worth)
    if type(s) ~= "table" or (s.catches or 0) < 2 or not s.at or not s.last or s.last <= s.at then return nil end
    local secs = (s.last - s.at) * s.catches / (s.catches - 1)
    local value, unknown = 0, 0
    for id, n in pairs(s.items or {}) do
        local w = worth and worth(id)
        if w then value = value + w * n else unknown = unknown + 1 end
    end
    return { zone = s.zone, at = s.at, minutes = secs / 60, catches = s.catches, perHour = s.catches * 3600 / secs,
        value = value, valuePerHour = value * 3600 / secs, unknown = unknown }
end

-- Sessions side by side by zone: { { zone, sessions, catches, minutes,
-- perHour, valuePerHour, unknown, c } }, most worth an hour first. Pure.
function FI.Compare(list, worth, now)
    local by, order = {}, {}
    for _, s in ipairs(list or {}) do
        local sum = FI.Summary(s, worth)
        if sum and sum.catches >= FI.MIN_CATCHES then
            local z = by[sum.zone]
            if not z then z = { zone = sum.zone, sessions = 0, catches = 0, minutes = 0, value = 0, unknown = 0 }; by[sum.zone] = z; order[#order + 1] = z end
            z.sessions = z.sessions + 1
            z.catches = z.catches + sum.catches
            z.minutes = z.minutes + sum.minutes
            z.value = z.value + sum.value
            z.unknown = math.max(z.unknown, sum.unknown)
            if not z.last or s.last > z.last then z.last = s.last end
        end
    end
    local GI = E.GatheringIntel
    for _, z in ipairs(order) do
        z.perHour = z.catches * 60 / z.minutes
        z.valuePerHour = z.value * 60 / z.minutes
        local age = GI and GI.AgeDays(z.last, now) or nil
        z.c = GI and GI.Confidence(z.catches, age) or 0
    end
    table.sort(order, function(a, b)
        if a.valuePerHour ~= b.valuePerHour then return a.valuePerHour > b.valuePerHour end
        if a.perHour ~= b.perHour then return a.perHour > b.perHour end
        return a.zone < b.zone
    end)
    return order
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function Book()
    return type(AetherGuideDB) == "table" and type(AetherGuideDB.fishing) == "table" and AetherGuideDB.fishing or {}
end

local function State()
    if type(AetherGuideCharDB) ~= "table" then return { list = {} } end
    if type(AetherGuideCharDB.fishSessions) ~= "table" then AetherGuideCharDB.fishSessions = {} end
    local cur = AetherGuideCharDB.fishSession
    local st = { cur = type(cur) == "table" and cur or nil, list = AetherGuideCharDB.fishSessions }
    return st
end
local function Save(st)
    if type(AetherGuideCharDB) ~= "table" then return end
    AetherGuideCharDB.fishSession = st.cur
    AetherGuideCharDB.fishSessions = st.list
end
FI.State, FI.Save = State, Save

local function Worth(id)
    local RP = E.RouteProfit
    if RP and RP.Worth then
        local ok, w = pcall(RP.Worth, id)
        if ok then return tonumber(w) end
    end
end
FI.Worth = Worth

function FI.On() return E:GetSetting("fishingSessions") == true end

function FI:NoteLoot()
    if not (FI.On() and IsFishingLoot and IsFishingLoot()) then return end
    local zone = GetRealZoneText and Plain(GetRealZoneText())
    local GI = E.GatheringIntel
    local items = GI and GI.ReadLoot and GI.ReadLoot() or {}
    local st = State()
    FI.Catch(st, zone, items, Now())
    Save(st)
end
E:OnGameEvent("LOOT_OPENED", "FishingIntel", function() pcall(FI.NoteLoot, FI) end)

local function DocumentedNow()
    local PD = E.ProfData
    if PD and PD.Ensure then pcall(PD.Ensure, PD) end
    return FI.Documented(PD and PD.data and PD.data.sources)
end

function FI:ShowAtlas(arg)
    local species = FI.Species(Book())
    local doc = DocumentedNow()
    local col = FI.Collection(species, doc)
    local word = arg:lower()
    if word == "missing" then
        Say((L["Fish from fishing pools you haven't caught yet (%d):"]):format(#col.missing))
        if #col.missing == 0 then AetherGuide.Out("  " .. (next(doc) and L["None: you've caught them all."] or L["The Professions pack documents the pools. Install it to see this list."])) end
        for i = 1, math.min(15, #col.missing) do
            local m = col.missing[i]
            AetherGuide.Out(("  %s: %s"):format(Name(m.id), table.concat(m.pools, ", ")) .. (m.zone and (" (" .. m.zone .. ")") or ""))
        end
        return
    end
    if #species == 0 then
        Say(L["No catches noted yet: every catch is noted as you fish."])
        return
    end
    local GI = E.GatheringIntel
    local function Sure(n) return GI and GI.SureText(GI.Confidence(n, nil), n, nil) or tostring(n) end
    if word ~= "" then
        local list = {}
        for _, s in ipairs(species) do
            for _, z in ipairs(s.zones) do
                if z.zone:lower():find(word, 1, true) then list[#list + 1] = { id = s.id, z = z, lo = s.lo, hi = s.hi } end
            end
        end
        table.sort(list, function(a, b) if a.z.n ~= b.z.n then return a.z.n > b.z.n end return a.id < b.id end)
        if #list == 0 then Say(L["No catches noted in a zone by that name."]); return end
        Say((L["Fish you've caught in %s:"]):format(list[1].z.zone))
        for i = 1, math.min(FI.SHOW, #list) do
            local r = list[i]
            AetherGuide.Out("  " .. (L["%s: %d caught, %d%% of your catches there"]):format(Name(r.id), r.z.n, math.floor(r.z.share * 100 + 0.5))
                .. (r.lo and (", " .. (L["skill %d-%d"]):format(r.lo, r.hi or r.lo)) or "") .. " · " .. Sure(r.z.n))
        end
        return
    end
    Say((L["Your fishing atlas: %d kinds of fish caught."]):format(#species))
    if col.documented > 0 then
        AetherGuide.Out("  " .. (L["%d of the %d fish the Professions pack documents from pools (/ag fishing atlas missing)."]):format(col.have, col.documented))
    end
    for i = 1, math.min(FI.SHOW, #species) do
        local s = species[i]
        local zones = {}
        for k = 1, math.min(3, #s.zones) do zones[k] = ("%s %d"):format(s.zones[k].zone, s.zones[k].n) end
        local line = ("  %s: %s"):format(Name(s.id), table.concat(zones, ", "))
        if s.lo then line = line .. " · " .. (L["skill %d-%d"]):format(s.lo, s.hi or s.lo) end
        local d = doc[s.id]
        if d then line = line .. " · " .. (L["pools: %s"]):format(table.concat(d.pools, ", ")) end
        AetherGuide.Out(line)
    end
    AetherGuide.Out("  " .. L["Places are where you caught them; /ag fishing atlas <zone> for one zone."])
end

function FI:ShowSessions(arg)
    local st = State()
    if arg:lower():match("^stop") then
        local s = FI.Close(st)
        Save(st)
        Say(s and L["Fishing session ended."] or L["No fishing session going."])
        return
    end
    -- A session left open too long is over.
    if st.cur and Now() - (st.cur.last or 0) > FI.GAP then FI.Close(st); Save(st) end
    local all = {}
    if st.cur then all[1] = st.cur end
    for _, s in ipairs(st.list or {}) do all[#all + 1] = s end
    if #all == 0 then
        Say(L["No fishing sessions yet."])
        if not FI.On() then AetherGuide.Out("  " .. L["Turn on \"Compare my fishing sessions\" in the professions settings, then fish."]) end
        return
    end
    local rows = FI.Compare(all, Worth, Now())
    Say(L["Fishing places compared, most worth an hour first:"])
    if #rows == 0 then AetherGuide.Out("  " .. (L["Sessions need %d catches or more to compare."]):format(FI.MIN_CATCHES)) end
    for i, z in ipairs(rows) do
        if i > FI.SHOW then break end
        local line = ("  %d. %s: "):format(i, z.zone) .. (L["%d catches an hour, %s an hour"]):format(math.floor(z.perHour + 0.5), Money(z.valuePerHour))
            .. " " .. (L["(%d sessions, %d min)"]):format(z.sessions, math.floor(z.minutes + 0.5))
            .. " · " .. E:ConfidenceLabel(z.c)
        if z.unknown > 0 then line = line .. " " .. (L["(%d kinds without a price yet)"]):format(z.unknown) end
        AetherGuide.Out(line)
    end
    local s = st.cur
    if s then AetherGuide.Out("  " .. (L["Going now: %s, %d catches."]):format(s.zone, s.catches)) end
    AetherGuide.Out("  " .. L["Worth is at the prices you've seen; catches an hour are timed between catches (Estimated)."])
end

---------------------------------------------------------------------------
-- /ag fishing atlas|sessions (Economy.lua keeps /ag fishing <fish>)
---------------------------------------------------------------------------
FI.words = {
    atlas = function(a) FI:ShowAtlas(a) end,
    sessions = function(a) FI:ShowSessions(a) end,
    session = function(a) FI:ShowSessions(a) end,
}

function FI:Run(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S+)%s*(.-)%s*$")
    local fn = word and self.words[word:lower()]
    if not fn then return false end
    local ok, err = pcall(fn, arg or "")
    if not ok and E.ReportError then E:ReportError("fishing " .. word, err) end
    return true
end

local cmd = E.slashCommands and E.slashCommands.fishing
if cmd then
    local base = cmd.fn
    cmd.fn = function(rest, ...)
        if FI:Run(rest) then return end
        return base(rest, ...)
    end
    cmd.help = L["where you've caught a fish most, from your own catches; also atlas (every fish you've caught) and sessions (compare places)"]
end
