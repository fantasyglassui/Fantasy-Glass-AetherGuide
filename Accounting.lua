-- AetherGuide/Accounting.lua
-- 9.0 work order 22, economy accounting and planning, on top of the trading
-- desk (TradingDesk.lua), the investment journal (Spending.lua), your own
-- auction scans (AuctionPrices.lua) and crafting projects (CraftProjects.lua).
-- Sub-commands of /ag market. Nothing here buys, sells or lists anything.
--   * Cost ledger (9191):       costs [item] [average|fifo], costs method <m>:
--                               what you paid for what you hold, by the method
--                               you pick (weighted average or first in, first out)
--   * Unmatched inbox (9192):   inbox, inbox <n> made|looted|before|ignore|cost <price>,
--                               inbox clear: sales and deposits with no buy behind them
--   * Fee table (9193):         feetable <item> [sell <price>] [cost <price>] [stack <n>]
--   * Price sources (9194):     source <item>: dates, realm, house and days of scans
--   * Outlier review (9195):    outliers, outliers exclude|keep <n>, outliers reset
--   * Cash flow (9196):         cashflow [project]: when a project's costs and
--                               optional sales come, cash kept apart from estimates
--   * Valuation (9197):         value [cost|median|liquidation]
--   * Gold reserve (9198):      reserve <gold>|off, reserve check <price>
--   * Uncertainty (9199):       uncertainty <item>: plausible price, cost and profit ranges
--   * Export (9200):            export [days|all]: a bounded ledger, checked against the report
-- Saved, inside AetherGuideDB.tradeDesk: method, valuation, reserve (one value
-- each), resolved (your inbox answers, at most MAX_RESOLVED) and review (your
-- outlier decisions, at most MAX_REVIEW).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AC = {}
E.Accounting = AC

AC.MAX_RESOLVED = 100
AC.MAX_REVIEW = 100
AC.EXPORT_MAX = 300      -- the journal itself keeps 300 (Spending.KEEP_TRADES)
AC.SHOW = 12
AC.DAY = 86400
AC.METHODS = { average = true, fifo = true }
AC.VALUATIONS = { cost = true, median = true, liquidation = true }

local function TD() return E.TradingDesk end
local function AP() return E.AuctionPrices end
local function Now() return E.Now() end
local function Today() return math.floor(Now() / AC.DAY) end
local function Money(c)
    local T = TD()
    if T and T.Money then return T.Money(c) end
    return tostring(math.floor((tonumber(c) or 0) + 0.5)) .. "c"
end
AC.Money = Money
local function Signed(c) c = tonumber(c) or 0; return (c >= 0 and "+" or "-") .. Money(math.abs(c)) end
local function Say(text) E:Print(text) end
local function Out(text) AetherGuide.Out("  " .. text) end
local function Name(id)
    local M = E.MarketIntel
    if M and M.Name then return M.Name(id) end
    local A = AP()
    return A and A:Name(id) or ("#" .. tostring(id))
end

function AC.Store()
    local T = TD()
    local s = T and T.Store and T.Store() or {}
    s.resolved = type(s.resolved) == "table" and s.resolved or {}
    s.review = type(s.review) == "table" and s.review or {}
    return s
end

local function Journal()
    local SP = E.Spending
    if not (SP and SP.Journal) or E:GetSetting("recordTrades") ~= true then return nil end
    return SP.Journal().list
end

local function NeedsJournal()
    if E:GetSetting("recordTrades") == true then return false end
    Say(L["Turn on \"Keep an investment journal\" in the settings (Gear and bags), then open your mailbox after the auction house mails you."])
    return true
end

function AC.DayText(day)
    day = tonumber(day)
    if not day then return "?" end
    local D = E.Dates
    local when = D and D.Date and D:Date(day * AC.DAY + 43200)
    if when and when ~= "" then return when end
    if date then return date("!%Y-%m-%d", day * AC.DAY) end
    return os.date("!%Y-%m-%d", day * AC.DAY)
end

-- Keep a map to `cap` entries, the oldest `at` going first. Pure.
local function Cap(map, cap)
    local keys = {}
    for k, v in pairs(map) do keys[#keys + 1] = { k = k, at = type(v) == "table" and tonumber(v.at) or 0 } end
    if #keys <= cap then return end
    table.sort(keys, function(a, b) if a.at ~= b.at then return a.at < b.at end return tostring(a.k) < tostring(b.k) end)
    for i = 1, #keys - cap do map[keys[i].k] = nil end
end
AC.Cap = Cap

-- A journal entry's key, the same every time it's read. Pure.
function AC.Key(e)
    return table.concat({ tostring(e.k), tostring(e.name), tostring(tonumber(e.n) or 1), tostring(tonumber(e.c) or 0),
        tostring(math.floor(tonumber(e.t) or 0)) }, "|")
end

-- The journal sorted by time (stable), valid entries only. Pure.
local function Sorted(list)
    local out = {}
    for i, e in ipairs(list or {}) do
        if type(e) == "table" and type(e.name) == "string" and (e.k == "buy" or e.k == "sell" or e.k == "dep") then
            out[#out + 1] = { e = e, i = i }
        end
    end
    table.sort(out, function(a, b)
        local ta, tb = tonumber(a.e.t) or 0, tonumber(b.e.t) or 0
        if ta ~= tb then return ta < tb end
        return a.i < b.i
    end)
    return out
end

---------------------------------------------------------------------------
-- 9191 Cost ledger (pure)
---------------------------------------------------------------------------
-- list = the journal; method "average" (weighted average: each sale takes the
-- average cost of what's held then) or "fifo" (the oldest buy first);
-- resolved = your inbox answers (a "cost" answer counts as a buy at that
-- price, made just before the sale). Returns { [name] = { name, held, cost,
-- unit, bought, boughtCost, buys, sold, cogs, revenue, unmatched, method } }
-- and the names in order of the last entry.
function AC.CostLedger(list, method, resolved)
    method = AC.METHODS[method] and method or "average"
    resolved = resolved or {}
    local by, order = {}, {}
    local function Item(name)
        local x = by[name]
        if not x then
            x = { name = name, held = 0, cost = 0, bought = 0, boughtCost = 0, buys = 0, sold = 0, cogs = 0, revenue = 0,
                unmatched = 0, lots = {}, method = method }
            by[name] = x
            order[#order + 1] = x
        end
        return x
    end
    local function Buy(x, n, c, t)
        x.held, x.cost = x.held + n, x.cost + c
        x.bought, x.boughtCost, x.buys = x.bought + n, x.boughtCost + c, x.buys + 1
        x.lots[#x.lots + 1] = { n = n, each = c / n, t = t }
    end
    for _, s in ipairs(Sorted(list)) do
        local e = s.e
        local n, c, t = math.max(0, tonumber(e.n) or 1), math.max(0, tonumber(e.c) or 0), tonumber(e.t) or 0
        if n > 0 and (e.k == "buy" or e.k == "sell") then
            local x = Item(e.name)
            if e.k == "buy" then
                Buy(x, n, c, t)
            else
                local r = resolved[AC.Key(e)]
                local short = n - x.held
                if short > 0 and type(r) == "table" and r.how == "cost" and tonumber(r.each) then
                    Buy(x, short, tonumber(r.each) * short, t)
                end
                local take = math.min(n, x.held)
                local taken = 0
                if method == "average" then
                    taken = x.held > 0 and x.cost / x.held * take or 0
                    -- Shrink every lot alike, so switching the method later reads the same holdings.
                    local share = x.held > 0 and (x.held - take) / x.held or 0
                    for _, lot in ipairs(x.lots) do lot.n = lot.n * share end
                else
                    local left = take
                    while left > 1e-9 and #x.lots > 0 do
                        local lot = x.lots[1]
                        local q = math.min(left, lot.n)
                        taken, lot.n, left = taken + lot.each * q, lot.n - q, left - q
                        if lot.n <= 1e-9 then table.remove(x.lots, 1) end
                    end
                end
                x.held, x.cost = x.held - take, math.max(0, x.cost - taken)
                if x.held <= 1e-9 then x.held, x.cost, x.lots = 0, 0, {} end
                x.sold, x.cogs, x.revenue = x.sold + take, x.cogs + taken, x.revenue + c * take / n
                x.unmatched = x.unmatched + (n - take)
            end
        end
    end
    for _, x in ipairs(order) do
        x.unit = x.held > 0 and x.cost / x.held or nil
        x.lots = nil
    end
    return by, order
end

function AC.Method()
    local m = AC.Store().method
    return AC.METHODS[m] and m or "average"
end

AC.METHOD_TEXT = { average = L["weighted average cost"], fifo = L["first bought, first sold"] }

-- Your cost each of what you hold of an item, by your method: cost, method, or nil.
function AC:UnitCost(name)
    local list = Journal()
    if not list then return nil end
    local by = AC.CostLedger(list, AC.Method(), AC.Store().resolved)
    local x = by[name]
    if x and x.unit then return x.unit, x.method end
    return nil
end

---------------------------------------------------------------------------
-- 9192 Unmatched transaction inbox (pure)
---------------------------------------------------------------------------
-- Sales with no buy behind them (by first bought, first sold, as the desk's
-- reconciliation matches them) and deposits for an item you never bought or
-- sold. Rows { key, kind = "sale"|"deposit", name, n, amount, t }, oldest
-- first, without the ones you answered.
function AC.Inbox(list, resolved)
    resolved = resolved or {}
    local held, traded, out = {}, {}, {}
    for _, s in ipairs(Sorted(list)) do
        local e = s.e
        local n, c = math.max(0, tonumber(e.n) or 1), math.max(0, tonumber(e.c) or 0)
        if e.k == "buy" or e.k == "sell" then traded[e.name] = true end
        if e.k == "buy" then
            held[e.name] = (held[e.name] or 0) + n
        elseif e.k == "sell" and n > 0 then
            local take = math.min(n, held[e.name] or 0)
            held[e.name] = (held[e.name] or 0) - take
            if n - take > 0 then
                local key = AC.Key(e)
                local r = resolved[key]
                if type(r) == "table" and r.how == "cost" then
                    -- Answered with a cost: matched now.
                elseif not r then
                    out[#out + 1] = { key = key, kind = "sale", name = e.name, n = n - take, amount = c * (n - take) / n, t = tonumber(e.t) or 0 }
                end
            end
        end
    end
    for _, s in ipairs(Sorted(list)) do
        local e = s.e
        if e.k == "dep" and not traded[e.name] then
            local key = AC.Key(e)
            if not resolved[key] then
                out[#out + 1] = { key = key, kind = "deposit", name = e.name, n = tonumber(e.n) or 1, amount = tonumber(e.c) or 0, t = tonumber(e.t) or 0 }
            end
        end
    end
    table.sort(out, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.key < b.key end)
    return out
end

AC.HOW = { made = L["you made it"], looted = L["you looted it"], before = L["bought before the journal was on"],
    ignore = L["leave it out"], cost = L["it cost you %s each"] }

-- Answer an inbox row. Pure on the store. true, or false and why.
function AC.Resolve(store, row, how, each, now)
    if not row then return false, "none" end
    if not AC.HOW[how] then return false, "how" end
    if how == "cost" and not (tonumber(each) and tonumber(each) >= 0) then return false, "cost" end
    store.resolved[row.key] = { how = how, each = how == "cost" and tonumber(each) or nil, at = now or Now(), name = row.name }
    Cap(store.resolved, AC.MAX_RESOLVED)
    return true
end

---------------------------------------------------------------------------
-- 9193 Auction fee sensitivity (pure)
---------------------------------------------------------------------------
-- o = { price (each), cost (each or nil), stack, cuts = { { label, cut,
-- documented } }, deposits = { { label, amount (a listing), assumed } },
-- listings = { 1, 3 } }. Rows { cutLabel, cut, documented, depLabel, deposit,
-- assumed, nets = { [listings] = net each }, profits = { [listings] = profit
-- each or nil } }, in the order given.
function AC.FeeTable(o)
    local price = tonumber(o.price)
    if not price or price <= 0 then return {} end
    local stack = math.max(1, math.floor(tonumber(o.stack) or 1))
    local cost = tonumber(o.cost)
    local rows = {}
    for _, c in ipairs(o.cuts or {}) do
        for _, d in ipairs(o.deposits or {}) do
            local row = { cutLabel = c.label, cut = c.cut, documented = c.documented, depLabel = d.label, deposit = d.amount,
                assumed = d.assumed, nets = {}, profits = {} }
            for _, times in ipairs(o.listings or { 1 }) do
                local lost = o.depositBack and (times - 1) or times
                local net = price * (1 - (c.cut or 0)) - (tonumber(d.amount) or 0) * lost / stack
                row.nets[times] = net
                row.profits[times] = cost and (net - cost) or nil
            end
            rows[#rows + 1] = row
        end
    end
    return rows
end

---------------------------------------------------------------------------
-- 9194 Price provenance (pure on the book)
---------------------------------------------------------------------------
-- An item's price samples per house: { { house, realm, days (kept), recent
-- (in the fresh window), first, last, price, age, excluded } }, houses with
-- no scan left out.
function AC.Provenance(book, id, today, realm, review)
    local out = {}
    id = tonumber(id)
    for _, house in ipairs({ "Alliance", "Horde", "Neutral" }) do
        local items = type(book) == "table" and type(book.houses) == "table" and book.houses[house]
        local h = type(items) == "table" and items[id]
        if type(h) == "table" and #h > 0 then
            local r = { house = house, realm = realm, days = 0, recent = 0, excluded = 0 }
            for _, e in ipairs(h) do
                if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number" and e[2] > 0 and e[1] <= today then
                    if AC.Excluded(review, house, id, e[1]) then
                        r.excluded = r.excluded + 1
                    else
                        r.days = r.days + 1
                        if not r.first or e[1] < r.first then r.first = e[1] end
                        if not r.last or e[1] >= r.last then r.last, r.price = e[1], e[2] end
                        if e[1] > today - ((AP() and AP().FRESH) or 14) then r.recent = r.recent + 1 end
                    end
                end
            end
            if r.last then r.age = today - r.last end
            if r.days > 0 or r.excluded > 0 then out[#out + 1] = r end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 9195 Market outlier review (pure on the book and your decisions)
---------------------------------------------------------------------------
function AC.ReviewKey(house, id, day) return tostring(house) .. ":" .. tostring(id) .. ":" .. tostring(day) end

function AC.Excluded(review, house, id, day)
    local r = type(review) == "table" and review[AC.ReviewKey(house, id, day)]
    return type(r) == "table" and r.state == "exclude"
end

-- Days far off an item's usual price (TradingDesk.OUTLIER times its median
-- or more, either way). Nothing is dropped: each row says flagged, kept or
-- excluded. { { key, house, id, day, price, median, ratio, state } }.
function AC.Outliers(book, review, factor)
    local T = TD()
    factor = factor or (T and T.OUTLIER) or 3
    local out = {}
    for house, items in pairs(type(book) == "table" and type(book.houses) == "table" and book.houses or {}) do
        for id, h in pairs(type(items) == "table" and items or {}) do
            local good = {}
            for _, e in ipairs(type(h) == "table" and h or {}) do
                if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number" and e[2] > 0 then good[#good + 1] = e end
            end
            if #good >= 3 then
                local prices = {}
                for i = math.max(1, #good - 29), #good do prices[#prices + 1] = good[i][2] end
                table.sort(prices)
                local med = T and T.Quantile(prices, 0.5) or prices[math.ceil(#prices / 2)]
                if med and med > 0 then
                    for i = math.max(1, #good - 29), #good do
                        local d, p = good[i][1], good[i][2]
                        if p >= med * factor or p <= med / factor then
                            local key = AC.ReviewKey(house, id, d)
                            local r = type(review) == "table" and review[key]
                            out[#out + 1] = { key = key, house = house, id = id, day = d, price = p, median = med,
                                ratio = p / med, state = type(r) == "table" and r.state or "flagged" }
                        end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.day ~= b.day then return a.day > b.day end
        return a.key < b.key
    end)
    return out
end

-- A history without the days you excluded, and how many went. Pure.
function AC.Filter(h, house, id, review)
    if type(review) ~= "table" or not next(review) then return h or {}, 0 end
    local out, n = {}, 0
    for _, e in ipairs(h or {}) do
        if type(e) == "table" and AC.Excluded(review, house, id, e[1]) then n = n + 1 else out[#out + 1] = e end
    end
    return out, n
end

-- Set a decision ("exclude", "keep") on an outlier row. Pure on the store.
function AC.Review(store, row, state, now)
    if not row or (state ~= "exclude" and state ~= "keep") then return false end
    store.review[row.key] = { state = state, at = now or Now() }
    Cap(store.review, AC.MAX_REVIEW)
    return true
end

-- The history an item's price tools should use: your decisions applied.
function AC:History(id, house)
    local A = AP()
    if not A then return {}, 0 end
    house = house or A.MyHouse()
    return AC.Filter(A:History(id, house), house, tonumber(id), AC.Store().review)
end

---------------------------------------------------------------------------
-- 9196 Project cash flow (pure)
---------------------------------------------------------------------------
-- o = { cash (copper you hold), buys = { { id, count, each or nil } },
-- crafts = { { id, times } }, sales = { { id, count, each or nil } } (each
-- after the cut), reserve (copper or nil) }. { rows = { { phase, kind =
-- "cash"|"expense"|"craft"|"sale", id, count, amount, estimate, unknown } },
-- spend, unknown, cashAfter, sales, salesUnknown, withSales, belowReserve }.
-- Cash is what you hold; every price after it is an estimate from your scans.
function AC.CashFlow(o)
    local res = { rows = {}, spend = 0, unknown = 0, sales = 0, salesUnknown = 0 }
    local cash = tonumber(o.cash) or 0
    res.rows[#res.rows + 1] = { phase = 1, kind = "cash", amount = cash, estimate = false }
    for _, b in ipairs(o.buys or {}) do
        local each = tonumber(b.each)
        local row = { phase = 2, kind = "expense", id = b.id, count = b.count, estimate = true }
        if each then row.amount = each * (b.count or 0); res.spend = res.spend + row.amount
        else row.unknown = true; res.unknown = res.unknown + 1 end
        res.rows[#res.rows + 1] = row
    end
    for _, c in ipairs(o.crafts or {}) do
        res.rows[#res.rows + 1] = { phase = 3, kind = "craft", id = c.id, count = c.times, amount = 0, estimate = false }
    end
    for _, s in ipairs(o.sales or {}) do
        local each = tonumber(s.each)
        local row = { phase = 4, kind = "sale", id = s.id, count = s.count, estimate = true, optional = true }
        if each then row.amount = each * (s.count or 0); res.sales = res.sales + row.amount
        else row.unknown = true; res.salesUnknown = res.salesUnknown + 1 end
        res.rows[#res.rows + 1] = row
    end
    res.cashAfter = cash - res.spend
    res.withSales = res.cashAfter + res.sales
    local reserve = tonumber(o.reserve)
    if reserve and reserve > 0 and res.cashAfter < reserve then res.belowReserve = reserve - res.cashAfter end
    return res
end

---------------------------------------------------------------------------
-- 9197 Inventory valuation methods (pure)
---------------------------------------------------------------------------
-- holdings = { { id, name, n } }; o = { cost(name) -> each or nil (your cost
-- basis), range(id) -> TradingDesk.Range result or nil, vendor(id) -> what a
-- merchant pays or nil, cut }. Per method { total, valued, unvalued, items }:
-- cost (what you paid, journal only), median (the middle of the prices you
-- saw, before the cut) and liquidation (what selling now would likely bring:
-- the lower of the low quarter and the newest price after the cut, never
-- under what a merchant pays).
function AC.Valuations(holdings, o)
    local cut = tonumber(o.cut) or 0
    local out = {}
    for m in pairs(AC.VALUATIONS) do out[m] = { total = 0, valued = 0, unvalued = 0, items = {} } end
    for _, h in ipairs(holdings or {}) do
        local n = tonumber(h.n) or 0
        if n > 0 then
            local each = {}
            each.cost = o.cost and o.cost(h.name) or nil
            local r = o.range and o.range(h.id) or nil
            local v = o.vendor and o.vendor(h.id) or nil
            if r then
                each.median = r.median
                local low = (r.n >= 3 and r.q1) or r.low
                each.liquidation = math.min(low, r.latest or low) * (1 - cut)
            end
            if v and (not each.liquidation or v > each.liquidation) then each.liquidation = v end
            for m, t in pairs(out) do
                local e = each[m]
                if e then
                    t.total, t.valued = t.total + e * n, t.valued + 1
                    t.items[#t.items + 1] = { id = h.id, name = h.name, n = n, value = e * n }
                else
                    t.unvalued = t.unvalued + 1
                end
            end
        end
    end
    for _, t in pairs(out) do
        table.sort(t.items, function(a, b) if a.value ~= b.value then return a.value > b.value end return tostring(a.id) < tostring(b.id) end)
    end
    return out
end

---------------------------------------------------------------------------
-- 9198 Gold reserve (pure)
---------------------------------------------------------------------------
-- { ok, spendable, over } for a purchase of `cost` with `money` and a reserve.
function AC.CheckPurchase(money, reserve, cost)
    money, reserve, cost = tonumber(money) or 0, tonumber(reserve) or 0, tonumber(cost) or 0
    local spendable = math.max(0, money - reserve)
    local over = cost - spendable
    return { ok = over <= 0, spendable = spendable, over = over > 0 and over or 0, reserve = reserve }
end

function AC.Reserve()
    local r = tonumber(AC.Store().reserve)
    -- Both are floors on the same purse. A character cannot lower the account floor.
    local funds = E.ConnectedTrip and E.ConnectedTrip.funds
    local named = funds and funds:Total()
    if named and named>0 then r=math.max(r or 0,named) end
    local t = E.ConnectedTrip and AetherGuideCharDB and AetherGuideCharDB.tripSavings
    if type(t) == "number" and t > 0 and t < 10000000000 and t % 1 == 0 then r = math.max(r or 0, t) end
    return r and r > 0 and r or nil
end

-- A warning for a purchase that would take you under your reserve, or nil.
function AC.ReserveWarning(cost, money)
    local reserve = AC.Reserve()
    if not reserve or not tonumber(cost) then return nil end
    money = money or tonumber(E.Plain(GetMoney and GetMoney())) or 0
    local c = AC.CheckPurchase(money, reserve, cost)
    if c.ok then return nil end
    return (L["goes %s under your %s reserve"]):format(Money(c.over), Money(reserve))
end

---------------------------------------------------------------------------
-- 9199 Uncertainty ranges (pure)
---------------------------------------------------------------------------
-- A plausible price range from a TradingDesk.Range result: the middle half
-- when there are enough steady days, the whole spread when they're few or
-- swing, one point with a warning when seen once. { lo, hi, mid, why = {
-- "once"|"few"|"swings"|"old" } } or nil.
AC.STEADY_DAYS = 5
function AC.Interval(r, o)
    if not r then return nil end
    o = o or {}
    local iv = { why = {}, n = r.n }
    if r.n == 1 then
        iv.lo, iv.hi, iv.mid = r.low, r.high, r.low
        iv.why[#iv.why + 1] = "once"
    elseif r.n < AC.STEADY_DAYS or o.swings then
        iv.lo, iv.hi, iv.mid = r.low, r.high, r.median
        iv.why[#iv.why + 1] = r.n < AC.STEADY_DAYS and "few" or "swings"
    else
        iv.lo, iv.hi, iv.mid = r.q1, r.q3, r.median
    end
    if o.age and o.age > ((AP() and AP().FRESH) or 14) then iv.why[#iv.why + 1] = "old" end
    return iv
end

-- The sum of several ranges, each times its count; parts without a price are
-- counted apart. parts = { { iv or nil, count } }. { lo, hi, mid, unknown }.
function AC.SumIntervals(parts)
    local out = { lo = 0, hi = 0, mid = 0, unknown = 0 }
    for _, p in ipairs(parts or {}) do
        local iv, n = p[1], tonumber(p[2]) or 1
        if iv then out.lo, out.hi, out.mid = out.lo + iv.lo * n, out.hi + iv.hi * n, out.mid + iv.mid * n
        else out.unknown = out.unknown + 1 end
    end
    return out
end

-- Profit range: the worst sale against the dearest cost, and the other way.
function AC.ProfitInterval(sale, cost, cut)
    if not sale or not cost then return nil end
    local k = 1 - (tonumber(cut) or 0)
    return { lo = sale.lo * k - cost.hi, hi = sale.hi * k - cost.lo, mid = sale.mid * k - cost.mid, incomplete = (cost.unknown or 0) > 0 }
end

---------------------------------------------------------------------------
-- 9200 Export and reconciliation (pure)
---------------------------------------------------------------------------
local function Csv(s)
    s = tostring(s or "")
    if s:find("[,\"\n]") then s = "\"" .. s:gsub("\"", "\"\"") .. "\"" end
    return s
end

-- Totals of journal entries, the way the gold report adds them up.
function AC.Totals(entries)
    local t = { bought = 0, spentBuying = 0, sold = 0, income = 0, deposits = 0, n = 0 }
    for _, e in ipairs(entries or {}) do
        if type(e) == "table" then
            local n, c = tonumber(e.n) or 1, tonumber(e.c) or 0
            if e.k == "buy" then t.bought, t.spentBuying = t.bought + n, t.spentBuying + c
            elseif e.k == "sell" then t.sold, t.income = t.sold + n, t.income + c
            elseif e.k == "dep" then t.deposits = t.deposits + c end
            t.n = t.n + 1
        end
    end
    return t
end

-- The entries in the report's span (the same rule as TradingDesk.Report). Pure.
function AC.InSpan(list, today, span)
    local from = span and (today - span + 1) * AC.DAY or nil
    local out = {}
    for _, e in ipairs(list or {}) do
        if type(e) == "table" and (e.k == "buy" or e.k == "sell" or e.k == "dep") and (not from or (tonumber(e.t) or 0) >= from) then
            out[#out + 1] = e
        end
    end
    return out
end

-- The export text: a header, one line per entry (newest max), and a totals
-- line. Returns text, the totals written, and whether entries were left out.
AC.EXPORT_HEAD = "date,kind,item,count,copper"
function AC.Export(list, today, span, max)
    max = max or AC.EXPORT_MAX
    local entries = AC.InSpan(list, today, span)
    local cut = false
    if #entries > max then
        local keep = {}
        for i = #entries - max + 1, #entries do keep[#keep + 1] = entries[i] end
        entries, cut = keep, true
    end
    local lines = { AC.EXPORT_HEAD }
    for _, e in ipairs(entries) do
        lines[#lines + 1] = table.concat({ AC.DayText(math.floor((tonumber(e.t) or 0) / AC.DAY)), e.k, Csv(e.name),
            tostring(tonumber(e.n) or 1), tostring(math.floor((tonumber(e.c) or 0) + 0.5)) }, ",")
    end
    local t = AC.Totals(entries)
    lines[#lines + 1] = table.concat({ "totals", tostring(t.n), tostring(t.bought), tostring(math.floor(t.spentBuying + 0.5)),
        tostring(t.sold), tostring(math.floor(t.income + 0.5)), tostring(math.floor(t.deposits + 0.5)) }, ",")
    return table.concat(lines, "\n"), t, cut
end

-- Read an export back and check it: the lines add up to its totals line, and
-- those match the report's trade totals. { ok, lines, diffs = { field } }.
function AC.Verify(text, trades)
    local sums = { bought = 0, spentBuying = 0, sold = 0, income = 0, deposits = 0, n = 0 }
    local written
    for line in tostring(text or ""):gmatch("[^\n]+") do
        if line ~= AC.EXPORT_HEAD then
            local f = {}
            -- Split on commas outside quotes.
            local s, i = line .. ",", 1
            while i <= #s do
                if s:sub(i, i) == "\"" then
                    local j, buf = i + 1, {}
                    while j <= #s do
                        local ch = s:sub(j, j)
                        if ch == "\"" and s:sub(j + 1, j + 1) == "\"" then buf[#buf + 1] = "\""; j = j + 2
                        elseif ch == "\"" then break
                        else buf[#buf + 1] = ch; j = j + 1 end
                    end
                    f[#f + 1] = table.concat(buf)
                    i = s:find(",", j, true) + 1
                else
                    local j = s:find(",", i, true)
                    f[#f + 1] = s:sub(i, j - 1)
                    i = j + 1
                end
            end
            if f[1] == "totals" then
                written = { n = tonumber(f[2]), bought = tonumber(f[3]), spentBuying = tonumber(f[4]), sold = tonumber(f[5]),
                    income = tonumber(f[6]), deposits = tonumber(f[7]) }
            else
                local n, c = tonumber(f[4]) or 0, tonumber(f[5]) or 0
                if f[2] == "buy" then sums.bought, sums.spentBuying = sums.bought + n, sums.spentBuying + c
                elseif f[2] == "sell" then sums.sold, sums.income = sums.sold + n, sums.income + c
                elseif f[2] == "dep" then sums.deposits = sums.deposits + c end
                sums.n = sums.n + 1
            end
        end
    end
    local diffs = {}
    if not written then diffs[#diffs + 1] = "totals" end
    local function R(x) return math.floor((tonumber(x) or 0) + 0.5) end
    for _, k in ipairs({ "n", "bought", "spentBuying", "sold", "income", "deposits" }) do
        if written and R(written[k]) ~= R(sums[k]) then diffs[#diffs + 1] = "lines:" .. k end
        if trades and k ~= "n" and written and R(trades[k]) ~= R(written[k]) then diffs[#diffs + 1] = "report:" .. k end
    end
    return #diffs == 0, sums, diffs
end

---------------------------------------------------------------------------
-- Game glue
---------------------------------------------------------------------------
local function FindItem(text)
    local A = AP()
    local id = A and A:Find(text)
    if not id then
        local CQ = E.CraftQueue
        id = CQ and CQ.Find and CQ:Find(text) or nil
    end
    return id
end

local function VendorSell(id)
    if not GetItemInfo then return nil end
    local v = E.Plain(select(11, GetItemInfo(id)))
    return type(v) == "number" and v > 0 and v or nil
end

local function MyMoney() return tonumber(E.Plain(GetMoney and GetMoney())) or 0 end

local function RangeOf(id)
    local T, A = TD(), AP()
    if not (T and A) then return nil end
    return T.Range((AC:History(id)), A.Today(), T.RANGE_DAYS)
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
function AC:CostsCommand(rest)
    rest = tostring(rest or "")
    local store = AC.Store()
    local set = rest:lower():match("^%s*method%s+(%a+)")
    if set then
        if not AC.METHODS[set] then return Say(L["The method is average or fifo."]) end
        store.method = set
        return Say((L["Your costs now use %s."]):format(AC.METHOD_TEXT[set]))
    end
    if NeedsJournal() then return end
    local method = rest:lower():match("%f[%a](fifo)%f[%A]") or rest:lower():match("%f[%a](average)%f[%A]") or AC.Method()
    local item = rest:gsub("%f[%a][Ff][Ii][Ff][Oo]%f[%A]", ""):gsub("%f[%a][Aa]verage%f[%A]", ""):match("^%s*(.-)%s*$")
    local by, order = AC.CostLedger(Journal(), method, store.resolved)
    if item ~= "" then
        local id = FindItem(item)
        local name = id and Name(id) or item
        local x = by[name]
        if not x then return Say((L["%s isn't in your journal."]):format(name)) end
        Say((L["%s, by %s:"]):format(name, AC.METHOD_TEXT[method]))
        Out((L["Bought %d in %d buys for %s."]):format(x.bought, x.buys, Money(x.boughtCost)))
        if x.sold > 0 then Out((L["Sold %d: they cost %s and brought %s after the cut (%s)."]):format(x.sold, Money(x.cogs), Money(x.revenue), Signed(x.revenue - x.cogs))) end
        if x.unit then Out((L["Holding %d at %s each, %s in all."]):format(x.held, Money(x.unit), Money(x.cost)))
        else Out(L["Holding none bought through the journal."]) end
        if x.unmatched > 0 then Out((L["%d sold with no buy behind them: /ag market inbox."]):format(x.unmatched)) end
        return
    end
    local rows = {}
    for _, x in ipairs(order) do if x.held > 0 then rows[#rows + 1] = x end end
    if #rows == 0 then return Say(L["Nothing bought through the journal is still held."]) end
    Say((L["What you paid for what you hold, by %s (/ag market costs method average or fifo):"]):format(AC.METHOD_TEXT[method]))
    for i = 1, math.min(AC.SHOW, #rows) do
        local x = rows[i]
        Out((L["%s: %d at %s each (%s), from %d buys"]):format(x.name, x.held, Money(x.unit), Money(x.cost), x.buys))
    end
    Out(L["Only buys from your auction mail count; what you made or looted has no cost here."])
end

function AC:InboxCommand(rest)
    if NeedsJournal() then return end
    rest = tostring(rest or "")
    local store = AC.Store()
    if rest:lower():match("^%s*clear") then
        store.resolved = {}
        return Say(L["Your inbox answers were cleared."])
    end
    local rows = AC.Inbox(Journal(), store.resolved)
    local n, how, arg = rest:lower():match("^%s*(%d+)%s+(%a+)%s*(.-)%s*$")
    if n then
        local row = rows[tonumber(n)]
        if not row then return Say(L["No such row: /ag market inbox lists them."]) end
        local each = how == "cost" and TD() and TD().ParseMoney(arg) or nil
        local ok, why = AC.Resolve(store, row, how, each)
        if not ok then
            return Say(why == "cost" and L["Say what each cost: /ag market inbox 1 cost 2g."] or L["Answer with made, looted, before, ignore or cost <price>."])
        end
        local text = how == "cost" and (AC.HOW.cost):format(Money(each)) or AC.HOW[how]
        return Say((L["%s: noted, %s."]):format(row.name, text))
    end
    if #rows == 0 then return Say(L["Nothing to match: every sale has a buy, or you've answered it."]) end
    Say(L["Not matched to a buy or a sale (answer each so your figures add up):"])
    for i = 1, math.min(15, #rows) do
        local r = rows[i]
        local what = r.kind == "sale" and (L["sold %d for %s"]):format(r.n, Money(r.amount))
            or (L["deposit of %s, never bought or sold"]):format(Money(r.amount))
        Out(("%d. %s, %s: %s"):format(i, AC.DayText(math.floor(r.t / AC.DAY)), r.name, what))
    end
    if #rows > 15 then Out((L["%d more."]):format(#rows - 15)) end
    Out(L["/ag market inbox <n> made, looted, before, ignore, or cost <price>; nothing is changed in the game."])
end

function AC:FeeTableCommand(rest)
    local T = TD()
    local args = T.ParseArgs(rest)
    local id = args.item ~= "" and FindItem(args.item)
    if not id then return Say(L["Which item? /ag market feetable <item> [sell 3g] [cost 2g] [stack 20]"]) end
    local name = Name(id)
    local price = args.sells[1]
    local from = "yours"
    if not price then
        local r = RangeOf(id)
        price, from = r and r.median, "median"
    end
    if not price then return Say((L["No price for %s: scan it or give one, /ag market feetable %s sell 3g."]):format(name, name)) end
    local cost = args.cost or (T.CostOf and select(1, T:CostOf(id, name)))
    local stack = args.stack or 1
    local A = AP()
    local cuts = {
        { label = L["your faction's house"], cut = A.CUT.Alliance, documented = true },
        { label = L["a neutral house"], cut = A.CUT.Neutral, documented = true },
    }
    local setCut = tonumber(T.Store().fees.cut)
    if setCut then cuts[#cuts + 1] = { label = L["the cut you set"], cut = setCut } end
    local deposits = { { label = L["no deposit"], amount = 0, assumed = true } }
    local seen, src = T:DepositFor(name, stack)
    if seen then deposits[#deposits + 1] = { label = src == "seen" and L["deposit your journal saw"] or L["deposit you set"], amount = seen, assumed = src ~= "seen" } end
    local rows = AC.FeeTable({ price = price, cost = cost, stack = stack, cuts = cuts, deposits = deposits, listings = { 1, 3 },
        depositBack = T:DepositComesBack() })
    Say((L["%s at %s each (%s): what you keep under each fee"]):format(name, Money(price), from == "median" and L["the median you saw"] or L["your price"]))
    for _, r in ipairs(rows) do
        local line = (L["%s, %d%% cut, %s: %s each sold first time, %s after two relists"]):format(r.cutLabel,
            math.floor(r.cut * 100 + 0.5), r.depLabel, Money(r.nets[1]), Money(r.nets[3]))
        if r.profits[1] then line = line .. (" (%s, %s)"):format(Signed(r.profits[1]), Signed(r.profits[3])) end
        Out(line)
    end
    Out(L["The 5% and 15% cuts are what Forever guides give. The deposit isn't documented for this client: it's yours or none."])
end

function AC:SourceCommand(rest)
    local id = FindItem(rest)
    if not id then return Say(L["Which item? /ag market source <item>"]) end
    local A = AP()
    local today = A.Today()
    local rows = AC.Provenance(A:Book(), id, today, E.RealmKey(), AC.Store().review)
    local VS = E.VendorStock
    local merchant = VS and VS.Price and VS:Price(id)
    if #rows == 0 and not merchant then return Say((L["No prices for %s: nothing scanned on this realm."]):format(Name(id))) end
    Say((L["Where the prices of %s come from:"]):format(Name(id)))
    for _, r in ipairs(rows) do
        local house = r.house == "Neutral" and L["neutral"] or L[r.house]
        if r.days > 0 then
            Out((L["%s, %s house: your scans on %d days (%d in the last %d), from %s to %s; newest %s."]):format(r.realm, house,
                r.days, r.recent, A.FRESH, AC.DayText(r.first), AC.DayText(r.last), Money(r.price)))
        end
        if r.excluded > 0 then Out((L["%d days you excluded as outliers are left out."]):format(r.excluded)) end
    end
    if merchant then Out((L["A merchant you saw sells it for %s."]):format(Money(merchant))) end
    Out(L["Every valuation uses these: the newest fresh scan, rated by age and days seen."])
end

function AC:OutliersCommand(rest)
    rest = tostring(rest or ""):lower()
    local store = AC.Store()
    if rest:match("^%s*reset") then
        store.review = {}
        return Say(L["Your outlier decisions were cleared: every day counts again."])
    end
    local A = AP()
    local rows = AC.Outliers(A:Book(), store.review)
    local state, n = rest:match("^%s*(%a+)%s+(%d+)")
    if state then
        local row = rows[tonumber(n)]
        if not row or not AC.Review(store, row, state) then return Say(L["Use /ag market outliers exclude <n> or keep <n>."]) end
        local T = TD()
        if T and T.ForgetCache then T.ForgetCache() end
        return Say((state == "exclude" and L["%s on %s is left out of its price range now."] or L["%s on %s counts as a real price."]):format(Name(row.id), AC.DayText(row.day)))
    end
    if #rows == 0 then return Say(L["No day is far off its item's usual price."]) end
    Say(L["Days far off their usual price. They count until you decide:"])
    local STATE = { flagged = L["not reviewed, still counted"], keep = L["kept by you"], exclude = L["excluded by you"] }
    for i = 1, math.min(15, #rows) do
        local r = rows[i]
        Out((L["%d. %s, %s: %s against a median of %s (x%.1f), %s"]):format(i, Name(r.id), AC.DayText(r.day), Money(r.price),
            Money(r.median), r.ratio, STATE[r.state] or r.state))
    end
    Out(L["/ag market outliers exclude <n> leaves a day out; keep <n> says it's real; reset undoes all."])
end

-- The current project, or project n, as the cash flow's inputs.
function AC:ProjectFlow(n)
    local CPJ = E.CraftProjects
    if not CPJ then return nil end
    local p
    if n then p = CPJ.Store().list[n] else p = CPJ:Current() end
    if not p then return nil end
    local _, _, sum = CPJ:PlanOf(p)
    local MI = E.MarketIntel
    local sales = {}
    for _, it in ipairs(p.items or {}) do
        local each = MI and MI.SaleOf and (MI.SaleOf(it.id)) or nil
        sales[#sales + 1] = { id = it.id, count = it.count, each = each }
    end
    return p, { cash = MyMoney(), buys = sum and sum.buy or {}, crafts = sum and sum.crafts or {}, sales = sales, reserve = AC.Reserve() }, sum
end

function AC:CashFlowCommand(rest)
    local p, o, sum = self:ProjectFlow(tonumber(tostring(rest or ""):match("(%d+)")))
    if not p then return Say(L["No crafting project: start one with /ag project new <name>."]) end
    local res = AC.CashFlow(o)
    Say((L["Cash flow for %s:"]):format(p.name))
    local PHASE = { L["Now"], L["Buying materials"], L["Crafting"], L["If you sell (optional)"] }
    local last
    for _, r in ipairs(res.rows) do
        if r.phase ~= last then Out(PHASE[r.phase] .. ":"); last = r.phase end
        if r.kind == "cash" then
            Out("  " .. (L["%s in your bags (cash)"]):format(Money(r.amount)))
        elseif r.kind == "craft" then
            Out("  " .. (L["make %s x%d"]):format(Name(r.id), r.count or 1))
        else
            local what = (r.kind == "expense" and L["buy %s x%d"] or L["sell %s x%d"]):format(Name(r.id), r.count or 1)
            Out("  " .. what .. ": " .. (r.unknown and L["no price yet"] or (L["about %s (estimate)"]):format(Money(r.amount))))
        end
    end
    Out((L["After buying: about %s left of your cash (estimate)."]):format(Money(res.cashAfter)))
    if res.unknown > 0 then Out((L["%d materials have no price, so it costs more than that."]):format(res.unknown)) end
    if res.belowReserve then Out((L["That's %s under your reserve."]):format(Money(res.belowReserve))) end
    if res.sales > 0 then Out((L["If every sale goes through: about %s (not cash until the auction mail comes)."]):format(Money(res.withSales))) end
    if sum and sum.complete == false then Out(L["The plan isn't complete (an unknown recipe or a missing price): treat these as conditional."]) end
end

function AC:ValueCommand(rest)
    rest = tostring(rest or ""):lower():match("^%s*(%a*)")
    local store = AC.Store()
    if AC.VALUATIONS[rest] then store.valuation = rest end
    local chosen = AC.VALUATIONS[store.valuation] and store.valuation or "liquidation"
    local W = E.Wealth
    local holding = W and W.Holding and W:Holding() or {}
    local list = {}
    for id, n in pairs(holding) do list[#list + 1] = { id = id, name = Name(id), n = n } end
    table.sort(list, function(a, b) return a.id < b.id end)
    local T = TD()
    local journal = Journal()
    local by = journal and AC.CostLedger(journal, AC.Method(), store.resolved) or {}
    local A = AP()
    local val = AC.Valuations(list, { cut = A and A.CUT[A.MyHouse()] or 0.05, vendor = VendorSell, range = RangeOf,
        cost = function(name) local x = by[name]; return x and x.unit or nil end })
    local TEXT = { cost = L["cost basis (what you paid)"], median = L["observed median (before the cut)"],
        liquidation = L["conservative sale now (after the cut)"] }
    Say((L["Your bags and bank by %s (/ag market value cost, median or liquidation):"]):format(TEXT[chosen]))
    local order = { chosen }
    for _, m in ipairs({ "cost", "median", "liquidation" }) do if m ~= chosen then order[#order + 1] = m end end
    for _, m in ipairs(order) do
        local v = val[m]
        Out((L["%s: %s, %d items valued, %d without a value"]):format(TEXT[m], Money(v.total), v.valued, v.unvalued))
    end
    Out(L["Cost basis counts only buys in your journal; the others use your own scans."])
end

function AC:ReserveCommand(rest)
    rest = tostring(rest or ""):lower()
    local store = AC.Store()
    local T = TD()
    if rest:match("^%s*off") then
        store.reserve = nil
        if AC.Reserve() then return Say(L["Account reserve cleared. Character savings still apply."]) end
        return Say(L["No gold reserve."])
    end
    local check = rest:match("^%s*check%s+(.+)$")
    if check then
        local cost = T.ParseMoney(check)
        if not cost then return Say(L["Write the price like 2g 50s."]) end
        local c = AC.CheckPurchase(MyMoney(), AC.Reserve() or 0, cost)
        if c.ok then return Say((L["You can spend %s and keep your reserve (%s left to spend)."]):format(Money(cost), Money(c.spendable - cost))) end
        return Say((L["%s takes you %s under your reserve of %s."]):format(Money(cost), Money(c.over), Money(c.reserve)))
    end
    local amount = rest:match("^%s*(.-)%s*$")
    if amount ~= "" then
        local c = T.ParseMoney(amount)
        if not c then return Say(L["Write the reserve like 50g, or off."]) end
        store.reserve = c > 0 and c or nil
    end
    local r = AC.Reserve()
    if not r then return Say(L["No gold reserve. Keep one: /ag market reserve 50g. Purchases that dip under it are flagged."]) end
    local c = AC.CheckPurchase(MyMoney(), r, 0)
    Say((L["Your gold reserve: %s. You can spend %s above it."]):format(Money(r), Money(c.spendable)))
end

local WHY = { once = L["seen on one day only"], few = L["few days of scans"], swings = L["prices swing"], old = L["out of date"] }

function AC:UncertaintyCommand(rest)
    local id = FindItem(rest)
    if not id then return Say(L["Which item? /ag market uncertainty <item>"]) end
    local A = AP()
    local name = Name(id)
    local r = RangeOf(id)
    local conf = A:Confidence(id)
    local iv = AC.Interval(r, { swings = conf and conf.swings, age = conf and conf.days })
    if not iv then Say((L["%s: no price, so no range."]):format(name))
    else
        local why = {}
        for _, w in ipairs(iv.why) do why[#why + 1] = WHY[w] end
        Say((L["%s: plausibly %s to %s each, most likely about %s"]):format(name, Money(iv.lo), Money(iv.hi), Money(iv.mid))
            .. (#why > 0 and (" (" .. table.concat(why, ", ") .. ")") or "") .. ".")
    end
    local T = TD()
    local CP = E.CraftProfit
    local recipe
    for _, recipes in pairs(CP and CP.Recipes and CP:Recipes() or {}) do
        if type(recipes) == "table" and type(recipes[id]) == "table" then recipe = recipes[id] end
    end
    if recipe and type(recipe.r) == "table" then
        local parts = {}
        for rid, n in pairs(recipe.r) do
            local rr = RangeOf(rid)
            local v = E.VendorStock and E.VendorStock:Price(rid)
            local part = AC.Interval(rr)
            if v and (not part or v < part.lo) then part = { lo = v, hi = v, mid = v } end
            parts[#parts + 1] = { part, n }
        end
        local cost = AC.SumIntervals(parts)
        local made = math.max(1, tonumber(recipe.made) or 1)
        local each = { lo = cost.lo / made, hi = cost.hi / made, mid = cost.mid / made, unknown = cost.unknown }
        Out((L["Materials: %s to %s for each one made."]):format(Money(each.lo), Money(each.hi)))
        if cost.unknown > 0 then Out((L["%d materials have no price: the real cost is higher, so the range is incomplete."]):format(cost.unknown)) end
        local p = AC.ProfitInterval(iv, each, T and T:Cut() or 0.05)
        if p then Out((L["Profit each: %s to %s after the cut%s."]):format(Signed(p.lo), Signed(p.hi), p.incomplete and (" " .. L["(at least this uncertain)"]) or "")) end
    end
    Out(L["Ranges come from the days you scanned; fewer or swinging days give wider ones."])
end

function AC:ExportCommand(rest)
    if NeedsJournal() then return end
    rest = tostring(rest or ""):lower()
    local span = tonumber(rest:match("(%d+)"))
    if not span and not rest:match("all") then span = 30 end
    local list = Journal()
    local today = Today()
    local text, written, cut = AC.Export(list, today, span)
    local T = TD()
    local rep = T.Report({ journal = list, today = today, span = span })
    local ok, _, diffs = AC.Verify(text, rep.trades)
    if E.OpenCopyText then E.OpenCopyText(L["Your trading ledger"], text) end
    Say((L["Exported %d entries (%s)."]):format(written.n, span and (L["the last %d days"]):format(span) or L["everything recorded"]))
    if cut then Out((L["Only the newest %d fit; older ones are left out."]):format(AC.EXPORT_MAX)) end
    if ok then
        Out((L["Checked: the totals match your gold report (bought %d for %s, sold %d for %s, deposits %s)."]):format(written.bought,
            Money(written.spentBuying), written.sold, Money(written.income), Money(written.deposits)))
    else
        Out((L["The totals don't match the report: %s."]):format(table.concat(diffs, ", ")))
    end
end

---------------------------------------------------------------------------
-- Hooks into the trading desk and the market command
---------------------------------------------------------------------------
local T = TD()
if T then
    -- 9191: the desk's cost of an item is your cost of what you hold, by your method.
    if T.CostOf and not T.ledgerHooked then
        local costOf = T.CostOf
        T.CostOf = function(self, id, name)
            local unit, method = AC:UnitCost(name)
            if unit then return unit, "ledger", method end
            return costOf(self, id, name)
        end
        T.ledgerHooked = true
    end
    -- 9195: price ranges leave out the days you excluded.
    if T.RangeOf and not T.reviewHooked then
        T.RangeOf = function(self, id, house, span)
            local A = AP()
            if not A then return nil end
            return T.Range((AC:History(id, house)), A.Today(), span)
        end
        T.reviewHooked = true
    end
end

local M = E.MarketIntel
if M and M.SUB then
    M.SUB.costs = function(rest) AC:CostsCommand(rest) end
    M.SUB.inbox = function(rest) AC:InboxCommand(rest) end
    M.SUB.feetable = function(rest) AC:FeeTableCommand(rest) end
    M.SUB.source = function(rest) AC:SourceCommand(rest) end
    M.SUB.outliers = function(rest) AC:OutliersCommand(rest) end
    M.SUB.cashflow = function(rest) AC:CashFlowCommand(rest) end
    M.SUB.value = function(rest) AC:ValueCommand(rest) end
    M.SUB.reserve = function(rest) AC:ReserveCommand(rest) end
    M.SUB.uncertainty = function(rest) AC:UncertaintyCommand(rest) end
    M.SUB.export = function(rest) AC:ExportCommand(rest) end
    if T and T.DeskCommand and not T.booksHooked then
        local desk = T.DeskCommand
        T.DeskCommand = function(self, ...)
            desk(self, ...)
            AetherGuide.Out("  " .. L["costs, inbox, feetable, source, outliers, cashflow, value, reserve, uncertainty, export: your books"])
        end
        T.booksHooked = true
    end
end
