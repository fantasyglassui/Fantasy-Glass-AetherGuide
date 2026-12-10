-- Money trend: money earned and spent this session, by source, and an hour.
-- Run from the repo root: lua5.1 tests/money_trend_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "MoneyTrend.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local MT = Engine.MoneyTrend
print("AetherGuide money trend")

local money, clock = 10000, 1000000
GetMoney = function() return money end
time = function() return clock end

test("money is written short, with a sign for losses", function()
    eq(MT.Format(12345), "1g 23s", "gold")
    eq(MT.Format(250), "2s 50c", "silver")
    eq(MT.Format(7), "7c", "copper")
    eq(MT.Format(-3500), "-35s 0c", "a loss")
end)

test("each change is put down to what was going on", function()
    eq(select(2, MT.Classify(100, { now = 10, questAt = 9 })), "quests", "just handed in")
    eq(select(2, MT.Classify(100, { now = 20, questAt = 9 })), "other", "a hand-in long ago")
    eq(select(2, MT.Classify(100, { quest = true })), "quests", "reward window open")
    eq(select(2, MT.Classify(100, { loot = true })), "loot", "looting")
    eq(select(2, MT.Classify(100, { merchant = true })), "vendor", "selling")
    eq(select(2, MT.Classify(-100, { merchant = true })), "vendor", "buying")
    eq(select(2, MT.Classify(-100, { trainer = true })), "training", "training")
    eq(select(2, MT.Classify(-100, { taxi = true })), "travel", "a flight")
    eq((MT.Classify(-100, {})), "spend", "a loss is spending")
end)

test("a session adds up by source and gives an hourly figure", function()
    fire("PLAYER_ENTERING_WORLD")
    MT:Reset(clock)
    local heard = 0
    Engine:RegisterCallback("MONEY_TREND_CHANGED", function() heard = heard + 1 end)

    fire("QUEST_TURNED_IN", 1)
    money = money + 5000; fire("PLAYER_MONEY")
    clock = clock + 60
    fire("LOOT_OPENED"); money = money + 3000; fire("PLAYER_MONEY"); fire("LOOT_CLOSED")
    clock = clock + 60
    fire("MERCHANT_SHOW"); money = money + 2000; fire("PLAYER_MONEY")
    money = money - 1000; fire("PLAYER_MONEY"); fire("MERCHANT_CLOSED")
    clock = clock + 5
    fire("TAXIMAP_OPENED"); money = money - 500; fire("PLAYER_MONEY"); fire("TAXIMAP_CLOSED")
    clock = clock + 5
    money = money + 100; fire("PLAYER_MONEY") -- mail, say

    local snap = MT:Snapshot()
    eq(snap.earnedBy.quests, 5000, "quests"); eq(snap.earnedBy.loot, 3000, "loot")
    eq(snap.earnedBy.vendor, 2000, "sales"); eq(snap.earnedBy.other, 100, "other")
    eq(snap.spentBy.vendor, 1000, "bought"); eq(snap.spentBy.travel, 500, "flight")
    eq(snap.earned, 10100, "earned"); eq(snap.spent, 1500, "spent"); eq(snap.net, 8600, "net")
    eq(snap.perHour, nil, "too early for an hourly figure")
    eq(MT:Line(), nil, "no line yet")
    assert(heard >= 6, "callbacks heard")

    clock = clock + 3600 - 130
    snap = MT:Snapshot()
    eq(math.floor(snap.perHour), 8600, "an hour in")
    local line = MT:Line()
    assert(line:find("quests 50%", 1, true) and line:find("loot 30%", 1, true), line)
end)

test("a reload carries on; a long break starts over", function()
    local before = MT:Snapshot().earned
    fire("PLAYER_LOGOUT")
    clock = clock + 60
    fire("PLAYER_ENTERING_WORLD")
    eq(MT:Snapshot().earned, before, "carried on")
    fire("PLAYER_LOGOUT")
    clock = clock + MT.NEW_SESSION + 1
    fire("PLAYER_ENTERING_WORLD")
    eq(MT:Snapshot().earned, 0, "new session")
end)

test("/ag money prints and resets", function()
    local out = {}
    local oldPrint = print
    print = function(s) out[#out + 1] = s end
    Engine.slashCommands.money.fn("")
    Engine.slashCommands.money.fn("reset")
    print = oldPrint
    assert(#out >= 2, "printed")
end)

H.done()
