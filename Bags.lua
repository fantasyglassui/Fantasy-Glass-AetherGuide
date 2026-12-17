-- AetherGuide/Bags.lua
-- Bag helper:
--  * item tooltips say "keep" for things a later route step or a quest in
--    your log still needs, and "safe to sell" for quest leftovers nothing
--    needs any more;
--  * before a long trip (a travel or flight step, or when smart travel says
--    fly or take a boat) it warns you when your bags are nearly full;
--  * at a merchant it can sell grey items and repair, each only when you turn
--    that setting on, and never in combat.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Bags = {}
Engine.Bags = Bags

local QUEST_CLASS = 12          -- item class "Quest"
local POOR = 0                  -- grey item quality
local DEFAULT_WARN_FREE = 3     -- warn at this many free slots or fewer

Engine:RegisterSetting({
    key = "bagHelper", section = "gear", label = "Bag helper", default = true,
    tooltip = "Marks items your route still needs (keep) and quest leftovers you can sell, "
        .. "and warns you before a long trip when your bags are nearly full.",
})
Engine:RegisterSetting({
    key = "sellGreys", section = "gear", label = "Sell grey items at merchants", default = false,
    tooltip = "When you talk to a merchant, sell every grey (poor quality) item in your bags.",
})
Engine:RegisterSetting({
    key = "autoRepair", section = "gear", label = "Repair at merchants", default = false,
    tooltip = "When you talk to a merchant who can repair, repair all your gear if you can afford it.",
})

local function On(key) return Engine:GetSetting(key) == true end
local function InCombat() return InCombatLockdown and InCombatLockdown() or false end

---------------------------------------------------------------------------
-- Game wrappers (modern C_Container first, the older globals as a fallback)
---------------------------------------------------------------------------
local function LastBag() return NUM_BAG_SLOTS or 4 end

local function NumSlots(bag)
    local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    return f and f(bag) or 0
end

local function SlotInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        return C_Container.GetContainerItemInfo(bag, slot)
    end
    if GetContainerItemInfo then
        local tex, count, locked, quality, _, _, link, _, noValue, itemID = GetContainerItemInfo(bag, slot)
        if not tex then return nil end
        return { iconFileID = tex, stackCount = count, isLocked = locked, quality = quality,
                 hyperlink = link, hasNoValue = noValue, itemID = itemID }
    end
end

local function QuestInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemQuestInfo then
        return C_Container.GetContainerItemQuestInfo(bag, slot)
    end
    if GetContainerItemQuestInfo then
        local isQuestItem, questID, isActive = GetContainerItemQuestInfo(bag, slot)
        return { isQuestItem = isQuestItem, questID = questID, isActive = isActive }
    end
end

local function UseItem(bag, slot)
    local f = (C_Container and C_Container.UseContainerItem) or UseContainerItem
    if f then f(bag, slot) end
end

local function ItemInfo(item)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get or not item then return nil end
    return get(item)
end

local function ItemClass(item)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get or not item then return nil end
    local itemID, _, _, _, _, classID = get(item)
    return classID, itemID
end

local function SellPrice(item)
    local info = { ItemInfo(item) }
    return tonumber(info[11]) or 0
end

-- Free slots in ordinary bags (quivers, ammo pouches and soul bags don't count).
function Bags:FreeSlots()
    local f = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    if not f then return nil end
    local free = 0
    for bag = 0, LastBag() do
        local n, family = f(bag)
        n, family = tonumber(Engine.Plain(n)), tonumber(Engine.Plain(family))
        if (family or 0) == 0 then free = free + (n or 0) end
    end
    return free
end

-- Calls fn(bag, slot, info) for every filled bag slot.
function Bags:EachItem(fn)
    for bag = 0, LastBag() do
        for slot = 1, NumSlots(bag) or 0 do
            local info = SlotInfo(bag, slot)
            if info and (info.itemID or info.hyperlink) then fn(bag, slot, info) end
        end
    end
end

---------------------------------------------------------------------------
-- What's needed
---------------------------------------------------------------------------
local function QuestDone(qid)
    return Engine.IsQuestDone and Engine:IsQuestDone(tonumber(qid)) or false
end

-- Items a route step still needs: step.itemId (things to buy, collect or
-- use) and step.item (quest-start items, keys). A step tied to a quest
-- counts until that quest is handed in; any other step counts while it's
-- still ahead of you.
function Bags:RouteItems()
    local need = {}
    local guide = Engine:GetActiveGuide()
    if not guide then return need end
    local current = AetherGuideCharDB and AetherGuideCharDB.stepIndex or 1
    for i, step in ipairs(guide.steps or {}) do
        local a, b = tonumber(step.itemId), tonumber(step.item)
        if (a or b) and Engine:IsStepApplicable(step) and not Engine:IsStepSkipped(guide.id, i) then
            local still
            if step.questId then still = not QuestDone(step.questId) else still = i >= current end
            if still then
                if a then need[a] = true end
                if b then need[b] = true end
            end
        end
    end
    return need
end

-- Text of every unfinished item objective in your quest log, lowercased.
local function QuestLogItemObjectives()
    local out = {}
    if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return out end
    local ids = {}
    if C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, (C_QuestLog.GetNumQuestLogEntries()) or 0 do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID then ids[#ids + 1] = info.questID end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        for i = 1, (GetNumQuestLogEntries()) or 0 do
            local _, _, _, isHeader, _, _, _, qid = GetQuestLogTitle(i)
            if not isHeader and qid then ids[#ids + 1] = qid end
        end
    end
    for _, qid in ipairs(ids) do
        for _, obj in ipairs(C_QuestLog.GetQuestObjectives(qid) or {}) do
            if obj.type == "item" and obj.text then out[#out + 1] = obj.text:lower() end
        end
    end
    return out
end

local function NeededByLog(itemID, objectives)
    local name = ItemInfo(itemID)
    if not name or name == "" then return false end
    name = name:lower()
    for _, text in ipairs(objectives) do
        if text:find(name, 1, true) then return true end
    end
    return false
end

-- Quest items with a "Use:" effect are usually used on a quest you're on, so
-- they're never called leftovers unless their own quest is done.
local function HasUse(itemID)
    local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    return f and f(itemID) ~= nil or false
end

-- Works out every item's status from your bags, the route and your quest
-- log. status[itemID] = { kind = "keep"|"sell", why = "..." }.
local cache
function Bags:Invalidate() cache = nil end

function Bags:Scan()
    if cache then return cache end
    local status = {}
    local route = self:RouteItems()
    local objectives = QuestLogItemObjectives()
    local hasGuide = Engine:GetActiveGuide() ~= nil
    self:EachItem(function(bag, slot, info)
        local itemID = info.itemID or select(2, ItemClass(info.hyperlink))
        if not itemID or status[itemID] then return end
        local q = QuestInfo(bag, slot) or {}
        if route[itemID] then
            status[itemID] = { kind = "keep", why = L["a later route step needs this"] }
        elseif q.questID and not QuestDone(q.questID) and Engine.WantsToAccept and Engine:WantsToAccept(q.questID) then
            status[itemID] = { kind = "keep", why = L["starts a quest on your route"] }
        elseif NeededByLog(itemID, objectives) then
            status[itemID] = { kind = "keep", why = L["a quest in your log needs this"] }
        elseif q.questID and QuestDone(q.questID) then
            status[itemID] = { kind = "sell", why = L["its quest is done"] }
        elseif hasGuide and ItemClass(info.hyperlink or itemID) == QUEST_CLASS and not q.isActive
            and not HasUse(itemID)
            and not (q.questID and C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q.questID)) then
            status[itemID] = { kind = "sell", why = L["no quest in your log or on your route needs it"] }
        end
    end)
    for id in pairs(route) do
        if not status[id] then status[id] = { kind = "keep", why = L["a later route step needs this"] } end
    end
    cache = status
    return status
end

function Bags:Status(itemID)
    itemID = tonumber(itemID)
    if not itemID then return nil end
    return self:Scan()[itemID]
end

-- Quest leftovers in your bags: { { bag, slot, itemID, link, price } }.
function Bags:Leftovers()
    local out, status = {}, self:Scan()
    self:EachItem(function(bag, slot, info)
        local s = info.itemID and status[info.itemID]
        if s and s.kind == "sell" then
            out[#out + 1] = { bag = bag, slot = slot, itemID = info.itemID, link = info.hyperlink,
                              price = SellPrice(info.hyperlink or info.itemID) }
        end
    end)
    return out
end

-- The tooltip line, or nil.
function Bags:TooltipLine(itemID)
    if not On("bagHelper") then return nil end
    local s = self:Status(itemID)
    if not s then return nil end
    if s.kind == "keep" then
        return L["AetherGuide: keep, "] .. s.why, 0.4, 0.85, 1
    end
    local priced = SellPrice(itemID) > 0
    return (L["AetherGuide: quest leftover, safe to %s (%s)"]):format(priced and L["sell"] or L["throw away"], s.why), 1, 0.85, 0.4
end

---------------------------------------------------------------------------
-- Long trips with full bags
---------------------------------------------------------------------------
function Bags:WarnAt()
    local n = AetherGuideDB and tonumber(AetherGuideDB.bagWarnFree)
    return n or DEFAULT_WARN_FREE
end

function Bags:IsLongTrip(step)
    if not step then return false end
    if step.action == "TRAVEL" or step.action == "FLY" then return true end
    if Engine.GetTravelHint then
        local ok, hint = pcall(Engine.GetTravelHint, Engine, step)
        if ok and hint and (hint.kind == "fly" or hint.kind == "ship") then return true end
    end
    return false
end

-- The warning text for this step, or nil.
function Bags:TripWarning(step)
    if not On("bagHelper") or not self:IsLongTrip(step) then return nil end
    local free = self:FreeSlots()
    if not free or free > self:WarnAt() then return nil end
    local text = free == 0 and L["Your bags are full"] or
        (L["Your bags are nearly full (free slots: %d)"]):format(free)
    text = text .. L[". Make room before this trip"]
    local left = #self:Leftovers()
    if left > 0 then
        text = text .. (L[", quest leftovers that can go: %d"]):format(left)
    end
    return text .. "."
end

Engine:RegisterNoteLine("bags", function(step)
    local w = Bags:TripWarning(step)
    return w and (AetherGuide:ThemeText("|cffffd966") .. w .. "|r") or nil
end, 40)

local warned = {}
function Bags:CheckTrip(guide, step, idx)
    local w = self:TripWarning(step)
    if not w then return end
    local key = (guide and guide.id or "?") .. ":" .. tostring(idx)
    if warned[key] then return end
    warned[key] = true
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. w)
end

---------------------------------------------------------------------------
-- At a merchant: sell greys, repair
---------------------------------------------------------------------------
local function Money(c)
    c = math.floor(tonumber(c) or 0)
    local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if cp > 0 or #parts == 0 then parts[#parts + 1] = cp .. "c" end
    return table.concat(parts, " ")
end
Bags.Money = Money

function Bags:Greys()
    local out = {}
    self:EachItem(function(bag, slot, info)
        if info.quality == POOR and not info.hasNoValue and not info.isLocked then
            local price = SellPrice(info.hyperlink or info.itemID)
            if price > 0 then
                out[#out + 1] = { bag = bag, slot = slot, value = price * (info.stackCount or 1) }
            end
        end
    end)
    return out
end

function Bags:Repair()
    if not On("autoRepair") or InCombat() then return false end
    if not (CanMerchantRepair and CanMerchantRepair() and GetRepairAllCost and RepairAllItems) then return false end
    local cost, canRepair = GetRepairAllCost()
    if not canRepair or not cost or cost <= 0 then return false end
    if GetMoney and GetMoney() < cost then
        AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r not enough money to repair everything (%s)."])):format(Money(cost)))
        return false
    end
    RepairAllItems()
    AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r repaired your gear for %s."])):format(Money(cost)))
    return true
end

local merchantOpen = false
local BATCH = 10
-- Sells greys a few at a time (the game can drop a flood of sales), then repairs.
function Bags:AtMerchant()
    if InCombat() then return end
    local greys = On("sellGreys") and self:Greys() or {}
    if #greys == 0 then self:Repair(); return end
    local total, sold, i = 0, 0, 1
    local function Step()
        if not merchantOpen or InCombat() then return end
        local last = math.min(i + BATCH - 1, #greys)
        for n = i, last do
            local g = greys[n]
            local info = SlotInfo(g.bag, g.slot)
            if info and info.quality == POOR and not info.isLocked then
                UseItem(g.bag, g.slot)
                total, sold = total + g.value, sold + 1
            end
        end
        i = last + 1
        if i <= #greys and C_Timer and C_Timer.After then
            C_Timer.After(0.3, Engine:Guard("sell greys", Step))
            return
        elseif i <= #greys then
            return Step()
        end
        if sold > 0 then
            AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r grey items sold: %d, for %s."])):format(sold, Money(total)))
        end
        self:Repair()
    end
    Step()
end

---------------------------------------------------------------------------
-- /ag bags
---------------------------------------------------------------------------
Engine:RegisterSlash("bags", function(rest)
    rest = (rest or ""):lower()
    local n = tonumber(rest:match("^warn%s+(%d+)"))
    if n then
        AetherGuideDB.bagWarnFree = n
        AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r you'll be warned before a trip when %d or fewer bag slots are free."])):format(n))
        return
    end
    for _, word in ipairs({ "greys", "repair", "helper" }) do
        local v = rest:match("^" .. word .. "%s+(%a+)$")
        if v == "on" or v == "off" then
            local key = ({ greys = "sellGreys", repair = "autoRepair", helper = "bagHelper" })[word]
            Engine:SetSetting(key, v == "on")
        end
    end
    local function onoff(k) return On(k) and AetherGuide:ThemeText("|cff66ff99on|r") or AetherGuide:ThemeText("|cffff5555off|r") end
    AetherGuide.Out(AetherGuide:ThemeText(L["|cff66d9ffAetherGuide bag helper|r "]) .. onoff("bagHelper") .. L[", sell greys "] .. onoff("sellGreys")
        .. ", repair " .. onoff("autoRepair") .. ".")
    local free = Bags:FreeSlots()
    if free then AetherGuide.Out((L["  %d free bag slots (warning at %d or fewer)."]):format(free, Bags:WarnAt())) end
    local left = Bags:Leftovers()
    if #left > 0 then
        AetherGuide.Out(L["  Quest leftovers you can sell or throw away:"])
        for _, l in ipairs(left) do AetherGuide.Out("    " .. (l.link or ItemInfo(l.itemID) or ("item " .. l.itemID))) end
    end
    AetherGuide.Out(L["  /ag bags greys on||off, /ag bags repair on||off, /ag bags helper on||off, /ag bags warn <free slots>"])
end, "bag helper: keep or sell, greys, repair")

---------------------------------------------------------------------------
-- Hooks and events
---------------------------------------------------------------------------
local function AddLine(tooltip)
    if not tooltip or not tooltip.GetItem then return end
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    local _, link = tooltip:GetItem()
    local _, itemID = ItemClass(link)
    if not itemID then return end
    local text, r, g, b = Bags:TooltipLine(itemID)
    if text then
        tooltip:AddLine(text, r, g, b, true)
        if tooltip.Show then tooltip:Show() end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, Engine:Guard("bag tooltip", AddLine))
elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", Engine:Guard("bag tooltip", AddLine))
    if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetItem", Engine:Guard("bag tooltip", AddLine)) end
end

Engine:RegisterCallback("STEP_CHANGED", function(guide, step, idx)
    Bags:Invalidate()
    Bags:CheckTrip(guide, step, idx)
end)

local events = AetherGuide:EventFrame("Bags")
AetherGuide.SafeRegister(events, "BAG_UPDATE_DELAYED")
AetherGuide.SafeRegister(events, "QUEST_LOG_UPDATE")
AetherGuide.SafeRegister(events, "MERCHANT_SHOW")
AetherGuide.SafeRegister(events, "MERCHANT_CLOSED")
events:SetScript("OnEvent", Engine:Guard("bags", function(_, event)
    if event == "MERCHANT_SHOW" then
        merchantOpen = true
        Bags:AtMerchant()
    elseif event == "MERCHANT_CLOSED" then
        merchantOpen = false
    else
        Bags:Invalidate()
    end
end))
