-- 9.0 9262: search results by evidence (SearchSyntax.lua). is:verified,
-- is:uncertain and is:historical (several with commas) narrow a search by
-- the evidence behind each result; historical is a record only the
-- reference tables know. Every result keeps its evidence label whether a
-- filter is on or not: on the Knowledge Center's rows and the dashboard's.
-- Run from the repo root: lua5.1 tests/evidence_filters_test.lua
local H = dofile("tests/ui82_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local SQ, KC = E.SearchSyntax, E.KnowledgeCenter
print("AetherGuide evidence filters")

local function Src(...)
    local out = {}
    for _, s in ipairs({ ... }) do out[#out + 1] = { source = s, trust = 0.8 } end
    return out
end

test("evidence: verified, uncertain, historical, or none", function()
    eq(SQ.Evidence({ kind = "quest", id = 1 }, { confidence = 0.95, sources = { name = Src("routes", "questnames") } }), "verified")
    eq(SQ.Evidence({ kind = "quest", id = 1 }, { confidence = 0.5, sources = { name = Src("game") } }), "uncertain")
    eq(SQ.Evidence({ kind = "npc", id = 1 }, { confidence = 0.9, sources = { name = Src("npcdata"), map = Src("pointref") } }), "historical",
        "only the reference tables: historical even when sure-looking")
    eq(SQ.Evidence({ kind = "item", title = "x", confidence = 0.9 }), "verified")
    eq(SQ.Evidence({ kind = "item", title = "x", confidence = 0.2 }), "uncertain")
    eq(SQ.Evidence({ kind = "zone", historical = true }), "historical")
    eq(SQ.Evidence({ kind = "setting", title = "Sound" }), nil, "a setting has no evidence")
end)

test("is: reads the evidence words, several with commas; old words still work", function()
    local f = SQ.Parse("is:uncertain wolves")
    eq(f.evidence.uncertain, true); eq(f.words, "wolves")
    f = SQ.Parse("is:verified,historical")
    eq(f.evidence.verified, true); eq(f.evidence.historical, true); eq(f.evidence.uncertain, nil)
    eq(SQ.Parse("is:estimated").sure, "estimated")
    eq(SQ.Parse("is:estimated").evidence, nil)
    eq(#SQ.Parse("is:nonsense").bad, 1)
    local d = SQ.Describe(SQ.Parse("is:verified,historical"))
    assert(d:find("Verified", 1, true) and d:find("Historical reference", 1, true), d)
end)

local RESULTS = {
    { id = "a", title = "Wolf Pelts", confidence = 0.95 },
    { id = "b", title = "Wolf Den", confidence = 0.3 },
    { id = "c", title = "Wolf King", historical = true },
}
E:RegisterKnowledgeProvider("lore", { search = function()
    local out = {}
    for _, r in ipairs(RESULTS) do local c = {}; for k, v in pairs(r) do c[k] = v end; out[#out + 1] = c end
    return out
end }, { replace = true })
E:RegisterKnowledgeProvider("command", { search = function() return { { id = "w", title = "wolf command" } } end }, { replace = true })

local function Titles(list) local t = {}; for _, r in ipairs(list) do t[#t + 1] = r.title end; table.sort(t); return table.concat(t, ",") end

test("each filter keeps its own; a result with no evidence goes", function()
    eq(Titles(SQ.Search("is:verified wolf", 10)), "Wolf Pelts")
    eq(Titles(SQ.Search("is:uncertain wolf", 10)), "Wolf Den")
    eq(Titles(SQ.Search("is:historical wolf", 10)), "Wolf King")
    eq(Titles(SQ.Search("is:verified,historical wolf", 10)), "Wolf King,Wolf Pelts")
end)

test("labels stay on every result, with a filter or without", function()
    for _, r in ipairs(SQ.Search("is:historical wolf", 10)) do eq(r.evidenceLabel, "Historical reference") end
    local all = KC:Search("wolf", 10)
    local by = {}
    for _, r in ipairs(all) do by[r.title] = r end
    eq(by["Wolf Pelts"].evidenceLabel, "Verified")
    eq(by["Wolf Den"].evidenceLabel, "Uncertain")
    eq(by["Wolf King"].evidenceLabel, "Historical reference")
    eq(by["wolf command"].evidenceLabel, false, "no evidence, no label")
    local rows = H.page("know:is:uncertain wolf")
    assert(H.rowWith(rows, "Wolf Den") and H.rowWith(rows, "[Uncertain]"), "the Knowledge Center row says it")
    rows = H.page("know:wolf")
    assert(H.rowWith(rows, "[Historical reference]") and H.rowWith(rows, "[Verified]"), "and without a filter")
end)

test("the dashboard's row shows the label beside the kind", function()
    local src = io.open("Dashboard.lua"):read("*a")
    local body = src:match("local function FillKnowRow%(r, k%)(.-)\nend")
    assert(body and body:find("SQ.Tag", 1, true), "FillKnowRow uses the evidence tag")
    eq(SQ.Tag({ evidenceLabel = "Verified" }), "[Verified]")
    eq(SQ.Tag({ kind = "setting" }), "")
end)

H.done()
