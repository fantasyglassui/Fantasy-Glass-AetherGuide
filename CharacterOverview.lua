-- AetherGuide/CharacterOverview.lua
-- 5.0 phase 10: class and gear. Talents, the talent order, training costs,
-- weapon skills, the quest reward planner, dungeon gear and the pre-raid plan
-- were already there; this adds:
--
--   * Character overview (#100): /ag me, one page: level and experience,
--     gear (item level and wear), talent points to spend, training due,
--     professions, the step you're on, and what to do next.
--   * Gear upgrades you can get (#96): /ag upgrades runs the reward planner,
--     the dungeon gear list and, at 60, the pre-raid plan in one go.
--   * Weapon skills (#99): /ag weaponmaster names the weapon masters of
--     your faction, nearest first, and which weapon skill is furthest
--     behind.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local CO = {}
E.CharacterOverview = CO

local function Level() return (UnitLevel and UnitLevel("player")) or 1 end

-- The lines of the overview, each from a part that's there; parts that
-- can't say anything are left out. Pure but for the game calls.
function CO:Lines()
    local out = {}
    local level = Level()
    local xp, xpMax = UnitXP and Plain(UnitXP("player")), UnitXPMax and Plain(UnitXPMax("player"))
    if level < 60 and xp and xpMax and xpMax > 0 then
        out[#out + 1] = (L["Level %d, %d%% of the way to %d."]):format(level, math.floor(xp * 100 / xpMax), level + 1)
    else
        out[#out + 1] = (L["Level %d."]):format(level)
    end
    local RR = E.RaidReady
    local avg = RR and RR.AverageItemLevel and RR:AverageItemLevel()
    local HS = E.HardcoreStyle
    local dur = HS and HS.Durability and HS.Durability()
    if avg or dur then
        local bits = {}
        if avg then bits[#bits + 1] = (L["item level %d"]):format(math.floor(avg + 0.5)) end
        if dur then bits[#bits + 1] = (L["%d%% durability"]):format(math.floor(dur * 100 + 0.5)) end
        out[#out + 1] = (L["Gear: %s."]):format(table.concat(bits, ", "))
    end
    local T = E.Talents
    local unspent = T and T.Unspent and T:Unspent() or 0
    if unspent > 0 then out[#out + 1] = (L["%d talent points to spend (/ag spec)."]):format(unspent) end
    local TC = E.TrainingCost
    local nextLevel, cost = nil, nil
    if TC and TC.Next then nextLevel, cost = TC:Next(level - 1) end
    if nextLevel and nextLevel <= level then
        out[#out + 1] = (L["New spells to train at your trainer (%s)."]):format(E.Economy and E.Economy.Money(cost) or tostring(cost))
    elseif nextLevel then
        out[#out + 1] = (L["Next training at level %d."]):format(nextLevel)
    end
    local B = E.Branches
    local profs = {}
    for _, p in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking",
        "Mining", "Skinning", "Tailoring", "Cooking", "First Aid", "Fishing" }) do
        local s = B and B.GetProfessionSkill and B:GetProfessionSkill(p)
        if s then profs[#profs + 1] = ("%s %d"):format(L[p] or p, s) end
    end
    if #profs > 0 then out[#out + 1] = (L["Professions: %s."]):format(table.concat(profs, ", ")) end
    local step, idx, g = nil, nil, nil
    if E.GetActiveStep then step, idx, g = E:GetActiveStep() end
    if g and idx then
        out[#out + 1] = (L["Guide: %s, step %d of %d."]):format(tostring(g.title or g.id), idx, #(g.steps or {}))
    else
        out[#out + 1] = L["No guide picked: /ag dashboard."]
    end
    out[#out + 1] = level >= 60 and L["Next: /ag at60."] or L["Next: the step above, or /ag now for the best thing to do here."]
    return out
end

E:RegisterSlash("me", function()
    local name = UnitName and Plain(UnitName("player")) or "?"
    E:Print((L["%s, in one page:"]):format(tostring(name)))
    for _, line in ipairs(CO:Lines()) do E:Print("  " .. line) end
end, L["your character on one page: level, gear, talents, training, professions, guide, what's next"])

E:RegisterSlash("upgrades", function()
    local EP = E.EndgamePlan
    local function Run(w, rest)
        if EP and EP.Run then return EP.Run(w, rest) end
        local c = E.slashCommands[w]
        if c then return pcall(c.fn, rest or "") end
    end
    E:Print(L["Gear you can get:"])
    E:Print(L["From quests on your route"]); Run("rewards", "")
    E:Print(L["From dungeons at your level"]); Run("dungeongear", "")
    if Level() >= 58 then E:Print(L["Before raids"]); Run("preraid", "") end
end, L["gear upgrades you can get: quest rewards, dungeons and, near 60, pre-raid"])

---------------------------------------------------------------------------
-- Weapon masters (99)
---------------------------------------------------------------------------

-- Every weapon master of your side: { { name, map, x, y } }. data: the
-- reference services table ([map] = { records }).
function CO.WeaponMasters(data, side)
    local out = {}
    for map, list in pairs(data or {}) do
        for _, s in ipairs(list) do
            if s[3] == "trainer" and tostring(s[7] or ""):find("Weapon Master", 1, true)
                and (s[4] == "" or s[4] == "Both" or s[4] == side) then
                out[#out + 1] = { name = s[2], map = map, x = s[5], y = s[6] }
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

E:RegisterSlash("weaponmaster", function()
    local R = E.ReferenceWorld
    local data = R and R.Data and R:Data("services")
    local side = UnitFactionGroup and UnitFactionGroup("player")
    local list = CO.WeaponMasters(data, side)
    local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    table.sort(list, function(a, b) if (a.map == here) ~= (b.map == here) then return a.map == here end return a.name < b.name end)
    if #list == 0 then E:Print(L["No weapon master known for your side."]); return end
    for i = 1, math.min(4, #list) do
        local w = list[i]
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(w.map)
        E:Print(("  %s, %s %.0f, %.0f"):format(w.name, info and info.name or ("#" .. w.map), w.x, w.y))
    end
    local W = E.WeaponSkills
    local skills = W and W.Skills and W:Skills() or {}
    if skills[1] then
        local s = skills[1]
        E:Print((L["Furthest behind: %s, %d of %d. Raise it on monsters at your level."]):format(tostring(s.name), s.rank or 0, s.max or 0))
    end
end, L["the weapon masters for your side, and your weapon skill furthest behind"])
