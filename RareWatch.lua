-- AetherGuide/RareWatch.lua
-- With the Treasure and rare hunter pack (roadmap 4.0):
--  * Learned rare timers (#193): each rare you see (nameplate, target or
--    mouseover) or see die is noted, per account and realm. When one you saw
--    die is seen alive again, the time between is kept; "back as soon as" is
--    the shortest of those. Only your own (and your guild's) sightings count.
--  * Wanted-drop alerts (#174): /ag want <item> marks a drop you want. A rare
--    that carries one (the pack's drop lists, plus what you've looted from
--    rares yourself) gets a warning when it's near you, and entering a zone
--    where one spawns says so.
--  * Guild rare sightings (#194): sightings go to guild members who have the
--    pack too, and theirs come to you (setting "guildRares").
--   /ag raretimes      rares you've seen die, and when they may be back
--   /ag want [item]    mark or unmark a wanted drop; alone, lists them
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local RW = {}
Engine.RareWatch = RW

RW.PACK = "AetherGuide_Treasure"
RW.KEEP = 10          -- kills and respawn gaps kept per rare
RW.MIN_GAP = 60       -- seconds: alive again sooner than this is the same rare
RW.NEW_KILL = 300     -- seconds: a corpse seen within this of a kill is that kill
RW.ALERT_EVERY = 300  -- seconds between alerts for one rare
RW.SHARE_EVERY = 120  -- seconds between guild messages for one rare
RW.MAX_HEARD = 400    -- rares kept per realm; past this, the guild can't add new ones

Engine:RegisterSetting({
    key = "wantedDrops", section = "quests",
    label = "Wanted-drop alerts",
    tooltip = "Warn when a rare that can drop an item you marked with /ag want is near you, or spawns in the zone you enter.",
    default = true,
})
Engine:RegisterSetting({
    key = "guildRares", section = "party",
    label = "Share rare sightings with your guild",
    tooltip = "Rares you see or kill are sent to guild members who have the Treasure and rare hunter pack, and theirs come to you. Their sightings help your rare timers.",
    default = true,
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function RW:DB()
    if type(AetherGuideDB) ~= "table" then return nil end
    local d = type(AetherGuideDB.rareWatch) == "table" and AetherGuideDB.rareWatch or {}
    AetherGuideDB.rareWatch = d
    d.realms = type(d.realms) == "table" and d.realms or {}
    d.wanted = type(d.wanted) == "table" and d.wanted or {}
    d.loot = type(d.loot) == "table" and d.loot or {}
    return d
end

function RW:Log()
    local d = self:DB()
    if not d then return {} end
    local realm = Engine.RealmKey()
    d.realms[realm] = d.realms[realm] or {}
    return d.realms[realm]
end

local function Push(list, v, keep)
    list[#list + 1] = v
    while #list > keep do table.remove(list, 1) end
end

-- A rare seen alive or dead at time t. Returns the entry and, when this
-- sighting taught a respawn time, that many seconds.
function RW:Sighting(npc, name, alive, t, where, from)
    npc = tonumber(npc)
    if not npc then return nil end
    local log = self:Log()
    local e = log[npc] or { kills = {}, samples = {} }
    log[npc] = e
    e.name = name or e.name
    if where and where.map then e.map, e.x, e.y = where.map, where.x, where.y end
    local learned
    if alive then
        if e.lastKill and t - e.lastKill >= self.MIN_GAP and (not e.seen or e.seen < e.lastKill) then
            learned = t - e.lastKill
            Push(e.samples, learned, self.KEEP)
        end
        e.seen, e.by = t, from
    elseif not e.lastKill or t - e.lastKill > self.NEW_KILL then
        e.lastKill, e.by = t, from
        Push(e.kills, t, self.KEEP)
    end
    return e, learned
end

-- When it may be back: { back = time, shortest = seconds, times = n } or nil.
function RW:Estimate(e)
    if not (e and e.lastKill and e.samples and #e.samples > 0) then return nil end
    local shortest = math.huge
    for _, s in ipairs(e.samples) do shortest = math.min(shortest, s) end
    return { back = e.lastKill + shortest, shortest = shortest, times = #e.samples }
end

function RW:TimerText(e, now)
    now = now or Engine.Now()
    if not (e and e.lastKill) or (e.seen and e.seen > e.lastKill) then return nil end
    local est = self:Estimate(e)
    local text = (L["killed %s ago"]):format(Engine.Ago(now - e.lastKill))
    if not est then return text .. L["; no respawn seen yet"] end
    text = text .. (L["; seen back as soon as %s after a kill (%d times)"]):format(Engine.Ago(est.shortest), est.times)
    if est.back <= now then return text .. L["; may be up now"] end
    return text .. (L["; maybe back in %s"]):format(Engine.Ago(est.back - now))
end

-- Rares you've seen die, soonest back first.
function RW:Timers(now)
    now = now or Engine.Now()
    local out = {}
    for npc, e in pairs(self:Log()) do
        local text = self:TimerText(e, now)
        if text then
            local est = self:Estimate(e)
            out[#out + 1] = { npc = npc, name = e.name or ("#" .. npc), text = text, at = est and est.back or math.huge }
        end
    end
    table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end; return a.npc < b.npc end)
    return out
end

---------------------------------------------------------------------------
-- Drops and wanted items
---------------------------------------------------------------------------
-- Item IDs a rare can drop: the pack's lists and your own loot.
function RW:Drops(npc)
    local out = {}
    for _, id in ipairs(Engine:PackData("rareDrops")[npc] or {}) do out[id] = true end
    local d = self:DB()
    for id in pairs(d and d.loot[npc] or {}) do out[tonumber(id)] = true end
    return out
end

function RW:Wanted() local d = self:DB(); return d and d.wanted or {} end

-- Wanted items npc can drop: { names }.
function RW:WantedFrom(npc)
    local out, wanted = {}, self:Wanted()
    for id in pairs(self:Drops(npc)) do
        if wanted[id] then out[#out + 1] = type(wanted[id]) == "string" and wanted[id] or ("item " .. id) end
    end
    table.sort(out)
    return out
end

function RW:Toggle(id, name)
    local w = self:Wanted()
    if w[id] then w[id] = nil; return false end
    w[id] = name or true
    if next(Engine:PackData("rareDrops")) == nil then Engine:WantPackData("rareDrops", self.PACK) end
    return true
end

-- Rares that carry item id: { npc = name } from the pack's data and your loot.
function RW:CarriersOf(id)
    local out = {}
    for npc, list in pairs(Engine:PackData("rareDrops")) do
        for _, i in ipairs(list) do if i == id then out[npc] = true end end
    end
    local d = self:DB()
    for npc, items in pairs(d and d.loot or {}) do if items[id] then out[npc] = true end end
    return out
end

local alerted = {}
function RW:Alert(npc, name, from, now)
    if not Engine:GetSetting("wantedDrops") then return false end
    local items = self:WantedFrom(npc)
    if #items == 0 then return false end
    now = now or Engine.Now()
    if alerted[npc] and now - alerted[npc] < self.ALERT_EVERY then return false end
    alerted[npc] = now
    local text = (L["%s is near: it can drop %s."]):format(name or ("#" .. npc), table.concat(items, ", "))
    if from then text = (L["%s is up (seen by %s): it can drop %s."]):format(name or ("#" .. npc), from, table.concat(items, ", ")) end
    Say(text)
    if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
        RaidNotice_AddMessage(RaidWarningFrame, text, ChatTypeInfo["RAID_WARNING"])
    end
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
    return true
end

-- Wanted rares with a spawn point on map mid (the reference NPC data).
function RW:WantedInZone(mid)
    local R = Engine.ReferenceWorld
    local npcs = R and R.Data and R:Data("npcs")
    local out = {}
    if not (npcs and mid) then return out end
    local carriers = {}
    for id in pairs(self:Wanted()) do
        for npc in pairs(self:CarriersOf(id)) do carriers[npc] = true end
    end
    for npc in pairs(carriers) do
        local n = npcs[npc]
        for m in ((n and n.spawns) or ""):gmatch("(%d+),[%d.]+,[%d.]+") do
            if tonumber(m) == mid then out[#out + 1] = { npc = npc, name = n.name, items = self:WantedFrom(npc) }; break end
        end
    end
    table.sort(out, function(a, b) return a.npc < b.npc end)
    return out
end

---------------------------------------------------------------------------
-- Seeing rares in the game
---------------------------------------------------------------------------
local function NpcIdOf(guid)
    if type(guid) ~= "string" then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind == "Creature" then return tonumber(id) end
end

local function Here()
    local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if not (pos and pos.x) then return { map = map } end
    return { map = map, x = math.floor(pos.x * 1000 + 0.5) / 10, y = math.floor(pos.y * 1000 + 0.5) / 10 }
end

function RW:CanShare()
    return Engine:GetSetting("guildRares") and IsInGuild and IsInGuild() and Engine.Comms and Engine.Comms:Available()
        and Engine:PackInstalled(self.PACK) and true or false
end

local shared = {}
function RW:Share(npc, alive, name, where, now)
    if not self:CanShare() then return false end
    local key = npc .. (alive and "S" or "K")
    if shared[key] and now - shared[key] < self.SHARE_EVERY then return false end
    shared[key] = now
    local payload = ("%s:%d:%s:%s:%s:%s"):format(alive and "S" or "K", npc, where and where.map or "", where and where.x or "",
        where and where.y or "", (name or ""):sub(1, 60))
    return Engine.Comms:Send("RW", payload, "GUILD")
end

function RW:CheckUnit(unit)
    if not (UnitExists and Plain(UnitExists(unit))) then return end
    local class = UnitClassification and Plain(UnitClassification(unit))
    if class ~= "rare" and class ~= "rareelite" then return end
    local npc = NpcIdOf(UnitGUID and Plain(UnitGUID(unit)))
    if not npc then return end
    local name = UnitName and Plain(UnitName(unit))
    local alive = not (UnitIsDead and Plain(UnitIsDead(unit)))
    local now, where = Engine.Now(), Here()
    self:Sighting(npc, name, alive, now, where)
    if alive then self:Alert(npc, name, nil, now) end
    self:Share(npc, alive, name, where, now)
end

-- A guild member's sighting.
-- Room for this rare in the log? A guildmate can't fill the saved data with
-- made-up rares: past MAX_HEARD, only rares already known are taken.
function RW:Room(npc)
    local log = self:Log()
    if log[npc] then return true end
    local n = 0
    for _ in pairs(log) do n = n + 1 end
    return n < self.MAX_HEARD
end

function RW:Heard(payload, sender, channel)
    if type(payload)~="string" or #payload>256 or channel ~= "GUILD" or not Engine:GetSetting("guildRares") or not Engine:PackInstalled(self.PACK) then return end
    local kind, npc, map, x, y, name = (payload or ""):match("^([SK]):(%d+):(%d*):([%d.]*):([%d.]*):(.*)$")
    npc = tonumber(npc)
    if not npc or npc<1 or npc>9999999 or type(sender)~="string" or #sender>88 or sender:find("[%c|]") then return end
    if map~="" or x~="" or y~="" then
        map,x,y=tonumber(map),tonumber(x),tonumber(y)
        if not map or map<1 or map>999999 or not x or x<0 or x>100 or not y or y<0 or y>100 then return end
    end
    -- A guildmate's text is shown and saved: no escape codes, a name's length.
    name = tostring(name or ""):gsub("[%c|]", " "):sub(1, 60)
    if not self:Room(npc) then return end
    local now = Engine.Now()
    -- Keep the personal clock and spawn samples strictly local.
    local log=self:Log()
    local e=log[npc] or {kills={},samples={},name=name,by=sender}
    if not e.seen and not e.lastKill then e.name,e.by=name,sender end
    local r=e.report
    local social=Engine.ConnectedTrip and Engine.ConnectedTrip.social
    local guild=social and social.Guild()
    if type(r)=="table" and r.kind==kind and r.guild==guild and type(r.at)=="number" and now>=r.at and now-r.at<30 then return end
    e.report={kind=kind,name=name,by=sender,at=now,guild=guild,map=tonumber(map),x=tonumber(x),y=tonumber(y)}
    log[npc]=e
    if kind == "S" and Engine:GetSetting("mapSecrets")~=false then self:Alert(npc, name, sender, now) end
    return npc,e.report
end
if Engine.Comms then Engine.Comms:Register("RW", function(payload, sender, channel) RW:Heard(payload, sender, channel) end) end

-- What a rare dropped for you is remembered as its drop.
function RW:Looted()
    local unit = "target"
    local class = UnitClassification and Plain(UnitClassification(unit))
    if class ~= "rare" and class ~= "rareelite" then return end
    local npc = NpcIdOf(UnitGUID and Plain(UnitGUID(unit)))
    if not (npc and GetNumLootItems and GetLootSlotLink) then return end
    local d = self:DB()
    for slot = 1, (Plain(GetNumLootItems()) or 0) do
        local id = Engine.ItemIdOf(Plain(GetLootSlotLink(slot)))
        if id and d then
            d.loot[npc] = d.loot[npc] or {}
            d.loot[npc][id] = true
        end
    end
end

-- A known rare that died out of sight (combat log).
function RW:Died(guid)
    local npc = NpcIdOf(Plain(guid))
    local e = npc and self:Log()[npc]
    if e then self:Sighting(npc, nil, false, Engine.Now()) end
end

local lastZone
function RW:EnterZone()
    if not Engine:GetSetting("wantedDrops") or next(self:Wanted()) == nil then return end
    local mid = Here().map
    if not mid or mid == lastZone then return end
    lastZone = mid
    for _, r in ipairs(self:WantedInZone(mid)) do
        Say((L["%s spawns in this zone and can drop %s."]):format(r.name or ("#" .. r.npc), table.concat(r.items, ", ")))
    end
end

local events = AetherGuide:EventFrame("RareWatch")
for _, e in ipairs({ "NAME_PLATE_UNIT_ADDED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "LOOT_OPENED",
    "COMBAT_LOG_EVENT_UNFILTERED", "ZONE_CHANGED_NEW_AREA", "PLAYER_LOGIN" }) do AetherGuide.SafeRegister(events, e) end
events:SetScript("OnEvent", Engine:Guard("rare watch", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" then RW:CheckUnit(unit)
    elseif event == "PLAYER_TARGET_CHANGED" then RW:CheckUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then RW:CheckUnit("mouseover")
    elseif event == "LOOT_OPENED" then RW:Looted()
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        if CombatLogGetCurrentEventInfo then
            local _, sub, _, _, _, _, _, dest = CombatLogGetCurrentEventInfo()
            if Plain(sub) == "UNIT_DIED" then RW:Died(dest) end
        end
    elseif event == "PLAYER_LOGIN" then
        -- The pack's drop lists, if you've marked anything you want.
        if next(RW:Wanted()) ~= nil then Engine:WantPackData("rareDrops", RW.PACK) end
    else
        local run = function() RW:EnterZone() end
        if C_Timer and C_Timer.After then C_Timer.After(4, Engine:Guard("wanted drops", run)) else run() end
    end
end))

-- /ag rares lines show the learned timer too.
if Engine.Rares and Engine.Rares.Line then
    local base = Engine.Rares.Line
    function Engine.Rares:Line(r, i)
        local text = base(self, r, i)
        local timer = RW:TimerText(RW:Log()[r.id])
        return timer and (text .. " (" .. timer .. ")") or text
    end
end

Engine:RegisterSlash("raretimes", function()
    local list = RW:Timers()
    if #list == 0 then
        return Say(L["no rare kills seen yet. Rares you see die, and then see alive again, teach the timers."])
    end
    Say(L["rares you've seen die, soonest back first (from your own and your guild's sightings):"])
    for i = 1, math.min(12, #list) do AetherGuide.Out(("  %d. %s: %s"):format(i, list[i].name, list[i].text)) end
end, L["when rares you've seen die may be back, learned from sightings"])

Engine:RegisterSlash("want", function(rest)
    local id = Engine.ItemIdOf(rest)
    if id then
        local name = GetItemInfo and Plain((GetItemInfo(id))) or (rest or ""):match("%[(.-)%]")
        local on = RW:Toggle(id, name)
        local label = name or ("item " .. id)
        if not on then return Say((L["%s is no longer on your wanted list."]):format(label)) end
        local n = 0
        for _ in pairs(RW:CarriersOf(id)) do n = n + 1 end
        if n == 0 then
            return Say((L["%s is on your wanted list. No rare is known to drop it yet; rares you loot it from are noted."]):format(label))
        end
        return Say((L["%s is on your wanted list: %d rares can drop it. You'll be told when one is near."]):format(label, n))
    end
    local any = false
    for wid, name in pairs(RW:Wanted()) do
        if not any then Say(L["your wanted drops:"]); any = true end
        local who = {}
        local npcs = Engine.ReferenceWorld and Engine.ReferenceWorld.Data and Engine.ReferenceWorld:Data("npcs") or {}
        for npc in pairs(RW:CarriersOf(wid)) do who[#who + 1] = (npcs[npc] and npcs[npc].name) or (RW:Log()[npc] or {}).name or ("#" .. npc) end
        table.sort(who)
        AetherGuide.Out(("  %s: %s"):format(type(name) == "string" and name or ("item " .. wid),
            #who > 0 and table.concat(who, ", ", 1, math.min(5, #who)) or L["no rare known to drop it yet"]))
    end
    if not any then Say(L["shift-click an item after /ag want to mark it. You'll be told when a rare that drops it is near."]) end
end, L["mark a drop you want (/ag want <item>); alone, lists your wanted drops"])
