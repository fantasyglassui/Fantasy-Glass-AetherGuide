-- AetherGuide/Mentor.lua
-- Mentor mode (4.5): share your step with a friend who helps you, even when
-- you're not in a group. /ag mentor <name> starts it (for this session),
-- /ag mentor off stops it. While it's on, your step goes by whisper to that
-- one player when it changes; nothing is sent to anyone else.
-- Your mentor sees your step under theirs (from their copy of the guide
-- when they have it). Steps are only shown from friends and guildmates.
--   MS:<the same status leveling together sends>   MQ:  "say your step"
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine or not Engine.Comms or not Engine.Party then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Comms, Party = Engine.Comms, Engine.Party

local M = {}
Engine.Mentor = M

M.EXPIRE = 30 * 60
M.DELAY = 2
M.target = nil   -- who we share our step with (this session)
M.mentees = {}   -- [name] = status (as Party.members), from people sharing with us

Engine:RegisterSetting({
    key = "mentorSteps", section = "party",
    label = "Show steps friends share with you",
    tooltip = "When a friend or guildmate shares their step with you (/ag mentor), show it under yours so you can help them.",
    default = true,
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Now() return (GetTime and GetTime()) or os.time() end

-- Is this player a friend or a guildmate? (Steps from anyone else are ignored.)
function M:Trusted(name)
    if C_FriendList and C_FriendList.GetFriendInfo then
        local ok, info = pcall(C_FriendList.GetFriendInfo, name)
        if ok and info then return true end
    end
    local S = Engine.Social
    if S and S:InGuild() and S:InMyGuild(name) then return true end
    return false
end

function M:SendStatus()
    if not self.target then return false end
    return Comms:Send("MS", Party:BuildStatus(), "WHISPER", self.target, "mentor")
end

local pending = false
function M:Schedule()
    if not self.target then return end
    if C_Timer and C_Timer.After then
        if pending then return end
        pending = true
        C_Timer.After(self.DELAY, Engine:Guard("mentor", function() pending = false; M:SendStatus() end))
    else
        self:SendStatus()
    end
end

function M:Start(name)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return false end
    name = name:sub(1, 1):upper() .. name:sub(2)
    local SC = Engine.SharingConsent
    if SC and self.target and self.target ~= name then SC:Withdraw({ "MS" }, "WHISPER", self.target) end
    self.target = name
    -- 11.0: /ag mentor <name> is your choice to whisper them your step (SharingConsent.lua).
    if SC then SC:Act({ "MS" }, "WHISPER", name, true) end
    self:SendStatus()
    return true
end

function M:Stop()
    if not self.target then return false end
    Comms:Send("MS", "1^^0^0^^0^0^", "WHISPER", self.target, "mentor")
    local SC = Engine.SharingConsent
    -- The stop message still goes out; nothing after it does.
    if SC then SC:Withdraw({ "MS" }, "WHISPER", self.target, true) end
    self.target = nil
    return true
end

function M:Heard(payload, sender)
    if Engine:GetSetting("mentorSteps") == false or not self:Trusted(sender) then return false end
    local f = {}
    for field in (payload .. "^"):gmatch("([^%^]*)%^") do f[#f + 1] = field end
    if f[1] ~= "1" then return false end
    if not f[2] or f[2] == "" then self.mentees[sender] = nil; return true end
    self.mentees[sender] = Party.ParseStatus(f, Now())
    return true
end

-- Lines for the people sharing with us (not those in our group: leveling
-- together shows them already).
function M:Lines()
    if Engine:GetSetting("mentorSteps") == false then return nil end
    local names = {}
    for name, m in pairs(self.mentees) do
        if Now() - (m.time or 0) > self.EXPIRE then self.mentees[name] = nil
        elseif not Party:InGroup(name) then names[#names + 1] = name end
    end
    if #names == 0 then return nil end
    table.sort(names)
    local out = {}
    for _, name in ipairs(names) do
        local m = self.mentees[name]
        local text = (AetherGuide:ThemeText("|cffb08cff%s|r: %s")):format(Party.NameWithLevel(name, m.level), Party:Describe(m))
        if m.total and m.total > 0 and m.action ~= "DONE" then text = text .. " (" .. (L["step %d of %d"]):format(m.idx, m.total) .. ")" end
        out[#out + 1] = text
    end
    return table.concat(out, "\n")
end

Engine:RegisterNoteLine("mentor", function() return M:Lines() end, 80)

Comms:Register("MS", function(payload, sender, channel)
    if channel == "WHISPER" then M:Heard(payload, sender) end
end)
Comms:Register("MQ", function(_, sender, channel)
    if channel == "WHISPER" and M.target and Comms.ShortName(M.target) == sender then M:Schedule() end
end)
Engine:RegisterCallback("STEP_CHANGED", function() M:Schedule() end)

Engine:RegisterSlash("mentor", function(rest)
    local arg = (rest or ""):match("^%s*(%S*)") or ""
    -- 8.3 (8119): advice for helping the players who share their step with you (GroupPlans.lua).
    if arg:lower() == "tips" and Engine.GroupPlans then return Engine.GroupPlans:SayMentorTips() end
    if arg:lower() == "off" then
        if M:Stop() then Say(L["you've stopped sharing your step."]) else Say(L["you're not sharing your step with anyone."]) end
        return
    end
    if arg ~= "" then
        M:Start(arg)
        return Say((L["sharing your step with %s for this session (only them). /ag mentor off stops it."]):format(M.target))
    end
    if M.target then Say((L["sharing your step with %s. /ag mentor off stops it."]):format(M.target)) end
    local SC = Engine.SharingConsent
    for name in pairs(M.mentees) do
        if SC then SC:Act({ "MQ" }, "WHISPER", name, true) end -- you typed /ag mentor: ask them again
        Comms:Send("MQ", "", "WHISPER", name, "mentorAsk" .. name)
    end
    local lines = M:Lines()
    if lines then
        Say(L["steps shared with you:"])
        for line in lines:gmatch("[^\n]+") do AetherGuide.Out("  " .. line) end
    elseif not M.target then
        Say(L["type /ag mentor <name> to share your step with a friend who's helping you."])
        if Engine.GroupPlans then Say(L["helping someone? /ag mentor tips says how."]) end
    end
end, "share your step with a friend who helps you (/ag mentor Anna, /ag mentor off), or see steps shared with you")
