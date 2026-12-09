-- Crafting profit list: recipes from the profession window, prices from scans.
-- Run from the repo root: lua5.1 tests/craft_profit_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua", "VendorStock.lua", "CraftProfit.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local CP, AP = Engine.CraftProfit, Engine.AuctionPrices
print("AetherGuide crafting profit")

GetRealmName = function() return "Test" end
local recipes = {
    { name = "Tailoring", kind = "header" },
    { name = "Bolt of Silk Cloth", kind = "optimal", product = 4305, made = { 1, 1 }, r = { { 4306, 4 } } },
    { name = "Silk Bandage", kind = "easy", product = 6450, made = { 1, 1 }, r = { { 4306, 1 }, { 9999, 1, nolink = true } } },
}
GetTradeSkillLine = function() return "Tailoring", 150, 300 end
GetNumTradeSkills = function() return #recipes end
GetTradeSkillInfo = function(i) return recipes[i].name, recipes[i].kind end
GetTradeSkillItemLink = function(i) return recipes[i].product and ("|Hitem:" .. recipes[i].product .. "::|h") end
GetTradeSkillNumMade = function(i) return recipes[i].made[1], recipes[i].made[2] end
GetTradeSkillNumReagents = function(i) return #recipes[i].r end
GetTradeSkillReagentInfo = function(i, j) return "r", nil, recipes[i].r[j][2] end
GetTradeSkillReagentItemLink = function(i, j) local r = recipes[i].r[j]; return not r.nolink and ("|Hitem:" .. r[1] .. "::|h") or nil end

test("recipes are learned from the window; incomplete ones wait", function()
    eq(CP:ScanWindow(), 1, "one recipe complete")
    local r = CP:Recipes().Tailoring[4305]
    eq(r.r[4306], 4, "4 silk"); eq(r.made, 1, "makes one")
end)

test("profit is sale less cut less materials; unknown prices are counted", function()
    local d = AP.Today()
    AP:Record(4306, "Silk Cloth", 100, "Alliance", d)
    AP:Record(4305, "Bolt of Silk Cloth", 1000, "Alliance", d)
    CP:Learn("Tailoring", 1, "Mystery", 1, { [4306] = 1, [424242] = 1 })
    local rows, unknown = CP:List()
    eq(#rows, 1, "one profitable"); eq(rows[1].profit, 1000 * 0.95 - 400, "950 - 400")
    eq(unknown, 1, "one left out")
end)

test("a cheaper vendor price beats the auction house", function()
    AetherGuideDB.vendorPrices = { [4306] = 50 }
    eq(CP.Cost(4306), 50, "vendor price")
    AetherGuideDB.vendorPrices = {}
end)

test("/ag crafts runs", function()
    assert(pcall(Engine.slashCommands.crafts.fn, ""), "all")
    assert(pcall(Engine.slashCommands.crafts.fn, "tailoring"), "one profession")
end)

H.done()
