-- Auction price history and neutral trading, from your own scans.
-- Run from the repo root: lua5.1 tests/auction_prices_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua" })
local test, eq, Engine, fire = H.test, H.eq, H.Engine, H.fire
local AP = Engine.AuctionPrices
print("AetherGuide auction prices")

GetRealmName = function() return "Test" end
local auctions = {}
GetNumAuctionItems = function() return #auctions end
GetAuctionItemInfo = function(_, i)
    local a = auctions[i]
    return a.name, nil, a.count, 1, true, 1, nil, 0, 0, a.buyout, 0, nil, nil, "x", nil, 0, a.id, true
end

test("a page keeps the lowest buyout each, per day and house", function()
    AP.house = "Alliance"
    auctions = { { name = "Silk Cloth", id = 4306, count = 20, buyout = 2000 }, { name = "Silk Cloth", id = 4306, count = 10, buyout = 800 },
                 { name = "No buyout", id = 1, count = 1, buyout = 0 } }
    fire("AUCTION_ITEM_LIST_UPDATE")
    eq(AP:Price(4306, "Alliance"), 80, "80c each, the lower")
    eq(AP:Price(1, "Alliance"), nil, "no buyout, no price")
    eq(AP:Find("silk cloth"), 4306, "found by name")
    eq(AP:Find("|cffffffff|Hitem:4306::|h[Silk Cloth]|h|r"), 4306, "found by link")
end)

test("trend and best weekday from scans on several days", function()
    local d = AP.Today()
    -- Days d-13 .. d: higher on one weekday.
    for i = 13, 0, -1 do
        local day = d - i
        AP:Record(2589, "Linen Cloth", AP.Weekday(day) == 2 and 50 or 20, "Alliance", day)
    end
    local w = AP:BestDay(2589, "Alliance")
    eq(w, 2, "Tuesday is best")
    local last, avg = AP:Trend(2589, "Alliance")
    assert(last and avg, "a trend")
    assert(#AP:ItemLines(2589) == 1, "one house line")
end)

test("old prices don't count; history is trimmed", function()
    local d = AP.Today()
    AP:Record(999, "Old", 10, "Alliance", d - 100)
    eq(AP:Price(999, "Alliance"), nil, "too old")
    AP:Record(999, "Old", 12, "Alliance", d)
    eq(#AP:History(999, "Alliance"), 1, "old day dropped")
end)

test("what pays more on another house, after the cuts", function()
    local d = AP.Today()
    AP:Record(5000, "Thing", 100, "Alliance", d)
    AP:Record(5000, "Thing", 200, "Horde", d)   -- 170 after 15% vs 95: trade
    AP:Record(5001, "Same", 100, "Alliance", d)
    AP:Record(5001, "Same", 105, "Neutral", d)  -- not worth it after the cut
    local list = AP:Trades("Alliance")
    local ids = {}
    for _, e in ipairs(list) do ids[e.id] = e end
    assert(ids[5000] and ids[5000].house == "Horde", "Thing sells better to the Horde")
    eq(ids[5001], nil, "Same isn't worth the trip")
end)

test("flips: buy on one house you can reach, sell on the other after its cut", function()
    local d = AP.Today()
    AP:Record(6000, "Cheap here", 100, "Alliance", d)
    AP:Record(6000, "Cheap here", 200, "Neutral", d)   -- 170 after 15%: flip to neutral
    AP:Record(6001, "Cheap there", 100, "Neutral", d)
    AP:Record(6001, "Cheap there", 150, "Alliance", d)  -- 142.5 after 5%: flip home
    AP:Record(6002, "Close", 100, "Alliance", d)
    AP:Record(6002, "Close", 130, "Neutral", d)        -- 110.5: not enough
    AP:Record(6003, "Other side", 100, "Alliance", d)
    AP:Record(6003, "Other side", 900, "Horde", d)     -- your character can't buy or sell there
    local by = {}
    for _, e in ipairs(AP:Flips("Alliance")) do by[e.id] = e end
    assert(by[6000] and by[6000].from == "Alliance" and by[6000].to == "Neutral", "to neutral")
    eq(by[6000].gain, 70, "170 - 100")
    assert(by[6001] and by[6001].from == "Neutral" and by[6001].to == "Alliance", "home")
    eq(by[6002], nil, "not worth it"); eq(by[6003], nil, "Horde house left out")
    assert(#AP:FlipLines(3) >= 2, "lines")
    local fn
    for _, p in ipairs(Engine.noteProviders) do if p.id == "auctionFlips" then fn = p.fn end end
    assert(fn({}, { flips = true }), "note line on a flips guide")
    eq(fn({}, { id = "x" }), nil, "not on others")
end)

test("the neutral house is noticed", function()
    H.player.map = 1434
    eq(AP.HouseHere(), "Neutral", "Booty Bay")
    H.player.map = 1429
    eq(AP.HouseHere(), "Alliance", "Elwynn")
end)

test("/ag prices runs", function()
    for _, arg in ipairs({ "", "trade", "flip", "silk cloth", "12345" }) do assert(pcall(Engine.slashCommands.prices.fn, arg), arg) end
end)

H.done()
