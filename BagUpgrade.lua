-- AetherGuide/BagUpgrade.lua
-- Bag upgrade reminder (4.5): when you talk to a merchant who sells a bag
-- bigger than your smallest one (or you have an empty bag slot), and you can
-- afford it, a line in chat says which bag, how many slots it adds and what
-- it costs. Only ordinary bags count (not quivers, ammo pouches or soul bags).
-- The bag's size is read from its tooltip ("10 Slot Bag"); nothing is
-- bought for you.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local BU = {}
Engine.BagUpgrade = BU

BU.DELAY = 2          -- seconds after the merchant opens (greys are sold first)
BU.BAGS = { 1, 2, 3, 4 }

Engine:RegisterSetting({
    key = "bagUpgradeReminder", section = "gear", default = true,
    label = "Say when a merchant sells a bigger bag",
    tooltip = "At a merchant, say in chat when they sell a bag bigger than your smallest one and you can afford it.",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Money(c) return Engine.MoneyTrend and Engine.MoneyTrend.Format(c) or (tostring(c) .. "c") end

-- Slots from tooltip lines, using the game's "%d Slot %s" text. Pure.
function BU.SlotsFromLines(lines, fmt)
    fmt = type(fmt) == "string" and fmt or "%d Slot %s"
    local pat = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    pat = "^" .. pat:gsub("%%d", "(%%d+)"):gsub("%%s", ".+") .. "$"
    for _, line in ipairs(lines or {}) do
        local n = type(line) == "string" and line:match(pat)
        if n then return tonumber(n) end
    end
    return nil
end

-- Tooltip lines of merchant item i.
local scan
function BU:TooltipLines(i)
    local out = {}
    if C_TooltipInfo and C_TooltipInfo.GetMerchantItem then
        local ok, data = pcall(C_TooltipInfo.GetMerchantItem, i)
        for _, line in ipairs(ok and data and data.lines or {}) do out[#out + 1] = P(line.leftText) end
        return out
    end
    if not (CreateFrame and WorldFrame) then return out end
    scan = scan or CreateFrame("GameTooltip", "AetherGuideBagScanTip", nil, "GameTooltipTemplate")
    if not (scan and scan.SetMerchantItem) then return out end
    scan:SetOwner(WorldFrame, "ANCHOR_NONE")
    scan:SetMerchantItem(i)
    for n = 1, (scan.NumLines and scan:NumLines() or 0) do
        local fs = _G["AetherGuideBagScanTipTextLeft" .. n]
        if fs and fs.GetText then out[#out + 1] = P(fs:GetText()) end
    end
    scan:Hide()
    return out
end

-- Is merchant item i an ordinary bag? (item class 1, subclass 0)
local function IsBag(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not (get and link) then return false end
    local _, _, _, _, _, classID, subclassID = get(link)
    return classID == 1 and subclassID == 0
end

-- The smallest of your four bag slots (0 for an empty slot).
function BU:Smallest()
    local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not f then return nil end
    local smallest
    for _, bag in ipairs(BU.BAGS) do
        local n = P(f(bag)) or 0
        if not smallest or n < smallest then smallest = n end
    end
    return smallest
end

-- The best bag on offer: { link, slots, price, gain } or nil. Pure on its input:
-- offers = { { link, slots, price, usable } }, smallest, money.
function BU.Pick(offers, smallest, money)
    if not smallest then return nil end
    local best
    for _, o in ipairs(offers or {}) do
        local gain = (o.slots or 0) - smallest
        if o.usable ~= false and gain > 0 and o.price and o.price > 0 and money and o.price <= money then
            if not best or gain > best.gain or (gain == best.gain and o.price < best.price) then
                best = { link = o.link, slots = o.slots, price = o.price, gain = gain }
            end
        end
    end
    return best
end

-- What this merchant sells that counts.
function BU:Offers()
    local out = {}
    if not (GetMerchantNumItems and GetMerchantItemInfo and GetMerchantItemLink) then return out end
    local fmt = CONTAINER_SLOTS
    for i = 1, (P(GetMerchantNumItems()) or 0) do
        local link = P(GetMerchantItemLink(i))
        if link and IsBag(link) then
            local _, _, price, _, _, usable, extended = GetMerchantItemInfo(i)
            price, usable, extended = P(price), P(usable), P(extended)
            if not extended then
                local slots = BU.SlotsFromLines(self:TooltipLines(i), fmt)
                if slots then out[#out + 1] = { link = link, slots = slots, price = tonumber(price), usable = usable } end
            end
        end
    end
    return out
end

-- The chat line. Pure.
function BU.Text(best, smallest)
    if smallest == 0 then
        return (L["This merchant sells %s (%d slots) for %s, and you have an empty bag slot."]):format(best.link, best.slots, Money(best.price))
    end
    return (L["This merchant sells %s (%d slots) for %s: %d more slots than your smallest bag."]):format(best.link, best.slots,
        Money(best.price), best.gain)
end

function BU:Check()
    if not Engine:GetSetting("bagUpgradeReminder") then return nil end
    local smallest = self:Smallest()
    local best = BU.Pick(self:Offers(), smallest, tonumber(P(GetMoney and GetMoney())))
    if best then Say(BU.Text(best, smallest)) end
    return best
end

local open = false
local events = AetherGuide:EventFrame("BagUpgrade")
AetherGuide.SafeRegister(events, "MERCHANT_SHOW")
AetherGuide.SafeRegister(events, "MERCHANT_CLOSED")
events:SetScript("OnEvent", Engine:Guard("bagUpgrade", function(_, event)
    if event == "MERCHANT_CLOSED" then open = false return end
    open = true
    local function Go() if open then BU:Check() end end
    if C_Timer and C_Timer.After then C_Timer.After(BU.DELAY, Engine:Guard("bagUpgrade", Go)) else Go() end
end))
