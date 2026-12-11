-- 8.1 phase 07: mastery tree (8061), profession guide (8066) and what an
-- advanced step takes (8069), with the workshop's words (/ag workshop ...).
-- Run from the repo root: lua5.1 tests/profession_mastery_test.lua
local H = dofile("tests/prof81_fixture.lua")
local test, eq, E = H.test, H.eq, H.Engine
local PMX, WS, RC, PD = E.ProfMastery, E.Workshop, E.RecipeCollection, E.ProfData
print("AetherGuide 8.1 profession mastery")

local function tierOf(t, rank) for _, x in ipairs(t.tiers) do if x.rank == rank then return x end end end

test("the mastery tree splits recipes by rank, marks where you are and what you can learn now", function()
    local rec = { spells = { [100] = true }, names = {} }
    local t = PMX.Tree(PD.data, "Tailoring", rec, 110, 150, "Alliance", {})
    local a, j, x, art = tierOf(t, "Apprentice"), tierOf(t, "Journeyman"), tierOf(t, "Expert"), tierOf(t, "Artisan")
    eq(a.known .. "/" .. a.total, "1/1", "apprentice band")
    eq(a.reached, true, "apprentice done")
    eq(j.total, 3, "three recipes from 75 to 149")
    eq(j.now, 2, "two of them you can learn at 110")
    eq(j.here, true, "you're in the journeyman band")
    eq(x.total, 2, "150 and 160 are expert")
    eq(art.total, 0, "nothing past 225 in the data")
    eq(t.goal.kind, "collect", "learn what you can first")
    local lines = PMX.TreeLines(t)
    eq(H.has(lines, "[x]"), true, "done tier marked")
    eq(H.has(lines, "[>]"), true, "current tier marked")
    eq(H.has(lines, "Next goal"), true, "a next goal")
end)

test("the next goal is training at the cap, learning with no skill, and mastery at the top", function()
    local all = { spells = { [100] = true, [101] = true, [102] = true, [103] = true, [104] = true, [105] = true }, names = {} }
    eq(PMX.Tree(PD.data, "Tailoring", all, 150, 150, "Alliance").goal.kind, "train", "at the cap: train")
    eq(PMX.Tree(PD.data, "Tailoring", nil, nil, nil, "Alliance").goal.kind, "learn", "no skill: learn the profession")
    eq(PMX.Tree(PD.data, "Tailoring", all, 300, 300, "Alliance").goal.kind, "master", "everything known")
    local some = { spells = { [100] = true }, names = {} }
    eq(PMX.Tree(PD.data, "Tailoring", some, 300, 300, "Alliance").goal.kind, "collect", "at 300 with recipes left: collect them")
    eq(PMX.Tree(PD.data, "Tailoring", all, 130, 150, "Alliance").goal.kind, "climb", "nothing to learn: climb")
end)

test("specializations hang off the tree", function()
    local t = PMX.Tree(PD.data, "Tailoring", nil, 10, 75, "Alliance", { { text = "Spec One", level = 40 } })
    local lines = PMX.TreeLines(t)
    eq(H.has(lines, "Spec One - level 40"), true, "spec listed with its level")
end)

test("rank for a skill and the tier a skill is in", function()
    eq(PMX.RankFor(60).rank, "Apprentice", "60")
    eq(PMX.RankFor(75).rank, "Apprentice", "75 is still apprentice's top")
    eq(PMX.RankFor(76).rank, "Journeyman", "76")
    eq(PMX.RankFor(300).rank, "Artisan", "300")
    eq(select(2, PMX.TierOf(300)).rank, "Artisan", "300 is in the last tier")
    eq(select(2, PMX.TierOf(1)).rank, "Apprentice", "1")
end)

test("what a recipe takes: skill and rank, learning it, materials and the recipes that make them", function()
    local st = { skill = 110, cap = 150, rec = { spells = {}, names = {} }, have = function(id) return id == 5002 and 1 or 0 end,
        faction = "Alliance", profs = { Tailoring = true },
        gather = function(name) return WS.NodeFor(name, PD.data.nodes) end }
    local tree = PMX.RecipeNeeds(PD.data, 102, st)
    local lines = PMX.NeedLines(tree)
    eq(H.has(lines, "[ ] Tailoring skill 160"), true, "skill not reached")
    eq(H.has(lines, "train Expert (up to 225)"), true, "rank to train")
    eq(H.has(lines, "[ ] learn the recipe"), true, "not known")
    eq(H.has(lines, "Buckle x2 (you have 1)"), true, "material with what you hold")
    eq(H.has(lines, "made with Buckle D (Blacksmithing 50)"), true, "what makes it, in another profession")
    eq(H.has(lines, "gather: Copper Vein"), true, "its own material is gathered")
end)

test("done parts are marked and recipes that make each other don't loop", function()
    local st = { skill = 200, cap = 225, rec = { spells = { [102] = true }, names = {} }, have = function() return 5 end, faction = "Alliance" }
    local lines = PMX.NeedLines(PMX.RecipeNeeds(PD.data, 102, st))
    eq(H.has(lines, "[x] Tailoring skill 160"), true, "skill reached")
    eq(H.has(lines, "[x] learn the recipe"), true, "known")
    eq(H.has(lines, "[x] Buckle x2"), true, "held")
    local loop = PMX.NeedLines(PMX.RecipeNeeds(PD.data, 300, { skill = 1, have = function() return 0 end }))
    eq(#loop < 40, true, "a loop stops")
end)

test("a profession's graph names the professions its recipes lean on", function()
    local g = PMX.ProfessionGraph(PD.data, "Tailoring", { { text = "Spec One", level = 40, quest = nil } }, { Mining = 1 })
    eq(g.leans[1].prof, "Blacksmithing", "a tailoring recipe takes a blacksmithing part")
    local lines = PMX.GraphLines(g, 110, 150)
    eq(H.has(lines, "[x] Apprentice"), true, "apprentice done")
    eq(H.has(lines, "[ ] Journeyman"), true, "journeyman not done")
    eq(H.has(lines, "(trained)"), true, "trained but not reached")
    eq(H.has(lines, "Blacksmithing: 1 recipes"), true, "lean listed")
    eq(H.has(lines, "Mining (1 recipe materials)"), true, "gathering listed")
end)

test("the profession guide: topics, a page per profession and pack entries, found by words", function()
    E:RegisterProfessionData({ knowledge = { { id = "x", title = "Pack note", text = "A note from the pack." },
        { id = "y", profession = "Tailoring", text = "Tailoring note from the pack." } } })
    local entries = PMX.Entries(PD.data, "Alliance")
    local found = PMX.Search(entries, "orange")
    eq(found[1] and found[1].id, "colours", "colour topic found by a word")
    eq(PMX.Search(entries, "pack note")[1].id, "pack:x", "pack entry found")
    local prof = PMX.Search(entries, "prof:Tailoring")[1]
    local lines = PMX.EntryLines(prof)
    eq(H.has(lines, "recipes in the data"), true, "counts from the data")
    eq(H.has(lines, "Tailoring note from the pack."), true, "pack's profession note")
    eq(#PMX.Search(entries, "zzzz"), 0, "nothing for nonsense")
end)

test("the guide is in the knowledge search, and inspect gives its lines", function()
    local res = E:KnowledgeSearch("specialization", 10, { profguide = true })
    eq(res[1] and res[1].id, "specs", "specializations topic")
    local lines = E:KnowledgeInspect("profguide", "ranks")
    eq(lines and lines[1], "Profession ranks", "inspect title")
    eq(E:KnowledgeInspect("profguide", "nope"), nil, "unknown entry")
end)

test("workshop words: known ones run, unknown ones list the words", function()
    eq(WS:Command("nothing here"), false, "unknown word")
    local lines = H.capture(function() E.slashCommands.workshop.fn("help") end)
    eq(H.has(lines, "/ag workshop mastery"), true, "words listed")
    lines = H.capture(function() eq(WS:Command("mastery tailoring"), true, "mastery runs") end)
    eq(H.has(lines, "Tailoring mastery"), true, "the tree in chat")
    lines = H.capture(function() WS:Command("needs tailoring robe c") end)
    eq(H.has(lines, "What Robe C (Tailoring 160) takes:"), true, "a recipe's needs")
    lines = H.capture(function() WS:Command("needs tailoring nonsense") end)
    eq(H.has(lines, "No Tailoring recipe"), true, "an unknown recipe says so")
    lines = H.capture(function() WS:Command("needs tailoring") end)
    eq(H.has(lines, "advanced steps need"), true, "the profession graph")
    lines = H.capture(function() WS:Command("guide ranks") end)
    eq(H.has(lines, "Apprentice, Journeyman"), true, "a guide topic")
    eq(WS:AddCommand("mastery", function() end), false, "a word can only be added once")
end)

test("the workshop pages build their rows without errors", function()
    for _, page in ipairs({ "mastery:", "mastery:Tailoring", "profneeds:Tailoring", "profneeds:tailoring bolt a", "profguide:", "profguide:prof:Tailoring" }) do
        local rows = WS:Rows(page, {}, function() end)
        eq(#rows > 1, true, page .. " has rows")
    end
end)

H.done()
