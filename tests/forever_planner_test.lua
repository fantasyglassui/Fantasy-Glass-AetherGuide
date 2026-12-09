-- Writ optimizer and crate value planner.
-- Run from the repo root: lua5.1 tests/forever_planner_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PackData.lua", "AuctionPrices.lua", "VendorStock.lua", "CraftProfit.lua", "ForeverPlanner.lua" })
local test, eq, Engine, fire = H.test, H.eq, H.Engine, H.fire
local FP, AP = Engine.ForeverPlanner, Engine.AuctionPrices
print("AetherGuide Forever planner")

GetRealmName = function() return "Test" end
local writs = {
    [1] = { item = 10, count = 1, map = 1429, x = 90, y = 90, name = "Far", who = "A" },
    [2] = { item = 11, count = 1, map = 1429, x = 51, y = 51, name = "Near", who = "B", coin = true },
    [3] = { item = 12, count = 2, map = 1429, x = 10, y = 10, name = "Buy", who = "C" },
    [4] = { item = 13, count = 1, map = 1429, x = 10, y = 10, name = "Unpriced", who = "D" },
    [5] = { item = 14, count = 1, writ = 500, name = "Unopened" },
}

test("ready writs nearest first, then cheapest to buy, then unopened", function()
    for q = 1, 4 do H.onQuest[q] = true end
    H.items[10], H.items[11], H.items[12], H.items[500] = 1, 1, 1, 1
    AP:Record(12, "x", 300, "Alliance", AP.Today())
    local ready, buy, unopened = FP:Writs(writs, { 0, 500, 500 })
    eq(ready[1].quest, 2, "near first"); eq(ready[2].quest, 1, "far next")
    eq(buy[1].quest, 3, "priced first"); eq(buy[1].cost, 300, "one more to buy"); eq(buy[2].quest, 4, "unpriced last")
    eq(unopened[1].quest, 5, "unopened writ")
    assert(FP:WritLine(buy[1]):find("about"), "priced line")
end)

test("sealing a crate teaches what it took", function()
    local crates = { [100] = { name = "Waylaid Crate: Ore", sealed = 200, favor = 10 } }
    local n = FP:Compare({ [100] = 1, [2770] = 20, [6948] = 1 }, { [200] = 1, [2770] = 10, [6948] = 1 }, crates)
    eq(n, 1, "learned"); eq(FP:Fills()[100][2770], 10, "10 copper ore"); eq(FP:Fills()[100][6948], nil, "hearthstone kept")
    eq(FP:Compare({ [100] = 1 }, { [100] = 0 }, crates), 0, "no sealed crate: nothing learned")
end)

test("crates rank by favor for gold", function()
    local crates = { [100] = { name = "Ore", sealed = 200, favor = 10 }, [101] = { name = "Herbs", sealed = 201, favor = 20 } }
    AP:Record(2770, "Copper Ore", 10, "Alliance", AP.Today())
    local list = FP:Crates(crates)
    eq(list[1].label, 100, "known cost first"); eq(list[1].cost, 100, "10 ore at 10c")
    eq(list[2].cost, nil, "herbs not known")
end)

test("/ag writs and /ag crates run", function()
    Engine:RegisterPackData("writs", writs)
    Engine:RegisterPackData("crates", { [100] = { name = "Ore", sealed = 200, favor = 10 } })
    Engine.SetWaypoint = Engine.SetWaypoint or function() end
    for _, a in ipairs({ "", "1", "99" }) do assert(pcall(Engine.slashCommands.writs.fn, a), "writs " .. a) end
    assert(pcall(Engine.slashCommands.crates.fn, ""), "crates")
    fire("BAG_UPDATE_DELAYED")
end)

H.done()
