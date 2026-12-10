-- Gold an hour on gathering and farming loops, from what you loot and your own prices.
-- Run from the repo root: lua5.1 tests/route_profit_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua", "RouteProfit.lua" })
local test, eq, Engine, fire = H.test, H.eq, H.Engine, H.fire
local RP, AP = Engine.RouteProfit, Engine.AuctionPrices
print("AetherGuide route profit")

GetRealmName = function() return "Test" end

test("loot lines are read, with counts", function()
    local id, n = RP.ParseLoot("You receive loot: |cffffffff|Hitem:2771::::::::|h[Tin Ore]|h|rx3.")
    eq(id, 2771, "tin ore"); eq(n, 3, "three")
    id, n = RP.ParseLoot("You receive loot: |cffffffff|Hitem:2770::::::::|h[Copper Ore]|h|r.")
    eq(id, 2770, "copper"); eq(n, 1, "one")
    eq(RP.ParseLoot("Someone receives loot: [Copper Ore]."), nil, "not yours")
    eq(RP.ParseCoins("You loot 1 Gold, 2 Silver, 3 Copper"), 10203, "coins")
    eq(RP.ParseCoins("You feel rested."), nil, "not coins")
end)

test("time counts between things you do, not over a break", function()
    RP:Tick("loop", 1000)
    RP:Loot("loop", 2771, 2, 1100)
    RP:Loot("loop", 2771, 1, 5000)   -- after a long break: not counted
    RP:Coins("loop", 500, 5200)
    local e = RP:Book().loop
    eq(e.seconds, 300, "100 + 200 seconds")
    eq(e.items[2771], 3, "three ore"); eq(e.money, 500, "coins")
end)

test("a step back to the start is a round", function()
    RP:Step("loop", 5, 4, 5250); RP:Step("loop", 1, 5, 5300)
    eq(RP:Book().loop.runs, 1, "one round")
end)

test("worth from your scans less the cut; nothing guessed", function()
    AP:Record(2771, "Tin Ore", 100, "Alliance", AP.Today())
    eq(RP.Worth(2771), 95, "after the 5% cut")
    eq(RP.Worth(424242), nil, "no price")
    RP:Loot("loop", 424242, 1, 5400)
    local v, unknown = RP:Value(RP:Book().loop)
    eq(v, 500 + 3 * 95, "coins and ore"); eq(unknown, 1, "one item without a price")
end)

test("only loops with enough time are listed; the note line shows", function()
    eq(#RP:List(), 0, "five minutes isn't enough")
    RP:Book().loop.seconds = 1800
    local rows = RP:List()
    eq(#rows, 1, "listed")
    eq(math.floor(rows[1].perHour), (500 + 285) * 2, "per hour")
    assert(RP:Line("loop"), "a line")
    eq(RP:Line("nothing"), nil, "no line without runs")
end)

test("loot on the active repeatable guide is recorded", function()
    Engine:RegisterGuide({ id = "loop_guide", title = "Loop", faction = "Both", repeatable = true,
        steps = { { action = "TRAVEL", zoneMapId = 1429, x = 50, y = 50, note = "a" } } })
    AetherGuideCharDB.activeGuideId = "loop_guide"
    fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2771::::::::|h[Tin Ore]|h|rx2.")
    eq(RP:Book().loop_guide.items[2771], 2, "recorded")
    AetherGuideCharDB.activeGuideId = nil
    fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2771::::::::|h[Tin Ore]|h|rx2.")
    eq(RP:Book().loop_guide.items[2771], 2, "not without the guide")
end)

test("/ag routegold runs", function()
    assert(pcall(Engine.slashCommands.routegold.fn, ""))
end)

H.done()
