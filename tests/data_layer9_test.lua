-- 9.0 work order 03 (Data Intelligence quality), the data layer itself
-- (DataLayer.lua): confidence rules for each kind of entity (9012), comparing
-- structured values (9013), the bounded entity cache and stale records (9014)
-- and dataset provenance with quarantine (9015).
-- Run from the repo root: lua5.1 tests/data_layer9_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name) else failed = failed + 1; print("  FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local clock = 0
function GetTime() return clock end
AetherGuide = { L = setmetatable({}, { __index = function(_, k) return k end }) }
local E = AetherGuide
assert(loadfile("DataLayer.lua"))("AetherGuide", {})
local Leg = E.DataLayer
print("9.0 data layer: confidence by kind, comparisons, cache, provenance")

-- One source per test, answering from a table: data[kind][id] = fields.
local n = 0
local function Source(trust, data, extra)
    n = n + 1
    local id = "src" .. n
    local s = { trust = trust, get = function(kind, eid) return data[kind] and data[kind][eid] end }
    for k, v in pairs(extra or {}) do s[k] = v end
    E:RegisterEntitySource(id, s)
    return id, s
end
local function Reset() Leg.sources, Leg.order = {}, {}; E:ForgetEntities() end

---------------------------------------------------------------------------
-- 9012
---------------------------------------------------------------------------
test("9012 a 0.1-trust record with nothing but reagents is not sure (it was 1.0)", function()
    Reset()
    Source(0.1, { item = { [5] = { reagents = { { 2589, 2 } } } }, recipe = { [7] = { reagents = { 2589 } } } })
    local r = E:Entity("item", 5)
    assert(r.confidence <= 0.1, "confidence " .. r.confidence)
    eq(r.verified, false)
    eq(r.missing[1], "name", "what it lacks")
    assert(E:Entity("recipe", 7).confidence <= 0.1)
end)

-- For each kind: a full record from a trusted source, the same record with
-- a key field missing (sparse), two sources that disagree on a key field
-- (conflicting), nothing at all (missing) and a full record from a weak
-- source (low trust).
local FULL = {
    quest = { name = "Hides", map = 1437, x = 47.8, y = 56.2, level = 24 },
    npc = { name = "Ann", map = 1429, x = 40, y = 40, level = 10 },
    item = { name = "Linen Cloth", quality = 1 },
    object = { name = "Crate", map = 1429 },
    place = { map = 1429, x = 10, y = 10 },
    zone = { name = "Elwynn Forest" },
    spell = { name = "Fireball" },
    recipe = { name = "Bolt of Linen", profession = "Tailoring" },
    faction = { name = "Stormwind" },
}
local SPARSE_DROP = { quest = "x", npc = "map", item = nil, object = "map", place = nil, zone = nil, spell = nil, recipe = nil, faction = nil }
local CONFLICT = { quest = "x", npc = "x", item = "name", object = "name", place = "y", zone = "name", spell = "name", recipe = "name", faction = "name" }

for kind, full in pairs(FULL) do
    test("9012 " .. kind .. ": full, sparse, conflicting, missing and low-trust records", function()
        Reset()
        local copy = {}
        for k, v in pairs(full) do copy[k] = v end
        Source(0.9, { [kind] = { [1] = copy } })
        local r = E:Entity(kind, 1)
        eq(r.verified, true, "full and trusted")
        -- sparse: a key field gone
        local drop = SPARSE_DROP[kind]
        if drop then
            Reset()
            local sparse = {}
            for k, v in pairs(full) do if k ~= drop then sparse[k] = v end end
            Source(0.9, { [kind] = { [2] = sparse } })
            local s = E:Entity(kind, 2)
            assert(s.confidence <= Leg.SPARSE, "sparse " .. kind .. " " .. s.confidence)
            eq(s.verified, false, "sparse")
        end
        -- only side facts (no key field at all)
        Reset()
        Source(0.9, { [kind] = { [3] = { note = "side fact" } } })
        assert(E:Entity(kind, 3).confidence <= Leg.MISSING, "nothing that names or places it")
        -- conflicting
        Reset()
        local other = {}
        for k, v in pairs(full) do other[k] = v end
        local f = CONFLICT[kind]
        other[f] = type(full[f]) == "number" and full[f] + 30 or (tostring(full[f]) .. " Other")
        Source(0.9, { [kind] = { [4] = full } })
        Source(0.9, { [kind] = { [4] = other } })
        local c = E:Entity(kind, 4)
        eq(c.conflicts[f], true, "conflict on " .. f)
        eq(c.verified, false, "conflicting")
        -- missing
        eq(E:Entity(kind, 99), nil, "nobody knows it")
        -- low trust
        Reset()
        Source(0.1, { [kind] = { [5] = full } })
        assert(E:Entity(kind, 5).confidence <= 0.1, "low trust")
    end)
end

test("9012 an NPC that stands in many places needs no single spot", function()
    Reset()
    Source(0.9, { npc = { [1] = { name = "Wolf", level = 5, spawnCount = 12 } } })
    eq(E:Entity("npc", 1).verified, true)
    Reset()
    Source(0.9, { npc = { [1] = { name = "Guard", level = 5, spawnCount = 1 } } })
    eq(E:Entity("npc", 1).verified, false, "one spawn and no spot")
end)

---------------------------------------------------------------------------
-- 9013
---------------------------------------------------------------------------
test("9013 equal nested values agree, whatever their order or how they are written", function()
    eq(Leg.Same("rewards", { 3, 1, 2 }, { 1, 2, 3 }), true, "a list is a set")
    eq(Leg.Same("spot", { map = 1429, x = 47.8, y = 56.2 }, { y = 56.0, x = 48.2, map = 1429 }), true, "x and y within a unit")
    eq(Leg.Same("level", "12", 12), true, "a number as text")
    eq(Leg.Same("name", "Highland  Hides ", "Highland Hides"), true, "spaces")
    eq(Leg.Same("deep", { a = { b = { 1, 2 } } }, { a = { b = { 2, 1 } } }), true, "deeper")
    eq(Leg.Same("pairs", { { 1, 2 }, { 3, 4 } }, { { 1, 2 }, { 3, 4 } }), true, "a list of lists")
    eq(Leg.Same("e", {}, {}), true, "two empty tables")
end)

test("9013 meaningful differences disagree, both ways round", function()
    local cases = {
        { "rewards", { 1, 2 }, { 1, 2, 3 } }, { "spot", { map = 1429, x = 40 }, { map = 1430, x = 40 } },
        { "spot", { map = 1429 }, { map = 1429, x = 1 } }, { "level", 0 / 0, 0 / 0 }, { "level", 12, { 12 } },
        { "name", "Ann", "Bob" }, { "level", 12, 13 }, { "pairs", { { 1, 2 } }, { { 1, 3 } } }, { "e", {}, { 1 } },
    }
    for i, c in ipairs(cases) do
        eq(Leg.Same(c[1], c[2], c[3]), false, "case " .. i)
        eq(Leg.Same(c[1], c[3], c[2]), false, "case " .. i .. " reversed")
    end
end)

test("9013 merging: equal tables from two sources are no conflict, different ones are, and say what", function()
    Reset()
    Source(0.9, { quest = { [1] = { name = "Q", map = 1, x = 1, y = 1, rewards = { 10, 11 }, pre = { [5] = true } },
                            [2] = { name = "Q2", map = 1, x = 1, y = 1, rewards = { 10, 11 } } } })
    Source(0.6, { quest = { [1] = { rewards = { 11, 10 }, pre = { [5] = true } }, [2] = { rewards = { 10, 12 } } } })
    local r = E:Entity("quest", 1)
    eq(r.conflicts.rewards, nil, "same rewards"); eq(r.conflicts.pre, nil, "same keys")
    assert(r.fieldConfidence.rewards > 0.9, "agreeing sources add up")
    local w = E:Entity("quest", 2)
    eq(w.conflicts.rewards, true, "different rewards")
    eq(Leg.Describe(w.sources.rewards[2].value), "{10, 12}", "shown as the list, not '(list)'")
    eq(Leg.Describe({ y = 2, x = 1 }), "{x=1, y=2}", "keys in a fixed order")
end)

---------------------------------------------------------------------------
-- 9014
---------------------------------------------------------------------------
test("9014 the cache stays within its capacity under stress", function()
    Reset()
    local asked = 0
    E:RegisterEntitySource("many", { trust = 0.9, get = function(kind, id) asked = asked + 1; return { name = "N" .. id } end })
    for i = 1, Leg.CACHE_MAX * 5 do E:Entity("item", i) end
    assert(Leg.CacheSize() <= Leg.CACHE_MAX, "kept " .. Leg.CacheSize())
    assert(Leg.stats.evictions > 0, "old records went")
    -- A record used again and again stays.
    asked = 0
    for i = 1, Leg.CACHE_MAX * 2 do E:Entity("item", 1); E:Entity("item", 100000 + i) end
    local before = asked
    E:Entity("item", 1)
    eq(asked, before, "a busy record is still kept")
end)

test("9014 a source that changes gives fresh values; other kinds keep theirs", function()
    Reset()
    local data = { quest = { [1] = { name = "Old", map = 1, x = 1, y = 1 } }, npc = { [2] = { name = "Ann", map = 1, x = 2, y = 2 } } }
    local rev = 1
    local npcAsked = 0
    local _, s = Source(0.9, data, { kinds = { quest = true }, revision = function() return rev end })
    E:RegisterEntitySource("npcs", { kinds = { npc = true }, trust = 0.9, get = function(k, id) npcAsked = npcAsked + 1; return data.npc[id] end })
    eq(E:Entity("quest", 1).name, "Old")
    E:Entity("npc", 2)
    data.quest[1] = { name = "New", map = 1, x = 1, y = 1 }
    eq(E:Entity("quest", 1).name, "Old", "cached until the source says it changed")
    rev = 2
    clock = clock + 5 -- the next look at the revisions
    eq(E:Entity("quest", 1).name, "New", "the revision moved: merged again")
    local asked = npcAsked
    E:Entity("npc", 2)
    eq(npcAsked, asked, "NPC records weren't touched")
    data.quest[1] = { name = "Newer", map = 1, x = 1, y = 1 }
    local gen = Leg.generation
    E:EntitySourceChanged(next(Leg.sources) and "src" .. n)
    assert(Leg.generation > gen, "callers can tell")
    eq(E:Entity("quest", 1).name, "Newer", "changed by hand")
end)

---------------------------------------------------------------------------
-- 9015
---------------------------------------------------------------------------
test("9015 a dataset without full provenance, or for another client, is quarantined", function()
    Reset()
    Leg.profile = "forever"
    E:RegisterDataset("good", { source = "QuestieDB", version = "blob 1", scope = "NPC names", licence = "GPL-3.0", build = "forever" })
    E:RegisterDataset("nolicence", { source = "Somewhere", version = "1", scope = "NPC names" })
    E:RegisterDataset("classic", { source = "Old data", version = "1", scope = "NPC names", licence = "MIT", build = "classic" })
    E:RegisterDataset("late", { source = "A pack", version = function() return "2.1" end, scope = "Loot", licence = "MIT" })
    E:RegisterEntitySource("a", { trust = 0.6, dataset = "good", get = function() return { name = "Good" } end })
    E:RegisterEntitySource("b", { trust = 0.9, dataset = "nolicence", get = function() return { name = "Unlicensed" } end })
    E:RegisterEntitySource("c", { trust = 1, dataset = "classic", get = function() return { name = "Classic" } end })
    E:RegisterEntitySource("d", { trust = 0.5, dataset = "late", get = function() return { level = 3 } end })
    E:RegisterEntitySource("e", { trust = 0.9, reference = true, get = function() return { name = "No dataset" } end })
    E:RegisterEntitySource("f", { trust = 0.5, dataset = "nowhere", get = function() return { name = "Unknown dataset" } end })
    local r = E:Entity("npc", 1)
    eq(r.name, "Good", "only the documented data")
    eq(#r.sources.name, 1)
    eq(r.level, 3, "a version read when asked counts")
    local why = {}
    for _, q in ipairs(E:QuarantinedSources()) do why[q.source] = q.reason end
    eq(why.b, "noLicence"); eq(why.c, "otherBuild"); eq(why.e, "noDataset"); eq(why.f, "unknownDataset")
    eq(why.a, nil); eq(why.d, nil)
    Leg.profile = "classic"; E:ForgetEntities()
    eq(E:Entity("npc", 1).name, "Classic", "applies again on its own client")
    Leg.profile = nil
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
