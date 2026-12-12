-- AetherGuide/DropLuck.lua
-- Drop luck tracker and rare spawn notes (roadmap, 4.0; Mounts and pets pack).
-- Guide steps about a rare drop carry luck = { itemId = 8494, name = "Parrot Cage
-- (Hyacinth Macaw)", mobIds = { 1561, 1562 }, chance = 0.01 } (chance only when the
-- data has one; no pack invents it). AetherGuide then counts your attempts:
-- every one of those monsters you fought or looted that died, once each, per
-- character, until the item lands in your bags (loot message). With a chance it
-- also says how likely you were to have it by now.
-- For rare monsters it notes when you last saw one and when you killed it, per
-- account, and the shortest time you've seen between two kills: the game
-- doesn't say when rares come back, so that's learned as you play.
-- /ag luck lists them; /ag luck <name> shows one.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local DL = {}
Engine.DropLuck = DL

DL.KILLS_KEPT = 12
DL.MIN_GAP = 30 -- seconds: two kills closer than this are two monsters, not a respawn

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Plain(v) return Engine.Plain(v) end
local function Now() return (time and time()) or (os and os.time()) or 0 end

local function CharStore()
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB.dropLuck = AetherGuideCharDB.dropLuck or {}
    return AetherGuideCharDB.dropLuck
end
local function AccountStore()
    if not AetherGuideDB then return {} end
    AetherGuideDB.rareSightings = AetherGuideDB.rareSightings or {}
    return AetherGuideDB.rareSightings
end

-- NPC id from a creature GUID ("Creature-0-1-2-3-1561-0000ABCD"). Pure.
function DL.NpcId(guid)
    guid = Plain(guid)
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(id)
end

-- Item id from an item link. Pure.
function DL.ItemId(link)
    link = Plain(link)
    return type(link) == "string" and tonumber(link:match("|Hitem:(%d+)")) or nil
end

-- Chance of at least one drop in n tries at chance p. Pure.
function DL.Odds(p, n)
    if type(p) ~= "number" or p <= 0 or p >= 1 or type(n) ~= "number" then return nil end
    return 1 - (1 - p) ^ n
end

---------------------------------------------------------------------------
-- What's tracked: from the guides' steps
---------------------------------------------------------------------------
DL.items, DL.byMob = {}, {} -- [itemId] = { itemId, name, mobIds, chance }, [npcId] = { itemId, ... }

function DL:Add(luck)
    if type(luck) ~= "table" or type(luck.itemId) ~= "number" or type(luck.mobIds) ~= "table" then return end
    local e = self.items[luck.itemId] or { itemId = luck.itemId, mobIds = {}, mobSet = {} }
    e.name = e.name or luck.name
    if type(luck.chance) == "number" and luck.chance > 0 and luck.chance < 1 then e.chance = luck.chance end
    if luck.rare then e.rare = true end
    for _, id in ipairs(luck.mobIds) do
        if type(id) == "number" and not e.mobSet[id] then
            e.mobSet[id] = true
            e.mobIds[#e.mobIds + 1] = id
            self.byMob[id] = self.byMob[id] or {}
            table.insert(self.byMob[id], luck.itemId)
        end
    end
    self.items[luck.itemId] = e
end

function DL:Scan(guide)
    for _, step in ipairs(type(guide) == "table" and guide.steps or {}) do
        if step.luck then self:Add(step.luck) end
    end
end

---------------------------------------------------------------------------
-- Counting
---------------------------------------------------------------------------
DL.tagged, DL.counted = {}, {} -- GUIDs you fought (this session), GUIDs already counted
local taggedCount = 0

function DL:Tag(guid)
    if not guid or self.tagged[guid] then return end
    if taggedCount > 300 then self.tagged, taggedCount = {}, 0 end
    self.tagged[guid], taggedCount = true, taggedCount + 1
end

-- One attempt for every tracked item this monster drops, once per monster.
function DL:Attempt(guid, npcId)
    local list = npcId and self.byMob[npcId]
    if not list or not guid or self.counted[guid] then return false end
    self.counted[guid] = true
    local store = CharStore()
    for _, itemId in ipairs(list) do
        local s = store[itemId] or { attempts = 0 }
        if not s.got then s.attempts = s.attempts + 1 end
        store[itemId] = s
    end
    self:Killed(npcId)
    return true
end

function DL:Got(itemId)
    if not self.items[itemId] then return false end
    local store = CharStore()
    local s = store[itemId] or { attempts = 0 }
    if s.got then return false end
    s.got, s.gotAt = s.attempts, Now()
    store[itemId] = s
    local e = self.items[itemId]
    Say((L["you got %s after %d attempts."]):format(e.name or ("item " .. itemId), s.attempts))
    return true
end

---------------------------------------------------------------------------
-- Rare sightings (per account)
---------------------------------------------------------------------------
local function IsRare(npcId)
    for _, itemId in ipairs(DL.byMob[npcId] or {}) do
        if DL.items[itemId] and DL.items[itemId].rare then return true end
    end
    return false
end

function DL:Seen(npcId, now)
    if not IsRare(npcId) then return end
    local s = AccountStore()
    s[npcId] = s[npcId] or {}
    s[npcId].seen = now or Now()
end

function DL:Killed(npcId, now)
    if not IsRare(npcId) then return end
    now = now or Now()
    local s = AccountStore()
    local e = s[npcId] or {}
    e.kills = e.kills or {}
    local last = e.kills[#e.kills]
    if not last or now - last >= self.MIN_GAP then
        e.kills[#e.kills + 1] = now
        while #e.kills > self.KILLS_KEPT do table.remove(e.kills, 1) end
    end
    e.seen = now
    s[npcId] = e
end

-- The shortest time between two of your kills (an upper bound on the respawn). Pure.
function DL.ShortestGap(kills)
    local best
    for i = 2, #(kills or {}) do
        local gap = kills[i] - kills[i - 1]
        if gap >= DL.MIN_GAP and (not best or gap < best) then best = gap end
    end
    return best
end

---------------------------------------------------------------------------
-- /ag luck
---------------------------------------------------------------------------
local function Ago(secs)
    if Engine.EventCountdown then return Engine.EventCountdown.Duration(secs) end
    return tostring(math.floor(secs / 60)) .. "m"
end

function DL:Line(e)
    local s = CharStore()[e.itemId] or { attempts = 0 }
    local name = e.name or ("item " .. e.itemId)
    if s.got then return (L["%s: got it after %d attempts"]):format(name, s.got) end
    local line = (L["%s: %d attempts"]):format(name, s.attempts)
    local odds = DL.Odds(e.chance, s.attempts)
    if odds then line = line .. ", " .. (L["%d%% of players would have it by now"]):format(math.floor(odds * 100 + 0.5)) end
    return line
end

function DL:RareLines(e, now)
    local out, sightings = {}, AccountStore()
    for _, id in ipairs(e.mobIds) do
        local r = sightings[id]
        if r then
            local bits = {}
            if r.seen then bits[#bits + 1] = (L["seen %s ago"]):format(Ago(now - r.seen)) end
            local kills = r.kills or {}
            if #kills > 0 then bits[#bits + 1] = (L["killed %s ago"]):format(Ago(now - kills[#kills])) end
            local gap = DL.ShortestGap(kills)
            if gap then bits[#bits + 1] = (L["back after %s at the quickest you've seen"]):format(Ago(gap)) end
            local name = Engine.ReferenceWorld and Engine.ReferenceWorld.Data and Engine.ReferenceWorld:Data("npcs")
            name = name and name[id] and name[id].name or ("#" .. id)
            if #bits > 0 then out[#out + 1] = ("%s: %s"):format(name, table.concat(bits, ", ")) end
        end
    end
    return out
end

Engine:RegisterSlash("luck", function(rest)
    local want = (rest or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    local list = {}
    for _, e in pairs(DL.items) do
        if want == "" or (e.name or ""):lower():find(want, 1, true) then list[#list + 1] = e end
    end
    table.sort(list, function(a, b) return (a.name or "") < (b.name or "") end)
    if #list == 0 then
        if want ~= "" then return Say((L["no rare drop called %s is tracked."]):format(want)) end
        return Say(L["no rare drops tracked yet. Open a guide with rare mounts or pets (Mounts and pets pack) and your attempts are counted."])
    end
    Say(L["your attempts on rare drops:"])
    local now = Now()
    for i = 1, math.min(want == "" and 15 or #list, #list) do
        AetherGuide.Out("  " .. DL:Line(list[i]))
        if want ~= "" then for _, line in ipairs(DL:RareLines(list[i], now)) do AetherGuide.Out("    " .. line) end end
    end
    if want == "" then AetherGuide.Out("  " .. L["/ag luck <name> shows one, with when its monsters were last seen."]) end
end, L["your attempts on rare mounts and pets, and when their rares were last seen"])

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
Engine:RegisterCallback("GUIDE_REGISTERED", function(guide) DL:Scan(guide) end)
for _, g in pairs(Engine:GetAllGuides() or {}) do DL:Scan(g) end

local DAMAGE = { SWING_DAMAGE = true, RANGE_DAMAGE = true, SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true }

local function Mine(guid)
    if not guid then return false end
    local me = UnitGUID and Plain(UnitGUID("player"))
    local pet = UnitGUID and Plain(UnitGUID("pet"))
    return guid == me or (pet ~= nil and guid == pet)
end

local events = AetherGuide:EventFrame("DropLuck")
for _, e in ipairs({ "COMBAT_LOG_EVENT_UNFILTERED", "LOOT_OPENED", "CHAT_MSG_LOOT", "PLAYER_TARGET_CHANGED", "NAME_PLATE_UNIT_ADDED" }) do
    AetherGuide.SafeRegister(events, e)
end
events:SetScript("OnEvent", Engine:Guard("dropLuck", function(_, event, arg1)
    if not next(DL.byMob) then return end
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        if not CombatLogGetCurrentEventInfo then return end
        local _, sub, _, src, _, _, _, dest = CombatLogGetCurrentEventInfo()
        sub, src, dest = Plain(sub), Plain(src), Plain(dest)
        if DAMAGE[sub] and Mine(src) and DL.byMob[DL.NpcId(dest) or 0] then
            DL:Tag(dest)
        elseif sub == "UNIT_DIED" and dest and DL.tagged[dest] then
            DL:Attempt(dest, DL.NpcId(dest))
        end
    elseif event == "LOOT_OPENED" then
        if not (GetNumLootItems and GetLootSourceInfo) then return end
        for slot = 1, (Plain(GetNumLootItems()) or 0) do
            local guid = Plain((GetLootSourceInfo(slot)))
            local id = DL.NpcId(guid)
            if id and DL.byMob[id] then DL:Attempt(guid, id) end
        end
    elseif event == "CHAT_MSG_LOOT" then
        local msg = Plain(arg1)
        if type(msg) ~= "string" then return end
        -- Only your own loot ("You receive loot: ..."), never a party member's.
        if Engine.Session and Engine.Session.ParseLoot and (LOOT_ITEM_SELF or LOOT_ITEM_SELF_MULTIPLE) then
            local link = Engine.Session.ParseLoot(msg, LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE)
            if not link then return end
            msg = link
        elseif not msg:find("^You receive") then
            return
        end
        local id = DL.ItemId(msg)
        if id then DL:Got(id) end
    else
        local unit = event == "NAME_PLATE_UNIT_ADDED" and arg1 or "target"
        local id = UnitGUID and DL.NpcId(UnitGUID(unit))
        if id and DL.byMob[id] then DL:Seen(id) end
    end
end))
