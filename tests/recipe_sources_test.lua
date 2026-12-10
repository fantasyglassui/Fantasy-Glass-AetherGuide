-- 5.0 #53 (RecipeSources.lua): where every recipe comes from.
-- Run from the repo root: lua5.1 tests/recipe_sources_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ProfessionData.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("RecipeSources.lua"))("AetherGuide", {})
local RS = Engine.RecipeSources
print("AetherGuide recipe sources")

local data = {
    recipes = { [3171] = { name = "Elixir of Wisdom", profession = "Alchemy", from = 90 },
                [7183] = { name = "Elixir of Minor Defense", profession = "Alchemy", from = 1 } },
    npcs = { [1] = { name = "Xandar", zone = "Loch Modan", x = 82.47, y = 63.35, side = "Alliance" },
             [2] = { name = "Hagrus", zone = "Orgrimmar", x = 46, y = 45, side = "Horde" },
             [3] = { name = "Teacher", zone = "Stormwind", side = "Alliance" } },
    recipeVendors = { [1] = { 5640 }, [2] = { 5640 } },
    recipeItems = { [5640] = { profession = "Alchemy", skill = 60, spell = 6617 },
                    [2409] = { profession = "Leatherworking", skill = 75, spell = 2169 },
                    [9999] = { profession = "Tailoring", skill = 10, spell = 1 } },
    itemNames = { [5640] = "Recipe: Rage Potion", [2409] = "Pattern: Dark Leather Tunic", [9999] = "Pattern: Mystery" },
    worldDrops = { [2409] = { monsters = 562, minLevel = 12, maxLevel = 37 } },
    sources = {},
    recipeTrainers = { [7183] = { skill = 1, cost = 50, npcs = { 3 } } },
    recipeQuests = { [6617] = { { id = 5, name = "Rage Test", zone = "Barrens", side = "Horde" } } },
}

test("recipes are found by name, with or without the prefix", function()
    eq(RS.Bare("Recipe: Rage Potion"), "Rage Potion", "prefix off")
    local f = RS.Find(data, "rage potion")
    eq(#f, 1, "one"); eq(f[1].spell, 6617, "spell"); eq(f[1].item, 5640, "item")
    eq(RS.Find(data, "wisdom")[1].spell, 3171, "a trainer recipe")
    eq(#RS.Find(data, "elixir"), 2, "two elixirs"); eq(#RS.Find(data, "  "), 0, "nothing typed")
end)

test("every source, yours first, unconfirmed ones marked", function()
    local list = RS.Sources(data, 6617, nil, "Alliance")
    eq(list[1].kind, "vendor", "vendor"); eq(list[1].text, "sold by Xandar in Loch Modan at 82.5, 63.4", "your faction first")
    eq(list[2].other, true, "the other faction's vendor"); assert(list[2].text:find("Horde only", 1, true), list[2].text)
    eq(list[3].kind, "quest", "quest")
    local t = RS.Sources(data, 7183, nil, "Alliance")
    eq(t[1].sure, true, "trainer from the data"); assert(t[1].text:find("Teacher (Stormwind)", 1, true), t[1].text)
    local guess = RS.Sources(data, 3171)
    eq(guess[1].sure, false, "trainer guessed"); eq(RS.Text(guess[1]), "Alchemy trainer, skill 90 (not confirmed)", "marked")
    eq(RS.Sources(data, 2169)[1].text, "drops from 562 kinds of monster, level 12-37", "world drop")
    eq(RS.Sources(data, 1)[1].sure, false, "an item with no source")
end)

test("the line under a LEARN_RECIPE step", function()
    local line = RS.StepLine(data, { action = "LEARN_RECIPE", recipeId = 6617, itemId = 5640 }, "Alliance")
    eq(line, "Recipe from: sold by Xandar in Loch Modan at 82.5, 63.4 (2 more: /ag recipe)", "line")
    eq(RS.StepLine(data, { action = "CRAFT", recipeId = 6617 }), nil, "other steps")
end)

H.done()
