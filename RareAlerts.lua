-- AetherGuide/RareAlerts.lua
-- Rare spawn alerts across zones (4.5, with the Treasure and rare hunter
-- pack). Builds on RareWatch.lua's learned rare timers and guild sightings:
--  * a watch list of rares (/ag rarewatch add <name>, or target one); rares
--    that can drop something on your /ag want list are watched too;
--  * wherever you are, you're told once when a watched rare you've seen die
--    may be back (its learned "back as soon as" has passed), and when a guild
--    member sees a watched rare alive, with its zone and spot;
--  * /ag rarewatch lists them, soonest back first, with the zone; /ag
--    rarewatch <n> points the arrow at its last known spot.
-- Respawn times come only from sightings (yours and your guild's); the pack
-- gives each rare's name, zone and a spawn point (packData "rareSpawns").
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local RA = {}
Engine.RareAlerts = RA
RA.TICK = 60    -- seconds between timer checks

Engine:RegisterSetting({
    key = "rareSpawnAlerts", section = "quests",
    label = "Rare spawn alerts across zones",
    tooltip = "Wherever you are, say when a rare on your watch list may be back (learned from your own and your guild's sightings), or when a guild member sees one. /ag rarewatch adds rares.",
    default = true,
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function RW() return Engine.RareWatch end

function RA:DB()
    local d = RW() and RW():DB()
    if not d then return nil end
    d.watch = type(d.watch) == "table" and d.watch or {}
    d.alertedBack = type(d.alertedBack) == "table" and d.alertedBack or {}
    return d
end

function RA:Spawns()
    return Engine:PackData("rareSpawns")
end

local function Lower(s) return tostring(s or ""):lower() end

-- npc, name for a number, a name the pack or your sightings know, or nil.
function RA:Find(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local id = tonumber(text)
    local log = RW() and RW():Log() or {}
    if id then
        local s = self:Spawns()[id]
        return id, (s and s.name) or (log[id] and log[id].name) or ("#" .. id)
    end
    local want = Lower(text)
    for npc, s in pairs(self:Spawns()) do
        if Lower(s.name) == want then return npc, s.name end
    end
    for npc, e in pairs(log) do
        if Lower(e.name) == want then return npc, e.name end
    end
    local R = Engine.ReferenceWorld
    local npcs = R and R.Data and R:Data("npcs") or {}
    for npc, n in pairs(npcs) do
        if n.rare and Lower(n.name) == want then return npc, n.name end
    end
    return nil
end

-- The rare you're targeting, if it is one.
function RA:Target()
    if not (UnitExists and Plain(UnitExists("target"))) then return nil end
    local class = UnitClassification and Plain(UnitClassification("target"))
    if class ~= "rare" and class ~= "rareelite" then return nil end
    local guid = UnitGUID and Plain(UnitGUID("target"))
    local kind, _, _, _, _, id = strsplit("-", guid or "")
    if kind ~= "Creature" then return nil end
    return tonumber(id), UnitName and Plain(UnitName("target"))
end

function RA:Toggle(npc, name)
    local d = self:DB()
    if not d then return nil end
    if d.watch[npc] then d.watch[npc] = nil; return false end
    d.watch[npc] = name or true
    if next(self:Spawns()) == nil then Engine:WantPackData("rareSpawns", RW() and RW().PACK) end
    return true
end

-- Watched rares: your list, plus rares that carry a drop you want.
function RA:Watched()
    local out = {}
    local a=AetherGuideCharDB and AetherGuideCharDB.tripAtlas
    if type(a)=="table" and type(a.rare)=="number" and a.rare>0 and a.rare%1==0 then out[a.rare]=true end
    local d = self:DB()
    for npc, name in pairs(d and d.watch or {}) do out[tonumber(npc)] = type(name) == "string" and name or true end
    local rw = RW()
    if rw then
        for id in pairs(rw:Wanted()) do
            for npc in pairs(rw:CarriersOf(id)) do out[npc] = out[npc] or true end
        end
    end
    return out
end

function RA:NameOf(npc)
    local w = self:Watched()[npc]
    if type(w) == "string" then return w end
    local s = self:Spawns()[npc]
    local e = RW() and RW():Log()[npc]
    return (s and s.name) or (e and e.name) or ("#" .. npc)
end

-- Last known spot: your (or your guild's) last sighting, else the pack's spawn point.
function RA:Where(npc)
    local e = RW() and RW():Log()[npc]
    local r=e and e.report
    local social=Engine.ConnectedTrip and Engine.ConnectedTrip.social
    if type(r)=="table" and r.kind=="S" and type(r.map)=="number" and type(r.x)=="number" and type(r.y)=="number"
        and type(r.at)=="number" and r.at>(e.lastKill or 0) and r.at>(e.seen or 0)
        and Engine.Now()>=r.at and Engine.Now()-r.at<=600 and Engine:GetSetting("guildRares")
        and Engine:GetSetting("mapSecrets")~=false and (not social or r.guild and social.Guild()==r.guild) then
        return r.map,r.x,r.y
    end
    if e and e.map then return e.map, e.x, e.y end
    local s = self:Spawns()[npc]
    if s and s.map then return s.map, s.x, s.y end
end

function RA:ZoneName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return (info and info.name) or L["an unknown zone"]
end

-- { npc, name, zone, text, at } for each watched rare, soonest back first.
function RA:List(now)
    now = now or Engine.Now()
    local out = {}
    local rw = RW()
    for npc in pairs(self:Watched()) do
        local e = rw and rw:Log()[npc]
        local est = rw and rw:Estimate(e)
        local text = rw and rw:TimerText(e, now)
        if not text then
            text = (e and e.seen) and (L["seen alive %s ago"]):format(Engine.Ago(now - e.seen))
                or L["no respawn learned yet"]
        end
        out[#out + 1] = { npc = npc, name = self:NameOf(npc), zone = self:ZoneName((self:Where(npc))), text = text,
                          at = est and est.back or math.huge }
    end
    table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end; return a.npc < b.npc end)
    return out
end

---------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------
local function Shout(text)
    Say(text)
    if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
        RaidNotice_AddMessage(RaidWarningFrame, text, ChatTypeInfo["RAID_WARNING"])
    end
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
end

-- Watched rares whose learned respawn has passed since their last kill: told
-- once per kill. Returns how many alerts were given.
function RA:CheckTimers(now)
    if not Engine:GetSetting("rareSpawnAlerts") then return 0 end
    local rw, d = RW(), self:DB()
    if not (rw and d) then return 0 end
    now = now or Engine.Now()
    local n = 0
    for npc in pairs(self:Watched()) do
        local e = rw:Log()[npc]
        local est = rw:Estimate(e)
        if est and est.back <= now and not (e.seen and e.seen > e.lastKill) and d.alertedBack[npc] ~= e.lastKill then
            d.alertedBack[npc] = e.lastKill
            Shout((L["%s may be up again in %s (learned from past kills)."]):format(self:NameOf(npc),
                self:ZoneName((self:Where(npc)))))
            n = n + 1
        end
    end
    return n
end

-- A guild member saw a rare alive. RareWatch already warns for wanted drops.
RA.HEARD_EVERY = 300 -- seconds between guild alerts for one rare
local heardAt = {}
function RA:Heard(npc, name, from, where, now)
    if not Engine:GetSetting("rareSpawnAlerts") or not self:Watched()[npc] then return false end
    local rw = RW()
    if rw and Engine:GetSetting("wantedDrops") and #rw:WantedFrom(npc) > 0 then return false end
    -- A raid warning and a sound: once per rare every few minutes, however
    -- many guildmates see it (or one sends it again and again).
    now = now or Engine.Now()
    if heardAt[npc] and now - heardAt[npc] < self.HEARD_EVERY then return false end
    heardAt[npc] = now
    name = name and tostring(name):gsub("[%c|]", " "):sub(1, 60) or self:NameOf(npc)
    local zone = self:ZoneName(where and where.map)
    if where and where.x and where.y then
        Shout((L["%s is up in %s at %.0f, %.0f (seen by %s)."]):format(name, zone, where.x, where.y, from or "?"))
    else
        Shout((L["%s is up in %s (seen by %s)."]):format(name, zone, from or "?"))
    end
    return true
end

if RW() then
    local base = RW().Heard
    function Engine.RareWatch:Heard(payload, sender, channel)
        local npc,r=base(self,payload,sender,channel)
        if r and r.kind=="S" and Engine:GetSetting("mapSecrets")~=false then
            RA:Heard(npc,r.name~="" and r.name or nil,sender,r.map and r or nil)
        end
    end
    -- RareWatch's Comms handler calls RW:Heard by name, so guild messages come through here.
end

local events = AetherGuide:EventFrame("RareAlerts")
AetherGuide.SafeRegister(events, "PLAYER_LOGIN")
events:SetScript("OnEvent", Engine:Guard("rare spawn alerts", function()
    local d = RA:DB()
    if d and next(d.watch) ~= nil and RW() then Engine:WantPackData("rareSpawns", RW().PACK) end
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(RA.TICK, Engine:Guard("rare spawn alerts", function() RA:CheckTimers() end))
    end
end))

---------------------------------------------------------------------------
-- /ag rarewatch
---------------------------------------------------------------------------
Engine:RegisterSlash("rarewatch", function(rest)
    rest = tostring(rest or "")
    local verb, arg = rest:match("^%s*(%a+)%s*(.-)%s*$")
    verb = Lower(verb)
    if RW() then Engine:WantPackData("rareSpawns", RW().PACK) end
    if verb == "add" or verb == "remove" then
        local npc, name
        if arg ~= "" then npc, name = RA:Find(arg) else npc, name = RA:Target() end
        if not npc then
            return Say((L["no rare called %s known. Target it, or use a name from the Treasure and rare hunter pack's rare lists."]):format(arg ~= "" and arg or "?"))
        end
        local d = RA:DB()
        local watched = d and d.watch[npc] ~= nil
        if verb == "add" and not watched then RA:Toggle(npc, name); watched = true
        elseif verb == "remove" and watched then RA:Toggle(npc, name); watched = false end
        if watched then
            return Say((L["%s is on your rare watch list. You'll be told when it may be back or a guild member sees it."]):format(name))
        end
        return Say((L["%s is no longer on your rare watch list."]):format(name))
    end
    local list = RA:List()
    local n = tonumber(rest:match("%d+"))
    if n then
        local r = list[n]
        if not r then return Say(L["no rare with that number. Type /ag rarewatch to see the list."]) end
        local map, x, y = RA:Where(r.npc)
        if not (map and x and y) then return Say(L["no rare with that number. Type /ag rarewatch to see the list."]) end
        Engine:SetWaypoint({ action = "TRAVEL", zoneMapId = map, x = x, y = y, note = r.name }, true)
        return Say((L["pointing at %s's last known spot."]):format(r.name))
    end
    if #list == 0 then
        return Say(L["your rare watch list is empty. /ag rarewatch add <name> (or target a rare and type /ag rarewatch add)."])
    end
    Say(L["rares you watch (soonest back first):"])
    for i = 1, math.min(15, #list) do
        local r = list[i]
        AetherGuide.Out(("  %d. %s (%s): %s"):format(i, r.name, r.zone, r.text))
    end
end, L["add, remove or list rares to be alerted about in any zone; /ag rarewatch <n> points the way"])
