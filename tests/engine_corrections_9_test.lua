-- 9.0 work orders 01-02 (9002, 9003, 9006-9008, 9010): the shared layer on its
-- own (DataLayer.lua, Ascension.lua): record confidence, malformed records,
-- duplicate registrations, opportunity and search result checks, and the
-- provider diagnostics.
-- Run from the repo root: lua5.1 tests/engine_corrections_9_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name) else failed = failed + 1; print("  FAIL " .. name .. ": " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
AetherGuide = { L = setmetatable({}, { __index = function(_, k) return k end }) }
local E = AetherGuide
assert(loadfile("Ascension.lua"))("AetherGuide", {})
assert(loadfile("DataLayer.lua"))("AetherGuide", {})
local Leg, Asc = E.DataLayer, E.Ascension
local NAN, INF = 0 / 0, math.huge
print("9.0 engine corrections (shared layer)")

local function Find(list, registry, id, problem)
    for _, d in ipairs(list) do
        if d.registry == registry and d.id == id and d.problem == problem then return d end
    end
end

test("9002 a 0.1-trust record with only reagents is 0.1 sure, never 1, for every kind", function()
    local kinds = { "quest", "npc", "item", "spell", "object", "place", "zone", "recipe", "faction" }
    for _, kind in ipairs(kinds) do
        local id = "low" .. kind
        E:RegisterEntitySource(id, { kinds = { [kind] = true }, trust = 0.1,
            get = function(k, eid) if eid == 9002 then return { reagents = { { 2589, 1 } } } end end })
        E:ForgetEntities()
        local r = E:Entity(kind, 9002)
        assert(r, kind .. ": the record is there")
        assert(r.confidence <= 0.1 + 1e-9, kind .. ": confidence " .. tostring(r.confidence))
        eq(r.verified, false, kind .. " is not verified")
        eq(E:ConfidenceLevel(r.confidence), "unverified", kind)
        Leg.sources[id] = nil
        for i = #Leg.order, 1, -1 do if Leg.order[i] == id then table.remove(Leg.order, i) end end
    end
    -- Key fields still lead when they're there: a sure name with an unsure extra field.
    E:RegisterEntitySource("sureName", { kinds = { item = true }, trust = 1, get = function() return { name = "Linen Cloth" } end })
    E:RegisterEntitySource("unsureExtra", { kinds = { item = true }, trust = 0.1, get = function() return { reagents = { { 1, 1 } } } end })
    E:ForgetEntities()
    eq(E:Entity("item", 2589).confidence, 1, "the name is what says what the item is")
    eq(E:Entity("item", 2589).fieldConfidence.reagents, 0.1, "the extra field keeps its own")
end)

test("9003 empty records, bad ids, non-finite numbers and wrong field kinds are left out", function()
    local calls = 0
    E:RegisterEntitySource("bad9003", { kinds = { npc = true }, trust = 0.9, get = function(kind, id)
        calls = calls + 1
        if id == 1 then return {} end
        if id == 2 then return { name = 5, map = -1, x = NAN, y = INF, level = "ten", f = function() end, [7] = "x" } end
        if id == 3 then return { name = "Kept", x = NAN, y = 40, map = 1.5, level = 12, spawns = { { 1, 2 } }, bad = { f = print } } end
        if id == 4 then return "not a record" end
        if id == 5 then error("boom") end
    end })
    E:ForgetEntities()
    for _, id in ipairs({ 0, -1, 1.5, NAN, INF, -INF, "", true, {}, print }) do
        eq(E:Entity("npc", id), nil, "id " .. tostring(id))
    end
    eq(calls, 0, "a bad id never reaches a source")
    eq(E:Entity(nil, 1), nil, "no kind"); eq(E:Entity(7, 1), nil, "a kind is text")
    eq(E:Entity("npc", 1), nil, "an empty record is no record")
    eq(E:Entity("npc", 2), nil, "nothing good left")
    local r = E:Entity("npc", 3)
    eq(r.name, "Kept"); eq(r.y, 40); eq(r.level, 12)
    eq(r.x, nil, "NaN left out"); eq(r.map, nil, "a map is a whole number"); eq(r.bad, nil, "a table with a function")
    eq(type(r.spawns), "table", "plain tables are kept")
    eq(r.confidence == r.confidence, true, "confidence is a number")
    eq(E:Entity("npc", 4), nil, "text instead of a record")
    eq(E:Entity("npc", 5), nil, "an error")
    eq(E:EntityConfidence("npc", NAN), nil, "callers get nil, not an error")
    -- A source with a NaN trust can't make NaN confidence.
    E:RegisterEntitySource("nanTrust", { kinds = { zone = true }, trust = NAN, get = function() return { name = "Elwynn Forest" } end })
    E:ForgetEntities()
    local z = E:Entity("zone", 1429)
    eq(z.confidence == z.confidence, true, "not NaN"); eq(z.confidence, 0)
    eq(E:RegisterEntitySource("", { get = function() end }), false, "an empty id")
    eq(E:RegisterEntitySource("kindsText", { kinds = "npc", get = function() end }), false, "kinds must be a table")
end)

test("9006 a second registration under a taken id keeps the first unless replace is explicit", function()
    local function first() return { { id = "one", title = "First" } } end
    local function second() return { { id = "two", title = "Second" } } end
    eq(E:RegisterOpportunitySource("dup9006", first), true)
    eq(E:RegisterOpportunitySource("dup9006", second), false, "refused")
    eq(Asc.sources.dup9006, first, "the original stays")
    eq(E:RegisterOpportunitySource("dup9006", first), true, "the same function again is fine")
    eq(E:RegisterOpportunitySource("dup9006", second, { replace = true }), true, "an explicit replace")
    eq(Asc.sources.dup9006, second)
    Asc.sources.dup9006 = nil

    local p1 = { search = function() return {} end }
    local p2 = { search = function() return {} end }
    eq(E:RegisterKnowledgeProvider("dup9006", p1), true)
    eq(E:RegisterKnowledgeProvider("dup9006", p2), false)
    eq(Asc.providers.dup9006, p1)
    eq(E:RegisterKnowledgeProvider("dup9006", p2, { replace = true }), true)
    eq(Asc.providers.dup9006, p2)
    Asc.providers.dup9006 = nil

    local s1 = { get = function() return { name = "One" } end, kinds = { faction = true } }
    local s2 = { get = function() return { name = "Two" } end, kinds = { faction = true } }
    eq(E:RegisterEntitySource("dup9006", s1), true)
    eq(E:RegisterEntitySource("dup9006", s2), false)
    E:ForgetEntities()
    eq(E:Entity("faction", 9006).name, "One", "the first source answers")
    eq(E:RegisterEntitySource("dup9006", s2, { replace = true }), true)
    eq(E:Entity("faction", 9006).name, "Two")

    local c1 = function() return {} end
    eq(E:RegisterGuideCheck("dup9006", c1), true)
    eq(E:RegisterGuideCheck("dup9006", function() return {} end), false)
    eq(Leg.checks.dup9006.fn, c1)
    eq(E:RegisterGuideCheck("dup9006", function() return {} end, { replace = true }), true)
    -- Nobody but an extension (PublicAPI.lua) registers an ext: id.
    eq(E:RegisterOpportunitySource("ext:Alpha:main", first), false, "an extension's id")
    eq(E:RegisterEntitySource("ext:Alpha:main", s1), false)
    eq(E:RegisterOpportunitySource("ext:Alpha:main", first, { extension = "Alpha" }), true, "the extension itself")
    Asc.sources["ext:Alpha:main"] = nil
end)

test("9007 malformed opportunities are left out one by one; valid ones stay", function()
    for k in pairs(Asc.sources) do Asc.sources[k] = nil end
    E:RegisterOpportunitySource("mixed", function()
        return {
            { id = NAN, title = "NaN id" },
            { id = "ok", title = "Good", minutes = 5, reward = 0.6 },
            { id = "neg", title = "Negative", minutes = -3 },
            { id = "inf", title = "Forever", minutes = INF },
            { id = "nanmin", title = "NaN minutes", minutes = NAN },
            { id = "txt", title = "Text minutes", minutes = "10" },
            { id = "nanreward", title = "NaN reward", reward = NAN },
            { id = {}, title = "Table id" },
            { id = "kind", title = "Kind", kind = 3 },
            { title = "" }, "junk", 42,
            { id = 7, title = "Number id", minutes = 0 },
        }
    end)
    E:RegisterOpportunitySource("other", function() return { { id = "other", title = "Other source", minutes = 10 } } end)
    local list = E:Opportunities({})
    local ids = {}
    for _, o in ipairs(list) do ids[#ids + 1] = tostring(o.id) end
    table.sort(ids)
    eq(table.concat(ids, ","), "7,ok,other", "only the valid ones")
    for _, o in ipairs(list) do eq(o.score == o.score, true, "scores are numbers") end
    local d = Find(E:ProviderDiagnostics(), "opportunity", "mixed", "rejected")
    assert(d and d.detail:find("^11 left out"), "the rejections are noted: " .. tostring(d and d.detail))
    for k in pairs(Asc.sources) do Asc.sources[k] = nil end
end)

test("9008 search results with bad scores or unexpected types are left out before sorting", function()
    for k in pairs(Asc.providers) do Asc.providers[k] = nil end
    E:RegisterKnowledgeProvider("messy", { search = function()
        return {
            { id = 1, title = "Linen Good", score = 0.9 },
            { id = 2, title = "Linen NaN", score = NAN },
            { id = 3, title = "Linen Huge", score = 5 },
            { id = 4, title = "Linen Negative", score = -5 },
            { id = 5, title = "Linen Text", score = "1" },
            { id = 6, title = function() end },
            { id = print, title = "Linen Function id" },
            { id = NAN, title = "Linen NaN id" },
            { id = 9, title = "Linen Kind", kind = 7 },
            { id = 10, title = "Linen Detail", detail = {} },
            "junk",
            { id = 11, title = "Linen Plain" },
        }
    end })
    E:RegisterKnowledgeProvider("tidy", { search = function() return { { id = 1, title = "Linen Cloth", score = 0.95 } } end })
    local r = E:KnowledgeSearch("linen", 20)
    local titles = {}
    for _, x in ipairs(r) do titles[#titles + 1] = x.title end
    eq(table.concat(titles, "|"), "Linen Cloth|Linen Good|Linen Plain", "valid ones, best first")
    eq(r[3].score, 0.8, "a result without a score gets one")
    local d = Find(E:ProviderDiagnostics(), "knowledge", "messy", "rejected")
    assert(d and d.detail:find("^10 left out"), tostring(d and d.detail))
    for k in pairs(Asc.providers) do Asc.providers[k] = nil end
end)

test("9010 a throwing provider and a duplicate id are noted, with what to do, and the list is bounded", function()
    E:ClearProviderDiagnostics()
    E:RegisterOpportunitySource("thrower", function() error("kaboom") end)
    E:Opportunities({}); E:Opportunities({})
    local d = Find(E:ProviderDiagnostics(), "opportunity", "thrower", "error")
    assert(d, "noted"); eq(d.count, 2, "one entry, counted"); assert(d.detail:find("kaboom"), d.detail)
    assert(d.hint and d.hint:find("fix the error"), "says what to do")
    E:RegisterKnowledgeProvider("thrower", { search = function() error("nope") end, inspect = function() error("nope") end })
    E:KnowledgeSearch("x"); E:KnowledgeInspect("thrower", 1)
    eq(Find(E:ProviderDiagnostics(), "knowledge", "thrower", "error").count, 2)
    E:RegisterEntitySource("thrower", { get = function() error("bad source") end })
    E:ForgetEntities(); E:Entity("quest", 1)
    assert(Find(E:ProviderDiagnostics(), "entity", "thrower", "error"))
    E:RegisterGuideCheck("thrower", function() error("bad check") end)
    E:CheckGuide({ steps = { {} } })
    assert(Find(E:ProviderDiagnostics(), "guideCheck", "thrower", "error"))
    E:RegisterOpportunitySource("thrower", function() end)
    local dup = Find(E:ProviderDiagnostics(), "opportunity", "thrower", "duplicate")
    assert(dup and dup.hint:find("replace = true"), "duplicate noted with the fix")
    eq(E:ProviderDiagnostics()[1].problem, "duplicate", "newest first")
    local long = string.rep("x", 1000)
    E:NoteProviderProblem("opportunity", "long", "error", long)
    assert(#Find(E:ProviderDiagnostics(), "opportunity", "long", "error").detail <= Asc.MAX_DETAIL + 3, "detail is cut")
    for i = 1, 200 do E:RegisterOpportunitySource("many" .. i, function() end); E:RegisterOpportunitySource("many" .. i, function() end) end
    eq(#E:ProviderDiagnostics(), Asc.MAX_DIAGNOSTICS, "at most the cap")
    eq(E:ProviderDiagnostics()[1].id, "many200", "the newest kept")
    eq(#E:ProviderDiagnosticLines(5), 5)
    E:ClearProviderDiagnostics()
    eq(#E:ProviderDiagnostics(), 0)
    for k in pairs(Asc.sources) do Asc.sources[k] = nil end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
