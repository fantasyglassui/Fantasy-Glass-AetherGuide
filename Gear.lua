-- AetherGuide/Gear.lua
-- Gear advisor: scores items with the same class stat weights the reward
-- picker uses, compares them with what you're wearing, marks upgrades in
-- item tooltips (quest rewards, bags, vendors, loot) and, out of combat,
-- offers to equip an upgrade that lands in your bags.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Gear = {}
Engine.Gear = Gear

local MIN_GAIN = 0.05   -- at least 5% better
local MIN_POINTS = 0.5  -- and at least half a point of score

-- Inventory slots: 1 head, 2 neck, 3 shoulder, 5 chest, 6 waist, 7 legs,
-- 8 feet, 9 wrist, 10 hands, 11/12 rings, 13/14 trinkets, 15 back,
-- 16 main hand, 17 off hand, 18 ranged.
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPON = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

-- Level at which each class can wield a one-hander in the off hand.
local DUAL_WIELD = { ROGUE = 10, WARRIOR = 20, HUNTER = 20 }

local function Player()
    local classFile = UnitClass and select(2, UnitClass("player"))
    local level = math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0)
    return classFile, level
end

local function ItemInfo(link)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    return get(link)
end

local function EquipLoc(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return nil end
    local itemID, _, _, equipLoc = get(link)
    return equipLoc, itemID
end

local function ReqLevel(link)
    local info = { ItemInfo(link) }
    return tonumber(info[5]) or 0
end

local function Equipped(slot)
    return GetInventoryItemLink and GetInventoryItemLink("player", slot) or nil
end
Gear.Equipped = Equipped

function Gear:Score(link, classFile, level, roleOverride)
    if not link then return 0 end
    -- 9.0 (9048): a role's weights never make an item your class can't use
    -- (or can't use yet) worth anything; the class rule comes first.
    if roleOverride and roleOverride~="class" and Engine.Endgame then
        if Engine:CanClassUseItem(link, classFile, level) ~= true then return nil end
        return Engine.Endgame:RoleScore(link,roleOverride)
    end
    local score=Engine:ScoreItemForClass(link, classFile, level)
    if score==nil then return nil end
    local g=Engine:GetActiveGuide()
    if g and g.pack=="endgame" and Engine.Endgame then
        local role=Engine.Endgame:Role(); if role~="class" then return Engine.Endgame:RoleScore(link,role) or nil end
    end
    return score
end

-- What putting this item on would replace, and the score you'd give up.
-- Returns slot, oldScore, oldLink (oldLink nil for an empty slot).
function Gear:BestSlot(link, classFile, level, roleOverride)
    local equipLoc = EquipLoc(link)
    local slots = equipLoc and SLOTS[equipLoc]
    if not slots then return nil end
    if equipLoc == "INVTYPE_WEAPON" and level >= (DUAL_WIELD[classFile] or math.huge) then
        slots = { 16, 17 }
    end
    local main = Equipped(16)
    local mainIs2H = main and EquipLoc(main) == "INVTYPE_2HWEAPON"

    if equipLoc == "INVTYPE_2HWEAPON" then
        -- Replaces both hands.
        local off = Equipped(17)
        local a, b = 0, 0
        if main then a = self:Score(main, classFile, level, roleOverride) end
        if off then b = self:Score(off, classFile, level, roleOverride) end
        if a == nil or b == nil then return nil end -- not loaded yet
        return 16, a + b, main
    end
    if mainIs2H then
        -- Holding a two-hander: an off-hand item would take it off, and a
        -- one-hander can only replace it in the main hand.
        local keep = {}
        for _, s in ipairs(slots) do if s ~= 17 then keep[#keep + 1] = s end end
        if #keep == 0 then return nil end
        slots = keep
    end

    -- With two slots (rings, trinkets, dual wield), replace the weaker one.
    local bestSlot, bestOld, bestLink
    for _, slot in ipairs(slots) do
        local cur = Equipped(slot)
        local score = 0
        if cur then
            score = self:Score(cur, classFile, level, roleOverride)
            if score == nil then return nil end -- not loaded yet: don't guess
        end
        if not bestOld or score < bestOld then bestSlot, bestOld, bestLink = slot, score, cur end
    end
    return bestSlot, bestOld, bestLink
end

-- Is this item an upgrade? Returns nil when it isn't (or we can't tell),
-- else { slot, gain (0.15 = 15%), replaces = link or nil, reqLevel, wearable }.
function Gear:Compare(link, roleOverride)
    if not link then return nil end
    local classFile, level = Player()
    if not classFile then return nil end
    local isEquippable = (C_Item and C_Item.IsEquippableItem) or IsEquippableItem
    if isEquippable and not isEquippable(link) then return nil end
    local newScore = self:Score(link, classFile, math.max(level, ReqLevel(link)), roleOverride)
    if not newScore or newScore <= 0 then return nil end
    local slot, oldScore, oldLink = self:BestSlot(link, classFile, level, roleOverride)
    if not slot or not oldScore then return nil end
    if oldLink and oldLink == link then return nil end
    if newScore < oldScore * (1 + MIN_GAIN) or newScore - oldScore < MIN_POINTS then return nil end
    local req = ReqLevel(link)
    return {
        slot = slot,
        gain = oldScore > 0 and (newScore - oldScore) / oldScore or 1,
        replaces = oldLink,
        reqLevel = req,
        wearable = req <= level,
        newScore = newScore,
        oldScore = oldScore,
    }
end

function Gear:Enabled()
    return not (AetherGuideDB and AetherGuideDB.gearAdvisor == false)
end

-- The tooltip line.
function Gear:TooltipLine(link)
    if not self:Enabled() then return nil end
    local c = self:Compare(link)
    if not c then return nil end
    local what = c.replaces and (ItemInfo(c.replaces) or L["what you're wearing"]) or L["an empty slot"]
    if not c.wearable then
        return L["AetherGuide: upgrade at level %d"]:format(c.reqLevel), 1, 0.85, 0.4
    end
    if not c.replaces then
        return L["AetherGuide: upgrade (fills an empty slot)"], 0.4, 1, 0.6
    end
    return L["AetherGuide: upgrade, +%d%% over %s"]:format(math.floor(c.gain * 100 + 0.5), what), 0.4, 1, 0.6
end

---------------------------------------------------------------------------
-- Bags: find upgrades you can put on now.
---------------------------------------------------------------------------
local function BagLinks()
    local out = {}
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local itemLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
    if not numSlots or not itemLink then return out end
    for bag = 0, 4 do
        for slot = 1, numSlots(bag) or 0 do
            local link = itemLink(bag, slot)
            if link then out[#out + 1] = link end
        end
    end
    return out
end

local function Dismissed()
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB.gearDismissed = AetherGuideCharDB.gearDismissed or {}
    return AetherGuideCharDB.gearDismissed
end

-- The best upgrade in your bags you can wear now and haven't turned down.
function Gear:FindBagUpgrade()
    local best
    local dismissed = Dismissed()
    for _, link in ipairs(BagLinks()) do
        local _, itemID = EquipLoc(link)
        if itemID and not dismissed[itemID] then
            local c = self:Compare(link)
            if c and c.wearable and (not best or c.gain > best.gain) then
                c.link, c.itemID = link, itemID
                best = c
            end
        end
    end
    return best
end

function Gear:Equip(c)
    if not c or (InCombatLockdown and InCombatLockdown()) then return false end
    local equip = (C_Item and C_Item.EquipItemByName) or EquipItemByName
    if not equip then return false end
    equip(c.link, c.slot)
    return true
end

function Gear:Dismiss(c)
    if c and c.itemID then Dismissed()[c.itemID] = true end
end

---------------------------------------------------------------------------
-- The offer window
---------------------------------------------------------------------------
local offer, offerText, current
local function BuildOffer()
    if offer then return offer end
    offer = CreateFrame("Frame", "AetherGuideGearOffer", UIParent, "BackdropTemplate")
    offer:SetSize(300, 74)
    offer:SetPoint("TOP", UIParent, "TOP", 0, -140)
    offer:SetFrameStrata("DIALOG")
    offer:SetClampedToScreen(true)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(offer, 0.9) end
    offer:Hide()

    local title = offer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText(AetherGuide:ThemeText("|cff66d9ffAetherGuide|r ") .. L["gear upgrade"])

    offerText = offer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    offerText:SetPoint("TOPLEFT", 10, -24)
    offerText:SetPoint("RIGHT", -10, 0)
    offerText:SetJustifyH("LEFT")

    local make = Engine.CreateGlassButton
    local equipBtn = make and make(offer, 80, 20, L["Equip"])
    local laterBtn = make and make(offer, 80, 20, L["Not this one"])
    if equipBtn and laterBtn then
        laterBtn:SetPoint("BOTTOMRIGHT", -10, 8)
        equipBtn:SetPoint("RIGHT", laterBtn, "LEFT", -6, 0)
        equipBtn:SetScript("OnClick", function()
            Gear:Equip(current)
            offer:Hide()
        end)
        laterBtn:SetScript("OnClick", function()
            Gear:Dismiss(current)
            offer:Hide()
        end)
    end
    return offer
end

function Gear:Offer(c)
    if not c then return end
    BuildOffer()
    current = c
    local old = c.replaces and (ItemInfo(c.replaces) or L["your current item"]) or L["an empty slot"]
    offerText:SetText(L["%s is better than %s (+%d%%)."]:format(c.link, old, math.floor(c.gain * 100 + 0.5)))
    offer:Show()
end

function Gear:Check()
    if not self:Enabled() then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if offer and offer:IsShown() then return end
    local c = self:FindBagUpgrade()
    if c then self:Offer(c) end
end

---------------------------------------------------------------------------
-- Hooks and events
---------------------------------------------------------------------------
local function AddLine(tooltip)
    if not tooltip or not tooltip.GetItem then return end
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end -- not the comparison tooltips
    local _, link = tooltip:GetItem()
    if not link then return end
    local text, r, g, b = Gear:TooltipLine(link)
    if text then
        tooltip:AddLine(text, r, g, b)
        if tooltip.Show then tooltip:Show() end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, Engine:Guard("gear tooltip", AddLine))
elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", Engine:Guard("gear tooltip", AddLine))
    if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetItem", Engine:Guard("gear tooltip", AddLine)) end
end

local events = AetherGuide:EventFrame("Gear")
AetherGuide.SafeRegister(events, "BAG_UPDATE_DELAYED")
AetherGuide.SafeRegister(events, "PLAYER_REGEN_ENABLED")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(events, "PLAYER_EQUIPMENT_CHANGED")
local pending = false
events:SetScript("OnEvent", Engine:Guard("gear", function(_, event)
    if event == "PLAYER_EQUIPMENT_CHANGED" and offer and offer:IsShown() and current then
        -- Put it on by hand, or something else changed: check the offer still stands.
        if not Gear:Compare(current.link) then offer:Hide() end
    end
    if pending then return end
    pending = true
    local function Run()
        pending = false
        Gear:Check()
    end
    if C_Timer and C_Timer.After then C_Timer.After(1, Engine:Guard("gear", Run)) else Run() end
end))
