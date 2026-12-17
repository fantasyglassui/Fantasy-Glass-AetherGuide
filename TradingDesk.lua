-- AetherGuide/TradingDesk.lua
-- 8.3 phase 09, the trading desk: advice on what you buy and sell at the
-- auction house, built on your own auction scans (AuctionPrices.lua), the
-- investment journal (Spending.lua, from the auction house's mail), the
-- record of where your gold goes, and MarketIntel's price tools. Nothing
-- here buys, sells or lists anything: it only reads and advises.
--   * Watchlist (8081):        /ag market watch <item>, watch remove <item>, watch
--   * Price range (8082):      /ag market range <item> [days]: low, middle half,
--                              median and high of the prices you saw
--   * Price alerts (8083):     /ag market alert <item> below|above <price>, alert
--                              <item> off, alerts; checked as you browse
--   * Carrying cost (8084):    /ag market carry [percent a week]: gold tied up in
--                              buys you haven't sold, for how long
--   * Scenarios (8085):        /ag market scenario <item> [cost <price>] [sell
--                              <price> <price> ...]: profit at different prices
--   * Reconciliation (8086):   /ag market reconcile: each sale matched to the
--                              buys it came from (first bought, first sold)
--   * Unsold goods (8087):     /ag market unsold [days]: what you've held longest
--   * Lowest safe price (8088): /ag market minprice <item> [cost <price>]
--                              [stack <n>] [relists <n>], fees: /ag market fees
--   * Price data check (8089): /ag market quality: old, one-off, odd or broken prices
--   * Gold report (8090):      /ag market report [days|all]
-- The house's cut is the documented one (AuctionPrices.CUT). The deposit is
-- not documented for this client: it's the one your own journal saw for that
-- item, else the one you set (/ag market fees deposit 10s), else not counted.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local TD = {}
E.TradingDesk = TD

TD.MAX_WATCH = 60       -- items on the watchlist
TD.MAX_ALERTS = 60      -- items with a price alert
TD.RANGE_DAYS = 30      -- days a price range looks back by default
TD.LONG_HELD = 7        -- days held before a buy counts as long held
TD.OUTLIER = 3          -- a day this many times off the item's median is odd
TD.DAY = 86400

local function AP() return E.AuctionPrices end
local function MI() return E.MarketIntel end
local function Now() return E.Now() end
local function Today() return math.floor(Now() / TD.DAY) end

function TD.Money(c)
    local M = MI()
    if M and M.Money then return M.Money(c) end
    return tostring(math.floor((tonumber(c) or 0) + 0.5)) .. "c"
end
local Money = TD.Money
local function Signed(c) c = tonumber(c) or 0; return (c >= 0 and "+" or "-") .. Money(math.abs(c)) end

local function Say(text) E:Print(text) end
local function Out(text) AetherGuide.Out("  " .. text) end

local function Name(id)
    local M = MI()
    if M and M.Name then return M.Name(id) end
    local A = AP()
    return A and A:Name(id) or ("#" .. tostring(id))
end

---------------------------------------------------------------------------
-- Saved data: AetherGuideDB.tradeDesk = { watch = { [id] = { at } },
-- alerts = { [id] = { below, above, side, at } }, fees = { deposit, cut } }
---------------------------------------------------------------------------

function TD.Store()
    if type(AetherGuideDB) ~= "table" then return { watch = {}, alerts = {}, fees = {} } end
    local s = AetherGuideDB.tradeDesk
    if type(s) ~= "table" then s = {}; AetherGuideDB.tradeDesk = s end
    s.watch = type(s.watch) == "table" and s.watch or {}
    s.alerts = type(s.alerts) == "table" and s.alerts or {}
    s.fees = type(s.fees) == "table" and s.fees or {}
    return s
end

E:RegisterSetting({ key = "tradeAlerts", section = "gear", default = true,
    label = L["Tell me when a price crosses my alert"],
    tooltip = L["When an auction page you browse shows a price under or over an alert you set (/ag market alert), say so in chat. Nothing is bought or sold for you."] })

---------------------------------------------------------------------------
-- Reading prices: "1g 50s", "75s", "30c", "2.5g", "3" (gold). Pure.
---------------------------------------------------------------------------

function TD.ParseMoney(text)
    text = tostring(text or ""):lower():gsub("%s+", "")
    if text == "" then return nil end
    local plain = tonumber(text)
    if plain then return plain >= 0 and math.floor(plain * 10000 + 0.5) or nil end
    local total, rest = 0, text
    for _, unit in ipairs({ { "g", 10000 }, { "s", 100 }, { "c", 1 } }) do
        local n, after = rest:match("^([%d%.]+)" .. unit[1] .. "(.*)$")
        if n then
            if not tonumber(n) then return nil end
            total, rest = total + tonumber(n) * unit[2], after
        end
    end
    if rest ~= "" then return nil end
    return math.floor(total + 0.5)
end

---------------------------------------------------------------------------
-- Price range (8082). Pure.
---------------------------------------------------------------------------

-- The value at share q (0..1) of a sorted list, between neighbours.
function TD.Quantile(sorted, q)
    local n = #sorted
    if n == 0 then return nil end
    if n == 1 then return sorted[1] end
    local pos = 1 + (n - 1) * q
    local lo = math.floor(pos)
    local frac = pos - lo
    if lo >= n then return sorted[n] end
    return sorted[lo] + (sorted[lo + 1] - sorted[lo]) * frac
end

-- A history { { day, price } } over the `span` days up to today:
-- { n, low, q1, median, q3, high, latest, latestDay, where = "low" |
-- "middle" | "high", first } or nil with nothing in range.
function TD.Range(h, today, span)
    span = span or TD.RANGE_DAYS
    local prices, latest, latestDay, first = {}, nil, nil, nil
    for _, e in ipairs(h or {}) do
        if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number" and e[2] > 0
            and e[1] <= today and e[1] > today - span then
            prices[#prices + 1] = e[2]
            if not latestDay or e[1] >= latestDay then latest, latestDay = e[2], e[1] end
            if not first or e[1] < first then first = e[1] end
        end
    end
    if #prices == 0 then return nil end
    table.sort(prices)
    local r = { n = #prices, low = prices[1], high = prices[#prices], latest = latest, latestDay = latestDay, first = first,
        q1 = TD.Quantile(prices, 0.25), median = TD.Quantile(prices, 0.5), q3 = TD.Quantile(prices, 0.75) }
    if r.n >= 3 then
        if latest < r.q1 then r.where = "low" elseif latest > r.q3 then r.where = "high" else r.where = "middle" end
    end
    return r
end

function TD:RangeOf(id, house, span)
    local A = AP()
    if not A then return nil end
    return TD.Range(A:History(id, house), A.Today(), span)
end

local WHERE = { low = L["low for it"], middle = L["about usual"], high = L["high for it"] }

function TD.RangeLines(r, days)
    local lines = {}
    if r.n == 1 then
        lines[#lines + 1] = (L["Seen on one day only: %s. Scan it on a few more days for a range."]):format(Money(r.low))
        return lines
    end
    lines[#lines + 1] = (L["Lowest price on %d days in the last %d: from %s to %s."]):format(r.n, days, Money(r.low), Money(r.high))
    lines[#lines + 1] = (L["Median %s; half the days between %s and %s."]):format(Money(r.median), Money(r.q1), Money(r.q3))
    local line = (L["Newest: %s"]):format(Money(r.latest))
    if r.where then line = line .. " (" .. WHERE[r.where] .. ")" end
    lines[#lines + 1] = line .. "."
    return lines
end

---------------------------------------------------------------------------
-- Watchlist (8081)
---------------------------------------------------------------------------

-- Add an item: true, or false and why ("full", "already"). Pure on the store.
function TD.Watch(store, id, now)
    id = tonumber(id)
    if not id then return false, "none" end
    if store.watch[id] then return false, "already" end
    local n = 0
    for _ in pairs(store.watch) do n = n + 1 end
    if n >= TD.MAX_WATCH then return false, "full" end
    store.watch[id] = { at = now or Now() }
    return true
end

function TD.Unwatch(store, id)
    id = tonumber(id)
    if not id or not store.watch[id] then return false end
    store.watch[id] = nil
    return true
end

-- Watched item ids, oldest added first.
function TD.Watched(store)
    local out = {}
    for id, w in pairs(store.watch or {}) do out[#out + 1] = { id = id, at = type(w) == "table" and tonumber(w.at) or 0 } end
    table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.id < b.id end)
    local ids = {}
    for i, e in ipairs(out) do ids[i] = e.id end
    return ids
end

-- One line for a watched item: price, against its range, trend, how sure, alert.
function TD:WatchLine(id)
    local A = AP()
    local name = Name(id)
    local p = A and A:Price(id)
    if not p then return (L["%s: no recent price; search for it at the auction house."]):format(name) end
    local line = (L["%s: %s"]):format(name, Money(p))
    local r = self:RangeOf(id)
    if r and r.n >= 3 then line = line .. " " .. (L["(median %s, %s)"]):format(Money(r.median), WHERE[r.where]) end
    local _, _, pct = A:Trend(id)
    if pct then line = line .. ", " .. (L["%+d%% against its last scans"]):format(math.floor(pct + 0.5)) end
    local a = TD.Store().alerts[id]
    if type(a) == "table" and a.side then
        line = line .. ", " .. (a.side == "below" and L["under your alert"] or L["over your alert"])
    end
    return line .. A:Note(id, nil, true)
end

---------------------------------------------------------------------------
-- Price alerts (8083)
---------------------------------------------------------------------------

-- Set (or clear with nil) one side of an item's alert. Pure on the store.
function TD.SetAlert(store, id, side, price, now)
    id = tonumber(id)
    if not id or (side ~= "below" and side ~= "above") then return false, "none" end
    local a = store.alerts[id]
    if not a then
        local n = 0
        for _ in pairs(store.alerts) do n = n + 1 end
        if n >= TD.MAX_ALERTS then return false, "full" end
        a = {}
        store.alerts[id] = a
    end
    a[side], a.side, a.at = price, nil, now or Now()
    if not a.below and not a.above then store.alerts[id] = nil end
    return true
end

-- A price seen for an alert: "below" or "above" the first time it crosses
-- (not again until it has gone back between), or nil. Pure on the alert.
function TD.CheckAlert(a, price)
    if type(a) ~= "table" or type(price) ~= "number" then return nil end
    local now
    if a.below and price <= a.below then now = "below"
    elseif a.above and price >= a.above then now = "above" end
    local fired = now and now ~= a.side and now or nil
    a.side = now
    return fired
end

function TD:OnPrice(id, price, day)
    if E:GetSetting("tradeAlerts") == false then return end
    local A = AP()
    if not A or (day and day ~= A.Today()) then return end
    local a = TD.Store().alerts[tonumber(id)]
    local fired = TD.CheckAlert(a, price)
    if not fired then return end
    local text = fired == "below"
        and (L["%s is at %s, under your alert of %s."]):format(Name(id), Money(price), Money(a.below))
        or (L["%s is at %s, over your alert of %s."]):format(Name(id), Money(price), Money(a.above))
    Say(text .. " " .. L["Check the price before you act."])
    return fired
end

-- Every price AuctionPrices records also goes past the alerts.
do
    local A = AP()
    if A and A.Record and not A.deskHooked then
        local record = A.Record
        A.Record = function(self, id, name, unitPrice, house, day)
            local r = record(self, id, name, unitPrice, house, day)
            pcall(TD.OnPrice, TD, tonumber(id), tonumber(unitPrice), day)
            return r
        end
        A.deskHooked = true
    end
end

---------------------------------------------------------------------------
-- Matching buys and sales (8086), what's left (8087) and what it costs
-- to hold (8084). The journal is Spending's: { t, k = "buy"|"sell"|"dep",
-- name, n, c (all of them), back, cut }. Pure.
---------------------------------------------------------------------------

-- { matched = { { name, n, cost, income, bought, sold, held, profit } },
--   open = { { name, n, each, t } }, unmatched = { { name, n, income, t } },
--   deposits = { [name] = { paid, back, listings, each } } }.
-- Sales are matched to the oldest buys first.
function TD.Reconcile(list)
    local entries = {}
    for i, e in ipairs(list or {}) do
        if type(e) == "table" and type(e.name) == "string" and (e.k == "buy" or e.k == "sell" or e.k == "dep") then
            entries[#entries + 1] = { e = e, i = i }
        end
    end
    table.sort(entries, function(a, b)
        local ta, tb = tonumber(a.e.t) or 0, tonumber(b.e.t) or 0
        if ta ~= tb then return ta < tb end
        return a.i < b.i
    end)
    local lots, out = {}, { matched = {}, open = {}, unmatched = {}, deposits = {} }
    for _, x in ipairs(entries) do
        local e = x.e
        local n, c, t = math.max(0, tonumber(e.n) or 1), math.max(0, tonumber(e.c) or 0), tonumber(e.t) or 0
        if e.k == "buy" and n > 0 then
            lots[e.name] = lots[e.name] or {}
            table.insert(lots[e.name], { name = e.name, n = n, each = c / n, t = t })
        elseif e.k == "sell" and n > 0 then
            local each = c / n
            local d = out.deposits[e.name] or { paid = 0, back = 0, listings = 0 }
            out.deposits[e.name] = d
            d.back = d.back + (tonumber(e.back) or 0)
            local q = lots[e.name] or {}
            local left = n
            while left > 0 and #q > 0 do
                local lot = q[1]
                local take = math.min(left, lot.n)
                out.matched[#out.matched + 1] = { name = e.name, n = take, cost = lot.each * take, income = each * take,
                    bought = lot.t, sold = t, held = math.max(0, t - lot.t), profit = (each - lot.each) * take }
                lot.n, left = lot.n - take, left - take
                if lot.n <= 0 then table.remove(q, 1) end
            end
            if left > 0 then out.unmatched[#out.unmatched + 1] = { name = e.name, n = left, income = each * left, t = t } end
        elseif e.k == "dep" then
            local d = out.deposits[e.name] or { paid = 0, back = 0, listings = 0 }
            out.deposits[e.name] = d
            d.paid, d.listings = d.paid + c, d.listings + 1
            if n > 0 then d.each = c / n end
        end
    end
    for _, q in pairs(lots) do
        for _, lot in ipairs(q) do if lot.n > 0 then out.open[#out.open + 1] = lot end end
    end
    table.sort(out.open, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.name < b.name end)
    return out
end

-- What's still held, oldest first: { { name, n, cost, days, listings,
-- lost } } with days held over `long`. deposits from TD.Reconcile.
function TD.Unsold(open, deposits, now, long)
    local by, order = {}, {}
    for _, lot in ipairs(open or {}) do
        local u = by[lot.name]
        if not u then
            u = { name = lot.name, n = 0, cost = 0, since = lot.t }
            by[lot.name] = u
            order[#order + 1] = u
        end
        u.n, u.cost, u.since = u.n + lot.n, u.cost + lot.each * lot.n, math.min(u.since, lot.t)
    end
    local out = {}
    for _, u in ipairs(order) do
        u.days = math.floor(math.max(0, (now or Now()) - u.since) / TD.DAY)
        local d = deposits and deposits[u.name]
        u.listings = d and d.listings or 0
        u.lost = d and math.max(0, d.paid - d.back) or 0
        if u.days >= (long or TD.LONG_HELD) then out[#out + 1] = u end
    end
    table.sort(out, function(a, b) if a.days ~= b.days then return a.days > b.days end return a.name < b.name end)
    return out
end

-- Gold tied up in what's held: per item { name, n, cost, days, goldDays,
-- worth, change, carry } and totals { cost, goldDays, worth, priced, carry }.
-- worth(name) -> copper each or nil; rate is a share a week (your own guess
-- of what tied-up gold costs you), or nil. Pure but for worth.
function TD.Carry(open, now, worth, rate)
    local rows, tot = {}, { cost = 0, goldDays = 0, worth = 0, priced = 0, n = 0, carry = 0, unpriced = 0 }
    for _, u in ipairs(TD.Unsold(open, nil, now, 0)) do
        u.goldDays = u.cost * u.days
        local each = worth and worth(u.name)
        if each then
            u.worth = each * u.n
            u.change = u.worth - u.cost
            tot.worth, tot.priced = tot.worth + u.worth, tot.priced + u.cost
        else
            tot.unpriced = tot.unpriced + 1
        end
        if rate and rate > 0 then u.carry = u.cost * rate * u.days / 7; tot.carry = tot.carry + u.carry end
        tot.cost, tot.goldDays, tot.n = tot.cost + u.cost, tot.goldDays + u.goldDays, tot.n + u.n
        rows[#rows + 1] = u
    end
    table.sort(rows, function(a, b) if a.goldDays ~= b.goldDays then return a.goldDays > b.goldDays end return a.name < b.name end)
    return rows, tot
end

---------------------------------------------------------------------------
-- Lowest safe price (8088) and scenarios (8085). Pure.
---------------------------------------------------------------------------

-- o = { cost (each), stack (items per listing), deposit (per listing, or
-- nil when unknown), listings (how many times you expect to list it, 1 when
-- it sells first time), depositBack (the deposit comes back with a sale),
-- cut (share), profit (wanted each, optional) }.
-- { each, cutEach, depositEach, costEach } or nil.
function TD.MinPrice(o)
    local cost = tonumber(o.cost)
    local cut = tonumber(o.cut) or 0
    if not cost or cost < 0 or cut >= 1 or cut < 0 then return nil end
    local stack = math.max(1, math.floor(tonumber(o.stack) or 1))
    local listings = math.max(1, math.floor(tonumber(o.listings) or 1))
    local lostListings = o.depositBack and (listings - 1) or listings
    local deposit = tonumber(o.deposit) or 0
    local depositEach = deposit * lostListings / stack
    local want = math.max(0, tonumber(o.profit) or 0)
    local each = (cost + depositEach + want) / (1 - cut)
    return { each = each, cutEach = each * cut, depositEach = depositEach, costEach = cost, counted = o.deposit ~= nil }
end

-- Profit each at each sale price: sells = { { label, price } }. Rows
-- { label, price, net, profit, margin }, in the order given.
function TD.Scenarios(cost, sells, cut, depositEach)
    local rows = {}
    for _, s in ipairs(sells or {}) do
        local price = tonumber(s.price)
        if price and price > 0 then
            local net = price * (1 - (cut or 0)) - (depositEach or 0)
            local profit = cost and (net - cost) or nil
            rows[#rows + 1] = { label = s.label, price = price, net = net, profit = profit,
                margin = (cost and cost > 0) and profit / cost or nil }
        end
    end
    return rows
end

-- The sale prices to compare: your range (low, middle half, median, high,
-- newest) and any you give. Pure.
function TD.ScenarioPrices(r, extra)
    local out = {}
    if r then
        if r.n >= 2 then out[#out + 1] = { label = L["lowest seen"], price = r.low } end
        if r.n >= 3 then out[#out + 1] = { label = L["low quarter"], price = r.q1 } end
        if r.n >= 2 then out[#out + 1] = { label = L["median"], price = r.median } end
        if r.n >= 3 then out[#out + 1] = { label = L["high quarter"], price = r.q3 } end
        if r.n >= 2 then out[#out + 1] = { label = L["highest seen"], price = r.high } end
        out[#out + 1] = { label = L["newest"], price = r.latest }
    end
    for _, p in ipairs(extra or {}) do out[#out + 1] = { label = L["your price"], price = p } end
    return out
end

---------------------------------------------------------------------------
-- Price data check (8089). Pure on the book.
---------------------------------------------------------------------------

-- book = AuctionPrices' book; vendorSell(id) -> what a merchant pays or nil;
-- journalNames = { [name] = true } you traded. { counts = { [kind] = n },
-- items = { { kind, id, house, detail } }, total }. Kinds: broken, future,
-- order, old, once, swings, odd, cheap, noname, unpriced.
function TD.Inspect(book, today, o)
    o = o or {}
    local out = { counts = {}, items = {}, total = 0 }
    local function Add(kind, id, house, detail)
        out.counts[kind] = (out.counts[kind] or 0) + 1
        out.items[#out.items + 1] = { kind = kind, id = id, house = house, detail = detail }
    end
    local fresh = o.fresh or 14
    local seenIds = {}
    for house, items in pairs(type(book) == "table" and type(book.houses) == "table" and book.houses or {}) do
        for id, h in pairs(type(items) == "table" and items or {}) do
            out.total = out.total + 1
            seenIds[id] = true
            local good, broken, future, order = {}, false, false, false
            local prev
            for _, e in ipairs(type(h) == "table" and h or {}) do
                if type(e) ~= "table" or type(e[1]) ~= "number" or type(e[2]) ~= "number" or e[2] <= 0 then
                    broken = true
                else
                    if e[1] > today then future = true end
                    if prev and e[1] <= prev then order = true end
                    prev = e[1]
                    good[#good + 1] = e
                end
            end
            if type(h) ~= "table" then broken = true end
            if broken then Add("broken", id, house) end
            if future then Add("future", id, house) end
            if order then Add("order", id, house) end
            local last = good[#good]
            if last then
                if today - last[1] > fresh then Add("old", id, house, today - last[1]) end
                if #good == 1 then Add("once", id, house) end
                local prices = {}
                for i = math.max(1, #good - 29), #good do prices[#prices + 1] = good[i][2] end
                table.sort(prices)
                local med = TD.Quantile(prices, 0.5)
                if #prices >= 3 and med and med > 0 then
                    local odd = 0
                    for i = math.max(1, #good - 29), #good do
                        local p = good[i][2]
                        if p >= med * TD.OUTLIER or p <= med / TD.OUTLIER then odd = odd + 1 end
                    end
                    if odd > 0 then Add("odd", id, house, odd) end
                    local lo, hi = prices[1], prices[#prices]
                    if odd == 0 and lo > 0 and hi / lo > (o.swing or 1.6) then Add("swings", id, house) end
                end
                local v = o.vendorSell and o.vendorSell(id)
                if v and last[2] < v then Add("cheap", id, house, v) end
            end
            if type(book.names) == "table" and type(book.names[id]) ~= "string" then Add("noname", id, house) end
        end
    end
    local find = o.find
    for name in pairs(o.journalNames or {}) do
        local id = find and find(name)
        if not id or not seenIds[id] then Add("unpriced", id, nil, name) end
    end
    table.sort(out.items, function(a, b)
        if a.kind ~= b.kind then return a.kind < b.kind end
        if tostring(a.id) ~= tostring(b.id) then return tostring(a.id) < tostring(b.id) end
        return tostring(a.house) < tostring(b.house)
    end)
    return out
end

---------------------------------------------------------------------------
-- Gold report (8090). Pure.
---------------------------------------------------------------------------

-- o = { days (Spending's day totals, or nil when that record is off),
-- journal (Spending's list, or nil), today, span (days, nil for all) }.
-- { money = Spending.Totals or nil, trades = { bought, spentBuying, sold,
-- income, cut, deposits, back, lost, realized, unmatched, matched, best,
-- worst } or nil }.
function TD.Report(o)
    local out = {}
    local SP = E.Spending
    if o.days and SP and SP.Totals then out.money = SP.Totals(o.days, o.today, o.span) end
    if o.journal then
        local from = o.span and (o.today - o.span + 1) * TD.DAY or nil
        local list = {}
        for _, e in ipairs(o.journal) do
            if type(e) == "table" and (not from or (tonumber(e.t) or 0) >= from) then list[#list + 1] = e end
        end
        local tr = { bought = 0, spentBuying = 0, sold = 0, income = 0, cut = 0, deposits = 0, back = 0, n = #list }
        for _, e in ipairs(list) do
            local n, c = tonumber(e.n) or 1, tonumber(e.c) or 0
            if e.k == "buy" then tr.bought, tr.spentBuying = tr.bought + n, tr.spentBuying + c
            elseif e.k == "sell" then
                tr.sold, tr.income, tr.cut = tr.sold + n, tr.income + c, tr.cut + (tonumber(e.cut) or 0)
                tr.back = tr.back + (tonumber(e.back) or 0)
            elseif e.k == "dep" then tr.deposits = tr.deposits + c end
        end
        tr.lost = math.max(0, tr.deposits - tr.back)
        -- Matching uses the whole journal, so a sale in the span finds a buy from before it.
        local rec = TD.Reconcile(o.journal)
        tr.realized, tr.matched, tr.unmatched = 0, 0, 0
        local byItem = {}
        for _, m in ipairs(rec.matched) do
            if not from or m.sold >= from then
                tr.realized, tr.matched = tr.realized + m.profit, tr.matched + m.n
                byItem[m.name] = (byItem[m.name] or 0) + m.profit
            end
        end
        for _, u in ipairs(rec.unmatched) do
            if not from or u.t >= from then tr.unmatched = tr.unmatched + u.n end
        end
        for name, p in pairs(byItem) do
            if not tr.best or p > tr.best.profit or (p == tr.best.profit and name < tr.best.name) then tr.best = { name = name, profit = p } end
            if not tr.worst or p < tr.worst.profit or (p == tr.worst.profit and name < tr.worst.name) then tr.worst = { name = name, profit = p } end
        end
        if tr.best and tr.worst and tr.best.name == tr.worst.name then tr.worst = nil end
        out.trades = tr
    end
    return out
end

---------------------------------------------------------------------------
-- Game glue
---------------------------------------------------------------------------

local function Journal()
    local SP = E.Spending
    if not (SP and SP.Journal) or E:GetSetting("recordTrades") ~= true then return nil end
    return SP.Journal().list
end

local function Worth(name)
    local A, W = AP(), E.Wealth
    local id = A and A:Find(name)
    if not (id and W and W.PricesOf) then return nil end
    return W.Best(W.PricesOf(id))
end

local function VendorSell(id)
    if not GetItemInfo then return nil end
    local v = E.Plain(select(11, GetItemInfo(id)))
    return type(v) == "number" and v > 0 and v or nil
end

-- The deposit for one listing of an item: what your journal saw last
-- (per item, times the stack), else the one you set, else nil.
function TD:DepositFor(name, stack)
    local list = Journal()
    for i = #(list or {}), 1, -1 do
        local e = list[i]
        if type(e) == "table" and e.k == "dep" and e.name == name and (tonumber(e.n) or 0) > 0 and tonumber(e.c) then
            return e.c / e.n * (stack or 1), "seen"
        end
    end
    local set = tonumber(TD.Store().fees.deposit)
    if set then return set, "set" end
    return nil
end

-- Your sale mail has shown a deposit coming back with a sale.
function TD:DepositComesBack()
    for _, e in ipairs(Journal() or {}) do
        if type(e) == "table" and e.k == "sell" and (tonumber(e.back) or 0) > 0 then return true end
    end
    return false
end

function TD:Cut()
    local set = tonumber(TD.Store().fees.cut)
    if set then return set, "set" end
    local A = AP()
    return A and A.CUT[A.HouseHere()] or 0.05, "documented"
end

-- What an item cost you: your average buy from the journal, else a craft's
-- materials at your prices, else nil.
function TD:CostOf(id, name)
    local SP = E.Spending
    local list = Journal()
    if list and SP and SP.Positions then
        for _, p in ipairs(SP.Positions(list)) do
            if p.name == name and p.bought > 0 then return p.avg, "journal" end
        end
    end
    local CP = E.CraftProfit
    for _, recipes in pairs(CP and CP.Recipes and CP:Recipes() or {}) do
        local r = type(recipes) == "table" and recipes[id]
        if type(r) == "table" and type(r.r) == "table" then
            local cost = 0
            for rid, n in pairs(r.r) do
                local each = CP.Cost and CP.Cost(rid)
                if not each then cost = nil; break end
                cost = cost + each * n
            end
            if cost then return cost / math.max(1, tonumber(r.made) or 1), "craft" end
        end
    end
    return nil
end

-- "<item> cost 2g stack 20 relists 1 sell 3g 4g" -> item text and the parts. Pure.
function TD.ParseArgs(rest)
    rest = " " .. tostring(rest or "") .. " "
    local words = { "cost", "stack", "relists", "sell", "below", "above", "off", "remove" }
    local first, firstWord
    for _, w in ipairs(words) do
        local s = rest:lower():find("%s" .. w .. "%s")
        if s and (not first or s < first) then first, firstWord = s, w end
    end
    local item = (first and rest:sub(1, first) or rest):gsub("^%s+", ""):gsub("%s+$", "")
    local tail = first and rest:sub(first) or ""
    local out = { item = item, sells = {} }
    local key
    for tok in tail:gmatch("%S+") do
        local lw = tok:lower()
        local isWord = false
        for _, w in ipairs(words) do if lw == w then isWord = true end end
        if isWord then
            key = lw
            if lw == "off" or lw == "remove" then out[lw] = true end
        elseif key == "cost" or key == "below" or key == "above" then
            out[key] = TD.ParseMoney(tok); key = nil
        elseif key == "sell" then
            local p = TD.ParseMoney(tok)
            if p then out.sells[#out.sells + 1] = p end
        elseif key == "stack" or key == "relists" then
            out[key] = tonumber(tok); key = nil
        end
    end
    out.first = firstWord
    return out
end

local function FindItem(text)
    local A = AP()
    if not A then return nil end
    local id = A:Find(text)
    if not id then
        local CQ = E.CraftQueue
        id = CQ and CQ.Find and CQ:Find(text) or nil
    end
    return id
end

---------------------------------------------------------------------------
-- Commands (sub-commands of /ag market)
---------------------------------------------------------------------------

function TD:WatchCommand(rest)
    local store = TD.Store()
    local drop = tostring(rest or ""):match("^%s*remove%s+(.-)%s*$") or tostring(rest or ""):match("^%s*off%s+(.-)%s*$")
    local args = drop and { item = drop, remove = true } or TD.ParseArgs(rest)
    if args.item ~= "" then
        local id = FindItem(args.item)
        if not id then return Say(L["Which item? Shift-click it or type its name as the auction house shows it."]) end
        if args.remove or args.off then
            if TD.Unwatch(store, id) then return Say((L["%s is off your watchlist."]):format(Name(id))) end
            return Say((L["%s isn't on your watchlist."]):format(Name(id)))
        end
        local ok, why = TD.Watch(store, id)
        if ok then
            Say((L["Watching %s. /ag market watch shows your list; prices come from the auction pages you browse."]):format(Name(id)))
        elseif why == "already" then
            Say((L["%s is on your watchlist already."]):format(Name(id)))
        else
            Say((L["Your watchlist is full (%d items). Take one off first: /ag market watch remove <item>."]):format(TD.MAX_WATCH))
        end
        return
    end
    local ids = TD.Watched(store)
    if #ids == 0 then return Say(L["Nothing on your watchlist. Add an item: /ag market watch <item>."]) end
    Say(L["Your watchlist, from your own auction scans:"])
    for _, id in ipairs(ids) do Out(self:WatchLine(id)) end
end

function TD:RangeCommand(rest)
    local days = tonumber(tostring(rest or ""):match("%s(%d+)%s*$"))
    local text = days and tostring(rest):gsub("%s+%d+%s*$", "") or rest
    days = days and math.max(1, math.min(days, 45)) or TD.RANGE_DAYS
    local id = FindItem(text)
    if not id then return Say(L["Which item? Shift-click it or type its name as the auction house shows it."]) end
    local A = AP()
    local any = false
    for _, house in ipairs({ "Alliance", "Horde", "Neutral" }) do
        -- 9.0 (9195): the days you excluded as outliers are left out, and said so.
        local ACC = E.Accounting
        local h, gone = A:History(id, house), 0
        if ACC and ACC.History then h, gone = ACC:History(id, house) end
        local r = TD.Range(h, A.Today(), days)
        if r then
            if not any then Say((L["%s, the lowest price on each day you scanned it:"]):format(Name(id))) end
            any = true
            Out((L["%s house:"]):format(house == "Neutral" and L["neutral"] or L[house]))
            for _, l in ipairs(TD.RangeLines(r, days)) do Out("  " .. l) end
            if gone > 0 then Out("  " .. (L["%d days you excluded as outliers are left out."]):format(gone)) end
            -- 9.0 (9199): a plausible range for prices seen on few days or that swing.
            local iv = ACC and ACC.Interval and ACC.Interval(r, { swings = A:Risk(id, house) == "swings" })
            if iv and iv.n >= 2 and #iv.why > 0 then
                Out("  " .. (L["Plausible range: %s to %s (few or swinging days; /ag market uncertainty %s)."]):format(Money(iv.lo), Money(iv.hi), Name(id)))
            end
        end
    end
    if not any then return Say((L["No prices for %s in the last %d days. Search for it at an auction house."]):format(Name(id), days)) end
end

function TD:AlertCommand(rest)
    local args = TD.ParseArgs(rest)
    local store = TD.Store()
    if args.item == "" then
        local rows = {}
        for id, a in pairs(store.alerts) do if type(a) == "table" then rows[#rows + 1] = { id = id, a = a } end end
        table.sort(rows, function(x, y) return x.id < y.id end)
        if #rows == 0 then return Say(L["No price alerts. Set one: /ag market alert <item> below 2g (or above 5g)."]) end
        Say(L["Your price alerts (checked on the auction pages you browse):"])
        for _, r in ipairs(rows) do
            local parts = {}
            if r.a.below then parts[#parts + 1] = (L["under %s"]):format(Money(r.a.below)) end
            if r.a.above then parts[#parts + 1] = (L["over %s"]):format(Money(r.a.above)) end
            local line = ("%s: %s"):format(Name(r.id), table.concat(parts, ", "))
            if r.a.side then line = line .. " - " .. (r.a.side == "below" and L["under it now"] or L["over it now"]) end
            Out(line)
        end
        return
    end
    local id = FindItem(args.item)
    if not id then return Say(L["Which item? Shift-click it or type its name as the auction house shows it."]) end
    if args.off or args.remove then
        store.alerts[id] = nil
        return Say((L["No more alerts for %s."]):format(Name(id)))
    end
    if not args.below and not args.above then
        return Say(L["Say when: /ag market alert <item> below 2g, or above 5g 50s."])
    end
    for _, side in ipairs({ "below", "above" }) do
        if args[side] then
            local ok, why = TD.SetAlert(store, id, side, args[side])
            if not ok and why == "full" then
                return Say((L["You have %d alerts already. Clear one first: /ag market alert <item> off."]):format(TD.MAX_ALERTS))
            end
        end
    end
    local a = store.alerts[id]
    if a and a.below and a.above and a.below >= a.above then
        Out(L["Careful: your low alert is at or over your high one."])
    end
    Say((L["Alert set for %s. You'll hear in chat when a page you browse crosses it."]):format(Name(id)))
end

local function NeedsJournal()
    if E:GetSetting("recordTrades") == true then return false end
    Say(L["Turn on \"Keep an investment journal\" in the settings (Gear and bags), then open your mailbox after the auction house mails you."])
    return true
end

local function DaysText(days) return days == 1 and L["1 day"] or (L["%d days"]):format(days) end

function TD:CarryCommand(rest)
    if NeedsJournal() then return end
    local pct = tonumber(tostring(rest or ""):match("([%d%.]+)"))
    local rows, tot = TD.Carry(TD.Reconcile(Journal()).open, Now(), Worth, pct and pct / 100 or nil)
    if #rows == 0 then return Say(L["Every buy in your journal has been sold: no gold tied up."]) end
    Say((L["Gold tied up in %d items you bought and haven't sold: %s."]):format(tot.n, Money(tot.cost)))
    for i = 1, math.min(8, #rows) do
        local u = rows[i]
        local line = (L["%s: %d for %s, held %s"]):format(u.name, u.n, Money(u.cost), DaysText(u.days))
        if u.worth then line = line .. ", " .. (L["worth about %s now (%s)"]):format(Money(u.worth), Signed(u.change)) end
        if u.carry then line = line .. ", " .. (L["about %s at your rate"]):format(Money(u.carry)) end
        Out(line)
    end
    if tot.priced > 0 then Out((L["What has a price is worth about %s now against %s paid."]):format(Money(tot.worth), Money(tot.priced))) end
    if tot.unpriced > 0 then Out((L["%d without a price."]):format(tot.unpriced)) end
    if pct then
        Out((L["At your %s%% a week, holding has cost about %s so far (your own figure, not the game's)."]):format(pct, Money(tot.carry)))
    else
        Out(L["Add a rate to count what holding costs you: /ag market carry 2 (two percent a week, your own figure)."])
    end
    Out(L["Days held count from when your mailbox showed the buy."])
end

function TD:ReconcileCommand()
    if NeedsJournal() then return end
    local rec = TD.Reconcile(Journal())
    if #rec.matched == 0 and #rec.unmatched == 0 and #rec.open == 0 then
        return Say(L["Nothing in your journal yet: open your mailbox after you win or sell something at the auction house."])
    end
    Say(L["Your sales matched to the buys they came from (first bought, first sold):"])
    local total = 0
    for i = #rec.matched, 1, -1 do
        local m = rec.matched[i]
        total = total + m.profit
        if #rec.matched - i < 8 then
            Out((L["%s: %d bought for %s, sold for %s after the cut, %s later: %s"]):format(m.name, m.n, Money(m.cost), Money(m.income),
                DaysText(math.floor(m.held / TD.DAY)), Signed(m.profit)))
        end
    end
    if #rec.matched > 0 then Out((L["Matched sales in all: %s."]):format(Signed(total))) end
    if #rec.unmatched > 0 then
        local n, income = 0, 0
        for _, u in ipairs(rec.unmatched) do n, income = n + u.n, income + u.income end
        Out((L["%d sold with no buy in the journal (made, looted or bought before it was on): %s."]):format(n, Money(income)))
    end
    if #rec.open > 0 then
        local n = 0
        for _, lot in ipairs(rec.open) do n = n + lot.n end
        Out((L["%d bought and not sold yet: /ag market unsold."]):format(n))
    end
end

function TD:UnsoldCommand(rest)
    if NeedsJournal() then return end
    local long = tonumber(tostring(rest or ""):match("(%d+)")) or TD.LONG_HELD
    local rec = TD.Reconcile(Journal())
    local rows = TD.Unsold(rec.open, rec.deposits, Now(), long)
    if #rows == 0 then
        return Say((L["Nothing you bought has been held %s or more."]):format(DaysText(long)))
    end
    Say((L["Bought and held %s or more, longest first:"]):format(DaysText(long)))
    for i = 1, math.min(10, #rows) do
        local u = rows[i]
        local line = (L["%s: %d, held %s, cost %s"]):format(u.name, u.n, DaysText(u.days), Money(u.cost))
        if u.listings > 0 then line = line .. ", " .. (L["listed %d times"]):format(u.listings) end
        if u.lost > 0 then line = line .. ", " .. (L["%s in deposits not back"]):format(Money(u.lost)) end
        local each = Worth(u.name)
        if each then line = line .. ", " .. (L["worth about %s now"]):format(Money(each * u.n)) end
        Out(line)
    end
    Out(L["Worth a look: sell, keep or use them. /ag market minprice <item> gives the lowest price that doesn't lose."])
end

function TD:MinPriceCommand(rest)
    local args = TD.ParseArgs(rest)
    local id = args.item ~= "" and FindItem(args.item)
    if not id then return Say(L["Which item? /ag market minprice <item> [cost 2g] [stack 20] [relists 1]"]) end
    local name = Name(id)
    local cost, from = args.cost, "yours"
    if not cost then cost, from = self:CostOf(id, name) end
    if not cost then
        return Say((L["What did %s cost you? /ag market minprice %s cost 2g (each)."]):format(name, name))
    end
    local stack = args.stack or 1
    local deposit, dfrom = self:DepositFor(name, stack)
    local back = self:DepositComesBack()
    local cut, cfrom = self:Cut()
    local r = TD.MinPrice({ cost = cost, stack = stack, deposit = deposit, listings = 1 + (args.relists or 0), depositBack = back, cut = cut })
    if not r then return Say(L["That cost or cut can't be used."]) end
    Say((L["%s: list at %s each or more to not lose."]):format(name, Money(math.ceil(r.each))))
    local COST = { yours = L["the cost you gave"], journal = L["your average buy in the journal"], craft = L["its materials at your prices"],
        ledger = L["your cost of what you hold (/ag market costs)"] }
    Out((L["Cost %s each (%s)."]):format(Money(cost), COST[from] or from))
    Out((L["The house's cut: %d%% (%s), %s each."]):format(math.floor(cut * 100 + 0.5),
        cfrom == "set" and L["the one you set"] or L["what Forever guides give"], Money(r.cutEach)))
    if deposit then
        local src = dfrom == "seen" and L["as your journal saw it for this item"] or L["the one you set"]
        Out((L["Deposit %s a listing (%s); %s each counted."]):format(Money(deposit), src, Money(r.depositEach)))
        if back then Out(L["Your sale mail has shown the deposit coming back with a sale, so only listings that don't sell count."]) end
    else
        Out(L["No deposit counted: none seen in your journal. Set yours: /ag market fees deposit 10s."])
    end
    local A = AP()
    local p = A and A:Price(id)
    if p then
        local line = (L["Newest price at your house: %s"]):format(Money(p))
        line = line .. (p >= r.each and (" - " .. L["above it"]) or (" - " .. L["under it: selling now would lose"]))
        Out(line .. A:Note(id, nil, true) .. ".")
    end
end

function TD:ScenarioCommand(rest)
    local args = TD.ParseArgs(rest)
    local id = args.item ~= "" and FindItem(args.item)
    if not id then return Say(L["Which item? /ag market scenario <item> [cost 2g] [sell 3g 4g]"]) end
    local name = Name(id)
    local cost, from = args.cost, "yours"
    if not cost then cost, from = self:CostOf(id, name) end
    local cut = self:Cut()
    local deposit = self:DepositFor(name, 1)
    local depositEach = (deposit and not self:DepositComesBack()) and deposit or 0
    local prices = TD.ScenarioPrices(self:RangeOf(id), args.sells)
    if #prices == 0 then
        return Say((L["No prices for %s yet. Scan it, or give your own: /ag market scenario %s sell 3g 4g."]):format(name, name))
    end
    local rows = TD.Scenarios(cost, prices, cut, depositEach)
    Say((L["%s at different sale prices (after the %d%% cut):"]):format(name, math.floor(cut * 100 + 0.5)))
    if cost then
        Out((L["Cost %s each (%s)."]):format(Money(cost), from == "journal" and L["your average buy"] or from == "ledger" and L["your cost of what you hold"]
            or from == "craft" and L["its materials"] or L["yours"]))
    else
        Out(L["No cost known, so only what each sale brings is shown. Add one: cost 2g."])
    end
    local good = 0
    for _, r in ipairs(rows) do
        local line = (L["%s %s: %s after the cut"]):format(r.label, Money(r.price), Money(r.net))
        if r.profit then
            line = line .. ", " .. Signed(r.profit) .. " " .. L["each"]
            if r.margin then line = line .. (" (%+d%%)"):format(math.floor(r.margin * 100 + 0.5)) end
            if r.profit > 0 then good = good + 1 end
        end
        Out(line)
    end
    if cost then Out((L["%d of %d prices make a profit."]):format(good, #rows)) end
    Out(L["Prices are your own scans and figures; they change."])
end

function TD:FeesCommand(rest)
    rest = tostring(rest or ""):lower()
    local fees = TD.Store().fees
    if rest:match("^%s*reset") then
        TD.Store().fees = {}
        return Say(L["Your fees are back to the defaults."])
    end
    local dep = rest:match("deposit%s+(%S+)")
    local cut = rest:match("cut%s+([%d%.]+)")
    if dep then
        local c = TD.ParseMoney(dep)
        if not c then return Say(L["Write the deposit like 10s or 1g 5s."]) end
        fees.deposit = c
    end
    if cut then
        local pct = tonumber(cut)
        if not pct or pct < 0 or pct >= 100 then return Say(L["The cut is a percent from 0 to 99."]) end
        fees.cut = pct / 100
    end
    local c, cfrom = self:Cut()
    Say(L["The fees your trading figures use:"])
    Out((L["The house's cut: %d%% (%s)."]):format(math.floor(c * 100 + 0.5), cfrom == "set" and L["the one you set"]
        or L["5% at your faction's house, 15% at a neutral one, as Forever guides give"]))
    Out(fees.deposit and (L["Deposit: %s a listing when your journal hasn't seen one for the item."]):format(Money(fees.deposit))
        or L["Deposit: the one your journal saw for the item, else not counted."])
    Out(L["Change: /ag market fees deposit 10s, fees cut 5, fees reset."])
end

local KIND = {
    broken = L["entries that can't be read"], future = L["dated in the future (a clock change?)"],
    order = L["days out of order"], old = L["too old to use (scan again)"], once = L["seen on one day only"],
    odd = L["a day far off its usual price (a misread stack or a one-off listing?)"],
    swings = L["prices that swing a lot"], cheap = L["listed under what a merchant pays (worth a second look)"],
    noname = L["no name saved"], unpriced = L["traded but never priced"],
}
local KIND_ORDER = { "broken", "future", "order", "odd", "cheap", "old", "once", "swings", "unpriced", "noname" }

function TD:QualityCommand()
    local A = AP()
    local b = A and A:Book()
    local names = {}
    for _, e in ipairs(Journal() or {}) do if type(e) == "table" and type(e.name) == "string" then names[e.name] = true end end
    local res = TD.Inspect(b, A and A.Today() or Today(), { fresh = A and A.FRESH, swing = A and A.SWING, vendorSell = VendorSell,
        journalNames = names, find = function(n) return A and A:Find(n) end })
    if res.total == 0 and #res.items == 0 then
        return Say(L["No auction prices yet. Browse the auction house: every page you look at is saved."])
    end
    Say((L["Your price data: %d item prices across the houses."]):format(res.total))
    if #res.items == 0 then return Out(L["Nothing looks wrong."]) end
    for _, kind in ipairs(KIND_ORDER) do
        local n = res.counts[kind]
        if n then
            local ex = {}
            for _, it in ipairs(res.items) do
                if it.kind == kind and #ex < 3 then ex[#ex + 1] = it.id and Name(it.id) or tostring(it.detail) end
            end
            Out(("%d %s: %s"):format(n, KIND[kind], table.concat(ex, ", ")))
        end
    end
    Out(L["Prices only fix themselves when you scan again; /ag market range <item> shows an item's days."])
end

function TD:ReportCommand(rest)
    rest = tostring(rest or ""):lower()
    local span = tonumber(rest:match("(%d+)"))
    if not span and not rest:match("all") then span = 30 end
    local SP = E.Spending
    local days = (E:GetSetting("recordSpending") == true and SP and SP.Days) and SP.Days() or nil
    local rep = TD.Report({ days = days, journal = Journal(), today = Today(), span = span })
    local label = span and (L["The last %d days"]):format(span) or L["Everything recorded"]
    if not rep.money and not rep.trades then
        return Say(L["Turn on \"Record where your gold goes\" and \"Keep an investment journal\" (Settings, Gear and bags) for a report."])
    end
    Say((L["Your gold report: %s."]):format(label))
    if rep.money and SP.SummaryLines then
        if rep.money.days > 0 then
            for _, l in ipairs(SP.SummaryLines(rep.money, L["All your gold"])) do Out(l) end
        else
            Out(L["No gold recorded in that time."])
        end
    else
        Out(L["Turn on \"Record where your gold goes\" for income and costs of every kind."])
    end
    local tr = rep.trades
    if tr then
        if tr.n == 0 then
            Out(L["No auction mail in that time."])
        else
            Out((L["Auction house: bought %d for %s, sold %d for %s after the cut."]):format(tr.bought, Money(tr.spentBuying), tr.sold, Money(tr.income)))
            local fees = {}
            if tr.cut > 0 then fees[#fees + 1] = (L["%s to the house's cut"]):format(Money(tr.cut)) end
            if tr.lost > 0 then fees[#fees + 1] = (L["%s in deposits not back"]):format(Money(tr.lost)) end
            if #fees > 0 then Out((L["Fees: %s."]):format(table.concat(fees, ", "))) end
            if tr.matched > 0 then Out((L["Profit on %d sold items matched to their buys: %s."]):format(tr.matched, Signed(tr.realized))) end
            if tr.unmatched > 0 then Out((L["%d sold with no buy in the journal (made, looted or bought before it was on)."]):format(tr.unmatched)) end
            if tr.best and tr.best.profit > 0 then Out((L["Best: %s (%s)."]):format(tr.best.name, Signed(tr.best.profit))) end
            if tr.worst and tr.worst.profit < 0 then Out((L["Worst: %s (%s)."]):format(tr.worst.name, Signed(tr.worst.profit))) end
        end
    else
        Out(L["Turn on \"Keep an investment journal\" for your auction buys and sales."])
    end
    local PL = E.ProfessionLedger
    if PL and PL.Book and E:GetSetting("professionLedger") == true then
        local spent, earned = 0, 0
        for _, p in pairs(PL.Book() or {}) do
            if type(p) == "table" then spent, earned = spent + (tonumber(p.spent) or 0), earned + (tonumber(p.earned) or 0) end
        end
        if spent > 0 or earned > 0 then Out((L["Professions, all time: spent %s, earned %s."]):format(Money(spent), Money(earned))) end
    end
end

function TD:DeskCommand()
    Say(L["Your trading desk (advice from your own scans and mail; it never buys or sells):"])
    local n, a = 0, 0
    local store = TD.Store()
    for _ in pairs(store.watch) do n = n + 1 end
    for _ in pairs(store.alerts) do a = a + 1 end
    Out((L["Watching %d items, %d price alerts."]):format(n, a))
    Out(L["watch <item>, range <item>, alert <item> below||above <price>, alerts"])
    Out(L["carry, unsold, reconcile, report [days]: from your investment journal"])
    Out(L["minprice <item>, scenario <item>, fees, quality"])
end

local M = MI()
if M and M.SUB then
    M.SUB.desk = function() TD:DeskCommand() end
    M.SUB.watch = function(rest) TD:WatchCommand(rest) end
    M.SUB.range = function(rest) TD:RangeCommand(rest) end
    M.SUB.alert = function(rest) TD:AlertCommand(rest) end
    M.SUB.alerts = function() TD:AlertCommand("") end
    M.SUB.carry = function(rest) TD:CarryCommand(rest) end
    M.SUB.scenario = function(rest) TD:ScenarioCommand(rest) end
    M.SUB.reconcile = function() TD:ReconcileCommand() end
    M.SUB.unsold = function(rest) TD:UnsoldCommand(rest) end
    M.SUB.minprice = function(rest) TD:MinPriceCommand(rest) end
    M.SUB.fees = function(rest) TD:FeesCommand(rest) end
    M.SUB.quality = function() TD:QualityCommand() end
    M.SUB.report = function(rest) TD:ReportCommand(rest) end
    local cmd = E.slashCommands and E.slashCommands.market
    if cmd then
        cmd.help = L["gold to make and your market: sheet, crafts, materials, demand, confidence, vendor, farms, breakeven, replay; trading desk: /ag market desk"]
    end
    if M.DashboardCommand and not M.deskHooked then
        local dash = M.DashboardCommand
        M.DashboardCommand = function(self, ...)
            dash(self, ...)
            AetherGuide.Out("  " .. L["Trading desk (watchlist, alerts, unsold goods, gold report): /ag market desk."])
        end
        M.deskHooked = true
    end
end

---------------------------------------------------------------------------
-- Home: "Market watch" (order 96)
---------------------------------------------------------------------------

TD.CACHE = 20
local cache, cacheAt
function TD.HomeItems()
    local t = GetTime and GetTime() or Now()
    if cache and cacheAt and t - cacheAt < TD.CACHE then return cache end
    local items = {}
    for _, id in ipairs(TD.Watched(TD.Store())) do
        if #items >= 5 then break end
        local line = TD:WatchLine(id)
        items[#items + 1] = { text = line, icon = "Interface\\Icons\\INV_Misc_Coin_02",
            tip = function() return Name(id), { { text = line }, { text = "/ag market range " .. Name(id) } } end,
            click = function() TD:RangeCommand(tostring(id)) end }
    end
    cache, cacheAt = items, t
    return items
end
function TD.ForgetCache() cache, cacheAt = nil, nil end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "marketWatch", order = 96, head = L["Market watch"], items = TD.HomeItems })
end
