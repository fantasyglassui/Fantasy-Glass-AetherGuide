-- AetherGuide/RewardRules.lua
-- Your own reward rules: tell the quest reward picker what you value.
--   /ag prefer sword          take swords when one is offered
--   /ag prefer stat stamina   count stamina for more
--   /ag prefer upgrade        take the biggest upgrade over what you wear
--   /ag prefer money          take whatever sells for most
-- Rules sit on top of Engine:PickBestReward (Rewards.lua). A reward the
-- route itself names still wins, and with no rules nothing changes.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Rules = {}
Engine.RewardRules = Rules

Engine:RegisterSetting({
    key = "useRewardRules", section = "gear", label = "My reward rules", default = true,
    tooltip = "Use the reward rules you set with /ag prefer when picking quest rewards.",
})

-- Weapon kinds by item subclass (see Rewards.lua).
local WEAPONS = {
    axe = { 0, 1 }, mace = { 4, 5 }, sword = { 7, 8 }, polearm = { 6 }, staff = { 10 },
    fist = { 13 }, dagger = { 15 }, thrown = { 16 }, bow = { 2 }, gun = { 3 },
    crossbow = { 18 }, wand = { 19 },
}
local WEAPON_ALIASES = { staves = "staff", ["fist weapon"] = "fist", ["fist weapons"] = "fist",
    knife = "dagger", knives = "dagger", ["thrown weapons"] = "thrown" }
local PLURAL = { staff = "staves", fist = "fist weapons", thrown = "thrown weapons" }

local STATS = {
    strength = "ITEM_MOD_STRENGTH_SHORT", agility = "ITEM_MOD_AGILITY_SHORT",
    stamina = "ITEM_MOD_STAMINA_SHORT", intellect = "ITEM_MOD_INTELLECT_SHORT",
    spirit = "ITEM_MOD_SPIRIT_SHORT", ["attack power"] = "ITEM_MOD_ATTACK_POWER_SHORT",
    ["spell power"] = "ITEM_MOD_SPELL_POWER_SHORT", armor = "RESISTANCE0_NAME",
    dps = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
}
local STAT_ALIASES = {
    str = "strength", agi = "agility", sta = "stamina", stam = "stamina", int = "intellect",
    intelligence = "intellect", spi = "spirit", ap = "attack power", sp = "spell power",
    ["spell damage"] = "spell power", damage = "dps",
}
local STAT_BONUS = 1.0   -- added to the class's own weight for each point

-- The saved rules: { { kind = "weapon"|"stat"|"upgrade"|"money", value = ... } }
function Rules:List()
    if not AetherGuideDB then return {} end
    if type(AetherGuideDB.rewardRuleList) ~= "table" then AetherGuideDB.rewardRuleList = {} end
    return AetherGuideDB.rewardRuleList
end

function Rules:Describe(r)
    if r.kind == "money" then return L["take whatever sells for most"] end
    if r.kind == "upgrade" then return L["take the biggest upgrade over what you wear"] end
    if r.kind == "weapon" then return "prefer " .. (PLURAL[r.value] or (r.value .. "s")) end
    if r.kind == "stat" then return "value " .. r.value .. " more" end
    return "?"
end

-- Reads "sword", "weapon swords", "stat stamina", "agi", "money"...
-- Returns a rule or nil, error text.
function Rules:Parse(text)
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local kindWord, rest = text:match("^(%a+)%s+(.+)$")
    if kindWord == "weapon" or kindWord == "stat" then text = rest end
    if text == "money" or text == "gold" or text == "sell" or text == "vendor" or text == "price" then
        return { kind = "money" }
    end
    if text == "upgrade" or text == "upgrades" then return { kind = "upgrade" } end
    if kindWord ~= "stat" then
        local w = WEAPON_ALIASES[text] or text
        if not WEAPONS[w] then w = w:gsub("s$", "") end
        if WEAPONS[w] then return { kind = "weapon", value = w } end
    end
    if kindWord ~= "weapon" then
        local s = STAT_ALIASES[text] or text
        if STATS[s] then return { kind = "stat", value = s } end
    end
    return nil, (L["I don't know \"%s\"."]):format(text)
end

function Rules:Add(rule)
    local list = self:List()
    for i = #list, 1, -1 do
        local r = list[i]
        if r.kind == rule.kind and r.value == rule.value then table.remove(list, i) end
    end
    list[#list + 1] = rule
end

function Rules:Remove(rule)
    local list, removed = self:List(), false
    for i = #list, 1, -1 do
        if list[i].kind == rule.kind and list[i].value == rule.value then
            table.remove(list, i)
            removed = true
        end
    end
    return removed
end

---------------------------------------------------------------------------
-- Picking
---------------------------------------------------------------------------
local function Instant(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if get then return get(link) end
end
local function Stats(link)
    if C_Item and C_Item.GetItemStats then return C_Item.GetItemStats(link) end
    if GetItemStats then return GetItemStats(link) end
end
local function Price(link)
    local info = { (C_Item and C_Item.GetItemInfo or GetItemInfo)(link) }
    return tonumber(info[11]) or 0
end

local function IsWeaponKind(link, kinds)
    local _, _, _, _, _, classID, subclassID = Instant(link)
    if classID ~= 2 then return false end
    for _, w in ipairs(kinds) do
        for _, sub in ipairs(WEAPONS[w] or {}) do
            if sub == subclassID then return true end
        end
    end
    return false
end

-- The class score plus the bonus for stats you said you value.
function Rules:Score(link, classFile, level, statKeys)
    local base = Engine:ScoreItemForClass(link, classFile, level)
    if not base then return nil end
    if #statKeys == 0 then return base end
    local stats = Stats(link) or {}
    for _, key in ipairs(statKeys) do
        base = base + STAT_BONUS * (tonumber(stats[key]) or 0)
    end
    return base
end

-- Index of the reward to take under these rules, or nil to fall back to
-- the usual picker. Same caution as the usual picker: if any choice isn't
-- loaded yet, don't guess.
function Rules:Pick(numChoices, rules)
    if not numChoices or numChoices < 2 or not GetQuestItemLink then return nil end
    rules = rules or self:List()
    if #rules == 0 then return nil end
    local classFile = UnitClass and select(2, UnitClass("player"))
    local level = UnitLevel and UnitLevel("player") or 1

    local links = {}
    for i = 1, numChoices do
        links[i] = GetQuestItemLink("choice", i)
        if not links[i] then return nil end
        if Engine:CanClassUseItem(links[i], classFile, level) == nil then return nil end
    end

    local money, upgrade, weapons, statKeys = false, false, {}, {}
    for _, r in ipairs(rules) do
        if r.kind == "money" then money = true
        elseif r.kind == "upgrade" then upgrade = true
        elseif r.kind == "weapon" then weapons[#weapons + 1] = r.value
        elseif r.kind == "stat" and STATS[r.value] then statKeys[#statKeys + 1] = STATS[r.value] end
    end

    if money then
        local best, bestPrice = nil, -1
        for i, link in ipairs(links) do
            local p = Price(link)
            if p > bestPrice then best, bestPrice = i, p end
        end
        return best
    end

    -- The choices to weigh: those you can use, narrowed to your weapon kinds
    -- when one of them is on offer.
    local pool = {}
    for i, link in ipairs(links) do
        if Engine:CanClassUseItem(link, classFile, level) then pool[#pool + 1] = i end
    end
    if #weapons > 0 then
        local narrowed = {}
        for _, i in ipairs(pool) do
            if IsWeaponKind(links[i], weapons) then narrowed[#narrowed + 1] = i end
        end
        if #narrowed > 0 then pool = narrowed end
    end

    if upgrade and Engine.Gear and Engine.Gear.Compare then
        local best, bestGain
        for _, i in ipairs(pool) do
            local c = Engine.Gear:Compare(links[i])
            local gain = c and c.newScore and c.oldScore and (c.newScore - c.oldScore)
            if gain and (not bestGain or gain > bestGain) then best, bestGain = i, gain end
        end
        if best then return best end
    end

    local best, bestScore
    for _, i in ipairs(pool) do
        local s = self:Score(links[i], classFile, level, statKeys)
        if s and s > 0 and (not bestScore or s > bestScore) then best, bestScore = i, s end
    end
    if best then return best end
    -- A preferred weapon with no stats at all still beats the fallback.
    if #weapons > 0 and #pool == 1 and IsWeaponKind(links[pool[1]], weapons) then return pool[1] end
    return nil
end

-- Wrap the usual picker: rules first, then the usual choice.
local basePick = Engine.PickBestReward
if basePick then
    function Engine:PickBestReward(numChoices)
        if Engine:GetSetting("useRewardRules") ~= false then
            local ok, pick = pcall(Rules.Pick, Rules, numChoices)
            if not ok then
                Engine:ReportError("reward rules", pick)
            elseif pick then
                return pick
            end
        end
        return basePick(self, numChoices)
    end
end

---------------------------------------------------------------------------
-- /ag prefer
---------------------------------------------------------------------------
local function Say(text) print("|cff66d9ffAetherGuide:|r " .. text) end

function Rules:PrintHelp()
    print("|cff66d9ffAetherGuide reward rules|r: " .. L["tell the reward picker what you value."])
    print(L["  /ag prefer <weapon>  take that weapon kind when offered: axe, mace, sword, dagger, staff, polearm, fist, bow, gun, crossbow, thrown, wand"])
    print(L["  /ag prefer stat <stat>  count a stat for more: strength, agility, stamina, intellect, spirit, attack power, spell power, armor, dps"])
    print(L["  /ag prefer upgrade  take the biggest upgrade over what you're wearing"])
    print(L["  /ag prefer money  take whatever sells for most (overrides the rest)"])
    print(L["  /ag prefer no <rule>  remove one rule, /ag prefer clear  remove all"])
    print(L["  A reward the route names still comes first. Turn auto-picking off with /ag rewards."])
end

function Rules:PrintList()
    local list = self:List()
    if #list == 0 then
        Say(L["no reward rules yet, so rewards are picked by your class's stats. /ag prefer help shows how to add some."])
        return
    end
    Say(L["your reward rules"] .. (Engine:GetSetting("useRewardRules") == false and L[" (turned off in settings):"] or ":"))
    for i, r in ipairs(list) do print(("  %d. %s"):format(i, self:Describe(r))) end
end

Engine:RegisterSlash("prefer", function(rest)
    local text = (rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" or text == "list" then return Rules:PrintList() end
    if text == "help" or text == "?" then return Rules:PrintHelp() end
    if text == "clear" or text == "reset" or text == "none" then
        local list = Rules:List()
        for i = #list, 1, -1 do list[i] = nil end
        return Say(L["reward rules cleared. Rewards are picked by your class's stats."])
    end
    local negate = text:match("^no%s+(.+)$") or text:match("^remove%s+(.+)$")
    local n = negate and tonumber(negate)
    if n then
        local list = Rules:List()
        if list[n] then
            local r = table.remove(list, n)
            return Say("removed: " .. Rules:Describe(r) .. ".")
        end
        return Say(L["there's no rule number "] .. n .. ".")
    end
    local rule, err = Rules:Parse(negate or text)
    if not rule then
        Say(err .. L[" Type /ag prefer help for the list."])
        return
    end
    if negate then
        if Rules:Remove(rule) then Say("removed: " .. Rules:Describe(rule) .. ".")
        else Say(L["you didn't have that rule."]) end
        return
    end
    Rules:Add(rule)
    Say("added: " .. Rules:Describe(rule) .. ".")
end, "your own reward rules (/ag prefer help)")
