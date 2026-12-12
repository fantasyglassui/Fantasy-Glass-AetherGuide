-- AetherGuide/ProfessionMarket.lua
-- Prices and stock the player has seen (roadmap, 4.0):
--   * auction prices: while you browse the auction house, the lowest buyout
--     for each item (per item, per realm and faction), saved account-wide;
--   * merchant prices and limited stock: what a merchant asks, and for items
--     a merchant only has a few of, how many were left and when they came
--     back after selling out (rare recipes);
--   * profit-aware leveling: under a skill-up step, what one craft costs at
--     the prices you've seen, and the cheapest recipe you know that still
--     gives skill (from your profession window).
-- No price is ever guessed: an item you haven't seen has no price.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local PD = Engine.ProfData
if not PD then return end
local call = PD.call

local PM = {}
Engine.ProfMarket = PM

PM.STALE = 7 * 24 * 3600   -- an auction price older than a week isn't used

Engine:RegisterSetting({
    key = "profitAware", section = "professions", default = true,
    label = "Crafting costs from your auction scans",
    tooltip = "Note auction and merchant prices as you browse, and show what each skill-up costs and the cheapest recipe you know.",
})

local function On() return Engine:GetSetting("profitAware") ~= false end

function PM.Money(copper)
    if Engine.Alts and Engine.Alts.FormatMoney then return Engine.Alts.FormatMoney(copper) end
    return tostring(copper) .. "c"
end

local function Bucket()
    if not AetherGuideDB then return {} end
    AetherGuideDB.profPrices = type(AetherGuideDB.profPrices)=="table" and AetherGuideDB.profPrices or {}
    local realm = (GetRealmName and GetRealmName()) or "?"
    local side = (UnitFactionGroup and UnitFactionGroup("player")) or "?"
    local key = realm .. "-" .. side
    AetherGuideDB.profPrices[key] = type(AetherGuideDB.profPrices[key])=="table" and AetherGuideDB.profPrices[key] or {}
    return AetherGuideDB.profPrices[key]
end
PM.Bucket = Bucket

---------------------------------------------------------------------------
-- Recording (pure on the table passed in)
---------------------------------------------------------------------------
-- A scan's lowest unit buyouts replace what was saved for those items.
function PM.RecordScan(prices, scan, now)
    local n = 0
    for id, unit in pairs(scan) do
        prices[id] = prices[id] or {}
        prices[id].a, prices[id].at = unit, now
        n = n + 1
    end
    return n
end

-- Fold one auction into a scan: the lowest buyout per item.
function PM.AddAuction(scan, id, count, buyout)
    if type(id) ~= "number" or type(buyout) ~= "number" or buyout <= 0 then return end
    count = (type(count) == "number" and count > 0) and count or 1
    local unit = math.floor(buyout / count + 0.5)
    if not scan[id] or unit < scan[id] then scan[id] = unit end
end

function PM:Price(id, now)
    if not On() then return nil end
    local p = Bucket()[id]
    if type(p)~="table" then return nil end
    now = now or PD.Now()
    local a = type(p.a)=="number" and p.a>=0 and p.a<math.huge and type(p.at)=="number" and now>=p.at and now-p.at<=PM.STALE and p.a or nil
    local v = type(p.v)=="number" and p.v>=0 and p.v<math.huge and p.v or nil
    if a and v then if a<=v then return a,"auction" else return v,"vendor" end end
    if a then return a, "auction" end
    if v then return v, "vendor" end
    return nil
end

-- One craft's cost at seen prices, or nil when any material has no price.
function PM:CraftCost(items)
    local total = 0
    for _, v in ipairs(items or {}) do
        local p = self:Price(v.id)
        if not p then return nil, v.id end
        total = total + p * v.count
    end
    return total
end

---------------------------------------------------------------------------
-- Auction house
---------------------------------------------------------------------------
function PM:ReadAuctionList()
    if not On() then return 0 end
    local scan = {}
    local n = call(GetNumAuctionItems, "list")
    if type(n) == "number" and n > 0 then
        for i = 1, math.min(n, 1000) do
            local ok, _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = pcall(GetAuctionItemInfo, "list", i)
            if ok then PM.AddAuction(scan, Engine.Plain(id), count, buyout) end
        end
    end
    local A = C_AuctionHouse
    if A and A.GetNumBrowseResults and A.GetBrowseResults then
        local results = call(A.GetBrowseResults)
        for _, r in ipairs(type(results) == "table" and results or {}) do
            local id = r.itemKey and r.itemKey.itemID
            if id and r.minPrice then PM.AddAuction(scan, id, 1, r.minPrice) end
        end
    end
    return PM.RecordScan(Bucket(), scan, PD.Now())
end

---------------------------------------------------------------------------
-- Merchants: price and limited stock
---------------------------------------------------------------------------
local function NpcId()
    local guid = UnitGUID and call(UnitGUID, "npc")
    if type(guid) ~= "string" then return nil end
    return tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end

-- A stock sighting: { n = left, t = seen, emptyAt = seen sold out, backAfter = seconds }.
function PM.Sighting(rec, left, now)
    rec = rec or {}
    if left == 0 then
        if not rec.emptyAt or (rec.n or 0) > 0 then rec.emptyAt = now end
    elseif rec.emptyAt and (rec.n == 0) then
        rec.backAfter = now - rec.emptyAt
        rec.emptyAt = nil
    end
    rec.n, rec.t = left, now
    return rec
end

local function Stock()
    if not AetherGuideDB then return {} end
    AetherGuideDB.profStock = AetherGuideDB.profStock or {}
    return AetherGuideDB.profStock
end

function PM:ReadMerchant()
    local n = call(GetMerchantNumItems)
    if type(n) ~= "number" then return 0 end
    local npc, now, prices, stock = NpcId(), PD.Now(), Bucket(), Stock()
    local seen = 0
    for i = 1, math.min(n, 200) do
        local _, _, price, qty, left = call(GetMerchantItemInfo, i)
        local link = call(GetMerchantItemLink, i)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id and type(price) == "number" and price > 0 then
            prices[id] = prices[id] or {}
            prices[id].v = math.floor(price / ((type(qty) == "number" and qty > 0) and qty or 1) + 0.5)
            seen = seen + 1
        end
        if id and npc and type(left) == "number" and left >= 0 then
            local key = npc .. ":" .. id
            stock[key] = PM.Sighting(stock[key], left, now)
        end
    end
    return seen
end

local function Ago(sec)
    sec = math.max(0, sec or 0)
    if sec < 3600 then return (L["%d min"]):format(math.floor(sec / 60)) end
    if sec < 2 * 86400 then return (L["%d h"]):format(math.floor(sec / 3600)) end
    return (L["%d days"]):format(math.floor(sec / 86400))
end
PM.Ago = Ago

function PM.StockText(rec, now)
    if not rec then return nil end
    local parts = {}
    if rec.n == 0 then
        parts[#parts + 1] = (L["sold out when you looked %s ago"]):format(Ago(now - (rec.t or now)))
    else
        parts[#parts + 1] = (L["%d left when you looked %s ago"]):format(rec.n or 0, Ago(now - (rec.t or now)))
    end
    if rec.backAfter then parts[#parts + 1] = (L["last time it was back within %s"]):format(Ago(rec.backAfter)) end
    return (L["Limited stock: %s."]):format(table.concat(parts, ", "))
end

-- Stock of an item at any merchant, newest sighting first.
function PM:StockFor(itemId)
    local best
    for key, rec in pairs(Stock()) do
        local id = tonumber(key:match(":(%d+)$"))
        if id == itemId and (not best or (rec.t or 0) > (best.t or 0)) then best = rec end
    end
    return best
end

Engine:RegisterNoteLine("profStock", function(step)
    if not (step and step.action == "BUY" and step.itemId) then return nil end
    local text = PM.StockText(PM:StockFor(step.itemId), PD.Now())
    return text and (AetherGuide:ThemeText("|cff7fd1ff") .. text .. "|r") or nil
end, 5)

---------------------------------------------------------------------------
-- Profit-aware leveling
---------------------------------------------------------------------------
local RANK = { optimal = 1, medium = 2, easy = 3 }

-- The cheapest recipes that still give skill, orange before yellow before green.
function PM.Cheapest(recipes, cost)
    local list = {}
    for _, r in ipairs(recipes or {}) do
        local rank = RANK[r.difficulty]
        local c = rank and cost(r.items)
        if c then list[#list + 1] = { r = r, rank = rank, cost = c } end
    end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.cost ~= b.cost then return a.cost < b.cost end
        return tostring(a.r.name) < tostring(b.r.name)
    end)
    return list
end

local COLOUR = { "orange", "yellow", "green" }

function PM:CostLine(step)
    if not (On() and step and step.action == "SKILL_TARGET" and step.recipeId) then return nil end
    local items = PD:Reagents(step.recipeId, nil)
    local parts = {}
    local own = items and self:CraftCost(items)
    if own then parts[#parts + 1] = (L["one craft costs about %s at prices you've seen"]):format(PM.Money(own)) end
    local window = PD.lastWindow
    if window and step.skillName then
        local best = PM.Cheapest(window, function(i) return (self:CraftCost(i)) end)[1]
        if best and best.r.recipeID ~= step.recipeId and (not own or best.cost < own) then
            parts[#parts + 1] = (L["cheaper and still %s: %s (%s)"]):format(L[COLOUR[best.rank]], best.r.name, PM.Money(best.cost))
        end
    end
    if #parts == 0 then
        if items then return AetherGuide:ThemeText("|cff99aabb") .. L["Browse the auction house to see what this costs."] .. "|r" end
        return nil
    end
    local text = table.concat(parts, "; ")
    return AetherGuide:ThemeText("|cffffd966") .. text:sub(1, 1):upper() .. text:sub(2) .. ".|r"
end

Engine:RegisterNoteLine("profCost", function(step) return PM:CostLine(step) end, 16)

Engine:RegisterSlash("craftprices", function(rest)
    local id = tonumber((rest or ""):match("(%d+)"))
    local say = function(t) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. t) end
    if id then
        local p, kind = PM:Price(id)
        if not p then return say((L["no price seen for %s yet."]):format(PD:ItemName(id))) end
        local AP = Engine.AuctionPrices
        local note = (kind == "auction" and AP and AP.Note) and AP:Note(id) or ""
        return say(("%s: %s (%s)%s"):format(PD:ItemName(id), PM.Money(p), kind == "auction" and L["auction"] or L["merchant"], note))
    end
    local n = 0
    for _ in pairs(Bucket()) do n = n + 1 end
    say((L["%d prices seen on this realm. Browse the auction house to add more; /ag craftprices <item id> shows one."]):format(n))
end, L["crafting material prices you've seen at the auction house and merchants (/ag craftprices <item id>)"])

local events = AetherGuide:EventFrame("ProfessionMarket")
for _, e in ipairs({ "AUCTION_ITEM_LIST_UPDATE", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "MERCHANT_SHOW", "MERCHANT_UPDATE" }) do
    AetherGuide.SafeRegister(events, e)
end
events:SetScript("OnEvent", Engine:Guard("profmarket", function(_, event)
    if event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then PM:ReadMerchant() else PM:ReadAuctionList() end
end))
