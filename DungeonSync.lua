-- AetherGuide/DungeonSync.lua
-- 6.0 group guide sync (6054): in a dungeon, group members who use
-- AetherGuide share how far the run is, so everyone follows the same plan.
--   * Member reports are advisory. Only local observations change a run.
--   * Dungeon quests: who has which of the dungeon's quests, so the
--     checklist (/ag checklist) says who else needs each one.
--   * The step: with "Follow the group leader" on (Together.lua) your
--     walkthrough step follows the leader's; /ag sendstep sends yours.
--     /ag groupsync           who shares and how far they are
--     /ag groupsync now       share yours again now
--     /ag groupsync follow    turn following the group leader on or off
-- Messages (Comms.lua, the add-on's own prefix, the group channel only),
-- each kind at most once every few seconds:
--   WH:1^instanceId                     "say how far you are"
--   WK:1^instanceId^1,3,4               bosses down (walkthrough order)
--   WQ:1^instanceId^qid:state,...       0 not taken, 1 in the log, 2 ready, 3 done
-- Only messages from people in your group, inside the same dungeon, count.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E or not E.Comms then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Comms = E.Comms

local DS = {}
E.DungeonSync = DS

DS.GAP = 5            -- seconds between messages of one kind
DS.QUEST_GAP = 15     -- seconds between quest lists
DS.EXPIRE = 15 * 60   -- forget a member quiet this long
DS.MAX_QUESTS = 20
DS.members = {}       -- [name] = { iid, kills = { [i] = true }, quests = { [q] = state }, at }

E:RegisterSetting({
    -- Off until the player turns it on (6.0 #10); a value saved by an older
    -- version, when it was on by default, goes back to off once (Registry.lua,
    -- OPT_IN_SETTINGS).
    key = "dungeonGroupSync", section = "party", default = false,
    label = L["Share dungeon progress with your group"],
    tooltip = L["In a dungeon, share the bosses killed and the dungeon's quests you have with group members who use AetherGuide, so everyone's boss list and checklist match. Off until you turn it on: nothing is sent or taken in."],
    onChange = function(on) DS:ForgetReports(); if on then DS:Hello() end end,
})

local function On() return E:GetSetting("dungeonGroupSync") == true end
DS.On = On
local function Now() return (GetTime and GetTime()) or os.time() end
local function Say(text) E:Print(text) end

local STATE_CODE = { take = 0, log = 1, ready = 2, done = 3 }
DS.STATE_CODE = STATE_CODE

---------------------------------------------------------------------------
-- Messages (pure)
---------------------------------------------------------------------------
function DS.EncodeKills(iid, killed, count)
    local list = {}
    for i = 1, count or 0 do if killed[i] == true then list[#list + 1] = tostring(i) end end
    return ("1^%d^%s"):format(iid, table.concat(list, ","))
end

-- iid, { [i] = true } or nil. max: the roster size; others are dropped.
function DS.DecodeKills(payload, max)
    local v, iid, list = tostring(payload or ""):match("^(%d+)%^(%d+)%^([%d,]*)$")
    if v ~= "1" then return nil end
    local out = {}
    for n in list:gmatch("%d+") do
        n = tonumber(n)
        if n and n >= 1 and (not max or n <= max) then out[n] = true end
    end
    return tonumber(iid), out
end

-- quests: { { questId, state } } with states from the checklist.
function DS.EncodeQuests(iid, quests)
    local parts = {}
    for _, q in ipairs(quests or {}) do
        local code = STATE_CODE[q.state]
        if code and #parts < DS.MAX_QUESTS then parts[#parts + 1] = ("%d:%d"):format(q.questId, code) end
    end
    return ("1^%d^%s"):format(iid, table.concat(parts, ","))
end

function DS.DecodeQuests(payload)
    local v, iid, list = tostring(payload or ""):match("^(%d+)%^(%d+)%^([%d:,]*)$")
    if v ~= "1" then return nil end
    local out, n = {}, 0
    for q, s in list:gmatch("(%d+):(%d)") do
        q, s = tonumber(q), tonumber(s)
        if q and q > 0 and s and s <= 3 and n < DS.MAX_QUESTS then out[q] = s; n = n + 1 end
    end
    return tonumber(iid), out
end

---------------------------------------------------------------------------
-- Where we are
---------------------------------------------------------------------------
-- The walkthrough of the dungeon you're in: guide, instance ID.
function DS:Here()
    local WT = E.Walkthrough
    if not WT then return nil end
    local inside, iid, map = WT:CurrentInstance()
    if not inside then return nil end
    local g = WT:FindFor(iid, map)
    return g, tonumber(iid) or (g and tonumber(g.instanceId))
end

local function Channel() return On() and Comms:GroupChannel() or nil end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local lastSent = {}  -- [kind] = time
local lastQuests     -- the last quest list sent

local function CanSend(kind, gap)
    local t = Now()
    if lastSent[kind] and t - lastSent[kind] < (gap or DS.GAP) then return false end
    lastSent[kind] = t
    return true
end

function DS:SendKills(force)
    local ch = Channel()
    local g, iid = self:Here()
    if not (ch and g and iid) then return false end
    if not force and not CanSend("WK") then
        self.pendingKills = true
        return false
    end
    self.pendingKills = nil
    local WT = E.Walkthrough
    return Comms:Send("WK", DS.EncodeKills(iid, (WT:Killed(g)), #(g.bosses or {})), ch, nil, "dungeonKills")
end

function DS:SendQuests(force)
    local ch = Channel()
    local g, iid = self:Here()
    local DC = E.DungeonCompanion
    if not (ch and g and iid and DC) then return false end
    local ok, quests = pcall(DC.Quests, DC, g, false)
    if not ok then return false end
    local text = DS.EncodeQuests(iid, quests)
    if not force and text == lastQuests then return false end
    if not CanSend("WQ", force and DS.GAP or DS.QUEST_GAP) then
        self.pendingQuests = true
        return false
    end
    self.pendingQuests = nil
    local ok = Comms:Send("WQ", text, ch, nil, "dungeonQuests")
    if ok then lastQuests = text end
    return ok
end

function DS:Hello()
    local ch = Channel()
    local g, iid = self:Here()
    if not (ch and g and iid) then return false end
    if not CanSend("WH", 10) then return false end
    Comms:Send("WH", ("1^%d"):format(iid), ch, nil, "dungeonHello")
    self:SendKills(true)
    self:SendQuests(true)
    return true
end

---------------------------------------------------------------------------
-- Hearing
---------------------------------------------------------------------------
local function Member(sender, iid)
    local m = DS.members[sender]
    if not m or m.iid ~= iid then
        m = { iid = iid, kills = {}, quests = {} }
        DS.members[sender] = m
    end
    m.at = Now()
    return m
end

local function FromGroup(sender, channel)
    if channel ~= "PARTY" and channel ~= "INSTANCE_CHAT" and channel ~= "RAID" then return false end
    local Party = E.Party
    return Party == nil or Party:InGroup(sender) ~= nil
end

-- Version 1 has no run or variant identifier. Never promote it to a kill,
-- advance a guide, or rebroadcast it as personal evidence.
function DS:ForgetReports()
    self.members = {}
    self.pendingKills, self.pendingQuests = nil, nil
    lastQuests = nil
    E:FireEvent("TRIP_RUN_CHANGED")
end
function DS:HeardKills(payload, sender, channel)
    if not On() or not E.Party or not FromGroup(sender,channel) or type(payload)~="string"
        or #payload>240 or not payload:match("^1%^%d+%^[%d,]*$") then return {} end
    local g, here = self:Here()
    if not g then return {} end
    local iid, kills = DS.DecodeKills(payload, #(g.bosses or {}))
    if not iid or iid~=here or iid~=tonumber(g.instanceId) then return {} end
    local m=Member(sender,iid)
    if m.lastPacket==payload then return {} end
    local names={}
    for i in pairs(kills) do
        if not m.kills[i] then names[#names+1]=g.bosses[i].name or "?" end
    end
    m.kills,m.killsAt,m.guide,m.lastPacket=kills,Now(),g.id,payload
    E:FireEvent("TRIP_RUN_CHANGED")
    table.sort(names)
    if #names>0 then
        Say((L["%s shared the group's progress: %s down."]):format(sender,table.concat(names,", ")).."   /   Personal credit unchanged.")
    end
    return names
end
function DS:Reports(g)
    local out={}
    if not On() or not g or not E.Party then return out end
    local here,iid=self:Here()
    if not here or here.id~=g.id or tonumber(g.instanceId)~=iid then return out end
    self:Prune()
    local now=Now()
    for sender,m in pairs(self.members) do
        local age=m.killsAt and now-m.killsAt
        if age and age>=0 and age<self.EXPIRE and m.guide==g.id and m.iid==iid then
            for i in pairs(m.kills) do
                if g.bosses[i] then out[#out+1]={sender=sender,age=math.floor(age),index=i} end
            end
        end
    end
    table.sort(out,function(a,b)
        if a.index==b.index then return a.sender<b.sender end
        return a.index<b.index
    end)
    return out
end

function DS:HeardQuests(payload, sender, channel)
    if not On() or not FromGroup(sender, channel) then return false end
    local _, here = self:Here()
    local iid, quests = DS.DecodeQuests(payload)
    if not iid or iid ~= here then return false end
    Member(sender, iid).quests = quests
    return true
end

-- Registered with On as the opt-in: Comms neither sends these kinds nor
-- hands them to us while group sync is off.
Comms:Register("WK", function(payload, sender, channel) DS:HeardKills(payload, sender, channel) end, On)
Comms:Register("WQ", function(payload, sender, channel) DS:HeardQuests(payload, sender, channel) end, On)
Comms:Register("WH", function(payload, sender, channel)
    if not On() or not FromGroup(sender, channel) then return end
    local _, here = DS:Here()
    if tonumber(tostring(payload):match("^1%^(%d+)$")) ~= here then return end
    Member(sender, here)
    -- Answer a moment later so several hellos make one answer.
    if C_Timer and C_Timer.After then
        C_Timer.After(2, E:Guard("dungeon sync", function() DS:SendKills(); DS:SendQuests(true) end))
    else
        DS:SendKills(); DS:SendQuests(true)
    end
end, On)

---------------------------------------------------------------------------
-- What the group shares, for the checklist and the panel
---------------------------------------------------------------------------
function DS:Prune()
    local t = Now()
    local Party = E.Party
    local _, here = self:Here()
    for name, m in pairs(self.members) do
        if t - (m.at or 0) > DS.EXPIRE or (Party and not Party:InGroup(name)) or m.iid ~= here then self.members[name] = nil end
    end
end

-- Members who still need a quest (it's in their log, or they can take it). "Anna, Bo" or nil.
function DS:NeedsQuest(qid)
    if not On() then return nil end
    self:Prune()
    local names = {}
    for name, m in pairs(self.members) do
        local s = m.quests and m.quests[qid]
        if s == 1 or s == 0 then names[#names + 1] = name end
    end
    table.sort(names)
    return #names > 0 and table.concat(names, ", ") or nil
end

-- "Anna has 2 of them in her log" for the checklist line: members with
-- this dungeon's quests still to do. Pure on members.
function DS.NeedLine(members)
    local parts = {}
    for name, m in pairs(members or {}) do
        local n = 0
        for _, s in pairs(m.quests or {}) do if s == 1 then n = n + 1 end end
        if n > 0 then parts[#parts + 1] = (L["%s has %d"]):format(name, n) end
    end
    table.sort(parts)
    if #parts == 0 then return nil end
    return (L["group: %s"]):format(table.concat(parts, ", "))
end

function DS:GroupNeedLine()
    if not On() then return nil end
    self:Prune()
    return DS.NeedLine(self.members)
end

function DS:Count()
    if not On() then return 0 end
    self:Prune()
    local n = 0
    for _ in pairs(self.members) do n = n + 1 end
    return n
end

function DS:PanelLine()
    local n = On() and self:Count() or 0
    if n == 0 then return nil end
    return (L["Group sync: %d sharing"]):format(n)
end

---------------------------------------------------------------------------
-- When to send
---------------------------------------------------------------------------
E:RegisterCallback("WALKTHROUGH_BOSS_DOWN", function() DS:SendKills() end)

local function Entered()
    if not On() then return end
    if C_Timer and C_Timer.After then
        C_Timer.After(3, E:Guard("dungeon sync", function() DS:Hello() end))
    else
        DS:Hello()
    end
end
E:OnGameEvent("PLAYER_ENTERING_WORLD", "DungeonSync", function()
    DS:ForgetReports()
    Entered()
end)
E:OnGameEvent("GROUP_ROSTER_UPDATE", "DungeonSync", function() DS:ForgetReports(); if DS:Here() then Entered() end end)

local questsDirty = false
E:OnGameEvent("QUEST_LOG_UPDATE", "DungeonSync", function() questsDirty = true end)

-- What waited for its turn goes out now (a quiet task, every few seconds).
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("dungeonSync", 5, function()
        return On() and (questsDirty or DS.pendingKills or DS.pendingQuests) and Comms:GroupChannel() ~= nil
    end, function()
        if DS.pendingKills then DS:SendKills() end
        if questsDirty or DS.pendingQuests then
            questsDirty = false
            DS:SendQuests()
        end
    end)
end

---------------------------------------------------------------------------
-- /ag groupsync
---------------------------------------------------------------------------
E:RegisterSlash("groupsync", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "on" or word == "off" then
        E:SetSetting("dungeonGroupSync", word == "on")
        return Say(word == "on" and L["Group sync is on: bosses and dungeon quests are shared in dungeons."]
            or L["Group sync is off: nothing is sent or taken in."])
    end
    -- 7.0: /ag groupsync prep [send|on|off], the group's preparation (DungeonPrep.lua).
    if word == "prep" and E.DungeonPrep then
        return E.DungeonPrep:GroupCommand(tostring(rest or ""):match("^%s*%S+%s*(.-)%s*$"))
    end
    -- 8.3: the group adventure tools' words (GroupAdventure.lua and the files after it).
    local GA = E.GroupAdventure
    if GA and GA.Command and GA:Command(word, tostring(rest or ""):match("^%s*%S+%s*(.-)%s*$")) then return end
    if word == "follow" then
        local on = not E:GetSetting("followLeader")
        E:SetSetting("followLeader", on)
        return Say(on and L["Your step now follows the group leader's when you're on the same guide."]
            or L["Your step no longer follows the group leader."])
    end
    if word == "now" then
        if not On() then return Say(L["Group sync is off. /ag groupsync on turns it on."]) end
        if not DS:Here() then return Say(L["Group sync works inside a dungeon that has a walkthrough."]) end
        if not Comms:GroupChannel() then return Say(L["you're not in a group."]) end
        -- 11.0: asking to send now is the player's own choice (SharingConsent.lua).
        local SC = E.SharingConsent
        if SC and SC.Act then SC:Act({ "WK", "WQ" }, Comms:GroupChannel()) end
        DS:SendKills(true); DS:SendQuests(true)
        return Say(L["Your dungeon progress was sent to your group."])
    end
    Say(On() and L["Group sync is on. /ag groupsync off turns it off."] or L["Group sync is off. /ag groupsync on turns it on."])
    Say(E:GetSetting("followLeader") and L["Following the group leader's step: on (/ag groupsync follow)."]
        or L["Following the group leader's step: off (/ag groupsync follow)."])
    if GA then Say(L["Plans with your group: /ag groupsync share, plan, quests, objectives, offer, done, materials, collect, pins, draft, ready, snapshot, available, role, check, versions, revoke."]) end
    local g = DS:Here()
    if not g then return Say(L["Group sync works inside a dungeon that has a walkthrough."]) end
    DS:Prune()
    if not next(DS.members) then return Say(L["Nobody in your group has shared their progress here yet."]) end
    for name, m in pairs(DS.members) do
        local kills, quests = 0, 0
        for _ in pairs(m.kills or {}) do kills = kills + 1 end
        for _, s in pairs(m.quests or {}) do if s == 1 then quests = quests + 1 end end
        AetherGuide.Out("  " .. (L["%s: %d of %d bosses down, %d dungeon quests to do"]):format(name, kills, #(g.bosses or {}), quests))
    end
end, L["share bosses killed, dungeon quests and preparation with your group (/ag groupsync on||off||now||follow||prep)"])
