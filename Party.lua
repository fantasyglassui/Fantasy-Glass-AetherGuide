-- AetherGuide/Party.lua
-- Leveling together: group members who run AetherGuide see each other's
-- current step under the step note, and when someone in the group doesn't
-- have the quest you're on, AetherGuide offers a button to share it (sharing
-- a quest is always your click; it never happens by itself).
--
-- Messages (see Comms.lua), all on the group channel:
--   S:1^guideId^stepIdx^stepCount^action^questId^level^headline   my step
--   H:                                                             "say your step"
--   Q:questId                                                      "do you have this quest?"
--   A:questId^state                                                0 no, 1 in log, 2 done
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine or not Engine.Comms then return end
local L = Engine.L
local Comms = Engine.Comms

local Party = {}
Engine.Party = Party

Party.members = {}   -- [name] = { guideId, idx, total, action, questId, level, headline, time }
Party.answerTimes = {}
Party.answers = {}   -- [name] = { [questId] = state }
local dismissed = {} -- [questId] = true: "Not now" for this session
local sharedAt = {}  -- [questId] = time we last shared it
local askedAt = {}   -- [questId] = time we last asked the group
local askedOfMe = {} -- [questId] = true: the group asked us about it

local STATUS_DELAY = 2      -- seconds to wait after a step change before telling the group
local EXPIRE = 15 * 60      -- forget a member who's been quiet this long
local ASK_AGAIN = 30
local SHARE_AGAIN = 120

local function Now()
    if GetTime then return GetTime() end
    return os.time()
end

Engine:RegisterSetting({
    key = "partySteps", section = "party",
    label = L["Level together"],
    tooltip = L["Show your group members' steps under yours and share your step with them (only with group members who use AetherGuide)"],
    default = true,
    onChange = function(on)
        if on then Party:Hello() else Party:Clear() end
    end,
})
Engine:RegisterSetting({
    key = "partyQuestShare", section = "party",
    label = "Offer to share quests",
    tooltip = "When someone in your group doesn't have the quest you're on, show a button to share it with them",
    default = true,
    onChange = function(on)
        if not on then Party:HideNudge() else Party:CheckShare() end
    end,
})

local function StepsOn() return Engine:GetSetting("partySteps") ~= false end
local function ShareOn() return Engine:GetSetting("partyQuestShare") ~= false end

-- Text safe to put in a message field: no separators, no escape codes.
local function Clean(s, max)
    s = tostring(s or ""):gsub("[%^|%c]", " ")
    if max and #s > max then
        s = s:sub(1, max):gsub("[\192-\255][\128-\191]*$", "")
    end
    return s
end
Party.Clean = Clean

-- A step status heard from another player, as Party.members keeps it. Text
-- we show is cleaned of escape codes (a texture or link in a headline could
-- cover the screen or pretend to be something else). Shared with Mentor.lua.
function Party.ParseStatus(f, now)
    return { guideId = Clean(f[2], 60), idx = tonumber(f[3]) or 0, total = tonumber(f[4]) or 0,
        action = (f[5] and f[5] ~= "") and Clean(f[5], 10) or nil, questId = tonumber(f[6]) or 0, level = tonumber(f[7]) or 0,
        headline = Clean(f[8], 90), time = now }
end

---------------------------------------------------------------------------
-- Group members
---------------------------------------------------------------------------
-- The units of the other people in our party (or our sub-group in a raid).
function Party:Units()
    local units = {}
    local n = GetNumSubgroupMembers and GetNumSubgroupMembers() or 0
    for i = 1, math.min(n, 4) do
        local unit = "party" .. i
        if not UnitExists or AetherGuide.Plain(UnitExists(unit)) then units[#units + 1] = unit end
    end
    return units
end

-- The same name the group's messages arrive under: "Name" on our realm,
-- "Name-Realm" from another realm.
local function UnitShortName(unit)
    local name, realm = UnitName(unit)
    name, realm = Engine.Plain(name), Engine.Plain(realm)
    if not name then return nil end
    if realm and realm ~= "" then return name .. "-" .. realm end
    return name
end

function Party:InGroup(name)
    for _, unit in ipairs(self:Units()) do
        if UnitShortName(unit) == name then return unit end
    end
    return nil
end

function Party:Clear()
    self.members = {}
    self.answers = {}
    self.answerTimes = {}
    askedOfMe = {}
    self:HideNudge()
end

-- Forget people who left the group or went quiet.
function Party:Prune()
    local now = Now()
    for name, m in pairs(self.members) do
        if not self:InGroup(name) or now - (m.time or 0) > EXPIRE then self.members[name] = nil end
    end
    for name in pairs(self.answers) do
        if not self:InGroup(name) then self.answers[name] = nil;self.answerTimes[name]=nil end
    end
end

---------------------------------------------------------------------------
-- Telling the group our step
---------------------------------------------------------------------------
local function Headline(step, guide, idx)
    if not step then return "" end
    local title = Engine:QuestTitle(step.questId)
    if title then return title end
    if step.title then return step.title end
    return (Engine.GetStepNote and Engine:GetStepNote(step, guide, idx)) or step.note or ""
end

function Party:BuildStatus()
    local step, idx, guide = Engine:GetActiveStep()
    if not guide then return "1^^0^0^^0^0^" end
    local level = UnitLevel and UnitLevel("player") or 0
    return table.concat({
        "1", Clean(guide.id, 60), tostring(idx or 0), tostring(#guide.steps),
        Clean(step and step.action or "DONE", 10), tostring(tonumber(step and step.questId) or 0),
        tostring(level), Clean(Headline(step, guide, idx), 90),
    }, "^")
end

function Party:SendStatus()
    if not StepsOn() then return false end
    local channel = Comms:GroupChannel()
    if not channel then return false end
    return Comms:Send("S", self:BuildStatus(), channel, nil, "status")
end

local pending = false
function Party:ScheduleStatus()
    if not StepsOn() or not Comms:GroupChannel() then return end
    if C_Timer and C_Timer.After then
        if pending then return end
        pending = true
        C_Timer.After(STATUS_DELAY, Engine:Guard("party status", function()
            pending = false
            Party:SendStatus()
        end))
    else
        self:SendStatus()
    end
end

local lastHello = -100
function Party:Hello()
    if not StepsOn() then return end
    local channel = Comms:GroupChannel()
    if not channel then return end
    local now = Now()
    if now - lastHello < 5 then return end
    lastHello = now
    Comms:Send("H", "", channel, nil, "hello")
    self:SendStatus()
end

---------------------------------------------------------------------------
-- Hearing from the group
---------------------------------------------------------------------------
Comms:Register("S", function(payload, sender)
    if not StepsOn() then return end
    local f = {}
    for field in (payload .. "^"):gmatch("([^%^]*)%^") do f[#f + 1] = field end
    if f[1] ~= "1" then return end -- a newer message format we don't know yet
    if not f[2] or f[2] == "" then
        Party.members[sender] = nil
        return
    end
    Party.members[sender] = Party.ParseStatus(f, Now())
    Party:CheckShare()
    Engine:FireEvent("PARTY_STATUS", sender, Party.members[sender])
end)

Comms:Register("H", function()
    Party:ScheduleStatus()
end)

-- 0: not in the log and not done, 1: in the log, 2: done.
function Party:QuestState(qid)
    if C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(qid) then return 1 end
    if Engine.IsQuestDone and Engine:IsQuestDone(qid) then return 2 end
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(qid) then return 2 end
    return 0
end

Comms:Register("Q", function(payload, sender)
    local qid = Comms.QuestId(payload)
    local channel = Comms:GroupChannel()
    if not qid or not channel or (sender and Party.InGroup and not Party:InGroup(sender)) then return end
    -- At most 200 questions remembered: a flood of made-up quest ids can't grow it.
    local n = 0
    for _ in pairs(askedOfMe) do n = n + 1 end
    if n >= 200 and not askedOfMe[qid] then return end
    askedOfMe[qid] = true
    Comms:Send("A", ("%d^%d"):format(qid, Party:QuestState(qid)), channel, nil, "answer" .. qid)
end)

Comms:Register("A", function(payload, sender)
    local qid, state = payload:match("^(%d+)%^(%d)$")
    qid, state = tonumber(qid), tonumber(state)
    if not qid or qid<=0 or not state or state>2 or not Party:InGroup(sender) then return end
    Party.answerTimes[sender]=Party.answerTimes[sender] or {};Party.answerTimes[sender][qid]=Now()
    Party.answers[sender] = Party.answers[sender] or {}
    Party.answers[sender][qid] = state
    Party:CheckShare()
end)

---------------------------------------------------------------------------
-- The line under the step note
---------------------------------------------------------------------------
local ACTION_WORDS = { ACCEPT = L["Accept"], COMPLETE = L["Do"], TURNIN = L["Turn in"], TRAVEL = L["Go to"],
    FLY = L["Flight path"], HEARTH = L["Hearth"], TRAIN = L["Train"], GRIND = L["Level up"], BUY = L["Buy"] }

-- What a member is doing, in our words: their step from our copy of the
-- route when we have it, otherwise the headline they sent.
function Party:Describe(m)
    if m.action == "DONE" then return L["finished the route"] end
    local guide = Engine:GetGuide(m.guideId)
    local step = guide and guide.steps[m.idx]
    local text
    if step and Engine.DescribeStep then
        text = Engine:DescribeStep(step)
    else
        local verb = ACTION_WORDS[m.action] or m.action or L["Step"]
        text = (m.headline and m.headline ~= "") and (verb .. ": " .. m.headline) or verb
    end
    return text
end

-- Where they are compared with us, when we follow the same route.
function Party:Relation(m)
    local _, myIdx, myGuide = Engine:GetActiveStep()
    if myGuide and myGuide.id == m.guideId and myIdx then
        local d = m.idx - myIdx
        if d == 0 then return L["same step"] end
        if d == 1 then return L["one step ahead"] end
        if d == -1 then return L["one step behind"] end
        if d > 0 then return L["%d steps ahead"]:format(d) end
        return L["%d steps behind"]:format(-d)
    end
    if m.total and m.total > 0 then return L["step %d of %d"]:format(m.idx, m.total) end
    return nil
end

-- "Anna (12)" when their level isn't ours (4.5): handy for keeping in step.
function Party.NameWithLevel(name, level, myLevel)
    level = tonumber(level)
    if level and level > 0 and level ~= tonumber(myLevel) then return ("%s (%d)"):format(name, level) end
    return name
end

function Party:NoteLines()
    if not StepsOn() then return nil end
    local myLevel = UnitLevel and Engine.Plain(UnitLevel("player")) or nil
    self:Prune()
    local names = {}
    for name in pairs(self.members) do names[#names + 1] = name end
    if #names == 0 then return nil end
    table.sort(names)
    local lines = {}
    for _, name in ipairs(names) do
        local m = self.members[name]
        local rel = self:Relation(m)
        local text = (AetherGuide:ThemeText("|cff88ccff%s|r: %s")):format(Party.NameWithLevel(name, m.level, myLevel), self:Describe(m))
        if rel then text = text .. AetherGuide:ThemeText(" |cff8899aa(") .. rel .. ")|r" end
        lines[#lines + 1] = text
    end
    return table.concat(lines, "\n")
end

Engine:RegisterNoteLine("party", function() return Party:NoteLines() end, 80)

---------------------------------------------------------------------------
-- Sharing a quest with someone who doesn't have it
---------------------------------------------------------------------------
local function Pushable(qid)
    if C_QuestLog and C_QuestLog.IsPushableQuest then
        local ok, yes = pcall(C_QuestLog.IsPushableQuest, qid)
        if ok then return yes and true or false end
    end
    return true
end

-- Who in the group doesn't have quest qid. Members who use AetherGuide are
-- asked (and their answer counts); for the others the game is asked when it
-- can say (C_QuestLog.IsUnitOnQuest).
function Party:GetQuestAnswer(name,qid)
    local stamp=self.answerTimes[name] and self.answerTimes[name][qid]
    if not stamp or Now()-stamp>EXPIRE then return nil end
    return self.answers[name] and self.answers[name][qid]
end

function Party:Missing(qid)
    local missing, ask = {}, false
    for _, unit in ipairs(self:Units()) do
        local name = UnitShortName(unit)
        if name then
            local answer = self:GetQuestAnswer(name,qid)
            if answer == 0 then
                missing[#missing + 1] = name
            elseif answer == nil then
                if self.members[name] then
                    ask = true
                elseif C_QuestLog and C_QuestLog.IsUnitOnQuest then
                    local ok, on = pcall(C_QuestLog.IsUnitOnQuest, unit, qid)
                    if ok and on == false then missing[#missing + 1] = name end
                end
            end
        end
    end
    table.sort(missing)
    return missing, ask
end

function Party:Ask(qid)
    local channel = Comms:GroupChannel()
    if not channel then return end
    local now = Now()
    if askedAt[qid] and now - askedAt[qid] < ASK_AGAIN then return end
    askedAt[qid] = now
    Comms:Send("Q", tostring(qid), channel, nil, "ask" .. qid)
end

-- The quest we'd offer to share now, and who doesn't have it.
function Party:ShareCandidate()
    if not ShareOn() then return nil end
    local step = Engine:GetActiveStep()
    local qid = step and tonumber(step.questId)
    if not qid or qid <= 0 then return nil end
    if step.action ~= "COMPLETE" and step.action ~= "TURNIN" then return nil end
    if dismissed[qid] then return nil end
    if sharedAt[qid] and Now() - sharedAt[qid] < SHARE_AGAIN then return nil end
    if not (C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(qid)) then return nil end
    if not Pushable(qid) then return nil end
    local missing, ask = self:Missing(qid)
    if ask then self:Ask(qid) end
    if #missing == 0 then return nil end
    return qid, missing
end

function Party:ShareQuest(qid)
    if not C_QuestLog or not QuestLogPushQuest then return false end
    local idx = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(qid)
    if C_QuestLog.SetSelectedQuest then pcall(C_QuestLog.SetSelectedQuest, qid) end
    if SelectQuestLogEntry and idx then pcall(SelectQuestLogEntry, idx) end
    local ok = pcall(QuestLogPushQuest)
    sharedAt[qid] = Now()
    -- Their answers are stale now; ask again after they've had a moment.
    for _, a in pairs(self.answers) do a[qid] = nil end
    askedAt[qid] = nil
    self:HideNudge()
    return ok
end

function Party:Dismiss(qid)
    dismissed[qid] = true
    self:HideNudge()
end

local function QuestTitle(qid)
    return Engine:QuestTitle(qid) or L["Quest #%s"]:format(tostring(qid))
end

function Party:NudgeText(qid, missing)
    local who
    if #missing == 1 then
        who = missing[1]
    elseif #missing == 2 then
        who = L["%s and %s"]:format(missing[1], missing[2])
    else
        who = L["%d group members"]:format(#missing)
    end
    if #missing == 1 then
        return L["%s doesn't have %s yet."]:format(who, QuestTitle(qid))
    end
    return L["%s don't have %s yet."]:format(who, QuestTitle(qid))
end

-- The little bar above the tracker.
local nudge, nudgeText, nudgeQuest
local function BuildNudge()
    if nudge or not CreateFrame or not UIParent then return nudge end
    local tracker = _G.AetherGuideTrackerFrame
    if not tracker or not tracker.CreateFontString then return nil end
    nudge = CreateFrame("Frame", "AetherGuidePartyNudge", tracker, "BackdropTemplate")
    nudge:SetHeight(26)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(nudge, 0.88) end
    nudgeText = nudge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nudgeText:SetPoint("LEFT", 8, 0)
    nudgeText:SetPoint("RIGHT", -150, 0)
    nudgeText:SetJustifyH("LEFT")
    nudgeText:SetWordWrap(false)
    local make = Engine.CreateGlassButton
    if make then
        local later = make(nudge, 60, 20, L["Not now"])
        later:SetPoint("RIGHT", -4, 0)
        later:SetScript("OnClick", function() if nudgeQuest then Party:Dismiss(nudgeQuest) end end)
        local share = make(nudge, 80, 20, L["Share quest"])
        share:SetPoint("RIGHT", later, "LEFT", -4, 0)
        share:SetScript("OnClick", function() if nudgeQuest then Party:ShareQuest(nudgeQuest) end end)
    end
    nudge:Hide()
    return nudge
end

local function PlaceNudge()
    local tracker = _G.AetherGuideTrackerFrame
    local banner = _G.AetherGuideZoneBanner
    local above = (banner and banner:IsShown()) and banner or tracker
    nudge:ClearAllPoints()
    nudge:SetPoint("BOTTOMLEFT", above, "TOPLEFT", 0, 4)
    nudge:SetPoint("BOTTOMRIGHT", above, "TOPRIGHT", 0, 4)
end

function Party:ShowNudge(qid, missing)
    nudgeQuest = qid
    if not BuildNudge() then return end
    PlaceNudge()
    nudgeText:SetText(self:NudgeText(qid, missing))
    nudge:Show()
end

function Party:HideNudge()
    nudgeQuest = nil
    if nudge then nudge:Hide() end
end

function Party:NudgeQuest() return nudgeQuest end

function Party:CheckShare()
    local qid, missing = self:ShareCandidate()
    if qid then self:ShowNudge(qid, missing) else self:HideNudge() end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local wasInGroup = false
local f = AetherGuide:EventFrame("Party")
AetherGuide.SafeRegister(f, "GROUP_ROSTER_UPDATE")
AetherGuide.SafeRegister(f, "PLAYER_ENTERING_WORLD")
AetherGuide.SafeRegister(f, "QUEST_ACCEPTED")
AetherGuide.SafeRegister(f, "QUEST_REMOVED")
AetherGuide.SafeRegister(f, "QUEST_TURNED_IN")
f:SetScript("OnEvent", Engine:Guard("party", function(_, event)
    if event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        local inGroup = Comms:GroupChannel() ~= nil
        if not inGroup then
            if wasInGroup then Party:Clear() end
        else
            Party:Prune()
            Party:Hello()
        end
        wasInGroup = inGroup
    else
        -- Our quest log changed: tell the group again about quests they
        -- asked us about (they may be waiting to share one with us).
        local channel = Comms:GroupChannel()
        if channel then
            for qid in pairs(askedOfMe) do
                Comms:Send("A", ("%d^%d"):format(qid, Party:QuestState(qid)), channel, nil, "answer" .. qid)
            end
        end
        Party:ScheduleStatus()
    end
    Party:CheckShare()
end))

Engine:RegisterCallback("STEP_CHANGED", function()
    Party:ScheduleStatus()
    Party:CheckShare()
end)

Engine:RegisterSlash("party", function(rest)
    rest = (rest or ""):lower()
    if rest == "on" or rest == "off" then
        Engine:SetSetting("partySteps", rest == "on")
    end
    if Engine:GetSetting("partySteps") == false then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["leveling together is off. Turn it on with /ag party on."])
        return
    end
    if not Comms:GroupChannel() then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["you're not in a group."])
        return
    end
    Party:Hello()
    local lines = Party:NoteLines()
    if not lines then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["no one else in your group is using AetherGuide yet (or they haven't answered)."])
        return
    end
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["your group:"])
    for line in lines:gmatch("[^\n]+") do AetherGuide.Out("  " .. line) end
end, "see your group's steps; on or off")
