-- AetherGuide/Shopping.lua
-- Shopping stops: when you open a merchant while following a route, top up
-- food, water, ammo and reagents to the amounts you set once, buying the
-- best item you can use at your level. Steps can mark a vendor the route
-- passes with vendor = { food = true, water = true, ammo = true, reagents = true };
-- at that stop only those things are bought. Nothing is ever bought unless
-- the "Shopping stops" setting is on, and every purchase is listed in chat.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Shop = {}
Engine.Shopping = Shop

local KINDS = { "food", "water", "ammo", "reagents" }
local DEFAULT_TARGETS = { food = 20, water = 20, ammo = 1000, reagents = 20 }
local MAX_BUYS = 40          -- purchases per visit, as a safety net

Engine:RegisterSetting({
    key = "shoppingStops", section = "gear", label = "Shopping stops", default = false,
    tooltip = "At a merchant on your route, top up food, water, ammo and reagents to the amounts "
        .. "you set with /ag shop. Spends your money, so it starts off.",
})

-- 10.0 (10-308): buy the top-ups for you (as before), or only say what to buy.
Engine:RegisterSetting({
    key = "shoppingTopUpMode", section = "gear", default = "buy",
    label = L["Food and ammo top-ups"],
    tooltip = L["At a shopping stop: buy the food, water, ammo and reagents for you, or only say in chat what to buy and what it costs."],
    choices = { { value = "buy", label = L["Buy for me"] }, { value = "suggest", label = L["Suggest only"] } },
})

local function On() return Engine:GetSetting("shoppingStops") == true end
local function SuggestOnly() return Engine:GetSetting("shoppingTopUpMode") == "suggest" end
Shop.SuggestOnly = SuggestOnly

-- Target counts, per character (a hunter wants arrows, a mage doesn't).
function Shop:Targets()
    if not AetherGuideCharDB then return DEFAULT_TARGETS end
    local t = AetherGuideCharDB.shopTargets
    if type(t) ~= "table" then
        t = {}
        AetherGuideCharDB.shopTargets = t
    end
    for _, k in ipairs(KINDS) do
        if t[k] == nil then t[k] = DEFAULT_TARGETS[k] end
    end
    return t
end

---------------------------------------------------------------------------
-- Telling items apart
---------------------------------------------------------------------------
local function Instant(item)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get or not item then return nil end
    return get(item)
end

local function Info(item)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get or not item then return nil end
    return get(item)
end

local function ReqLevel(item)
    local info = { Info(item) }
    return tonumber(info[5])
end

local function SpellName(id, fallback)
    local name
    if C_Spell and C_Spell.GetSpellName then name = C_Spell.GetSpellName(id)
    elseif GetSpellInfo then name = GetSpellInfo(id) end
    return name or fallback
end

-- The spells that eating and drinking cast, in the player's language.
local foodSpell, drinkSpell
local function EatDrinkNames()
    if not foodSpell then
        foodSpell = SpellName(433, "Food")
        drinkSpell = SpellName(430, "Drink")
    end
    return foodSpell, drinkSpell
end

-- "food", "water", "ammo" or "reagents" (nil for anything else), and for
-- ammo its kind (2 arrows, 3 bullets).
function Shop:Classify(item)
    local itemID, _, _, _, _, classID, subclassID = Instant(item)
    if not itemID then return nil end
    if classID == 6 and (subclassID == 2 or subclassID == 3) then return "ammo", subclassID end
    if classID == 5 or (classID == 15 and subclassID == 1) then return "reagents" end
    if classID == 0 then
        local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
        local spell = f and f(item)
        local food, drink = EatDrinkNames()
        if spell == drink then return "water" end
        if spell == food then return "food" end
    end
    return nil
end

local function PlayerLevel()
    return math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0)
end

-- Which ammo your ranged weapon fires: 2 arrows (bows, crossbows), 3 bullets (guns).
function Shop:AmmoKind()
    local link = GetInventoryItemLink and GetInventoryItemLink("player", 18)
    if not link then return nil end
    local _, _, _, _, _, classID, subclassID = Instant(link)
    if classID ~= 2 then return nil end
    if subclassID == 2 or subclassID == 18 then return 2 end
    if subclassID == 3 then return 3 end
    return nil
end

local function UsesMana()
    if UnitPowerType then return UnitPowerType("player") == 0 end
    return true
end

-- What this character needs at all.
function Shop:Wants(kind)
    if kind == "water" then return UsesMana() end
    if kind == "ammo" then return self:AmmoKind() ~= nil end
    return true
end

---------------------------------------------------------------------------
-- What you carry
---------------------------------------------------------------------------
local function EachBagItem(fn)
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local slotInfo = C_Container and C_Container.GetContainerItemInfo
    if not numSlots then return end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, numSlots(bag) or 0 do
            local id, count
            if slotInfo then
                local info = slotInfo(bag, slot)
                if info then id, count = info.itemID, info.stackCount end
            elseif GetContainerItemInfo then
                local tex, c, _, _, _, _, _, _, _, itemID = GetContainerItemInfo(bag, slot)
                if tex then id, count = itemID, c end
            end
            if id then fn(id, count or 1) end
        end
    end
end

-- How much food, water or ammo (of your weapon's kind) you carry.
function Shop:Have(kind, ammoKind)
    local total = 0
    EachBagItem(function(id, count)
        local k, sub = self:Classify(id)
        if k == kind and (kind ~= "ammo" or sub == ammoKind) then total = total + count end
    end)
    return total
end

local function ItemCount(id)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
    return GetItemCount and GetItemCount(id) or 0
end

local function FreeSlots()
    local f = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    if not f then return 1 end
    local free = 0
    for bag = 0, NUM_BAG_SLOTS or 4 do free = free + ((f(bag)) or 0) end
    return free
end

---------------------------------------------------------------------------
-- The merchant
---------------------------------------------------------------------------
-- { index, itemID, link, price (per purchase), per (items per purchase),
--   available (-1 = unlimited), maxStack }
function Shop:MerchantItems()
    local out = {}
    if not GetMerchantNumItems then return out end
    for i = 1, GetMerchantNumItems() or 0 do
        local price, per, available, purchasable, usable, extended
        if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
            local t = C_MerchantFrame.GetItemInfo(i)
            if t then
                price, per, available = t.price, t.stackCount, t.numAvailable
                purchasable, usable, extended = t.isPurchasable, t.isUsable, t.hasExtendedCost
            end
        elseif GetMerchantItemInfo then
            local _
            _, _, price, per, available, purchasable, usable, extended = GetMerchantItemInfo(i)
        end
        local link = GetMerchantItemLink and GetMerchantItemLink(i)
        local itemID = (GetMerchantItemID and GetMerchantItemID(i)) or (link and Instant(link))
        if price and itemID and purchasable ~= false and usable ~= false and not extended then
            out[#out + 1] = {
                index = i, itemID = itemID, link = link, price = price, per = math.max(per or 1, 1),
                available = available or -1,
                maxStack = GetMerchantItemMaxStack and GetMerchantItemMaxStack(i) or 20,
            }
        end
    end
    return out
end

-- The best item of a kind on sale: the highest level you can use, then the dearest.
function Shop:BestFor(kind, items, ammoKind)
    local level = PlayerLevel()
    local best, bestReq, bestPrice
    for _, it in ipairs(items) do
        local k, sub = self:Classify(it.link or it.itemID)
        if k == kind and kind ~= "reagents" and (kind ~= "ammo" or sub == ammoKind) then
            local req = ReqLevel(it.link or it.itemID)
            if req and req <= level then
                local unit = it.price / it.per
                if not best or req > bestReq or (req == bestReq and unit > bestPrice) then
                    best, bestReq, bestPrice = it, req, unit
                end
            end
        end
    end
    return best
end

-- The kinds to buy here: the step's vendor list, or everything.
function Shop:KindsHere(step)
    local v = step and step.vendor
    local out = {}
    for _, k in ipairs(KINDS) do
        if type(v) ~= "table" or v[k] then out[#out + 1] = k end
    end
    return out
end

-- Works out what to buy. Returns { { item, count, purchases, cost } }.
function Shop:Plan(step)
    local plan = {}
    local targets = self:Targets()
    local items = self:MerchantItems()
    local money = GetMoney and GetMoney() or 0
    for _, kind in ipairs(self:KindsHere(step)) do
        local target = tonumber(targets[kind]) or 0
        if target > 0 and self:Wants(kind) then
            local buys = {}
            if kind == "reagents" then
                -- Top up the reagents you already carry and this merchant sells.
                for _, it in ipairs(items) do
                    if self:Classify(it.link or it.itemID) == "reagents" and ItemCount(it.itemID) > 0 then
                        buys[#buys + 1] = { item = it, need = target - ItemCount(it.itemID) }
                    end
                end
            else
                local ammoKind = kind == "ammo" and self:AmmoKind() or nil
                local best = self:BestFor(kind, items, ammoKind)
                if best then buys[1] = { item = best, need = target - self:Have(kind, ammoKind) } end
            end
            for _, b in ipairs(buys) do
                local it = b.item
                if b.need > 0 then
                    local purchases = math.ceil(b.need / it.per)
                    if it.available >= 0 then purchases = math.min(purchases, math.floor(it.available)) end
                    if it.price > 0 then purchases = math.min(purchases, math.floor(money / it.price)) end
                    if purchases > 0 then
                        local cost = purchases * it.price
                        money = money - cost
                        plan[#plan + 1] = { item = it, kind = kind, purchases = purchases,
                                            count = purchases * it.per, cost = cost }
                    end
                end
            end
        end
    end
    return plan
end

-- Buys what the plan says. Items sold in bundles (arrows by the 200) are
-- bought a bundle at a time; single items in stacks, as the game's own
-- merchant window does.
function Shop:Buy(plan)
    if not BuyMerchantItem then return 0 end
    local calls, spent, bought = 0, 0, {}
    for _, p in ipairs(plan) do
        local it = p.item
        local done = 0
        if it.per > 1 then
            while done < p.purchases and calls < MAX_BUYS do
                BuyMerchantItem(it.index)
                done, calls = done + 1, calls + 1
            end
        else
            local stack = math.max(it.maxStack or 1, 1)
            while done < p.purchases and calls < MAX_BUYS do
                local n = math.min(stack, p.purchases - done)
                BuyMerchantItem(it.index, n)
                done, calls = done + n, calls + 1
            end
        end
        if done > 0 then
            spent = spent + done * it.price
            bought[#bought + 1] = ("%d x %s"):format(done * it.per, it.link or Info(it.itemID) or ("item " .. it.itemID))
        end
    end
    if #bought > 0 then
        local money = Engine.Bags and Engine.Bags.Money or tostring
        AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide shopping stop:|r bought %s for %s."])):format(table.concat(bought, ", "), money(spent)))
    end
    return spent
end

-- Suggest only: what the plan would buy, in chat; nothing is bought.
function Shop:Suggest(plan)
    local parts, cost = {}, 0
    for _, p in ipairs(plan or {}) do
        local it = p.item
        cost = cost + (p.cost or 0)
        parts[#parts + 1] = ("%d x %s"):format(p.count, it.link or Info(it.itemID) or ("item " .. tostring(it.itemID)))
    end
    if #parts == 0 then return 0 end
    local money = Engine.Bags and Engine.Bags.Money or tostring
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (L["Shopping stop: you could buy %s for %s. Nothing was bought."]):format(table.concat(parts, ", "), money(cost)))
    return #parts
end

function Shop:Run()
    if not On() then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if not Engine:GetActiveGuide() then return end -- only while following a route
    if FreeSlots() <= 0 then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["your bags are full, so nothing was bought at this shopping stop."])
        return
    end
    local step = Engine:GetActiveStep()
    if SuggestOnly() then self:Suggest(self:Plan(step)); return end
    self:Buy(self:Plan(step))
end

---------------------------------------------------------------------------
-- Step note, slash command, events
---------------------------------------------------------------------------
local NAMES = { food = "food", water = "water", ammo = "ammo", reagents = "reagents" }

Engine:RegisterNoteLine("shopping", function(step)
    if type(step.vendor) ~= "table" then return nil end
    local list = {}
    for _, k in ipairs(KINDS) do
        if step.vendor[k] and Shop:Wants(k) then list[#list + 1] = NAMES[k] end
    end
    if #list == 0 then return nil end
    local what = #list == 1 and list[1] or (table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list])
    if On() and SuggestOnly() then return L["Shopping stop: "] .. what .. L[" (suggested in chat, not bought)."] end
    if On() then return L["Shopping stop: "] .. what .. L[" (bought for you)."] end
    return L["Shopping stop: "] .. what .. L[". (/ag shop to buy it for you)"]
end, 45)

Engine:RegisterSlash("shop", function(rest)
    rest = (rest or ""):lower()
    if rest == "on" or rest == "off" then
        Engine:SetSetting("shoppingStops", rest == "on")
    elseif rest == "suggest" or rest == "buy" then
        Engine:SetSetting("shoppingTopUpMode", rest)
    else
        local kind, n = rest:match("^(%a+)%s+(%d+)$")
        if kind == "reagent" then kind = "reagents" end
        if kind and DEFAULT_TARGETS[kind] then
            Shop:Targets()[kind] = tonumber(n)
            AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r %s will be topped up to %d%s."])):format(kind, tonumber(n),
                tonumber(n) == 0 and L[" (never bought)"] or ""))
            return
        elseif rest ~= "" then
            AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["I didn't understand that. Try /ag shop food 20."])
        end
    end
    local t = Shop:Targets()
    AetherGuide.Out(AetherGuide:ThemeText(L["|cff66d9ffAetherGuide shopping stops:|r "]) .. (On() and AetherGuide:ThemeText("|cff66ff99on|r") or AetherGuide:ThemeText(L["|cffff5555off|r (nothing is bought)"])))
    if On() and SuggestOnly() then AetherGuide.Out("  " .. L["Suggest only: what to buy is said in chat; nothing is bought (/ag shop buy to buy it)."]) end
    for _, k in ipairs(KINDS) do
        local note = ""
        if not Shop:Wants(k) then note = L[" (not needed by this character)"] end
        if k == "reagents" then note = note .. L[" (each reagent you already carry)"] end
        AetherGuide.Out(("  %s: %d%s"):format(k, tonumber(t[k]) or 0, note))
    end
    AetherGuide.Out(L["  /ag shop on||off, /ag shop <food||water||ammo||reagents> <amount> (0 = never buy)"])
    AetherGuide.Out("  " .. L["/ag shop suggest: only say what to buy; /ag shop buy: buy it for you"])
end, "shopping stops: top up food, water, ammo, reagents")

local open = false
local events = AetherGuide:EventFrame("Shopping")
AetherGuide.SafeRegister(events, "MERCHANT_SHOW")
AetherGuide.SafeRegister(events, "MERCHANT_CLOSED")
events:SetScript("OnEvent", Engine:Guard("shopping", function(_, event)
    if event == "MERCHANT_CLOSED" then open = false; return end
    open = true
    -- Wait a moment so the bag helper can sell greys first (more room, more money).
    local function Go() if open then Shop:Run() end end
    if C_Timer and C_Timer.After then C_Timer.After(1.5, Engine:Guard("shopping", Go)) else Go() end
end))
