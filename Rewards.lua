-- AetherGuide/Rewards.lua
-- Picks the best quest reward for the player's class when a route turn-in
-- offers a choice. Each choice is scored from its stats in game: items the
-- class can't use are skipped, and if nothing scores (no stats on any
-- choice) the most valuable item is taken. If any item's details aren't
-- loaded yet, nothing is picked and the player chooses as usual.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

-- Stat weights per class, using the stat keys GetItemStats returns.
local STR, AGI, STA, INT, SPI = "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT",
    "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT"
local SP, AP, DPS, ARMOR = "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_ATTACK_POWER_SHORT",
    "ITEM_MOD_DAMAGE_PER_SECOND_SHORT", "RESISTANCE0_NAME"

local WEIGHTS = {
    WARRIOR = { [STR] = 1.0, [AGI] = 0.6, [STA] = 0.6, [AP] = 0.5, [DPS] = 3.0, [ARMOR] = 0.02 },
    PALADIN = { [STR] = 1.0, [STA] = 0.6, [INT] = 0.5, [AGI] = 0.3, [SPI] = 0.2, [AP] = 0.5, [DPS] = 3.0, [ARMOR] = 0.02 },
    HUNTER  = { [AGI] = 1.0, [STA] = 0.5, [INT] = 0.3, [AP] = 0.5, [DPS] = 2.0, [ARMOR] = 0.01 },
    ROGUE   = { [AGI] = 1.0, [STR] = 0.5, [STA] = 0.5, [AP] = 0.5, [DPS] = 3.0, [ARMOR] = 0.01 },
    PRIEST  = { [INT] = 1.0, [SPI] = 0.7, [STA] = 0.5, [SP] = 0.8, [DPS] = 0.1, [ARMOR] = 0.01 },
    SHAMAN  = { [INT] = 0.8, [STR] = 0.6, [AGI] = 0.5, [STA] = 0.5, [SPI] = 0.3, [SP] = 0.6, [DPS] = 2.0, [ARMOR] = 0.02 },
    MAGE    = { [INT] = 1.0, [SPI] = 0.6, [STA] = 0.5, [SP] = 0.8, [DPS] = 0.1, [ARMOR] = 0.01 },
    WARLOCK = { [INT] = 1.0, [STA] = 0.7, [SPI] = 0.3, [SP] = 0.8, [DPS] = 0.1, [ARMOR] = 0.01 },
    DRUID   = { [INT] = 0.8, [AGI] = 0.6, [STR] = 0.5, [STA] = 0.5, [SPI] = 0.5, [SP] = 0.6, [DPS] = 1.0, [ARMOR] = 0.01 },
}

-- Armor subclasses: 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield.
-- Each class's best armor type before and from level 40.
local ARMOR_TYPES = {
    WARRIOR = { 3, 4 }, PALADIN = { 3, 4 }, HUNTER = { 2, 3 }, SHAMAN = { 2, 3 },
    ROGUE = { 2, 2 }, DRUID = { 2, 2 }, PRIEST = { 1, 1 }, MAGE = { 1, 1 }, WARLOCK = { 1, 1 },
}
local SHIELDS = { WARRIOR = true, PALADIN = true, SHAMAN = true }

-- Weapon subclasses each class can use: 0 1H axe, 1 2H axe, 2 bow, 3 gun, 4 1H mace,
-- 5 2H mace, 6 polearm, 7 1H sword, 8 2H sword, 10 staff, 13 fist, 15 dagger,
-- 16 thrown, 18 crossbow, 19 wand.
local WEAPONS = {
    WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 },
    PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
    HUNTER  = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 },
    ROGUE   = { 2, 3, 4, 7, 13, 15, 16, 18 },
    PRIEST  = { 4, 10, 15, 19 },
    SHAMAN  = { 0, 1, 4, 5, 10, 13, 15 },
    MAGE    = { 7, 10, 15, 19 },
    WARLOCK = { 7, 10, 15, 19 },
    DRUID   = { 4, 5, 10, 13, 15 },
}

-- Slots anyone can wear whatever their armor type.
local ANY_CLASS_SLOTS = {
    INVTYPE_CLOAK = true, INVTYPE_FINGER = true, INVTYPE_NECK = true, INVTYPE_TRINKET = true,
}

local function contains(list, value)
    for _, v in ipairs(list or {}) do
        if v == value then return true end
    end
    return false
end

local function ItemInstant(link)
    if C_Item and C_Item.GetItemInfoInstant then return C_Item.GetItemInfoInstant(link) end
    if GetItemInfoInstant then return GetItemInfoInstant(link) end
end

local function ItemStats(link)
    if C_Item and C_Item.GetItemStats then return C_Item.GetItemStats(link) end
    if GetItemStats then return GetItemStats(link) end
end

local function SellPrice(link)
    local info = { (C_Item and C_Item.GetItemInfo or GetItemInfo)(link) }
    return info[11]
end

-- true/false if the class can use the item, nil if we can't tell yet.
function Engine:CanClassUseItem(link, classFile, level)
    local itemID, _, _, equipLoc, _, classID, subclassID = ItemInstant(link)
    if not itemID then return nil end
    if classID == 4 then                      -- armor
        if ANY_CLASS_SLOTS[equipLoc] then return true end
        if subclassID == 6 then return SHIELDS[classFile] == true end
        if subclassID == 0 then return true end -- miscellaneous (off-hand items and the like)
        local types = ARMOR_TYPES[classFile]
        if not types then return nil end
        local best = (level or 1) >= 40 and types[2] or types[1]
        return subclassID >= 1 and subclassID <= best
    elseif classID == 2 then                  -- weapon
        return contains(WEAPONS[classFile], subclassID)
    end
    return true                               -- consumables, bags and so on
end

-- A copy of a class's usual stat weights (the starting point of a scoring profile).
function Engine:ClassStatWeights(classFile)
    local out = {}
    for k, v in pairs(WEIGHTS[classFile] or {}) do out[k] = v end
    return out
end

-- Score for this class, or nil if unusable or not loaded yet.
function Engine:ScoreItemForClass(link, classFile, level)
    local usable = self:CanClassUseItem(link, classFile, level)
    if usable ~= true then return nil end
    local stats = ItemStats(link)
    if not stats then return nil end
    -- 8.1: your own scoring profile (GearProfiles.lua), when you picked one.
    local weights = (self.StatWeightsOverride and self:StatWeightsOverride(classFile)) or WEIGHTS[classFile] or {}
    local score = 0
    for key, value in pairs(stats) do
        score = score + (weights[key] or 0) * (tonumber(value) or 0)
    end
    -- Prefer the heaviest armor the class wears, all else equal.
    local _, _, _, _, _, classID, subclassID = ItemInstant(link)
    if classID == 4 and subclassID and subclassID >= 1 and subclassID <= 4 then
        score = score + subclassID * 0.1
    end
    return score
end

-- Index of the best reward choice, or nil to let the player choose.
function Engine:PickBestReward(numChoices)
    if not numChoices or numChoices < 2 or not GetQuestItemLink then return nil end
    if self.RewardRules and self:GetSetting("useRewardRules") ~= false then
        local ok, pick = pcall(self.RewardRules.Pick, self.RewardRules, numChoices)
        if not ok then self:ReportError("reward rules", pick) elseif pick then return pick end
    end
    local classFile = UnitClass and select(2, UnitClass("player"))
    local level = UnitLevel and UnitLevel("player") or 1
    local bestIdx, bestScore = nil, 0
    local priceIdx, bestPrice = nil, -1
    for i = 1, numChoices do
        local link = GetQuestItemLink("choice", i)
        if not link then return nil end       -- not loaded yet: don't guess
        if self:CanClassUseItem(link, classFile, level) == nil then return nil end
        local score = self:ScoreItemForClass(link, classFile, level)
        if score and score > bestScore then
            bestIdx, bestScore = i, score
        end
        local price = SellPrice(link) or 0
        if price > bestPrice then
            priceIdx, bestPrice = i, price
        end
    end
    return bestIdx or priceIdx
end
