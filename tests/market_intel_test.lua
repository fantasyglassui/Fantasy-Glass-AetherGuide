-- 7.0 phase 07, market intelligence (MarketIntel.lua) and the price rating
-- every price line uses (AuctionPrices.lua, 7064).
-- Run from the repo root: lua5.1 tests/market_intel_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Alts.lua", "PackData.lua", "AuctionPrices.lua",
    "VendorStock.lua", "CraftProfit.lua", "ProfessionData.lua", "ProfessionMarket.lua", "ProfessionAlts.lua", "CraftQueue.lua",
    "RecipeSources.lua", "ProfessionPlan.lua", "MoneyTrend.lua", "Ascension.lua", "Goals.lua", "Wealth.lua", "Spending.lua",
    "GoldPlans.lua", "Workshop.lua", "CraftProjects.lua", "RecipeCollection.lua", "ProfessionLedger.lua", "MarketIntel.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local MI, AP, CP, WS = E.MarketIntel, E.AuctionPrices, E.CraftProfit, E.Workshop
print("AetherGuide market intelligence")

AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
GetRealmName = function() return "Test" end
local bags = {}
GetItemCount = function(id) return bags[id] or 0 end
local printed = {}
local realPrint = print
local function Capture(fn)
    printed = {}
    print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end printed[#printed + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
    return table.concat(printed, "\n")
end
local function Slash(word, rest) return Capture(function() E.slashCommands[word].fn(rest or "") end) end

local today = AP.Today()

test("7064: a price is rated by how new it is and on how many days it was seen", function()
    eq(AP.Rate(0, 1).level, "low", "seen once today: rough")
    eq(AP.Rate(0, 3).level, "medium", "three days of scans: fair")
    eq(AP.Rate(0, 5).level, "high", "five days, fresh: sure")
    eq(AP.Rate(9, 5).level, "medium", "five days but nine days old: fair")
    eq(AP.Rate(13, 5).level, "low", "almost too old: rough")
    eq(AP.Rate(20, 9).level, "none", "too old to use")
    eq(AP.Rate(0, 5, true).level, "medium", "a price that swings is less sure")
    assert(AP.Rate(0, 4).score > AP.Rate(0, 2).score, "more scans, more sure")
    assert(AP.Rate(1, 4).score > AP.Rate(6, 4).score, "newer, more sure")
    eq(AP.Weakest({ AP.Rate(0, 5), AP.Rate(0, 1), AP.Rate(0, 3) }).level, "low", "a sum is as sure as its weakest part")
    eq(AP.Weakest({}), nil, "nothing to rate")
    eq(AP.ConfidenceText(AP.Rate(0, 1)), "rough (seen once, newest today)", "text")
    eq(AP.ConfidenceText(AP.Rate(3, 3)), "fair (3 days of scans, newest 3 days old)", "text with days")
    eq(AP.ConfidenceText(AP.RateVendor()), "merchant price", "a merchant's price")
end)

test("7064: the rating reads the history: fresh scans counted, old ones not", function()
    AP.house = "Alliance"
    for i = 30, 26, -1 do AP:Record(4306, "Silk Cloth", 100, "Alliance", today - i) end  -- old scans
    AP:Record(4306, "Silk Cloth", 100, "Alliance", today - 1)
    AP:Record(4306, "Silk Cloth", 100, "Alliance", today)
    local r = AP:Confidence(4306, "Alliance")
    eq(r.scans, 2, "only the last 14 days count"); eq(r.days, 0, "today"); eq(r.level, "medium", "fair")
    eq(AP:Confidence(999999, "Alliance"), nil, "no scan, no rating")
    eq(E.PriceConfidence(4306, "Alliance").level, "medium", "the shared entry point")
end)

test("7064: the price lines say how sure they are, and the setting turns it off", function()
    local line = AP:ItemLines(4306)[1]
    assert(line:find("fair (2 days of scans", 1, true), line)
    E:SetSetting("priceConfidence", false)
    eq(AP.ConfidenceNote(AP.Rate(0, 5)), "", "off: no note")
    assert(not AP:ItemLines(4306)[1]:find("fair", 1, true), "off in the item lines too")
    E:SetSetting("priceConfidence", true)
    eq(AP.ConfidenceNote(AP.Rate(0, 5), true), " - sure", "short note")
end)

-- A bolt (4305) from 4 silk (4306) sells at auction; silk from your scans.
for d = 4, 0, -1 do
    AP:Record(4305, "Bolt of Silk Cloth", 1000, "Alliance", today - d)
    AP:Record(4306, "Silk Cloth", 100, "Alliance", today - d)
end
AetherGuideDB.craftRecipes = { Tailoring = { [4305] = { name = "Bolt of Silk Cloth", made = 1, r = { [4306] = 4 } },
    [4310] = { name = "Loser", made = 1, r = { [4306] = 20 } } } }
AP:Record(4310, "Loser", 500, "Alliance", today)

test("7064: crafts, make-or-buy and costs carry the same rating", function()
    local rows = CP:List()
    eq(rows[1].id, 4305, "the bolt sells at a profit")
    eq(rows[1].conf.level, "high", "five fresh days each: sure")
    local out = Slash("crafts")
    assert(out:find(" - sure", 1, true), out)
    eq(CP.CostConfidence(4306).level, "high", "material cost rated")
    AetherGuideDB.vendorPrices = { [2321] = 100 }
    eq(CP.CostConfidence(2321).vendor, true, "a merchant price is sure")
    local mob = { make = 400, buy = 1000, kind = "auction", age = 0, confirmed = true }
    local lines = WS.MakeOrBuyLines(4305, 1, mob)
    assert(lines[2]:find("at the auction house", 1, true) and lines[2]:find("sure", 1, true), lines[2])
end)

test("7061: the balance sheet adds gold, goods, set-aside, open buys, professions and alts", function()
    local worth = function(id) return ({ [1] = 100, [2] = 50 })[id] end
    local sh = MI.Sheet({ snap = { money = 1000, bags = 600, bank = 400, hasBank = true, unknown = 1 }, worth = worth,
        reserved = { [1] = { n = 3 }, [9] = { n = 5 } },
        positions = { { left = 2, cost = 80, id = 2 }, { left = 0, cost = 10, id = 1 }, { left = 1, cost = 30 } },
        professions = { Tailoring = { spent = 500, earned = 200 } }, others = { n = 1, money = 300, goods = 100 } })
    eq(sh.goods, 1000, "bags and bank"); eq(sh.setAside, 300, "3 x 100 set aside, unpriced left out"); eq(sh.free, 700, "free")
    eq(sh.invest.n, 3, "three left"); eq(sh.invest.cost, 110, "what they cost"); eq(sh.invest.worth, 100, "worth now")
    eq(sh.invest.unknown, 1, "one without a price"); eq(sh.prof.spent, 500, "profession spend")
    eq(sh.total, 1000 + 1000 + 300 + 100, "gold, goods and alts")
    local lines = MI.SheetLines(sh, "How sure")
    assert(#lines >= 6, "a line each")
    eq(MI.Sheet({ snap = { money = 5, bags = 10, bank = 0 }, worth = worth, reserved = { [1] = { n = 9 } } }).setAside, 10, "never more than you hold")
    local out = Slash("wealth", "sheet")
    assert(out:find("balance sheet", 1, true), out)
end)

test("7062: the craft record is off until turned on, capped, and read from the game's text", function()
    local id, n = MI.ParseCreated("You create: |cffffffff|Hitem:4305::::|h[Bolt of Silk Cloth]|h|rx3.")
    eq(id, 4305, "item"); eq(n, 3, "count")
    eq(select(2, MI.ParseCreated("You create: |cffffffff|Hitem:4305::::|h[Bolt of Silk Cloth]|h|r.")), 1, "one")
    eq(MI.ParseCreated("You receive loot: [Linen Cloth]."), nil, "not a craft")
    MI:OnLoot("You create: |cffffffff|Hitem:4305::::|h[Bolt of Silk Cloth]|h|r.")
    eq(AetherGuideCharDB.craftLog, nil, "off: nothing noted")
    E:SetSetting("recordCrafts", true)
    MI:OnLoot("You create: |cffffffff|Hitem:4305::::|h[Bolt of Silk Cloth]|h|rx2.")
    local e = AetherGuideCharDB.craftLog.items[4305]
    eq(e.n, 2, "noted"); eq(e.priced, 2, "priced"); eq(e.cost, 800, "4 silk at 100c each, twice")
    local log = { items = {} }
    for i = 1, 5 do MI.NoteCraft(log, i, 1, nil, nil, i, 3) end
    local count = 0
    for _ in pairs(log.items) do count = count + 1 end
    eq(count, 3, "capped"); eq(log.items[1], nil, "oldest dropped")
    eq(MI.NoteCraft(log, nil, 1), false, "no item")
    local out = Slash("crafts", "portfolio")
    assert(out:find("Tailoring: 2 recipes known, 2 priced, 1 sell", 1, true), out)
    assert(out:find("You made 2 items", 1, true), out)
    Slash("crafts", "portfolio clear")
    eq(AetherGuideCharDB.craftLog, nil, "cleared")
    E:SetSetting("recordCrafts", false)
end)

test("7062: the portfolio rates every recipe, profit or loss", function()
    local p = MI.Portfolio({ T = { [1] = { made = 2, r = { [10] = 1 } }, [2] = { r = { [10] = 5 } }, [3] = { r = { [11] = 1 } } } },
        function(id) return ({ [1] = 50, [2] = 100 })[id] end, function(id) return ({ [10] = 30 })[id] end)
    eq(p.T.known, 3, "known"); eq(p.T.priced, 2, "one has a material without a price")
    eq(p.T.profitable, 1, "one profitable"); eq(p.T.rows[1].profit, 70, "2 x 50 - 30"); eq(p.T.rows[2].profit, -50, "a loss")
    local s = MI.LogSum({ items = { [1] = { n = 3, value = 30, cost = 10, priced = 3, first = 5 }, [2] = { n = 1, first = 2 } } })
    eq(s.n, 4, "made"); eq(s.top.id, 1, "made most"); eq(s.since, 2, "since")
end)

test("7063 and 7067: needs from several activities add up against your bags", function()
    local rows, tot = MI.Needs({ { why = "goal", items = { [1] = 10, [2] = 2 } }, { why = "project", items = { [1] = 5 } },
        { why = "goal", items = { [3] = 1 } } }, function(id) return ({ [1] = 4, [2] = 9 })[id] or 0 end,
        function(id) if id == 1 then return 10, AP.Rate(0, 1) end end)
    eq(rows[1].id, 1, "short and dearest first"); eq(rows[1].need, 15, "added up"); eq(rows[1].short, 11, "less what you hold")
    eq(rows[1].cost, 110, "costed"); eq(#rows[1].why, 2, "both reasons"); eq(tot.unknown, 1, "item 3 has no price")
    eq(tot.short, 2, "two short"); eq(rows[3].short, 0, "item 2 covered")
    assert(MI.RowLine(rows[1]):find("rough", 1, true), "the row says how sure its cost is")
end)

test("7063: a crafting skill goal is planned to the goal, not just the next milestone", function()
    local PP = E.ProfessionPlan
    local recipes = { [1] = { profession = "First Aid", from = 1, to = 200, reagents = { { 2589, 1 } } } }
    local list, target = PP:ShoppingList("First Aid", 10, function() return 0 end, recipes, nil, 100)
    eq(target, 100, "the goal"); eq(list[1].need, 90, "one linen a point")
    local _, t2 = PP:ShoppingList("First Aid", 10, function() return 0 end, recipes)
    eq(t2, 75, "without a goal: the next milestone")
    local out = Slash("market", "materials")
    assert(out:find("No goal needs materials", 1, true), out)
end)

test("7065: merchants against the auction house, both ways", function()
    local rows = MI.Arbitrage({ ids = { [1] = true, [2] = true, [3] = true, [4] = true },
        auction = function(id) local p = ({ [1] = 1000, [2] = 100, [3] = 500, [4] = 1000 })[id]; return p, p and AP.Rate(0, 5) end,
        merchant = function(id) return ({ [1] = 200, [3] = 480 })[id] end,
        vendorSell = function(id) return ({ [2] = 400, [4] = 1050 })[id] end, cut = 0.05, limited = function(id) return id == 1 end })
    eq(#rows, 2, "two gaps; small ones left out")
    eq(rows[1].way, "toAuction", "buy from a merchant"); eq(rows[1].gain, 750, "950 after the cut less 200"); eq(rows[1].limited, true, "limited")
    eq(rows[2].way, "toVendor", "buy at auction, sell to a merchant"); eq(rows[2].gain, 300, "400 - 100")
    assert(MI.ArbitrageLine(rows[1]):find("sure", 1, true), "rated")
    local out = Slash("prices", "vendor")
    assert(out:find("No gap", 1, true) or out:find("Merchants", 1, true), out)
end)

test("7066: break-even from what it cost, what's planned and your best craft", function()
    local r = MI.BreakEven({ spent = 10000, earned = 2000, planned = 5000, profit = 300, perDay = 1000 })
    eq(r.owed, 13000, "still to earn"); eq(r.sales, 44, "sales"); eq(r.days, 13, "days")
    eq(MI.BreakEven({ spent = 100, earned = 500 }).done, true, "paid back")
    eq(MI.BreakEven({ spent = 100 }).sales, nil, "no profitable craft: no count")
    local out = Slash("investment", "breakeven tailoring 50")
    assert(out:find("To break even:", 1, true), out)
    assert(out:find("About 910 sales", 1, true), out)  -- 950c a bolt after the cut, less 400c of silk
end)

test("7068: spreading your farming when the best one leans on one item", function()
    local rows = { { id = "a", perHour = 1000, top = 7, topShare = 0.8, riskyShare = 0 },
        { id = "b", perHour = 900, top = 7, topShare = 0.6 }, { id = "c", perHour = 600, top = 8, topShare = 0.5 },
        { id = "d", perHour = 300, coinShare = 0.7 } }
    local d = MI.Diversify(rows, function(id) return id == 7 and -20 or 12 end)
    eq(d.reasons[1].kind, "lean", "leans on item 7"); eq(d.reasons[2].kind, "fall", "and it's falling")
    eq(#d.alts, 2, "b farms the same item: left out"); eq(d.alts[1].row.id, "c", "c first"); eq(d.alts[1].loss, 400, "what it costs an hour")
    eq(d.alts[2].why, "coins", "mostly coins")
    eq(math.floor(d.mix.perHour + 0.5), 867, "two parts best, one part c")
    eq(MI.Diversify({}), nil, "nothing measured")
end)

test("7069: the replay rebuilds each day's price and profit", function()
    local hist = { [1] = { { 10, 500 }, { 12, 600 }, { 30, 700 } }, [2] = { { 11, 100 }, { 12, 150 } } }
    local rows, sum = MI.Replay({ product = 1, made = 1, reagents = { [2] = 2 }, cut = 0, fresh = 14, history = function(id) return hist[id] or {} end })
    eq(rows[1].day, 11, "day 10 has no material price yet")
    eq(rows[1].value, 300, "day 11: 500 - 2 x 100"); eq(rows[2].value, 300, "day 12: 600 - 2 x 150")
    eq(#rows, 2, "day 30: the material price is too old by then")
    eq(sum.n, 2, "two days with a profit"); eq(sum.costFirst.cost, 200, "cost first"); eq(sum.costLast.cost, 300, "cost last")
    local _, plain = MI.Replay({ product = 1, history = function(id) return hist[id] or {} end })
    eq(plain.n, 3, "a plain item: its price each day"); eq(plain.high.value, 700, "highest")
    eq(MI.PriceOn(hist[1], 9), nil, "before the first scan")
    local out = Slash("prices", "replay Bolt of Silk Cloth")
    assert(out:find("Profit per craft over 5 scanned days", 1, true), out)
end)

test("7070: gold opportunities go to the shared list, and item prices to search", function()
    bags[4306] = 40
    local list = MI:Opportunities(8)
    local craft
    for _, o in ipairs(list) do if o.kind == "craft" then craft = o end end
    assert(craft, "a craft you can make from your bags")
    eq(craft.title, "Make 10 Bolt of Silk Cloth", "as many as your silk makes")
    eq(craft.verified, false, "an estimate says so")
    local all = E:Opportunities({})
    local found = false
    for _, o in ipairs(all) do if o.id == craft.id then found = true end end
    eq(found, true, "the Adventure Director ranks it with everything else")
    local out = Slash("market")
    assert(out:find("Make 10 Bolt of Silk Cloth", 1, true), out)
    local hits = E:KnowledgeSearch("silk", 5, { ["item price"] = true })
    eq(hits[1].kind, "item price", "found by the item price provider")
    assert(hits[1].detail:find("sure", 1, true), hits[1].detail)
    local lines = E:KnowledgeInspect("item price", 4305)
    assert(#lines >= 2, "price lines and the replay")
    eq(#MI.SearchPrices({ [1] = "Linen" }, "", 5, function() end), 0, "an empty query finds nothing")
    local items = MI.HomeItems()
    assert(#items >= 1, "the dashboard row")
    bags[4306] = nil
end)

test("every subcommand of /ag market runs", function()
    for word in pairs(MI.SUB) do
        local arg = (word == "breakeven" and "tailoring") or (word == "replay" and "silk cloth") or ""
        Slash("market", word .. " " .. arg)
    end
    Slash("farmroutes", "mix")
    Slash("market", "demand")
    Slash("market", "confidence")
end)

H.done()
