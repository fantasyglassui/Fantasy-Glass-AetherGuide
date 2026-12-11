-- AetherGuide/QuestLearn.lua
-- What a quest gives, learned in game (4.0; first for Mount Hyjal, whose data
-- says neither which quests are dailies nor how much reputation they give).
-- When you hand in a quest, the reputation gains the game reports right after
-- are saved for that quest, and a quest the quest window calls daily is saved
-- as daily. Saved for the account; accept and turn-in steps for that quest
-- then show it. Nothing is guessed: a quest you haven't done shows nothing.
-- 4.5: the money a hand-in paid is saved too (the game's turn-in event says
-- it), with your level then, so the Gold maker's questing guides show what
-- each quest paid you at 60.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local QL = {}
Engine.QuestLearn = QL
QL.WINDOW = 3 -- seconds after a turn-in in which a reputation gain counts for it

local function Store()
    if not AetherGuideDB then return {} end
    AetherGuideDB.questLearn = AetherGuideDB.questLearn or {}
    return AetherGuideDB.questLearn
end
local function Clock() return (GetTime and GetTime()) or (time and time()) or 0 end

-- A Lua pattern from the client's "Your %s reputation has increased by %d." line.
local function PatternFrom(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%d%%%$", "%%"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end
QL.PatternFrom = PatternFrom

-- (faction name, amount) from a reputation gain chat line, or nil.
function QL:ParseGain(msg)
    msg = Engine.Plain(msg)
    if type(msg) ~= "string" then return nil end
    local formats = { FACTION_STANDING_INCREASED or false, FACTION_STANDING_INCREASED_GENERIC or false,
        "Your %s reputation has increased by %d." }
    for _, fmt in ipairs(formats) do
        local p = fmt and PatternFrom(fmt)
        if p then
            local name, amount = msg:match(p)
            if name and tonumber(amount) then return name, tonumber(amount) end
        end
    end
    return nil
end

-- (faction name, amount) from a reputation loss chat line, or nil (7.0,
-- 7012/7014: a quest that lowers a standing is kept as a negative amount).
function QL:ParseLoss(msg)
    msg = Engine.Plain(msg)
    if type(msg) ~= "string" then return nil end
    local formats = { FACTION_STANDING_DECREASED or false, FACTION_STANDING_DECREASED_GENERIC or false,
        "Your %s reputation has decreased by %d." }
    for _, fmt in ipairs(formats) do
        local p = fmt and PatternFrom(fmt)
        if p then
            local name, amount = msg:match(p)
            if name and tonumber(amount) then return name, tonumber(amount) end
        end
    end
    return nil
end

function QL:TurnedIn(questId, at, money, level)
    questId = tonumber(questId)
    if not questId then return end
    self.last = { id = questId, at = at or Clock() }
    money = tonumber(money)
    if money and money > 0 then
        local e = Store()[questId] or {}
        e.money, e.moneyLevel = money, tonumber(level)
        Store()[questId] = e
    end
end

-- The money a quest paid last time (copper) and your level then, or nil.
function QL:Money(questId)
    local e = Store()[tonumber(questId) or 0]
    if e and e.money then return e.money, e.moneyLevel end
end

function QL:Gain(msg, at)
    local name, amount = self:ParseGain(msg)
    if not name then
        name, amount = self:ParseLoss(msg)
        if amount then amount = -amount end
    end
    local last = self.last
    if not name or not last or (at or Clock()) - last.at > self.WINDOW then return false end
    local e = Store()[last.id] or {}
    e.rep = e.rep or {}
    e.rep[name] = amount
    Store()[last.id] = e
    return true
end

function QL:MarkDaily(questId)
    questId = tonumber(questId)
    if not questId or questId <= 0 then return end
    local e = Store()[questId] or {}
    e.daily = true
    Store()[questId] = e
end

function QL:Line(questId)
    local e = Store()[tonumber(questId) or 0]
    if not e then return nil end
    local parts = {}
    if e.daily then parts[#parts + 1] = L["a daily quest"] end
    if e.money then
        local money = Engine.Alts and Engine.Alts.FormatMoney and Engine.Alts.FormatMoney(e.money) or (e.money .. "c")
        parts[#parts + 1] = e.moneyLevel and (L["paid %s at level %d"]):format(money, e.moneyLevel)
            or (L["paid %s"]):format(money)
    end
    if type(e.rep) == "table" then
        local names = {}
        for name in pairs(e.rep) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local n = tonumber(e.rep[name]) or 0
            parts[#parts + 1] = (n < 0 and "%d %s" or "+%d %s"):format(n, name)
        end
    end
    if #parts == 0 then return nil end
    return AetherGuide:ThemeText(L["|cff99ccffLearned in game:|r "]) .. table.concat(parts, ", ")
        .. ((e.rep or e.money) and L[" (what you got last time)"] or "")
end

Engine:RegisterNoteLine("questLearn", function(step)
    if type(step) ~= "table" or (step.action ~= "ACCEPT" and step.action ~= "TURNIN") then return nil end
    return QL:Line(step.questId)
end, 14)

local function CheckDaily()
    if not QuestIsDaily or not GetQuestID then return end
    local ok, daily = pcall(QuestIsDaily)
    if ok and Engine.Plain(daily) then QL:MarkDaily(Engine.Plain(GetQuestID())) end
end

local frame = AetherGuide:EventFrame("QuestLearn")
QL.frame = frame
for _, e in ipairs({ "QUEST_TURNED_IN", "CHAT_MSG_COMBAT_FACTION_CHANGE", "QUEST_DETAIL", "QUEST_COMPLETE" }) do
    AetherGuide.SafeRegister(frame, e)
end
frame:SetScript("OnEvent", Engine:Guard("questLearn", function(_, event, a, _, money)
    if event == "QUEST_TURNED_IN" then
        QL:TurnedIn(Engine.Plain(a), nil, Engine.Plain(money), UnitLevel and Engine.Plain(UnitLevel("player")))
    elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then QL:Gain(a)
    else CheckDaily() end
end))
