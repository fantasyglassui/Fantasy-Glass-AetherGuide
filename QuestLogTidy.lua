-- AetherGuide/QuestLogTidy.lua
-- Quest log tidy-up: lists quests in your log that are grey (too low to be
-- worth much) or not on your route, so you can make room. Each has a Drop
-- button that opens the game's own "Abandon quest?" box; nothing is ever
-- dropped without you saying yes there.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Tidy = {}
Engine.QuestLogTidy = Tidy

local function PlayerLevel()
    return math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0)
end

-- How many levels below you a quest can be before it turns grey.
local function GreyRange(level)
    if UnitQuestTrivialLevelRange then
        local r = UnitQuestTrivialLevelRange("player")
        if r then return r end
    end
    if GetQuestGreenRange then
        local r = GetQuestGreenRange("player")
        if r then return r end
    end
    -- The classic rule of thumb, when the game can't tell us.
    if level <= 5 then return 5 end
    if level <= 39 then return 5 + math.floor(level / 10) end
    return 1 + math.floor(level / 5)
end

function Tidy:IsGrey(questLevel, playerLevel)
    questLevel, playerLevel = tonumber(questLevel), playerLevel or PlayerLevel()
    if not questLevel or questLevel <= 0 then return false end
    return playerLevel - questLevel > GreyRange(playerLevel)
end

function Tidy:MaxQuests()
    if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then
        local n = C_QuestLog.GetMaxNumQuestsCanAccept()
        if n and n > 0 then return n end
    end
    return MAX_QUESTS or 20
end

-- Every quest in your log: { questID, title, level, index, complete }.
function Tidy:LogQuests()
    local out = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, (C_QuestLog.GetNumQuestLogEntries()) or 0 do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and not info.isHidden and info.questID then
                local complete = info.isComplete
                if complete == nil and C_QuestLog.IsComplete then complete = C_QuestLog.IsComplete(info.questID) end
                out[#out + 1] = { questID = info.questID, title = info.title, level = info.level,
                                  index = i, complete = complete and true or false }
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        for i = 1, (GetNumQuestLogEntries()) or 0 do
            local title, level, _, isHeader, _, isComplete, _, qid = GetQuestLogTitle(i)
            if not isHeader and qid then
                out[#out + 1] = { questID = qid, title = title, level = level, index = i,
                                  complete = isComplete == 1 or isComplete == true }
            end
        end
    end
    return out
end

-- Quests any of your guides hands in (a quest taken in one zone's guide is
-- often handed in by the next one). Built once per guide.
local handIns = setmetatable({}, { __mode = "k" })
local function HandIns(guide)
    local t = handIns[guide]
    if t then return t end
    t = {}
    for _, step in ipairs(guide.steps or {}) do
        local qid = tonumber(step.questId)
        if qid and step.action == "TURNIN" and Engine:IsStepApplicable(step) then t[qid] = true end
    end
    handIns[guide] = t
    return t
end

function Tidy:OnRoute(questID)
    local active = Engine:GetActiveGuide()
    if not active then return nil end
    if Engine:GetRouteQuestStep(questID, "TURNIN") or Engine:GetRouteQuestStep(questID, "ACCEPT") then
        return true
    end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    for _, entry in ipairs(Engine:GetQuestRouteEntries(questID)) do
        local guide, step = entry.guide, entry.guide.steps[entry.idx]
        if guide ~= active and (guide.faction == "Both" or guide.faction == faction)
            and step.action == "TURNIN" and Engine:IsStepApplicable(step) then return true end
    end
    return false
end

-- Quests you could drop, with why: { questID, title, level, index, why }.
-- Grey quests the route still hands in, and quests ready to hand in, stay off the list.
function Tidy:Candidates()
    local out = {}
    local hasGuide = Engine:GetActiveGuide() ~= nil
    local level = PlayerLevel()
    for _, q in ipairs(self:LogQuests()) do
        if not q.complete then
            local grey = self:IsGrey(q.level, level)
            local onRoute = self:OnRoute(q.questID)
            local why
            if hasGuide and not onRoute then
                why = grey and L["grey, and not on your route"] or L["not on your route"]
            elseif not hasGuide and grey then
                why = L["grey: gives little experience now"]
            end
            if why then
                q.why, q.grey = why, grey
                out[#out + 1] = q
            end
        end
    end
    -- Grey ones first, then lowest level.
    table.sort(out, function(a, b)
        if a.grey ~= b.grey then return a.grey end
        return (tonumber(a.level) or 0) < (tonumber(b.level) or 0)
    end)
    return out
end

-- Opens the game's own "Abandon quest?" box for this quest. The quest is
-- only dropped if you click yes there.
function Tidy:AskToDrop(q)
    if not q or not q.questID then return false end
    if C_QuestLog and C_QuestLog.SetSelectedQuest and C_QuestLog.SetAbandonQuest then
        C_QuestLog.SetSelectedQuest(q.questID)
        C_QuestLog.SetAbandonQuest()
    elseif SelectQuestLogEntry and SetAbandonQuest then
        SelectQuestLogEntry(q.index)
        SetAbandonQuest()
    else
        return false
    end
    local title = q.title
    if C_QuestLog and C_QuestLog.GetAbandonQuest and C_QuestLog.GetTitleForQuestID then
        title = C_QuestLog.GetTitleForQuestID(C_QuestLog.GetAbandonQuest()) or title
    elseif GetAbandonQuestName then
        title = GetAbandonQuestName() or title
    end
    if StaticPopup_Show then
        StaticPopup_Show("ABANDON_QUEST", title)
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local ROWS, ROW_H = 20, 20
local win, header, emptyText
local rows = {}

local function Build()
    if win then return win end
    win = CreateFrame("Frame", "AetherGuideQuestTidy", UIParent, "BackdropTemplate")
    win:SetSize(380, 80)
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    win:SetFrameStrata("DIALOG")
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:SetMovable(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(win, 0.92) end
    win:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideQuestTidy") end

    local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText(AetherGuide:ThemeText("|cff66d9ffAetherGuide|r ") .. L["quest log tidy-up"])

    header = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    header:SetPoint("TOPLEFT", 12, -28)
    header:SetPoint("RIGHT", -12, 0)
    header:SetJustifyH("LEFT")

    emptyText = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyText:SetPoint("TOPLEFT", 12, -50)
    emptyText:SetText(L["Nothing to drop: every quest in your log is worth keeping."])

    local make = Engine.CreateGlassButton
    if make then
        local close = make(win, 60, 20, L["Close"])
        close:SetPoint("BOTTOMRIGHT", -10, 8)
        close:SetScript("OnClick", function() win:Hide() end)
    end
    return win
end

local function Row(i)
    if rows[i] then return rows[i] end
    local r = {}
    r.text = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetJustifyH("LEFT")
    r.text:SetWidth(290)
    r.btn = Engine.CreateGlassButton and Engine.CreateGlassButton(win, 56, 18, L["Drop"])
    if r.btn then
        r.btn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Asks the game to abandon this quest. You'll be asked to confirm."], nil, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        r.btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    rows[i] = r
    return r
end

function Tidy:Refresh()
    if not win or not win:IsShown() then return end
    local list = self:Candidates()
    local count = #self:LogQuests()
    header:SetText((L["%d of %d quests in your log. %s"]):format(count, self:MaxQuests(),
        #list > 0 and L["These could go to make room:"] or ""))
    -- 7.0 (7013): how many slots the route ahead is short (QuestLogPlan.lua).
    local LP = Engine.QuestLogPlan
    local ok, plan = false, nil
    if LP then ok, plan = pcall(LP.Plan, LP) end
    local head = ok and plan and LP:Headline(plan)
    local shift = 0
    if head then
        header:SetText(header:GetText() .. "\n" .. AetherGuide:ThemeText("|cffffb366") .. head .. "|r")
        shift = 28
    end
    emptyText:ClearAllPoints()
    emptyText:SetPoint("TOPLEFT", 12, -50 - shift)
    emptyText:SetShown(#list == 0)
    for i = 1, math.max(#rows, math.min(#list, ROWS)) do
        local q = list[i]
        local r = Row(i)
        if q and i <= ROWS then
            local y = -48 - shift - (i - 1) * ROW_H
            r.text:ClearAllPoints()
            r.text:SetPoint("TOPLEFT", 12, y)
            r.text:SetText((AetherGuide:ThemeText("[%s] %s |cff999999(%s)|r")):format(tostring(q.level or "?"), q.title or "?", q.why))
            r.text:Show()
            if r.btn then
                r.btn:ClearAllPoints()
                r.btn:SetPoint("TOPRIGHT", -12, y + 2)
                r.btn:SetScript("OnClick", function() Tidy:AskToDrop(q) end)
                r.btn:Show()
            end
        else
            r.text:Hide()
            if r.btn then r.btn:Hide() end
        end
    end
    win:SetHeight(84 + shift + math.max(1, math.min(#list, ROWS)) * ROW_H)
end

function Tidy:Open()
    Build()
    win:Show()
    self:Refresh()
end

function Tidy:PrintList()
    local list = self:Candidates()
    AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r %d of %d quests in your log."])):format(#self:LogQuests(), self:MaxQuests()))
    if #list == 0 then AetherGuide.Out(L["  Nothing to drop: every quest in your log is worth keeping."]) end
    for _, q in ipairs(list) do
        AetherGuide.Out(("  [%s] %s (%s)"):format(tostring(q.level or "?"), q.title or "?", q.why))
    end
end

Engine:RegisterSlash("tidy", function(rest)
    -- 7.0 (7013): /ag tidy plan, the quest log capacity planner.
    if (rest or ""):lower():match("^%s*plan") and Engine.QuestLogPlan then return Engine.QuestLogPlan:Print() end
    if (rest or ""):lower() == "list" or not CreateFrame or not UIParent then
        Tidy:PrintList()
    else
        Tidy:Open()
    end
end, "quests you can drop to make room")

-- A tip when the log fills up, once each time it does.
local toldFull = false
function Tidy:CheckFull()
    local full = #self:LogQuests() >= self:MaxQuests()
    if not full then toldFull = false; return end
    if toldFull then return end
    toldFull = true
    local n = #self:Candidates()
    AetherGuide.Out((AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. AetherGuide:ThemeText(L["your quest log is full.%s Type |cffffd966/ag tidy|r to see them."]))
        :format(n > 0 and (L[" Quests that could go to make room: %d."]):format(n) or ""))
end

-- Quests that turn grey when you level up (4.5). Only those the route
-- doesn't hand in: a grey quest the route still uses stays worth keeping.
Engine:RegisterSetting({
    key = "greyQuestNote", section = "quests", default = false,
    label = "Say when quests turn grey",
    tooltip = "When you level up, name the quests in your log that just turned grey and aren't on your route, so you can drop them (/ag tidy).",
})

-- Quests that were not grey at level - 1 and are grey (and could go) at level.
function Tidy:TurnedGrey(level)
    level = tonumber(level)
    if not level then return {} end
    local out = {}
    for _, q in ipairs(self:Candidates()) do
        if q.grey and self:IsGrey(q.level, level) and not self:IsGrey(q.level, level - 1) then
            out[#out + 1] = q
        end
    end
    return out
end

function Tidy:LevelUp(level)
    if not Engine:GetSetting("greyQuestNote") then return nil end
    local list = self:TurnedGrey(level)
    if #list == 0 then return nil end
    local names = {}
    for _, q in ipairs(list) do names[#names + 1] = q.title or ("#" .. tostring(q.questID)) end
    local text = (L["these quests just turned grey and aren't on your route: %s. Type |cffffd966/ag tidy|r to drop them."])
        :format(table.concat(names, ", "))
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. AetherGuide:ThemeText(text))
    return text
end

local events = AetherGuide:EventFrame("QuestLogTidy")
AetherGuide.SafeRegister(events, "QUEST_LOG_UPDATE")
AetherGuide.SafeRegister(events, "QUEST_ACCEPTED")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
events:SetScript("OnEvent", Engine:Guard("quest tidy", function(_, event, a1)
    if event == "PLAYER_LEVEL_UP" then
        Tidy:LevelUp(Engine.Plain(a1))
        return
    end
    if event == "QUEST_ACCEPTED" then Tidy:CheckFull() end
    Tidy:Refresh()
end))
Engine:RegisterCallback("STEP_CHANGED", function() Tidy:Refresh() end)
