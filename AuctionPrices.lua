-- AetherGuide/AuctionPrices.lua
-- Auction price history (roadmap #185) and neutral auction trading (#145),
-- for the Gold maker pack. Every price here is one the player saw: each
-- auction house page you browse is read (the lowest buyout per item, per
-- day), saved per account and per realm, and kept apart for the Alliance,
-- Horde and neutral (Booty Bay, Gadgetzan, Everlook) houses, so an alt of the
-- other faction fills in their side.
--   /ag prices <item>   price, trend and the best day to sell, per house
--   /ag prices trade    what sells for more on another house, after its cut
--   /ag prices flip     (4.5) what to buy on one house you can reach and sell
--                       on the other: yours and the neutral one
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local AP = {}
Engine.AuctionPrices = AP

AP.KEEP = 45           -- days of history per item and house
AP.FRESH = 14          -- a price older than this many days doesn't count
-- The game's cut of a sale: 5% at a faction house, 15% at a neutral one.
-- Same on WoW: Forever: ConquestCapped's Forever auction house guide (checked in the Forever client on
-- Nov 13, 2026: conquestcapped.com/guides/wow-forever/wow-forever-auction-house/) and two other Forever
-- guides (epiccarry.com, wow.gg) give 5% and 15%. No Blizzard note states it.
AP.CUT = { Alliance = 0.05, Horde = 0.05, Neutral = 0.15 }
AP.TRADE_GAIN = 1.15   -- another house must pay this much more, after cuts
-- Zones whose auction house is neutral (uiMapIDs): Stranglethorn Vale
-- (Booty Bay), Tanaris (Gadgetzan), Winterspring (Everlook).
AP.NEUTRAL_MAPS = { [1434] = true, [1446] = true, [1452] = true }
AP.DAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
function AP.Money(c)
    if Engine.Alts and Engine.Alts.FormatMoney then return Engine.Alts.FormatMoney(c) end
    return tostring(math.floor(c)) .. "c"
end

function AP.Today(t) return math.floor((t or Engine.Now()) / 86400) end
-- 0 = Sunday (day 0, 1 January 1970, was a Thursday).
function AP.Weekday(day) return (day + 4) % 7 end

-- The realm's price book: { houses = { [house] = { [id] = { {d, p}, ... } } }, names = { [id] = name } }.
function AP:Book(realm)
    if type(AetherGuideDB) ~= "table" then return nil end
    AetherGuideDB.auctionPrices = type(AetherGuideDB.auctionPrices) == "table" and AetherGuideDB.auctionPrices or {}
    realm = realm or Engine.RealmKey()
    local b = AetherGuideDB.auctionPrices[realm]
    if type(b) ~= "table" then
        b = { houses = {}, names = {} }
        AetherGuideDB.auctionPrices[realm] = b
    end
    b.houses=type(b.houses)=="table" and b.houses or {}
    b.names=type(b.names)=="table" and b.names or {}
    return b
end

function AP.MyHouse()
    local f = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    return (f == "Alliance" or f == "Horde") and f or "Neutral"
end

function AP.HouseHere()
    local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    if map and AP.NEUTRAL_MAPS[map] then return "Neutral" end
    return AP.MyHouse()
end

-- One auction seen: lowest buyout per item per day. Pure on the book.
function AP:Record(id, name, unitPrice, house, day)
    id, unitPrice = tonumber(id), tonumber(unitPrice)
    if not id or not unitPrice or unitPrice <= 0 then return end
    local b = self:Book()
    if not b then return end
    house, day = house or self.house or self.HouseHere(), day or self.Today()
    b.houses[house] = b.houses[house] or {}
    local h = b.houses[house][id] or {}
    b.houses[house][id] = h
    local last = h[#h]
    if last and last[1] == day then
        if unitPrice < last[2] then last[2] = unitPrice end
    else
        h[#h + 1] = { day, unitPrice }
        while #h > 0 and h[1][1] <= day - self.KEEP do table.remove(h, 1) end
    end
    if type(name) == "string" and name ~= "" then b.names[id] = name end
end

-- Reads the auction list page that is on screen.
function AP:ScanPage()
    if not (GetNumAuctionItems and GetAuctionItemInfo) then return 0 end
    local n = Plain(GetNumAuctionItems("list")) or 0
    local seen = 0
    local market=Engine.ConnectedTrip and Engine.ConnectedTrip.market
    local pages=market and market.scope and {}
    local me=pages and UnitName and Plain(UnitName("player"))
    for i = 1, n do
        local name, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, id = GetAuctionItemInfo("list", i)
        name, count, buyout, id = Plain(name), Plain(count), Plain(buyout), Plain(id)
        if pages and i<=50 and type(id)=="number" and id>0 and type(count)=="number" and count>=1 and count%1==0 then
            local link=GetAuctionItemLink and Plain(GetAuctionItemLink("list",i))
            local linked,suffix
            if type(link)=="string" then
                linked,suffix=link:match("item:(%d+):[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([%-0-9]*):")
            end
            local seller=Plain(owner)
            local mine=type(seller)=="string" and me and seller:match("^[^-]+")==me
            pages[id]=pages[id] or {}
            table.insert(pages[id],{count=count,price=buyout,row=i,variant=tonumber(linked)~=id or (suffix~="" and tonumber(suffix)~=0),mine=mine})
        end
        if id and buyout and buyout > 0 and count and count > 0 then
            self:Record(id, name, buyout / count)
            seen = seen + 1
        end
    end
    if pages then market:Observe(pages) end
    return seen
end

-- History of an item at a house, oldest first.
function AP:History(id, house, realm)
    local b = self:Book(realm)
    local h = b and b.houses[house or self.MyHouse()]
    return h and h[tonumber(id)] or {}
end

-- Latest price (copper each) and how many days old, if fresh enough.
function AP:Price(id, house, today)
    local h = self:History(id, house)
    local last = h[#h]
    today = today or self.Today()
    if type(last)~="table" or type(last[1])~="number" or type(last[2])~="number" or today < last[1] or today - last[1] > self.FRESH then return nil end
    return last[2], today - last[1]
end

-- Latest price against the average of the scans before it.
function AP:Trend(id, house)
    local h = self:History(id, house)
    if #h < 2 then return nil end
    local sum, n = 0, 0
    for i = math.max(1, #h - 7), #h - 1 do sum, n = sum + h[i][2], n + 1 end
    local avg = sum / n
    return h[#h][2], avg, (h[#h][2] - avg) / avg * 100
end

-- Is a price risky to go by (5.0 #70)? "few" (fewer than AP.FEW_SCANS days
-- seen), "swings" (the last week's highest is more than AP.SWING times its
-- lowest), or nil. Pure but for the history.
AP.FEW_SCANS, AP.SWING = 3, 1.6
function AP:Risk(id, house)
    local h = self:History(id, house)
    if #h == 0 then return nil end
    if #h < self.FEW_SCANS then return "few", #h end
    local lo, hi
    for i = math.max(1, #h - 6), #h do
        local p = h[i][2]
        lo, hi = lo and math.min(lo, p) or p, hi and math.max(hi, p) or p
    end
    if lo and lo > 0 and hi / lo > self.SWING then return "swings", hi / lo end
    return nil
end

---------------------------------------------------------------------------
-- Market observation confidence (7.0 #7064): how far to trust a price, from
-- how fresh it is and how many days it was seen. This is the one rating every
-- price line uses (AP:Confidence, AP.Rate, AP:ConfidenceNote), so a price
-- reads "sure", "fair" or "rough" the same way everywhere.
---------------------------------------------------------------------------
AP.CONF_FRESH = 2       -- a price this many days old or newer is fully fresh
AP.CONF_SCANS = 5       -- days seen (in the last AP.FRESH days) for a full sample
AP.CONF_HIGH, AP.CONF_MEDIUM = 0.75, 0.45
AP.CONF_SWING = 0.7     -- a price that swings a lot keeps this share of its score
AP.CONF_AGE = 0.7       -- share of the score age takes away by the time a price is too old

Engine:RegisterSetting({ key = "priceConfidence", section = "gear", default = true,
    label = L["Say how sure each price is"],
    tooltip = L["After a price from your auction scans, say whether it's sure, fair or rough, from how new it is and on how many days you've seen it."] })

-- The rating for a price `days` old, seen on `scans` days, `swings` when it
-- moves a lot: { level = "high" | "medium" | "low" | "none", score = 0..1,
-- days, scans, swings }. "none" when it's too old to use. Pure.
function AP.Rate(days, scans, swings)
    days, scans = tonumber(days), math.max(0, math.floor(tonumber(scans) or 0))
    if not days or days < 0 or days > AP.FRESH then
        return { level = "none", score = 0, days = days, scans = scans, swings = swings and true or nil }
    end
    local fresh = days <= AP.CONF_FRESH and 1 or math.max(0, 1 - AP.CONF_AGE * (days - AP.CONF_FRESH) / (AP.FRESH - AP.CONF_FRESH))
    local sample = math.min(1, scans / AP.CONF_SCANS)
    local score = fresh * (0.3 + 0.7 * sample)
    if swings then score = score * AP.CONF_SWING end
    local level = (score >= AP.CONF_HIGH and "high") or (score >= AP.CONF_MEDIUM and "medium") or "low"
    return { level = level, score = score, days = days, scans = scans, swings = swings and true or nil }
end

-- A price read off a merchant: what it asks, every time.
function AP.RateVendor() return { level = "high", score = 1, vendor = true } end

-- Days an item was seen in the last AP.FRESH days, from a history. Pure.
function AP.RecentScans(h, today)
    local n = 0
    for i = #h, 1, -1 do
        local e = h[i]
        if type(e) == "table" and type(e[1]) == "number" then
            if e[1] <= today - AP.FRESH then break end
            if e[1] <= today then n = n + 1 end
        end
    end
    return n
end

-- The rating of an item's latest price at a house, or nil with no scan.
function AP:Confidence(id, house, today)
    local h = self:History(id, house)
    local last = h[#h]
    if type(last) ~= "table" or type(last[1]) ~= "number" then return nil end
    today = today or self.Today()
    local risk = self:Risk(id, house)
    return AP.Rate(today - last[1], AP.RecentScans(h, today), risk == "swings")
end
Engine.PriceConfidence = function(id, house) return AP:Confidence(id, house) end

-- The weakest of several ratings (a sum is only as sure as its least sure
-- part); nil when none is given. Pure.
function AP.Weakest(list)
    local worst
    for _, r in pairs(list or {}) do
        if type(r) == "table" and (not worst or (r.score or 0) < (worst.score or 0)) then worst = r end
    end
    return worst
end

AP.CONF_WORD = { high = L["sure"], medium = L["fair"], low = L["rough"], none = L["out of date"] }

-- "sure", "fair (3 days of scans, newest 4 days old)". Pure.
function AP.ConfidenceText(r, short)
    if type(r) ~= "table" then return L["no price yet"] end
    local word = AP.CONF_WORD[r.level] or L["rough"]
    if short or r.vendor then return r.vendor and L["merchant price"] or word end
    local parts = {}
    parts[#parts + 1] = (r.scans or 0) <= 1 and L["seen once"] or (L["%d days of scans"]):format(r.scans)
    if r.days then parts[#parts + 1] = r.days == 0 and L["newest today"] or (L["newest %d days old"]):format(r.days) end
    if r.swings then parts[#parts + 1] = L["prices swing"] end
    return ("%s (%s)"):format(word, table.concat(parts, ", "))
end

-- The note a price line ends with, or "" when the setting is off. Pure but for the setting.
function AP.ConfidenceNote(r, short)
    if Engine:GetSetting("priceConfidence") == false or type(r) ~= "table" then return "" end
    return " - " .. AP.ConfidenceText(r, short)
end

-- How sure an item's price is, as a line's note, at your house.
function AP:Note(id, house, short)
    return AP.ConfidenceNote(self:Confidence(id, house), short)
end

-- The weekday prices have been highest on (needs scans on 3 or more weekdays).
function AP:BestDay(id, house)
    local h = self:History(id, house)
    local by, days = {}, 0
    for _, e in ipairs(h) do
        local w = self.Weekday(e[1])
        if not by[w] then by[w] = { sum = 0, n = 0 }; days = days + 1 end
        by[w].sum, by[w].n = by[w].sum + e[2], by[w].n + 1
    end
    if days < 3 then return nil end
    local best, bestAvg, all, count = nil, 0, 0, 0
    for w, v in pairs(by) do
        local avg = v.sum / v.n
        all, count = all + v.sum, count + v.n
        if avg > bestAvg then best, bestAvg = w, avg end
    end
    return best, bestAvg, all / count
end

-- Items that pay more on another house than on yours, after both cuts.
-- Your own scans on each side (an alt of the other faction scans theirs).
function AP:Trades(mine)
    mine = mine or self.MyHouse()
    local b = self:Book()
    local out = {}
    if not b or not b.houses[mine] then return out end
    for id in pairs(b.houses[mine]) do
        local here = self:Price(id, mine)
        if here then
            local net, best = here * (1 - self.CUT[mine]), nil
            for house in pairs(b.houses) do
                local there = house ~= mine and self:Price(id, house)
                -- Another faction's buyers are reached through a neutral house.
                local sell = there and there * (1 - self.CUT.Neutral)
                if sell and sell >= net * self.TRADE_GAIN and (not best or sell - net > best.gain) then
                    best = { id = id, name = b.names[id], house = house, here = here, there = there, gain = sell - net }
                end
            end
            out[#out + 1] = best
        end
    end
    table.sort(out, function(a, c) if a.gain ~= c.gain then return a.gain > c.gain end; return a.id < c.id end)
    return out
end

-- Flipping (4.5): items to buy on one house your character can use (yours or
-- the neutral one) and resell on the other, from your own scans. A buy
-- costs the listed price; a sale pays the price less that house's cut.
AP.FLIP_GAIN = 1.2     -- the sale, after the cut, must pay this much more than the buy
function AP:Flips(mine)
    mine = mine or self.MyHouse()
    local houses = { mine, "Neutral" }
    if mine == "Neutral" then return {} end
    local b = self:Book()
    local out = {}
    if not b then return out end
    local ids = {}
    for _, h in ipairs(houses) do
        for id in pairs(b.houses[h] or {}) do ids[id] = true end
    end
    for id in pairs(ids) do
        local best
        for i, from in ipairs(houses) do
            local to = houses[3 - i]
            local buy, sell = self:Price(id, from), self:Price(id, to)
            local net = sell and sell * (1 - self.CUT[to])
            if buy and net and net >= buy * self.FLIP_GAIN and (not best or net - buy > best.gain) then
                best = { id = id, name = b.names[id], from = from, to = to, buy = buy, sell = sell, gain = net - buy }
            end
        end
        out[#out + 1] = best
    end
    table.sort(out, function(a, c) if a.gain ~= c.gain then return a.gain > c.gain end; return a.id < c.id end)
    return out
end

-- An item ID from a link, an ID or a name seen in a scan.
function AP:Find(text)
    local id = Engine.ItemIdOf(text)
    if id then return id end
    local b = self:Book()
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if not b or text == "" then return nil end
    for i, name in pairs(b.names) do if name:lower() == text then return i end end
end

function AP:Name(id)
    local b = self:Book()
    local n = b and b.names[id]
    if not n and GetItemInfo then n = Plain((GetItemInfo(id))) end
    return n or ("item " .. tostring(id))
end

local HOUSE_NAME = { Alliance = "Alliance", Horde = "Horde", Neutral = "neutral" }
function AP:ItemLines(id)
    local lines = {}
    for _, house in ipairs({ "Alliance", "Horde", "Neutral" }) do
        local h = self:History(id, house)
        if #h > 0 then
            local last = h[#h]
            local days = self.Today() - last[1]
            local line = (L["%s house: %s each (%s)"]):format(L[HOUSE_NAME[house]], self.Money(last[2]),
                days == 0 and L["scanned today"] or (L["scanned %s ago"]):format(Engine.Ago(days * 86400)))
            local _, avg, pct = self:Trend(id, house)
            if avg then line = line .. (L[", %+d%% against its last scans (%s)"]):format(math.floor(pct + 0.5), self.Money(avg)) end
            local w = self:BestDay(id, house)
            if w then line = line .. (L[", sells highest on %s"]):format(L[self.DAYS[w + 1] .. "s"]) end
            local risk, n = self:Risk(id, house)
            if risk == "few" then line = line .. (L[" - careful: seen on only %d days"]):format(n)
            elseif risk == "swings" then line = line .. L[" - careful: it swings a lot from day to day"] end
            line = line .. self:Note(id, house)
            lines[#lines + 1] = line
        end
    end
    return lines
end

local events = AetherGuide:EventFrame("AuctionPrices")
AetherGuide.SafeRegister(events, "AUCTION_HOUSE_SHOW")
AetherGuide.SafeRegister(events, "AUCTION_HOUSE_CLOSED")
AetherGuide.SafeRegister(events, "AUCTION_ITEM_LIST_UPDATE")
events:SetScript("OnEvent", Engine:Guard("auction prices", function(_, event)
    local m=Engine.ConnectedTrip and Engine.ConnectedTrip.market
    if event=="AUCTION_HOUSE_CLOSED" then if m then m:House(false) end;AP.house=nil;return end
    if event == "AUCTION_HOUSE_SHOW" then AP.house = AP.HouseHere();if m then m:House(true) end;return end
    AP:ScanPage()
end))

function AP:FlipLines(n)
    local lines = {}
    local list = self:Flips()
    for i = 1, math.min(n or 10, #list) do
        local e = list[i]
        lines[#lines + 1] = (L["%s: buy on the %s house for %s, sell on the %s house for %s (%s more each after the cut)"]):format(
            e.name or self:Name(e.id), L[HOUSE_NAME[e.from]], self.Money(e.buy), L[HOUSE_NAME[e.to]], self.Money(e.sell), self.Money(e.gain))
            .. AP.ConfidenceNote(AP.Weakest({ self:Confidence(e.id, e.from), self:Confidence(e.id, e.to) }), true)
    end
    return lines
end

-- Under the steps of a guide marked `flips`: the best flips from your scans.
Engine:RegisterNoteLine("auctionFlips", function(step, guide)
    if type(guide) ~= "table" or not guide.flips then return nil end
    local lines = AP:FlipLines(3)
    if #lines == 0 then
        return AetherGuide:ThemeText(L["|cffffd966Flips:|r "]) .. L["none yet. Browse both houses: the auction pages you look at are saved."]
    end
    return AetherGuide:ThemeText(L["|cffffd966Flips:|r "]) .. table.concat(lines, "; ")
end, 18)

Engine:RegisterSlash("prices", function(rest)
    rest = rest or ""
    -- 7.0 #7065 and #7069 (MarketIntel.lua): merchants against the auction house, and a price replay.
    local MI = Engine.MarketIntel
    if MI and rest:match("^%s*vendor%s*$") then return MI:VendorCommand() end
    if MI and rest:match("^%s*replay") then return MI:ReplayCommand(rest:gsub("^%s*replay%s*", "")) end
    if rest:match("^%s*flip") then
        local lines = AP:FlipLines(10)
        if #lines == 0 then
            return Say(L["nothing to flip yet. Scan your own auction house and a neutral one (Booty Bay, Gadgetzan or Everlook) within a few days of each other."])
        end
        Say(L["buy on one house and sell on the other (your scans; prices change, so check before you buy):"])
        for i, line in ipairs(lines) do AetherGuide.Out(("  %d. %s"):format(i, line)) end
        return
    end
    if rest:match("^%s*trade") then
        local list = AP:Trades()
        if #list == 0 then
            return Say(L["nothing pays more on another auction house yet. Scan your house, then the neutral one (Booty Bay, Gadgetzan or Everlook), or the other faction's with an alt."])
        end
        Say(L["these sell for more elsewhere, after the house's cut (list them at a neutral auction house):"])
        for i = 1, math.min(10, #list) do
            local e = list[i]
            AetherGuide.Out(("  %d. %s: %s"):format(i, e.name or AP:Name(e.id), (L["%s here, %s on the %s house (%s more each)"]):format(
                AP.Money(e.here), AP.Money(e.there), L[HOUSE_NAME[e.house]], AP.Money(e.gain))
                .. AP.ConfidenceNote(AP.Weakest({ AP:Confidence(e.id), AP:Confidence(e.id, e.house) }), true)))
        end
        return
    end
    local id = AP:Find(rest)
    if not id then
        return Say(L["type /ag prices and an item (shift-click it), /ag prices trade or /ag prices flip. Prices come from the auction pages you browse."])
    end
    local lines = AP:ItemLines(id)
    if #lines == 0 then return Say((L["no prices for %s yet. Search for it at an auction house."]):format(AP:Name(id))) end
    Say(AP:Name(id) .. ":")
    for _, line in ipairs(lines) do AetherGuide.Out("  " .. line) end
end, L["prices from your own auction scans (/ag prices <item>, trade: sells better elsewhere, flip: buy here, sell there)"])
