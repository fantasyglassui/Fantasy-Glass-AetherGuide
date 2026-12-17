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
-- 9.0: skill (your fishing skill at the catch: N085) and map (N090) are
-- kept with the session when given.
function FI.Catch(state, zone, items, now, skill, map)
    if type(zone) ~= "string" or zone == "" then return nil end
    now = tonumber(now) or 0
    local closed
    local s = state.cur
    if type(s) == "table" and (s.zone ~= zone or now - (s.last or 0) > FI.GAP) then closed = FI.Close(state); s = nil end
    if type(s) ~= "table" then
        s = { zone = zone, at = now, last = now, catches = 0, items = {}, map = tonumber(map) }
        state.cur = s
    end
    s.catches = s.catches + 1
    s.last = now
    skill = tonumber(skill)
    if skill then
        if not s.skill0 then s.skill0, s.skillAt = skill, s.catches end
        s.skill1 = skill
    end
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
            z.items = z.items or {}
            for id, n in pairs(s.items or {}) do z.items[id] = (z.items[id] or 0) + n end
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
-- 9.0 N083 Where to fish: what a zone asks of you. Pure.
---------------------------------------------------------------------------
-- zone: a zone name; doc: the data's entry for it ({ skill, water, lure })
-- or nil; fish: your catches there ({ [id] = { n, lo, hi } }); pools: the
-- pools the data documents there. Each requirement is { value, label }:
-- label "documented" (the data), "observed" (only your catches: the lowest
-- skill you caught anything at, which is not the game's rule) or "unknown".
function FI.Card(zone, doc, fish, pools)
    doc = type(doc) == "table" and doc or {}
    local out = { zone = zone, pools = pools or {} }
    local function Field(v) if v ~= nil and v ~= "" then return { value = v, label = "documented" } end end
    out.water = Field(doc.water) or { label = "unknown" }
    out.lure = Field(doc.lure) or { label = "unknown" }
    out.skill = Field(tonumber(doc.skill))
    if not out.skill then
        local lo, n = nil, 0
        for _, e in pairs(type(fish) == "table" and fish or {}) do
            if type(e) == "table" then
                n = n + (tonumber(e.n) or 0)
                if tonumber(e.lo) and (not lo or e.lo < lo) then lo = e.lo end
            end
        end
        out.skill = lo and { value = lo, label = "observed", n = n } or { label = "unknown" }
    end
    return out
end

FI.LABEL_TEXT = { documented = L["documented"], observed = L["your catches only, not the game's rule"], unknown = L["unknown"] }

function FI.CardLines(c)
    local out = {}
    local function Line(what, f, fmt)
        local v = f.value ~= nil and (fmt and fmt:format(f.value) or tostring(f.value)) or L["unknown"]
        local text = ("%s: %s"):format(what, v)
        if f.label ~= "unknown" then text = text .. " (" .. FI.LABEL_TEXT[f.label] .. ")" end
        out[#out + 1] = text
    end
    Line(L["Skill"], c.skill, c.skill.label == "observed" and L["caught at %d"] or nil)
    Line(L["Water"], c.water)
    Line(L["Lure"], c.lure)
    if #c.pools > 0 then out[#out + 1] = (L["Pools the data documents here: %s"]):format(table.concat(c.pools, ", ")) end
    return out
end

---------------------------------------------------------------------------
-- 9.0 N084 What the catch is made of. Pure.
---------------------------------------------------------------------------
-- A catch's kind: "junk" (grey quality), "fish" (the data documents it from
-- fishing, or its name says it's raw fish), else "other" (chests, keys,
-- quest items). info = { quality, name, documented }.
function FI.Classify(info)
    info = info or {}
    if tonumber(info.quality) == 0 then return "junk" end
    if info.documented then return "fish" end
    if type(info.name) == "string" and info.name:find("^Raw ") then return "fish" end
    return "other"
end

-- items = { [id] = n }; classify(id) -> kind. { fish, junk, other = { n,
-- kinds = { ids } }, total }. Pure.
function FI.Composition(items, classify)
    local out = { total = 0, fish = { n = 0, kinds = {} }, junk = { n = 0, kinds = {} }, other = { n = 0, kinds = {} } }
    local ids = {}
    for id in pairs(items or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local n = tonumber(items[id]) or 0
        if n > 0 then
            local k = out[classify(id)] or out.other
            k.n = k.n + n
            k.kinds[#k.kinds + 1] = id
            out.total = out.total + n
        end
    end
    return out
end

function FI.CompositionText(c)
    if c.total <= 0 then return nil end
    local function P(k) return math.floor(c[k].n * 100 / c.total + 0.5) end
    return (L["fish %d%%, junk %d%%, other %d%%"]):format(P("fish"), P("junk"), P("other"))
end

---------------------------------------------------------------------------
-- 9.0 N085 Skill from your catches. Pure.
---------------------------------------------------------------------------
FI.SKILL_BAND = 25        -- sessions that started this close to your skill count
FI.SKILL_SAMPLES = 50     -- catches before the estimate stops warning
FI.SKILL_POINTS = 3       -- points gained before the estimate stops warning

-- list: sessions with skill0, skill1; skill: yours now. Returns { catches,
-- points, perPoint (catches a point), sessions, few } or nil with no
-- usable session. Catches get-aways aren't noted, so a cast that caught
-- nothing isn't in it.
function FI.SkillProgress(list, skill)
    skill = tonumber(skill)
    local out = { catches = 0, points = 0, sessions = 0 }
    for _, s in ipairs(list or {}) do
        local a, b = tonumber(s.skill0), tonumber(s.skill1)
        if a and b and b >= a and (not skill or math.abs(a - skill) <= FI.SKILL_BAND) then
            -- Catches after the first reading, up to the last.
            local n = (tonumber(s.catches) or 0) - (tonumber(s.skillAt) or 1)
            if n > 0 then
                out.catches, out.points, out.sessions = out.catches + n, out.points + (b - a), out.sessions + 1
            end
        end
    end
    if out.sessions == 0 then return nil end
    if out.points > 0 then out.perPoint = out.catches / out.points end
    out.few = out.catches < FI.SKILL_SAMPLES or out.points < FI.SKILL_POINTS
    return out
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
    local B = E.Branches
    local okS, skill = pcall(function() return B and B.GetProfessionSkill and B:GetProfessionSkill("Fishing") end)
    local map = E.MyPins and E.MyPins.Here and E.MyPins:Here()
    FI.Catch(st, zone, items, Now(), okS and tonumber(skill) or nil, map)
    Save(st)
end
E:OnGameEvent("LOOT_OPENED", "FishingIntel", function() pcall(FI.NoteLoot, FI) end)

local function DocumentedNow()
    local PD = E.ProfData
    if PD and PD.Ensure then pcall(PD.Ensure, PD) end
    return FI.Documented(PD and PD.data and PD.data.sources)
end

local PD0 = E.ProfData
if PD0 and PD0.data then PD0.data.fishingZones = PD0.data.fishingZones or {} end

local function Classifier()
    local doc = DocumentedNow()
    return function(id)
        local name, quality
        if GetItemInfo then
            local ok, n, _, q = pcall(GetItemInfo, id)
            if ok then name, quality = Plain(n), Plain(q) end
        end
        return FI.Classify({ quality = quality, name = name, documented = doc[id] ~= nil })
    end
end

local function AllSessions()
    local st = State()
    local all = {}
    if st.cur then all[1] = st.cur end
    for _, s in ipairs(st.list or {}) do all[#all + 1] = s end
    return all
end

local function HereZone(arg)
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if arg ~= "" then return arg end
    return GetRealZoneText and Plain(GetRealZoneText()) or nil
end

function FI:ShowCard(arg)
    local zone = HereZone(arg)
    if not zone then Say(L["Type a zone: /ag fishing card Elwynn Forest"]); return end
    local PD = E.ProfData
    local data = PD and PD.data or {}
    local book, entry = Book(), nil
    local want = zone:lower()
    for z in pairs(book) do if z:lower() == want then zone = z end end
    for z, d in pairs(data.fishingZones or {}) do if tostring(z):lower() == want then entry, zone = d, z end end
    local pools = {}
    for _, d in pairs(DocumentedNow()) do
        if d.zone and tostring(d.zone):lower() == zone:lower() then
            for _, p in ipairs(d.pools) do
                local dup = false
                for _, q in ipairs(pools) do if q == p then dup = true end end
                if not dup then pools[#pools + 1] = p end
            end
        end
    end
    table.sort(pools)
    Say((L["Fishing in %s:"]):format(zone))
    for _, line in ipairs(FI.CardLines(FI.Card(zone, entry, book[zone], pools))) do AetherGuide.Out("  " .. line) end
end

function FI:ShowCatch(arg)
    local zone = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    local items = {}
    for _, s in ipairs(AllSessions()) do
        if zone == "" or tostring(s.zone):lower():find(zone, 1, true) then
            for id, n in pairs(s.items or {}) do items[id] = (items[id] or 0) + n end
        end
    end
    local c = FI.Composition(items, Classifier())
    if c.total == 0 then
        Say(L["No fishing sessions yet."])
        if not FI.On() then AetherGuide.Out("  " .. L["Turn on \"Compare my fishing sessions\" in the professions settings, then fish."]) end
        return
    end
    Say((L["What you caught (%d): %s"]):format(c.total, FI.CompositionText(c)))
    for _, k in ipairs({ "fish", "junk", "other" }) do
        local names = {}
        for i, id in ipairs(c[k].kinds) do if i <= 6 then names[#names + 1] = Name(id) end end
        if #names > 0 then
            local head = k == "fish" and L["Fish"] or (k == "junk" and L["Junk"] or L["Other"])
            AetherGuide.Out(("  %s %d: %s"):format(head, c[k].n, table.concat(names, ", ")))
        end
    end
    AetherGuide.Out("  " .. L["From your fishing sessions only. Junk is grey quality; fish are what the data documents from fishing or raw fish."])
end

function FI:ShowSkill(arg)
    local B = E.Branches
    local skill = B and B.GetProfessionSkill and tonumber(B:GetProfessionSkill("Fishing")) or nil
    local target = tonumber(tostring(arg or ""):match("(%d+)"))
    local p = FI.SkillProgress(AllSessions(), skill)
    if not p then
        Say(L["No fishing sessions with your skill noted near your skill yet."])
        if not FI.On() then AetherGuide.Out("  " .. L["Turn on \"Compare my fishing sessions\" in the professions settings, then fish."]) end
        return
    end
    if not p.perPoint then
        Say((L["%d catches noted near your skill and no point gained in them yet."]):format(p.catches))
        return
    end
    Say((L["About %.1f catches a point near your skill (%d catches, %d points, %d sessions)."]):format(p.perPoint, p.catches, p.points, p.sessions))
    if skill and target and target > skill then
        AetherGuide.Out("  " .. (L["To %d: about %d catches, if the pace holds."]):format(target, math.ceil((target - skill) * p.perPoint)))
    end
    if p.few then AetherGuide.Out("  " .. (L["Few samples: fish %d catches and %d points or more for a steadier estimate."]):format(FI.SKILL_SAMPLES, FI.SKILL_POINTS)) end
    AetherGuide.Out("  " .. L["Only catches are noted, not casts that got away, and points come slower as your skill grows."])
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
        local comp = z.items and FI.CompositionText(FI.Composition(z.items, Classifier()))
        if comp then line = line .. " · " .. comp end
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
    card = function(a) FI:ShowCard(a) end,
    catch = function(a) FI:ShowCatch(a) end,
    skill = function(a) FI:ShowSkill(a) end,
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
    cmd.help = L["where you've caught a fish most, from your own catches; also atlas, sessions, card, catch and skill"]
end
