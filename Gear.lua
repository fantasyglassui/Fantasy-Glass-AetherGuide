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
    -- 9.0 (9201): never recommend what you can't wear (the level is said apart).
    local el = self:Eligible(link)
    if el and el.ok == false then
        for _, c in ipairs(el.checks) do if c.ok == false and c.kind ~= "level" then return nil end end
    end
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

---------------------------------------------------------------------------
-- 9.0 (9201) Equipment slot eligibility: can you wear it, and if not, why.
-- Everything comes from the game: the item's slot, level and kind, the
-- classes its tooltip lists, the armor and weapon skills this character
-- knows (its skill list, as the wardrobe reads it) and whether it can dual
-- wield. No class table of our own, so it's right for WoW: Forever.
---------------------------------------------------------------------------
Gear.ANY_SLOT = { INVTYPE_CLOAK = true, INVTYPE_FINGER = true, INVTYPE_NECK = true, INVTYPE_TRINKET = true }
Gear.ARMOR_KIND = { [1] = "cloth", [2] = "leather", [3] = "mail", [4] = "plate" }

local function Norm(s)
    s = tostring(s or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

-- Is there a skill for a weapon or shield kind (the game's own subclass
-- name)? "One-Handed Swords" -> "swords", "Shields" -> "shield". Pure.
function Gear.SkillFor(subName, skills)
    if type(skills) ~= "table" or not subName then return nil end
    local sub = Norm(subName)
    local short = sub:gsub("^one%-handed%s+", "")
    for skill in pairs(skills) do
        local k = Norm(skill)
        if k == sub or k == short or k .. "s" == sub or k .. "s" == short or k == short:gsub("s$", "") then return true end
    end
    return false
end

-- true when you have the skill, false when you don't (and the skill names
-- can be matched in this language), nil when it can't be told. Pure.
function Gear.Knows(subName, me)
    local has = Gear.SkillFor(subName, me.skills)
    if has == true then return true end
    if has == false and me.skillsMatch then return false end
    return nil
end

-- item = { equipLoc, classID, subclassID, subName, reqLevel, classes = {
-- names } | false (no class line) | nil (not read) }; me = { className,
-- level, armor = { cloth = true, ... } | nil, skills = { [name] = true } |
-- nil, skillsMatch (the skill names match the game's subclass names in this
-- language), dualWield = true | false | nil }. { ok = true | false | nil,
-- checks = { { kind, ok, need } } }: false when a check fails, nil when one
-- can't be told. Pure.
function Gear.Eligibility(item, me)
    local checks, any, unknown = {}, false, false
    local function Add(kind, ok, need)
        checks[#checks + 1] = { kind = kind, ok = ok, need = need }
        if ok == false then any = true elseif ok == nil then unknown = true end
    end
    local loc = item.equipLoc
    if not loc or loc == "" or loc == "INVTYPE_NON_EQUIP" or loc == "INVTYPE_NON_EQUIP_IGNORE" or not SLOTS[loc] then
        Add("slot", false, "none")
        return { ok = false, checks = checks }
    end
    if loc == "INVTYPE_WEAPONOFFHAND" then Add("slot", me.dualWield, "dual")
    else Add("slot", true) end
    local req = tonumber(item.reqLevel) or 0
    Add("level", req <= (tonumber(me.level) or 1), req)
    if item.classes == false then Add("class", true)
    elseif type(item.classes) == "table" then
        local ok = false
        for _, c in ipairs(item.classes) do if Norm(c) == Norm(me.className) then ok = true end end
        Add("class", ok, table.concat(item.classes, ", "))
    else Add("class", nil) end
    if item.classID == 4 then
        local kind = Gear.ARMOR_KIND[item.subclassID]
        if Gear.ANY_SLOT[loc] or item.subclassID == 0 then Add("proficiency", true)
        elseif kind then
            local known = type(me.armor) == "table" and me.armor[kind] == true or nil
            if type(me.armor) == "table" and not known then known = false end
            Add("proficiency", known, kind)
        elseif item.subclassID == 6 then
            Add("proficiency", Gear.Knows(item.subName, me), item.subName or "shield")
        else Add("proficiency", nil) end
    elseif item.classID == 2 then
        Add("proficiency", Gear.Knows(item.subName, me), item.subName)
    else
        Add("proficiency", true)
    end
    local ok = true
    if any then ok = false elseif unknown then ok = nil end
    return { ok = ok, checks = checks }
end

local function P(v) return Engine.Plain and Engine.Plain(v) or v end

-- The classes an item's tooltip lists, false with no such line, nil when
-- the tooltip can't be read.
function Gear.ClassesOf(link)
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) or type(ITEM_CLASSES_ALLOWED) ~= "string" then return nil end
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local pat = "^" .. ITEM_CLASSES_ALLOWED:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$"
    for _, line in ipairs(data.lines) do
        local text = P(line.leftText)
        local list = type(text) == "string" and text:match(pat)
        if list then
            local out = {}
            for c in list:gmatch("[^,]+") do out[#out + 1] = Norm(c) end
            return out
        end
    end
    return false
end

-- The item's facts from the game, or nil when it isn't loaded.
function Gear.ItemFacts(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get or not link then return nil end
    local itemID, _, subName, equipLoc, _, classID, subclassID = get(link)
    if not itemID then return nil end
    local info = { ItemInfo(link) }
    return { id = itemID, equipLoc = P(equipLoc), classID = P(classID), subclassID = P(subclassID), subName = P(info[7]) or P(subName),
        reqLevel = tonumber(P(info[5])) or 0, classes = Gear.ClassesOf(link), name = P(info[1]) }
end

-- This character, as the eligibility check needs it.
function Gear.Me()
    local className, classFile = UnitClass and UnitClass("player")
    local _, level = Player()
    local me = { className = P(className), class = P(classFile), level = level }
    local WD = Engine.Wardrobe
    me.armor = WD and WD.KnownArmor and WD.KnownArmor() or nil
    local WS = Engine.WeaponSkills
    if WS and WS.Rows then
        local skills, any = {}, false
        for _, r in ipairs(WS:Rows()) do
            if not r.isHeader and type(r.name) == "string" then skills[r.name] = true; any = true end
        end
        if any then
            me.skills = skills
            -- Do the skill names match the game's weapon kinds in this language at all?
            if GetItemSubClassInfo then
                for sub = 0, 20 do
                    local n = P(GetItemSubClassInfo(2, sub))
                    if type(n) == "string" and n ~= "" and Gear.SkillFor(n, skills) then me.skillsMatch = true; break end
                end
            end
        end
    end
    if CanDualWield then me.dualWield = P(CanDualWield()) and true or false end
    return me
end

function Gear:Eligible(link)
    local facts = Gear.ItemFacts(link)
    if not facts then return nil end
    return Gear.Eligibility(facts, Gear.Me()), facts
end

Gear.CHECK_TEXT = {
    slot = { ok = L["slot: it goes in %s"], no = L["slot: it isn't something you wear"], dual = L["slot: the off hand takes a one-hander only once you can dual wield"] },
    level = { ok = L["level: needs %d, you're there"], no = L["level: needs %d"] },
    class = { ok = L["class: no class limit, or yours is listed"], no = L["class: only %s"], unknown = L["class: the tooltip couldn't be read"] },
    proficiency = { ok = L["skill: you know how to use it"], no = L["skill: you don't know %s"], unknown = L["skill: the game didn't say whether you know it"] },
}

-- Lines for an eligibility result. Pure.
function Gear.EligibilityLines(res, slotName)
    local out = {}
    for _, c in ipairs(res.checks) do
        local t = Gear.CHECK_TEXT[c.kind]
        local line
        if c.ok == true then
            line = c.kind == "level" and t.ok:format(c.need or 0) or c.kind == "slot" and t.ok:format(slotName or "?") or t.ok
        elseif c.ok == false then
            if c.kind == "slot" then line = c.need == "dual" and t.dual or t.no
            else line = t.no:format(c.need or "?") end
        else
            line = c.kind == "slot" and t.dual or t.unknown or "?"
        end
        out[#out + 1] = (c.ok == true and "+ " or c.ok == false and "x " or "? ") .. line
    end
    return out
end

---------------------------------------------------------------------------
-- 9.0 (9204) How sure an item's score is: stats the game didn't give yet,
-- stats the scoring doesn't weigh, and effects (Equip:, Use:, Chance on
-- hit:) a score can't count. Never a silent zero.
---------------------------------------------------------------------------
-- stats = GetItemStats or nil; weights = the scoring's; effects = the
-- tooltip's effect lines (or nil). { missing, unsupported = { keys },
-- conditional = n, labels = { kind } }. Pure.
function Gear.StatUncertainty(stats, weights, effects)
    local out = { unsupported = {}, conditional = 0, labels = {} }
    if type(stats) ~= "table" then
        out.missing = true
        out.labels[#out.labels + 1] = "missing"
        return out
    end
    for key, v in pairs(stats) do
        if (tonumber(v) or 0) ~= 0 and not (weights or {})[key] and key ~= "RESISTANCE0_NAME" then out.unsupported[#out.unsupported + 1] = key end
    end
    table.sort(out.unsupported)
    if #out.unsupported > 0 then out.labels[#out.labels + 1] = "unsupported" end
    out.conditional = #(effects or {})
    if out.conditional > 0 then out.labels[#out.labels + 1] = "conditional" end
    return out
end

-- The effect lines of an item's tooltip (Equip:, Use:, Chance on hit:), or nil.
function Gear.EffectLines(link)
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local starts = {}
    for _, g in ipairs({ ITEM_SPELL_TRIGGER_ONEQUIP, ITEM_SPELL_TRIGGER_ONUSE, ITEM_SPELL_TRIGGER_ONPROC }) do
        if type(g) == "string" and g ~= "" then starts[#starts + 1] = g end
    end
    local out = {}
    for _, line in ipairs(data.lines) do
        local text = P(line.leftText)
        if type(text) == "string" then
            for _, s in ipairs(starts) do if text:sub(1, #s) == s then out[#out + 1] = text; break end end
        end
    end
    return out
end

Gear.UNCERTAIN_TEXT = {
    missing = L["stats not loaded yet: not scored (no zero is put in)"],
    unsupported = L["stats your scoring doesn't weigh: %s"],
    conditional = L["%d effects (Equip, Use, Chance on hit) aren't in the score"],
}

function Gear.UncertaintyLines(u)
    local out = {}
    for _, kind in ipairs(u.labels) do
        local t = Gear.UNCERTAIN_TEXT[kind]
        if kind == "unsupported" then
            local names = {}
            for _, k in ipairs(u.unsupported) do names[#names + 1] = (type(_G[k]) == "string" and _G[k]) or k end
            out[#out + 1] = t:format(table.concat(names, ", "))
        elseif kind == "conditional" then out[#out + 1] = t:format(u.conditional)
        else out[#out + 1] = t end
    end
    return out
end

function Gear:Enabled()
    return not (AetherGuideDB and AetherGuideDB.gearAdvisor == false)
end

-- The tooltip line.
function Gear:TooltipLine(link)
    if not self:Enabled() then return nil end
    local c = self:Compare(link)
    if not c then
        -- 9.0 (9204): an item that can't be scored yet says so, not nothing.
        local facts = Gear.ItemFacts(link)
        if facts and SLOTS[facts.equipLoc or ""] then
            local stats = (C_Item and C_Item.GetItemStats and C_Item.GetItemStats(link)) or (GetItemStats and GetItemStats(link))
            if stats == nil then return L["AetherGuide: stats not loaded yet, not compared"], 0.6, 0.6, 0.6 end
        end
        return nil
    end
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
