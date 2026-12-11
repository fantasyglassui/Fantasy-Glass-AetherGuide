-- 5.0 phase 7 (Economy.lua, GatheringHeat.lua, AuctionPrices.lua): gathering
-- routes for your skill, fishing spots, farming sessions, risky prices and
-- how sure a heat map square is.
-- Run from the repo root: lua5.1 tests/economy_test.lua

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ProfessionData.lua", "ProfessionMarket.lua",
    "AuctionPrices.lua", "GatheringHeat.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("Economy.lua"))("AetherGuide", {})
local EC, AP, GH = Engine.Economy, Engine.AuctionPrices, Engine.GatheringHeat
print("AetherGuide economy")

test("gathering routes: the richest band your skill allows, at your level, nearest first", function()
    local guides = {
        a = { id = "professions_route_ore_10_17", minLevel = 10 },
        b = { id = "professions_route_ore_20_331", minLevel = 20 },
        c = { id = "professions_route_ore_20_11", minLevel = 20 },
        d = { id = "professions_route_ore_40_3", minLevel = 40 },
        e = { id = "professions_route_herb_20_1", minLevel = 20 },
    }
    local yards = { [guides.b] = 900, [guides.c] = 300 }
    local list = EC.GatherRoutes(guides, "ore", 100, 25, function(g) return yards[g] end)
    eq(list[1].guide, guides.c, "band 20, the nearer one")
    eq(list[2].guide, guides.b, "then the farther")
    eq(#list, 3, "band 40 needs more skill and level")
    eq(#EC.GatherRoutes(guides, "ore", 30, 25), 1, "skill 30: copper only")
end)

test("fishing: catches by zone, the zone where a fish is most of your catch first", function()
    local book = {}
    EC.NoteCatch(book, "Westfall", 6303, 40); EC.NoteCatch(book, "Westfall", 6303, 45)
    EC.NoteCatch(book, "Westfall", 6291, 45)
    EC.NoteCatch(book, "Elwynn Forest", 6303, 20); EC.NoteCatch(book, "Elwynn Forest", 6291, 20)
    EC.NoteCatch(book, "Elwynn Forest", 6291, 20); EC.NoteCatch(book, "Elwynn Forest", 6291, 20)
    local spots = EC.FishSpots(book, 6303, 50)
    eq(spots[1].zone, "Westfall", "two of three catches there")
    eq(spots[1].n, 2, "count")
    eq(#EC.FishSpots(book, 6303, 10), 0, "caught only above your skill")
    eq(EC.NoteCatch(book, "", 1, 1), false, "no zone")
end)

test("a farming session: loot worth, coins, spending and gold an hour", function()
    local s = { at = 0, items = { [2589] = 20, [9999] = 1 }, coins = 5000, spent = 1000 }
    local sum = EC.Summary(s, 1800, function(id) return id == 2589 and 100 or nil end)
    eq(sum.minutes, 30, "minutes"); eq(sum.worth, 2000, "20 linen at 1s")
    eq(sum.unknown, 1, "one kind without a price")
    eq(sum.perHour, (2000 + 5000 - 1000) * 2, "an hour")
    assert(EC.SessionLine(sum):find("an hour", 1, true), "the line")
end)

test("risky prices: too few days seen, or a big swing", function()
    eq(AP.FEW_SCANS, 3, "threshold")
    local old = AP.History
    AP.History = function() return { { 1, 100 }, { 2, 110 } } end
    local risk, n = AP:Risk(1)
    eq(risk, "few", "two days"); eq(n, 2, "count")
    AP.History = function() return { { 1, 100 }, { 2, 200 }, { 3, 110 } } end
    eq(AP:Risk(1), "swings", "doubled")
    AP.History = function() return { { 1, 100 }, { 2, 110 }, { 3, 105 } } end
    eq(AP:Risk(1), nil, "steady")
    AP.History = old
end)

test("a heat map square seen once is a guess", function()
    eq(GH.Sureness(1), "once"); eq(GH.Sureness(3), "likely"); eq(GH.Sureness(9), "sure")
end)

H.done()
