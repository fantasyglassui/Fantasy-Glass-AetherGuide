-- AetherGuide/QuestStories.lua
-- Quest story summaries (6.0, 6016): a short summary of each quest's story,
-- without spoilers you don't want.
--
-- The story is the game's own quest text, in your language: from your quest
-- log (GetQuestLogQuestText), from the quest giver's window while you read a
-- quest, and the ending when you hand it in. Nothing is written by us: the
-- summary is the text's opening sentence or two.
--
-- Spoilers: a quest's story shows only once this character has taken it (or
-- read it at the quest giver), unless you turn on "Stories of quests you
-- haven't taken". Endings show only for quests you've handed in.
--
-- With "Keep quest stories" on, the text is kept on your computer (at most
-- QS.CAP quests, oldest dropped) so the story of a chain can be read back
-- later: /ag story chain. /ag story clear forgets it.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QS = {}
E.QuestStories = QS

QS.CAP = 300
QS.MAX_TEXT = 800      -- letters of a quest's text kept
QS.SHORT = 220         -- letters a short summary may have
QS.session = {}        -- [quest] = { d, o, e, seen } read this session

E:RegisterSetting({
    key = "questStories", section = "quests", default = true,
    label = L["Quest story summaries"],
    tooltip = L["/ag story shows a short summary of a quest's story, from the quest's own text."],
})
E:RegisterSetting({
    key = "storyLine", section = "quests", default = false,
    label = L["Story under quest steps"],
    tooltip = L["Under a step for a quest you have, show the opening of its story."],
})
E:RegisterSetting({
    key = "storyLength", section = "quests", default = "short",
    label = L["Story summary length"],
    tooltip = L["How much of a quest's story the summary shows."],
    choices = { { value = "opening", label = L["First sentence"] }, { value = "short", label = L["A few lines"] } },
})
E:RegisterSetting({
    key = "storySpoilers", section = "quests", default = false,
    label = L["Stories of quests you haven't taken"],
    tooltip = L["Also show the story of quests this character hasn't taken yet, when another of your characters kept it. Off keeps them a surprise."],
})
E:RegisterSetting({
    key = "keepQuestStories", section = "quests", default = false,
    label = L["Keep quest stories"],
    tooltip = L["Keep the text of quests you read on your computer, so /ag story chain can tell a chain's story later. /ag story clear forgets it."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end

---------------------------------------------------------------------------
-- Summaries (pure)
---------------------------------------------------------------------------
function QS.Clean(text)
    text = tostring(text or "")
        :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        :gsub("%$[Bb]", " "):gsub("[\r\n]+", " "):gsub("%s+", " ")
        :gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

function QS.Sentences(text)
    local out = {}
    text = QS.Clean(text)
    local rest = text
    for s in (text .. " "):gmatch("(.-[%.!%?]+[\"']?)%s+") do
        s = s:gsub("^%s+", "")
        if s ~= "" then out[#out + 1] = s end
    end
    local used = table.concat(out, " ")
    rest = text:sub(#used + 1):gsub("^%s+", "")
    if rest ~= "" then out[#out + 1] = rest end
    return out
end

-- Cut at a word, with "..." when shortened. Pure.
function QS.Cut(text, n)
    if #text <= n then return text end
    local cut = text:sub(1, n - 3):gsub("%s+%S*$", "")
    return cut .. "..."
end

-- mode = "opening" (the first sentence) or "short" (as many as fit). Pure.
function QS.Summary(text, mode, maxLen)
    maxLen = maxLen or QS.SHORT
    local list = QS.Sentences(text)
    if #list == 0 then return nil end
    local out = list[1]
    if mode ~= "opening" then
        for i = 2, #list do
            if #out + 1 + #list[i] > maxLen then break end
            out = out .. " " .. list[i]
        end
    end
    return QS.Cut(out, maxLen)
end

---------------------------------------------------------------------------
-- Reading and keeping the text
---------------------------------------------------------------------------
local function Locale() return GetLocale and GetLocale() or "enUS" end

local function Cache()
    if type(AetherGuideDB) ~= "table" then return nil end
    if type(AetherGuideDB.storyCache) ~= "table" then AetherGuideDB.storyCache = {} end
    return AetherGuideDB.storyCache
end

-- Drops the oldest until the cache holds at most cap quests. Pure.
function QS.Trim(cache, cap)
    local list = {}
    for q, e in pairs(cache) do list[#list + 1] = { q = q, at = type(e) == "table" and tonumber(e.at) or 0 } end
    if #list <= cap then return cache end
    table.sort(list, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.q < b.q end)
    for i = 1, #list - cap do cache[list[i].q] = nil end
    return cache
end

-- Keeps what was read: part = "d" (story), "o" (objectives) or "e" (ending).
function QS:Note(q, part, text)
    q = tonumber(q)
    text = Plain(text)
    if not q or q <= 0 or type(text) ~= "string" then return end
    text = QS.Clean(text)
    if text == "" then return end
    text = text:sub(1, QS.MAX_TEXT)
    local s = self.session[q] or {}
    s[part] = text
    self.session[q] = s
    if E:GetSetting("keepQuestStories") then
        local c = Cache()
        if c then
            local e = type(c[q]) == "table" and c[q] or {}
            e[part], e.at, e.loc = text, time and time() or 0, Locale()
            c[q] = e
            QS.Trim(c, QS.CAP)
        end
    end
end

function QS.FromLog(q)
    if not (GetQuestLogIndexByID and SelectQuestLogEntry and GetQuestLogQuestText) then return nil end
    local idx = tonumber(Plain(GetQuestLogIndexByID(q)))
    if not idx or idx <= 0 then return nil end
    local before = GetQuestLogSelection and GetQuestLogSelection()
    SelectQuestLogEntry(idx)
    local d, o = GetQuestLogQuestText()
    if before and before > 0 then SelectQuestLogEntry(before) end
    d, o = Plain(d), Plain(o)
    if type(d) ~= "string" or d == "" then return nil end
    return d, o
end

local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) and true or false end

-- Has this character taken (or read) the quest?
function QS:Taken(q)
    return Done(q) or OnQuest(q) or (self.session[q] and self.session[q].seen) or false
end

-- The text known for a quest: { d, o, e } or nil.
function QS:Text(q)
    q = tonumber(q)
    if not q then return nil end
    local s = self.session[q]
    if s and s.d then return s end
    local d, o = QS.FromLog(q)
    if d then self:Note(q, "d", d); self:Note(q, "o", o) end
    s = self.session[q]
    if s and s.d then return s end
    local c = Cache()
    local e = c and c[q]
    if type(e) == "table" and e.d and (e.loc == nil or e.loc == Locale()) then return e end
    return nil
end

-- The summary for a quest, or nil and why not ("off", "spoiler", "unknown").
function QS:Story(q)
    if not E:GetSetting("questStories") then return nil, "off" end
    q = tonumber(q)
    if not q then return nil, "unknown" end
    if not self:Taken(q) and not E:GetSetting("storySpoilers") then return nil, "spoiler" end
    local t = self:Text(q)
    if not t then return nil, "unknown" end
    local mode = E:GetSetting("storyLength")
    local out = { story = QS.Summary(t.d, mode) }
    if t.e and Done(q) then out.ending = QS.Summary(t.e, mode) end
    return out
end

E:OnGameEvent("QUEST_DETAIL", "QuestStories", function()
    local q = tonumber(Plain(GetQuestID and GetQuestID()))
    if not q or q <= 0 then return end
    QS:Note(q, "d", GetQuestText and GetQuestText())
    QS:Note(q, "o", GetObjectiveText and GetObjectiveText())
    if QS.session[q] then QS.session[q].seen = true end
end)
E:OnGameEvent("QUEST_COMPLETE", "QuestStories", function()
    local q = tonumber(Plain(GetQuestID and GetQuestID()))
    if q and q > 0 then QS:Note(q, "e", GetRewardText and GetRewardText()) end
end)

---------------------------------------------------------------------------
-- Under the step, and /ag story
---------------------------------------------------------------------------
E:RegisterNoteLine("questStory", function(step)
    if not E:GetSetting("storyLine") or type(step) ~= "table" or not step.questId then return nil end
    local q = tonumber(step.questId)
    if not (OnQuest(q) or (QS.session[q] and QS.session[q].seen)) then return nil end
    local s = QS:Story(q)
    if not (s and s.story) then return nil end
    return E:ColorText("muted", (L["Story: %s"]):format(QS.Summary(s.story, "opening")))
end, 76)

local function Title(q) return E:QuestTitle(q) or ("#" .. q) end

local WHY = {
    off = L["Quest story summaries are off. Turn them on in the dashboard's settings, under Quests."],
    spoiler = L["You haven't taken %s yet, so its story stays a surprise."],
    unknown = L["We don't have the story of %s yet. It's read from your quest log or the quest giver."],
}

function QS:Say(q)
    local s, why = self:Story(q)
    if not s then return Say((WHY[why] or WHY.unknown):format(Title(q))) end
    Say(Title(q) .. ": " .. (s.story or ""))
    if s.ending then AetherGuide.Out("  " .. (L["How it ended: %s"]):format(s.ending)) end
end

-- The story so far of the chain a quest is in: lines.
function QS:ChainLines(q)
    local QC = E.QuestChains
    local chain = QC and QC.ChainFor and QC:ChainFor(q)
    if not chain then return nil end
    local lines = {}
    for i, c in ipairs(chain.quests) do
        local s, why = self:Story(c)
        if s and s.story then
            lines[#lines + 1] = ("%d. %s: %s"):format(i, Title(c), s.story)
            if s.ending then lines[#lines + 1] = "   " .. (L["How it ended: %s"]):format(s.ending) end
        elseif why == "spoiler" then
            lines[#lines + 1] = ("%d. %s"):format(i, (L["%s (not taken yet)"]):format(Title(c)))
            break
        else
            lines[#lines + 1] = ("%d. %s"):format(i, (L["%s (story not kept)"]):format(Title(c)))
        end
    end
    return lines
end

E:RegisterSlash("story", function(rest)
    rest = rest or ""
    local QI = E.QuestIntel
    if rest:match("^%s*clear") then
        if AetherGuideDB then AetherGuideDB.storyCache = {} end
        QS.session = {}
        return Say(L["Forgot the quest stories."])
    end
    local chainWord = rest:match("^%s*chain%s*(.*)$")
    local q = QI and QI.FindQuest(chainWord or rest) or (QI and QI.StepQuest())
    if not q then return Say(L["Name a quest: /ag story <quest name or id>, or /ag story chain."]) end
    if not E:GetSetting("questStories") then return Say(WHY.off) end
    if chainWord then
        local lines = QS:ChainLines(q)
        if not lines then return QS:Say(q) end
        Say(L["The story so far:"])
        for _, line in ipairs(lines) do AetherGuide.Out("  " .. line) end
        if not E:GetSetting("keepQuestStories") then Say(L["Turn on Keep quest stories to read back quests you've handed in."]) end
        return
    end
    QS:Say(q)
end, L["a short summary of a quest's story; /ag story chain tells the chain's story so far"])
