-- 5.0 phase 6 (ProfessionPlan.lua): what to make next, cheaper swaps, the
-- shopping list, gathering routes for a material, specializations, pairs.
-- Run from the repo root: lua5.1 tests/profession_plan_test.lua

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ProfessionData.lua" })
local test, eq, Engine, at, newGuide = H.test, H.eq, H.Engine, H.at, H.newGuide
assert(loadfile("ProfessionPlan.lua"))("AetherGuide", {})
local PP = Engine.ProfessionPlan
print("AetherGuide profession plan")

local recipes = {
    [1] = { name = "Linen Bandage", profession = "First Aid", from = 1, to = 40, makes = 10, reagents = { { 2589, 1 } } },
    [2] = { name = "Heavy Linen Bandage", profession = "First Aid", from = 20, to = 60, makes = 11, reagents = { { 2589, 2 } } },
    [3] = { name = "Wool Bandage", profession = "First Aid", from = 50, to = 90, makes = 12, reagents = { { 2592, 1 } } },
    [4] = { name = "Copper Bracers", profession = "Blacksmithing", from = 1, to = 40, reagents = { { 2840, 2 } } },
    [5] = { name = "Herb Thing", profession = "Alchemy", from = 1, to = 40, reagents = { { 2447, 1 }, { 2840, 1 } } },
}
Engine:RegisterProfessionData({ recipes = recipes, itemNames = { [2589] = "Linen Cloth", [2592] = "Wool Cloth",
    [2840] = "Copper Bar", [2447] = "Peacebloom" }, nodes = { "Peacebloom", "Copper Vein" } })

test("points: a full point early in the range, half later, none once grey", function()
    eq(PP.Points(recipes[1], 5), 1, "orange"); eq(PP.Points(recipes[1], 30), 0.5, "later")
    eq(PP.Points(recipes[1], 40), 0, "grey"); eq(PP.Points(recipes[3], 10), 0, "not yet")
end)

test("what to make next: what your bags allow first, then the most points, then the cheapest", function()
    local bag = { [2589] = 0, [2592] = 0 }
    local function have(id) return bag[id] or 0 end
    local opts = PP:Options("First Aid", 25, have, function() return nil end, recipes)
    eq(#opts, 2, "two give points at 25")
    eq(opts[1].r.name, "Heavy Linen Bandage", "a full point beats half")
    bag[2589] = 1
    opts = PP:Options("First Aid", 25, have, function() return nil end, recipes)
    eq(opts[1].r.name, "Linen Bandage", "one linen: only the plain bandage can be made")
    eq(opts[1].can, 1, "how many")
end)

test("a cheaper swap: same points for clearly less", function()
    local price = function(id) return ({ [2589] = 100, [2592] = 10 })[id] end
    local mine = { name = "A", profession = "X", from = 1, to = 100, reagents = { { 2589, 1 } } }
    local other = { name = "B", profession = "X", from = 1, to = 100, reagents = { { 2592, 1 } } }
    local opts = PP:Options("X", 10, function() return 0 end, price, { mine, other })
    local swap, was = PP:Swap("X", 10, "A", opts)
    eq(swap and swap.r.name, "B", "B is a tenth of the cost")
    eq(was.perPoint, 100, "A's cost a point")
    eq(PP:Swap("X", 10, "B", opts), nil, "nothing cheaper than B")
    eq(PP.StepRecipe({ note = "Make Heavy Linen Bandage until First Aid reaches 50. Each craft uses 2 Linen Cloth." }),
        "Heavy Linen Bandage", "the step's recipe from its note")
    eq(PP.StepRecipe({ note = "Make Linen Bandage from 30 until First Aid reaches 40." }), "Linen Bandage", "with a start")
end)

test("the shopping list to the next milestone, less what you hold", function()
    local list, target = PP:ShoppingList("First Aid", 10, function(id) return id == 2589 and 5 or 0 end, recipes)
    eq(target, 75, "next milestone")
    assert(#list >= 1, "something to buy")
    local linen
    for _, it in ipairs(list) do if it.id == 2589 then linen = it end end
    assert(linen and linen.have == 5 and linen.need > 5, "linen: needed and held")
    eq(PP.NextMilestone(300), nil, "at the top")
end)

test("gathering routes for a material, by node name", function()
    local g = newGuide({ at("GATHER_LOOP", { note = "Mine the Copper Vein by the road." }) })
    g.id = "professions_route_ore_10_17"
    Engine:FireEvent("GUIDES_CHANGED")
    local routes = PP:RoutesFor("Copper Ore")
    local found = false
    for _, r in ipairs(routes) do if r == g then found = true end end
    assert(found, "Copper Ore -> the copper route")
end)

test("specializations from the pack's guides", function()
    local g = newGuide({ at("ACCEPT", { questId = 5283, minLevel = 40, choice = "armorsmith" }),
        at("ACCEPT", { questId = 5284, minLevel = 40, choice = "weaponsmith" }) })
    g.category, g.title = "Specializations", "Blacksmithing specializations"
    g.choices = { { group = "spec", options = { { id = "armorsmith", text = "Armorsmith" }, { id = "weaponsmith", text = "Weaponsmith" } } } }
    local specs = PP:Specs("Blacksmithing")
    eq(#specs, 2, "two"); eq(specs[1].text, "Armorsmith", "first"); eq(specs[1].quest, 5283, "its quest"); eq(specs[1].level, 40, "level")
end)

test("professions that work together: herbs and ore from the node list", function()
    local p = PP:Pairs("Alchemy")
    eq(p.Herbalism, 1, "Peacebloom"); eq(p.Mining, 1, "Copper Bar")
    eq(PP:Pairs("Blacksmithing").Mining, 1, "bars")
end)

test("known recipes first; swaps only to known ones; the training cap", function()
    local price = function(id) return ({ [2589] = 100, [2592] = 10 })[id] end
    local mine = { name = "A", profession = "X", from = 1, to = 100, reagents = { { 2589, 1 } } }
    local other = { name = "B", profession = "X", from = 1, to = 100, reagents = { { 2592, 1 } } }
    local knowsA = function(id) return id == 1 end
    local opts = PP:Options("X", 10, function() return 0 end, price, { mine, other }, knowsA)
    eq(opts[1].r.name, "A", "the known recipe comes first")
    eq(opts[2].learned, false, "B isn't known")
    eq(PP:Swap("X", 10, "A", opts), nil, "no swap to a recipe you don't know")
    -- capped: First Aid 10 with a cap of 20 stops at 20
    local list, target, complete = PP:ShoppingList("First Aid", 10, function() return 0 end, recipes, 20)
    eq(target, 20, "the cap is the target"); eq(complete, true, "reaches it")
    local _, t2, c2 = PP:ShoppingList("First Aid", 20, function() return 0 end, recipes, 20)
    eq(t2, 20, "at the cap"); eq(c2, false, "nothing more without training")
    eq(PP.Points({ from = "1", to = 40 }, 5), 0, "bad data gives no points")
end)

H.done()
