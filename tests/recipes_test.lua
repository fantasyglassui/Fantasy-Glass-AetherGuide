-- /ag recipes on clients without the old trade skill functions (WoW: Forever
-- has C_TradeSkillUI): recipes come from recipe IDs instead.
-- Run from the repo root: lua5.1 tests/recipes_test.lua
local H = dofile("tests/harness.lua")({ "AdaptiveCatalog.lua", "AdaptiveProgress.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local A = Engine.Adaptive
print("Recipe reader tests")

GetNumTradeSkills = nil

test("no profession window open: says to open one, not that the client is unsupported", function()
    C_TradeSkillUI = { GetAllRecipeIDs = function() return {} end, GetRecipeInfo = function() end }
    local rows, why = A:CaptureRecipes()
    eq(#rows, 0, "no recipes")
    eq(why, "Open a profession window first", "message")
end)

test("schematic API: learned recipes with their reagents", function()
    C_TradeSkillUI = {
        GetAllRecipeIDs = function() return { 2, 3, 4 } end,
        GetRecipeInfo = function(id)
            if id == 2 then return { name = "Linen Bandage", learned = true, relativeDifficulty = 0 } end
            if id == 3 then return { name = "Not Learned", learned = false } end
            if id == 4 then return { name = "Heavy Linen Bandage", learned = true, relativeDifficulty = 2 } end
        end,
        GetRecipeSchematic = function(id)
            if id == 2 then return { reagentSlotSchematics = { { quantityRequired = 1, reagentType = 1, reagents = { { itemID = 2589 } } } } } end
            return { reagentSlotSchematics = { { quantityRequired = 2, reagentType = 1, reagents = { { itemID = 2589 } } } } }
        end,
    }
    local rows, why = A:CaptureRecipes()
    eq(why, nil, "no message")
    eq(#rows, 2, "two learned recipes")
    eq(rows[1].name, "Linen Bandage", "name")
    eq(rows[1].difficulty, "optimal", "difficulty")
    eq(rows[2].items[1].id, 2589, "reagent")
    eq(rows[2].items[1].count, 2, "count")
end)

test("older C_TradeSkillUI: per-reagent calls", function()
    C_TradeSkillUI = {
        GetAllRecipeIDs = function() return { 7 } end,
        GetRecipeInfo = function() return { name = "Rough Copper Bomb", learned = true, difficulty = "medium" } end,
        GetRecipeNumReagents = function() return 1 end,
        GetRecipeReagentInfo = function() return "Copper Bar", nil, 3, 0 end,
        GetRecipeReagentItemLink = function() return "|cffffffff|Hitem:2840::::::::|h[Copper Bar]|h|r" end,
    }
    local rows = A:CaptureRecipes()
    eq(#rows, 1, "one recipe")
    eq(rows[1].items[1].id, 2840, "item")
    eq(rows[1].items[1].count, 3, "count")
end)

C_TradeSkillUI = nil
H.done()
