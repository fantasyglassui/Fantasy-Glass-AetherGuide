-- AetherGuide/PreRaid.lua
-- Pre-raid gear planner (4.5, Endgame pack). The pack lists candidate items
-- (Engine:PackData("preraid"): [itemId] = { e = effort, src, side, rep =
-- { factionId, standing } }): rare and epic quest rewards, 5- and 10-player
-- dungeon drops and reputation rewards. Crafted items, raid drops and world
-- drops aren't in it.
-- Ranking method, said in the window too: for your class and the role you set
-- with /ag endgame role (your spec), each item you can use is scored from the
-- stats the game reports for it, times that role's stat weights (or your
-- class's weights with no role set). The best scores per slot are listed,
-- then the top pick of each slot in order of effort: quests, dungeons, Upper
-- Blackrock Spire, then reputation. It is a ranking by those weights, not a
-- verdict: items with special effects score only their plain stats.
--   /ag preraid                 your role
--   /ag preraid tank|healer|melee|caster
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local PR = {}
Engine.PreRaid = PR

PR.PER_SLOT = 3
PR.EFFORT = { "quest", "dungeon", "10-player dungeon", "reputation" }
PR.ROLES = { tank = true, healer = true, melee = true, caster = true }

-- Slot groups by the game's equip location.
local SLOT_OF = {
    INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder", INVTYPE_CLOAK = "Back",
    INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest", INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands",
    INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger",
    INVTYPE_TRINKET = "Trinket", INVTYPE_2HWEAPON = "Two-hand", INVTYPE_WEAPON = "One-hand",
    INVTYPE_WEAPONMAINHAND = "Main hand", INVTYPE_WEAPONOFFHAND = "Off hand", INVTYPE_SHIELD = "Off hand",
    INVTYPE_HOLDABLE = "Off hand", INVTYPE_RANGED = "Ranged", INVTYPE_RANGEDRIGHT = "Ranged",
    INVTYPE_THROWN = "Ranged", INVTYPE_RELIC = "Ranged",
}
PR.ORDER = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet", "Finger",
    "Trinket", "Two-hand", "One-hand", "Main hand", "Off hand", "Ranged" }
-- Slot names in the player's language: the client's own INVTYPE_ strings.
local SLOT_LABEL = { Head = "INVTYPE_HEAD", Neck = "INVTYPE_NECK", Shoulder = "INVTYPE_SHOULDER", Back = "INVTYPE_CLOAK",
    Chest = "INVTYPE_CHEST", Wrist = "INVTYPE_WRIST", Hands = "INVTYPE_HAND", Waist = "INVTYPE_WAIST", Legs = "INVTYPE_LEGS",
    Feet = "INVTYPE_FEET", Finger = "INVTYPE_FINGER", Trinket = "INVTYPE_TRINKET", ["Two-hand"] = "INVTYPE_2HWEAPON",
    ["One-hand"] = "INVTYPE_WEAPON", ["Main hand"] = "INVTYPE_WEAPONMAINHAND", ["Off hand"] = "INVTYPE_WEAPONOFFHAND",
    Ranged = "INVTYPE_RANGED" }
function PR.SlotName(slot)
    local g = SLOT_LABEL[slot] and _G and _G[SLOT_LABEL[slot]]
    return (type(g) == "string" and g ~= "") and g or slot
end
-- Rings and trinkets: two are worn, so two picks go in the plan.
PR.TWO = { Finger = true, Trinket = true }

local function Plain(v) return Engine.Plain(v) end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- rows: { { id, slot, score, e } }. Returns { [slot] = { rows best first } }.
function PR.BySlot(rows, perSlot)
    local by = {}
    for _, r in ipairs(rows) do
        if r.slot and r.score and r.score > 0 then
            by[r.slot] = by[r.slot] or {}
            table.insert(by[r.slot], r)
        end
    end
    for _, list in pairs(by) do
        table.sort(list, function(a, b)
            if a.score ~= b.score then return a.score > b.score end
            if (a.e or 9) ~= (b.e or 9) then return (a.e or 9) < (b.e or 9) end
            return a.id < b.id
        end)
        for i = #list, (perSlot or PR.PER_SLOT) + 1, -1 do list[i] = nil end
    end
    return by
end

-- The plan: the top pick of each slot (two for rings and trinkets), easiest first.
function PR.Plan(by)
    local plan = {}
    for _, slot in ipairs(PR.ORDER) do
        local list = by[slot]
        if list then
            for i = 1, PR.TWO[slot] and 2 or 1 do
                if list[i] then plan[#plan + 1] = list[i] end
            end
        end
    end
    table.sort(plan, function(a, b)
        if (a.e or 9) ~= (b.e or 9) then return (a.e or 9) < (b.e or 9) end
        return a.score > b.score
    end)
    return plan
end

-- Does a candidate suit this faction? Pure.
function PR.ForSide(row, side) return not row.side or not side or row.side == side end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
function PR:Role(arg)
    if PR.ROLES[arg] then return arg end
    local G = Engine.Endgame
    local r = G and G.Role and G:Role()
    return PR.ROLES[r] and r or "class"
end

local function Instant(id)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return nil end
    local ok, itemID, _, _, equipLoc = pcall(get, id)
    if not ok then return nil end
    return Plain(itemID), Plain(equipLoc)
end

local function Link(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local ok, _, link = pcall(get, id)
    link = ok and Plain(link) or nil
    if not link and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return link
end

-- Score an item for the player's class and role, or nil (can't use it, or not loaded yet).
function PR:Score(link, classFile, role)
    if Engine:CanClassUseItem(link, classFile, 60) ~= true then return nil end
    if role ~= "class" and Engine.Endgame and Engine.Endgame.RoleScore then
        return Engine.Endgame:RoleScore(link, role)
    end
    return Engine:ScoreItemForClass(link, classFile, 60)
end

-- { rows, waiting } for the player.
function PR:Rows(role)
    local data = Engine.WantPackData and Engine:WantPackData("preraid", "AetherGuide_Endgame") or {}
    local classFile = UnitClass and Plain(select(2, UnitClass("player")))
    local side = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    local rows, waiting = {}, 0
    for id, c in pairs(data) do
        if type(c) == "table" and PR.ForSide(c, side) then
            local _, equipLoc = Instant(id)
            local slot = equipLoc and SLOT_OF[equipLoc]
            if slot then
                local link = Link(id)
                if not link then waiting = waiting + 1
                else
                    local score = self:Score(link, classFile, role)
                    if score and score > 0 then
                        rows[#rows + 1] = { id = id, slot = slot, score = score, e = c.e, src = c.src, rep = c.rep, link = link }
                    end
                end
            end
        end
    end
    return rows, waiting
end

local function Worn(id)
    if not GetInventoryItemID then return false end
    for s = 1, 19 do if Plain(GetInventoryItemID("player", s)) == id then return true end end
    return false
end

local STANDINGS = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
local function FactionName(id)
    if GetFactionInfoByID then
        local ok, name = pcall(GetFactionInfoByID, id)
        if ok and Plain(name) then return Plain(name) end
    end
    return "#" .. tostring(id)
end

function PR:Source(r)
    local how = L[PR.EFFORT[r.e or 2] or "dungeon"]
    local where = r.src or ""
    if r.rep then
        where = (L["%s with %s"]):format(L[STANDINGS[r.rep[2]] or "Exalted"], FactionName(r.rep[1])) .. ", " .. where
    end
    return how .. ": " .. where
end

function PR:Items(role)
    local rows, waiting = self:Rows(role)
    local by = PR.BySlot(rows)
    local items = {}
    local names = { class = L["your class's usual role"], tank = L["tank"], healer = L["healer"],
        melee = L["melee damage"], caster = L["caster damage"] }
    local roleName = names[role] or role
    items[#items + 1] = { text = (L["Ranked for %s: the item's stats from the game times that role's stat weights. Plain stats only: special effects don't count."]):format(roleName) }
    items[#items + 1] = { text = L["From quest rewards, dungeon drops and reputation rewards. Crafted items and raid drops aren't included."] }
    if waiting > 0 then
        items[#items + 1] = { text = (L["%d items are still loading from the server: open this again in a moment."]):format(waiting) }
    end
    items[#items + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. L["Plan, easiest first:"] .. "|r" }
    for _, r in ipairs(PR.Plan(by)) do
        items[#items + 1] = { text = ("  %s %s: %s%s"):format(PR.SlotName(r.slot), r.link, self:Source(r), Worn(r.id) and (" " .. L["(worn)"]) or "") }
    end
    items[#items + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. L["Best per slot:"] .. "|r" }
    for _, slot in ipairs(PR.ORDER) do
        local list = by[slot]
        if list then
            local best = list[1].score
            for i, r in ipairs(list) do
                items[#items + 1] = { text = ("  %s %d. %s %d%% (%s)"):format(PR.SlotName(slot), i, r.link, math.floor(r.score / best * 100 + 0.5), self:Source(r)) }
            end
        end
    end
    if #rows == 0 and waiting == 0 then items[#items + 1] = { text = L["No candidates: is the Endgame pack installed?"] } end
    return items
end

function PR:Show(arg)
    local role = self:Role(arg)
    local items = self:Items(role)
    if Engine.Social and Engine.Social.ShowList then
        return Engine.Social:ShowList("PreRaid", L["Pre-raid gear"], items)
    end
    AetherGuide.Out(L["Pre-raid gear"])
    for _, it in ipairs(items) do AetherGuide.Out(it.text) end
end

Engine:RegisterSlash("preraid", function(rest)
    PR:Show(((rest or ""):match("%a+") or ""):lower())
end, L["pre-raid gear plan for your role (/ag preraid [tank||healer||melee||caster])"])
--@L "quest"
--@L "dungeon"
--@L "10-player dungeon"
--@L "reputation"
