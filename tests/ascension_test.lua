-- The 7.0 shared plug-in points: opportunities and knowledge.
-- Run from the repo root: lua5.1 tests/ascension_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, E = H.test, H.eq, H.Engine
assert(loadfile("Ascension.lua"))("AetherGuide", {})

test("opportunities from every source, ranked, a broken source skipped", function()
    E:RegisterOpportunitySource("a", function()
        return { { id = "slow", title = "Long farm", minutes = 120, reward = 0.6, relevance = 0.5 },
                 { id = "quick", title = "Quick turn-in", minutes = 5, reward = 0.6, relevance = 0.5 } }
    end)
    E:RegisterOpportunitySource("broken", function() error("boom") end)
    E:RegisterOpportunitySource("b", function() return { { id = "quick", title = "duplicate" } } end)
    local list = E:Opportunities({})
    eq(#list, 2, "duplicates and the broken source left out")
    eq(list[1].id, "quick", "the quick one first")
    eq(list[1].source == "a" or list[1].source == "b", true, "its source is named")
    eq(#E:Opportunities({ limit = 1 }), 1, "limit")
end)

test("feedback and dismissals change the ranking", function()
    E.Ascension.feedback = { slow = 1, quick = -1 }
    local list = E:Opportunities({})
    assert(list[1].score > 0)
    E.Ascension.dismissed = { slow = true }
    list = E:Opportunities({})
    eq(#list, 1, "dismissed left out")
    E.Ascension.feedback, E.Ascension.dismissed = nil, nil
end)

test("knowledge search asks every provider; exact names first", function()
    E:RegisterKnowledgeProvider("quest", { search = function(q)
        return { { id = 1, title = "The Defias Brotherhood" }, { id = 2, title = "Defias" } } end,
        inspect = function(id) return { "quest " .. id } end })
    E:RegisterKnowledgeProvider("bad", { search = function() error("x") end })
    local r = E:KnowledgeSearch("Defias")
    eq(r[1].title, "Defias", "exact match first")
    eq(r[1].kind, "quest")
    eq(E:KnowledgeInspect("quest", 1)[1], "quest 1")
    eq(#E:KnowledgeSearch(""), 0, "empty query")
    eq(E:RegisterKnowledgeProvider("x", {}), false, "a provider needs search")
end)

H.done()
