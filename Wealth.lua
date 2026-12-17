-- AetherGuide/Wealth.lua
-- 6.0 phase 06, advanced economy:
--   * Personal wealth (6041): /ag wealth adds up your gold, what's in your
--     bags and what's in your bank (counted each time you open it), valued
--     at the prices you've seen: your own auction scans after the house's
--     cut, or the game's vendor price, whichever pays more. Your other
--     characters on this realm are added up too. With "Keep a daily wealth
--     record" on, your worth is noted once a day (the last 120 days), so the
--     summary says how it moved over a week and a month.
--   * Inventory liquidation advisor (6047): /ag sellplan goes through your
--     bags and says what to sell to a vendor, what to put on the auction
--     house (and when, if one weekday pays clearly more) and what to keep:
--     things your route or a quest still needs, materials for a craft of
--     yours that sells at a profit, and items you set as a goal.
-- Builds on ProfessionAlts.lua (bags and bank), AuctionPrices.lua (your
-- scans), Bags.lua (what your route needs) and CraftProfit.lua.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local W = {}
E.Wealth = W

W.KEEP_DAYS = 120       -- days of the wealth record
W.AUCTION_GAIN = 1.25   -- the auction house must pay this much more than a vendor
W.AUCTION_MIN = 2000    -- and at least this much more for the whole stack (copper)
W.WAIT_GAIN = 0.10      -- a weekday this much dearer is worth waiting for

local function Now() return E.Now() end
function W.Money(c)
    local MT = E.MoneyTrend
    if MT and MT.Format then return MT.Format(c) end
    return tostring(math.floor((c or 0) + 0.5)) .. "c"
end
local Money = W.Money

E:RegisterSetting({
    key = "wealthHistory", section = "gear", default = false,
    label = L["Keep a daily wealth record"],
    tooltip = L["Note what your gold, bags and bank are worth once a day, so /ag wealth can say how it moved. Kept for 120 days on this computer; /ag wealth clear empties it."],
})

---------------------------------------------------------------------------
-- Prices (what an item would fetch)
---------------------------------------------------------------------------

-- Auction price after the house's cut, the vendor price, the auction
-- price's risk ("few", "swings" or nil) and its rating (AP:Confidence, 7.0
-- #7064), from what you've seen.
function W.PricesOf(id)
    local AP = E.AuctionPrices
    local auction, risk, conf
    local ok, p = pcall(function() return AP and AP:Price(id) end)
    if ok and p then
        auction = p * (1 - (AP.CUT[AP.MyHouse()] or 0.05))
        risk = AP.Risk and (AP:Risk(id))
        conf = AP.Confidence and AP:Confidence(id)
    end
    local vendor
    if GetItemInfo then
        local v = E.Plain(select(11, GetItemInfo(id)))
        if type(v) == "number" and v > 0 then vendor = v end
    end
    return auction, vendor, risk, conf
end

-- How sure a list of valued items is: copper valued at each rating level
-- ({ high, medium, low }, a merchant's price counts as high). Pure but for price.
function W.SureShares(items, price)
    price = price or W.PricesOf
    local out = { high = 0, medium = 0, low = 0, total = 0 }
    for _, it in ipairs(items or {}) do
        local a, v, _, conf = price(it.id)
        local level = "high"
        if a and (not v or a >= v) then level = conf and conf.level or "low" end
        if level == "none" then level = "low" end
        out[level] = (out[level] or 0) + (it.value or 0)
        out.total = out.total + (it.value or 0)
    end
    return out
end

-- "Prices: 70% sure, 20% fair, 10% rough." or nil. Pure.
function W.SureLine(sh)
    if not sh or sh.total <= 0 then return nil end
    local function P(x) return math.floor(x / sh.total * 100 + 0.5) end
    return (L["How sure the values are: %d%% sure, %d%% fair, %d%% rough."]):format(P(sh.high), P(sh.medium), P(sh.low))
end

-- The better of the two prices, or nil when neither is known. Pure.
function W.Best(auction, vendor)
    if auction and vendor then return math.max(auction, vendor) end
    return auction or vendor
end

-- What a holding ({ [id] = count }) is worth: total, kinds without a price,
-- and the items by value { { id, n, value } }, dearest first. Pure but for
-- the price function: price(id) -> auction, vendor.
function W.Worth(holding, price)
    price = price or W.PricesOf
    local total, unknown, list = 0, 0, {}
    for id, n in pairs(holding or {}) do
        n = tonumber(n) or 0
        local each = W.Best(price(id))
        if each then
            total = total + each * n
            list[#list + 1] = { id = id, n = n, value = each * n }
        elseif n > 0 then
            unknown = unknown + 1
        end
    end
    table.sort(list, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.id < b.id end)
    return total, unknown, list
end

---------------------------------------------------------------------------
-- Your wealth
---------------------------------------------------------------------------

local function Me()
    local PA = E.ProfAlts
    if not (PA and PA.Me) then return nil end
    local ok, c, key = pcall(PA.Me, PA)
    if ok then return c, key end
end

local function LiveBags()
    local PA = E.ProfAlts
    if PA and PA.ReadBags then
        local ok, bags = pcall(PA.ReadBags, { 0, 1, 2, 3, 4 })
        if ok then return bags end
    end
    local c = Me()
    return c and c.bags or {}
end

-- { money, bags, bank, bankAt, items = { by value }, unknown, total }.
-- read = { money, bags, bank, bankAt } (the game's by default); price as for Worth.
function W.Read(read, price)
    local money = tonumber(read.money) or 0
    local all = {}
    for id, n in pairs(read.bags or {}) do all[id] = (all[id] or 0) + n end
    for id, n in pairs(read.bank or {}) do all[id] = (all[id] or 0) + n end
    local bags, unknownBags = W.Worth(read.bags, price)
    local bank, unknownBank = W.Worth(read.bank, price)
    local _, _, items = W.Worth(all, price)
    return { money = money, bags = bags, bank = bank, bankAt = read.bankAt, hasBank = read.bank ~= nil,
        unknown = unknownBags + unknownBank, items = items, total = money + bags + bank }
end

-- 9.0 (9197): everything you hold, priced or not: { [id] = count } from your
-- bags and your bank as last seen.
function W:Holding()
    local c = Me()
    local all = {}
    for _, part in ipairs({ LiveBags() or {}, c and c.bank or {} }) do
        for id, n in pairs(part) do
            id, n = tonumber(id), tonumber(n)
            if id and n and n > 0 then all[id] = (all[id] or 0) + n end
        end
    end
    return all
end

function W:Mine()
    local c = Me()
    return W.Read({ money = tonumber(E.Plain(GetMoney and GetMoney())) or 0, bags = LiveBags(),
        bank = c and c.bank, bankAt = c and c.bankTime })
end

-- Your other characters on this realm and faction: gold, and their bags
-- and banks as last seen. { n, money, goods }. Pure on the saved tables.
function W.Others(chars, gold, me, price)
    local mine = chars[me] or {}
    local out = { n = 0, money = 0, goods = 0 }
    for key, c in pairs(chars or {}) do
        if key ~= me and type(c) == "table" and (not mine.realm or c.realm == mine.realm)
            and (not mine.faction or c.faction == mine.faction) then
            out.n = out.n + 1
            out.goods = out.goods + W.Worth(c.bags, price) + W.Worth(c.bank, price)
            local g = gold[key]
            out.money = out.money + (type(g) == "table" and tonumber(g.money) or 0)
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The daily record (only with the setting on)
---------------------------------------------------------------------------

local function Log()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.wealthLog) ~= "table" then AetherGuideCharDB.wealthLog = {} end
    return AetherGuideCharDB.wealthLog
end
W.Log = Log

-- Note today's worth: one row a day (the latest replaces it), oldest
-- dropped past keep. Pure on the list.
function W.Note(list, day, total, money, keep)
    local last = list[#list]
    if last and last.d == day then
        last.v, last.m = total, money
    else
        list[#list + 1] = { d = day, v = total, m = money }
    end
    while #list > (keep or W.KEEP_DAYS) do table.remove(list, 1) end
    return list
end

-- The change since `days` ago: copper, and the day it's from. Pure.
function W.Change(list, day, days, now)
    local from
    for i = #list, 1, -1 do
        if list[i].d <= day - days then from = list[i]; break end
    end
    if not from then
        if list[1] and list[1].d < day then from = list[1] else return nil end
    end
    return now - from.v, from.d
end

function W:Record(snap)
    if E:GetSetting("wealthHistory") ~= true then return end
    snap = snap or self:Mine()
    W.Note(Log(), math.floor(Now() / 86400), snap.total, snap.money)
end

---------------------------------------------------------------------------
-- Lines for chat and the dashboard
---------------------------------------------------------------------------

local function ItemName(id)
    local AP = E.AuctionPrices
    if AP and AP.Name then return AP:Name(id) end
    return "#" .. tostring(id)
end

function W:Lines()
    local s = self:Mine()
    local out = {}
    out[#out + 1] = (L["Gold: %s. Bags: %s."]):format(Money(s.money), Money(s.bags))
    if s.hasBank then
        local ago = s.bankAt and E.Ago(math.max(0, Now() - s.bankAt)) or "?"
        out[#out + 1] = (L["Bank: %s (counted %s ago)."]):format(Money(s.bank), ago)
    else
        out[#out + 1] = L["Bank: not counted yet. Open your bank once."]
    end
    if s.unknown > 0 then out[#out + 1] = (L["%d kinds of item have no price yet: search them at the auction house."]):format(s.unknown) end
    local sure = E:GetSetting("priceConfidence") ~= false and W.SureLine(W.SureShares(s.items))
    if sure then out[#out + 1] = sure end
    local top = {}
    for i = 1, math.min(3, #s.items) do
        top[#top + 1] = ("%s (%s)"):format(ItemName(s.items[i].id), Money(s.items[i].value))
    end
    if #top > 0 then out[#out + 1] = L["Most valuable: "] .. table.concat(top, ", ") end
    if E:GetSetting("wealthHistory") == true then
        local day = math.floor(Now() / 86400)
        local parts = {}
        for _, span in ipairs({ { 7, L["a week"] }, { 30, L["a month"] } }) do
            local d, from = W.Change(Log(), day, span[1], s.total)
            if d and (span[1] == 7 or from <= day - 30) then
                parts[#parts + 1] = (L["%s over %s"]):format((d >= 0 and "+" or "") .. Money(d), span[2])
            end
        end
        if #parts > 0 then out[#out + 1] = L["Change: "] .. table.concat(parts, ", ") .. "." end
    end
    local _, me = Me()
    if me and AetherGuideDB then
        local o = W.Others(AetherGuideDB.profChars or {}, AetherGuideDB.characters or {}, me)
        if o.n > 0 then
            out[#out + 1] = (L["Your other characters here (%d): %s in gold, %s in bags and banks."]):format(o.n, Money(o.money), Money(o.goods))
        end
    end
    return s, out
end

E:RegisterSlash("wealth", function(rest)
    -- 7.0 #7061: the balance sheet (MarketIntel.lua).
    if tostring(rest or ""):lower():match("^%s*sheet") and E.MarketIntel then return E.MarketIntel:SheetCommand() end
    if tostring(rest or ""):lower():match("^%s*clear") then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.wealthLog = nil end
        E:Print(L["Your wealth record was cleared."])
        return
    end
    local s, lines = W:Lines()
    W:Record(s)
    E:Print((L["You're worth about %s:"]):format(Money(s.total)))
    for _, line in ipairs(lines) do AetherGuide.Out("  " .. line) end
end, L["your gold, bags and bank, valued at the prices you've seen (/ag wealth clear empties the daily record)"])

---------------------------------------------------------------------------
-- Inventory liquidation advisor (6047)
---------------------------------------------------------------------------

-- One stack's advice: "keep", "vendor", "auction" or "hold" (no price
-- known), and why. it = { n, quality, keep (a reason), auction, vendor,
-- risk, bestDay, today, dayGain }. Pure.
function W.Advise(it)
    if it.keep then return "keep", it.keep end
    local n = tonumber(it.n) or 1
    if it.quality == 0 and it.vendor then return "vendor", L["a grey item"] end
    local a, v = it.auction, it.vendor
    if a and (not v or (a >= v * W.AUCTION_GAIN and (a - v) * n >= W.AUCTION_MIN)) then
        local why = L["sells for more at the auction house"]
        if it.bestDay and it.today and it.bestDay ~= it.today and (it.dayGain or 0) >= W.WAIT_GAIN then
            local AP = E.AuctionPrices
            local name = AP and AP.DAYS and AP.DAYS[it.bestDay + 1]
            why = (L["sells best on %s"]):format(name and L[name .. "s"] or "?")
        end
        if it.risk then why = why .. ", " .. L["check the price first"] end
        return "auction", why
    end
    if v then return "vendor", a and L["the auction house pays little more"] or L["no auction price seen"] end
    return "hold", L["no price known"]
end

-- Why to keep an item, or nil: what your route or quests need, materials
-- of a craft that sells at a profit, an item you set as a goal.
function W:KeepReasons()
    local keep = {}
    local B = E.Bags
    if B and B.Scan then
        local ok, status = pcall(B.Scan, B)
        if ok and type(status) == "table" then
            for id, s in pairs(status) do if s.kind == "keep" then keep[id] = s.why end end
        end
    end
    local CP = E.CraftProfit
    if CP and CP.List and CP.Recipes then
        local ok, rows = pcall(CP.List, CP)
        if ok and type(rows) == "table" then
            for _, r in ipairs(rows) do
                for prof, recipes in pairs(CP:Recipes()) do
                    local rec = recipes[r.id]
                    if prof == r.prof and type(rec) == "table" then
                        for rid in pairs(rec.r or {}) do keep[rid] = keep[rid] or L["a craft of yours that sells at a profit uses it"] end
                    end
                end
            end
        end
    end
    local G = E.Goals
    for _, goal in ipairs(G and G.List and G.List() or {}) do
        if goal.kind == "item" and goal.what then keep[goal.what] = L["one of your goals"] end
    end
    return keep
end

-- Every stack in your bags, grouped by item: { [id] = { n, quality } }.
local function BagStacks()
    local out = {}
    local B = E.Bags
    if not (B and B.EachItem) then return out end
    pcall(B.EachItem, B, function(_, _, info)
        local id = tonumber(E.Plain(info.itemID)) or (info.hyperlink and E.ItemIdOf(E.Plain(info.hyperlink)))
        if id then
            local e = out[id] or { n = 0, quality = tonumber(E.Plain(info.quality)) }
            e.n = e.n + (tonumber(E.Plain(info.stackCount)) or 1)
            out[id] = e
        end
    end)
    return out
end

-- The plan: { keep = {}, vendor = {}, auction = {}, hold = {} } of rows
-- { id, n, each, total, why }, and the totals for vendor and auction.
-- stacks, keep, price, day as read from the game; pure otherwise.
function W.Plan(stacks, keep, price, bestDay, today)
    local plan = { keep = {}, vendor = {}, auction = {}, hold = {}, vendorTotal = 0, auctionTotal = 0 }
    for id, s in pairs(stacks) do
        local auction, vendor, risk, conf = price(id)
        local best, avg, all
        if bestDay then best, avg, all = bestDay(id) end
        local it = { n = s.n, quality = s.quality, keep = keep[id], auction = auction, vendor = vendor, risk = risk,
            bestDay = best, today = today, dayGain = (avg and all and all > 0) and (avg - all) / all or 0 }
        local what, why = W.Advise(it)
        local each = (what == "auction" and auction) or (what == "vendor" and vendor) or W.Best(auction, vendor) or 0
        local row = { id = id, n = s.n, each = each, total = each * s.n, why = why, conf = what == "auction" and conf or nil }
        table.insert(plan[what], row)
        if what == "vendor" then plan.vendorTotal = plan.vendorTotal + row.total end
        if what == "auction" then plan.auctionTotal = plan.auctionTotal + row.total end
    end
    for _, k in ipairs({ "keep", "vendor", "auction", "hold" }) do
        table.sort(plan[k], function(a, b) if a.total ~= b.total then return a.total > b.total end return a.id < b.id end)
    end
    return plan
end

function W:SellPlan()
    local AP = E.AuctionPrices
    local bestDay = AP and AP.BestDay and function(id) return AP:BestDay(id) end
    local today = AP and AP.Weekday and AP.Weekday(AP.Today())
    return W.Plan(BagStacks(), self:KeepReasons(), W.PricesOf, bestDay, today)
end

-- The same, kept for a few seconds (the dashboard and the side panel ask
-- often); bag changes start it over.
W.PLAN_CACHE = 15
local planCache, planAt
function W:SellPlanCached()
    local t = GetTime and GetTime() or Now()
    if not planCache or not planAt or t - planAt >= W.PLAN_CACHE then
        planCache, planAt = self:SellPlan(), t
    end
    return planCache
end
E:OnGameEvent("BAG_UPDATE_DELAYED", "Wealth", function() planCache = nil end)

-- One short line for the dashboard: "Sell: 12 to a vendor (3g), 4 at auction (20g)".
function W.PlanSummary(plan)
    if #plan.vendor == 0 and #plan.auction == 0 then return nil end
    return (L["%d to a vendor (%s), %d at auction (%s)"]):format(#plan.vendor, Money(plan.vendorTotal),
        #plan.auction, Money(plan.auctionTotal))
end

E:RegisterSlash("sellplan", function()
    local plan = W:SellPlan()
    local AP = E.AuctionPrices
    local function Row(r)
        local note = r.conf and AP and AP.ConfidenceNote and AP.ConfidenceNote(r.conf, true) or ""
        return ("%s x%d: %s (%s)%s"):format(ItemName(r.id), r.n, Money(r.total), r.why, note)
    end
    if #plan.vendor == 0 and #plan.auction == 0 then
        E:Print(L["Nothing in your bags is worth selling now, from the prices you've seen."])
    else
        E:Print((L["Your bags: sell %d to a vendor for %s, put %d on the auction house for about %s after the cut."]):format(
            #plan.vendor, Money(plan.vendorTotal), #plan.auction, Money(plan.auctionTotal)))
    end
    if #plan.auction > 0 then
        AetherGuide.Out("  " .. L["Auction house:"])
        for i = 1, math.min(6, #plan.auction) do AetherGuide.Out("    " .. Row(plan.auction[i])) end
    end
    if #plan.vendor > 0 then
        AetherGuide.Out("  " .. L["Vendor:"])
        for i = 1, math.min(6, #plan.vendor) do AetherGuide.Out("    " .. Row(plan.vendor[i])) end
        if #plan.vendor > 6 then AetherGuide.Out("    " .. (L["and %d more"]):format(#plan.vendor - 6)) end
    end
    if #plan.keep > 0 then
        local names = {}
        for i = 1, math.min(4, #plan.keep) do names[#names + 1] = ("%s (%s)"):format(ItemName(plan.keep[i].id), plan.keep[i].why) end
        AetherGuide.Out("  " .. L["Keep: "] .. table.concat(names, ", "))
    end
    if #plan.hold > 0 then AetherGuide.Out("  " .. (L["%d kinds have no price yet: search them at the auction house."]):format(#plan.hold)) end
end, L["what to sell to a vendor, put on the auction house or keep, from your bags"])

---------------------------------------------------------------------------
-- When to note it
---------------------------------------------------------------------------

E:OnGameEvent("BANKFRAME_CLOSED", "Wealth", function() pcall(W.Record, W) end)
E:OnGameEvent("PLAYER_ENTERING_WORLD", "Wealth", function()
    if C_Timer and C_Timer.After then
        C_Timer.After(10, E:Guard("wealth", function() W:Record() end))
    end
end)
