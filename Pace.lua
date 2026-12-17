-- AetherGuide/Pace.lua
-- Your pace, at a glance: experience per hour, time to the next level and a
-- rough time to 60, in a small glass window (/ag pace) or as a line under
-- the step. A short log of recent play sessions is kept for each character.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Pace = {}
Engine.Pace = Pace

Pace.TARGET_LEVEL = 60
Pace.LOG_SIZE = 8
Pace.MIN_SECONDS = 120       -- too soon to say before two minutes
Pace.SESSION_TRUST = 600     -- after ten minutes this session's pace is used alone

-- Experience needed to go from each level to the next. Used for levels the
-- character hasn't reached yet; levels the game has shown us are learned
-- (AetherGuideDB.xpToLevel) and take their place, so Forever's own numbers win.
Pace.XP_TABLE = {
    400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600,
    8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200,
    25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,
    50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700,
    95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500,
    153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800,
}

Pace.clock = function() return GetTime and GetTime() or os.clock() end
local function Now() return (time and time()) or (os and os.time and os.time()) or 0 end

---------------------------------------------------------------------------
-- Sums (pure, tested)
---------------------------------------------------------------------------
-- Experience an hour, or nil when there's too little to go on.
function Pace.Rate(xp, seconds)
    if not xp or not seconds or xp <= 0 or seconds < Pace.MIN_SECONDS then return nil end
    return xp * 3600 / seconds
end

function Pace.XPForLevel(level)
    local learned = AetherGuideDB and AetherGuideDB.xpToLevel and AetherGuideDB.xpToLevel[level]
    return tonumber(learned) or Pace.XP_TABLE[level]
end

-- Experience still needed to reach the target level.
function Pace.XPToReach(level, xp, maxXP, target)
    if not level or level >= target then return 0 end
    local need = math.max(0, (maxXP or Pace.XPForLevel(level) or 0) - (xp or 0))
    for l = level + 1, target - 1 do
        need = need + (Pace.XPForLevel(l) or 0)
    end
    return need
end

-- "2h 5m", "38m", "under a minute", or with days "3d 4h".
function Pace.FormatTime(seconds)
    if not seconds then return "--" end
    seconds = math.floor(seconds + 0.5)
    if seconds < 60 then return L["under a minute"] end
    local m = math.floor(seconds / 60)
    local h = math.floor(m / 60)
    local d = math.floor(h / 24)
    if d > 0 then return (L["%dd %dh"]):format(d, h % 24) end
    if h > 0 then return (L["%dh %dm"]):format(h, m % 60) end
    return ("%dm"):format(m)
end

function Pace.FormatXP(n)
    if not n then return "--" end
    if n >= 1000 then
        local s = ("%.1fk"):format(n / 1000)
        return (s:gsub("%.0k$", "k"))
    end
    return tostring(math.floor(n + 0.5))
end

---------------------------------------------------------------------------
-- The session
---------------------------------------------------------------------------
local session

local function PlayerXP()
    local level = UnitLevel and UnitLevel("player") or 1
    local xp = UnitXP and AetherGuide.Plain(UnitXP("player")) or 0
    local maxXP = UnitXPMax and AetherGuide.Plain(UnitXPMax("player")) or 0
    return level, xp, maxXP
end

local function Learn(level, maxXP)
    if not (AetherGuideDB and level and maxXP and maxXP > 0) then return end
    AetherGuideDB.xpToLevel = AetherGuideDB.xpToLevel or {}
    AetherGuideDB.xpToLevel[level] = maxXP
end

function Pace:Start()
    local level, xp, maxXP = PlayerXP()
    Learn(level, maxXP)
    session = {
        id = Now(), started = self.clock(), xp = 0, qxp = 0,
        fromLevel = level, level = level, lastXP = xp, lastMax = maxXP,
    }
    return session
end

function Pace:Session() return session end

-- Count the experience gained since the last look, across level-ups.
function Pace:Update()
    if not session then self:Start() end
    local level, xp, maxXP = PlayerXP()
    local gained = 0
    if level > session.level then
        gained = math.max(0, (session.lastMax or 0) - (session.lastXP or 0)) + xp
        for l = session.level + 1, level - 1 do gained = gained + (self.XPForLevel(l) or 0) end
    elseif level == session.level and xp >= (session.lastXP or 0) then
        gained = xp - (session.lastXP or 0)
    end
    session.xp = session.xp + gained
    session.level, session.lastXP, session.lastMax = level, xp, maxXP
    Learn(level, maxXP)
    return gained
end

function Pace:SessionSeconds()
    return session and math.max(0, self.clock() - session.started) or 0
end

local function Log()
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB.paceLog = AetherGuideCharDB.paceLog or {}
    return AetherGuideCharDB.paceLog
end
Pace.Log = Log

-- Write this session into the log (newest first). Sessions with no
-- experience aren't kept.
function Pace:SaveSession()
    if not session or (session.xp <= 0 and (session.quests or 0) <= 0) then return end
    local log = Log()
    local entry = {
        id = session.id, date = session.id, seconds = math.floor(self:SessionSeconds()),
        xp = session.xp, fromLevel = session.fromLevel, toLevel = session.level,
        quests = session.quests or 0,   -- counted by Rest.lua
        qxp = session.qxp or 0,         -- 10-109: the experience of those hand-ins alone
    }
    -- 9.0 (9158): this session's time by kind (PaceLog.lua), to compare like with like.
    local PL = Engine.PaceLog
    if PL and type(PL.session) == "table" and next(PL.session) then
        entry.cats = {}
        for k, v in pairs(PL.session) do entry.cats[k] = v end
    end
    if log[1] and log[1].id == session.id then
        log[1] = entry
    else
        table.insert(log, 1, entry)
    end
    while #log > self.LOG_SIZE do table.remove(log) end
end

-- The pace to estimate with: this session once it has run a while,
-- otherwise this session and the logged ones together.
function Pace:EstimateRate()
    local seconds, xp = self:SessionSeconds(), session and session.xp or 0
    if seconds >= self.SESSION_TRUST and xp > 0 then
        return self.Rate(xp, seconds), L["this session"]
    end
    local totalXP, totalSec = xp, seconds
    for _, e in ipairs(Log()) do
        if not (session and e.id == session.id) then
            totalXP, totalSec = totalXP + (e.xp or 0), totalSec + (e.seconds or 0)
        end
    end
    local rate = self.Rate(totalXP, totalSec)
    if rate and totalSec > seconds then return rate, L["recent sessions"] end
    return rate, L["this session"]
end

-- 10-109: experience an hour from quest hand-ins alone (the experience the
-- game reports for each QUEST_TURNED_IN), so it compares fairly with a
-- chapter's quest-experience forecast: this session once it has run a
-- while, else with the logged sessions that counted it (older sessions
-- didn't, and are left out). nil when no hand-in experience was seen.
function Pace:AddQuestXP(xp)
    xp = tonumber(xp)
    if not xp or xp ~= xp or xp <= 0 or xp == math.huge then return end
    if not session then self:Start() end
    session.qxp = (session.qxp or 0) + math.floor(xp + 0.5)
end

function Pace:EstimateQuestRate()
    local seconds, qxp = self:SessionSeconds(), session and session.qxp or 0
    if seconds >= self.SESSION_TRUST and qxp > 0 then return self.Rate(qxp, seconds) end
    local totalXP, totalSec = qxp, seconds
    for _, e in ipairs(Log()) do
        if not (session and e.id == session.id) and type(e.qxp) == "number" then
            totalXP, totalSec = totalXP + e.qxp, totalSec + (tonumber(e.seconds) or 0)
        end
    end
    return self.Rate(totalXP, totalSec)
end

-- Everything the window and note line show.
function Pace:Summary()
    local level, xp, maxXP = PlayerXP()
    local rate, basis = self:EstimateRate()
    local s = {
        level = level, rate = rate, basis = basis,
        sessionSeconds = self:SessionSeconds(), sessionXP = session and session.xp or 0,
        maxLevel = level >= self.TARGET_LEVEL or (maxXP or 0) <= 0,
    }
    if rate and not s.maxLevel then
        s.toNext = math.max(0, maxXP - xp) / rate * 3600
        s.toTarget = self.XPToReach(level, xp, maxXP, self.TARGET_LEVEL) / rate * 3600
    end
    return s
end

-- "about 2 h to 30" at your pace, or nil (no pace yet, or already there).
function Pace:TimeToLevelText(target)
    local level, xp, maxXP = PlayerXP()
    if not target or level >= target or (maxXP or 0) <= 0 then return nil end
    local rate = self:EstimateRate()
    if not rate or rate <= 0 then return nil end
    local seconds = self.XPToReach(level, xp, maxXP, target) / rate * 3600
    return (L["about %s to %d"]):format(self.FormatTime(seconds), target)
end

function Pace:NoteLine()
    local s = self:Summary()
    if s.maxLevel then return nil end
    if not s.rate then return AetherGuide:ThemeText(L["|cff99aabbPace: working it out (play a few minutes)|r"]) end
    return (AetherGuide:ThemeText(L["|cff99aabbPace: %s XP an hour, next level in %s|r"])):format(self.FormatXP(s.rate), self.FormatTime(s.toNext))
end

local function SessionLine(e)
    local when = (Engine.Dates and e.date) and Engine.Dates:Date(e.date) or ""
    local levels = (e.fromLevel and e.toLevel and e.toLevel > e.fromLevel)
        and (L[", level %d to %d"]):format(e.fromLevel, e.toLevel) or (e.toLevel and (", level %d"):format(e.toLevel) or "")
    local rate = Pace.Rate(e.xp, e.seconds)
    local quests = (e.quests or 0) > 0 and (L[", %d quests"]):format(e.quests) or ""
    return ("%s  %s, %s XP%s%s%s"):format(when, Pace.FormatTime(e.seconds), Pace.FormatXP(e.xp), levels, quests,
        rate and (" (" .. Pace.FormatXP(rate) .. "/h)") or "")
end
Pace.SessionLine = SessionLine

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local panel

local function Refresh()
    if not (panel and panel:IsShown()) then return end
    local s = Pace:Summary()
    if s.maxLevel then
        panel.lines[1]:SetText(L["You're at the top level. Well done!"])
        panel.lines[2]:SetText("")
        panel.lines[3]:SetText("")
    else
        panel.lines[1]:SetText((AetherGuide:ThemeText(L["XP an hour: |cffffffff%s|r"])):format(Pace.FormatXP(s.rate)))
        panel.lines[2]:SetText((AetherGuide:ThemeText(L["Next level in: |cffffffff%s|r"])):format(s.rate and Pace.FormatTime(s.toNext) or L["play a few minutes"]))
        panel.lines[3]:SetText((AetherGuide:ThemeText(L["Level %d in: |cffffffff%s|r"])):format(Pace.TARGET_LEVEL,
            s.rate and (L["about %s of play"]):format(Pace.FormatTime(s.toTarget)) or "--"))
    end
    panel.lines[4]:SetText((AetherGuide:ThemeText(L["|cff99aabbThis session: %s, %s XP%s|r"])):format(Pace.FormatTime(s.sessionSeconds),
        Pace.FormatXP(s.sessionXP), s.rate and (L[" (pace from "] .. s.basis .. ")") or ""))
    local items = {}
    for _, e in ipairs(Log()) do items[#items + 1] = { text = SessionLine(e) } end
    if #items == 0 then items[1] = { text = AetherGuide:ThemeText(L["|cff99aabbNo sessions saved yet.|r"]) } end
    panel.log:SetItems(items)
end

local function EnsurePanel()
    if panel or not (Engine.Panels and Engine.ApplyGlassStyle) then return panel end
    local P = Engine.Panels
    panel = P:Create({ name = "AetherGuidePacePanel", key = "pace", title = L["Your pace"], width = 280, height = 196,
        point = { "TOPLEFT", UIParent, "TOPLEFT", 440, -180 }, escCloses = false, alpha = 0.8 })
    panel.lines = {}
    for i = 1, 4 do
        local fs = P:Text(panel)
        fs:SetPoint("TOPLEFT", 10, -12 - i * 16)
        fs:SetPoint("RIGHT", -10, 0)
        panel.lines[i] = fs
    end
    local head = P:Text(panel, "GameFontNormalSmall")
    head:SetPoint("TOPLEFT", 10, -102)
    head:SetText(L["Recent sessions"])
    panel.log = P:List(panel, 4, 16)
    panel.log:SetPoint("TOPLEFT", 6, -116)
    panel.log:SetPoint("RIGHT", -6, 0)
    panel.log:SetHeight(64)
    local elapsed = 0
    panel:SetScript("OnUpdate", function(_, e)
        elapsed = elapsed + (e or 0)
        if elapsed >= 1 then elapsed = 0; Refresh() end
    end)
    if panel.closeBtn then
        panel.closeBtn:SetScript("OnClick", function() Engine:SetSetting("pacePanel", false) end)
    end
    return panel
end

local function ShowPanel(show)
    if show then
        if EnsurePanel() then panel:Show(); Refresh() end
    elseif panel then
        panel:Hide()
    end
end

---------------------------------------------------------------------------
-- Settings, events, slash
---------------------------------------------------------------------------
Engine:RegisterSetting({ key = "pacePanel", section = "display", label = "Pace window", default = false,
    tooltip = "A small window with your experience an hour, time to the next level and a rough time to 60.",
    onChange = function(v) ShowPanel(v) end })
Engine:RegisterSetting({ key = "paceNote", section = "display", label = "Pace under the step", default = false,
    tooltip = "Adds a line under the step note with your experience an hour and time to the next level." })

Engine:RegisterNoteLine("pace", function()
    if not Engine:GetSetting("paceNote") then return nil end
    return Pace:NoteLine()
end, 80)

local events = AetherGuide:EventFrame("Pace")
AetherGuide.SafeRegister(events, "PLAYER_XP_UPDATE")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
AetherGuide.SafeRegister(events, "QUEST_TURNED_IN")
events:SetScript("OnEvent", Engine:Guard("pace", function(_, event, _, xp)
    if event == "QUEST_TURNED_IN" then
        -- 10-109: the hand-in's experience, as the game reports it.
        Pace:AddQuestXP(Engine.Plain(xp))
        return
    end
    if event == "PLAYER_LOGOUT" then
        Pace:Update()
        Pace:SaveSession()
        return
    end
    Pace:Update()
    Refresh()
end))

-- Saved every minute, so a crash or lost connection still keeps the session.
Engine.Every(60, function() pcall(Pace.SaveSession, Pace) end, events)

Engine:RegisterCallback("ENGINE_READY", function()
    Pace:Start()
    if Engine:GetSetting("pacePanel") then ShowPanel(true) end
end)

Engine:RegisterSlash("pace", function(rest)
    rest = (rest or ""):lower()
    -- 9.0 (9153, 9156, 9158): /ag pace range, downtime, compare (CampaignContinuity.lua).
    local CC = Engine.CampaignContinuity
    local word, after = rest:match("^%s*(%S+)%s*(.-)%s*$")
    if CC and CC.PaceWords and word and CC.PaceWords[word] then return CC.PaceWords[word](after) end
    if rest == "log" then
        AetherGuide.Out(AetherGuide:ThemeText(L["|cff66d9ffAetherGuide, recent sessions:|r"]))
        local log = Log()
        if #log == 0 then AetherGuide.Out(L["  None saved yet."]) end
        for _, e in ipairs(log) do AetherGuide.Out("  " .. SessionLine(e)) end
        return
    elseif rest == "reset" then
        if AetherGuideCharDB then AetherGuideCharDB.paceLog = {} end
        Pace:Start()
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["pace and session log cleared for this character."])
        Refresh()
        return
    end
    Engine:SetSetting("pacePanel", not Engine:GetSetting("pacePanel"))
    if not Engine.Panels or not Engine.ApplyGlassStyle then
        local s = Pace:Summary()
        AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide pace:|r %s XP an hour, next level in %s."])):format(Pace.FormatXP(s.rate),
            s.rate and Pace.FormatTime(s.toNext) or "--"))
    end
end, "your experience an hour; /ag pace log, reset, range, downtime, compare")
