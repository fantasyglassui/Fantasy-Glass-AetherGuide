-- 8.3 phase 09, the trading desk (TradingDesk.lua): watchlist, price range,
-- alerts, carrying cost, scenarios, reconciliation, unsold goods, lowest
-- safe price, the price data check and the gold report.
-- Run from the repo root: lua5.1 tests/trading_desk_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua",
    "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua", "ProfessionMarket.lua", "ProfessionAlts.lua", "CraftQueue.lua",
    "RecipeSources.lua", "ProfessionPlan.lua", "MoneyTrend.lua", "Ascension.lua", "Goals.lua", "Wealth.lua", "Spending.lua",
    "GoldPlans.lua", "Workshop.lua", "CraftProjects.lua", "RecipeCollection.lua", "ProfessionLedger.lua", "MarketIntel.lua",
    "TradingDesk.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local TD, AP, SP, MI = E.TradingDesk, E.AuctionPrices, E.Spending, E.MarketIntel
print("AetherGuide trading desk")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
GetRealmName = function() return "Test" end
GetItemCount = function() return 0 end
local realPrint = print
local function Capture(fn)
    local printed = {}
    print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end printed[#printed + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
    return table.concat(printed, "\n")
end
local function Market(rest) return Capture(function() E.slashCommands.market.fn(rest or "") end) end
local function has(text, part) assert(text:find(part, 1, true), ("expected %q in:\n%s"):format(part, text)) end
local function hasnt(text, part) assert(not text:find(part, 1, true), ("did not expect %q in:\n%s"):format(part, text)) end

local today = AP.Today()
local DAY = 86400
AP.house = "Alliance"

test("prices typed by the player are read in gold, silver and copper", function()
    eq(TD.ParseMoney("1g50s"), 15000, "gold and silver")
    eq(TD.ParseMoney("1g 5s 3c"), 10503, "with spaces")
    eq(TD.ParseMoney("75s"), 7500, "silver")
    eq(TD.ParseMoney("30c"), 30, "copper")
    eq(TD.ParseMoney("2.5g"), 25000, "a part of a gold")
    eq(TD.ParseMoney("3"), 30000, "a bare number is gold")
    eq(TD.ParseMoney("abc"), nil, "not a price")
    eq(TD.ParseMoney("1x"), nil, "unknown unit")
    eq(TD.ParseMoney(""), nil, "empty")
    eq(TD.ParseMoney("-2"), nil, "no negative prices")
end)

test("8082: the price range gives low, middle half, median and high", function()
    local h = { { today - 40, 1 }, { today - 4, 100 }, { today - 3, 200 }, { today - 2, 300 }, { today - 1, 400 }, { today, 500 } }
    local r = TD.Range(h, today, 30)
    eq(r.n, 5, "the 40-day-old scan is out of range")
    eq(r.low, 100, "low"); eq(r.high, 500, "high"); eq(r.median, 300, "median")
    eq(r.q1, 200, "low quarter"); eq(r.q3, 400, "high quarter")
    eq(r.latest, 500, "newest"); eq(r.where, "high", "the newest is over the middle half")
    eq(TD.Range({}, today, 30), nil, "nothing scanned")
    eq(TD.Range({ { today + 3, 100 } }, today, 30), nil, "a day in the future is not used")
    local one = TD.Range({ { today, 70 } }, today, 30)
    eq(one.n, 1, "one day"); eq(one.where, nil, "no place in a range of one")
    has(table.concat(TD.RangeLines(one, 30), " "), "one day only")
    eq(TD.Quantile({ 10, 20 }, 0.5), 15, "between two")
    eq(TD.Range({ { today, "bad" }, { today, -5 } }, today, 30), nil, "broken entries are skipped")
end)

-- Silk: five days of scans, the newest low.
for d = 4, 1, -1 do AP:Record(4306, "Silk Cloth", 1000 + d * 100, "Alliance", today - d) end
AP:Record(4306, "Silk Cloth", 900, "Alliance", today)

test("8081: the watchlist adds, refuses doubles, caps and removes", function()
    local store = { watch = {}, alerts = {}, fees = {} }
    eq(TD.Watch(store, 4306, 10), true, "added")
    local ok, why = TD.Watch(store, 4306, 11)
    eq(ok, false, "not twice"); eq(why, "already", "why")
    eq(TD.Watch(store, nil), false, "no item")
    for i = 1, TD.MAX_WATCH - 1 do TD.Watch(store, 100000 + i, 20 + i) end
    ok, why = TD.Watch(store, 999, 1000)
    eq(ok, false, "full"); eq(why, "full", "why")
    eq(TD.Watched(store)[1], 4306, "oldest first")
    eq(TD.Unwatch(store, 4306), true, "removed")
    eq(TD.Unwatch(store, 4306), false, "not there any more")
end)

test("8081: /ag market watch follows an item with its price, range and how sure", function()
    has(Market("watch"), "Nothing on your watchlist")
    has(Market("watch Silk Cloth"), "Watching Silk Cloth")
    has(Market("watch Silk Cloth"), "already")
    local out = Market("watch")
    has(out, "Silk Cloth: 9s"); has(out, "median"); has(out, "low for it"); has(out, "sure")
    has(Market("watch Nonsense Thing"), "Which item?")
    TD.ForgetCache()
    local items = TD.HomeItems()
    eq(#items, 1, "a row on the home page"); has(items[1].text, "Silk Cloth")
    has(Market("watch remove Silk Cloth"), "off your watchlist")
    has(Market("watch remove Silk Cloth"), "isn't on your watchlist")
    TD.ForgetCache()
    eq(#TD.HomeItems(), 0, "no watchlist, no home row")
end)

test("8082: /ag market range shows the days you scanned", function()
    local out = Market("range Silk Cloth")
    has(out, "Alliance house"); has(out, "from 9s 0c to 14s 0c"); has(out, "Median 12s 0c")
    has(Market("range Silk Cloth 2"), "on 2 days in the last 2")
    has(Market("range 777777"), "No prices for")
end)

test("8083: an alert fires once when a price crosses it, and again only after it came back", function()
    local a = { below = 100 }
    eq(TD.CheckAlert(a, 150), nil, "over the line")
    eq(TD.CheckAlert(a, 90), "below", "crossed")
    eq(TD.CheckAlert(a, 80), nil, "still under: no repeat")
    eq(TD.CheckAlert(a, 120), nil, "back over")
    eq(TD.CheckAlert(a, 100), "below", "crossed again (at the line counts)")
    local b = { above = 500 }
    eq(TD.CheckAlert(b, 600), "above", "over the high alert")
    eq(TD.CheckAlert(nil, 5), nil, "no alert")
    local store = { watch = {}, alerts = {}, fees = {} }
    TD.SetAlert(store, 1, "below", 10)
    TD.SetAlert(store, 1, "below", nil)
    eq(store.alerts[1], nil, "an alert with no side left is gone")
    eq(TD.SetAlert(store, 1, "sideways", 5), false, "only below or above")
end)

test("8083: alerts are checked on the auction pages you browse, and the setting quiets them", function()
    has(Market("alert Silk Cloth"), "Say when")
    has(Market("alert Silk Cloth below 8s"), "Alert set for Silk Cloth")
    has(Market("alerts"), "under 8s")
    local out = Capture(function() AP:Record(4306, "Silk Cloth", 750, "Alliance", today) end)
    has(out, "Silk Cloth is at 7s 50c, under your alert of 8s"); has(out, "Check the price")
    out = Capture(function() AP:Record(4306, "Silk Cloth", 700, "Alliance", today) end)
    eq(out, "", "said once")
    eq(AP:History(4306, "Alliance")[#AP:History(4306, "Alliance")][2], 700, "the price itself is still saved")
    out = Capture(function() AP:Record(4306, "Silk Cloth", 100, "Alliance", today - 1) end)
    eq(out, "", "an old day doesn't alert")
    TD.Store().alerts[4306].side = nil
    E:SetSetting("tradeAlerts", false)
    out = Capture(function() AP:Record(4306, "Silk Cloth", 600, "Alliance", today) end)
    eq(out, "", "setting off: quiet")
    E:SetSetting("tradeAlerts", true)
    has(Market("alert Silk Cloth above 1g below 2g"), "Careful")
    has(Market("alert Silk Cloth off"), "No more alerts")
    has(Market("alerts"), "No price alerts")
end)

-- The journal: Iron Ore bought twice, sold in part; Copper sold with no buy;
-- Mithril bought long ago and listed twice.
local NOW = E.Now()
local journal = {
    { t = NOW - 20 * DAY, k = "buy", name = "Mithril Bar", n = 10, c = 10000 },
    { t = NOW - 15 * DAY, k = "dep", name = "Mithril Bar", n = 10, c = 300 },
    { t = NOW - 12 * DAY, k = "dep", name = "Mithril Bar", n = 10, c = 300 },
    { t = NOW - 10 * DAY, k = "buy", name = "Iron Ore", n = 10, c = 1000 },
    { t = NOW - 5 * DAY, k = "buy", name = "Iron Ore", n = 10, c = 2000 },
    { t = NOW - 4 * DAY, k = "dep", name = "Iron Ore", n = 15, c = 60 },
    { t = NOW - 2 * DAY, k = "sell", name = "Iron Ore", n = 15, c = 2850, back = 60, cut = 150 },
    { t = NOW - 1 * DAY, k = "sell", name = "Copper Bar", n = 5, c = 475, back = 0, cut = 25 },
}

test("8086: sales are matched to the oldest buys first", function()
    local rec = TD.Reconcile(journal)
    eq(#rec.matched, 2, "one sale over two buys")
    eq(rec.matched[1].n, 10, "the first buy whole"); eq(rec.matched[1].cost, 1000, "at its price")
    eq(rec.matched[1].income, 1900, "its share of the sale"); eq(rec.matched[1].profit, 900, "profit")
    eq(rec.matched[1].held, 8 * DAY, "held from buy to sale")
    eq(rec.matched[2].n, 5, "five from the second"); eq(rec.matched[2].profit, 950 - 1000, "a loss on those")
    eq(#rec.unmatched, 1, "copper had no buy"); eq(rec.unmatched[1].income, 475, "what it brought")
    eq(#rec.open, 2, "mithril and five iron left")
    eq(rec.open[1].name, "Mithril Bar", "oldest first")
    eq(rec.deposits["Mithril Bar"].listings, 2, "listed twice"); eq(rec.deposits["Mithril Bar"].paid, 600, "deposits")
    eq(rec.deposits["Iron Ore"].back, 60, "the deposit came back")
    local empty = TD.Reconcile(nil)
    eq(#empty.matched + #empty.open + #empty.unmatched, 0, "no journal, nothing")
    local odd = TD.Reconcile({ { k = "sell", n = 1, c = 5 }, "junk", { t = 1, k = "buy", name = "X", n = 0, c = 10 } })
    eq(#odd.matched + #odd.open, 0, "nameless and empty entries are skipped")
end)

test("8087 and 8084: long-held goods and the gold tied up in them", function()
    local rec = TD.Reconcile(journal)
    local long = TD.Unsold(rec.open, rec.deposits, NOW, 7)
    eq(#long, 1, "only the mithril is long held"); eq(long[1].days, 20, "twenty days")
    eq(long[1].listings, 2, "listed twice"); eq(long[1].lost, 600, "deposits not back")
    eq(#TD.Unsold(rec.open, rec.deposits, NOW, 0), 2, "with no minimum, everything held")
    local rows, tot = TD.Carry(rec.open, NOW, function(name) return name == "Iron Ore" and 250 or nil end, 0.07)
    eq(tot.cost, 10000 + 1000, "gold tied up"); eq(tot.n, 15, "items")
    eq(rows[1].name, "Mithril Bar", "most gold for longest first")
    eq(rows[1].goldDays, 10000 * 20, "gold times days")
    eq(rows[2].worth, 1250, "iron's worth now"); eq(rows[2].change, 250, "up on what it cost")
    eq(tot.unpriced, 1, "mithril has no price")
    eq(math.floor(rows[1].carry + 0.5), 2000, "7% a week for 20 days on 1g")
    local _, none = TD.Carry({}, NOW, nil, nil)
    eq(none.cost, 0, "nothing held")
end)

test("8088: the lowest safe price covers cost, cut and deposits", function()
    local r = TD.MinPrice({ cost = 950, cut = 0.05 })
    eq(r.each, 1000, "cost over what's left after the cut"); eq(r.cutEach, 50, "the cut")
    eq(r.counted, false, "no deposit known")
    r = TD.MinPrice({ cost = 900, cut = 0.05, deposit = 200, stack = 4, listings = 2, depositBack = false })
    eq(r.depositEach, 100, "two listings of four, deposit lost each time")
    eq(r.each, 1000 / 0.95, "with deposits")
    r = TD.MinPrice({ cost = 900, cut = 0.05, deposit = 200, stack = 4, listings = 1, depositBack = true })
    eq(r.depositEach, 0, "deposit back with a sale on the first listing")
    eq(TD.MinPrice({ cost = 10, cut = 1 }), nil, "a cut of everything can't be covered")
    eq(TD.MinPrice({ cut = 0.05 }), nil, "needs a cost")
    eq(TD.MinPrice({ cost = 100, cut = 0, profit = 50 }).each, 150, "a wanted profit on top")
end)

test("8085: scenarios compare profit at your range and your own prices", function()
    local r = TD.Range({ { today - 2, 100 }, { today - 1, 200 }, { today, 300 } }, today, 30)
    local prices = TD.ScenarioPrices(r, { 500 })
    eq(#prices, 7, "low, quarters, median, high, newest and yours")
    local rows = TD.Scenarios(150, prices, 0.05, 0)
    eq(rows[1].net, 95, "lowest after the cut"); eq(rows[1].profit, -55, "a loss")
    eq(rows[#rows].profit, 475 - 150, "your price"); eq(rows[#rows].label, "your price", "labelled")
    local noCost = TD.Scenarios(nil, { { label = "x", price = 100 } }, 0.05, 0)
    eq(noCost[1].profit, nil, "no cost, no profit")
    eq(#TD.ScenarioPrices(nil, nil), 0, "nothing to compare")
    eq(#TD.Scenarios(1, { { label = "bad", price = "x" } }, 0, 0), 0, "a bad price is skipped")
end)

test("the words after an item are read: cost, stack, relists, sell, below, above", function()
    local a = TD.ParseArgs("Silk Cloth cost 1g stack 20 relists 2 sell 3g 4g50s")
    eq(a.item, "Silk Cloth", "item"); eq(a.cost, 10000, "cost"); eq(a.stack, 20, "stack"); eq(a.relists, 2, "relists")
    eq(#a.sells, 2, "two prices"); eq(a.sells[2], 45000, "second")
    local b = TD.ParseArgs("|cffffffff|Hitem:4306::|h[Silk Cloth]|h|r below 8s")
    eq(b.below, 800, "after a link"); assert(b.item:find("item:4306", 1, true), "the link is the item")
    eq(TD.ParseArgs("Silk Cloth off").off, true, "off")
    eq(TD.ParseArgs("").item, "", "nothing")
end)

test("journal commands ask for the journal first", function()
    E:SetSetting("recordTrades", false)
    for _, w in ipairs({ "carry", "unsold", "reconcile" }) do has(Market(w), "Keep an investment journal") end
end)

test("8084, 8086, 8087: the journal commands read your auction mail", function()
    E:SetSetting("recordTrades", true)
    AetherGuideCharDB.investments = { list = journal, seen = {} }
    AP:Record(2772, "Iron Ore", 250, "Alliance", today)
    local out = Market("carry")
    has(out, "Gold tied up in 15 items"); has(out, "Mithril Bar: 10 for 1g 0s, held 20 days"); has(out, "1 without a price")
    has(Market("carry 7"), "your own figure")
    out = Market("reconcile")
    has(out, "Iron Ore: 10 bought for 10s 0c, sold for 19s 0c after the cut, 8 days later: +9s 0c"); has(out, "Matched sales in all: +8s 50c")
    has(out, "5 sold with no buy"); has(out, "15 bought and not sold yet")
    out = Market("unsold")
    has(out, "Mithril Bar: 10, held 20 days"); has(out, "listed 2 times"); hasnt(out, "Iron Ore")
    has(Market("unsold 30"), "Nothing you bought has been held 30 days")
end)

test("8088: /ag market minprice uses your journal's cost and deposit, and the documented cut", function()
    local out = Market("minprice Iron Ore")
    has(out, "Iron Ore: list at"); has(out, "your average buy in the journal"); has(out, "5%")
    has(out, "as your journal saw it"); has(out, "coming back with a sale"); has(out, "Newest price")
    has(Market("minprice Silk Cloth"), "What did Silk Cloth cost you?")
    out = Market("minprice Silk Cloth cost 5s stack 4 relists 1")
    has(out, "the cost you gave"); has(out, "No deposit counted")
    Market("fees deposit 20s")
    has(Market("minprice Silk Cloth cost 5s"), "the one you set")
    out = Market("fees cut 10")
    has(out, "10%"); has(out, "Deposit: 20s")
    has(Market("fees cut 150"), "0 to 99")
    has(Market("fees deposit lots"), "like 10s")
    has(Market("fees reset"), "back to the defaults")
    eq(TD.Store().fees.deposit, nil, "reset")
    has(Market("minprice"), "Which item?")
end)

test("8085: /ag market scenario lists profit at each price", function()
    local out = Market("scenario Iron Ore sell 5s")
    has(out, "your average buy"); has(out, "your price 5s"); has(out, "make a profit")
    has(Market("scenario Silk Cloth"), "No cost known")
    has(Market("scenario Nonsense"), "Which item?")
end)

test("8089: the price data check finds old, one-off, odd, broken and unpriced data", function()
    local book = { names = { [1] = "Old", [2] = "Once", [3] = "Odd", [5] = "Swingy", [6] = "Cheap" }, houses = { Alliance = {
        [1] = { { today - 30, 100 }, { today - 20, 100 } },
        [2] = { { today, 100 } },
        [3] = { { today - 3, 100 }, { today - 2, 100 }, { today - 1, 1000 }, { today, 100 } },
        [4] = { { today, 100 }, "junk" },
        [5] = { { today - 2, 100 }, { today - 1, 200 }, { today, 100 } },
        [6] = { { today, 50 } },
        [7] = { { today + 5, 100 }, { today - 1, 100 } },
    } } }
    local res = TD.Inspect(book, today, { fresh = 14, swing = 1.6, vendorSell = function(id) return id == 6 and 80 or nil end,
        journalNames = { ["Never Seen"] = true, ["Once"] = true }, find = function(n) return n == "Once" and 2 or nil end })
    eq(res.total, 7, "seven prices")
    eq(res.counts.old, 1, "old"); eq(res.counts.odd, 1, "a day ten times the median")
    eq(res.counts.broken, 1, "junk entry"); eq(res.counts.swings, 1, "swings")
    eq(res.counts.cheap, 1, "under a merchant"); eq(res.counts.future, 1, "future day"); eq(res.counts.order, 1, "out of order")
    eq(res.counts.unpriced, 1, "traded, never priced"); eq(res.counts.noname, 2, "two without a name")
    assert(res.counts.once >= 2, "one-day items")
    local clean = TD.Inspect({ names = { [9] = "Fine" }, houses = { Alliance = { [9] = { { today - 1, 100 }, { today, 110 } } } } }, today, {})
    eq(#clean.items, 0, "good data, no findings")
    eq(TD.Inspect(nil, today, {}).total, 0, "no book")
    local out = Market("quality")
    has(out, "Your price data")
end)

test("8090: the gold report sums income, costs, fees and profit", function()
    local days = { { d = today - 1, s = { repairs = 500 }, e = { auctions = 2000 } }, { d = today, s = {}, e = { quests = 100 } } }
    local rep = TD.Report({ days = days, journal = journal, today = today, span = nil })
    eq(rep.money.spent, 500, "spent"); eq(rep.money.earned, 2100, "earned")
    local tr = rep.trades
    eq(tr.bought, 30, "bought"); eq(tr.spentBuying, 13000, "paid"); eq(tr.sold, 20, "sold")
    eq(tr.income, 3325, "after the cut"); eq(tr.cut, 175, "the house's cut")
    eq(tr.deposits, 660, "deposits"); eq(tr.lost, 600, "not back")
    eq(tr.realized, 850, "matched profit"); eq(tr.matched, 15, "matched"); eq(tr.unmatched, 5, "unmatched")
    eq(tr.best.name, "Iron Ore", "best")
    local recent = TD.Report({ journal = journal, today = today, span = 2 })
    eq(recent.money, nil, "no money record given")
    eq(recent.trades.sold, 5, "only yesterday's sale"); eq(recent.trades.matched, 0, "and its match")
    eq(recent.trades.unmatched, 5, "copper in range")
    local out = Market("report all")
    has(out, "Your gold report"); has(out, "Auction house: bought 30"); has(out, "house's cut")
    has(out, "Record where your gold goes")
    E:SetSetting("recordTrades", false)
    has(Market("report"), "for a report")
end)

test("the desk is listed under /ag market and its help", function()
    has(Market("desk"), "never buys or sells")
    has(E.slashCommands.market.help, "/ag market desk")
    has(Market(""), "Trading desk")
end)

test("saved data stays within its caps", function()
    AetherGuideDB.tradeDesk = "broken"
    local s = TD.Store()
    eq(type(s.watch), "table", "repaired"); eq(type(AetherGuideDB.tradeDesk.alerts), "table", "saved")
    for i = 1, TD.MAX_ALERTS do TD.SetAlert(s, i, "below", 5) end
    local ok, why = TD.SetAlert(s, 99999, "above", 5)
    eq(ok, false, "full"); eq(why, "full", "why")
    eq(TD.SetAlert(s, 1, "above", 10), true, "changing an alert you have is fine")
end)

H.done()
