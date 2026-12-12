-- AetherGuide/GearEnchants.lua
-- 8.1 phase 17, Aether Equipment Laboratory: equipment enchantment advisor
-- (8166). /ag character lab enchants [slot]
--
-- For each slot you wear that can take an enchant: whether the item has one
-- now (from its link), and the enchants the add-on's data documents for that
-- slot: the Professions pack's recipes and the ones your own profession
-- window showed you know. Each with the Enchanting skill it needs (and
-- yours), its materials and whether you have them, where the recipe comes
-- from and, when you scanned the prices, what the materials cost (an
-- estimate). Nothing else is listed: an enchant missing from the data is
-- missing here, and the effect is the recipe's own name.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GE = {}
E.GearEnchants = GE

GE.SHOW = 6   -- enchants listed per slot

local function P(v) return E.Plain(v) end

-- The slot word in an enchant's name, and the inventory slots it fits.
GE.SLOTS = {
    bracer = { 9 }, chest = { 5 }, cloak = { 15 }, gloves = { 10 }, boots = { 8 },
    shield = { 17 }, ["2h weapon"] = { 16 }, weapon = { 16, 17 },
}
GE.SLOT_ORDER = { 5, 8, 9, 10, 15, 16, 17 }

-- "Enchant Bracer - Lesser Stamina" -> "bracer", "Lesser Stamina". Pure.
function GE.Parse(name)
    if type(name) ~= "string" then return nil end
    local slot, effect = name:match("^[Ee]nchant%s+(.-)%s+%-%s+(.+)$")
    if not slot then return nil end
    slot = slot:lower()
    if not GE.SLOTS[slot] then return nil end
    return slot, effect
end

-- Does an enchant of this slot word fit what's in an inventory slot? equipLoc
-- is the worn item's. Pure.
function GE.Fits(word, slot, equipLoc)
    local fits = false
    for _, s in ipairs(GE.SLOTS[word] or {}) do if s == slot then fits = true end end
    if not fits then return false end
    if word == "shield" then return equipLoc == "INVTYPE_SHIELD" end
    if word == "2h weapon" then return equipLoc == "INVTYPE_2HWEAPON" end
    if word == "weapon" then
        return equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONMAINHAND" or equipLoc == "INVTYPE_WEAPONOFFHAND"
            or equipLoc == "INVTYPE_2HWEAPON"
    end
    return true
end

-- Has the item in a link an enchant? true, false, or nil when we can't tell. Pure.
function GE.Enchanted(link)
    if type(link) ~= "string" then return nil end
    local e = link:match("item:%-?%d+:(%-?%d*)")
    if e == nil then return nil end
    return (tonumber(e) or 0) > 0
end

-- Every documented enchant: { { name, word, effect, spell, skill, reagents
-- = { {id, count} }, known, from = "pack"|"window" } }. data: the profession
-- data; known: lower-case names your window showed. Pure.
function GE.Catalog(data, known)
    local out, seen = {}, {}
    for spell, r in pairs(data and data.recipes or {}) do
        local word, effect = GE.Parse(type(r) == "table" and r.name)
        if word and (r.profession == nil or r.profession == "Enchanting") then
            local reagents = {}
            for _, v in ipairs(r.reagents or {}) do reagents[#reagents + 1] = { id = v[1], count = v[2] } end
            seen[r.name:lower()] = true
            out[#out + 1] = { name = r.name, word = word, effect = effect, spell = spell, skill = r.from,
                reagents = reagents, known = known and known[r.name:lower()] or false, from = "pack" }
        end
    end
    for name in pairs(known or {}) do
        local word, effect = GE.Parse(name)
        if word and not seen[name] then
            local nice = name:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end)
            out[#out + 1] = { name = nice, word = word, effect = effect, known = true, from = "window", reagents = {} }
        end
    end
    table.sort(out, function(a, b)
        if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) > (b.skill or 0) end
        return a.name < b.name
    end)
    return out
end

-- The enchants for one worn slot, the highest skill first. Pure.
function GE.ForSlot(catalog, slot, equipLoc)
    local out = {}
    for _, c in ipairs(catalog) do if GE.Fits(c.word, slot, equipLoc) then out[#out + 1] = c end end
    return out
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function Faction() return UnitFactionGroup and P(UnitFactionGroup("player")) or nil end

local function KnownNames()
    local RC = E.RecipeCollection
    local k = RC and RC.Known and RC.Known() or {}
    local e = type(k.Enchanting) == "table" and k.Enchanting or nil
    return e and type(e.names) == "table" and e.names or {}
end

local function Count(id)
    local n = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true)) or (GetItemCount and GetItemCount(id, true)) or 0
    return tonumber(P(n)) or 0
end

local function SlotName(slot)
    local QF = E.QuestForecast
    return QF and QF.SLOT_NAMES[slot] or ("#" .. slot)
end

local function EquipLocOf(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get or not link then return nil end
    local ok, _, _, _, loc = pcall(get, link)
    return ok and P(loc) or nil
end

-- One enchant as lines. look = { skill, count(id), name(id), cost(items),
-- source(spell) } so the tests can run it. Pure given look.
function GE.EnchantLines(c, look)
    local out = {}
    local parts = { c.name }
    if c.known then parts[#parts + 1] = L["you know it"]
    elseif c.skill then
        local have = look.skill
        parts[#parts + 1] = have and (L["Enchanting %d, you have %d"]):format(c.skill, have) or (L["Enchanting %d"]):format(c.skill)
    end
    out[#out + 1] = "    " .. table.concat(parts, " - ")
    if #c.reagents > 0 then
        local mats, short = {}, 0
        for _, r in ipairs(c.reagents) do
            local have = look.count(r.id)
            if have < r.count then short = short + 1 end
            mats[#mats + 1] = ("%d %s (%d)"):format(r.count, look.name(r.id), have)
        end
        local line = "      " .. (L["Materials: %s"]):format(table.concat(mats, ", "))
        local cost = look.cost and look.cost(c.reagents)
        if cost then line = line .. " - " .. (L["about %s at prices you saw (%s)"]):format(cost, E:ConfidenceLabel(0.5)) end
        out[#out + 1] = line
    elseif c.from == "window" then
        out[#out + 1] = "      " .. L["From your profession window; its materials show there."]
    end
    if not c.known and c.spell and look.source then
        local s = look.source(c.spell)
        if s then out[#out + 1] = "      " .. (L["Recipe from: %s"]):format(s) end
    end
    return out
end

function GE:Lines(want)
    local PD = E.ProfData
    if PD and not (InCombatLockdown and InCombatLockdown()) then pcall(PD.Ensure, PD) end
    local catalog = GE.Catalog(PD and PD.data, KnownNames())
    local out = {}
    if #catalog == 0 then
        out[1] = L["No enchant is in the add-on's data yet. The Professions pack documents some; opening your Enchanting window adds the ones you know."]
        return out
    end
    local B = E.Branches
    local PM, RS = E.ProfMarket, E.RecipeSources
    local look = {
        skill = B and B.GetProfessionSkill and B:GetProfessionSkill("Enchanting") or nil,
        count = Count,
        name = function(id) return PD and PD:ItemName(id) or E:ItemName(id) end,
        cost = function(items)
            if not (PM and PM.CraftCost) then return nil end
            local ok, c = pcall(PM.CraftCost, PM, items)
            return ok and c and PM.Money(c) or nil
        end,
        source = function(spell)
            if not (RS and RS.Sources and PD) then return nil end
            local ok, list = pcall(RS.Sources, PD.data, spell, nil, Faction())
            return ok and type(list) == "table" and list[1] and RS.Text(list[1]) or nil
        end,
    }
    out[#out + 1] = L["Enchants the add-on's data documents for what you wear. The effect is the recipe's name; the game's tooltip has the numbers."]
    local any = false
    for _, slot in ipairs(GE.SLOT_ORDER) do
        local link = GetInventoryItemLink and P(GetInventoryItemLink("player", slot)) or nil
        local name = SlotName(slot)
        if link and (not want or want == name:lower()) then
            local list = GE.ForSlot(catalog, slot, EquipLocOf(link))
            if #list > 0 then
                any = true
                local has = GE.Enchanted(link)
                local state = has == true and L["enchanted"] or has == false and L["no enchant"] or L["can't tell"]
                out[#out + 1] = E.CharacterHub.Head(("%s: %s (%s)"):format(name, link, state))
                for i, c in ipairs(list) do
                    if i > GE.SHOW then out[#out + 1] = "    " .. (L["... and %d more."]):format(#list - GE.SHOW); break end
                    for _, l in ipairs(GE.EnchantLines(c, look)) do out[#out + 1] = l end
                end
            end
        end
    end
    if not any then out[#out + 1] = L["None of the enchants in the data fits what you wear now."] end
    return out
end
