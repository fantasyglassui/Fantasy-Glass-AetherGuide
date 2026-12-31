-- AetherGuide/VersionFriends.lua
-- Update check with friends (roadmap 4.5 #96). Extras.lua already tells you
-- once when someone in your party runs a newer AetherGuide. This adds your
-- guild and your online friends: shortly after login (and when a friend
-- comes online) AetherGuide quietly sends them its version number, and
-- theirs comes back the same way. Only the version is sent, nothing else,
-- and you're told at most once per session (Extras.lua's line).
-- Setting "Compare versions with friends and guild" (Party and sharing).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local VF = {}
Engine.VersionFriends = VF
VF.DELAY = 20       -- seconds after login
VF.MAX_FRIENDS = 25 -- whispers per round at most
VF.sentTo = {}      -- name = true, this session

function VF:On() return Engine:GetSetting("friendVersions") ~= false end

-- Online friends' names (character friends, this realm's list).
function VF.OnlineFriends()
    local out = {}
    local FL = C_FriendList
    local n = FL and FL.GetNumFriends and FL.GetNumFriends() or 0
    for i = 1, n do
        local info = FL.GetFriendInfoByIndex and FL.GetFriendInfoByIndex(i)
        local name = info and Engine.Plain(info.name)
        if type(name) == "string" and info.connected then out[#out + 1] = name end
    end
    return out
end

-- Send our version to the guild and to friends not told yet. Returns how many sends.
function VF:Share()
    local Comms = Engine.Comms
    if not (self:On() and Comms and Comms.Send) then return 0 end
    local version = tostring(Engine.PRODUCT_VERSION or "")
    local n = 0
    -- 11.0: friends are whispered only once this is turned on this session
    -- (SharingConsent.lua); a send that was refused is tried again later.
    local SC = Engine.SharingConsent
    if IsInGuild and IsInGuild() and not self.sentGuild then
        if Comms:Send("V", version, "GUILD", nil, "versionGuild") then n = n + 1; self.sentGuild = true end
    end
    for _, name in ipairs(VF.OnlineFriends()) do
        if n >= self.MAX_FRIENDS then break end
        if not self.sentTo[name] and (not SC or SC:Reach("versionFriends", name)) then
            if Comms:Send("V", version, "WHISPER", name) then n = n + 1; self.sentTo[name] = true end
        end
    end
    return n
end

Engine:RegisterSetting({
    key = "friendVersions", section = "party", default = true,
    label = "Compare versions with friends and guild",
    tooltip = "Quietly sends your AetherGuide version number (nothing else) to your guild and online friends, so you're told once when one of them has a newer version.",
    onChange = function(on) if on and VF.ready then VF:Share() end end,
})

Engine:RegisterCallback("ENGINE_READY", function()
    local run = Engine:Guard("version check", function() VF:Share() end)
    if C_Timer and C_Timer.After then C_Timer.After(VF.DELAY, run) else run() end
end)

local events = AetherGuide:EventFrame("VersionFriends")
AetherGuide.SafeRegister(events, "FRIENDLIST_UPDATE")
events:SetScript("OnEvent", Engine:Guard("version check", function()
    if VF.ready then VF:Share() end
end))
Engine:RegisterCallback("ENGINE_READY", function() VF.ready = true end)
