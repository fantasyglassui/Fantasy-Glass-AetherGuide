-- AetherGuide/DungeonGear.lua
-- (roadmap, 4.0)
--   * Leveling gear by dungeon: which dungeons near your level drop the most
--     upgrades for you, and the best of them. Items are scored by the gear
--     advisor (your class's stat weights, or your endgame planner role)
--     against what you're wearing.
--       /ag dungeongear            for your level
--       /ag dungeongear 40         for another level
--   * Loot wishlist: the dungeon drops worth having for you. Marked in item
--     tooltips and under the walkthrough's step, called out when one drops
--     (in a loot window or a roll), and taken off when you loot it.
--       /ag wishlist               the list, by dungeon
--       /ag wishlist auto          fill it with the best upgrade per slot from
--                                  the dungeons at your level
--       /ag wishlist add <item>    add a drop (shift-click the item, or its ID)
--       /ag wishlist remove <item> | clear
--       /ag wishlist journal       equipment you want and equipment you got
--                                  (GearJournal.lua, 7.0)
-- Drops and item records come from the Dungeons and classes pack.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = Engine.DungeonData
if not DD then return end

local DG = {}
Engine.DungeonGear = DG

DG.AHEAD = 3     -- levels ahead an item may need
DG.SHOWN = 5     -- dungeons listed
DG.ITEMS = 3     -- items listed per dungeon

Engine:RegisterSetting({
    key = "lootWishlist", section = "gear", default = true,
    label = "Loot wishlist",
    tooltip = "Mark drops on your loot wishlist in item tooltips and under dungeon walkthroughs, and say when one drops (/ag wishlist).",
})

local CLASS_BITS = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128,
                     WARLOCK = 256, DRUID = 1024 }
DG.CLASS_BITS = CLASS_BITS

local function band(a, b)
    if bit and bit.band then return bit.band(a, b) end
    local r, p = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + p end
        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
    end
    return r
end

-- Could this class wear the item at all (from the pack's record)? Pure.
function DG.ClassMayUse(rec, classFile)
    if type(rec) ~= "table" or (rec[3] or 0) <= 0 then return false end
    if (rec[4] ~= 2 and rec[4] ~= 4) or (rec[1] or 0) < 2 then return false end
    local mask = rec[6] or -1
    if mask == -1 or not classFile or not CLASS_BITS[classFile] then return true end
    return band(mask, CLASS_BITS[classFile]) ~= 0
end

-- Does a dungeon's level range suit this level? Pure.
function DG.Suits(guide, level)
    if type(guide) ~= "table" then return false end
    local lo, hi = tonumber(guide.minLevel) or 1, tonumber(guide.maxLevel) or 60
    return lo <= level + DG.AHEAD and hi >= level
end

local function RoleOverride()
    local eg = Engine.Endgame and Engine.Endgame.Role and Engine.Endgame:Role()
    if eg and eg ~= "class" then return eg end
end

-- Candidate items: { [iid] = { { id, npc } } } for dungeons that suit the level.
function DG:Candidates(level, classFile)
    local x = DD:Extras()
    local guides = DD:Walkthroughs()
    local out = {}
    for iid, rows in pairs(x and x.loot or {}) do
        if DG.Suits(guides[iid], level) then
            local list = {}
            for _, row in ipairs(rows) do
                for _, id in ipairs(row.items or {}) do
                    local rec = x.items and x.items[id]
                    if DG.ClassMayUse(rec, classFile) and (rec[2] or 0) <= level + DG.AHEAD then
                        list[#list + 1] = { id, row.npc or 0 }
                    end
                end
            end
            if #list > 0 then out[iid] = list end
        end
    end
    return out
end

-- Best upgrade per slot from a candidate list, with compare(id) -> result of
-- Gear:Compare or nil. Returns { { id, npc, gain, slot, wearable } }, best first,
-- and the summed gain. Pure given compare.
function DG.BestPerSlot(list, compare)
    local bySlot = {}
    for _, c in ipairs(list) do
        local r = compare(c[1])
        if r and r.slot then
            local cur = bySlot[r.slot]
            if not cur or r.gain > cur.gain then
                bySlot[r.slot] = { id = c[1], npc = c[2], gain = r.gain, slot = r.slot, wearable = r.wearable, reqLevel = r.reqLevel }
            end
        end
    end
    local out, total = {}, 0
    for _, v in pairs(bySlot) do out[#out + 1] = v; total = total + v.gain end
    table.sort(out, function(a, b) return a.gain > b.gain end)
    return out, total
end

local function Compare(id)
    if not Engine.Gear then return nil end
    return Engine.Gear:Compare(DD.Link(id), RoleOverride())
end

-- Dungeons ranked by the upgrades they hold: { { iid, total, best = {...} } }.
function DG:Rank(level, compare)
    local ranked = {}
    for iid, list in pairs(self:Candidates(level, DD.PlayerClass())) do
        local best, total = DG.BestPerSlot(list, compare or Compare)
        if #best > 0 then ranked[#ranked + 1] = { iid = iid, total = total, best = best } end
    end
    table.sort(ranked, function(a, b) return a.total > b.total end)
    return ranked
end

local function AllIds(cands)
    local ids = {}
    for _, list in pairs(cands) do for _, c in ipairs(list) do ids[#ids + 1] = c[1] end end
    return ids
end

local function Pct(g) return math.floor((g or 0) * 100 + 0.5) end

function DG:ShowGear(level)
    if not DD:Need() then return end
    local cands = self:Candidates(level, DD.PlayerClass())
    if not next(cands) then return DD.Say((L["no dungeon drops near level %d for you in the pack's data."]):format(level)) end
    DD.WithItems(AllIds(cands), function()
        local ranked = DG:Rank(level)
        if #ranked == 0 then return DD.Say((L["no upgrades for you in the dungeons near level %d."]):format(level)) end
        DD.Say((L["dungeons with the best upgrades for you near level %d:"]):format(level))
        for i = 1, math.min(DG.SHOWN, #ranked) do
            local r = ranked[i]
            AetherGuide.Out(("  %d. %s: %s"):format(i, DD:DungeonName(r.iid), (L["%d upgrades"]):format(#r.best)))
            for j = 1, math.min(DG.ITEMS, #r.best) do
                local b = r.best[j]
                local when = (not b.wearable and b.reqLevel) and (" " .. (L["(from level %d)"]):format(b.reqLevel)) or ""
                AetherGuide.Out(("     %s +%d%% (%s)%s"):format(DD.Link(b.id), Pct(b.gain), DD:BossName(r.iid, b.npc), when))
            end
        end
    end)
end

Engine:RegisterSlash("dungeongear", function(rest)
    local lvl = tonumber((rest or ""):match("(%d+)")) or DD.Level()
    DG:ShowGear(math.max(1, math.min(60, lvl)))
end, L["which dungeons drop your best upgrades (/ag dungeongear [level])"])

---------------------------------------------------------------------------
-- Wishlist
---------------------------------------------------------------------------
local function Wishes() return DD.CharStore("lootWishlist") end
DG.Wishes = Wishes

function DG:Add(id, auto)
    local src = DD:Sources(id)[1]
    Wishes()[id] = { iid = src and src[1], npc = src and src[2], auto = auto or nil, at = time and time() or 0 }
end

function DG:Remove(id) Wishes()[id] = nil end

function DG:IsWished(id) return Wishes()[id] ~= nil end

-- Replace the automatic picks with the best upgrade per slot from the
-- dungeons at your level. Returns how many were added.
function DG:Auto(level, compare)
    local w = Wishes()
    for id, e in pairs(w) do if e.auto then w[id] = nil end end
    local bySlot = {}
    for _, r in ipairs(self:Rank(level, compare)) do
        for _, b in ipairs(r.best) do
            local cur = bySlot[b.slot]
            if not cur or b.gain > cur.gain then bySlot[b.slot] = { id = b.id, gain = b.gain, iid = r.iid, npc = b.npc } end
        end
    end
    local n = 0
    for _, b in pairs(bySlot) do
        if not w[b.id] then
            w[b.id] = { iid = b.iid, npc = b.npc, auto = true, at = time and time() or 0 }
            n = n + 1
        end
    end
    return n
end

-- Wishlist items that drop in this dungeon: { { id, npc } }, in the
-- walkthrough's boss order (trash last). Each item once per boss.
function DG:InDungeon(iid)
    iid = tonumber(iid)
    local out = {}
    if not iid then return out end
    local order = {}
    local g = DD:Walkthroughs()[iid]
    for i, b in ipairs(g and g.bosses or {}) do if tonumber(b.npcId) then order[tonumber(b.npcId)] = i end end
    for id in pairs(Wishes()) do
        for _, src in ipairs(DD:Sources(id)) do
            if src[1] == iid then out[#out + 1] = { id = id, npc = src[2] } end
        end
    end
    table.sort(out, function(a, b)
        local oa, ob = order[a.npc] or (a.npc == 0 and 1000 or 999), order[b.npc] or (b.npc == 0 and 1000 or 999)
        if oa ~= ob then return oa < ob end
        if a.npc ~= b.npc then return a.npc < b.npc end
        return a.id < b.id
    end)
    return out
end

-- Wishlist items one boss drops: { itemId, ... }.
function DG:ForBoss(iid, npc)
    local out = {}
    for _, id in ipairs(DD:BossItems(iid, npc)) do
        if Wishes()[id] then out[#out + 1] = id end
    end
    table.sort(out)
    return out
end

-- Wishlist items grouped by boss for a walkthrough: { { index, boss, items } },
-- roster order, only bosses with something you want. Pure on the data.
function DG:ByBoss(guide)
    local out = {}
    local iid = guide and tonumber(guide.instanceId)
    for i, b in ipairs(iid and guide.bosses or {}) do
        local items = self:ForBoss(iid, b.npcId)
        if #items > 0 then out[#out + 1] = { index = i, boss = b, items = items } end
    end
    return out
end

-- A wish saved before its source was known gets one when the data has it.
function DG:Resolve()
    for id, e in pairs(Wishes()) do
        if type(e) == "table" and not e.iid then
            local src = DD:Sources(id)[1]
            if src then e.iid, e.npc = src[1], src[2] end
        end
    end
end

local function ItemId(text)
    if type(text) ~= "string" then return nil end
    return tonumber(text:match("item:(%d+)")) or tonumber(text:match("^%s*(%d+)%s*$"))
end
DG.ItemId = ItemId

function DG:List()
    self:Resolve()
    local w = Wishes()
    if not next(w) then
        return DD.Say(L["your loot wishlist is empty. /ag wishlist auto fills it with upgrades from the dungeons at your level."])
    end
    local groups, order = {}, {}
    for id, e in pairs(w) do
        local key = e.iid or 0
        if not groups[key] then groups[key] = {}; order[#order + 1] = key end
        table.insert(groups[key], { id = id, npc = e.npc })
    end
    table.sort(order)
    DD.Say(L["your loot wishlist:"])
    for _, key in ipairs(order) do
        AetherGuide.Out("  " .. (key ~= 0 and DD:DungeonName(key) or L["Other"]))
        for _, it in ipairs(groups[key]) do
            AetherGuide.Out(("     %s (%s)"):format(DD.Link(it.id), key ~= 0 and DD:BossName(key, it.npc) or "?"))
        end
    end
end

-- This dungeon's wishlist drops, boss by boss (bosses already down marked).
function DG:ShowHere(want)
    local g = (want and want ~= "" and DD:GuideFor(want)) or DD:Current()
    if not g then return DD.Say(L["which dungeon? Type /ag wishlist here <dungeon name>."]) end
    local groups = self:ByBoss(g)
    local trash = {}
    for _, it in ipairs(self:InDungeon(tonumber(g.instanceId))) do if it.npc == 0 then trash[#trash + 1] = it.id end end
    if #groups == 0 and #trash == 0 then
        return DD.Say((L["nothing on your wishlist drops in %s."]):format(g.dungeon or g.title))
    end
    DD.Say((L["your wishlist in %s, boss by boss:"]):format(g.dungeon or g.title))
    local WT = Engine.Walkthrough
    for _, grp in ipairs(groups) do
        local links = {}
        for _, id in ipairs(grp.items) do links[#links + 1] = DD.Link(id) end
        local down = WT and WT:IsKilled(g, grp.index) and (" " .. L["(down)"]) or ""
        AetherGuide.Out(("  %d. %s%s: %s"):format(grp.index, grp.boss.name or "?", down, table.concat(links, " ")))
    end
    if #trash > 0 then
        local links = {}
        for _, id in ipairs(trash) do links[#links + 1] = DD.Link(id) end
        AetherGuide.Out("  " .. L["trash"] .. ": " .. table.concat(links, " "))
    end
end

Engine:RegisterSlash("wishlist", function(rest)
    rest = rest or ""
    local cmd, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    if cmd == "auto" then
        if not DD:Need() then return end
        local level = DD.Level()
        DD.WithItems(AllIds(DG:Candidates(level, DD.PlayerClass())), function()
            local n = DG:Auto(level)
            DD.Say((L["added %d upgrades to your loot wishlist."]):format(n))
            DG:List()
        end)
    elseif cmd == "add" then
        local id = ItemId(arg)
        if not id then return DD.Say(L["which item? Shift-click it or give its ID: /ag wishlist add <item>."]) end
        DD:Extras(true)
        DG:Add(id)
        DD.Say((L["%s is on your loot wishlist."]):format(DD.Link(id)))
    elseif cmd == "remove" then
        local id = ItemId(arg)
        if id then DG:Remove(id); DD.Say((L["%s is off your loot wishlist."]):format(DD.Link(id))) end
    elseif cmd == "here" then
        DD:Extras(true)
        DG:ShowHere(arg)
    elseif cmd == "plan" and Engine.DungeonIntel then
        Engine.DungeonIntel:ShowLootPlan()
    elseif cmd == "journal" and Engine.GearJournal then
        Engine.GearJournal:Slash(arg)
    elseif cmd == "clear" then
        if AetherGuideCharDB then AetherGuideCharDB.lootWishlist = {} end
        DD.Say(L["loot wishlist cleared."])
    else
        DD:Extras(true)
        DG:List()
    end
end, L["your loot wishlist (/ag wishlist auto || here [dungeon] || plan || add <item> || remove <item> || journal || clear)"])

-- Under a walkthrough's step: what the boss of this step (or the next boss
-- still up) drops from your wishlist, else the wishlist drops in this dungeon.
function DG:NoteLine(step, guide)
    if type(guide) ~= "table" or guide.kind ~= "walkthrough" or not guide.instanceId then return nil end
    if Engine:GetSetting("lootWishlist") == false then return nil end
    local iid = tonumber(guide.instanceId)
    local WT = Engine.Walkthrough
    local idx = type(step) == "table" and tonumber(step.bossIndex)
    if idx and WT and WT:IsKilled(guide, idx) then idx = nil end
    local boss = idx and guide.bosses and guide.bosses[idx]
    if boss then
        local items = self:ForBoss(iid, boss.npcId)
        if #items > 0 then
            local names = {}
            for i = 1, math.min(3, #items) do names[i] = Engine:ItemName(items[i]) end
            local more = #items > 3 and (L[" (+%d more)"]):format(#items - 3) or ""
            return AetherGuide:ThemeText((L["|cffffd966Wishlist from %s:|r "]):format(boss.name or "?")) .. table.concat(names, ", ") .. more
        end
    end
    local here = self:InDungeon(iid)
    -- Leave out what bosses already down this run drop.
    local downNpc = {}
    for i, b in ipairs(guide.bosses or {}) do
        if WT and WT:IsKilled(guide, i) and tonumber(b.npcId) then downNpc[tonumber(b.npcId)] = true end
    end
    local left = {}
    for _, it in ipairs(here) do if not downNpc[it.npc] then left[#left + 1] = it end end
    if #left == 0 then return nil end
    local parts = {}
    for i = 1, math.min(3, #left) do
        parts[i] = ("%s (%s)"):format(Engine:ItemName(left[i].id), DD:BossName(iid, left[i].npc))
    end
    local more = #left > 3 and (L[" (+%d more)"]):format(#left - 3) or ""
    return AetherGuide:ThemeText(L["|cffffd966Wishlist here:|r "]) .. table.concat(parts, ", ") .. more
end

Engine:RegisterNoteLine("dungeonWishlist", function(step, guide) return DG:NoteLine(step, guide) end, 14)

-- Tooltip line.
function DG:TooltipLine(link)
    if Engine:GetSetting("lootWishlist") == false then return nil end
    local id = ItemId(link)
    local e = id and Wishes()[id]
    if not e then return nil end
    if e.iid then return (L["AetherGuide: on your wishlist (%s)"]):format(DD:SourceText({ e.iid, e.npc })) end
    return L["AetherGuide: on your wishlist"]
end

local function AddLine(tooltip)
    if not tooltip or not tooltip.GetItem then return end
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    local _, link = tooltip:GetItem()
    local text = link and DG:TooltipLine(Engine.Plain(link))
    if text then
        tooltip:AddLine(text, 1, 0.82, 0.3)
        if tooltip.Show then tooltip:Show() end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, Engine:Guard("wishlist tooltip", AddLine))
elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", Engine:Guard("wishlist tooltip", AddLine))
    if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetItem", Engine:Guard("wishlist tooltip", AddLine)) end
end

-- Drops: call out wishlist items in a loot window or a roll, and take them
-- off the list once looted.
local told = {}
function DG:Seen(link)
    local id = ItemId(link)
    if not id or not Wishes()[id] or told[id] then return false end
    told[id] = true
    DD.Say((L["%s from your wishlist dropped!"]):format(link))
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
    return true
end

function DG:Looted(link)
    local id = ItemId(link)
    if not id or not Wishes()[id] then return false end
    Wishes()[id] = nil
    told[id] = nil
    if Engine.RunHistory and Engine.RunHistory.NoteWish then Engine.RunHistory:NoteWish(link) end
    DD.Say((L["got %s: it's off your wishlist."]):format(link))
    return true
end

local events = AetherGuide:EventFrame("DungeonGear")
for _, e in ipairs({ "LOOT_OPENED", "START_LOOT_ROLL", "CHAT_MSG_LOOT", "LOOT_CLOSED" }) do AetherGuide.SafeRegister(events, e) end
events:SetScript("OnEvent", Engine:Guard("wishlist", function(_, event, a)
    if Engine:GetSetting("lootWishlist") == false then return end
    if event == "LOOT_OPENED" then
        if not (GetNumLootItems and GetLootSlotLink) then return end
        for slot = 1, (Engine.Plain(GetNumLootItems()) or 0) do
            local link = Engine.Plain(GetLootSlotLink(slot))
            if type(link) == "string" then DG:Seen(link) end
        end
    elseif event == "LOOT_CLOSED" then
        told = {}
    elseif event == "START_LOOT_ROLL" then
        local link = GetLootRollItemLink and Engine.Plain(GetLootRollItemLink(a))
        if type(link) == "string" then DG:Seen(link) end
    elseif event == "CHAT_MSG_LOOT" then
        local msg = Engine.Plain(a)
        if type(msg) ~= "string" or not (Engine.Session and Engine.Session.ParseLoot) then return end
        local link = Engine.Session.ParseLoot(msg, LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE)
        if link then DG:Looted(link) end
    end
end))
