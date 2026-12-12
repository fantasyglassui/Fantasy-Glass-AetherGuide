-- AetherGuide/DungeonSets.lua
-- (roadmap, 4.0) Dungeon set collector: your class's dungeon set, which
-- pieces you have (bags, bank or worn), where the others drop, and the order
-- to farm them in: the dungeon with the most missing pieces first, then the
-- next, until every piece has a dungeon.
--   /ag dungeonset            your class
--   /ag dungeonset mage       another class
-- Where pieces drop comes from the Dungeons and classes pack.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = Engine.DungeonData
if not DD then return end

local DS = {}
Engine.DungeonSets = DS

local function Owned(id)
    if IsEquippedItem and IsEquippedItem(id) then return true end
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return false end
    local ok, n = pcall(get, id, true)
    return ok and type(n) == "number" and n > 0
end
DS.Owned = Owned

-- Farm order for the missing pieces. owned(id) -> bool. Greedy: the dungeon
-- holding the most still-unplaced pieces goes next. Returns
-- { { iid = n, pieces = { { id, npc } } } } and the pieces with no dungeon. Pure.
function DS.FarmOrder(set, owned)
    local left, noSource = {}, {}
    for _, p in ipairs(set and set.items or {}) do
        if not owned(p.id) then
            if p.sources and #p.sources > 0 then left[p.id] = p else noSource[#noSource + 1] = p.id end
        end
    end
    local order = {}
    while next(left) do
        local count = {}
        for _, p in pairs(left) do
            local seen = {}
            for _, s in ipairs(p.sources) do
                if not seen[s[1]] then seen[s[1]] = true; count[s[1]] = (count[s[1]] or 0) + 1 end
            end
        end
        local best, n = nil, 0
        for iid, c in pairs(count) do
            if c > n or (c == n and iid < best) then best, n = iid, c end
        end
        local stop = { iid = best, pieces = {} }
        local ids = {}
        for id in pairs(left) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local p, npc = left[id], nil
            for _, s in ipairs(p.sources) do
                if s[1] == best and (npc == nil or (npc == 0 and s[2] ~= 0)) then npc = s[2] end
            end
            if npc then
                table.insert(stop.pieces, { id = id, npc = npc })
                left[id] = nil
            end
        end
        -- Boss drops first, trash last.
        table.sort(stop.pieces, function(a, b) return (a.npc ~= 0 and 0 or 1) < (b.npc ~= 0 and 0 or 1) end)
        order[#order + 1] = stop
    end
    return order, noSource
end

local NAMES = { warrior = "WARRIOR", paladin = "PALADIN", hunter = "HUNTER", rogue = "ROGUE", priest = "PRIEST",
                shaman = "SHAMAN", mage = "MAGE", warlock = "WARLOCK", druid = "DRUID" }

function DS:Show(classFile)
    local x = DD:Need()
    if not x then return end
    local set = x.sets and x.sets[classFile]
    if not set then return DD.Say(L["no dungeon set for that class in the pack's data."]) end
    local ids = {}
    for _, p in ipairs(set.items) do ids[#ids + 1] = p.id end
    DD.WithItems(ids, function()
        local have = 0
        for _, p in ipairs(set.items) do if Owned(p.id) then have = have + 1 end end
        DD.Say((L["%s: %d of %d pieces."]):format(set.name, have, #set.items))
        if have == #set.items then return DD.Say(L["you have the whole set."]) end
        local order, none = DS.FarmOrder(set, Owned)
        AetherGuide.Out("  " .. L["Farm in this order:"])
        for i, stop in ipairs(order) do
            local parts = {}
            for _, pc in ipairs(stop.pieces) do
                parts[#parts + 1] = ("%s (%s)"):format(DD.Link(pc.id), DD:BossName(stop.iid, pc.npc))
            end
            AetherGuide.Out(("  %d. %s: %s"):format(i, DD:DungeonName(stop.iid), table.concat(parts, ", ")))
        end
        for _, id in ipairs(none) do
            AetherGuide.Out("  " .. (L["%s: not a dungeon drop in our data."]):format(DD.Link(id)))
        end
    end)
end

Engine:RegisterSlash("dungeonset", function(rest)
    local want = (rest or ""):lower():gsub("%s+", "")
    local cls = NAMES[want] or DD.PlayerClass()
    if want ~= "" and not NAMES[want] then return DD.Say(L["which class? For example: /ag dungeonset mage."]) end
    DS:Show(cls)
end, L["your class's dungeon set: pieces you have and where to farm the rest"])
