-- A fake mage for the talent tests: the game's talent API over two trees,
-- and a class guide carrying two builds in the pack format
-- (picks are "<Tree>: <Talent>", one per point, 51 per build).
local T = {}

T.tabs = {
    { name = "Frost", talents = {
        { name = "Frost Warding", tier = 1, column = 1, maxRank = 2 },
        { name = "Improved Frostbolt", tier = 1, column = 2, maxRank = 5 },
        { name = "Elemental Precision", tier = 1, column = 3, maxRank = 3 },
        { name = "Ice Shards", tier = 2, column = 1, maxRank = 5 },
        { name = "Frostbite", tier = 2, column = 2, maxRank = 3 },
        { name = "Improved Frost Nova", tier = 2, column = 3, maxRank = 2 },
        { name = "Permafrost", tier = 2, column = 4, maxRank = 3 },
        { name = "Piercing Ice", tier = 3, column = 1, maxRank = 3 },
        { name = "Cold Snap", tier = 3, column = 2, maxRank = 1 },
        { name = "Improved Blizzard", tier = 3, column = 4, maxRank = 3 },
        { name = "Arctic Reach", tier = 4, column = 1, maxRank = 2 },
        { name = "Frost Channeling", tier = 4, column = 2, maxRank = 3 },
        { name = "Shatter", tier = 4, column = 3, maxRank = 5 },
        { name = "Ice Block", tier = 5, column = 2, maxRank = 1 },
        { name = "Improved Cone of Cold", tier = 5, column = 3, maxRank = 3 },
        { name = "Winter's Chill", tier = 6, column = 3, maxRank = 5 },
        { name = "Ice Barrier", tier = 7, column = 2, maxRank = 1 },
    } },
    { name = "Fire", talents = {
        { name = "Improved Fireball", tier = 1, column = 2, maxRank = 5 },
        { name = "Impact", tier = 1, column = 3, maxRank = 5 },
        { name = "Ignite", tier = 2, column = 1, maxRank = 5 },
        { name = "Flame Throwing", tier = 2, column = 2, maxRank = 2 },
        { name = "Improved Fire Blast", tier = 2, column = 3, maxRank = 3 },
        { name = "Incinerate", tier = 3, column = 1, maxRank = 2 },
        { name = "Improved Flamestrike", tier = 3, column = 2, maxRank = 3 },
        { name = "Pyroblast", tier = 3, column = 3, maxRank = 1 },
        { name = "Burning Soul", tier = 3, column = 4, maxRank = 2 },
        { name = "Improved Scorch", tier = 4, column = 1, maxRank = 3 },
        { name = "Improved Fire Ward", tier = 4, column = 2, maxRank = 2 },
        { name = "Master of Elements", tier = 4, column = 4, maxRank = 3 },
        { name = "Critical Mass", tier = 5, column = 2, maxRank = 3 },
        { name = "Blast Wave", tier = 5, column = 3, maxRank = 1 },
        { name = "Fire Power", tier = 6, column = 3, maxRank = 5 },
        { name = "Combustion", tier = 7, column = 2, maxRank = 1 },
    } },
    { name = "Arcane", talents = {
        { name = "Arcane Subtlety", tier = 1, column = 1, maxRank = 2 },
        { name = "Arcane Focus", tier = 1, column = 2, maxRank = 5 },
    } },
}

-- Current ranks by "<Tree>: <Talent>".
T.ranks = {}
function T.reset() for k in pairs(T.ranks) do T.ranks[k] = nil end end

function T.installClient(idFirst)
    function GetNumTalentTabs() return #T.tabs end
    function GetTalentTabInfo(tab)
        local t = T.tabs[tab]
        if not t then return nil end
        local spent = 0
        for _, x in ipairs(t.talents) do spent = spent + (T.ranks[t.name .. ": " .. x.name] or 0) end
        if idFirst then return 100 + tab, t.name, "", "icon", spent end
        return t.name, "icon", spent, t.name .. "File"
    end
    function GetNumTalents(tab) return T.tabs[tab] and #T.tabs[tab].talents or 0 end
    function GetTalentInfo(tab, i)
        local t = T.tabs[tab]
        local x = t and t.talents[i]
        if not x then return nil end
        return x.name, "icon", x.tier, x.column, T.ranks[t.name .. ": " .. x.name] or 0, x.maxRank, false, true
    end
end

local function rep(out, key, n) for _ = 1, n do out[#out + 1] = key end end

function T.frostPicks()
    local p = {}
    for _, v in ipairs({
        { "Improved Frostbolt", 5 }, { "Elemental Precision", 3 }, { "Ice Shards", 5 }, { "Piercing Ice", 3 },
        { "Cold Snap", 1 }, { "Permafrost", 2 }, { "Shatter", 5 }, { "Ice Block", 1 }, { "Improved Cone of Cold", 3 },
        { "Frostbite", 3 }, { "Frost Channeling", 3 }, { "Arctic Reach", 2 }, { "Improved Frost Nova", 2 },
        { "Frost Warding", 2 }, { "Improved Blizzard", 3 }, { "Permafrost", 1 }, { "Winter's Chill", 5 }, { "Ice Barrier", 1 },
    }) do rep(p, "Frost: " .. v[1], v[2]) end
    rep(p, "Arcane: Arcane Subtlety", 1)
    return p
end

function T.firePicks()
    local p = {}
    rep(p, "Fire: Improved Fireball", 5)
    rep(p, "Fire: Gone", 1) -- not in this game
    for _, v in ipairs({
        { "Ignite", 5 }, { "Impact", 5 }, { "Flame Throwing", 2 }, { "Improved Fire Blast", 3 }, { "Incinerate", 2 },
        { "Improved Flamestrike", 3 }, { "Pyroblast", 1 }, { "Burning Soul", 2 }, { "Improved Scorch", 3 },
        { "Improved Fire Ward", 2 }, { "Master of Elements", 3 }, { "Critical Mass", 3 }, { "Blast Wave", 1 },
        { "Fire Power", 5 }, { "Combustion", 1 },
    }) do rep(p, "Fire: " .. v[1], v[2]) end
    rep(p, "Arcane: Arcane Subtlety", 2)
    rep(p, "Arcane: Arcane Focus", 2)
    return p
end

function T.classGuide(id, faction)
    return {
        id = id or "pack_dc_class_mage_alliance", title = "Mage: talents and class quests", category = "Class guides",
        kind = "class", class = "MAGE", faction = faction or "Alliance", pack = "dungeons_classes",
        talentBuilds = {
            { id = "frost", name = "Frost", default = true, picks = T.frostPicks() },
            { id = "fire", name = "Fire", default = false, picks = T.firePicks() },
        },
        steps = { { action = "CHECKLIST", zoneMapId = 1429, x = 50, y = 50, optional = true,
            note = "Pick your spec on your talent window (N) or with /ag spec. The next talent to take is marked there." } },
    }
end

return T
