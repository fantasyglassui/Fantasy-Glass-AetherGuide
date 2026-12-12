-- AetherGuide/Consumables.lua
-- Consumables planner (4.5, Endgame pack). For each raid the pack lists what
-- to bring (Engine:PackData("consumables")[raid guide id] = { raid, items =
-- { { id, n, roles, why, src } } }): the counts are the pack's suggestion for
-- one raid night, the sources come from the data. This shows the ones for
-- your role with how many you carry, what's missing, where each comes from
-- and, for crafted things whose materials the game has shown any of your
-- characters (a profession window), the materials for the missing ones.
--   /ag consumables              the raid you're in or on, else a list of raids
--   /ag consumables <raid>       e.g. /ag consumables molten
-- Your role: /ag endgame role; with none set, your class's roles count.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local CP = {}
Engine.Consumables = CP

-- Roles each class can play, when no endgame role is set.
CP.CLASS_ROLES = {
    WARRIOR = { tank = true, melee = true }, ROGUE = { melee = true }, HUNTER = { melee = true },
    MAGE = { caster = true }, WARLOCK = { caster = true }, PRIEST = { healer = true, caster = true },
    PALADIN = { healer = true, tank = true, melee = true }, SHAMAN = { healer = true, melee = true, caster = true },
    DRUID = { healer = true, tank = true, melee = true, caster = true },
}

local function Plain(v) return Engine.Plain(v) end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- Is a row for one of these roles ({ [role] = true })? A row with no roles is for everyone.
function CP.ForRoles(row, roles)
    if type(row.roles) ~= "table" or #row.roles == 0 then return true end
    for _, r in ipairs(row.roles) do if roles[r] then return true end end
    return false
end

-- { { row, have, missing } } and the materials for what's missing: { [itemId] = count }.
-- have(id) -> count or nil; reagents(id) -> { { id, count } } or nil (per craft).
function CP.Plan(rows, roles, have, reagents)
    local out, mats = {}, {}
    for _, row in ipairs(rows or {}) do
        if CP.ForRoles(row, roles) then
            local h = have(row.id)
            local missing = h and math.max(0, (row.n or 1) - h) or nil
            out[#out + 1] = { row = row, have = h, missing = missing }
            local r = missing and missing > 0 and reagents(row.id)
            if r then
                for _, m in ipairs(r) do mats[m.id] = (mats[m.id] or 0) + m.count * missing end
            end
        end
    end
    return out, mats
end

-- The raid key matching some words ("molten"), from the pack's table. Pure.
function CP.Find(data, words)
    words = (words or ""):lower()
    if words == "" then return nil end
    local keys = {}
    for k in pairs(data) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local name = tostring(data[k].raid or k):lower()
        if name:find(words, 1, true) or k:find(words, 1, true) then return k end
    end
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
function CP:Roles()
    local G = Engine.Endgame
    local role = G and G.Role and G:Role()
    if role and role ~= "class" then return { [role] = true } end
    local class = UnitClass and Plain(select(2, UnitClass("player")))
    return CP.CLASS_ROLES[class] or { tank = true, healer = true, melee = true, caster = true }
end

local function Have(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return nil end
    local ok, n = pcall(get, id, false)
    n = ok and Plain(n) or nil
    return type(n) == "number" and n or nil
end

local function Reagents(id)
    local PD = Engine.ProfData
    if not (PD and PD.Reagents) then return nil end
    local ok, r = pcall(PD.Reagents, PD, nil, id)
    return ok and r or nil
end

-- The raid you're in or following, as a key of the pack's table.
function CP:Current(data)
    local g = Engine.GetActiveGuide and Engine:GetActiveGuide()
    if g and data[g.id] then return g.id end
    local WT = Engine.Walkthrough
    if WT and WT.CurrentInstance then
        local inside, iid, mapId = WT:CurrentInstance()
        local found = inside and WT:FindFor(iid, mapId)
        if found and data[found.id] then return found.id end
    end
end

function CP:Items(key, data)
    local r = data[key]
    local name = function(id) return Engine:ItemName(id) end
    local plan, mats = CP.Plan(r.items, self:Roles(), Have, Reagents)
    local items = { { text = AetherGuide:ThemeText("|cffffd966") .. (L["%s: what to bring for your role (our suggestion for one raid night)"]):format(r.raid or key) .. "|r" } }
    for _, p in ipairs(plan) do
        local count = p.have and ("%d/%d"):format(p.have, p.row.n) or ("?/%d"):format(p.row.n)
        local line = ("  %s %s, %s"):format(count, name(p.row.id), p.row.why or "")
        items[#items + 1] = { text = (p.missing == 0 and "|cff66ff66" or "") .. line .. (p.missing == 0 and "|r" or ""),
            tooltip = (L["Where to get it: %s"]):format(p.row.src or "?") }
        if p.missing and p.missing > 0 then
            items[#items + 1] = { text = "      " .. (L["Where to get it: %s"]):format(p.row.src or "?") }
        end
    end
    local ids = {}
    for id in pairs(mats) do ids[#ids + 1] = id end
    table.sort(ids)
    if #ids > 0 then
        items[#items + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. L["Materials for the missing ones (as the game showed them):"] .. "|r" }
        for _, id in ipairs(ids) do
            local h = Have(id)
            items[#items + 1] = { text = ("  %s x%d%s"):format(name(id), mats[id], h and (" " .. (L["(you carry %d)"]):format(h)) or "") }
        end
    end
    return items
end

function CP:Show(words)
    if Engine.LoadEndgame then pcall(Engine.LoadEndgame, Engine) end
    local data = Engine:PackData("consumables")
    local key = CP.Find(data, words) or self:Current(data)
    local items
    if key then items = self:Items(key, data)
    else
        items = { { text = L["Pick a raid: /ag consumables <raid>, for example /ag consumables molten"] } }
        local keys = {}
        for k in pairs(data) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local k2 = k
            items[#items + 1] = { text = "  " .. tostring(data[k].raid or k), onClick = function() CP:Show(data[k2].raid or k2) end }
        end
        if #keys == 0 then items[#items + 1] = { text = L["No candidates: is the Endgame pack installed?"] } end
    end
    if Engine.Social and Engine.Social.ShowList then return Engine.Social:ShowList("Consumables", L["Raid consumables"], items) end
    for _, it in ipairs(items) do AetherGuide.Out(it.text) end
end

Engine:RegisterSlash("consumables", function(rest) CP:Show(rest) end,
    L["what to bring to a raid and where to get it (/ag consumables [raid])"])
