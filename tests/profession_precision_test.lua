-- 9.0 work order 20: profession planning precision (9171-9180).
-- Run from the repo root: lua5.1 tests/profession_precision_test.lua
-- The recipes and numbers here are test data, not game facts.
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua",
    "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua", "ProfessionMarket.lua", "ProfessionAlts.lua", "CraftQueue.lua",
    "RecipeSources.lua", "ProfessionPlan.lua", "Workshop.lua", "CraftProjects.lua", "RecipeCollection.lua", "Ascension.lua",
    "DataLayer.lua", "ProfessionMastery.lua", "ProfessionPrecision.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local WS, CQ, CP, PP, CPJ, RS, PX = E.Workshop, E.CraftQueue, E.CraftProfit, E.ProfessionPlan, E.CraftProjects, E.RecipeSources, E.ProfPrecision
print("AetherGuide 9.0 profession planning precision")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

local function find(list, pat)
    for _, l in ipairs(list) do if tostring(l):find(pat, 1, true) then return l end end
    return nil
end

test("the module loads and adds its workshop words", function()
    assert(PX, "ProfessionPrecision loaded")
    for _, w in ipairs({ "afford", "ranks", "sources", "unlearn", "sequence", "branches", "matrix" }) do
        assert(WS.commands[w], "workshop word " .. w)
    end
end)

---------------------------------------------------------------------------
-- 9171 N071 output quantity accounting
---------------------------------------------------------------------------
test("9171: a craft that makes 1 to 2 is planned on the sure 1, never an average that breaks the plan", function()
    AetherGuideDB.craftRecipes = {}
    CP:Learn("Engineering", 5000, "Test Shells", 1, { [5001] = 1 }, 2)
    local r = CQ:Recipe(5000)
    eq(r.made, 1, "the sure count")
    eq(r.madeMax, 2, "the most")
    local plan = CQ:Plan(5000, 5, function() return 0 end)
    eq(plan.error, nil, "the plan isn't cut off")
    eq(plan.crafts[1].times, 5, "five crafts for five at one sure each")
    -- Recipes saved before 9.0 kept the average.
    AetherGuideDB.craftRecipes = { Engineering = { [5000] = { name = "Test Shells", made = 1.5, r = { [5001] = 1 } } } }
    local made, most = CQ.Yield(1.5)
    eq(made, 1, "old average: its floor is sure"); eq(most, 2, "and its ceiling the most")
    eq(CQ:Plan(5000, 3, function() return 0 end).error, nil, "an old average no longer breaks the plan")
end)

test("9171: batches round up and the rounding surplus is shown", function()
    local times, surplus, most = WS.Batches(7, 5)
    eq(times, 2, "two crafts of five for seven"); eq(surplus, 3, "three left over"); eq(most, nil, "a fixed yield")
    times, surplus, most = WS.Batches(4, 1, 3)
    eq(times, 4, "four crafts on the sure count"); eq(surplus, 0, "none sure"); eq(most, 8, "up to eight more")
    local recipes = { [900] = { made = 5, r = { [901] = 1 }, prof = "Engineering", confirmed = true, madeKnown = true },
        [800] = { made = 1, r = { [801] = 2 }, prof = "Alchemy", confirmed = false, madeKnown = false } }
    local deps = { recipe = function(id) return recipes[id] end, price = function() return nil end, have = function() return 0 end }
    local tree = WS.Tree(900, 7, deps)
    eq(tree.surplus, 3, "the node keeps its surplus")
    assert(WS.NodeText(tree):find("3 left over", 1, true), "the tree says so: " .. WS.NodeText(tree))
    local sum = WS.Sum(tree)
    eq(sum.surplus[1].n, 3, "the plan lists it")
    assert(find(WS.PlanWarnings(sum), "Left over: 3"), "and says it")
    local s2 = WS.Sum(WS.Tree(800, 2, deps))
    eq(s2.madeUnknown[1], 800, "a pack recipe's output isn't confirmed")
    assert(find(WS.PlanWarnings(s2), "isn't confirmed"), "the plan says it counted one each")
end)

---------------------------------------------------------------------------
-- 9172 N072 alternative reagent branches
---------------------------------------------------------------------------
test("9172: a cheaper way you can't use is listed but never picked", function()
    local data = { recipes = {
        [10] = { name = "Iron Thing", makes = 700, profession = "Blacksmithing", reagents = { { 701, 4 } } },
        [11] = { name = "Iron Thing (old way)", makes = 700, profession = "Blacksmithing", reagents = { { 702, 1 } } },
    }, reagentSubstitutes = { [10] = { [701] = { { 703, 2 } } } } }
    local prices = { [701] = 100, [702] = 10, [703] = 50 }
    local knows = function(spell) if spell == 10 then return true end return false end
    local opts = PX.MakeOptions(700, data, {}, knows)
    eq(#opts, 3, "two recipes and one documented substitute")
    local rows, best = PX.Branches(opts, function(id) return prices[id] end)
    eq(best.label, "Iron Thing, with item #703 instead of item #701", "the documented substitute of a known recipe is the cheapest usable")
    eq(best.each, 100, "two at 50")
    local old
    for _, r in ipairs(rows) do if r.label == "Iron Thing (old way)" then old = r end end
    eq(old.valid, false, "the unknown recipe isn't an option")
    eq(old.each, 10, "even though it's cheapest")
    eq(rows[#rows], old, "and it's listed last")
    -- A substitute of an unknown recipe isn't valid either.
    data.reagentSubstitutes = { [11] = { [702] = { { 703, 1 } } } }
    local _, best2 = PX.Branches(PX.MakeOptions(700, data, {}, knows), function(id) return prices[id] end)
    eq(best2.label, "Iron Thing", "the known recipe as it is")
end)

---------------------------------------------------------------------------
-- 9173 N073 skill-up probability range
---------------------------------------------------------------------------
test("9173: skill-ups are a chance: material ranges widen as the chance falls", function()
    eq(PP.Chance({ yellow = 50, grey = 70 }, 40), 1, "below yellow: sure")
    local p, sure = PP.Chance({ yellow = 50, grey = 70 }, 60)
    eq(p, 0.5, "half way to grey"); eq(sure, true, "from checked cut-offs")
    local _, rough = PP.Chance({ from = 1, to = 40 }, 30)
    eq(rough, false, "without cut-offs it says it's rough")
    local lo, mean, hi = PP.CraftsRange(4, 1)
    eq(lo, 4); eq(hi, 4, "sure crafts have no range")
    lo, mean, hi = PP.CraftsRange(4, 0.5)
    eq(lo, 4, "at best one point a craft"); eq(mean, 8, "eight expected"); assert(hi > 8, "the high count is above the mean")
    local recipes = { [1] = { name = "Linen Bandage", profession = "First Aid", from = 1, to = 40, yellow = 20, grey = 40,
        makes = 10, reagents = { { 2589, 1 } } } }
    local list, target, checked = PP:ShoppingRange("First Aid", 30, function() return 0 end, recipes, nil, 35)
    eq(target, 35, "to the goal")
    eq(checked, true, "every chance from cut-offs")
    eq(list[1].low, 5, "five points: five crafts at best")
    assert(list[1].high > list[1].low, "a range, not a promise: " .. list[1].high)
end)

---------------------------------------------------------------------------
-- 9174 N074 trainer affordability
---------------------------------------------------------------------------
test("9174: training and materials against your gold, unknown costs kept apart", function()
    local a = PX.Afford({ money = 5000, training = { { what = "class training", cost = 3000 } },
        materials = { { id = 1, n = 10, each = 100 }, { id = 2, n = 5 } } })
    eq(a.need, 4000, "what's known"); eq(a.short, 0, "covered"); eq(a.enough, nil, "but a price is missing")
    eq(#a.unknownPrices, 1, "one material without a price")
    a = PX.Afford({ money = 1000, training = { { what = "rank" } }, materials = { { id = 1, n = 20, each = 100 } } })
    eq(a.enough, false, "short even before the unknown"); eq(a.short, 1000, "by ten silver")
    eq(a.unknownTraining[1], "rank", "the rank's price isn't known")
    a = PX.Afford({ money = 9000, training = { { what = "x", cost = 1 } }, materials = {} })
    eq(a.enough, true, "everything known and covered")
    assert(find(PX.AffordLines(PX.Afford({ money = 1000, training = { { what = "rank" } }, materials = {} })), "No price seen for: rank"),
        "the unknown training is named")
end)

---------------------------------------------------------------------------
-- 9175 N075 recipe ranks and skill restrictions
---------------------------------------------------------------------------
test("9175: recipes past your cap need the next rank; recipe ranks are put in order", function()
    local tiers = E.ProfMastery.TIERS
    local rows, chains = PX.RankPlan({
        { spell = 1, name = "Thing (Rank 1)", from = 200 },
        { spell = 2, name = "Thing (Rank 2)", from = 240 },
        { spell = 3, name = "Other", from = 150 },
    }, 190, 225, tiers)
    eq(rows[1].name, "Other", "by skill")
    eq(rows[3].blocked, true, "240 is past a 225 cap")
    eq(rows[3].rank, "Artisan", "it needs Artisan")
    eq(rows[2].blocked, false, "200 is within the cap"); eq(rows[2].canNow, false, "but not at 190")
    eq(#chains, 1, "one recipe with ranks")
    eq(chains[1].base, "Thing"); eq(chains[1].steps[2].from, 240, "rank 2 at 240")
    local r, base = PX.RecipeRank({ name = "Elixir - Rank 3" })
    eq(r, 3); eq(base, "Elixir")
    eq((PX.RecipeRank({ name = "Plain" })), nil, "no rank without data")
end)

---------------------------------------------------------------------------
-- 9176 N076 byproducts
---------------------------------------------------------------------------
test("9176: byproducts are credited apart, and what the plan uses isn't counted twice", function()
    local b = PX.Byproducts({ { 600, 2 }, { 601, 1 } }, 3, { [600] = 4 }, function(id) return id == 600 and 50 or nil end)
    eq(b.items[1].n, 6, "six made over three crafts")
    eq(b.items[1].used, 4, "four go into the plan")
    eq(b.items[1].credit, 100, "only the two left over are worth money")
    eq(b.unknown, 1, "the other has no price")
    eq(b.credit, 100, "the credit")
    local lines = PX.ByproductLines(b, function(id) return "item" .. id end)
    assert(find(lines, "4 used in this plan (not counted again)"), "said so")
    assert(find(lines, "doesn't count them"), "kept apart from the make cost")
end)

---------------------------------------------------------------------------
-- 9177 N077 dependency schedule
---------------------------------------------------------------------------
test("9177: crafts come after what they need; cycles across trees and missing sources are flagged", function()
    local recipes = {
        [970] = { made = 1, r = { [971] = 2 }, prof = "Blacksmithing" },
        [971] = { made = 2, r = { [972] = 3 }, prof = "Blacksmithing" },
        [980] = { made = 1, r = { [971] = 1, [990] = 1 }, prof = "Blacksmithing" },
        -- Two crafts that need each other, asked for as two things.
        [950] = { made = 1, r = { [951] = 1 }, prof = "Alchemy" },
        [951] = { made = 1, r = { [950] = 1 }, prof = "Alchemy" },
    }
    local deps = { recipe = function(id) return recipes[id] end, price = function() return nil end, have = function() return 0 end }
    local s = PX.Schedule(WS.Forest({ { id = 970, count = 1 }, { id = 980, count = 1 } }, deps), function(id) return id == 990 end)
    eq(s.order[1].id, 971, "the part first")
    local at = {}
    for i, c in ipairs(s.order) do at[c.id] = i end
    assert(at[970] > at[971] and at[980] > at[971], "both after it")
    eq(s.impossible[1], 990, "no way to get it")
    local s2 = PX.Schedule(WS.Forest({ { id = 950, count = 1 } }, deps))
    eq(s2.cycles[1], 950, "a recipe that comes round to itself is flagged")
    assert(find(PX.ScheduleLines(s2), "need each other"), "and said")
end)

---------------------------------------------------------------------------
-- 9178 N078 reservation conflicts
---------------------------------------------------------------------------
test("9178: competing projects are shown until you choose, and the choice holds", function()
    local recipes = { [100] = { made = 1, r = { [200] = 4 }, prof = "Tailoring" }, [101] = { made = 1, r = { [200] = 3 }, prof = "Tailoring" } }
    local deps = { recipe = function(id) return recipes[id] end, price = function() return nil end }
    local bags = { [200] = 5 }
    local have = function(id) return bags[id] or 0 end
    local store = { list = {} }
    CPJ.AddItem(CPJ.New(store, "Bags", 0), 100, 1)
    CPJ.AddItem(CPJ.New(store, "Shirts", 0), 101, 1)
    local c = CPJ.Conflicts(store, have, deps)
    eq(#c, 1, "both want the five you hold")
    eq(c[1].total, 7, "seven wanted"); eq(c[1].chosen, nil, "not chosen yet")
    assert(CPJ.ConflictLines(c)[1]:find("Choose who gets it", 1, true), "asks you to choose")
    -- Before a choice, list order decides; after, the chosen project plans first.
    local plans = CPJ.PlanAll(store, have, deps)
    eq(plans[store.list[1]].sum.stock[200], 4, "Bags takes four in list order")
    eq(CPJ.Allocate(store, 200, 2), "Shirts", "given to Shirts")
    plans = CPJ.PlanAll(store, have, deps)
    eq(plans[store.list[2]].sum.stock[200], 3, "Shirts takes its three")
    eq(plans[store.list[1]].sum.stock[200], nil, "Bags plans to get its own")
    eq(CPJ.Conflicts(store, have, deps)[1].chosen, "Shirts", "the choice is listed")
    table.remove(store.list, 2)
    plans = CPJ.PlanAll(store, have, deps)
    eq(plans[store.list[1]].sum.stock[200], 4, "a choice for a removed project no longer holds")
end)

---------------------------------------------------------------------------
-- 9179 N079 recipe source verification
---------------------------------------------------------------------------
test("9179: confirmed places apart from unverified suggestions", function()
    local data = {
        recipes = { [20] = { name = "Trained Thing", profession = "Tailoring", from = 50 } },
        recipeItems = { [30] = { spell = 21, profession = "Tailoring", skill = 100 }, [31] = { spell = 22, profession = "Tailoring", skill = 120 } },
        itemNames = { [30] = "Pattern: Sold Thing", [31] = "Pattern: Lost Thing" },
        recipeVendors = { [500] = { 30 }, [501] = { 30 } },
        npcs = { [500] = { name = "Vendor A", zone = "Zone", x = 1, y = 2, side = "Both" } },
    }
    local q = RS.Verify(data, { { spell = 20, name = "Trained Thing" }, { spell = 21, item = 30, name = "Sold Thing" },
        { spell = 22, item = 31, name = "Lost Thing" } }, "Alliance", function(npc, rid) return npc == 500 and rid == 30 end)
    eq(#q.confirmed, 1, "one documented vendor")
    eq(q.confirmed[1].name, "Sold Thing"); eq(q.confirmed[1].seen, true, "and you saw it there")
    eq(#q.unverified, 3, "a guessed trainer, an unknown vendor and an item with no source")
    eq(#q.none, 2, "two recipes with no confirmed place")
end)

---------------------------------------------------------------------------
-- 9180 N080 profession reset impact
---------------------------------------------------------------------------
test("9180: unlearning is explained, never done", function()
    local lines = PX.ResetImpact({ prof = "Tailoring", skill = 180, known = 40, fromItems = 6, spec = nil,
        projects = { "Bags" }, cooldowns = 1 })
    assert(find(lines, "never unlearns"), "nothing is done for you")
    assert(find(lines, "180 points"), "the skill")
    assert(find(lines, "40 recipes"), "the recipes")
    assert(find(lines, "6 of them come from recipe items"), "the ones to buy again")
    assert(find(lines, "Bags"), "the projects")
    eq(find(lines, "specialization"), nil, "no specialization line without one")
    lines = PX.ResetImpact({ prof = "Herbalism", skill = 100, gathering = true, spec = "None" })
    assert(find(lines, "gathering profession"), "gathering said")
    assert(find(lines, "Open its window"), "unknown recipes said")
end)

---------------------------------------------------------------------------
-- 9189 N089 (work order 21, here for its workshop page): the matrix
---------------------------------------------------------------------------
test("9189: sources compared with eligibility and evidence", function()
    local rows = PX.Matrix({ faction = "Alliance",
        gather = { nodes = { "Copper Vein" }, can = false, why = "needs Mining", notes = 0 },
        vendor = { price = 20, where = "Vendor (Zone)", side = "Horde" },
        auction = { price = 15, age = 2 },
        make = { mob = { prof = "Mining", make = 10 }, known = false },
        drop = { text = "Kobold" } })
    eq(#rows, 5, "five ways")
    eq(rows[1].kind, "gather"); eq(rows[1].eligible, false); eq(rows[1].evidence, "documented")
    eq(rows[2].eligible, false, "the other side's merchant"); eq(rows[2].evidence, "seen")
    eq(rows[3].evidence, "seen")
    eq(rows[4].eligible, false, "a recipe not confirmed"); eq(rows[4].evidence, "unconfirmed")
    eq(rows[5].eligible, nil, "can't tell for drops")
    local lines = PX.MatrixLines(rows)
    assert(lines[1]:find("you can't yet (needs Mining)", 1, true), lines[1])
    assert(lines[5]:find("can't tell", 1, true), lines[5])
end)

H.done()
