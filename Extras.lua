-- AetherGuide/Extras.lua
-- Smaller helpers (roadmap, 4.0):
--   * Undo for settings: /ag undo puts back the last setting you changed.
--   * Auto-complete history: /ag history lists the steps the route ticked
--     off or passed on its own lately, and why (from Why.lua).
--   * Version check with friends: when a party member runs a newer
--     AetherGuide, you're told once.
--   * Help page: /ag faq answers the most common questions.
--   * Credits and support: /ag credits.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local X = {}
Engine.Extras = X

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

---------------------------------------------------------------------------
-- Undo for settings
---------------------------------------------------------------------------
X.undo = {} -- { { key, old } ... }, newest last
X.UNDO_MAX = 10

local setSetting = Engine.SetSetting
function Engine:SetSetting(key, value, fromUndo)
    local old = AetherGuideDB and AetherGuideDB[key]
    local saved = setSetting(self, key, value)
    -- Only a change that was saved can be undone (a refused value isn't one).
    if saved ~= false and not fromUndo and not X.restoring and old ~= value then
        table.insert(X.undo, { key = key, old = old })
        while #X.undo > X.UNDO_MAX do table.remove(X.undo, 1) end
    end
    return saved
end

local function LabelFor(key)
    for _, def in ipairs(Engine.settingDefs or {}) do
        if def.key == key then return def.label and L[def.label] or key end
    end
    return key
end

function X:Undo()
    local last = table.remove(self.undo)
    if not last then return nil end
    X.restoring = true
    local ok, err = pcall(Engine.SetSetting, Engine, last.key, last.old, true)
    X.restoring = false
    if not ok then Engine:ReportError("undo", err) end
    return last
end

Engine:RegisterSlash("undo", function()
    local last = X:Undo()
    if not last then return Say(L["no setting changes to undo."]) end
    Say((L["put back \"%s\"."]):format(LabelFor(last.key)))
end, L["put back the last setting you changed"])

---------------------------------------------------------------------------
-- Auto-complete history
---------------------------------------------------------------------------
Engine:RegisterSlash("history", function()
    local W = Engine.Why
    local list = W and W.history or {}
    if #list == 0 then return Say(L["no steps were passed on their own this session."]) end
    Say(L["steps the route ticked off or passed on its own, newest first:"])
    for i = 1, math.min(10, #list) do
        local h = list[i]
        AetherGuide.Out(("  %s"):format((L["Step %d: %s"]):format(h.idx, h.note)))
        if h.reasons[1] then AetherGuide.Out("    - " .. h.reasons[1]) end
    end
    AetherGuide.Out("  " .. L["Click a step in the step list to go back to it."])
end, L["the steps the route passed on its own lately, and why"])

---------------------------------------------------------------------------
-- Version check with friends
---------------------------------------------------------------------------
-- Is version a newer than b? Versions like "3.6.1" or "4.0". Pure.
function X.Newer(a, b)
    local function parts(v)
        local t = {}
        for n in tostring(v or ""):gmatch("%d+") do t[#t + 1] = tonumber(n) end
        return t
    end
    local pa, pb = parts(a), parts(b)
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y end
    end
    return false
end

-- Who a version may come from: the group, the guild (its channel), or a
-- friend by whisper. Anyone else's is ignored.
local GROUP_OR_GUILD = { PARTY = true, RAID = true, INSTANCE_CHAT = true, GUILD = true }
function X.IsFriend(name)
    local FL = C_FriendList
    if not (FL and type(name) == "string") then return false end
    if FL.GetFriendInfo then
        local ok, info = pcall(FL.GetFriendInfo, name)
        if ok and info then return true end
    end
    local n = FL.GetNumFriends and tonumber(Engine.Plain(FL.GetNumFriends())) or 0
    for i = 1, n do
        local info = FL.GetFriendInfoByIndex and FL.GetFriendInfoByIndex(i)
        if type(info) == "table" and Engine.Plain(info.name) == name then return true end
    end
    return false
end
function X.TrustedSender(channel, sender)
    if GROUP_OR_GUILD[channel] then return true end
    return channel == "WHISPER" and X.IsFriend(sender)
end

X.toldAbout = nil
function X:HeardVersion(version, sender)
    local mine = Engine.PRODUCT_VERSION
    -- Only a version number is ever shown: digits and dots, short.
    if type(version) ~= "string" or #version > 16 or not version:match("^%d+[%.%d]*$") then return false end
    if not X.Newer(version, mine) then return false end
    if X.toldAbout and not X.Newer(version, X.toldAbout) then return false end
    X.toldAbout = version
    Say((L["%s has AetherGuide %s; you have %s. Update on CurseForge to get the newest."]):format(tostring(sender or "A party member"), version, tostring(mine)))
    return true
end

local Comms = Engine.Comms
if Comms and Comms.Register then
    Comms:Register("V", function(payload, sender, channel)
        if X.TrustedSender(channel, sender) then X:HeardVersion(payload, sender) end
    end)
    local events = AetherGuide:EventFrame("Extras")
    AetherGuide.SafeRegister(events, "GROUP_ROSTER_UPDATE")
    local sent = 0
    events:SetScript("OnEvent", Engine:Guard("versionCheck", function()
        local channel = Comms:GroupChannel()
        local now = GetTime and GetTime() or 0
        if channel and now - sent > 60 then
            sent = now
            Comms:Send("V", tostring(Engine.PRODUCT_VERSION or ""), channel, nil, "version")
        end
    end))
end

---------------------------------------------------------------------------
-- Help page and credits
---------------------------------------------------------------------------
X.FAQ = {
    { "The tracker skipped a step. Why?", "Type /ag why, or right-click the step in the step list." },
    { "How do I go back to a step?", "Click it in the step list, or use the Back button. /ag unskip brings back your last skip." },
    { "The arrow points the wrong way.", "Type /ag bug and send us the report from Discord (/ag discord)." },
    { "How do I hide the tracker?", "Type /ag, or press the key you set in Key Bindings, AddOns, AetherGuide." },
    { "Can I keep my own settings on one character?", "Yes: /ag settings own. /ag settings shared goes back." },
    { "Where do I get the paid guides?", "On the website. Your download link always gives the newest version." },
    { "I lost my download link.", "Use the \"find my purchases\" page on the website with the email you paid with." },
    { "Quests are taken and handed in for me. Can I stop it?", "Hold Shift while talking, or turn it off with /ag auto." },
    { "How do I see all commands?", "/ag help lists them by topic; /ag help all says what each one does." },
    { "Hard to read or see?", "/ag see, or Tracker and display in settings: colours for colour blindness, an easier font, short step text, reduced motion and a left-handed layout." },
    { "Does another add-on clash with AetherGuide?", "/ag conflicts names the ones we know of; /ag safemode starts AetherGuide alone to find others." },
    { "Too many messages in chat?", "Turn on Quiet chat (Settings, Tracker and display), or switch off the one helper in Settings. /ag lite turns every helper off but the tracker and arrow." },
    { "Something else?", "Ask on our Discord: /ag discord shows the invite." },
}

Engine:RegisterSlash("faq", function()
    Say(L["common questions:"])
    for _, qa in ipairs(X.FAQ) do
        AetherGuide.Out("  " .. AetherGuide:ThemeText("|cffffd966") .. L[qa[1]] .. "|r " .. L[qa[2]])
    end
end, L["answers to the most common questions"])

Engine:RegisterSlash("credits", function()
    Say((L["AetherGuide %s, part of Fantasy Glass UI."]):format(tostring(Engine.PRODUCT_VERSION or "")))
    AetherGuide.Out("  " .. L["Thanks to everyone who tests new versions, reports bugs and helps translate."])
    AetherGuide.Out("  " .. L["Quest data from QuestieDB and AllTheThings; see THIRD_PARTY_NOTICES.txt in each folder."])
    AetherGuide.Out("  " .. L["Support and news: /ag discord. Guide packs: aetherguide.fantasyglassui.com"])
end, L["who made AetherGuide, and where to get help"])
