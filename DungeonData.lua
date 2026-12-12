-- AetherGuide/DungeonData.lua
-- (roadmap, 4.0) Shared helpers for the dungeon features that read the
-- Dungeons and classes pack's AetherGuide.DungeonExtras table (loot, item
-- records, dungeon sets, role cards, tank notes, target times), and your
-- group role:
--   /ag role                      shows the role the dungeon features use
--   /ag role tank|healer|damage   sets it for this character
-- Without a role set, a role picked in the endgame planner counts (melee and
-- caster count as damage); otherwise you're a damage dealer.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local DD = {}
Engine.DungeonData = DD

DD.PACK = "AetherGuide_DungeonsAndClasses"
DD.ROLES = { tank = true, healer = true, damage = true }

function DD.Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function DD.CharStore(key)
    if not AetherGuideCharDB then return {} end
    if type(AetherGuideCharDB[key]) ~= "table" then AetherGuideCharDB[key] = {} end
    return AetherGuideCharDB[key]
end

-- The pack's data, loading the pack (out of combat) when asked to.
function DD:Extras(load)
    if not Engine.DungeonExtras and load and Engine.LoadAdaptivePack then
        pcall(Engine.LoadAdaptivePack, Engine, self.PACK)
    end
    return Engine.DungeonExtras
end

-- Say why there's nothing to show when the pack isn't there. Returns the data or nil.
function DD:Need()
    local x = self:Extras(true)
    if not x then self.Say(L["this needs the Dungeons and classes pack (version 1.2 or later)."]) end
    return x
end

-- Walkthrough guides by instance ID (the first by guide ID, like Walkthrough.lua).
-- Kept until the guide list changes.
function DD:Walkthroughs()
    local rev = Engine.registryRevision
    if self.byInstance and rev ~= nil and self.byInstanceRev == rev then return self.byInstance end
    local out = {}
    for _, g in pairs(Engine:GetAllGuides() or {}) do
        local iid = g.kind == "walkthrough" and tonumber(g.instanceId)
        if iid and (not out[iid] or g.id < out[iid].id) then out[iid] = g end
    end
    self.byInstance, self.byInstanceRev = out, rev
    return out
end

function DD:DungeonName(iid)
    local g = self:Walkthroughs()[iid]
    return g and (g.dungeon or g.title) or (L["dungeon #%s"]):format(tostring(iid))
end

-- A boss's name from the walkthrough roster or the loot rows.
function DD:BossName(iid, npc)
    if not npc or npc == 0 then return L["trash"] end
    local g = self:Walkthroughs()[iid]
    for _, b in ipairs(g and g.bosses or {}) do
        if tonumber(b.npcId) == npc then return b.name end
    end
    local x = self:Extras()
    for _, row in ipairs(x and x.loot and x.loot[iid] or {}) do
        if row.npc == npc then return row.name or "?" end
    end
    return "?"
end

-- Where an item drops: { { iid, npc }, ... } (npc 0: trash). From the
-- pack's loot rows and the loot references (DungeonLoot.lua and the pack's
-- AetherGuide.DungeonLootReference), each boss once. The index is built once
-- and again only when one of those tables changes.
function DD:SourceIndex()
    local x = self:Extras()
    local refs = DD.References()
    local c = self.sourceCache
    if c and c.x == x and c.r1 == refs[1] and c.r2 == refs[2] then return c.index end
    local index, seen = {}, {}
    local function add(item, iid, npc)
        if type(item) ~= "number" or type(iid) ~= "number" or type(npc) ~= "number" then return end
        local key = item .. ":" .. iid .. ":" .. npc
        if seen[key] then return end
        seen[key] = true
        index[item] = index[item] or {}
        table.insert(index[item], { iid, npc })
    end
    for iid, rows in pairs(x and x.loot or {}) do
        for _, row in ipairs(rows) do
            for _, id in ipairs(row.items or {}) do add(id, iid, row.npc or 0) end
        end
    end
    for _, ref in ipairs(refs) do
        for iid, bosses in pairs(ref) do
            for npc, ids in pairs(type(bosses) == "table" and bosses or {}) do
                for _, id in ipairs(type(ids) == "table" and ids or {}) do add(id, iid, npc) end
            end
        end
    end
    for _, list in pairs(index) do
        table.sort(list, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end)
    end
    self.sourceCache = { x = x, r1 = refs[1], r2 = refs[2], index = index }
    return index
end

function DD:Sources(item)
    local out = {}
    for i, src in ipairs(self:SourceIndex()[tonumber(item)] or {}) do out[i] = { src[1], src[2] } end
    return out
end

-- The loot reference tables there are: { [iid] = { [npc] = { itemId, ... } } }.
function DD.References()
    local out = {}
    if type(Engine.DungeonLootReference) == "table" then out[#out + 1] = Engine.DungeonLootReference end
    local DL = Engine.DungeonLoot
    if DL and type(DL.references) == "table" then out[#out + 1] = DL.references end
    return out
end

-- Every listed drop of one boss (npc ID) in a dungeon, each once: { itemId, ... }.
function DD:BossItems(iid, npc)
    iid, npc = tonumber(iid), tonumber(npc)
    local out, seen = {}, {}
    if not iid or not npc then return out end
    local function add(id) if type(id) == "number" and not seen[id] then seen[id] = true; out[#out + 1] = id end end
    local x = self:Extras()
    for _, row in ipairs(x and x.loot and x.loot[iid] or {}) do
        if row.npc == npc then for _, id in ipairs(row.items or {}) do add(id) end end
    end
    for _, refs in ipairs(DD.References()) do
        for _, id in ipairs(refs[iid] and refs[iid][npc] or {}) do add(id) end
    end
    return out
end

-- The walkthrough for a dungeon: by instance ID, or by name ("deadmines",
-- "The Deadmines"); nil when there's none.
function DD:GuideFor(want)
    if want == nil then return nil end
    local byId = self:Walkthroughs()
    local iid = tonumber(want)
    if iid then return byId[iid] end
    local w = tostring(want):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("^the ", "")
    if w == "" then return nil end
    local best
    for _, g in pairs(byId) do
        local name = tostring(g.dungeon or g.title or ""):lower():gsub("^the ", "")
        if name == w then return g end
        if not best and name:find(w, 1, true) then best = g end
    end
    return best
end

-- The dungeon you're dealing with now: the walkthrough you're on, the one for
-- the dungeon you're in, or the one your route's step is about.
function DD:Current()
    local g = Engine.GetActiveGuide and Engine:GetActiveGuide()
    if g and g.kind == "walkthrough" then return g end
    local WT = Engine.Walkthrough
    if WT then
        local inside, id, map = WT:CurrentInstance()
        local found = inside and WT:FindFor(id, map)
        if found then return found end
    end
    local step = Engine.GetActiveStep and Engine:GetActiveStep()
    if type(step) == "table" and type(step.dungeon) == "string" then return self:GuideFor(step.dungeon) end
    return nil
end

-- "Boss in Dungeon" for a source.
function DD:SourceText(src)
    local boss = src[2] and src[2] ~= 0 and self:BossName(src[1], src[2]) or L["trash"]
    return (L["%s in %s"]):format(boss, self:DungeonName(src[1]))
end

function DD.PlayerClass()
    return UnitClass and select(2, UnitClass("player")) or nil
end

function DD.Level()
    return math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0)
end

-- tank, healer or damage.
function DD:Role()
    local own = AetherGuideCharDB and AetherGuideCharDB.dungeonRole
    if own and self.ROLES[own] then return own end
    local eg = Engine.Endgame and Engine.Endgame.Role and Engine.Endgame:Role()
    if eg == "tank" or eg == "healer" then return eg end
    return "damage"
end

DD.ROLE_NAMES = { tank = L["tank"], healer = L["healer"], damage = L["damage dealer"] }

Engine:RegisterSlash("role", function(rest)
    local want = (rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if want == "dps" or want == "dd" then want = "damage" end
    -- 7.0: /ag role ready [dungeon], readiness for each role (DungeonPrep.lua).
    local word, arg = want:match("^(%S*)%s*(.-)$")
    if word == "ready" and Engine.DungeonPrep then return Engine.DungeonPrep:ShowRoles(arg) end
    if DD.ROLES[want] then
        if AetherGuideCharDB then AetherGuideCharDB.dungeonRole = want end
        return DD.Say((L["your dungeon role is now %s."]):format(DD.ROLE_NAMES[want]))
    end
    if want ~= "" then return DD.Say(L["roles: tank, healer or damage."]) end
    DD.Say((L["your dungeon role: %s. Change it with /ag role tank, healer or damage."]):format(DD.ROLE_NAMES[DD:Role()]))
end, L["your role in dungeons, for boss cards and loot (/ag role tank||healer||damage; /ag role ready [dungeon] for each role's readiness)"])

-- Ask the client for item details; returns how many aren't loaded yet.
function DD.Request(ids)
    local missing = 0
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    for _, id in ipairs(ids) do
        if not (get and get(id)) then
            missing = missing + 1
            if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        end
    end
    return missing
end

-- Run fn now, and once more a moment later when items were still loading.
function DD.WithItems(ids, fn)
    local missing = DD.Request(ids)
    if missing > 0 and C_Timer and C_Timer.After then
        DD.Say(L["loading item details from the game; the list fills in a moment."])
        C_Timer.After(2, Engine:Guard("dungeonData", fn))
        return
    end
    fn()
end

-- An item's link, or "item:ID" for the scoring helpers until it's loaded.
function DD.Link(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local link = get and select(2, get(id))
    return link or ("item:" .. id)
end
