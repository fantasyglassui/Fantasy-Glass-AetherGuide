-- AetherGuide/GoldPlans.lua
-- 6.0 phase 06, advanced economy, from what you've measured yourself:
--   * Farming route comparison (6045): /ag farmroutes puts every loop you've
--     run (RouteProfit.lua), your named farming sessions (Economy.lua) and
--     your recorded farm runs (FarmCompare.lua) in one list, best gold an
--     hour first, with how sure each figure is (time measured, prices that
--     swing), what share is coins and the item that brings in the most.
--   * Opportunity cost (6044): /ag oppcost says what an hour on each of
--     them costs you against your best one; /ag oppcost <item> [count] says
--     whether to farm an item (how long your loops take for it, and what
--     you'd make on your best other farm in that time) or buy it.
--   * Gold goal planner (6043): /ag goldgoal 250 [in 7] sets a gold goal
--     (the same goals as /ag goals) and plans it: what selling your bags
--     brings, then hours on your best farm, with your daily spending (when
--     recorded) and the days you gave. The goals list and the dashboard
--     show the hours left.
--   * Price calendar (6048): /ag pricecal [item] reads your auction scans by
--     weekday: which days prices run high (sell) and low (buy), overall and
--     for one item. /ag pricecal week lays the coming days out as a
--     calendar: each day's usual prices, what you usually spend and take in
--     that weekday (when recorded) and the world events running.
-- The dashboard's home gets a "Your gold" row (worth, what to sell, goal,
-- best farm, price day), the side panel a Trading set at a vendor, the
-- auction house, the mailbox or the bank, and a loop's first step names
-- your best farm when this one makes less.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GP = {}
E.GoldPlans = GP

GP.SURE_MINUTES = 90    -- this much time measured: a figure you can go by
GP.ROUGH_MINUTES = 30   -- under this: a rough figure
GP.RISKY_SHARE = 0.5    -- more than this share of the value from swinging prices
GP.MIN_SCANS = 5        -- days of scans an item needs for the calendar
GP.MIN_WEEKDAYS = 3     -- weekdays it must have been seen on
GP.CAL_MIN = 3          -- scans a weekday needs before it's named

local function Now() return E.Now() end
local function Money(c) return E.Wealth and E.Wealth.Money(c) or tostring(math.floor(c or 0)) end

---------------------------------------------------------------------------
-- Farming route comparison (6045)
---------------------------------------------------------------------------

-- One loop's row from its RouteProfit entry. worth(id) -> copper each;
-- risky(id) -> true when its price swings. Pure.
function GP.LoopRow(id, e, worth, risky)
    local secs = tonumber(e.seconds) or 0
    if secs <= 0 then return nil end
    local coins = tonumber(e.money) or 0
    local value, unknown, riskyValue, top, topValue = 0, 0, 0, nil, 0
    for item, n in pairs(e.items or {}) do
        local w = worth(item)
        if w then
            local v = w * n
            value = value + v
            if risky and risky(item) then riskyValue = riskyValue + v end
            if v > topValue then top, topValue = item, v end
        else
            unknown = unknown + 1
        end
    end
    local total = value + coins
    return { id = id, kind = "loop", minutes = secs / 60, perHour = total * 3600 / secs, runs = tonumber(e.runs) or 0,
        coinShare = total > 0 and coins / total or 0, riskyShare = total > 0 and riskyValue / total or 0,
        top = top, topShare = total > 0 and topValue / total or 0, unknown = unknown }
end

-- Farming sessions with the same name, together: their time-weighted gold
-- an hour. Pure.
function GP.SessionRows(sessions)
    local by, out = {}, {}
    for _, s in ipairs(sessions or {}) do
        local m, ph = tonumber(s.minutes), tonumber(s.perHour)
        if m and m > 0 and ph then
            local key = tostring(s.name or "")
            local r = by[key]
            if not r then
                r = { id = key, name = s.name, kind = "session", minutes = 0, gold = 0, runs = 0, unknown = 0 }
                by[key] = r
                out[#out + 1] = r
            end
            r.minutes, r.gold, r.runs = r.minutes + m, r.gold + ph * m / 60, r.runs + 1
            r.unknown = math.max(r.unknown, tonumber(s.unknown) or 0)
        end
    end
    for _, r in ipairs(out) do r.perHour = r.gold * 60 / r.minutes; r.gold = nil end
    return out
end

-- How sure a row is: "good", "fair" or "rough", and whether its prices swing. Pure.
function GP.Sureness(row)
    local level = (row.minutes or 0) >= GP.SURE_MINUTES and "good" or (row.minutes or 0) >= GP.ROUGH_MINUTES and "fair" or "rough"
    return level, (row.riskyShare or 0) > GP.RISKY_SHARE
end

-- Every row, best gold an hour first, each with its share of the best. Pure.
function GP.Compare(rows)
    local list = {}
    for _, r in ipairs(rows or {}) do if tonumber(r.perHour) then list[#list + 1] = r end end
    table.sort(list, function(a, b)
        if a.perHour ~= b.perHour then return a.perHour > b.perHour end
        return tostring(a.id) < tostring(b.id)
    end)
    local best = list[1] and list[1].perHour or 0
    for _, r in ipairs(list) do r.ofBest = best > 0 and r.perHour / best or nil end
    return list
end

local function Risky(id)
    local AP = E.AuctionPrices
    return AP and AP.Risk and AP:Risk(id) ~= nil
end

-- Everything you've measured, from the game's saved data.
function GP:Rows()
    local rows = {}
    local RP = E.RouteProfit
    if RP and RP.Book then
        for id, e in pairs(RP:Book()) do
            if type(e) == "table" and (e.seconds or 0) >= (RP.MIN_TIME or 600) then
                rows[#rows + 1] = GP.LoopRow(id, e, RP.Worth, Risky)
            end
        end
    end
    local sessions = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.farmSessions
    for _, r in ipairs(GP.SessionRows(type(sessions) == "table" and sessions or {})) do rows[#rows + 1] = r end
    local FC = E.FarmCompare
    if FC and FC.Compare and FC.Runs then
        for _, e in ipairs(FC.Compare(FC:Runs())) do
            rows[#rows + 1] = { id = e.id, kind = "runs", minutes = e.minutes, perHour = e.perHour, runs = e.runs }
        end
    end
    return GP.Compare(rows)
end

function GP.RowName(r)
    if r.kind == "session" then return tostring(r.name or L["Farming"]) end
    local g = E.GetGuide and E:GetGuide(r.id)
    return g and g.title or tostring(r.id)
end

local KIND = { loop = L["loop"], session = L["session"], runs = L["recorded runs"] }
local SURE = { good = L["a sure figure"], fair = L["a fair figure"], rough = L["a rough figure"] }

local function ItemName(id)
    local AP = E.AuctionPrices
    return AP and AP.Name and AP:Name(id) or ("#" .. tostring(id))
end

function GP.RowLine(r)
    local sure, swings = GP.Sureness(r)
    local parts = { (L["%s an hour"]):format(Money(r.perHour)),
        (L["%d min"]):format(math.floor((r.minutes or 0) + 0.5)), SURE[sure] }
    if r.kind == "loop" and r.runs > 0 then parts[#parts + 1] = (L["%d min a round"]):format(math.floor(r.minutes / r.runs + 0.5)) end
    if r.coinShare and r.coinShare > 0 then parts[#parts + 1] = (L["%d%% coins"]):format(math.floor(r.coinShare * 100 + 0.5)) end
    if r.top and r.topShare >= 0.25 then
        parts[#parts + 1] = (L["%d%% from %s"]):format(math.floor(r.topShare * 100 + 0.5), ItemName(r.top))
    end
    if swings then parts[#parts + 1] = L["prices swing"] end
    if (r.unknown or 0) > 0 then parts[#parts + 1] = (L["%d items without a price"]):format(r.unknown) end
    return ("%s (%s): %s"):format(GP.RowName(r), KIND[r.kind] or r.kind, table.concat(parts, ", "))
end

-- Repeatable guides (loops) you have but haven't measured yet.
function GP:Unmeasured(rows)
    local seen, out = {}, {}
    for _, r in ipairs(rows) do seen[r.id] = true end
    local ok, all = pcall(E.GetAllGuides, E)
    for _, g in pairs(ok and type(all) == "table" and all or {}) do
        if type(g) == "table" and g.repeatable and g.id and not seen[g.id] then out[#out + 1] = g end
    end
    table.sort(out, function(a, b) return tostring(a.title or a.id) < tostring(b.title or b.id) end)
    return out
end

E:RegisterSlash("farmroutes", function(rest)
    -- 7.0 #7068: other farms to spread your time over (MarketIntel.lua).
    if tostring(rest or ""):lower():match("^%s*mix") and E.MarketIntel then return E.MarketIntel:DiversifyCommand() end
    local rows = GP:Rows()
    if #rows == 0 then
        E:Print(L["Nothing measured yet. Follow a gathering route or a gold farm for ten minutes, or time a farm with /ag farm start."])
    else
        E:Print(L["Your farms, best gold an hour first:"])
        for i = 1, math.min(10, #rows) do
            local r = rows[i]
            local line = ("%d. %s"):format(i, GP.RowLine(r))
            if i > 1 and r.ofBest then line = line .. (L[" - %d%% of your best"]):format(math.floor(r.ofBest * 100 + 0.5)) end
            AetherGuide.Out("  " .. line)
        end
    end
    local un = GP:Unmeasured(rows)
    if #un > 0 then
        local names = {}
        for i = 1, math.min(3, #un) do names[#names + 1] = tostring(un[i].title or un[i].id) end
        AetherGuide.Out("  " .. (L["Not measured yet (%d): %s."]):format(#un, table.concat(names, ", ")))
    end
end, L["your farming routes and sessions side by side, best gold an hour first, with how sure each is"])

---------------------------------------------------------------------------
-- Opportunity cost (6044)
---------------------------------------------------------------------------

-- What an hour on each row costs against the best one. Pure.
function GP.Opportunity(rows)
    local best = rows[1]
    local out = {}
    for i, r in ipairs(rows) do
        out[#out + 1] = { row = r, loss = (best and i > 1) and math.max(0, best.perHour - r.perHour) or 0 }
    end
    return out, best
end

-- Farm or buy `count` of an item? o = { count, rate (per hour on the loop),
-- loopPerHour, each (what one is worth), alt (gold an hour on your best
-- other farm), buy (price each to buy) }. Farming costs the hours times
-- what the alternative pays over what the loop's other loot pays. Pure.
function GP.FarmOrBuy(o)
    local hours = o.count / o.rate
    local other = math.max(0, (o.loopPerHour or 0) - o.rate * (o.each or 0))
    local farmCost = math.max(0, hours * ((o.alt or 0) - other))
    local buyCost = o.buy and o.buy * o.count or nil
    local verdict
    if buyCost then verdict = farmCost < buyCost and "farm" or "buy" end
    return { hours = hours, farmCost = farmCost, buyCost = buyCost, verdict = verdict }
end

-- The loop that gives most of an item an hour: row, rate. Pure on the book.
function GP.BestSource(book, id, minSeconds)
    local best, rate
    for gid, e in pairs(book or {}) do
        local n = type(e) == "table" and e.items and tonumber(e.items[id])
        local secs = type(e) == "table" and tonumber(e.seconds) or 0
        if n and n > 0 and secs >= (minSeconds or 600) then
            local r = n * 3600 / secs
            if not rate or r > rate then best, rate = gid, r end
        end
    end
    return best, rate
end

local function Hours(h)
    local m = math.floor(h * 60 + 0.5)
    if m < 60 then return (L["%d min"]):format(m) end
    return (L["%dh %dm"]):format(math.floor(m / 60), m % 60)
end
GP.Hours = Hours

E:RegisterSlash("oppcost", function(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local rows = GP:Rows()
    if rest == "" then
        if #rows < 2 then
            E:Print(L["Measure at least two farms first (/ag farmroutes lists what you have)."])
            return
        end
        local list, best = GP.Opportunity(rows)
        E:Print((L["Your best farm is %s at %s an hour. Each hour elsewhere costs you:"]):format(GP.RowName(best), Money(best.perHour)))
        for i = 2, math.min(8, #list) do
            AetherGuide.Out(("  %s: %s"):format(GP.RowName(list[i].row), Money(list[i].loss)))
        end
        return
    end
    local count = tonumber(rest:match("%s(%d+)$")) or 1
    local text = rest:gsub("%s%d+$", "")
    local AP = E.AuctionPrices
    local id = AP and AP:Find(text)
    if not id then E:Print(L["Which item? Shift-click it or type its name as the auction house shows it."]); return end
    local RP = E.RouteProfit
    local loop, rate = GP.BestSource(RP and RP:Book() or {}, id, RP and RP.MIN_TIME)
    local CP = E.CraftProfit
    local buy = CP and CP.Cost and CP.Cost(id)
    if not loop then
        E:Print((L["None of your measured loops gave you %s."]):format(ItemName(id)))
        if buy then AetherGuide.Out("  " .. (L["Buying %d costs about %s."]):format(count, Money(buy * count))) end
        return
    end
    local loopRow, alt
    for _, r in ipairs(rows) do
        if r.id == loop and r.kind == "loop" then loopRow = r elseif not alt then alt = r end
    end
    local each = RP.Worth(id)
    local res = GP.FarmOrBuy({ count = count, rate = rate, loopPerHour = loopRow and loopRow.perHour or 0, each = each,
        alt = alt and alt.perHour or 0, buy = buy })
    local g = E:GetGuide(loop)
    E:Print((L["%d %s: about %s on %s."]):format(count, ItemName(id), Hours(res.hours), g and g.title or tostring(loop)))
    if alt then
        AetherGuide.Out("  " .. (L["In that time %s would make %s; with the loop's other loot, farming costs you about %s."]):format(
            GP.RowName(alt), Money(alt.perHour * res.hours), Money(res.farmCost)))
    end
    if res.buyCost then
        local note = CP and CP.CostConfidence and AP and AP.ConfidenceNote and AP.ConfidenceNote(CP.CostConfidence(id), true) or ""
        AetherGuide.Out("  " .. (L["Buying them costs about %s: %s."]):format(Money(res.buyCost),
            res.verdict == "farm" and L["farm them"] or L["buy them"]) .. note)
    else
        AetherGuide.Out("  " .. L["No price to buy it seen yet: search it at the auction house."])
    end
end, L["what farming one thing costs you against your best farm (/ag oppcost <item> [count]: farm it or buy it)"])

---------------------------------------------------------------------------
-- Gold goal planner (6043)
---------------------------------------------------------------------------

-- The plan for a gold goal. o = { target, money, sell (what your bags
-- would bring), best = { name, perHour }, daily (spending a day), days
-- (left until the date you gave) }. { left, afterSale, hours, perDay,
-- spendMore, done }. Pure.
function GP.GoalPlan(o)
    local left = (o.target or 0) - (o.money or 0)
    local out = { left = left }
    if left <= 0 then out.done = true; return out end
    out.sell = math.min(left, o.sell or 0)
    local rest = left - out.sell
    if o.days and o.days > 0 and o.daily and o.daily > 0 then
        out.spendMore = o.daily * o.days
        rest = rest + out.spendMore
    end
    out.afterSale = rest
    if o.best and o.best.perHour and o.best.perHour > 0 then
        out.hours = rest / o.best.perHour
        if o.days and o.days > 0 then out.perDay = out.hours / o.days end
    end
    return out
end

local function GoldGoal()
    local G = E.Goals
    for i, goal in ipairs(G and G.List and G.List() or {}) do
        if goal.kind == "gold" then return goal, i end
    end
end

function GP:GoalFacts(goal)
    local W, SPd = E.Wealth, E.Spending
    local plan = W and W.SellPlanCached and W:SellPlanCached()
    local rows = self:Rows()
    local best = rows[1] and { name = GP.RowName(rows[1]), perHour = rows[1].perHour }
    if not best then
        local MT = E.MoneyTrend
        local ph = MT and MT.PerHour and MT:PerHour()
        if ph and ph > 0 then best = { name = L["your pace this session"], perHour = ph } end
    end
    local days = goal.by and math.max(0, (goal.by - Now()) / 86400) or nil
    local daily = SPd and E:GetSetting("recordSpending") == true and SPd.DailySpend(SPd.Days(), math.floor(Now() / 86400), 30) or nil
    return GP.GoalPlan({ target = goal.target, money = tonumber(E.Plain(GetMoney and GetMoney())) or 0,
        sell = plan and (plan.vendorTotal + plan.auctionTotal) or 0, best = best, daily = daily, days = days }), best, days
end

-- The goals list's next step for a gold goal.
function GP:NextText(goal)
    local ok, p, best = pcall(self.GoalFacts, self, goal)
    if not ok or p.done then return nil end
    if p.hours then
        return (L["About %s at %s (/ag goldgoal)."]):format(Hours(p.hours), best.name)
    end
    if (p.sell or 0) > 0 then return (L["Selling your bags brings %s (/ag sellplan)."]):format(Money(p.sell)) end
end

E:RegisterSlash("goldgoal", function(rest)
    rest = tostring(rest or ""):lower()
    local G = E.Goals
    if not G then return end
    local gold = tonumber(rest:match("^%s*(%d+)"))
    local inDays = tonumber(rest:match("in%s+(%d+)"))
    local goal = GoldGoal()
    if gold then
        if goal then
            goal.target = gold * 10000
        else
            local list = G.List()
            if #list >= G.MAX then E:Print(L["That's eight goals already: /ag goals clear 1 removes the first."]); return end
            goal = { kind = "gold", target = gold * 10000 }
            list[#list + 1] = goal
        end
        goal.by = inDays and (Now() + inDays * 86400) or nil
        E:Print((L["Gold goal: %s."]):format(Money(goal.target)))
    end
    if not goal then E:Print(L["Set one: /ag goldgoal 250, or /ag goldgoal 250 in 7 for a week."]); return end
    local p, best, days = GP:GoalFacts(goal)
    if p.done then E:Print((L["You have your %s."]):format(Money(goal.target))); return end
    E:Print((L["%s to go for %s:"]):format(Money(p.left), Money(goal.target)))
    local n = 0
    local function Step(text) n = n + 1; AetherGuide.Out(("  %d. %s"):format(n, text)) end
    if (p.sell or 0) > 0 then Step((L["Sell what /ag sellplan names: about %s."]):format(Money(p.sell))) end
    if p.spendMore then Step((L["Keep %s for your usual spending over those days."]):format(Money(p.spendMore))) end
    if p.hours then
        Step((L["Then about %s at %s (%s an hour)."]):format(Hours(p.hours), best.name, Money(best.perHour)))
        if p.perDay and days then Step((L["That's %s a day for %d days."]):format(Hours(p.perDay), math.ceil(days))) end
    elseif p.afterSale > 0 then
        Step(L["Measure a farm (/ag farm start) so the hours can be worked out."])
    end
end, L["a gold goal and the plan to reach it: what to sell and how long to farm (/ag goldgoal 250 in 7)"])

---------------------------------------------------------------------------
-- Price calendar (6048)
---------------------------------------------------------------------------

local function Weekday(day) return (day + 4) % 7 end

-- How each weekday's prices sit against an item's own average, over every
-- item with enough scans. histories = { { { day, price } } }. Returns
-- { [weekday 0-6] = { idx (+0.06 = 6% dearer), n } }, items used. Pure.
function GP.WeekdayIndex(histories)
    local sum, cnt, used = {}, {}, 0
    for _, h in pairs(histories or {}) do
        if type(h) == "table" and #h >= GP.MIN_SCANS then
            local days, total = {}, 0
            local nd = 0
            for _, e in ipairs(h) do
                total = total + e[2]
                local w = Weekday(e[1])
                if not days[w] then days[w] = true; nd = nd + 1 end
            end
            local mean = total / #h
            if nd >= GP.MIN_WEEKDAYS and mean > 0 then
                used = used + 1
                for _, e in ipairs(h) do
                    local w = Weekday(e[1])
                    sum[w], cnt[w] = (sum[w] or 0) + e[2] / mean, (cnt[w] or 0) + 1
                end
            end
        end
    end
    local out = {}
    for w = 0, 6 do
        if cnt[w] then out[w] = { idx = sum[w] / cnt[w] - 1, n = cnt[w] } end
    end
    return out, used
end

-- The dearest and cheapest weekdays with enough scans. Pure.
function GP.HighLow(index)
    local hi, lo
    for w = 0, 6 do
        local e = index[w]
        if e and e.n >= GP.CAL_MIN then
            if not hi or e.idx > index[hi].idx then hi = w end
            if not lo or e.idx < index[lo].idx then lo = w end
        end
    end
    return hi, lo
end

local function DayName(w)
    local AP = E.AuctionPrices
    local n = AP and AP.DAYS and AP.DAYS[w + 1]
    return n and L[n] or tostring(w)
end

local function Pct(x) local p = math.floor(x * 100 + 0.5); return (p >= 0 and "+" or "") .. p .. "%" end

function GP:Calendar(id)
    local AP = E.AuctionPrices
    local b = AP and AP:Book()
    local house = b and b.houses[AP.MyHouse()]
    if not house then return nil end
    if id then return GP.WeekdayIndex({ house[id] }) end
    return GP.WeekdayIndex(house)
end

function GP:CalendarLine()
    local index, used = self:Calendar()
    if not index or used == 0 then return nil end
    local hi, lo = GP.HighLow(index)
    if not hi or hi == lo then return nil end
    return (L["Prices run high on %s (%s), low on %s (%s)"]):format(DayName(hi), Pct(index[hi].idx), DayName(lo), Pct(index[lo].idx)), hi, lo
end

-- The coming days as a calendar (6.0 final #7): for each day, how prices
-- usually sit that weekday (a day to sell or to buy), what you usually spend
-- and take in on that weekday (Spending.lua, when you record it) and the
-- world events on the game's calendar that run that day (EventCountdown.lua).
-- Days are counted like the price book's (whole days since 1970).
GP.WEEK = 7
GP.HABIT_MIN = 2        -- recorded days a weekday needs before its spending is named

-- Average spent and taken in per weekday: { [w] = { spend, earn, n } }. Pure.
function GP.SpendByWeekday(days)
    local sum = {}
    for _, row in ipairs(days or {}) do
        local d = tonumber(row.d)
        if d then
            local w = Weekday(d)
            local e = sum[w] or { spend = 0, earn = 0, n = 0 }
            for _, v in pairs(row.s or {}) do e.spend = e.spend + (tonumber(v) or 0) end
            for _, v in pairs(row.e or {}) do e.earn = e.earn + (tonumber(v) or 0) end
            e.n = e.n + 1
            sum[w] = e
        end
    end
    local out = {}
    for w, e in pairs(sum) do
        if e.n >= GP.HABIT_MIN then out[w] = { spend = e.spend / e.n, earn = e.earn / e.n, n = e.n } end
    end
    return out
end

-- o = { today (day number), n, index (GP.WeekdayIndex), habits
-- (GP.SpendByWeekday), events = { { title, start, finish } } }. Returns
-- { { day, weekday, price = { idx, tag = "sell"|"buy"|nil }, habit, events =
-- { { title, kind = "starts"|"ends"|"on" } } } }. Pure.
function GP.WeekAhead(o)
    local out = {}
    local index = o.index or {}
    local hi, lo = GP.HighLow(index)
    if hi == lo then hi, lo = nil, nil end
    for i = 0, (o.n or GP.WEEK) - 1 do
        local day = o.today + i
        local w = Weekday(day)
        local row = { day = day, weekday = w, events = {} }
        local e = index[w]
        if e and e.n >= GP.CAL_MIN then
            row.price = { idx = e.idx, tag = (w == hi and "sell") or (w == lo and "buy") or nil }
        end
        row.habit = o.habits and o.habits[w] or nil
        local from, to = day * 86400, (day + 1) * 86400
        for _, ev in ipairs(o.events or {}) do
            local st, fi = tonumber(ev.start), tonumber(ev.finish)
            if st and fi and st < to and fi > from then
                local kind = (st >= from and "starts") or (fi <= to and "ends") or "on"
                row.events[#row.events + 1] = { title = ev.title, kind = kind }
            end
        end
        table.sort(row.events, function(a, b) return tostring(a.title) < tostring(b.title) end)
        out[#out + 1] = row
    end
    return out
end

local EVENT_WORD = { starts = L["%s starts"], ends = L["%s ends"], on = L["%s on"] }

-- One day as a line: "Friday Dec 11: prices +6%, a day to sell; you usually
-- spend 2g and take in 9g; Darkmoon Faire starts". Pure on the row.
function GP.DayLine(row, label)
    local parts = {}
    local p = row.price
    if p then
        local pct = Pct(p.idx)
        parts[#parts + 1] = p.tag == "sell" and (L["prices %s, a day to sell"]):format(pct)
            or p.tag == "buy" and (L["prices %s, a day to buy"]):format(pct)
            or (L["prices %s"]):format(pct)
    end
    if row.habit then
        parts[#parts + 1] = (L["you usually spend %s and take in %s"]):format(Money(row.habit.spend), Money(row.habit.earn))
    end
    for _, ev in ipairs(row.events or {}) do parts[#parts + 1] = (EVENT_WORD[ev.kind] or "%s"):format(ev.title) end
    if #parts == 0 then parts[1] = L["nothing known yet"] end
    return (L["%s: %s"]):format(label or DayName(row.weekday), table.concat(parts, "; "))
end

local function DayLabel(day, i)
    local D = E.Dates
    local when = D and D.Date and D:Date(day * 86400 + 43200) or ""
    local name = i == 0 and L["Today"] or i == 1 and L["Tomorrow"] or DayName(Weekday(day))
    return when ~= "" and (name .. " " .. when) or name
end
GP.DayLabel = DayLabel

-- The coming week, as rows (see WeekAhead).
function GP:Week(n)
    local AP = E.AuctionPrices
    local today = AP and AP.Today and AP.Today() or math.floor(Now() / 86400)
    local index = (self:Calendar()) or {}
    local SPd = E.Spending
    local habits = SPd and SPd.Days and E:GetSetting("recordSpending") == true and GP.SpendByWeekday(SPd.Days()) or nil
    local EC = E.EventCountdown
    local okE, events = false, nil
    if EC and EC.Read then okE, events = pcall(EC.Read) end
    return GP.WeekAhead({ today = today, n = n or GP.WEEK, index = index, habits = habits, events = okE and events or {} })
end

function GP:WeekLines(n)
    local lines = {}
    for i, row in ipairs(self:Week(n)) do lines[#lines + 1] = GP.DayLine(row, DayLabel(row.day, i - 1)) end
    return lines
end

E:RegisterSlash("pricecal", function(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local AP = E.AuctionPrices
    if not AP then return end
    if rest:lower() == "week" then
        E:Print(L["The coming week:"])
        for _, l in ipairs(GP:WeekLines()) do AetherGuide.Out("  " .. l) end
        if E:GetSetting("recordSpending") ~= true then AetherGuide.Out("  " .. L["Turn on \"Record where your gold goes\" to see what you usually spend each day."]) end
        return
    end
    local id = rest ~= "" and AP:Find(rest) or nil
    if rest ~= "" and not id then E:Print(L["Which item? Shift-click it or type its name as the auction house shows it."]); return end
    local index, used = GP:Calendar(id)
    if not index or used == 0 then
        E:Print(L["Not enough scans yet: browse the auction house on different days of the week (5 days or more per item)."])
        return
    end
    local head = id and (L["%s by weekday, against its own average:"]):format(ItemName(id))
        or (L["Prices by weekday, from %d items you've scanned:"]):format(used)
    E:Print(head)
    local parts = {}
    for w = 0, 6 do
        local e = index[w]
        parts[#parts + 1] = e and ("%s %s"):format(DayName(w), Pct(e.idx)) or ("%s -"):format(DayName(w))
    end
    AetherGuide.Out("  " .. table.concat(parts, ", "))
    local hi, lo = GP.HighLow(index)
    if hi and lo and hi ~= lo then
        AetherGuide.Out("  " .. (L["Sell on %s, buy on %s."]):format(DayName(hi), DayName(lo)))
    else
        AetherGuide.Out("  " .. L["No weekday stands out yet: scan on more days."])
    end
    local today = Weekday(AP.Today())
    local t = index[today]
    if t then AetherGuide.Out("  " .. (L["Today (%s): %s against the average."]):format(DayName(today), Pct(t.idx))) end
    if not id then AetherGuide.Out("  " .. L["/ag pricecal week shows the coming days with your spending and the world events."]) end
end, L["when auction prices run high and low by weekday, from your own scans (/ag pricecal <item> for one, week for the coming days)"])

---------------------------------------------------------------------------
-- The goals list, the dashboard, the tracker and the side panel
---------------------------------------------------------------------------

-- A loop's first step: your best farm, when this one makes less.
E:RegisterNoteLine("farmOpportunity", function(step, guide, idx)
    if type(guide) ~= "table" or not guide.repeatable or idx ~= 1 then return nil end
    local ok, rows = pcall(GP.Rows, GP)
    if not ok or #rows < 2 then return nil end
    local mine
    for _, r in ipairs(rows) do if r.kind == "loop" and r.id == guide.id then mine = r end end
    local best = rows[1]
    if not mine or mine == best or best.perHour <= mine.perHour then return nil end
    return E:ThemeText(L["|cffffd966Your best farm:|r "]) .. (L["%s, %s an hour (this one: %s)"]):format(
        GP.RowName(best), Money(best.perHour), Money(mine.perHour))
end, 17)

GP.CACHE = 20   -- seconds the dashboard's row is kept
local cache, cacheAt

local COIN = "Interface\\Icons\\INV_Misc_Coin_01"
local function Run(word, arg)
    local c = E.slashCommands and E.slashCommands[word]
    if c and c.fn then c.fn(arg or "") end
end

-- Plain lines as the dashboard's tooltip lines. Pure.
function GP.TipLines(list)
    local out = {}
    for _, t in ipairs(list or {}) do out[#out + 1] = { text = t } end
    return out
end
local TipLines = GP.TipLines

-- The dashboard home's "Your gold" chips.
function GP.HomeItems()
    local t = GetTime and GetTime() or Now()
    if cache and cacheAt and t - cacheAt < GP.CACHE then return cache end
    local items = {}
    local W = E.Wealth
    if W then
        local okW, s, lines = pcall(W.Lines, W)
        if okW then
            items[#items + 1] = { text = (L["Worth %s"]):format(Money(s.total)), icon = COIN,
                tip = function() return (L["You're worth about %s:"]):format(Money(s.total)), TipLines(lines) end,
                click = function() Run("wealth") end }
        end
        local okP, plan = pcall(W.SellPlanCached, W)
        local sum = okP and W.PlanSummary(plan)
        if sum then
            items[#items + 1] = { text = (L["Sell: %s"]):format(Money(plan.vendorTotal + plan.auctionTotal)),
                icon = "Interface\\Icons\\INV_Misc_Bag_08",
                tip = function() return L["What to sell"], TipLines({ sum }) end, click = function() Run("sellplan") end }
        end
    end
    local goal = GoldGoal()
    if goal then
        local ok, p = pcall(GP.GoalFacts, GP, goal)
        if ok and not p.done then
            items[#items + 1] = { text = p.hours and (L["Goal: %s"]):format(Hours(p.hours)) or (L["Goal: %s to go"]):format(Money(p.left)),
                icon = "Interface\\Icons\\INV_Misc_Coin_02",
                tip = function() return (L["Gold goal: %s."]):format(Money(goal.target)), TipLines({ (L["%s to go for %s:"]):format(Money(p.left), Money(goal.target)) }) end,
                click = function() Run("goldgoal") end }
        end
    end
    local okR, rows = pcall(GP.Rows, GP)
    if okR and rows[1] then
        items[#items + 1] = { text = (L["Best: %s an hour"]):format(Money(rows[1].perHour)), icon = "Interface\\Icons\\INV_Misc_Map_01",
            tip = function() return L["Your farms, best gold an hour first:"], TipLines({ GP.RowLine(rows[1]) }) end,
            click = function() Run("farmroutes") end }
    end
    local okC, line, hi = pcall(GP.CalendarLine, GP)
    if okC and line then
        items[#items + 1] = { text = (L["Sell on %s"]):format(DayName(hi)), icon = "Interface\\Icons\\INV_Misc_Note_01",
            tip = function()
                local list = { line }
                local okW, week = pcall(GP.WeekLines, GP, 3)
                for _, l in ipairs(okW and week or {}) do list[#list + 1] = l end
                return L["Price calendar"], TipLines(list)
            end, click = function() Run("pricecal", "week") end }
    end
    local SPd = E.Spending
    if SPd and E:GetSetting("recordSpending") == true then
        local tot = SPd.Totals(SPd.Days(), math.floor(Now() / 86400), 7)
        if tot.days > 0 then
            items[#items + 1] = { text = (L["Spent this week: %s"]):format(Money(tot.spent)), icon = COIN,
                tip = function() return L["Where your gold went"], TipLines(SPd.SummaryLines(tot, L["The last 7 days"])) end,
                click = function() Run("expenses", "7") end }
        end
    end
    cache, cacheAt = items, t
    return items
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "wealth", order = 59, head = L["Your gold"], items = GP.HomeItems })
end
