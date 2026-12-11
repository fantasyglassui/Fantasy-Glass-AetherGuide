-- Shared fixture for the 8.1 profession tests (profession_mastery_test.lua,
-- material_planner_test.lua, recipe_hunt_test.lua, craft_orders_test.lua):
-- the engine with the profession files, and a small made-up pack. The
-- numbers here are test data, not game facts.
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua",
    "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua", "ProfessionMarket.lua", "ProfessionAlts.lua", "CraftQueue.lua",
    "RecipeSources.lua", "ProfessionPlan.lua", "Workshop.lua", "CraftProjects.lua", "RecipeCollection.lua", "RecipeAtlas.lua",
    "Ascension.lua", "DataLayer.lua", "ProfessionMastery.lua", "MaterialPlanner.lua", "RecipeHunt.lua", "CraftOrders.lua" })
local E = H.Engine

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

H.data = {
    pack = "test",
    recipes = {
        [100] = { from = 1, to = 40, makes = 2996, name = "Bolt A", profession = "Tailoring", reagents = { { 2589, 2 } } },
        [101] = { from = 80, to = 120, makes = 5000, name = "Cloak B", profession = "Tailoring", reagents = { { 2996, 3 }, { 2321, 1 } } },
        [102] = { from = 160, to = 200, makes = 5001, name = "Robe C", profession = "Tailoring", reagents = { { 5002, 2 } } },
        [200] = { from = 50, to = 90, makes = 5002, name = "Buckle D", profession = "Blacksmithing", reagents = { { 2840, 2 } } },
        -- Two recipes that make each other.
        [300] = { from = 1, to = 50, makes = 7000, name = "Loop E", profession = "Alchemy", reagents = { { 7001, 1 } } },
        [301] = { from = 1, to = 50, makes = 7001, name = "Loop F", profession = "Alchemy", reagents = { { 7000, 1 } } },
    },
    recipeItems = {
        [6000] = { profession = "Tailoring", skill = 110, spell = 103, makes = 5003 },
        [6001] = { profession = "Tailoring", skill = 150, spell = 104 },
    },
    worldDrops = {
        [6002] = { profession = "Tailoring", skill = 120, spell = 105, minLevel = 20, maxLevel = 30, monsters = 50 },
    },
    sources = {
        [6001] = { drops = { "Ogre" }, dropZone = "Duskwood", dropCount = 1 },
        [2840] = { objects = { "Copper Vein" } },
    },
    npcs = {
        [10] = { name = "Vendor V", side = "Alliance", zone = "Elwynn Forest", map = 1429, x = 40, y = 50 },
        [11] = { name = "Horde H", side = "Horde", zone = "Durotar", map = 1411, x = 1, y = 1 },
        [12] = { name = "Vendor W", side = "Both", zone = "Duskwood", map = 1431, x = 10, y = 10 },
    },
    recipeVendors = { [10] = { 6000 }, [11] = { 6000 }, [12] = { 6001, 6000 } },
    itemNames = { [2589] = "Linen Cloth", [2996] = "Bolt of Linen Cloth", [2321] = "Fine Thread", [2840] = "Copper Ore",
        [5002] = "Buckle", [6000] = "Pattern: Thing G", [6001] = "Pattern: Thing H", [6002] = "Pattern: Thing I",
        [5000] = "Cloak B", [5001] = "Robe C", [7000] = "Loop E", [7001] = "Loop F" },
    nodes = { "Copper Vein", "Peacebloom" },
}
E:RegisterProfessionData(H.data)

-- Your professions (Branches reads them from the game).
H.skills = { tailoring = 110 }
H.caps = { tailoring = 150 }
E.Branches = {
    ReadProfessions = function() return H.skills end,
    GetProfessionSkill = function(_, name) return H.skills[tostring(name):lower()] end,
    GetProfessionCap = function(_, name) return H.caps[tostring(name):lower()] end,
}
-- This character's key for the account-wide notes.
E.Packs = E.Packs or {}
E.Packs.CharacterKey = function() return "Me-Realm", "Me", "Realm" end
GetRealmName = function() return "Realm" end
UnitName = UnitName or function() return "Me" end

-- Chat output while fn runs: the lines.
function H.capture(fn, ...)
    local lines, real = {}, print
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
        lines[#lines + 1] = table.concat(parts, " ")
    end
    local ok, err = pcall(fn, ...)
    print = real
    if not ok then error(err, 2) end
    return lines
end
function H.has(lines, fragment)
    for _, line in ipairs(lines) do if tostring(line):find(fragment, 1, true) then return true end end
    return false
end
function H.texts(rows)
    local out = {}
    for _, r in ipairs(rows) do out[#out + 1] = r.text end
    return out
end

return H
