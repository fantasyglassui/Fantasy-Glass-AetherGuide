-- A grant applies only to one purpose and audience in this session.
-- Saved preferences can restrict it further. They cannot create a grant.
--
-- 11.0: where grants come from. Each sharing feature below names the setting
-- that turns it on, its message kinds and the channels it uses. Turning that
-- setting on in this session (the settings page, its slash command, the
-- checklist button, or setting it on again when it already shows on) is the
-- local choice that grants the feature's kinds for your current group and
-- guild. A value that was only loaded from your saves at login grants nothing:
-- /ag sharing lists what is waiting, and /ag sharing confirm (or turning the
-- setting on again) confirms it for this session. A sharing action you start
-- yourself (sending a step, a route, /ag mentor <name>) grants just that send.
-- Grants are re-issued for the new group after GROUP_ROSTER_UPDATE (queued
-- messages for the old group are dropped), and turning a feature off removes them.
local E = AetherGuide
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local policy, grants, forgetOnly = {}, {}, {}
E.SharingConsent = policy
local supported = {PARTY=true,RAID=true,INSTANCE_CHAT=true,GUILD=true,WHISPER=true}
local GROUP = {"PARTY","RAID","INSTANCE_CHAT"}
local chosen = {}    -- [feature id] = { guild = name, inGuild = bool, targets = { [name] = true } }
local actions = {}   -- [grant key] = channel (or "KEEP"), sends the player started
local closing = {}   -- [grant key] = { kind, channel, target } until its last queued message is out

local function key(kind,channel,target)
    if not supported[channel] or type(kind)~="string" or not kind:match("^%w+$") then return end
    if channel=="WHISPER" then
        if type(target)~="string" or target=="" then return end
    elseif target~=nil then return end
    return kind.."/"..channel.."/"..(target or "")
end

function policy:Check(kind,channel,target,payload)
    if not E.saveBlocked and kind=="GA" and type(payload)=="string" and payload:match("^2%^[JBNDZ]%^") then
        local p=E.ConnectedTrip and E.ConnectedTrip.partner
        if p and p.Ticket and channel=="PARTY" and target==nil then return p:Ticket(payload) end
        return
    end
    local k=key(kind,channel,target)
    if k and not E.saveBlocked then
        -- After sharing is turned off, its one forget request keeps the grant it had.
        if not grants[k] and kind=="GA" and type(payload)=="string" and payload:match("^2%^U%^%x+z%x+%^$") then return forgetOnly[k] end
        return grants[k]
    end
end

-- Called only after a local choice (Choose, Act and Reach below use the same grants).
function policy:Set(kind,channel,target,allow)
    local k=key(kind,channel,target)
    if not k or E.saveBlocked then return false end
    -- Distinct token per grant so re-enabling never revives an old queued send.
    actions[k]=allow==true and channel or nil
    if allow~=true then grants[k]=nil end
    policy.Sync()
    return true
end

---------------------------------------------------------------------------
-- Features: what each one sends, and the setting that turns it on
---------------------------------------------------------------------------
-- on: how the setting reads as on. "true": exactly true; "set": any true
-- value; "notfalse": anything but false (default-on settings); "notoff":
-- anything but "off" or false (a choice setting).
-- group / guild: the channels used. whisper: names are added with Reach.
policy.FEATURES = {
    dungeonSync    = { setting="dungeonGroupSync",    on="true",     kinds={"WK","WQ","WH"}, group=true },
    dungeonPrep    = { setting="groupPrepShare",      on="true",     kinds={"WP"}, group=true },
    duoSync        = { setting="duoSyncShare",        on="notoff",   kinds={"DY","DG"}, group=true },
    partySteps     = { setting="partySteps",          on="notfalse", kinds={"S","H","DG"}, group=true },
    partyQuests    = { setting="partyQuestShare",     on="notfalse", kinds={"Q","A"}, group=true },
    partyLoot      = { setting="partyLootShare",      on="set",      kinds={"PL"}, group=true },
    groupShop      = { setting="duoSyncShop",         on="true",     kinds={"DB"}, group=true },
    groupAdventure = { setting="groupAdventureShare", on="true",     kinds={"GA","GL"}, group=true },
    guildBoard     = { setting="guildBoard",          on="set",      kinds={"GB","GBQ"}, guild=true },
    rareWatch      = { setting="guildRares",          on="set",      kinds={"RW"}, guild=true },
    speedTimes     = { setting="speedTimer",          on="true",     kinds={"DT"}, guild=true },
    versionFriends = { setting="friendVersions",      on="notfalse", kinds={"V"}, group=true, guild=true, whisper=true },
    guildEvents    = { setting="guildEvents",         on="set",      kinds={"GE","GEC","GEQ"}, guild=true },
    lootCouncil    = { setting="lootCouncil",         on="notfalse", kinds={"LW","LWQ","LA"}, guild=true },
    guildPushes    = { setting="guildPushes",         on="set",      kinds={"GW"}, guild=true },
    raidSignups    = { setting="raidSignups",         on="set",      kinds={"GU","GUR","GUQ"}, guild=true },
    stepTips       = { setting="stepTips",            on="set",      kinds={"TP","TPQ"}, group=true, guild=true },
    guildRace      = { setting="guildRace",           on="set",      kinds={"GT","GTQ"}, guild=true },
}
local bySetting = {}
for id, f in pairs(policy.FEATURES) do
    bySetting[f.setting] = bySetting[f.setting] or {}
    table.insert(bySetting[f.setting], id)
end

local override       -- { key, value } while a setting is being changed

local function Read(k)
    if override and override.key == k then return override.value end
    return E:GetSetting(k)
end
local function SettingOn(f)
    local v = Read(f.setting)
    if f.on == "true" then return v == true end
    if f.on == "notfalse" then return v ~= false end
    if f.on == "notoff" then return v ~= false and v ~= "off" end
    return v ~= nil and v ~= false
end
local function Guild()
    local inGuild = IsInGuild and E.Plain(IsInGuild()) and true or false
    local name = inGuild and GetGuildInfo and E.Plain((GetGuildInfo("player"))) or nil
    return type(name) == "string" and name or nil, inGuild
end
-- The guild the choice was made for is still the one you're in.
local function SameGuild(c)
    local name, inGuild = Guild()
    if not inGuild then return false end
    if c.guild == nil and c.inGuild and name then c.guild = name end -- guild info came in after the choice
    return c.guild == name and (c.inGuild or c.guild ~= nil)
end

-- Whether the feature is on and was chosen in this session.
function policy:Chosen(id)
    local f, c = self.FEATURES[id], chosen[id]
    return f ~= nil and c ~= nil and SettingOn(f)
end
-- On in the settings (saved or chosen) but not chosen in this session.
function policy:Waiting()
    local out = {}
    for id, f in pairs(self.FEATURES) do
        if SettingOn(f) and not chosen[id] then out[#out + 1] = id end
    end
    table.sort(out)
    return out
end

-- Bring the grants in line with the choices. fresh: channels whose audience
-- changed; their grants get new tokens so queued sends for the old audience
-- are dropped.
local function Sync(fresh)
    if E.saveBlocked then return end
    local want = {}
    for id, c in pairs(chosen) do
        local f = policy.FEATURES[id]
        if f and SettingOn(f) then
            local guildOK = f.guild and SameGuild(c)
            for _, kind in ipairs(f.kinds) do
                if f.group then for _, ch in ipairs(GROUP) do want[key(kind, ch)] = ch end end
                if guildOK then want[key(kind, "GUILD")] = "GUILD" end
                if f.whisper then
                    for name in pairs(c.targets) do
                        local k = key(kind, "WHISPER", name)
                        if k then want[k] = "WHISPER" end
                    end
                end
            end
        end
    end
    for k, ch in pairs(actions) do want[k] = ch == "KEEP" and "WHISPER" or ch end
    for k, c in pairs(closing) do want[k] = want[k] or c[2] end
    for k, token in pairs(grants) do
        if not want[k] then
            if k:match("^GA/") then forgetOnly[k] = token end
            grants[k] = nil
        end
    end
    for k, ch in pairs(want) do
        if not grants[k] or (fresh and fresh[ch]) then grants[k] = {}; forgetOnly[k] = nil end
    end
end
policy.Sync = function() Sync() end

-- A local choice in this session: on grants the feature's kinds for your
-- current group and guild, off removes them.
function policy:Choose(id, on)
    local f = self.FEATURES[id]
    if not f or E.saveBlocked then return false end
    if on == false or not SettingOn(f) then
        chosen[id] = nil
    else
        -- A new choice is made for the guild you're in now.
        local name, inGuild = Guild()
        local c = chosen[id] or { targets = {} }
        c.guild, c.inGuild = name, inGuild
        chosen[id] = c
    end
    Sync()
    return chosen[id] ~= nil
end

-- Run the setting's onChange as turning it on does (a feature's first hello).
function policy:Kick(id)
    local f = self.FEATURES[id]
    if not f then return end
    for _, def in ipairs(E.settingDefs or {}) do
        if def.key == f.setting and def.onChange then
            local ok, err = pcall(def.onChange, E:GetSetting(f.setting))
            if not ok and E.ReportError then E:ReportError("setting " .. f.setting, err) end
        end
    end
end

-- /ag sharing confirm: every sharing setting that shows on is chosen now.
function policy:ConfirmAll()
    local list = self:Waiting()
    for _, id in ipairs(list) do self:Choose(id, true) end
    for _, id in ipairs(list) do if chosen[id] then self:Kick(id) end end
    return list
end

-- A feature chosen this session may whisper this player (a friend it tells
-- its version to). Returns whether it may.
function policy:Reach(id, target)
    local c = chosen[id]
    if not self:Chosen(id) or not self.FEATURES[id].whisper or not key("X", "WHISPER", target) then return false end
    if not c.targets[target] then
        local n = 0
        for _ in pairs(c.targets) do n = n + 1 end
        if n >= 200 then return false end
        c.targets[target] = true
        Sync()
    end
    return true
end

-- A send the player started (a click or a command): grants these kinds on
-- this channel until the group changes. keep: until Withdraw or logout
-- instead (a whisper to a friend you named, who needn't be in your group).
function policy:Act(kinds, channel, target, keep)
    if E.saveBlocked then return false end
    if type(kinds) == "string" then kinds = { kinds } end
    local any = false
    for _, kind in ipairs(kinds or {}) do
        local k = key(kind, channel, target)
        if k then actions[k] = keep and "KEEP" or channel; closing[k] = nil; any = true end
    end
    Sync()
    return any
end
-- drain: a message already queued under the grant (a last "stopped"
-- message) still goes out; the grant goes once it has.
function policy:Withdraw(kinds, channel, target, drain)
    if type(kinds) == "string" then kinds = { kinds } end
    local C = E.Comms
    for _, kind in ipairs(kinds or {}) do
        local k = key(kind, channel, target)
        if k and actions[k] then
            if drain and C and C.Queued and C:Queued(kind, channel, target) then closing[k] = { kind, channel, target } end
            actions[k] = nil
        end
    end
    Sync()
end
function policy:Drained()
    if not next(closing) then return end
    local C = E.Comms
    for k, c in pairs(closing) do
        if not (C and C.Queued and C:Queued(c[1], c[2], c[3])) then closing[k] = nil end
    end
    Sync()
end

---------------------------------------------------------------------------
-- Setting changes
---------------------------------------------------------------------------
-- A change made with the third argument (undo, workspaces, focus and Lite
-- mode putting values back) or inside NotAChoice (imported text, rollback
-- points) is not a new choice: it can turn sharing off, never on.
-- Everything else is the player's own change in this session.
local base = E.SetSetting
local notChoice = 0
-- fn sets values that are not the player's choice (imported text, a saved
-- rollback point): they can turn sharing off, never on. Errors pass through.
function policy:NotAChoice(fn, ...)
    notChoice = notChoice + 1
    local r = { pcall(fn, ...) }
    notChoice = notChoice - 1
    if not r[1] then error(r[2], 0) end
    return unpack(r, 2)
end
function E:SetSetting(k, value, restoring)
    restoring = restoring or notChoice > 0
    local resolved = type(k) == "string" and ((self.MERGED_SETTINGS and self.MERGED_SETTINGS[k]) or k) or k
    local ids = bySetting[resolved]
    if not ids or self.saveBlocked then return base(self, k, value, restoring) end
    local before = {}
    for _, id in ipairs(ids) do before[id] = chosen[id] end
    if not restoring then
        -- Grant before the setting's own onChange runs: it sends the first hello.
        override = { key = resolved, value = value }
        local ok = pcall(function() for _, id in ipairs(ids) do policy:Choose(id, true) end end)
        override = nil
        if not ok then for _, id in ipairs(ids) do chosen[id] = before[id] end end
    end
    local same = AetherGuideDB ~= nil and AetherGuideDB[resolved] == value
    local saved = base(self, k, value, restoring)
    if saved == false then for _, id in ipairs(ids) do chosen[id] = before[id] end end
    for _, id in ipairs(ids) do
        if not SettingOn(policy.FEATURES[id]) then chosen[id] = nil end
    end
    Sync()
    -- Set on again while it already showed on: a confirmation. The setting's
    -- own onChange didn't run, so start the feature as turning it on would.
    if saved ~= false and same then
        for _, id in ipairs(ids) do if chosen[id] and not before[id] then policy:Kick(id) end end
    end
    return saved
end

---------------------------------------------------------------------------
-- A send refused for want of a choice: say once how to confirm.
---------------------------------------------------------------------------
local told = false
function policy:Refused(kind, channel)
    if told or E.saveBlocked or not supported[channel] then return end
    for id, f in pairs(self.FEATURES) do
        if not chosen[id] and SettingOn(f) then
            for _, k in ipairs(f.kinds) do
                if k == kind then
                    told = true
                    if E.Print then
                        pcall(E.Print, E, L["Sharing from your saved settings waits for you this session. /ag sharing confirm turns it on, or turn the setting on again."])
                    end
                    return true
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Audience changes
---------------------------------------------------------------------------
local function rosterChanged()
    forgetOnly = {}
    for k, ch in pairs(actions) do if ch ~= "KEEP" and ch ~= "GUILD" then actions[k] = nil end end
    Sync({ PARTY = true, RAID = true, INSTANCE_CHAT = true })
end
local function guildChanged()
    for k, ch in pairs(actions) do if ch == "GUILD" then actions[k] = nil end end
    Sync({ GUILD = true })
end
local function clear() grants, chosen, actions, closing, forgetOnly, told = {}, {}, {}, {}, {}, false end
E:OnGameEvent("GROUP_ROSTER_UPDATE","sharing consent",rosterChanged)
E:OnGameEvent("PLAYER_GUILD_UPDATE","sharing consent",guildChanged)
E:OnGameEvent("PLAYER_LOGOUT","sharing consent",clear)

---------------------------------------------------------------------------
-- /ag sharing
---------------------------------------------------------------------------
local function Label(id)
    local f = policy.FEATURES[id]
    local def = E.GetSettingDef and E:GetSettingDef(f.setting)
    return def and def.label and L[def.label] or f.setting
end
if E.RegisterSlash then
    E:RegisterSlash("sharing", function(rest)
        local word = tostring(rest or ""):lower():match("^%s*(%S*)")
        local say = function(t) if E.Print then E:Print(t) end end
        if word == "confirm" then
            local list = policy:ConfirmAll()
            if #list == 0 then return say(L["Nothing is waiting: sharing that shows on is already on for this session."]) end
            local names = {}
            for _, id in ipairs(list) do names[#names + 1] = Label(id) end
            return say((L["Sharing on for this session: %s."]):format(table.concat(names, ", ")))
        end
        local waiting = policy:Waiting()
        if #waiting == 0 then return say(L["Nothing is waiting: sharing that shows on is already on for this session."]) end
        say(L["These show on from your saved settings, but send nothing until you confirm them this session:"])
        for _, id in ipairs(waiting) do AetherGuide.Out("  " .. Label(id)) end
        say(L["/ag sharing confirm turns them on, or turn each one on again in the settings."])
    end, L["sharing settings waiting for you this session (/ag sharing confirm turns them on)"])
end
