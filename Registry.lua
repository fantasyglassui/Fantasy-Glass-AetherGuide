-- AetherGuide/Registry.lua
local ADDON_NAME, NS = ...

AetherGuide = AetherGuide or {}
if debugprofilestop then
    local ok,ms=pcall(debugprofilestop)
    if ok and type(ms)=="number" then AetherGuide.coreStartedAt=ms end
end

-- Register a game event only if this client has it. Forever runs a newer
-- client than classic, so some classic events are gone (LEARNED_SPELL_IN_TAB),
-- and registering a missing one is an error. Every RegisterEvent in the
-- add-on goes through here (tests/check.sh rejects a direct call).
-- Events add-ons may no longer listen to on this client. With secret values
-- (issecretvalue) the combat log is closed to add-ons: asking for it is a
-- forbidden action the game reports against AetherGuide.
AetherGuide.CLOSED_EVENTS = { COMBAT_LOG_EVENT_UNFILTERED = true, COMBAT_LOG_EVENT = true }
function AetherGuide.EventClosed(event)
    return issecretvalue ~= nil and AetherGuide.CLOSED_EVENTS[event] == true
end

function AetherGuide.SafeRegister(frame, event, ...)
    if not frame or type(event) ~= "string" then return false end
    if AetherGuide.EventClosed(event) then return false end
    local v = C_EventUtils and C_EventUtils.IsEventValid
    if v then
        local okv, valid = pcall(v, event)
        if okv and valid == false then return false end
    end
    local ok, res = pcall(frame.RegisterEvent, frame, event, ...)
    return ok and res ~= false
end

-- The same for an event about given units only ("player"...). Without
-- RegisterUnitEvent nothing is registered (a handler may count on the unit).
function AetherGuide.SafeRegisterUnit(frame, event, ...)
    if not frame or type(event) ~= "string" or not frame.RegisterUnitEvent then return false end
    if AetherGuide.EventClosed(event) then return false end
    local v = C_EventUtils and C_EventUtils.IsEventValid
    if v then
        local okv, valid = pcall(v, event)
        if okv and valid == false then return false end
    end
    local ok, res = pcall(frame.RegisterUnitEvent, frame, event, ...)
    return ok and res ~= false
end
-- Translations (Locales.lua fills this in; without it every string stays English).
AetherGuide.L = AetherGuide.L or setmetatable({}, { __index = function(_, k) return k end })
AetherGuide.API_VERSION = 1
-- Every chat line AetherGuide prints goes through here, so the chat switch
-- (QuietChat.lua) can hold back its tips without touching the game's own
-- print handler: replacing that handler made every Blizzard print run our
-- code, and the game then treated Blizzard's own code as tainted.
function AetherGuide.Out(...)
    local Q = AetherGuide.QuietChat
    if Q and Q.Holding and Q:Holding() then return end
    if print then return print(...) end
end
-- Engine version as a number (1.16.2 = 11602), so route packs can check it.
-- PRODUCT_VERSION is the release (major.minor.patch) and ENGINE_VERSION the
-- same as a number; both change together (tools/version_check.py). The exact
-- build a player has installed (a test build: 8.0.0-test13) is what the
-- packager writes into the TOC: AetherGuide:BuildId() (Foundation.lua).
AetherGuide.ENGINE_VERSION = 110000
AetherGuide.PRODUCT_VERSION = "11.0.0"
AetherGuide.FOUNDATION_PREVIEW = false -- 11.0.0: updating players see What's new (the preview builds kept it quiet)
AetherGuide.ROUTE_SCHEMA_VERSION = 2
AetherGuide.SAVE_SCHEMA_VERSION = 2
AetherGuide.registryRevision = 0
AetherGuide.dataRevision = 0 -- goes up when on-demand reference data loads
AetherGuide.DISCORD = "https://discord.gg/qeSMwQWyPR"

---------------------------------------------------------------------------
-- Errors: each place that fails is reported to WoW's error handler once, with
-- a one-time chat line, and the rest of AetherGuide keeps running. The last few
-- go into /ag bug.
---------------------------------------------------------------------------
AetherGuide.errorLog = {}
local reportedOnce = {}
local toldPlayer = false

-- Resolve legacy inline colour codes through the theme without changing locale keys.
function AetherGuide:ThemeText(value)
    if type(value) ~= "string" or not self.Palette then return value end
    return (value:gsub("|cff(%x%x%x%x%x%x)", function(hex)
        local role=self.Palette.legacy and self.Palette.legacy[hex:lower()]
        return "|cff"..(role and self.Palette[role] or hex)
    end))
end

function AetherGuide:ReportError(where, err)
    local msg = tostring(err)
    local log = self.errorLog
    local last = log[#log]
    if last and last.where == where and last.msg == msg then
        last.count = last.count + 1
    else
        log[#log + 1] = { where = where, msg = msg, count = 1, time = time and time() or 0 }
        if #log > 5 then table.remove(log, 1) end
    end
    if reportedOnce[where] then return end
    reportedOnce[where] = true
    if geterrorhandler then geterrorhandler()(("AetherGuide (%s): %s"):format(where, msg)) end
    if not toldPlayer and print then
        toldPlayer = true
        -- Says where (in plain words when we know the part) and what to do.
        local part = self.ErrorPlace and self.ErrorPlace(where) or nil
        local msg = part and self:ThemeText("|cff66d9ffAetherGuide|r " .. (AetherGuide.L["hit a problem with %s but is still running. Type |cffffd966/ag bug|r to copy a report to send us (on Discord: /ag discord)."]):format(part))
            or self:ThemeText("|cff66d9ffAetherGuide|r " .. AetherGuide.L["hit a problem but is still running. Type |cffffd966/ag bug|r to copy a report to send us (on Discord: /ag discord)."])
        if self.QuietChat then self.QuietChat:Say(msg) else print(msg) end
    end
end

-- The last few parts of AetherGuide that ran, and when (for the blocked-action
-- report: the game tells us something was blocked, not which of our parts
-- left the taint behind). Fixed tables, so noting a run makes no garbage.
local recentWho, recentAt, recentN = {}, {}, 0
AetherGuide.RECENT_KEEP = 16
function AetherGuide.NoteRun(who)
    recentN = recentN % AetherGuide.RECENT_KEEP + 1
    recentWho[recentN] = who
    recentAt[recentN] = GetTime and GetTime() or 0
end
-- Names that ran in the last `seconds`, newest first, each once.
function AetherGuide.RecentRuns(seconds, max)
    local now, out, seen = GetTime and GetTime() or 0, {}, {}
    for k = 0, AetherGuide.RECENT_KEEP - 1 do
        local i = (recentN - k - 1) % AetherGuide.RECENT_KEEP + 1
        local who, at = recentWho[i], recentAt[i]
        if who == nil or now - (at or 0) > (seconds or 2) then break end
        who = tostring(who)
        if not seen[who] then seen[who] = true; out[#out + 1] = who end
        if max and #out >= max then break end
    end
    return out
end

-- Wrap a function so an error in it is reported (once) instead of repeating.
function AetherGuide:Guard(where, fn)
    return function(...)
        if AetherGuide.saveBlocked then return end
        AetherGuide.NoteRun(where)
        local ok, err = pcall(fn, ...)
        if not ok then AetherGuide:ReportError(where, err) end
        return ok
    end
end

local registeredGuides = {}
local listeners = {}

local serial,depth=0,0
-- Listener arrays are immutable while being delivered. Registration changes
-- take effect on the next publication, including after a failed module load.
function AetherGuide:RegisterCallback(event,fn,owner)
    assert(type(event)=="string" and type(fn)=="function","invalid callback")
    local list= listeners[event] or {}
    local copy={}
    for i,h in ipairs(list) do
        if h.fn==fn and (not owner or owner==h.owner) then return h.token end
        copy[i]=h
    end
    serial=serial+1
    local h={fn=fn,owner=owner or ("listener"..serial),token={}}
    copy[#copy+1]=h
    listeners[event]=copy
    return h.token
end

function AetherGuide:UnregisterCallback(event,token)
    local list=listeners[event]
    if not list then return false end
    local copy={}
    for _,h in ipairs(list) do
        if h.token~=token and h.fn~=token then copy[#copy+1]=h end
    end
    if #copy==#list then return false end
    listeners[event]=#copy>0 and copy or nil
    return true
end

function AetherGuide:ListenerCount(event)
    if event then return #(listeners[event] or {}) end
    local n=0
    for _,items in pairs(listeners) do n=n+#items end
    return n
end

-- Use the same boundary for registry callbacks and game-event subscribers.
-- An error in the reporter must not prevent delivery to the next owner.
function AetherGuide:Deliver(owner,fn,...)
    if self.disabledFeatures and self.disabledFeatures[owner] then return end
    local prev=self.dispatchOwner
    self.dispatchOwner=owner
    local health=self.RuntimeHealth
    local start=health and health.recording and health:Clock()
    local ok,err=pcall(fn,...)
    self.dispatchOwner=prev
    if health and health.recording then health:Listener(owner,start) end
    if not ok then
        if self.FeatureFailed then pcall(self.FeatureFailed,self,owner,err)
        else pcall(self.ReportError,self,tostring(owner),err) end
    end
end

function AetherGuide:FireEvent(event,...)
    if self.saveBlocked then return end
    if self.moduleTransaction then
        local events=self.moduleTransaction.events; events[#events+1]={event=event,n=select("#",...),...}; return
    end
    local list=listeners[event]
    if not list then return end
    local step=event=="STEP_CHANGED"
    if depth>=24 or (step and self.publishingStep) then
        if self.RuntimeHealth and self.RuntimeHealth.recording then self.RuntimeHealth.dropped=self.RuntimeHealth.dropped+1 end
        return false,"recursive"
    end
    depth=depth+1
    if step then self.publishingStep=true end
    local health=self.RuntimeHealth
    local start=health and health.recording and health:Clock()
    for _,h in ipairs(list) do self:Deliver(h.owner,h.fn,...) end
    if step then self.publishingStep=nil end
    depth=depth-1
    if health and health.recording then health:Dispatch(event,start) end
end

-- Never change the active guide midway through someone else's step notification.
-- Recheck the exact checkpoint and owner on a later scheduler pass.
function AetherGuide:DeferTransition(method,...)
    local c=AetherGuideCharDB
    if not c or self.replayingTransition or not self.AddJob then return false,"busy" end
    local owner,id,index=self.dispatchOwner,c.activeGuideId,c.stepIndex
    local revision=self.JourneyState and self.JourneyState.revision
    local args,n={...},select("#",...)
    local unpackArgs=unpack or table.unpack
    local queued=self:AddJob("journeyTransition",function()
        if c~=AetherGuideCharDB or id~=c.activeGuideId or index~=c.stepIndex or
            (self.JourneyState and self.JourneyState.revision~=revision) or
            (owner and self.disabledFeatures[owner]) then return true end
        self.replayingTransition=true
        local ok,why=pcall(self[method],self,unpackArgs(args,1,n))
        self.replayingTransition=nil
        if not ok then error(why) end
        return true
    end,{owner=owner or "Core",noCombat=true})
    return false,queued and "queued" or "busy"
end

-- A guide's steps, tidied as it registers, so one bad step can't trip the
-- tracker: steps that aren't tables are dropped, numbers written as text
-- become numbers, a position off the map is dropped (a quest step without a
-- position follows the game's own quest marker instead), and the action is
-- upper case. Returns how many things it changed (kept on guide.repaired).
local QUEST_STEP = { ACCEPT = true, COMPLETE = true, TURNIN = true }
-- Runs for every step of every guide a pack loads, so it's kept lean: actions
-- are upper-cased once per spelling, and fields a step doesn't have are
-- skipped without a type() call.
local upperOf = setmetatable({}, { __index = function(t, a) local u = a:upper(); t[a] = u; return u end })
function AetherGuide:TidySteps(guide)
    local fixed, out = 0, nil
    local type, tonumber = type, tonumber
    for index, s in ipairs(guide.steps) do
        if type(s) ~= "table" then
            if not out then
                out = {}
                for j = 1, index - 1 do out[j] = guide.steps[j] end
            end
            fixed = fixed + 1
        else
            local action = s.action
            if type(action) == "string" and action ~= upperOf[action] then
                s.action = upperOf[action]; fixed = fixed + 1
            end
            -- Most authored rows already contain numbers. Direct field reads
            -- avoid a key lookup loop and allocate no replacement step array.
            local v
            v = s.questId; if v ~= nil and type(v) == "string" then s.questId = tonumber(v); fixed = fixed + 1 end
            v = s.zoneMapId; if v ~= nil and type(v) == "string" then s.zoneMapId = tonumber(v); fixed = fixed + 1 end
            v = s.x; if v ~= nil and type(v) == "string" then s.x = tonumber(v); fixed = fixed + 1 end
            v = s.y; if v ~= nil and type(v) == "string" then s.y = tonumber(v); fixed = fixed + 1 end
            v = s.minLevel; if v ~= nil and type(v) == "string" then s.minLevel = tonumber(v); fixed = fixed + 1 end
            v = s.maxLevel; if v ~= nil and type(v) == "string" then s.maxLevel = tonumber(v); fixed = fixed + 1 end
            v = s.level; if v ~= nil and type(v) == "string" then s.level = tonumber(v); fixed = fixed + 1 end
            v = s.count; if v ~= nil and type(v) == "string" then s.count = tonumber(v); fixed = fixed + 1 end
            v = s.itemId; if v ~= nil and type(v) == "string" then s.itemId = tonumber(v); fixed = fixed + 1 end
            v = s.skillCap; if v ~= nil and type(v) == "string" then s.skillCap = tonumber(v); fixed = fixed + 1 end
            v = s.skillTarget; if v ~= nil and type(v) == "string" then s.skillTarget = tonumber(v); fixed = fixed + 1 end
            v = s.radius; if v ~= nil and type(v) == "string" then s.radius = tonumber(v); fixed = fixed + 1 end
            v = s.objectiveSlot; if v ~= nil and type(v) == "string" then s.objectiveSlot = tonumber(v); fixed = fixed + 1 end
            v = s.groupSize; if v ~= nil and type(v) == "string" then s.groupSize = tonumber(v); fixed = fixed + 1 end
            local x, y = s.x, s.y
            local bad = (x ~= nil or y ~= nil) and not (type(x) == "number" and type(y) == "number"
                and x == x and y == y and x >= 0 and x <= 100 and y >= 0 and y <= 100)
            if bad then
                s.x, s.y = nil, nil
                fixed = fixed + 1
            end
            if QUEST_STEP[s.action] and s.x == nil and not s.gameWaypoint and (s.questId or 0) > 0 then
                s.gameWaypoint = true
                if bad then fixed = fixed + 0 else fixed = fixed + 1 end
            end
            if out then out[#out + 1] = s end
        end
    end
    if out then guide.steps = out end
    guide.repaired = fixed > 0 and fixed or nil
    return fixed
end

-- Selection policy: unknown or imported purposes are never auto-selected by default.
local levelingCategories={ ["Starter Zones (Free)"]="starter", ["Complete Campaign (12-60)"]="campaign",
    ["Speed route (12-60)"]="speed", ["Alt route (12-60)"]="alt", ["Hardcore-safe route (12-60)"]="hardcore",
    ["Group route (12-60)"]="group" }
local sidePacks={professions="profession",forever_extras="activity",endgame="endgame",dungeons_classes="class_dungeon",
    battlegrounds="pvp",explorer="exploration",treasure="treasure",gold="economy",mounts_pets="collection",world_events="event"}
function AetherGuide:GuidePurpose(g)
    if type(g)~="table" then return "unknown",false end
    -- These parallel stories share the starter pack and category, but never
    -- compete with the leveling route. Explicit selection still works.
    if g.id=="skyborne_alliance_journey" or g.id=="skyborne_horde_journey" then
        return "story",false
    end
    local side=sidePacks[g.pack]
    if side or g.experimental or g.kind=="experimental" or g.kind=="walkthrough" or g.kind=="class" or g.kind=="endgame" or g.kind=="dungeon_quests" or g.category=="Dungeon quests" then
        return side or g.kind or "supplementary",false
    end
    local family=levelingCategories[g.category]
    if not family then return g.purpose or "unknown",false end
    return family,g.autoSelect~=false and not g.pack
end
function AetherGuide:ApplyGuidePurpose(g)
    local purpose,allowed=self:GuidePurpose(g)
    g.purpose=g.purpose or purpose;g.autoSelect=allowed
    if sidePacks[g.pack] then g.kind=g.kind or sidePacks[g.pack] end
    return g
end

function AetherGuide:RegisterGuide(guideData)
    assert(type(guideData) == "table", "RegisterGuide expects a table")
    assert(type(guideData.id) == "string" and guideData.id ~= "", "Guide missing valid 'id'")
    assert(type(guideData.title) == "string", "Guide missing 'title'")
    assert(type(guideData.steps) == "table" and #guideData.steps > 0, "Guide has no steps")
    self:TidySteps(guideData)
    assert(#guideData.steps > 0, "Guide has no steps")

    if registeredGuides[guideData.id] then
        if self.moduleTransaction then error("Duplicate guide ID: "..guideData.id) end
        if geterrorhandler then geterrorhandler()(("AetherGuide: Duplicate guide ID '%s' ignored."):format(guideData.id)) end
        return false
    end

    guideData.faction = guideData.faction or "Both"
    guideData.category = guideData.category or "General"
    self:ApplyGuidePurpose(guideData)
    registeredGuides[guideData.id] = guideData
    self.registryRevision = self.registryRevision + 1

    self:FireEvent("GUIDE_REGISTERED", guideData)
    return true
end

function AetherGuide:UnregisterGuide(id)
    if registeredGuides[id] then
        registeredGuides[id] = nil
        self.registryRevision = self.registryRevision + 1
        self:FireEvent("GUIDE_UNREGISTERED", id)
        return true
    end
    return false
end

function AetherGuide:GetGuide(id)
    return registeredGuides[id]
end

function AetherGuide:GetAllGuides()
    return registeredGuides
end

---------------------------------------------------------------------------
-- Extension points (2.0). Features in their own files hook in here instead
-- of editing the shared settings, slash command or step filter.
---------------------------------------------------------------------------

-- Guide packs: separate add-ons that register guides. The pack manager lists them.
-- meta = { id, title, version, kind = "campaign"|"pack", author, guides = { guideId, ... } }
local packs = {}
function AetherGuide:RegisterPack(meta)
    assert(type(meta) == "table" and type(meta.id) == "string", "RegisterPack expects { id = ... }")
    packs[meta.id] = meta
    self:FireEvent("PACK_REGISTERED", meta)
    return true
end
function AetherGuide:GetPacks() return packs end

-- On/off settings shown as rows in the dashboard's settings and saved in AetherGuideDB.
-- def = { key, label, tooltip, default = true|false, onChange = function(value),
--         section = "quests" }
-- section picks the section of the settings the row goes in (one of the
-- ids in SETTING_SECTIONS below); without one, or with an unknown one, the
-- row goes on "Other".
AetherGuide.SETTING_SECTIONS = {
    { id = "look",    label = "Look" },
    { id = "travel",  label = "Travel" },
    { id = "quests",  label = "Quests" },
    { id = "safety",  label = "Safety and hardcore" },
    { id = "gear",    label = "Gear and bags" },
    { id = "professions", label = "Professions" },
    { id = "map",     label = "Map and arrow" },
    { id = "display", label = "Tracker and display" },
    { id = "party",   label = "Party and sharing" },
    { id = "other",   label = "Other" },
    { id = "commands", label = "Commands" },
}
local knownSection = {}
for _, s in ipairs(AetherGuide.SETTING_SECTIONS) do knownSection[s.id] = true end
function AetherGuide:GetSettingSection(def)
    local id = type(def) == "table" and def.section
    return (id and knownSection[id]) and id or "other"
end

-- Newer game builds hide some values from add-ons ("secret" values: unit
-- names and GUIDs in some places, like instances and combat). Touching one
-- is an error, so anything read from a unit or a tooltip goes through
-- Plain first: it gives nil for a secret value and the value otherwise.
function AetherGuide.Plain(v)
    if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- Quest names. The game knows a quest's name only once it has seen it, so
-- steps for quests you haven't picked up (and Forever's own quests) would
-- show a number. QuestTitle asks the game first (in your language), then the
-- shipped table (AetherGuide_QuestNames, English, built by the campaign repo's
-- tools/quest_names.py), and asks the game to load the quest so the next
-- look gets the game's own name.
AetherGuide.questNames = {}
function AetherGuide:RegisterQuestNames(t)
    for id, name in pairs(t) do self.questNames[id] = name end
end

-- Quest levels (5.0): { level, minLevel } per quest the guides use, from the
-- same shipped table as the names, so a quest you haven't picked up still
-- has a level (grey quests, prerequisites, difficulty).
AetherGuide.questLevels = {}
function AetherGuide:RegisterQuestLevels(t)
    for id, v in pairs(t) do self.questLevels[id] = v end
end

local function LoadQuestNames(self)
    if self.questNamesLoaded then return end
    local addons = self.AddOns or C_AddOns
    if addons and addons.LoadAddOn then local ok,loaded=pcall(addons.LoadAddOn,"AetherGuide_QuestNames");self.questNamesLoaded=ok and loaded==true end
end

-- The quest's level and the level needed to take it (either may be nil).
function AetherGuide:QuestLevel(qid)
    qid = tonumber(qid)
    if not qid or qid <= 0 then return nil end
    if self.questLevels[qid] == nil then LoadQuestNames(self) end
    local v = self.questLevels[qid]
    if type(v) ~= "table" then return nil end
    return v[1], v[2]
end

function AetherGuide:PrepareQuestNameSearch()
    LoadQuestNames(self)
end

local asked = {}
function AetherGuide:QuestTitle(qid, noRequest)
    qid = tonumber(qid)
    if not qid or qid <= 0 then return nil end
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, qid)
        title = ok and AetherGuide.Plain(title)
        if type(title) == "string" and title ~= "" then return title end
    end
    if not noRequest and not asked[qid] and C_QuestLog and C_QuestLog.RequestLoadQuestByID then
        asked[qid] = true
        pcall(C_QuestLog.RequestLoadQuestByID, qid)
    end
    if not noRequest and self.questNames[qid] == nil then LoadQuestNames(self) end
    return self.questNames[qid]
end

-- Buttons in the dashboard's settings that do something instead of switching
-- something (the inspector, route choices). def = { id, section, label,
-- tooltip, button = "Text on the button", run = function(), shown = function() -> bool }.
AetherGuide.settingActions = {}
function AetherGuide:RegisterSettingAction(def)
    assert(type(def) == "table" and type(def.id) == "string" and type(def.run) == "function",
        "RegisterSettingAction expects { id = ..., run = function }")
    for i, old in ipairs(self.settingActions) do
        if old.id == def.id then table.remove(self.settingActions, i); break end
    end
    table.insert(self.settingActions, def)
    return true
end

AetherGuide.settingDefs = {}
AetherGuide.settingKeysRegisteredTwice = {}
function AetherGuide:RegisterSetting(def)
    assert(type(def) == "table" and type(def.key) == "string" and type(def.label) == "string",
        "RegisterSetting expects { key = ..., label = ... }")
    -- Registering the same key again (a file loaded twice) replaces the row.
    for i, old in ipairs(self.settingDefs) do
        if old.key == def.key then
            self.settingKeysRegisteredTwice[def.key] = true
            table.remove(self.settingDefs, i)
            break
        end
    end
    table.insert(self.settingDefs, def)
    self.settingIndexDirty = true
    -- A saved value of the wrong kind (a damaged file, an old version) goes
    -- back to the default instead of causing errors where it's used.
    if AetherGuideDB and AetherGuideDB[def.key] ~= nil and not self:SettingValueOK(def, AetherGuideDB[def.key]) then
        self.settingRepairs = self.settingRepairs or {}
        self.settingRepairs[#self.settingRepairs + 1] = { key = def.key, was = tostring(AetherGuideDB[def.key]) }
        AetherGuideDB[def.key] = (not def.hardcoreOnly) and def.default or nil
    end
    -- def.hardcoreOnly: on by itself only for Hardcore characters
    -- (HardcoreSafeWay.lua), so nothing is saved until the player picks.
    if AetherGuideDB and AetherGuideDB[def.key] == nil and def.default ~= nil and not def.hardcoreOnly then
        AetherGuideDB[def.key] = def.default
    end
    self:FireEvent("SETTING_REGISTERED", def)
end
-- GetSetting runs hundreds of times a step, so the definitions are looked up
-- by key, not by walking the list. The index is rebuilt when the list changes
-- (a setting registered, a failed module rolled back, the list replaced).
local settingIndex, settingIndexFor, settingIndexLen = {}, nil, -1
local function SettingDef(self, key)
    local defs = self.settingDefs
    if self.settingIndexDirty or settingIndexFor ~= defs or settingIndexLen ~= #defs then
        settingIndex = {}
        for _, def in ipairs(defs) do
            if def.key ~= nil and settingIndex[def.key] == nil then settingIndex[def.key] = def end
        end
        settingIndexFor, settingIndexLen, self.settingIndexDirty = defs, #defs, nil
    end
    local def = settingIndex[key]
    if def and def.key == key then return def end
    if def then -- a definition's key was changed in place: look again
        self.settingIndexDirty = true
        for _, d in ipairs(defs) do if d.key == key then return d end end
    end
end
-- Settings that were folded into another one (5.0): the old key reads and
-- writes the setting that replaced it. MigrateMergedSettings moves saved
-- values over once: if the player had turned either one off, the merged
-- setting stays off (saved files hold every default, so an off is a choice).
AetherGuide.MERGED_SETTINGS = {
    referenceRisk = "stepDanger",      -- "Warn about dangerous quests" -> the danger score
    spawnSince = "respawnTimers",      -- "Time since the last kill" -> respawn timers
    escortStartCheck = "escortHelper", -- "Escort start check" -> escort helper
}
-- The same, for an old setting that meant the opposite: quiet chat on is
-- chat helpers off.
AetherGuide.INVERTED_SETTINGS = {
    quietChat = "chatHelpers",
}
-- A yes/no setting that became a choice (9.0): the old saved answer picks
-- the new choice once, then the old key goes.
AetherGuide.CHOICE_SETTINGS = {
    referenceServicePins = { key = "servicePins", [true] = "always", [false] = "off" }, -- ServicePins.lua
    questHeatmap = { key = "questObjectiveMarks", [true] = "all", [false] = "off" },  -- QuestHeat.lua (10.0)
}
-- Settings of retired features, and their saved values, dropped quietly
-- (10-110: the Concept A window that Modern Glass replaced, with its
-- layouts, fade, see-through, guided mode and tracker extras).
AetherGuide.RETIRED_SETTINGS = {
    conceptALayoutPreset = true, conceptAMotion = true, conceptAAlpha = true,
    conceptAUXMode = true, conceptAUXUpcoming = true, conceptAWelcomeSeen = true,
    conceptARoutePreview = true, conceptATrackerContext = true,
}
-- Saved tables of the same: the Concept A window's card order and folds,
-- and its place on the screen (panels.conceptA).
local function DropRetired(db)
    if type(db) ~= "table" then return end
    db.conceptALayout = nil
    if type(db.panels) == "table" then db.panels.conceptA = nil end
end
local function MergeInto(t)
    if type(t) ~= "table" then return end
    for old in pairs(AetherGuide.RETIRED_SETTINGS) do t[old] = nil end
    for old, to in pairs(AetherGuide.CHOICE_SETTINGS) do
        if t[old] ~= nil then
            -- The old key is only there until this has run once, so it wins.
            if to[t[old]] ~= nil then t[to.key] = to[t[old]] end
            t[old] = nil
        end
    end
    for old, new in pairs(AetherGuide.MERGED_SETTINGS) do
        if t[old] ~= nil then
            if t[old] == false then t[new] = false end
            t[old] = nil
        end
    end
    for old, new in pairs(AetherGuide.INVERTED_SETTINGS) do
        if t[old] ~= nil then
            if t[old] == true then t[new] = false end
            t[old] = nil
        end
    end
end
-- Settings that were on by default and are now off until the player turns
-- them on (6.0 #10: anything that talks to the group). Saved files hold every
-- default, so an old "on" can't be told from a choice: it goes back to off
-- once, and db.optInDone remembers it so turning it on again sticks.
AetherGuide.OPT_IN_SETTINGS = {
    dungeonGroupSync = true, -- DungeonSync.lua: bosses and dungeon quests shared with the group
}
local function OptInOnce(db, t)
    if type(db) ~= "table" then return end
    db.optInDone = type(db.optInDone) == "table" and db.optInDone or {}
    for key in pairs(AetherGuide.OPT_IN_SETTINGS) do
        if not db.optInDone[key] then
            if type(t) == "table" and t[key] ~= nil then t[key] = false end
            db.optInDone[key] = true
        end
    end
end
function AetherGuide:MigrateMergedSettings(db, charDB)
    MergeInto(db)
    DropRetired(db)
    if type(charDB) == "table" then MergeInto(charDB.ownSettings) end
    OptInOnce(db, db)
    if type(charDB) == "table" then OptInOnce(charDB, charDB.ownSettings) end
end
function AetherGuide:GetSettingDef(key) return SettingDef(self, self.MERGED_SETTINGS[key] or self.INVERTED_SETTINGS[key] or key) end
function AetherGuide:GetSetting(key)
    local inverted = self.INVERTED_SETTINGS[key]
    if inverted then return self:GetSetting(inverted) == false end
    key = self.MERGED_SETTINGS[key] or key
    -- Explicit saved values win even for extension settings without a definition.
    if AetherGuideDB and AetherGuideDB[key] ~= nil then return AetherGuideDB[key] end
    local def = SettingDef(self, key)
    if def then
        if def.hardcoreOnly and self.HardcoreOnly then return self:HardcoreOnly(key) end
        return def.default
    end
    return AetherGuideDB and AetherGuideDB[key]
end
-- Whether value fits the setting: the same kind as its default (true/false,
-- a number, text) or its choices, and within def.min / def.max. A
-- setting without a default takes anything (nil always fits: "not set").
function AetherGuide:SettingValueOK(def, value)
    if value == nil then return true end
    -- A choice that's no longer offered (a removed font) is kept: the
    -- setting shows its first choice instead. Only the kind of value counts.
    local first = def.choices and def.choices[1]
    local kind = def.type or (def.default ~= nil and type(def.default)) or (first and first.value ~= nil and type(first.value)) or nil
    if not kind then return type(value) ~= "function" and type(value) ~= "userdata" end
    if type(value) ~= kind then return false end
    if kind == "number" then
        if value ~= value or value == math.huge or value == -math.huge then return false end
        if def.min and value < def.min then return false end
        if def.max and value > def.max then return false end
    elseif kind == "string" and #value > (def.maxLength or 4000) then
        return false
    end
    return true
end

function AetherGuide:SetSetting(key, value)
    if self.saveBlocked then return false end
    local inverted = self.INVERTED_SETTINGS[key]
    if inverted then
        if type(value) ~= "boolean" then return self:SetSetting(inverted, value) end
        return self:SetSetting(inverted, not value)
    end
    key = self.MERGED_SETTINGS[key] or key
    local def = self.GetSettingDef and self:GetSettingDef(key)
    if def and not self:SettingValueOK(def, value) then
        self:ReportError("setting " .. tostring(key), "refused a value of the wrong kind: " .. tostring(value))
        return false
    end
    if AetherGuideDB and AetherGuideDB[key]==value then return true end
    if AetherGuideDB then AetherGuideDB[key] = value end
    for _, def in ipairs(self.settingDefs) do
        if def.key == key and def.onChange then
            local ok, err = pcall(def.onChange, value)
            if not ok then self:ReportError("setting " .. key, err) end
        end
    end
    self:FireEvent("SETTING_CHANGED", key, value)
    return true
end

-- A setting with choices (def.choices = { { value = ..., label = "..." }, ... })
-- shows its choice's label on its button, and a click moves to the next one.
function AetherGuide:SettingChoiceIndex(def)
    local v = self:GetSetting(def.key)
    for i, c in ipairs(def.choices or {}) do
        if c.value == v then return i end
    end
    return 1
end
function AetherGuide:SettingChoiceLabel(def)
    local c = def.choices and def.choices[self:SettingChoiceIndex(def)]
    return c and self.L[c.label] or tostring(self:GetSetting(def.key))
end
function AetherGuide:NextSettingChoice(def)
    local list = def.choices or {}
    if #list == 0 then return self:GetSetting(def.key) end
    return list[self:SettingChoiceIndex(def) % #list + 1].value
end

-- /ag subcommands: word is the first word after /ag ("pace" for "/ag pace 2").
-- fn(rest, raw) gets the rest of the line. help is shown in /ag help all.
-- hidden = true keeps a tool for route authors out of the help list (it still works).
AetherGuide.slashCommands = {}
-- Two features registering the same word are noted here (the last one wins),
-- so the load-everything test can catch it.
AetherGuide.slashWordsRegisteredTwice = {}
function AetherGuide:RegisterSlash(word, fn, help, hidden)
    assert(type(word) == "string" and type(fn) == "function", "RegisterSlash expects (word, fn)")
    if self.slashCommands[word:lower()] then self.slashWordsRegisteredTwice[word:lower()] = true end
    self.slashCommands[word:lower()] = { fn = fn, original = fn, help = help, hidden = hidden and true or nil }
end

-- Step conditions: a step field the step filter checks, e.g. "profession".
-- fn(value, step) returns true when the step applies to this character.
AetherGuide.stepConditions = {}
function AetherGuide:RegisterStepCondition(field, fn)
    assert(type(field) == "string" and type(fn) == "function", "RegisterStepCondition expects (field, fn)")
    self.stepConditions[field] = fn
    if self.InvalidateApplicableIndices then self:InvalidateApplicableIndices() end
end

-- Extra lines under the step note (pace, warnings, group size...).
-- fn(step, guide, idx) returns a string or nil. order: lower comes first.
AetherGuide.noteProviders = {}
function AetherGuide:RegisterNoteLine(id, fn, order)
    table.insert(self.noteProviders, { id = id, fn = fn, order = order or 50, owner = "note " .. tostring(id) })
    table.sort(self.noteProviders, function(a, b) return a.order < b.order end)
end
-- Hardcore danger lines (6.0 final #35): the note lines that warn of danger,
-- low health, patrols, elites and death risk. Focus mode leaves everything
-- else out but keeps these (and the chat alerts) for a Hardcore character.
AetherGuide.CRITICAL_NOTE_LINES = {
    danger = true, stepDanger = true, patrolWarning = true, hardcoreProfile = true, safeWayOut = true,
    dangerAhead = true, dangerEvidence = true, saferChoice = true, referenceRisk = true, riskReward = true,
}
-- Must the danger alerts get through right now? True in focus mode, for a
-- Hardcore character (a Hardcore-safe route or a Hardcore realm).
function AetherGuide:KeepsCriticalAlerts()
    local fm = self.FocusMode
    if not (fm and fm.On and fm:On()) then return false end
    local sw = self.SafeWay
    if sw and sw.IsHardcore then
        local ok, yes = pcall(sw.IsHardcore, sw)
        if ok and yes then return true end
    end
    return false
end
-- Must the danger lines under the step show, whatever the reading mode
-- (9055)? True for a Hardcore character: minimal mode, "no extra lines",
-- "first 2", focus mode and the Calm profile all keep them. Chat alerts
-- follow KeepsCriticalAlerts.
function AetherGuide:KeepsCriticalLines()
    if self:KeepsCriticalAlerts() then return true end
    local sw = self.SafeWay
    if sw and sw.IsHardcore then
        local ok, yes = pcall(sw.IsHardcore, sw)
        if ok and yes then return true end
    end
    return false
end
-- Print a danger alert to chat. In focus mode chat tips are held back, but
-- these still show for a Hardcore character.
function AetherGuide:PrintCritical(text)
    local q = self.QuietChat
    if q and q.Allow and self:KeepsCriticalAlerts() then q:Allow(AetherGuide.Out, text) else AetherGuide.Out(text) end
end
-- The lines carry .critical = { [position] = true } for the critical ones,
-- and .providers = { [position] = id } for which line each one is.
function AetherGuide:GetNoteLines(step, guide, idx)
    local lines, critical, providers = {}, {}, {}
    local off = self.disabledFeatures
    for _, p in ipairs(self.noteProviders) do
        -- 9.0 (9124): a line that keeps failing is turned off on its own
        -- ("note <id>"); the danger lines (CRITICAL_NOTE_LINES) never are.
        local owner = p.owner or ("note " .. tostring(p.id))
        local ok, text = true, nil
        if not (off and off[owner]) then ok, text = pcall(p.fn, step, guide, idx) end
        if not ok then
            if self.FeatureFailed and not self.CRITICAL_NOTE_LINES[p.id] then self:FeatureFailed(owner, text)
            else self:ReportError(owner, text) end
        elseif type(text) == "string" and text ~= "" then
            lines[#lines + 1] = text
            providers[#lines] = p.id
            if self.CRITICAL_NOTE_LINES[p.id] then critical[#lines] = true end
        end
    end
    lines.critical = critical
    lines.providers = providers
    return lines
end

-- Roll back the registration surfaces used by bundled modules. Arbitrary external
-- Lua side effects cannot be undone; failed modules are quarantined until reload.
local function shallow(t) local out={};for k,v in pairs(t or {}) do out[k]=v end;return out end
local function restore(t,s) for k in pairs(t) do t[k]=nil end;for k,v in pairs(s) do t[k]=v end end
-- opts.data: a data module (X-AetherGuide-Data), which only adds reference
-- tables. The saved variables are kept at their top level only, not table by
-- table: with a long history that copy took tens of milliseconds per module (9042).
function AetherGuide:BeginModuleTransaction(opts)
    assert(not self.moduleTransaction,"nested module execution")
    local deepSaved=not (type(opts)=="table" and opts.data)
    local tx={events={},tables={},revision=self.registryRevision,engine=shallow(self),
        guides=registeredGuides,guidesBefore=shallow(registeredGuides)}
    local seen={}
    local function save(t,deep)
        if type(t)~="table" or seen[t] then return end
        seen[t]=true; tx.tables[#tx.tables+1]={t,shallow(t)}
        if deep then for _,v in pairs(t) do if type(v)=="table" then save(v,true) end end end
    end
    save(registeredGuides);save(packs);save(listeners)
    for _,v in pairs(listeners) do save(v) end
    for _,k in ipairs({"questNames","settingDefs","settingKeysRegisteredTwice","slashCommands","slashWordsRegisteredTwice","stepConditions","noteProviders"}) do save(self[k],k~="questNames") end
    save(AetherGuideDB,deepSaved); save(AetherGuideCharDB,deepSaved)
    local R=self.ReferenceWorld;if R then save(R);save(R.terrain);save(R.gates);for _,v in pairs(R.gates) do save(v) end end
    self.moduleTransaction=tx;return tx
end
function AetherGuide:EndModuleTransaction(tx,success)
    assert(self.moduleTransaction==tx,"wrong module transaction")
    self.moduleTransaction=nil
    if not success then
        if self.RollbackSubscriptions then pcall(self.RollbackSubscriptions,self,tx) end
        restore(self,tx.engine)
        for _,v in ipairs(tx.tables) do restore(v[1],v[2]) end
        self.settingIndexDirty=true
        self.registryRevision=tx.revision+1 -- invalidate indexes that observed staging
        if self.InvalidateApplicableIndices then self:InvalidateApplicableIndices() end
        return
    end
    local unpackArgs=unpack or table.unpack
    for _,v in ipairs(tx.events) do self:FireEvent(v.event,unpackArgs(v,1,v.n)) end
end
