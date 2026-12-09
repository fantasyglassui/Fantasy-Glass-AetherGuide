-- 4.0 profession helpers: pack data, materials, alts, prices, cooldowns,
-- gathering heat map and recipe vendors.
-- Run from the repo root: lua5.1 tests/professions_40_test.lua
UnitName = function() return "Tester" end
GetRealmName = function() return "Forever" end
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Panels.lua", "Packs.lua", "Branches.lua",
    "Alts.lua", "MyPins.lua", "AdaptiveProgress.lua", "ProfessionData.lua", "ProfessionAlts.lua", "ProfessionMarket.lua",
    "ProfessionCooldowns.lua", "GatheringHeat.lua", "RecipeVendors.lua" })
local test, eq, Engine, items = H.test, H.eq, H.Engine, H.items
local PD, PA, PM, CD, GH, RV = Engine.ProfData, Engine.ProfAlts, Engine.ProfMarket, Engine.ProfCooldowns,
    Engine.GatheringHeat, Engine.RecipeVendors
print("AetherGuide 4.0 profession helpers")

AetherGuideDB = AetherGuideDB or {}

Engine:RegisterProfessionData({
    pack = "professions",
    recipes = { [7183] = { name = "Elixir of Minor Defense", profession = "Alchemy", reagents = { { 765, 1 }, { 2447, 1 }, { 3371, 1 } } } },
    sources = { [765] = { objects = { "Silverleaf" } }, [3371] = { vendors = { 99 } },
                [12360] = { drops = { "Golem" }, dropCount = 5, dropZone = "Searing Gorge" } },
    npcs = { [99] = { name = "Trader", map = 1453, x = 50, y = 60, zone = "Stormwind", side = "Alliance" },
             [98] = { name = "Goblin", map = 1453, x = 20, y = 30, zone = "Stormwind", side = "Horde" } },
    recipeVendors = { [99] = { 500 }, [98] = { 501 } },
    recipeItems = { [500] = { profession = "Alchemy", spell = 7183, skill = 1 }, [501] = { profession = "Alchemy" },
                    [12838] = { profession = "Blacksmithing", spell = 16994, makes = 12784 } },
    itemNames = { [765] = "Silverleaf", [2447] = "Peacebloom", [3371] = "Empty Vial", [12360] = "Arcanite Bar" },
    nodes = { "Copper Vein", "Peacebloom" },
    cooldownItems = { 15846 },
})

test("pack data is registered and merged", function()
    eq(PD.packs.professions, true, "pack")
    eq(PD.data.recipes[7183].name, "Elixir of Minor Defense", "recipe")
    eq(#PD.data.nodes, 2, "nodes")
end)

test("where a material comes from, for your faction", function()
    eq(PD.SourceText(PD.data.sources[3371], PD.data.npcs, "Alliance"), "sold by Trader (Stormwind)", "vendor")
    eq(PD.SourceText(PD.data.sources[3371], PD.data.npcs, "Horde"), nil, "not for the other faction")
    eq(PD.SourceText(PD.data.sources[12360], PD.data.npcs), "drops from Golem and 4 more (Searing Gorge)", "drops")
    eq(PD.SourceText(nil), nil, "nothing")
end)

test("recipe tooltips: only known material names count", function()
    local got = PD.ParseRequires({ "Requires Blacksmithing (300)", "Requires Arcanite Bar (12), Silverleaf" },
        { ["Arcanite Bar"] = 12360, Silverleaf = 765 })
    eq(#got, 2, "two materials"); eq(got[1].id, 12360, "bar"); eq(got[1].count, 12, "twelve"); eq(got[2].count, 1, "one")
end)

test("reagents: the game's beat the pack's", function()
    local r, from = PD:Reagents(7183)
    eq(from, "pack", "pack first"); eq(r[1].id, 765, "first")
    PD:SaveReagents(16994, 12784, { { id = 12360, count = 12 } })
    r, from = PD:Reagents(nil, 12784)
    eq(from, "game", "by crafted item"); eq(r[1].count, 12, "count")
end)

AetherGuideDB.profChars = {
    ["Tester-Forever"] = { name = "Tester", realm = "Forever", faction = "Alliance", bags = { [765] = 2 } },
    ["Alt-Forever"] = { name = "Alt", realm = "Forever", faction = "Alliance", bags = { [12360] = 5, [765] = 10 }, bank = { [12360] = 3 } },
    ["Far-Other"] = { name = "Far", realm = "Other", faction = "Alliance", bags = { [12360] = 50 } },
}

test("who holds a material: same realm and faction only", function()
    local h = PA.Holders(AetherGuideDB.profChars, "Tester-Forever", 12360)
    eq(#h, 1, "one other"); eq(h[1].name, "Alt", "alt"); eq(h[1].n, 8, "bags and bank")
end)

test("the materials line under a craft step", function()
    items[12360] = 1
    local text = PD:MaterialLines({ action = "CRAFT", itemId = 12784, count = 1 })
    assert(text:find("Arcanite Bar x12 (you have 1)", 1, true), text)
    assert(text:find("Searing Gorge", 1, true) and text:find("Alt 8", 1, true), text)
    eq(PD:MaterialLines({ action = "BUY", itemId = 1 }), nil, "only craft steps")
end)

test("what a profession guide still needs: one craft per skill point at least", function()
    local g = { title = "Alchemy", steps = { { action = "SKILL_TARGET", skillName = "Alchemy", skillTarget = 60, recipeId = 7183 },
                                             { action = "SKILL_TARGET", skillName = "Alchemy", skillTarget = 70, recipeId = 7183 } } }
    local needs = PA.GuideNeeds(g, 1, 50, function(id) return (PD:Reagents(id)) end)
    eq(#needs, 3, "three materials"); eq(needs[1].id, 765, "in order"); eq(needs[1].need, 20, "20 crafts")
    local line = PA:AltLine(g.steps[1])
    assert(line and line:find("Silverleaf 10 (Alt)", 1, true), tostring(line))
end)

test("auction scans keep the lowest buyout per item", function()
    local scan = {}
    PM.AddAuction(scan, 765, 20, 2000); PM.AddAuction(scan, 765, 5, 400); PM.AddAuction(scan, 765, 1, 0)
    eq(scan[765], 80, "per item, lowest")
    local prices = {}
    eq(PM.RecordScan(prices, scan, 1000), 1, "one item"); eq(prices[765].a, 80, "saved")
end)

test("prices: only what was seen, and not too old", function()
    local now = PD.Now()
    local key = "Forever-Alliance"
    AetherGuideDB.profPrices = { [key] = { [765] = { a = 80, at = now }, [2447] = { a = 50, at = now - PM.STALE - 10 },
                                           [3371] = { v = 4 } } }
    eq(PM:Price(765), 80, "auction"); eq(PM:Price(2447), nil, "stale"); eq(PM:Price(3371), 4, "merchant")
    eq(PM:CraftCost({ { id = 765, count = 2 }, { id = 3371, count = 1 } }), 164, "cost")
    eq(PM:CraftCost({ { id = 2447, count = 1 } }), nil, "unknown price")
end)

test("limited stock: sold out, then back", function()
    local r = PM.Sighting(nil, 1, 100)
    r = PM.Sighting(r, 0, 200)
    eq(r.emptyAt, 200, "sold out")
    r = PM.Sighting(r, 1, 200 + 7200)
    eq(r.backAfter, 7200, "back within two hours")
    local t = PM.StockText(r, 200 + 7200)
    assert(t:find("1 left", 1, true) and t:find("back within 2 h", 1, true), t)
end)

test("cheapest skill-up: orange first, then by cost", function()
    local list = PM.Cheapest({ { name = "A", difficulty = "medium", items = { 1 } }, { name = "B", difficulty = "optimal", items = { 2 } },
                              { name = "C", difficulty = "optimal", items = { 3 } }, { name = "D", difficulty = "trivial", items = { 4 } } },
        function(i) return ({ 10, 50, 20, 1 })[i[1]] end)
    eq(#list, 3, "grey left out"); eq(list[1].r.name, "C", "cheaper orange"); eq(list[3].r.name, "A", "yellow last")
end)

test("the cost line under a skill-up step", function()
    AetherGuideDB.profPrices["Forever-Alliance"][2447] = { a = 30, at = PD.Now() }
    local line = PM:CostLine({ action = "SKILL_TARGET", skillName = "Alchemy", skillTarget = 60, recipeId = 7183 })
    assert(line and line:find("1s 14c", 1, true), tostring(line))
end)

test("cooldowns: saved as a time, listed soonest first", function()
    local list = {}
    CD.Note(list, "Transmute: Arcanite", 3600, 1000)
    eq(list["Transmute: Arcanite"].readyAt, 4600, "ready at")
    local rows = CD.Rows({ a = { name = "Ann", list = list }, b = { name = "Bob", list = { Mooncloth = { readyAt = 500 } } } })
    eq(rows[1].who, "Bob", "soonest first")
    eq(CD.Text(rows[1], 1000), "Bob: Mooncloth is ready", "ready")
    assert(CD.Text(rows[2], 1000):find("in 1 h", 1, true), CD.Text(rows[2], 1000))
end)

test("cooldowns from the profession window", function()
    C_TradeSkillUI = { GetRecipeCooldown = function(id) return id == 17187 and 7200 or 0 end }
    eq(CD:ReadWindow({ { name = "Transmute: Arcanite", recipeID = 17187 }, { name = "Iron Bar", recipeID = 1 } }), 1, "one")
    C_TradeSkillUI = nil
    local lines = CD:Lines()
    local found = false
    for _, l in ipairs(lines) do if l:find("Tester: Transmute: Arcanite", 1, true) then found = true end end
    assert(found, table.concat(lines, " | "))
end)

test("gathering: noted in squares, busiest first", function()
    local store = {}
    GH.Add(store, 1, 0.501, 0.502, "Copper Vein"); GH.Add(store, 1, 0.509, 0.505, "Copper Vein"); GH.Add(store, 1, 0.1, 0.1, "Tin Vein")
    eq(GH.Add(store, 1, 2, 0.1, "x"), false, "off the map")
    local top = GH.Top(store, 1)
    eq(#top, 2, "two squares"); eq(top[1].n, 2, "busiest"); eq(top[1].top, "Copper Vein", "node"); eq(top[1].x, 51, "middle")
end)

test("a gather cast on a known node is noted where you stand", function()
    AetherGuideDB.gatherHeat = {}
    GH:Sent("Copper Vein", "guid1", 1)
    eq(GH:Done("guid1"), true, "noted")
    GH:Sent("Some Mob", "guid2", 1)
    eq(GH:Done("guid2"), false, "not a node")
    eq(GH.Top(AetherGuideDB.gatherHeat, 1429)[1].n, 1, "on the player's map")
end)

test("recipe vendors on a map: your faction and professions", function()
    local list = RV.OnMap(PD.data, 1453, "Alliance", { Alchemy = 1 })
    eq(#list, 1, "one"); eq(list[1].npc.name, "Trader", "ours")
    eq(#RV.OnMap(PD.data, 1453, "Alliance", { Tailoring = 1 }), 0, "not our profession")
end)

test("Lockpicking reads as a skill", function()
    GetNumSkillLines = function() return 1 end
    GetSkillLineInfo = function() return "Lockpicking", nil, nil, 85, nil, nil, 100 end
    Engine.Branches:ReadProfessions()
    eq(Engine.Branches:GetProfessionSkill("Lockpicking"), 85, "skill")
    GetNumSkillLines, GetSkillLineInfo = nil, nil
end)

test("commands", function()
    for _, w in ipairs({ "mats", "craftprices", "cooldowns", "nodes", "recipevendors" }) do
        assert(Engine.slashCommands[w], w)
        local ok, err = pcall(Engine.slashCommands[w].fn, "")
        assert(ok, w .. ": " .. tostring(err))
    end
    assert(pcall(Engine.slashCommands.mats.fn, "all"))
end)

H.done()
