-- 9.0 work order 22, economy accounting and planning (9191-9200), Accounting.lua
-- with its hooks into TradingDesk.lua, Wealth.lua and GoldPlanner.lua: the cost
-- ledger and its method, the unmatched inbox, the fee table, price sources,
-- outlier review, a project's cash flow, valuation methods, the gold reserve,
-- uncertainty ranges and the checked export.
-- Run from the repo root: lua5.1 tests/economy_accounting_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua",
    "VendorStock.lua", "GoldPlanner.lua", "CraftProfit.lua", "ProfessionData.lua", "ProfessionMarket.lua", "ProfessionAlts.lua",
    "CraftQueue.lua", "RecipeSources.lua", "ProfessionPlan.lua", "MoneyTrend.lua", "Ascension.lua", "Goals.lua", "Wealth.lua",
    "Spending.lua", "GoldPlans.lua", "Workshop.lua", "CraftProjects.lua", "RecipeCollection.lua", "ProfessionLedger.lua",
    "MarketIntel.lua", "TradingDesk.lua", "Accounting.lua", "HistoryBounds.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local AC, TD, AP, SP = E.Accounting, E.TradingDesk, E.AuctionPrices, E.Spending
print("AetherGuide economy accounting and planning")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
GetRealmName = function() return "Test" end
GetItemCount = function() return 0 end
local money = 1000000
GetMoney = function() return money end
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
local function near(a, b, what) assert(math.abs((a or -1e9) - b) < 0.01, ("%s: %s vs %s"):format(what, tostring(a), tostring(b))) end

local DAY = 86400
local today = AP.Today()
AP.house = "Alliance"

-- Mixed purchases: 10 at 1s, then 30 at 3s, then 20 sold, then 10 more at 5s.
local function Mixed()
    return {
        { t = 1000, k = "buy", name = "Linen Cloth", n = 10, c = 1000 },
        { t = 2000, k = "buy", name = "Linen Cloth", n = 30, c = 9000 },
        { t = 3000, k = "sell", name = "Linen Cloth", n = 20, c = 8000 },
        { t = 4000, k = "buy", name = "Linen Cloth", n = 10, c = 5000 },
    }
end

test("9191: the cost ledger weighs mixed buys and says which method it used", function()
    local avg = AC.CostLedger(Mixed(), "average")["Linen Cloth"]
    eq(avg.method, "average", "method is exposed")
    eq(avg.bought, 50, "all buys counted"); eq(avg.buys, 3, "three buys")
    near(avg.cogs, 5000, "20 sold at the average of 250c (10000c / 40)")
    eq(avg.held, 30, "held")
    near(avg.cost, 10000, "20 left at 250c plus 10 at 500c")
    near(avg.unit, 10000 / 30, "weighted unit cost")
    local fifo = AC.CostLedger(Mixed(), "fifo")["Linen Cloth"]
    eq(fifo.method, "fifo", "fifo exposed")
    near(fifo.cogs, 1000 + 10 * 300, "the 10 at 1s, then 10 of the 3s ones")
    near(fifo.cost, 20 * 300 + 5000, "what's left: 20 at 3s and 10 at 5s")
    eq(AC.CostLedger(Mixed(), "banana")["Linen Cloth"].method, "average", "an unknown method falls back")
    -- The desk's cost of an item now comes from the ledger.
    E:SetSetting("recordTrades", true)
    AetherGuideCharDB.investments = { list = Mixed(), seen = {} }
    AetherGuideDB.auctionPrices = nil
    AP:Record(2589, "Linen Cloth", 400, "Alliance", today)
    local cost, from, method = TD:CostOf(2589, "Linen Cloth")
    near(cost, 10000 / 30, "the desk uses your held cost"); eq(from, "ledger", "and says so"); eq(method, "average", "by your method")
    has(Market("costs method fifo"), "first bought, first sold")
    eq(AC.Method(), "fifo", "method saved")
    near((TD:CostOf(2589, "Linen Cloth")), (20 * 300 + 5000) / 30, "the desk follows the method")
    has(Market("costs Linen Cloth"), "Holding 30")
    AC.Store().method = nil
end)

test("9192: sales and deposits with nothing behind them wait in the inbox until answered", function()
    local list = {
        { t = 100, k = "buy", name = "Copper Ore", n = 5, c = 500 },
        { t = 200, k = "sell", name = "Copper Ore", n = 8, c = 1600 },
        { t = 300, k = "dep", name = "Silk Cloth", n = 1, c = 60 },
        { t = 400, k = "sell", name = "Peacebloom", n = 3, c = 300 },
    }
    local store = { resolved = {} }
    local rows = AC.Inbox(list, store.resolved)
    eq(#rows, 3, "three unmatched")
    eq(rows[1].kind, "sale"); eq(rows[1].n, 3, "only the 3 Copper Ore with no buy"); near(rows[1].amount, 600, "their share")
    eq(rows[2].kind, "deposit"); eq(rows[2].name, "Silk Cloth")
    eq(rows[3].name, "Peacebloom")
    assert(AC.Resolve(store, rows[3], "looted", nil, 10), "answered")
    assert(AC.Resolve(store, rows[1], "cost", 150, 10), "a cost answer")
    eq(select(2, AC.Resolve(store, rows[2], "cost", nil)), "cost", "a cost answer needs a price")
    rows = AC.Inbox(list, store.resolved)
    eq(#rows, 1, "only the deposit is left"); eq(rows[1].kind, "deposit")
    -- A cost answer turns into a buy in the ledger, so the sale is matched.
    local x = AC.CostLedger(list, "fifo", store.resolved)["Copper Ore"]
    eq(x.unmatched, 0, "matched"); near(x.cogs, 500 + 3 * 150, "the answered cost is used")
    for i = 1, AC.MAX_RESOLVED + 5 do store.resolved["k" .. i] = { how = "made", at = i } end
    AC.Cap(store.resolved, AC.MAX_RESOLVED)
    local n = 0
    for _ in pairs(store.resolved) do n = n + 1 end
    eq(n, AC.MAX_RESOLVED, "answers are capped")
    -- The command lists and answers rows.
    AetherGuideCharDB.investments = { list = list, seen = {} }
    AC.Store().resolved = {}
    local out = Market("inbox")
    has(out, "1. "); has(out, "Copper Ore"); has(out, "never bought or sold")
    has(Market("inbox 1 made"), "you made it")
    assert(not Market("inbox"):find("Copper Ore", 1, true), "answered rows leave the inbox")
end)

test("9193: the fee table compares what you keep under each cut and deposit", function()
    local rows = AC.FeeTable({ price = 10000, cost = 6000, stack = 1, listings = { 1, 3 },
        cuts = { { label = "faction", cut = 0.05, documented = true }, { label = "neutral", cut = 0.15, documented = true } },
        deposits = { { label = "none", amount = 0, assumed = true }, { label = "seen", amount = 200 } } })
    eq(#rows, 4, "every cut against every deposit")
    near(rows[1].nets[1], 9500, "5% cut, no deposit"); near(rows[1].profits[1], 3500, "profit")
    near(rows[2].nets[1], 9300, "5% and a 2s deposit"); near(rows[2].nets[3], 8900, "three listings lose three deposits")
    near(rows[3].nets[1], 8500, "15%"); near(rows[4].nets[3], 7900, "15% and three deposits")
    eq(rows[3].documented, true, "documented cut marked"); eq(rows[1].assumed, true, "an assumed deposit marked")
    local back = AC.FeeTable({ price = 10000, listings = { 3 }, depositBack = true, cuts = { { label = "f", cut = 0.05 } },
        deposits = { { label = "d", amount = 200 } } })
    near(back[1].nets[3], 9100, "a deposit coming back with the sale: only the two that didn't sell count")
    eq(#AC.FeeTable({ price = 0, cuts = { { cut = 0 } }, deposits = { { amount = 0 } } }), 0, "no price, no table")
    AetherGuideDB.auctionPrices = nil
    for d = 4, 0, -1 do AP:Record(2589, "Linen Cloth", 1000 + d * 10, "Alliance", today - d) end
    local out = Market("feetable Linen Cloth cost 5s")
    has(out, "a neutral house, 15% cut"); has(out, "isn't documented")
end)

test("9194: price sources give dates, realm, house and how many days back each valuation", function()
    AetherGuideDB.auctionPrices = nil
    AP:Record(2589, "Linen Cloth", 120, "Alliance", today - 20)
    AP:Record(2589, "Linen Cloth", 110, "Alliance", today - 3)
    AP:Record(2589, "Linen Cloth", 100, "Alliance", today)
    AP:Record(2589, "Linen Cloth", 300, "Neutral", today - 1)
    local rows = AC.Provenance(AP:Book(), 2589, today, "Test", {})
    eq(#rows, 2, "two houses")
    local a = rows[1]
    eq(a.house, "Alliance"); eq(a.realm, "Test", "realm context")
    eq(a.days, 3, "sample count"); eq(a.recent, 2, "in the fresh window")
    eq(a.first, today - 20, "first observation"); eq(a.last, today, "newest"); eq(a.price, 100); eq(a.age, 0)
    eq(rows[2].house, "Neutral")
    local review = { [AC.ReviewKey("Alliance", 2589, today)] = { state = "exclude", at = 1 } }
    local b = AC.Provenance(AP:Book(), 2589, today, "Test", review)[1]
    eq(b.days, 2, "an excluded day is not a sample"); eq(b.excluded, 1, "and is counted apart"); eq(b.last, today - 3)
    local out = Market("source Linen Cloth")
    has(out, "Test, Alliance house: your scans on 3 days"); has(out, AC.DayText(today - 20))
end)

test("9195: outliers are flagged for review, never dropped until you exclude them", function()
    AetherGuideDB.auctionPrices = nil
    AetherGuideDB.tradeDesk = nil
    for d = 5, 1, -1 do AP:Record(2592, "Wool Cloth", 1000, "Alliance", today - d) end
    AP:Record(2592, "Wool Cloth", 9000, "Alliance", today)
    local book = AP:Book()
    local rows = AC.Outliers(book, {})
    eq(#rows, 1, "one odd day"); eq(rows[1].day, today); eq(rows[1].state, "flagged", "not reviewed")
    -- Flagged but not reviewed: still in the range.
    eq(TD:RangeOf(2592).high, 9000, "a flagged day still counts")
    local store = AC.Store()
    assert(AC.Review(store, rows[1], "exclude"), "excluded")
    eq(TD:RangeOf(2592).high, 1000, "excluded now: left out of the range")
    eq(#AP:History(2592), 6, "the scan itself is kept")
    eq(AC.Outliers(book, store.review)[1].state, "exclude", "and still listed with your decision")
    has(Market("range Wool Cloth"), "1 days you excluded as outliers are left out")
    has(Market("outliers keep 1"), "counts as a real price")
    eq(TD:RangeOf(2592).high, 9000, "kept: back in")
    has(Market("outliers"), "kept by you")
    has(Market("outliers reset"), "every day counts again")
end)

test("9196: a project's cash flow keeps cash apart from estimates, sales optional", function()
    local res = AC.CashFlow({ cash = 50000, reserve = 30000,
        buys = { { id = 1, count = 10, each = 1000 }, { id = 2, count = 2 } },
        crafts = { { id = 3, times = 2 } }, sales = { { id = 3, count = 2, each = 20000 } } })
    eq(res.rows[1].kind, "cash"); eq(res.rows[1].estimate, false, "cash is cash")
    eq(res.rows[2].kind, "expense"); eq(res.rows[2].estimate, true, "an expense from scans is an estimate")
    eq(res.rows[3].unknown, true, "a material with no price is unknown, not zero")
    eq(res.rows[4].kind, "craft"); eq(res.rows[5].kind, "sale"); eq(res.rows[5].optional, true, "sales are optional")
    eq(res.spend, 10000); eq(res.unknown, 1)
    eq(res.cashAfter, 40000, "cash after the known costs"); eq(res.withSales, 80000, "and if both sell")
    eq(res.belowReserve, nil, "above the reserve")
    eq(AC.CashFlow({ cash = 35000, reserve = 30000, buys = { { id = 1, count = 10, each = 1000 } } }).belowReserve, 5000, "under it")
    for i = 1, 4 do assert(res.rows[i].phase <= res.rows[i + 1].phase, "phases in order") end
end)

test("9197: valuation compares cost basis, observed median and conservative sale", function()
    local ranges = { [1] = { n = 5, low = 80, q1 = 90, median = 100, q3 = 110, high = 120, latest = 95 }, [2] = { n = 1, low = 50, median = 50, high = 50, latest = 50 } }
    local val = AC.Valuations({ { id = 1, name = "A", n = 10 }, { id = 2, name = "B", n = 2 }, { id = 3, name = "C", n = 1 } }, {
        cut = 0.1, range = function(id) return ranges[id] end,
        vendor = function(id) return id == 3 and 7 or nil end,
        cost = function(name) return name == "A" and 60 or nil end })
    eq(val.cost.total, 600, "only A has a cost"); eq(val.cost.unvalued, 2)
    eq(val.median.total, 10 * 100 + 2 * 50, "median of what you saw"); eq(val.median.unvalued, 1)
    near(val.liquidation.total, 10 * 90 * 0.9 + 2 * 50 * 0.9 + 7, "low quarter after the cut, a merchant's price for C")
    eq(val.liquidation.valued, 3)
    -- The command switches which one leads.
    E.Wealth.Holding = function() return { [2589] = 4 } end
    AetherGuideDB.auctionPrices = nil
    for d = 4, 0, -1 do AP:Record(2589, "Linen Cloth", 100, "Alliance", today - d) end
    local out = Market("value median")
    has(out, "observed median"); eq(AC.Store().valuation, "median", "your choice is kept")
    assert(out:find("observed median") < out:find("conservative sale"), "the chosen method first")
end)

test("9198: a gold reserve warns when a purchase would dip under it", function()
    local c = AC.CheckPurchase(100000, 60000, 50000)
    eq(c.ok, false); eq(c.spendable, 40000); eq(c.over, 10000)
    eq(AC.CheckPurchase(100000, 60000, 30000).ok, true)
    eq(AC.ReserveWarning(50000, 100000), nil, "no reserve set: no warning")
    has(Market("reserve 6g"), "Your gold reserve: 6g")
    money = 100000
    assert(AC.ReserveWarning(50000):find("under your", 1, true), "warned")
    eq(AC.ReserveWarning(30000), nil, "within it")
    has(Market("reserve check 5g"), "under your reserve")
    -- /ag spend says it too.
    local out = Capture(function() E.slashCommands.spend.fn("") end)
    has(out, "in reserve")
    has(Market("reserve off"), "No gold reserve")
    eq(AC.Reserve(), nil)
    money = 1000000
end)

test("9199: uncertainty ranges widen for few or swinging days and count missing prices", function()
    local steady = AC.Interval({ n = 8, low = 50, q1 = 90, median = 100, q3 = 110, high = 200, latest = 100 })
    eq(steady.lo, 90); eq(steady.hi, 110); eq(#steady.why, 0, "enough steady days: the middle half")
    local few = AC.Interval({ n = 3, low = 50, q1 = 90, median = 100, q3 = 110, high = 200, latest = 100 })
    eq(few.lo, 50); eq(few.hi, 200); eq(few.why[1], "few", "few days: the whole spread")
    eq(AC.Interval({ n = 8, low = 50, q1 = 90, median = 100, q3 = 110, high = 200 }, { swings = true }).lo, 50, "swinging: wide")
    local once = AC.Interval({ n = 1, low = 70, high = 70, latest = 70 })
    eq(once.why[1], "once", "one day is labelled")
    eq(AC.Interval(nil), nil, "no price: no range, never a zero")
    local cost = AC.SumIntervals({ { { lo = 10, hi = 20, mid = 15 }, 2 }, { nil, 1 } })
    eq(cost.lo, 20); eq(cost.hi, 40); eq(cost.unknown, 1, "a material with no price is counted")
    local p = AC.ProfitInterval({ lo = 100, hi = 200, mid = 150 }, cost, 0.05)
    near(p.lo, 95 - 40, "worst sale against dearest cost"); near(p.hi, 190 - 20, "best against cheapest")
    eq(p.incomplete, true, "incomplete costs are said")
    AetherGuideDB.auctionPrices = nil
    AP:Record(2589, "Linen Cloth", 100, "Alliance", today - 1)
    AP:Record(2589, "Linen Cloth", 200, "Alliance", today)
    has(Market("uncertainty Linen Cloth"), "plausibly 1s 0c to 2s 0c")
end)

test("9200: the export is bounded and its totals match the gold report", function()
    local list = {}
    for i = 1, 12 do
        list[#list + 1] = { t = (today - 40 + i * 3) * DAY, k = (i % 3 == 0) and "sell" or (i % 3 == 1) and "buy" or "dep",
            name = (i % 2 == 0) and "Linen Cloth" or "Thorium, \"raw\"", n = i, c = i * 100 }
    end
    local text, written, cut = AC.Export(list, today, 30)
    local rep = TD.Report({ journal = list, today = today, span = 30 })
    local ok, sums, diffs = AC.Verify(text, rep.trades)
    assert(ok, "verified: " .. table.concat(diffs, ","))
    eq(cut, false); eq(written.spentBuying, rep.trades.spentBuying, "buys match"); eq(written.income, rep.trades.income, "sales match")
    eq(written.deposits, rep.trades.deposits, "deposits match")
    eq(sums.n, written.n, "every line read back")
    assert(text:find("\"Thorium, \"\"raw\"\"\"", 1, true), "names with commas and quotes are quoted")
    -- A tampered line is caught.
    local bad = text:gsub("\n(%d%d%d%d%-%d%d%-%d%d,buy,[^\n]-,)(%d+)\n", function(a, b) return "\n" .. a .. (tonumber(b) + 1) .. "\n" end, 1)
    assert(not AC.Verify(bad, rep.trades), "a changed line no longer adds up")
    local _, _, cut2 = AC.Export(list, today, nil, 5)
    eq(cut2, true, "bounded: only the newest fit")
    local text5 = AC.Export(list, today, nil, 5)
    local lines = 0
    for _ in text5:gmatch("[^\n]+") do lines = lines + 1 end
    eq(lines, 7, "head, five entries and the totals")
    AetherGuideCharDB.investments = { list = list, seen = {} }
    local copied
    E.OpenCopyText = function(_, t) copied = t end
    has(Market("export"), "the totals match your gold report")
    assert(copied and copied:find(AC.EXPORT_HEAD, 1, true), "the text is offered to copy")
end)

test("saved accounting data is capped and has its rules", function()
    local HB = E.HistoryBounds
    local found = {}
    for _, r in ipairs(HB.RULES) do found[r.path] = r end
    eq(found["tradeDesk.resolved"].cap, AC.MAX_RESOLVED); eq(found["tradeDesk.review"].cap, AC.MAX_REVIEW)
    local store = { review = {} }
    for i = 1, AC.MAX_REVIEW + 3 do AC.Review(store, { key = "k" .. i }, "keep", i) end
    local n = 0
    for _ in pairs(store.review) do n = n + 1 end
    eq(n, AC.MAX_REVIEW, "outlier decisions capped")
    assert(store.review["k" .. (AC.MAX_REVIEW + 3)] and not store.review.k1, "the oldest go first")
end)

H.done()
