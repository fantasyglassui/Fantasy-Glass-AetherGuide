-- 6.0 phase 06 (Wealth.lua, Spending.lua, GoldPlans.lua): wealth, the
-- liquidation advisor, where gold goes, the investment journal, the gold
-- goal planner, opportunity cost, farm comparison and the price calendar.
-- Run from the repo root: lua5.1 tests/advanced_economy_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PackData.lua", "ProfessionData.lua",
    "ProfessionMarket.lua", "AuctionPrices.lua", "MoneyTrend.lua", "Goals.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
for _, f in ipairs({ "Wealth.lua", "Spending.lua", "GoldPlans.lua" }) do assert(loadfile(f))("AetherGuide", {}) end
local W, SP, GP = Engine.Wealth, Engine.Spending, Engine.GoldPlans
print("AetherGuide advanced economy")

local prices = { [1] = { 500, 100 }, [2] = { nil, 40 }, [3] = { 9000, nil } }
local function price(id) local p = prices[id]; if p then return p[1], p[2] end end

test("wealth: gold, bags and bank at the better of auction and vendor", function()
    eq(W.Best(500, 100), 500, "auction pays more"); eq(W.Best(nil, 40), 40, "vendor only"); eq(W.Best(), nil, "nothing")
    local total, unknown, list = W.Worth({ [1] = 2, [2] = 5, [9] = 1 }, price)
    eq(total, 1200, "2 x 500 + 5 x 40"); eq(unknown, 1, "one kind without a price"); eq(list[1].id, 1, "dearest first")
    local s = W.Read({ money = 10000, bags = { [1] = 2 }, bank = { [3] = 1 }, bankAt = 5 }, price)
    eq(s.total, 10000 + 1000 + 9000, "all three"); eq(s.bank, 9000, "bank"); eq(s.hasBank, true, "bank seen")
    eq(W.Read({ money = 1, bags = {} }, price).hasBank, false, "bank never opened")
    local o = W.Others({ ["A-R"] = { realm = "R", faction = "Alliance" }, ["B-R"] = { realm = "R", faction = "Alliance", bags = { [1] = 1 } },
        ["C-X"] = { realm = "X", faction = "Alliance", bags = { [1] = 9 } } }, { ["B-R"] = { money = 300 } }, "A-R", price)
    eq(o.n, 1, "same realm only"); eq(o.money, 300, "their gold"); eq(o.goods, 500, "their bags")
end)

test("wealth: one record a day, capped, and the change over a week", function()
    local list = {}
    W.Note(list, 100, 1000, 500, 3); W.Note(list, 100, 1200, 600, 3)
    eq(#list, 1, "same day replaced"); eq(list[1].v, 1200, "latest")
    for d = 101, 110 do W.Note(list, d, 1000 + d, 0, 3) end
    eq(#list, 3, "capped"); eq(list[1].d, 108, "oldest dropped")
    local rec = { { d = 90, v = 100 }, { d = 103, v = 500 }, { d = 109, v = 800 } }
    eq(W.Change(rec, 110, 7, 1000), 500, "since day 103")
    eq(select(2, W.Change(rec, 110, 30, 1000)), 90, "the oldest when nothing is a month old")
    eq(W.Change({ { d = 110, v = 5 } }, 110, 7, 9), nil, "only today")
end)

test("liquidation: keep, vendor, auction or hold", function()
    eq((W.Advise({ keep = "a quest needs it", vendor = 5 })), "keep", "kept")
    eq((W.Advise({ quality = 0, vendor = 5, auction = 900 })), "vendor", "greys go to a vendor")
    eq((W.Advise({ n = 1, auction = 9000, vendor = 100 })), "auction", "auction pays far more")
    eq((W.Advise({ n = 1, auction = 110, vendor = 100 })), "vendor", "little more at auction")
    eq((W.Advise({ n = 1, auction = 300, vendor = 100 })), "vendor", "more, but too little for the trouble")
    eq((W.Advise({ n = 1, auction = 3000 })), "auction", "no vendor price")
    eq((W.Advise({})), "hold", "no price")
    local _, why = W.Advise({ n = 1, auction = 9000, vendor = 1, bestDay = 6, today = 2, dayGain = 0.2, risk = "few" })
    assert(why:find("Saturdays", 1, true) and why:find("check the price", 1, true), why)
    local plan = W.Plan({ [1] = { n = 20 }, [2] = { n = 3, quality = 0 }, [3] = { n = 1 }, [9] = { n = 1 } },
        { [3] = "one of your goals" }, price)
    eq(#plan.auction, 1, "auction"); eq(plan.auctionTotal, 10000, "20 x 500")
    eq(plan.vendorTotal, 120, "3 greys x 40"); eq(#plan.keep, 1, "kept"); eq(#plan.hold, 1, "no price")
    assert(W.PlanSummary(plan):find("1 at auction", 1, true))
end)

test("where gold goes: each change of money gets its category", function()
    local C = SP.Classify
    eq(select(2, C(-100, { merchant = true, repair = true })), "repairs", "repair at a merchant")
    eq(select(2, C(-100, { merchant = true })), "vendor", "a purchase")
    eq(select(2, C(-100, { trainer = true })), "training", "trainer")
    eq(select(2, C(-100, { auction = true, post = true })), "deposits", "a listing")
    eq(select(2, C(-100, { auction = true })), "auctions", "a buy or a bid")
    eq(select(2, C(-100, { taxi = true })), "flights", "flight master")
    eq(select(2, C(-30, { mail = true })), "mail", "postage")
    eq(select(2, C(-30, { bank = true })), "bank", "a bank slot")
    eq(select(2, C(-30, {})), "other", "anything else")
    eq(select(2, C(500, { mail = true, mailKind = "auction" })), "auctions", "an auction sale's mail")
    eq(select(2, C(500, { mail = true })), "mail", "other mail")
    eq(select(2, C(500, { quest = true, merchant = true })), "quests", "a quest reward")
    eq(select(2, C(500, { merchant = true })), "vendor", "a vendor sale")
    local days = {}
    SP.Add(days, 10, "spend", "repairs", -300, 2); SP.Add(days, 10, "spend", "repairs", -100, 2)
    SP.Add(days, 11, "earn", "loot", 50, 2); SP.Add(days, 12, "spend", "training", -900, 2)
    eq(#days, 2, "capped at two days"); eq(days[1].d, 11, "oldest dropped")
    local t = SP.Totals(days, 12, 7)
    eq(t.spent, 900, "spent"); eq(t.earned, 50, "earned"); eq(t.days, 2, "days")
    assert(SP.Shares(t.s, t.spent):find("training 100%", 1, true))
    eq(SP.DailySpend(days, 12, 30), 450, "per day with a record")
end)

test("where gold goes is recorded only when turned on", function()
    AetherGuideCharDB = {}
    SP:Money(-100, 86400 * 5)
    eq(AetherGuideCharDB.spending, nil, "off by default")
    Engine:SetSetting("recordSpending", true)
    SP.at.repair = 86400 * 5
    SP:Money(-100, 86400 * 5)
    eq(AetherGuideCharDB.spending[1].s.repairs, 100, "a repair")
    Engine:SetSetting("recordSpending", false)
end)

test("investment journal: auction mail once, and whether it paid off", function()
    local j = { list = {}, seen = {} }
    local buy = SP.FromInvoice({ kind = "buyer", name = "Iron Ore", bid = 1000, count = 10 }, 1)
    local sell = SP.FromInvoice({ kind = "seller", name = "Iron Ore", bid = 1600, cut = 80, deposit = 30, count = 10 }, 2)
    eq(sell.c, 1520, "after the cut"); eq(sell.back, 30, "deposit back")
    SP.Note(j, buy); SP.Note(j, sell); SP.Note(j, { t = 3, k = "dep", name = "Iron Ore", n = 10, c = 30 })
    SP.Note(j, { t = 4, k = "dep", name = "Iron Ore", n = 5, c = 20 })
    SP.Note(j, { t = 5, k = "buy", name = "Silk Cloth", n = 4, c = 400 })
    eq(SP.Note(j, { k = "buy", name = "" }), false, "no item")
    local pos = SP.Positions(j.list)
    eq(pos[1].name, "Silk Cloth", "newest first"); eq(pos[1].left, 4, "still held")
    local ore = pos[2]
    eq(ore.lost, 20, "one deposit not back"); eq(ore.result, 1520 - 1000 - 20, "sale less cost less lost deposit")
    local seen = {}
    seen[SP.Fingerprint("seller", "Iron Ore", "Bob", 1600, 7200)] = 1
    eq(SP.Seen(seen, "seller", "Iron Ore", "Bob", 1600, 7200 + 3500), true, "the same mail an hour later")
    eq(SP.Seen(seen, "seller", "Iron Ore", "Bob", 1700, 7200), false, "another sale")
    local capped = { list = {}, seen = {} }
    for i = 1, 5 do SP.Note(capped, { t = i, k = "buy", name = "x" .. i, c = 1 }, 3) end
    eq(#capped.list, 3, "capped"); eq(capped.list[1].name, "x3", "oldest dropped")
end)

test("farm comparison: loops, sessions and how sure each figure is", function()
    local worth = function(id) return ({ [1] = 100, [2] = 10 })[id] end
    local r = GP.LoopRow("loop1", { seconds = 3600, money = 2000, runs = 4, items = { [1] = 60, [2] = 200, [3] = 1 } }, worth,
        function(id) return id == 1 end)
    eq(r.perHour, 10000, "6000 + 2000 + 2000 an hour"); eq(r.unknown, 1, "one without a price")
    eq(r.top, 1, "the item that brings most"); eq(r.riskyShare, 0.6, "risky share")
    local s = GP.SessionRows({ { name = "Wool", minutes = 30, perHour = 6000 }, { name = "Wool", minutes = 90, perHour = 10000 },
        { name = "Ore", minutes = 10, perHour = 1 } })
    eq(#s, 2, "grouped by name"); eq(s[1].perHour, 9000, "weighted by time"); eq(s[1].runs, 2, "two sessions")
    eq(GP.Sureness({ minutes = 100 }), "good"); eq(GP.Sureness({ minutes = 40 }), "fair"); eq(GP.Sureness({ minutes = 5 }), "rough")
    eq(select(2, GP.Sureness(r)), true, "prices swing")
    local list = GP.Compare({ r, s[1], s[2] })
    eq(list[1].id, "loop1", "best first"); eq(list[2].ofBest, 0.9, "share of the best")
    local opp = GP.Opportunity(list)
    eq(opp[1].loss, 0, "best costs nothing"); eq(opp[2].loss, 1000, "an hour on Wool")
end)

test("opportunity cost: farm an item or buy it", function()
    local res = GP.FarmOrBuy({ count = 20, rate = 40, loopPerHour = 5000, each = 50, alt = 10000, buy = 300 })
    eq(res.hours, 0.5, "half an hour")
    eq(res.farmCost, 0.5 * (10000 - 3000), "the alternative less the loop's other loot")
    eq(res.verdict, "farm", "cheaper than 6000 to buy")
    eq(GP.FarmOrBuy({ count = 20, rate = 40, loopPerHour = 2000, each = 50, alt = 30000, buy = 100 }).verdict, "buy")
    local loop, rate = GP.BestSource({ a = { seconds = 1800, items = { [5] = 10 } }, b = { seconds = 3600, items = { [5] = 30 } },
        c = { seconds = 60, items = { [5] = 50 } } }, 5, 600)
    eq(loop, "b", "most an hour, enough time"); eq(rate, 30, "30 an hour")
end)

test("gold goal: sell first, then hours at your best farm", function()
    local p = GP.GoalPlan({ target = 100000, money = 40000, sell = 10000, best = { perHour = 25000 } })
    eq(p.left, 60000, "to go"); eq(p.sell, 10000, "from selling"); eq(p.hours, 2, "50000 at 25000 an hour")
    local d = GP.GoalPlan({ target = 100000, money = 40000, best = { perHour = 10000 }, daily = 1000, days = 5 })
    eq(d.spendMore, 5000, "spending over five days"); eq(d.hours, 6.5, "65000 at 10000"); eq(d.perDay, 1.3, "a day")
    eq(GP.GoalPlan({ target = 10, money = 20 }).done, true, "reached")
    eq(GP.GoalPlan({ target = 100, money = 0 }).hours, nil, "nothing measured")
end)

test("price calendar: weekdays against each item's own average", function()
    -- Day 3 is a Sunday (weekday 0). Item a: dear on Sundays.
    local a, b = {}, {}
    for week = 0, 2 do
        for wd = 0, 3 do
            local day = 3 + week * 7 + wd
            a[#a + 1] = { day, wd == 0 and 150 or 100 }
            b[#b + 1] = { day, wd == 3 and 80 or 100 }
        end
    end
    local idx, used = GP.WeekdayIndex({ a, b, { { 3, 5 } } })
    eq(used, 2, "the thin item is left out")
    local hi, lo = GP.HighLow(idx)
    eq(hi, 0, "Sunday is dear"); eq(lo, 3, "Wednesday is cheap")
    assert(idx[0].idx > 0.1 and idx[3].idx < 0, "signs")
    eq(idx[5], nil, "no Friday scans")
end)

test("economic calendar: the coming days with prices, your habits and world events (6.0 final #7)", function()
    -- Day 3 is a Sunday. Spending on two Sundays and one Monday.
    local habits = GP.SpendByWeekday({ { d = 3, s = { repairs = 100 }, e = { loot = 300 } },
        { d = 4, s = { repairs = 999 } }, { d = 10, s = { training = 300 }, e = { quests = 100 } } })
    eq(habits[0].spend, 200, "Sundays: 200 a day on average"); eq(habits[0].earn, 200, "and 200 in")
    eq(habits[1], nil, "one Monday isn't a habit")
    local index = { [0] = { idx = 0.08, n = 4 }, [3] = { idx = -0.05, n = 3 }, [4] = { idx = 0.01, n = 1 } }
    local ev = { { title = "Darkmoon Faire", start = 17 * 86400 + 3600, finish = 23 * 86400 + 600 },
        { title = "Long Event", start = 0, finish = 400 * 86400 }, { title = "Over", start = 0, finish = 86400 } }
    local week = GP.WeekAhead({ today = 17, n = 7, index = index, habits = habits, events = ev })
    eq(#week, 7, "seven days"); eq(week[1].weekday, 0, "day 17 is a Sunday")
    eq(week[1].price.tag, "sell", "Sunday: a day to sell"); eq(week[4].price.tag, "buy", "Wednesday: a day to buy")
    eq(week[5].price, nil, "Thursday has too few scans")
    eq(week[1].habit.spend, 200, "Sunday's habit")
    eq(#week[1].events, 2, "two events on Sunday"); eq(week[1].events[1].title, "Darkmoon Faire", "sorted")
    eq(week[1].events[1].kind, "starts", "the faire starts"); eq(week[1].events[2].kind, "on", "the long one runs")
    eq(week[7].events[1].kind, "ends", "the faire ends on day 23")
    local line = GP.DayLine(week[1], "Today")
    eq(line, "Today: prices +8%, a day to sell; you usually spend 2s 0c and take in 2s 0c; Darkmoon Faire starts; Long Event on",
        "the day's line")
    eq(GP.DayLine({ weekday = 2, events = {} }, "Tuesday"), "Tuesday: nothing known yet", "nothing known")
    -- Live: the command and the dashboard tip run without scans or events.
    local said = {}
    local p = print
    print = function(t) said[#said + 1] = tostring(t) end
    local ok, err = pcall(Engine.slashCommands.pricecal.fn, "week")
    print = p
    assert(ok, err)
    eq(#GP:WeekLines(), 7, "seven lines")
    assert(table.concat(said, "\n"):find("Today", 1, true), table.concat(said, "\n"))
end)

test("the goals list and the dashboard use the planner", function()
    AetherGuideCharDB = { goals = { { kind = "gold", target = 50000 } } }
    local text = Engine.Goals.Next(AetherGuideCharDB.goals[1], AetherGuideCharDB.goals)
    eq(type(text), "string", "a next step")
    eq(type(GP.HomeItems()), "table", "the dashboard row")
    local items = GP.TipLines({ "a" })
    eq(items[1].text, "a", "tooltip lines")
end)

H.done()
