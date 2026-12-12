-- AetherGuide/GoldPlanner.lua
-- With the Gold maker pack (roadmap 4.0):
--  * Gold spending planner (#135): /ag spend weighs your gold against what
--    your trainers ask (their costs are noted each time you open a trainer)
--    and the pack's list of what pays off at your level, priced from your
--    own auction scans and the vendor prices you've seen. A row with a set
--    cost (the first mount) also says how much of it you have.
--  * Bag and storage planner (#155): /ag bagplan picks the biggest bag you
--    can afford over your smallest one (slots read from the game's item
--    tooltips, prices from your scans), says where the pack knows to get it,
--    and what your next bank slot costs (the game's own price).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local GP = {}
Engine.GoldPlanner = GP
GP.PACK = "AetherGuide_Gold"

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Money(c) return Engine.AuctionPrices and Engine.AuctionPrices.Money(c) or tostring(c) end
local function Cost(id) return Engine.CraftProfit and Engine.CraftProfit.Cost(id) end
local function MyMoney() return (GetMoney and Plain(GetMoney())) or 0 end
local function MyLevel() return (UnitLevel and Plain(UnitLevel("player"))) or 1 end

---------------------------------------------------------------------------
-- Trainer costs (per character)
---------------------------------------------------------------------------
function GP:Training()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    AetherGuideCharDB.trainerCosts = type(AetherGuideCharDB.trainerCosts) == "table" and AetherGuideCharDB.trainerCosts or {}
    return AetherGuideCharDB.trainerCosts
end

function GP:ScanTrainer()
    if not (GetNumTrainerServices and GetTrainerServiceInfo and GetTrainerServiceCost) then return end
    local t = self:Training()
    for i = 1, (Plain(GetNumTrainerServices()) or 0) do
        local name, rank, category = GetTrainerServiceInfo(i)
        name, rank, category = Plain(name), Plain(rank), Plain(category)
        local level = GetTrainerServiceLevelReq and Plain(GetTrainerServiceLevelReq(i))
        local cost = Plain(GetTrainerServiceCost(i))
        if name and category ~= "header" then
            local key = name .. ((rank and rank ~= "") and (" (" .. rank .. ")") or "")
            if category == "used" then t[key] = nil
            elseif cost then t[key] = { level = level or 1, cost = cost } end
        end
    end
end

-- Training still to buy: now (at or under your level) and in the next levels.
function GP:TrainingDue(level, ahead)
    local now, later, nNow, nLater = 0, 0, 0, 0
    for _, s in pairs(self:Training()) do
        if s.level <= level then now, nNow = now + s.cost, nNow + 1
        elseif s.level <= level + ahead then later, nLater = later + s.cost, nLater + 1 end
    end
    return now, nNow, later, nLater
end

-- The pack's rows for a level: { minLevel, maxLevel, text, items = { ids } }.
function GP:PlanRows(level)
    local out = {}
    for key, row in pairs(Engine:WantPackData("spendPlan", self.PACK)) do
        if (row.minLevel or 1) <= level and level <= (row.maxLevel or 60) then out[#out + 1] = { key = key, row = row } end
    end
    table.sort(out, function(a, b) return (a.row.order or 50) < (b.row.order or 50) or
        ((a.row.order or 50) == (b.row.order or 50) and tostring(a.key) < tostring(b.key)) end)
    return out
end

-- Cheapest priced item in a row, and its price.
function GP.Cheapest(items)
    local best, price
    for _, id in ipairs(items or {}) do
        local c = Cost(id)
        if c and (not price or c < price) then best, price = id, c end
    end
    return best, price
end

---------------------------------------------------------------------------
-- Bags
---------------------------------------------------------------------------
local scanner
local function SlotsFromTooltip(id)
    if not (CreateFrame and CONTAINER_SLOTS) then return nil end
    if not scanner then
        scanner = CreateFrame("GameTooltip", "AetherGuideBagScanTip", nil, "GameTooltipTemplate")
    end
    if not (scanner and scanner.SetOwner and scanner.SetHyperlink) then return nil end
    scanner:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanner:SetHyperlink("item:" .. id)
    local pattern = "^" .. CONTAINER_SLOTS:gsub("%%d", "(%%d+)"):gsub("%%s", ".+") .. "$"
    for i = 2, math.min(6, scanner:NumLines() or 0) do
        local fs = _G["AetherGuideBagScanTipTextLeft" .. i]
        local text = fs and Plain(fs:GetText())
        local n = text and tonumber(text:match(pattern))
        if n then scanner:Hide(); return n end
    end
    scanner:Hide()
end

function GP:SlotBook()
    if type(AetherGuideDB) ~= "table" then return {} end
    AetherGuideDB.bagSlots = type(AetherGuideDB.bagSlots) == "table" and AetherGuideDB.bagSlots or {}
    return AetherGuideDB.bagSlots
end

function GP:Slots(id)
    local book = self:SlotBook()
    if not book[id] then book[id] = SlotsFromTooltip(id) end
    return book[id]
end

local function NumSlots(bag)
    local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    return f and Plain(f(bag)) or 0
end

-- Your four bag slots: { slots } (0 for an empty one); learns equipped bags' sizes.
function GP:MyBags()
    local out = {}
    for bag = 1, 4 do
        local n = NumSlots(bag) or 0
        out[#out + 1] = n
        local inv = C_Container and C_Container.ContainerIDToInventoryID and C_Container.ContainerIDToInventoryID(bag)
            or (ContainerIDToInventoryID and ContainerIDToInventoryID(bag))
        local id = inv and GetInventoryItemID and Plain(GetInventoryItemID("player", inv))
        if id and n > 0 then self:SlotBook()[id] = n end
    end
    return out
end

-- Bags worth buying over your smallest one, within budget, biggest first.
-- bags: { [id] = { name, where } }; returns { id, slots, price, row }.
function GP:BagChoices(bags, smallest, budget)
    local out = {}
    for id, row in pairs(bags) do
        local slots, price = self:Slots(id), Cost(id)
        if slots and price and slots > smallest and price <= budget then
            out[#out + 1] = { id = id, slots = slots, price = price, row = row }
        end
    end
    table.sort(out, function(a, b)
        if a.slots ~= b.slots then return a.slots > b.slots end
        if a.price ~= b.price then return a.price < b.price end
        return a.id < b.id
    end)
    return out
end

-- A row with a set cost (the pack's `cost`, in copper, such as the first mount's):
-- how much of it your gold covers.
function GP.Saved(money, cost)
    if type(cost) ~= "number" or cost <= 0 then return nil end
    if money >= cost then return L["You have enough for it."] end
    return (L["You have %d%% of it."]):format(math.floor(money * 100 / cost))
end

local events = AetherGuide:EventFrame("GoldPlanner")
AetherGuide.SafeRegister(events, "TRAINER_SHOW")
AetherGuide.SafeRegister(events, "TRAINER_UPDATE")
events:SetScript("OnEvent", Engine:Guard("gold planner", function() GP:ScanTrainer() end))

Engine:RegisterSlash("spend", function()
    local level, money = MyLevel(), MyMoney()
    Say((L["you have %s. Worth your gold at level %d:"]):format(Money(money), level))
    local now, nNow, later, nLater = GP:TrainingDue(level, 4)
    if nNow > 0 then AetherGuide.Out("  " .. (L["Training you can buy now: %d, %s in all. Spells come first: they're your biggest gain."]):format(nNow, Money(now))) end
    if nLater > 0 then AetherGuide.Out("  " .. (L["Keep %s for training in the next 4 levels (%d)."]):format(Money(later), nLater)) end
    if nNow == 0 and nLater == 0 then AetherGuide.Out("  " .. L["Visit your class trainer once: what it asks is noted, so training can be planned."]) end
    -- 9.0 (9198): your gold reserve (/ag market reserve) and what dips under it.
    local AC = Engine.Accounting
    local reserve = AC and AC.Reserve and AC.Reserve()
    if reserve then
        AetherGuide.Out("  " .. (L["You keep %s in reserve: %s to spend."]):format(Money(reserve), Money(math.max(0, money - reserve))))
    end
    local rows = GP:PlanRows(level)
    for _, r in ipairs(rows) do
        local id, price = GP.Cheapest(r.row.items)
        local line = L[r.row.text]
        if price then line = line .. " " .. (L["(about %s, from your scans)"]):format(Money(price)) end
        local saved = GP.Saved(money, r.row.cost)
        if saved then line = line .. " " .. saved end
        local warn = AC and AC.ReserveWarning and AC.ReserveWarning(price or r.row.cost, money)
        if warn then line = line .. " - " .. warn end
        AetherGuide.Out("  " .. line)
    end
    if #rows == 0 and not Engine:PackInstalled(GP.PACK) then AetherGuide.Out("  " .. L["The Gold maker pack adds what to buy at each level."]) end
end, L["what to spend your gold on at your level"])

Engine:RegisterSlash("bagplan", function()
    local mine, money = GP:MyBags(), MyMoney()
    local smallest = math.huge
    for _, n in ipairs(mine) do smallest = math.min(smallest, n) end
    Say((L["your bags: %s slots. Your smallest bag slot holds %d."]):format(table.concat(mine, ", "), smallest))
    local bags = Engine:WantPackData("bags", GP.PACK)
    local list = GP:BagChoices(bags, smallest, money)
    if #list == 0 then
        AetherGuide.Out("  " .. L["No bigger bag you can afford has a price yet. Search for bags at the auction house, or visit bag vendors, then ask again."])
    else
        for i = 1, math.min(5, #list) do
            local c = list[i]
            local name = c.row.name or (GetItemInfo and Plain((GetItemInfo(c.id)))) or ("item " .. c.id)
            local where = c.row.where and (" " .. L[c.row.where]) or ""
            local AC = Engine.Accounting
            local warn = AC and AC.ReserveWarning and AC.ReserveWarning(c.price, money)
            if warn then where = where .. " - " .. warn end
            AetherGuide.Out(("  %d. %s"):format(i, (L["%s: %d slots, %s."]):format(name, c.slots, Money(c.price)) .. where))
        end
    end
    local n, full = 0, false
    if GetNumBankSlots then n, full = GetNumBankSlots() end
    n, full = Plain(n) or 0, Plain(full)
    if full then
        AetherGuide.Out("  " .. L["You have every bank bag slot."])
    elseif GetBankSlotCost then
        local ok, cost = pcall(GetBankSlotCost, n)
        cost = ok and Plain(cost)
        if cost then
            AetherGuide.Out("  " .. (L["Next bank bag slot: %s. Worth it once your bank is full and you keep things for later (crafting materials, gear sets)."]):format(Money(cost)))
        end
    end
end, L["the best bag for your gold and what the next bank slot costs"])
