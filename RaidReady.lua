-- AetherGuide/RaidReady.lua
-- Raid readiness score (roadmap, 4.0; uses the Endgame pack): /ag ready
-- gives one score out of 100 for how ready you are to raid, and what to fix:
--   attunements (40)  the Endgame pack's attunement guides you've finished
--   gear (30)         your equipped item level, from 45 (none) to 63 (full)
--   supplies (20)     keys, resistance items, enchants and consumables from
--                     the Endgame pack's raid prep list that you carry or bank
--   fire resistance (10) towards 100, for Molten Core and Blackwing Lair
-- Without the Endgame pack it scores gear and fire resistance only.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RR = {}
Engine.RaidReady = RR

RR.WEIGHTS = { attune = 40, gear = 30, supplies = 20, fire = 10 }
RR.ILVL_FROM, RR.ILVL_TO = 45, 63
RR.FIRE_TO = 100
RR.SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function clamp(x) return math.max(0, math.min(1, x)) end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------
-- parts = { attune = 0..1 or nil, gear = 0..1, supplies = 0..1 or nil,
-- fire = 0..1 }. Parts that are nil (no Endgame pack) don't count, and the
-- rest are scaled up to 100.
function RR.Score(parts)
    local got, max = 0, 0
    for key, w in pairs(RR.WEIGHTS) do
        if parts[key] ~= nil then
            got, max = got + w * clamp(parts[key]), max + w
        end
    end
    if max == 0 then return 0 end
    return math.floor(got * 100 / max + 0.5)
end

function RR.GearShare(avg)
    if not avg then return 0 end
    return clamp((avg - RR.ILVL_FROM) / (RR.ILVL_TO - RR.ILVL_FROM))
end

---------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------
local function ItemLevel(link)
    if GetDetailedItemLevelInfo then
        local ok, lvl = pcall(GetDetailedItemLevelInfo, link)
        if ok and tonumber(lvl) then return tonumber(lvl) end
    end
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if get then
        local info = { get(link) }
        return tonumber(info[4])
    end
    return nil
end

function RR:AverageItemLevel()
    if not GetInventoryItemLink then return nil end
    local total, n = 0, 0
    for _, slot in ipairs(self.SLOTS) do
        local link = GetInventoryItemLink("player", slot)
        local lvl = link and ItemLevel(link)
        if lvl then total, n = total + lvl, n + 1 end
    end
    if n == 0 then return nil end
    return total / n
end

function RR:FireResistance()
    if not UnitResistance then return 0 end
    local _, total = UnitResistance("player", 2)
    return tonumber(total) or 0
end

local function Have(itemId)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(itemId, true) or 0 end
    return GetItemCount and GetItemCount(itemId, true) or 0
end

-- The Endgame pack's guides for your faction, loaded on request.
function RR:EndgameGuides()
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "Alliance"
    local slug = faction:lower()
    local out = { attune = {}, prep = nil }
    local known = {}
    for id, g in pairs(Engine:GetAllGuides() or {}) do known[id] = g end
    for id, g in pairs(Engine.GetUnloadedGuides and Engine:GetUnloadedGuides() or {}) do known[id] = known[id] or g end
    for id in pairs(known) do
        if id:find("^endgame_" .. slug .. "_") then
            local g = Engine:GetGuide(id)
            if not g and Engine.EnsureGuideLoaded then Engine:EnsureGuideLoaded(id); g = Engine:GetGuide(id) end
            if g then
                if g.purpose == "attunement" then out.attune[#out.attune + 1] = g
                elseif g.purpose == "raid_preparation" then out.prep = g end
            end
        end
    end
    table.sort(out.attune, function(a, b) return tostring(a.title) < tostring(b.title) end)
    return out
end

-- An attunement guide is finished when all its hand-ins for you are done.
function RR:Finished(g)
    for _, s in ipairs(g.steps) do
        if s.action == "TURNIN" and s.questId and Engine:IsStepApplicable(s) and not Engine:IsQuestDone(s.questId) then
            return false
        end
    end
    return true
end

function RR:Check()
    local eg = self:EndgameGuides()
    local parts, fixes = {}, {}
    if #eg.attune > 0 then
        local done = 0
        for _, g in ipairs(eg.attune) do
            if self:Finished(g) then done = done + 1 else fixes[#fixes + 1] = (L["Finish %s."]):format(g.title) end
        end
        parts.attune = done / #eg.attune
    end
    local avg = self:AverageItemLevel()
    parts.gear = RR.GearShare(avg)
    if avg and avg < RR.ILVL_TO - 3 then
        fixes[#fixes + 1] = (L["Your gear averages item level %d; the pre-raid gear guide helps."]):format(math.floor(avg + 0.5))
    end
    if eg.prep then
        local have, total, missing = 0, 0, {}
        for _, s in ipairs(eg.prep.steps) do
            if s.action == "ACQUIRE" and s.itemId and Engine:IsStepApplicable(s) then
                total = total + 1
                if Have(s.itemId) >= (tonumber(s.count) or 1) then have = have + 1
                else missing[#missing + 1] = (s.note or ""):match("^[^:]+: ([^,]+)") or ("item " .. s.itemId) end
            end
        end
        if total > 0 then parts.supplies = have / total end
        if #missing > 0 then
            local list = {}
            for i = 1, math.min(4, #missing) do list[i] = missing[i] end
            fixes[#fixes + 1] = (L["Still to get: %s%s."]):format(table.concat(list, ", "), #missing > 4 and (L[" and %d more"]):format(#missing - 4) or "")
        end
    end
    local fire = self:FireResistance()
    parts.fire = fire / RR.FIRE_TO
    if fire < 50 then fixes[#fixes + 1] = (L["Fire resistance %d: aim for 50 or more for Molten Core."]):format(fire) end
    return RR.Score(parts), fixes, parts
end

Engine:RegisterSlash("ready", function()
    local score, fixes, parts = RR:Check()
    Say((L["raid readiness: %d out of 100."]):format(score))
    if parts.attune == nil then AetherGuide.Out("  " .. L["With the Endgame pack, attunements and raid supplies count too."]) end
    if #fixes == 0 then return AetherGuide.Out("  " .. L["Nothing left to fix. Good luck in there!"]) end
    for _, f in ipairs(fixes) do AetherGuide.Out("  - " .. f) end
end, L["how ready you are to raid, out of 100, and what to fix"])

---------------------------------------------------------------------------
-- Attunement tracker (4.0): each character's finished attunements are kept
-- with its summary (Packs.lua, AetherGuideDB.characters), so /ag alts and
-- /ag attunements show them for all your characters. Only guides already
-- loaded are checked when saving; /ag attunements loads the Endgame pack.
---------------------------------------------------------------------------
function RR:LoadedAttunements()
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "Alliance"
    local prefix = "^endgame_" .. faction:lower() .. "_"
    local list = {}
    for id, g in pairs(Engine:GetAllGuides() or {}) do
        if id:find(prefix) and g.purpose == "attunement" then list[#list + 1] = g end
    end
    table.sort(list, function(a, b) return tostring(a.title) < tostring(b.title) end)
    return list
end

function RR:SaveAttunements(c)
    local list = self:LoadedAttunements()
    if #list == 0 or type(c) ~= "table" then return end
    c.attunements = {}
    for _, g in ipairs(list) do c.attunements[g.title] = self:Finished(g) end
end

if Engine.Packs and Engine.Packs.SaveCharacter then
    local save = Engine.Packs.SaveCharacter
    function Engine.Packs:SaveCharacter(...)
        local c = save(self, ...)
        if c then RR:SaveAttunements(c) end
        return c
    end
end

-- "Onyxia's Lair attunement: done" style lines for one character. Pure.
function RR.AttunementLine(c)
    if type(c.attunements) ~= "table" then return nil end
    local names = {}
    for title in pairs(c.attunements) do names[#names + 1] = title end
    table.sort(names)
    local parts = {}
    for _, t in ipairs(names) do
        local short = t:gsub(" attunement$", "")
        parts[#parts + 1] = (c.attunements[t] and "|cff66ff99%s|r" or "|cff99aabb%s|r"):format(short)
    end
    return table.concat(parts, ", ")
end

Engine:RegisterSlash("attunements", function()
    RR:EndgameGuides() -- loads the Endgame pack's guides if you have it
    if Engine.Packs then Engine.Packs:SaveCharacter() end
    local any = false
    Say(L["attunements on your characters (green: done):"])
    for _, c in ipairs(Engine.Packs and Engine.Packs:Characters() or {}) do
        local line = RR.AttunementLine(c)
        if line then any = true; AetherGuide.Out(("  %s: %s"):format(c.name or c.key or "?", line)) end
    end
    if not any then AetherGuide.Out("  " .. L["Nothing yet: log in on each character once with the Endgame pack installed."]) end
end, L["every character's raid attunements at a glance"])
