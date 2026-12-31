-- AetherGuide/ShareStep.lua
-- Share a step (4.5): one click on "Send my step" (above the tracker, when
-- someone in your group uses AetherGuide) sends the step you're on to your
-- group; /ag sendstep <name> sends it to one member. They're asked whether
-- to go there, and only steps from people in their group are offered.
-- Nothing is sent unless you click or type it.
--   SP:1^guideId^stepKey^stepIdx^guideTitle^note
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine or not Engine.Comms or not Engine.Party then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Comms, Party = Engine.Comms, Engine.Party

local SS = {}
Engine.ShareStep = SS

SS.GAP = 5 -- seconds between sends

Engine:RegisterSetting({
    key = "groupStepOffers", section = "party",
    label = "Steps your group sends you",
    tooltip = "When someone in your group sends you their step, ask whether to go there. You're always asked first.",
    default = true,
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Now() return (GetTime and GetTime()) or os.time() end
local function Clean(s, max)
    s = tostring(s or ""):gsub("[%c|%^]", " ")
    if max and #s > max then s = s:sub(1, max):gsub("[\192-\255][\128-\191]*$", "") end
    return s
end

local function Key(step, idx)
    local GR = Engine.GuildRoutes
    if GR and GR.Key then return GR.Key(step, idx) end
    return "#" .. tostring(idx)
end
local function Find(guide, key, idx)
    local GR = Engine.GuildRoutes
    if GR and GR.Find then return GR.Find(guide, key, idx) end
    return guide.steps[idx] and idx or nil
end

function SS.Payload(guide, step, idx)
    local note = Engine.DescribeStep and select(2, pcall(Engine.DescribeStep, Engine, step)) or nil
    if type(note) ~= "string" then note = step and step.note or "" end
    return table.concat({ "1", Clean(guide.id, 60), Clean(Key(step, idx), 40), tostring(idx),
        Clean(guide.title, 50), Clean(note, 80) }, "^")
end

-- Someone in the group uses AetherGuide (they'd get it).
function SS:CanSend()
    if not Comms:GroupChannel() then return false end
    local _, idx = Engine:GetActiveStep()
    return idx ~= nil and next(Party.members) ~= nil
end

local lastSent = -100
-- Send to the group, or to one member by name. Returns ok, message.
function SS:Send(target)
    local step, idx, guide = Engine:GetActiveStep()
    if not (guide and idx) then return false, L["No guide is active."] end
    local channel = Comms:GroupChannel()
    if not channel then return false, L["you're not in a group."] end
    if target and target ~= "" then
        local found
        for _, unit in ipairs(Party:Units()) do
            local n, realm = UnitName(unit)
            n, realm = Engine.Plain(n), Engine.Plain(realm)
            local full = (n and realm and realm ~= "") and (n .. "-" .. realm) or n
            if n and (n:lower() == target:lower() or (full and full:lower() == target:lower())) then found = full end
        end
        if not found then return false, (L["%s isn't in your group."]):format(target) end
        target = found
    else
        target = nil
    end
    if Now() - lastSent < self.GAP then return false, L["wait a moment before sending again."] end
    lastSent = Now()
    -- 11.0: you clicked or typed this: that one send is your choice (SharingConsent.lua).
    local SC = Engine.SharingConsent
    if SC then SC:Act({ "SP" }, target and "WHISPER" or channel, target) end
    local ok = Comms:Send("SP", SS.Payload(guide, step, idx), target and "WHISPER" or channel, target, "shareStep")
    if not ok then return false, L["you're not in a group."] end
    return true, target and (L["sent your step to %s."]):format(target) or L["sent your step to your group."]
end

SS.offer = nil

function SS:Accept()
    local o = self.offer
    self.offer = nil
    if not o then return false end
    local guide = Engine:GetGuide(o.guideId)
    local idx = guide and Find(guide, o.key, o.idx)
    if not idx then Say(L["you don't have that guide, or the step isn't in it."]) return false end
    Engine:SelectGuide(o.guideId, idx)
    Say((L["went to step %d of %s."]):format(idx, guide.title or o.title))
    return true
end

local heardAt = {} -- [sender] = when their last step was offered
function SS:Heard(payload, sender)
    if Engine:GetSetting("groupStepOffers") == false then return false end
    if not Party:InGroup(sender) then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    -- One offer per member every few seconds, however often they send.
    if heardAt[sender] and Now() - heardAt[sender] < self.GAP then return false end
    local f = {}
    for field in (tostring(payload) .. "^"):gmatch("([^%^]*)%^") do f[#f + 1] = field end
    if f[1] ~= "1" or not f[2] or f[2] == "" then return false end
    -- What they sent is shown in a popup: no escape codes, short.
    local guideId, key, idx = f[2], f[3] or "", tonumber(f[4])
    local title, note = Clean(f[5], 50), Clean(f[6], 80)
    heardAt[sender] = Now()
    local guide = Engine:GetGuide(guideId)
    if not guide then
        Say((L["%s sent you a step of %s, but you don't have that guide."]):format(sender, title ~= "" and title or Clean(guideId, 60)))
        return false
    end
    local at = Find(guide, key, idx)
    if not at then return false end
    local _, myIdx, myGuide = Engine:GetActiveStep()
    if myGuide and myGuide.id == guideId and myIdx == at then return false end
    self.offer = { sender = sender, guideId = guideId, key = key, idx = idx, title = title }
    local text = (L["%s sent you step %d of %s: %s. Go there?"]):format(sender, at, guide.title or title, note)
    if StaticPopup_Show and StaticPopupDialogs then
        StaticPopupDialogs.AETHERGUIDE_SHARE_STEP = StaticPopupDialogs.AETHERGUIDE_SHARE_STEP or {
            text = "%s", button1 = L["Go there"], button2 = L["No thanks"],
            OnAccept = function() SS:Accept() end, OnCancel = function() SS.offer = nil end,
            timeout = 60, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
        StaticPopup_Show("AETHERGUIDE_SHARE_STEP", text)
    else
        Say(text .. " " .. L["Type /ag sendstep yes to go there."])
    end
    return true
end

local GROUP = { PARTY = true, INSTANCE_CHAT = true, WHISPER = true, RAID = true }
Comms:Register("SP", function(payload, sender, channel)
    if not GROUP[channel] then return end
    SS:Heard(payload, sender)
end)

if Engine.GroupBar then
    Engine.GroupBar:Add({
        id = "sendStep", order = 10, width = 96,
        label = function() return L["Send my step"] end,
        tooltip = function() return L["Send the step you're on to your group. They're asked whether to go there."] end,
        shown = function() return SS:CanSend() end,
        click = function() local _, msg = SS:Send(); if msg then Say(msg) end end,
    })
end

Engine:RegisterSlash("sendstep", function(rest)
    local arg = (rest or ""):match("^%s*(%S*)") or ""
    if arg:lower() == "yes" then SS:Accept() return end
    local _, msg = SS:Send(arg)
    if msg then Say(msg) end
end, "send the step you're on to your group, or to one member (/ag sendstep Anna)")
