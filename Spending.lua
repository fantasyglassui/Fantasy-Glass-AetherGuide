-- AetherGuide/Spending.lua
-- 6.0 phase 06, advanced economy:
--   * Where your gold goes (6046): with "Record where your gold goes" on,
--     every change of your money is put down to what was going on when it
--     happened: a repair, a trainer, an auction deposit or a buy, a flight,
--     postage or cash on delivery, a vendor, a trade, a bank slot; money in
--     from quests, loot, vendor sales, auction sales (their mail), other mail
--     and trades. Totals are kept by day for 90 days. /ag expenses [days]
--     shows them; /ag expenses clear empties them.
--   * Investment journal (6042): with "Keep an investment journal" on, the
--     auction house's mail is read when you open your mailbox (what you won
--     and what you sold, with the house's cut), and each listing's deposit
--     is noted. /ag invest says per item what you paid, what it brought in
--     and whether it paid off, and what what's left is worth now.
-- Both are off until you turn them on, are kept per character and capped.
-- The moments come from MoneyTrend.lua (quests, loot, merchant, trainer,
-- flight master); this adds the auction house, the mailbox, trades, the
-- bank and repairs.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = {}
E.Spending = SP

SP.KEEP_DAYS = 90
SP.KEEP_TRADES = 300
SP.WINDOW = 3           -- seconds a click (repair, listing, taking mail) still counts

local function Now() return E.Now() end
local function Money(c) return E.Wealth and E.Wealth.Money(c) or tostring(c) end

E:RegisterSetting({
    key = "recordSpending", section = "gear", default = false,
    label = L["Record where your gold goes"],
    tooltip = L["Put every change of your money down to repairs, training, the auction house, flights, mail, vendors and so on, kept by day for 90 days. /ag expenses shows it; /ag expenses clear empties it."],
})
E:RegisterSetting({
    key = "recordTrades", section = "gear", default = false,
    label = L["Keep an investment journal"],
    tooltip = L["Note what you win and sell at the auction house (from its mail) and your deposits, so /ag invest can say whether a buy paid off. The last 300 entries are kept; /ag invest clear empties it."],
})

---------------------------------------------------------------------------
-- Where gold goes (pure)
---------------------------------------------------------------------------

SP.SPEND = { "repairs", "training", "deposits", "auctions", "flights", "mail", "vendor", "trades", "bank", "other" }
SP.EARN = { "quests", "loot", "vendor", "auctions", "mail", "trades", "other" }
SP.NAMES = {
    repairs = L["repairs"], training = L["training"], deposits = L["auction deposits"], auctions = L["the auction house"],
    flights = L["flights"], mail = L["mail"], vendor = L["vendors"], trades = L["trades"], bank = L["bank slots"],
    other = L["other"], quests = L["quests"], loot = L["loot"],
}

-- Which category a change of money belongs to. ctx = { quest, loot,
-- merchant, trainer, taxi, repair, auction, post, mail, mailKind, trade,
-- bank }. Returns "spend" or "earn", and the category.
function SP.Classify(delta, ctx)
    ctx = ctx or {}
    if delta < 0 then
        if ctx.repair then return "spend", "repairs" end
        if ctx.trainer then return "spend", "training" end
        if ctx.taxi then return "spend", "flights" end
        if ctx.auction then return "spend", ctx.post and "deposits" or "auctions" end
        if ctx.mail then return "spend", "mail" end
        if ctx.trade then return "spend", "trades" end
        if ctx.merchant then return "spend", "vendor" end
        if ctx.bank then return "spend", "bank" end
        return "spend", "other"
    end
    if ctx.quest then return "earn", "quests" end
    if ctx.loot then return "earn", "loot" end
    if ctx.mail then return "earn", ctx.mailKind == "auction" and "auctions" or "mail" end
    if ctx.trade then return "earn", "trades" end
    if ctx.merchant then return "earn", "vendor" end
    return "earn", "other"
end

-- Add an amount to a day's totals. days = { { d, s = {}, e = {} } },
-- oldest first; the oldest are dropped past keep. Pure on the list.
function SP.Add(days, day, kind, cat, amount, keep)
    local last = days[#days]
    if not last or last.d ~= day then
        last = { d = day, s = {}, e = {} }
        days[#days + 1] = last
    end
    local t = kind == "spend" and last.s or last.e
    t[cat] = (t[cat] or 0) + math.abs(amount)
    while #days > (keep or SP.KEEP_DAYS) do table.remove(days, 1) end
    return days
end

-- Totals over the last `span` days up to `day` (all days when span is nil):
-- { spent, earned, s = { cat = copper }, e = {}, days }. Pure.
function SP.Totals(days, day, span)
    local out = { spent = 0, earned = 0, s = {}, e = {}, days = 0 }
    for _, row in ipairs(days or {}) do
        if not span or row.d > day - span then
            out.days = out.days + 1
            for k, v in pairs(row.s or {}) do out.s[k] = (out.s[k] or 0) + v; out.spent = out.spent + v end
            for k, v in pairs(row.e or {}) do out.e[k] = (out.e[k] or 0) + v; out.earned = out.earned + v end
        end
    end
    return out
end

-- "repairs 40% (4g 10s), training 30% (3g)": the biggest first. Pure.
function SP.Shares(by, total, n)
    if not total or total <= 0 then return nil end
    local list = {}
    for k, v in pairs(by) do if v > 0 then list[#list + 1] = { k = k, v = v } end end
    table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.k < b.k end)
    local parts = {}
    for i, e in ipairs(list) do
        if i > (n or 6) then break end
        parts[#parts + 1] = ("%s %d%% (%s)"):format(SP.NAMES[e.k] or e.k, math.floor(e.v * 100 / total + 0.5), Money(e.v))
    end
    return table.concat(parts, ", ")
end

-- Spending a day, on average, over the last `span` days with a record. Pure.
function SP.DailySpend(days, day, span)
    local t = SP.Totals(days, day, span)
    if t.days == 0 then return nil end
    return t.spent / t.days
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------

local function Days()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.spending) ~= "table" then AetherGuideCharDB.spending = {} end
    return AetherGuideCharDB.spending
end
SP.Days = Days

local function Journal()
    if type(AetherGuideCharDB) ~= "table" then return { list = {}, seen = {} } end
    local j = AetherGuideCharDB.investments
    if type(j) ~= "table" then j = {}; AetherGuideCharDB.investments = j end
    j.list = type(j.list) == "table" and j.list or {}
    j.seen = type(j.seen) == "table" and j.seen or {}
    return j
end
SP.Journal = Journal

---------------------------------------------------------------------------
-- What's going on (the moments MoneyTrend doesn't know)
---------------------------------------------------------------------------

SP.open = {}        -- auction, mail, trade, bank
SP.at = {}          -- repair, post, take: when you last did it
SP.mailKind = nil   -- what the mail you last took was ("auction" or "mail")
SP.pendingPost = nil

function SP:Context(t)
    local MT = E.MoneyTrend
    local ctx = (MT and MT.Context) and MT:Context(t) or { now = t }
    for _, k in ipairs({ "auction", "mail", "trade", "bank" }) do ctx[k] = self.open[k] end
    local function Recent(k) return self.at[k] and t - self.at[k] <= SP.WINDOW end
    ctx.repair = Recent("repair") or (InRepairMode and InRepairMode() and true) or nil
    ctx.post = Recent("post") or nil
    if ctx.mail then ctx.mailKind = Recent("take") and self.mailKind or nil end
    return ctx
end

function SP:Money(delta, t)
    t = t or Now()
    if delta == 0 then return end
    local kind, cat = SP.Classify(delta, self:Context(t))
    if E:GetSetting("recordSpending") == true then
        SP.Add(Days(), math.floor(t / 86400), kind, cat, delta)
    end
    if cat == "deposits" and E:GetSetting("recordTrades") == true and self.pendingPost
        and t - self.pendingPost.at <= 10 then
        SP.Note(Journal(), { t = t, k = "dep", name = self.pendingPost.name, n = self.pendingPost.n, c = -delta })
    end
    return kind, cat
end

---------------------------------------------------------------------------
-- Investment journal (pure on the journal)
---------------------------------------------------------------------------

-- Add an entry: { t, k = "buy"|"sell"|"dep", name, n, c, back (deposit
-- returned with a sale) }; the oldest dropped past keep.
function SP.Note(j, entry, keep)
    if type(entry.name) ~= "string" or entry.name == "" then return false end
    j.list[#j.list + 1] = entry
    while #j.list > (keep or SP.KEEP_TRADES) do table.remove(j.list, 1) end
    return true
end

-- An auction mail's fingerprint, the same each time you open the mailbox:
-- its kind, item, buyer or seller, amount and the hour it came.
function SP.Fingerprint(kind, name, who, bid, arrived)
    return table.concat({ tostring(kind), tostring(name), tostring(who), tostring(bid), tostring(math.floor(arrived / 3600)) }, "|")
end

-- Seen already? Checks the hour before and after too (the mail's time left
-- is rounded by the game).
function SP.Seen(seen, kind, name, who, bid, arrived)
    for _, d in ipairs({ 0, -3600, 3600 }) do
        if seen[SP.Fingerprint(kind, name, who, bid, arrived + d)] then return true end
    end
    return false
end

-- One auction mail: an entry for the journal, or nil. inv = { kind, name,
-- who, bid, deposit, cut, count }.
function SP.FromInvoice(inv, t)
    if inv.kind == "buyer" and tonumber(inv.bid) then
        return { t = t, k = "buy", name = inv.name, n = tonumber(inv.count) or 1, c = inv.bid }
    elseif inv.kind == "seller" and tonumber(inv.bid) then
        return { t = t, k = "sell", name = inv.name, n = tonumber(inv.count) or 1,
            c = inv.bid - (tonumber(inv.cut) or 0), back = tonumber(inv.deposit) or 0, cut = tonumber(inv.cut) or 0 }
    end
end

-- Per item: { name, bought, cost, sold, income, deposits, result, left,
-- avg }. result is what the sales brought in over what the sold ones cost,
-- less deposits not returned; left is how many you still hold. Pure.
function SP.Positions(list)
    local by, order = {}, {}
    for _, e in ipairs(list or {}) do
        local p = by[e.name]
        if not p then
            p = { name = e.name, bought = 0, cost = 0, sold = 0, income = 0, deposits = 0, back = 0, last = 0 }
            by[e.name] = p
            order[#order + 1] = p
        end
        local n, c = tonumber(e.n) or 1, tonumber(e.c) or 0
        if e.k == "buy" then p.bought, p.cost = p.bought + n, p.cost + c
        elseif e.k == "sell" then p.sold, p.income, p.back = p.sold + n, p.income + c, p.back + (tonumber(e.back) or 0)
        elseif e.k == "dep" then p.deposits = p.deposits + c end
        p.last = math.max(p.last, tonumber(e.t) or 0)
    end
    for _, p in ipairs(order) do
        p.avg = p.bought > 0 and p.cost / p.bought or 0
        p.lost = math.max(0, p.deposits - p.back)
        p.result = p.income - p.avg * math.min(p.sold, p.bought) - p.lost
        p.left = math.max(0, p.bought - p.sold)
    end
    table.sort(order, function(a, b) if a.last ~= b.last then return a.last > b.last end return a.name < b.name end)
    return order
end

---------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------

local P = function(v) return E.Plain(v) end

local function InvoiceAt(i)
    if not GetInboxInvoiceInfo then return nil end
    local ok, kind, name, who, bid, _, deposit, cut, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
    if not ok then return nil end
    kind = P(kind)
    if kind ~= "buyer" and kind ~= "seller" then return nil end
    return { kind = kind, name = P(name), who = P(who), bid = tonumber(P(bid)), deposit = tonumber(P(deposit)),
        cut = tonumber(P(cut)), count = tonumber(P(count)) }
end

function SP:ReadMail(t)
    if E:GetSetting("recordTrades") ~= true or not GetInboxNumItems then return 0 end
    t = t or Now()
    local j = Journal()
    local added = 0
    for i = 1, (tonumber(P(GetInboxNumItems())) or 0) do
        local inv = InvoiceAt(i)
        local daysLeft = GetInboxHeaderInfo and tonumber(P(select(7, GetInboxHeaderInfo(i))))
        if inv and type(inv.name) == "string" and daysLeft then
            local arrived = t - (30 - daysLeft) * 86400
            if not SP.Seen(j.seen, inv.kind, inv.name, inv.who, inv.bid, arrived) then
                j.seen[SP.Fingerprint(inv.kind, inv.name, inv.who, inv.bid, arrived)] = t
                local entry = SP.FromInvoice(inv, t)
                if entry and SP.Note(j, entry) then added = added + 1 end
            end
        end
    end
    -- Fingerprints of mail that has expired by now are forgotten.
    for k, at in pairs(j.seen) do if type(at) ~= "number" or t - at > 31 * 86400 then j.seen[k] = nil end end
    return added
end

local lastMoney
local function OnMoney()
    local now = tonumber(P(GetMoney and GetMoney()))
    if not now then return end
    if lastMoney then SP:Money(now - lastMoney) end
    lastMoney = now
end

local function Hook(name, fn)
    if hooksecurefunc and type(_G[name]) == "function" then hooksecurefunc(name, E:Guard("spending", fn)) end
end

local function NotePost()
    SP.at.post = Now()
    local name, _, count
    if GetAuctionSellItemInfo then name, _, count = GetAuctionSellItemInfo() end
    name = P(name)
    if type(name) == "string" then SP.pendingPost = { name = name, n = tonumber(P(count)) or 1, at = Now() } end
end

local function NoteTake(i)
    SP.at.take = Now()
    local inv = InvoiceAt(i)
    SP.mailKind = inv and inv.kind == "seller" and "auction" or "mail"
end

Hook("RepairAllItems", function() SP.at.repair = Now() end)
Hook("StartAuction", NotePost)
Hook("PostAuction", NotePost)
Hook("TakeInboxMoney", NoteTake)
Hook("AutoLootMailItem", NoteTake)
Hook("TakeInboxItem", NoteTake)

local FLAGS = {
    AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
    MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail", false },
    TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
    BANKFRAME_OPENED = { "bank", true }, BANKFRAME_CLOSED = { "bank", false },
}
for event, f in pairs(FLAGS) do
    E:OnGameEvent(event, "Spending", function()
        if f[2] then SP.open[f[1]] = true
        elseif C_Timer and C_Timer.After then
            -- Money can land just after the window closes.
            C_Timer.After(1, function() SP.open[f[1]] = nil end)
        else SP.open[f[1]] = nil end
        local panel = E.SidePanel
        if f[2] and panel and panel.Refresh then pcall(panel.Refresh, panel) end
    end)
end
E:OnGameEvent("PLAYER_MONEY", "Spending", OnMoney)
E:OnGameEvent("PLAYER_ENTERING_WORLD", "Spending", function() lastMoney = tonumber(P(GetMoney and GetMoney())) end)
E:OnGameEvent("MAIL_INBOX_UPDATE", "Spending", function() pcall(SP.ReadMail, SP) end)

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

function SP.SummaryLines(t, label)
    local out = {}
    out[#out + 1] = (L["%s: spent %s, earned %s, %s overall."]):format(label, Money(t.spent), Money(t.earned),
        (t.earned - t.spent >= 0 and "+" or "") .. Money(t.earned - t.spent))
    local s = SP.Shares(t.s, t.spent)
    if s then out[#out + 1] = L["Spent on: "] .. s end
    local e = SP.Shares(t.e, t.earned)
    if e then out[#out + 1] = L["Earned from: "] .. e end
    return out
end

E:RegisterSlash("expenses", function(rest)
    rest = tostring(rest or ""):lower()
    if rest:match("^%s*clear") then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.spending = nil end
        E:Print(L["Your spending record was cleared."])
        return
    end
    if E:GetSetting("recordSpending") ~= true then
        E:Print(L["Turn on \"Record where your gold goes\" in the settings (Gear and bags); from then on every change of your money is sorted. /ag money shows this session."])
        return
    end
    local span = tonumber(rest:match("(%d+)"))
    if not span and not rest:match("all") then span = 30 end
    local t = SP.Totals(Days(), math.floor(Now() / 86400), span)
    if t.days == 0 then E:Print(L["Nothing recorded yet: spend or earn some gold first."]); return end
    local label = span and (L["The last %d days"]):format(span) or L["Everything recorded"]
    local lines = SP.SummaryLines(t, label)
    E:Print(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end, L["where your gold went: repairs, training, auctions, flights and more (/ag expenses 7, all or clear)"])

local function ItemWorth(name)
    local AP, W = E.AuctionPrices, E.Wealth
    local id = AP and AP.Find and AP:Find(name)
    if not (id and W) then return nil end
    local a, v, _, conf = W.PricesOf(id)
    local note = (a and (not v or a >= v) and AP.ConfidenceNote) and AP.ConfidenceNote(conf, true) or ""
    return W.Best(a, v), note
end

E:RegisterSlash("invest", function(rest)
    if tostring(rest or ""):lower():match("^%s*clear") then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.investments = nil end
        E:Print(L["Your investment journal was cleared."])
        return
    end
    if E:GetSetting("recordTrades") ~= true then
        E:Print(L["Turn on \"Keep an investment journal\" in the settings (Gear and bags), then open your mailbox after the auction house mails you."])
        return
    end
    local list = SP.Positions(Journal().list)
    if #list == 0 then E:Print(L["Nothing in your journal yet: open your mailbox after you win or sell something at the auction house."]); return end
    E:Print(L["Your auction buys and sales, newest first:"])
    local total = 0
    for i, p in ipairs(list) do
        total = total + p.result
        if i <= 8 then
            local parts = {}
            if p.bought > 0 then parts[#parts + 1] = (L["bought %d for %s"]):format(p.bought, Money(p.cost)) end
            if p.sold > 0 then parts[#parts + 1] = (L["sold %d for %s after the cut"]):format(p.sold, Money(p.income)) end
            if p.lost > 0 then parts[#parts + 1] = (L["%s in deposits not back"]):format(Money(p.lost)) end
            local verdict
            if p.sold > 0 then
                verdict = p.result >= 0 and (L["paid off: +%s"]):format(Money(p.result)) or (L["lost %s"]):format(Money(-p.result))
            end
            if p.left > 0 then
                local each, note = ItemWorth(p.name)
                parts[#parts + 1] = each and ((L["%d left, worth about %s now"]):format(p.left, Money(each * p.left)) .. (note or ""))
                    or (L["%d left"]):format(p.left)
            end
            AetherGuide.Out(("  %s: %s%s"):format(p.name, table.concat(parts, ", "), verdict and (" - " .. verdict) or ""))
        end
    end
    AetherGuide.Out("  " .. (L["In all: %s on what you've sold."]):format((total >= 0 and "+" or "") .. Money(total)))
end, L["your auction buys and sales and whether they paid off (/ag invest clear empties it)"])
