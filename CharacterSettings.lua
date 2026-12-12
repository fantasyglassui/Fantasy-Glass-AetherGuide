-- AetherGuide/CharacterSettings.lua
-- Same settings on every character, or kept apart (roadmap #67).
--
-- Settings and the tracker's look live in AetherGuideDB, shared by every
-- character on the account. A character can keep its own instead
-- (/ag settings own): from then on its copies are swapped into AetherGuideDB
-- when it logs in and swapped back out when it logs out, so every part of
-- the add-on reads and writes settings as it always has, and the account's
-- shared values come back untouched for the other characters.
--
-- What swaps: every registered setting and the tracker's look (LOOK_KEYS).
-- What never swaps: guides you imported or recorded, your characters' list,
-- learned experience per level, and other account records.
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
}

-- Account records that are never one character's.
CS.SHARED_KEYS = {
    importedGuides = true, recordedGuides = true, characters = true, xpToLevel = true,
    questVerification = true, smartTipShown = true, calibration = true,
}

local backup        -- the account's own values while a character's are swapped in
local swappedKeys   -- which keys were swapped at login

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

-- At login (Core, right after the saved variables load): put this
-- character's own values in place of the account's.
function CS:Apply()
    backup, swappedKeys = nil, nil
    if not (self:IsOwn() and type(AetherGuideDB) == "table") then return end
    local own = AetherGuideCharDB.ownSettings
    if type(own) ~= "table" then own = {}; AetherGuideCharDB.ownSettings = own end
    backup, swappedKeys = {}, self:Keys()
    for _, k in ipairs(swappedKeys) do
        backup[k] = AetherGuideDB[k]
        -- A setting added since this character last saved keeps the account's value.
        if own[k] ~= nil then AetherGuideDB[k] = own[k] end
    end
end

-- At logout (Core, first thing): keep this character's values and give the
-- account its own back, so they're what's saved.
function CS:Store()
    if not (backup and swappedKeys and type(AetherGuideDB) == "table") then return end
    local own = AetherGuideCharDB.ownSettings or {}
    AetherGuideCharDB.ownSettings = own
    for _, k in ipairs(swappedKeys) do
        own[k] = AetherGuideDB[k]
        AetherGuideDB[k] = backup[k]
    end
    backup, swappedKeys = nil, nil
end

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

-- Start keeping this character's own settings: they begin as a copy of the
-- shared ones, so nothing changes until you change something.
function CS:MakeOwn()
    if self:IsOwn() then return false end
    AetherGuideCharDB.ownSettingsOn = true
    AetherGuideCharDB.ownSettings = AetherGuideCharDB.ownSettings or {}
    backup, swappedKeys = {}, self:Keys()
    for _, k in ipairs(swappedKeys) do
        backup[k] = Copy(AetherGuideDB[k])
    end
    return true
end

-- Go back to the shared settings. Its own copies are kept, in case you switch
-- back. The shared values return right away in the saved data; the tracker
-- shows them after a /reload.
function CS:MakeShared()
    if not self:IsOwn() then return false end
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
