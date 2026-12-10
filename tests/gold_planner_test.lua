-- Gold spending planner and bag planner.
-- Run from the repo root: lua5.1 tests/gold_planner_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua", "VendorStock.lua", "CraftProfit.lua", "GoldPlanner.lua" })
local test, eq, Engine, fire = H.test, H.eq, H.Engine, H.fire
local GP, AP = Engine.GoldPlanner, Engine.AuctionPrices
print("AetherGuide gold planner")

GetRealmName = function() return "Test" end
GetMoney = function() return 50000 end
local services = {
    { "Battle Shout", "Rank 2", "available", 10, 100 },
    { "Rend", "Rank 3", "unavailable", 12, 600 },
    { "Charge", "Rank 1", "used", 4, 10 },
    { "Far off", "Rank 1", "unavailable", 30, 9999 },
}
GetNumTrainerServices = function() return #services end
GetTrainerServiceInfo = function(i) return services[i][1], services[i][2], services[i][3] end
GetTrainerServiceLevelReq = function(i) return services[i][4] end
GetTrainerServiceCost = function(i) return services[i][5] end

test("trainer costs are noted and split into now and soon", function()
    fire("TRAINER_SHOW")
    local now, nNow, later, nLater = GP:TrainingDue(10, 4)
    eq(now, 100, "100 now"); eq(nNow, 1, "one now"); eq(later, 600, "600 soon"); eq(nLater, 1, "one soon")
end)

test("the pack's plan rows for your level, priced from scans", function()
    Engine:RegisterPackData("spendPlan", { a = { minLevel = 5, maxLevel = 20, order = 2, text = "Bags", items = { 4240, 4241 } },
        b = { minLevel = 40, maxLevel = 60, text = "Riding" } })
    local rows = GP:PlanRows(10)
    eq(#rows, 1, "one row at 10")
    AP:Record(4241, "Green Woolen Bag", 3000, "Alliance", AP.Today())
    local id, p = GP.Cheapest(rows[1].row.items)
    eq(id, 4241, "the priced one"); eq(p, 3000, "its price")
end)

test("a row with a set cost says how much of it you have", function()
    eq(GP.Saved(500000, 1000000), "You have 50% of it.", "half of the first mount")
    eq(GP.Saved(1000000, 1000000), "You have enough for it.", "all of it")
    eq(GP.Saved(100, nil), nil, "no cost, nothing said")
end)

test("bag choices: bigger than your smallest, within budget, biggest first", function()
    AetherGuideDB.bagSlots = { [1] = 6, [2] = 10, [3] = 14, [4] = 16 }
    AetherGuideDB.vendorPrices = { [1] = 100, [2] = 1000, [3] = 40000, [4] = 90000 }
    local list = GP:BagChoices({ [1] = {}, [2] = {}, [3] = {}, [4] = {} }, 8, 50000)
    eq(#list, 2, "10 and 14 slots"); eq(list[1].id, 3, "14 slots first")
end)

test("/ag spend and /ag bagplan run", function()
    GetNumBankSlots = function() return 2, false end
    GetBankSlotCost = function() return 100000 end
    assert(pcall(Engine.slashCommands.spend.fn, ""), "spend")
    assert(pcall(Engine.slashCommands.bagplan.fn, ""), "bagplan")
end)

H.done()
