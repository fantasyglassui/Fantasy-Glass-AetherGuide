-- AetherGuide/CharacterSettings.lua
-- A character can keep private preferences with /ag settings own. A
-- session view isolates nested edits while preserving direct legacy reads.
-- Account records, imports and calibration stay shared.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local CS = {}
Engine.CharacterSettings = CS

-- The tracker's look and other preferences kept in AetherGuideDB outside the
-- registered settings.
CS.LOOK_KEYS = {
    "glass", "locked", "showMinimap", "minimapAngle", "compact", "point", "size", "hidden",
    "showStepList", "stepPreviewCount", "panels", "matchFantasyGlass", "soundEnabled",
    "bagWarnFree", "rewardRuleList",
    -- Core's own preferences (DEFAULTS in Core.lua) that have no settings row.
    "autoInteract", "autoPickReward", "autoWaypoint", "autoSuggestZone", "smartOrder", "smartTravel", "gearAdvisor",
    "rewardConsent", "rewardReviewPending",
}

-- Account records that are never one character's.
CS.SHARED_KEYS = {
    importedGuides = true, recordedGuides = true, characters = true, xpToLevel = true,
    questVerification = true, smartTipShown = true, calibration = true,
}


function CS:Keys()
    local keys, seen = {}, {}
    local function add(k)
        if type(k) == "string" and not seen[k] and not self.SHARED_KEYS[k] then
            seen[k] = true
            keys[#keys + 1] = k
        end
    end
    for _, def in ipairs(Engine.settingDefs or {}) do add(def.key) end
    for _, k in ipairs(self.LOOK_KEYS) do add(k) end
    return keys
end

function CS:IsOwn()
    return type(AetherGuideCharDB) == "table" and AetherGuideCharDB.ownSettingsOn == true
end

local function Copy(v,seen)
    if type(v)~="table" then return v end
    seen=seen or {}
    if seen[v] then return seen[v] end
    local result={}
    seen[v]=result
    for k,x in pairs(v) do result[k]=Copy(x,seen) end
    return result
end

local function same(a,b,seen)
    if a==b then return true end
    if type(a)~="table" or type(b)~="table" then return false end
    seen=seen or {}
    if seen[a] then return seen[a]==b end
    seen[a]=b
    for k,v in pairs(a) do if not same(v,b[k],seen) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end

-- Legacy components read and write the global directly. Build a session view
-- with detached preferences, leaving the original shared values untouched.
local session
function CS:Apply()
    if Engine.saveBlocked or not self:IsOwn() or type(AetherGuideDB)~="table" then return end
    if session and session.view==AetherGuideDB then return end
    local account,c=AetherGuideDB,AetherGuideCharDB
    local own=c.ownSettings or {}
    local view,personal={},{}
    for k,v in pairs(account) do view[k]=v end
    for _,k in ipairs(self:Keys()) do
        personal[k]=true
        local v=own[k]
        if v==nil then v=account[k] end
        view[k]=Copy(v)
    end
    session={account=account,character=c,view=view,personal=personal}
    c.ownSettings=own
    AetherGuideDB=view
end

-- Finalize after all logout observers, even if a layout writer failed. Publish
-- private edits together and leave untouched inherited settings inherited.
function CS:Store()
    local s=session
    if not s then return end
    session=nil
    if s.view~=AetherGuideDB then return end
    AetherGuideDB=s.account
    if s.character~=AetherGuideCharDB or Engine.saveBlocked then return end
    for k in pairs(s.account) do
        if not s.personal[k] and s.view[k]==nil then s.account[k]=nil end
    end
    for k,v in pairs(s.view) do if not s.personal[k] then s.account[k]=v end end
    local old=s.character.ownSettings or {}
    local own={}
    for k,v in pairs(old) do own[k]=v end
    for k in pairs(s.personal) do
        if old[k]~=nil or not same(s.view[k],s.account[k]) then own[k]=s.view[k] end
    end
    s.character.ownSettings=own
end

function CS:MakeOwn()
    if Engine.saveBlocked or self:IsOwn() then return false end
    local c=AetherGuideCharDB
    c.ownSettingsOn=true
    self:Apply()
    return true
end

-- Go back to the shared settings. Its own copies are kept, in case you switch
-- back. The shared values return right away in the saved data; the tracker
-- shows them after a /reload.
function CS:MakeShared()
    if Engine.saveBlocked or not self:IsOwn() then return false end
    self:Store()
    AetherGuideCharDB.ownSettingsOn = false
    return true
end

local function Say(msg)
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg)
end

Engine:RegisterSlash("settings", function(rest)
    local word = (rest or ""):lower():match("^(%S+)")
    local more = (rest or ""):match("^%S+%s+(.*)$") or ""
    -- export, import (and its keep, replace, skip, apply, cancel), schema,
    -- point, points and restore: SettingsShare.lua.
    if word and word ~= "own" and word ~= "shared" and Engine.SettingsShare and Engine.SettingsShare:Command(word, more) then
        return
    elseif word == "own" then
        if CS:MakeOwn() then
            Say(L["this character now keeps its own settings. Changes here stay on this character."])
        else
            Say(L["this character already keeps its own settings."])
        end
    elseif word == "shared" then
        if CS:MakeShared() then
            Say(L["this character uses the shared settings again. Type /reload to see them."])
        else
            Say(L["this character already uses the shared settings."])
        end
    else
        Say(CS:IsOwn() and L["this character keeps its own settings. /ag settings shared uses the ones every character shares."]
            or L["every character shares these settings. /ag settings own keeps this character's apart."])
    end
end, "keep this character's settings apart (own) or share them (shared)")
