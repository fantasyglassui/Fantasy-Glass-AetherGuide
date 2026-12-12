-- AetherGuide/QuestRecovery.lua
-- Quest abandonment recovery (6.0, 6013): abandoned a quest by mistake? Right
-- after you abandon one, a line in chat says who gives it and where (the
-- NPC reference), what it needs first and where your route picks it up, so
-- you can go back for it. /ag recover lists the ones you abandoned this
-- session (or, with "Remember abandoned quests" on, the last 20 kept for
-- this character) and /ag recover 1 points the arrow to the quest giver.
--
-- It watches the game's own AbandonQuest with hooksecurefunc: nothing is
-- replaced and nothing is stopped.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QR = {}
E.QuestRecovery = QR

QR.CAP = 20
QR.session = {}   -- this session's: { { id, title, at } }, newest last

E:RegisterSetting({
    key = "abandonRecovery", section = "quests", default = true,
    label = L["Help after abandoning a quest"],
    tooltip = L["When you abandon a quest, say who gives it and where, so you can get it back. /ag recover lists them."],
})
E:RegisterSetting({
    key = "keepAbandoned", section = "quests", default = false,
    label = L["Remember abandoned quests"],
    tooltip = L["Keep the last 20 quests you abandoned on this character between sessions, for /ag recover. /ag recover clear forgets them."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end

local function Saved()
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return nil end
    if type(cdb.abandonLog) ~= "table" then cdb.abandonLog = {} end
    return cdb.abandonLog
end

-- Adds one to a list, newest last, the same quest once, at most cap. Pure.
function QR.Push(list, entry, cap)
    for i = #list, 1, -1 do
        if list[i].id == entry.id then table.remove(list, i) end
    end
    list[#list + 1] = entry
    while #list > (cap or QR.CAP) do table.remove(list, 1) end
    return list
end

-- The abandoned quests to show, newest first.
function QR:List()
    local src = (E:GetSetting("keepAbandoned") and Saved()) or self.session
    local out = {}
    for i = #src, 1, -1 do out[#out + 1] = src[i] end
    return out
end

---------------------------------------------------------------------------
-- How to get it back
---------------------------------------------------------------------------

-- facts = { title, givers = { { name, map, x, y, mapName } }, needs = {
-- titles not done }, routeStep, done } -> lines. Pure.
function QR.Lines(facts)
    local lines = {}
    local g = facts.givers and facts.givers[1]
    if facts.done then
        lines[#lines + 1] = (L["%s is done on this character."]):format(facts.title)
        return lines
    end
    if g and g.map then
        lines[#lines + 1] = (L["To get %s back, talk to %s in %s (%.0f, %.0f)."]):format(facts.title, g.name, g.mapName or "?", g.x, g.y)
    elseif g then
        lines[#lines + 1] = (L["To get %s back, talk to %s."]):format(facts.title, g.name)
    else
        lines[#lines + 1] = (L["We don't know who gives %s. Look where you first took it."]):format(facts.title)
    end
    if facts.needs and #facts.needs > 0 then
        lines[#lines + 1] = (L["It needs these done first: %s."]):format(table.concat(facts.needs, ", "))
    end
    if facts.routeStep then
        lines[#lines + 1] = (L["Your route picks it up at step %d."]):format(facts.routeStep)
    end
    lines[#lines + 1] = L["Its objectives start over."]
    return lines
end

function QR:Facts(q, title)
    local QI = E.QuestIntel
    local facts = { title = title or E:QuestTitle(q) or ("#" .. q), givers = {}, needs = {} }
    facts.done = E.IsQuestDone and E:IsQuestDone(q) or false
    local here = QI and QI.Here and QI.Here()
    if QI then
        for _, g in ipairs(QI:Givers(q, here)) do
            g.mapName = g.map and QI.MapName(g.map)
            facts.givers[#facts.givers + 1] = g
        end
        local ref = QI.Ref(q)
        for _, p in ipairs(ref and ref.pre or {}) do
            if not (E.IsQuestDone and E:IsQuestDone(p)) then facts.needs[#facts.needs + 1] = QI.Title(p) end
        end
    end
    local _, idx = E:GetRouteQuestStep(q, "ACCEPT")
    facts.routeStep = idx
    return facts
end

-- Says how to get a quest back; waits for the quest giver data if needed.
function QR:Tell(q, title)
    local QI = E.QuestIntel
    if QI and not QI:Ready(true) then
        self.waiting = self.waiting or {}
        self.waiting[#self.waiting + 1] = { id = q, title = title }
        return
    end
    for _, line in ipairs(QR.Lines(self:Facts(q, title))) do Say(line) end
end

E:RegisterCallback("QUEST_GIVERS_READY", function()
    local w = QR.waiting
    QR.waiting = nil
    for _, e in ipairs(w or {}) do QR:Tell(e.id, e.title) end
end)

---------------------------------------------------------------------------
-- Seeing you abandon a quest
---------------------------------------------------------------------------
local pending -- { id, title } chosen with SetAbandonQuest

local function SelectedQuest()
    local id, title
    if C_QuestLog and C_QuestLog.GetAbandonQuest then id = tonumber(Plain(C_QuestLog.GetAbandonQuest())) end
    if GetAbandonQuestName then title = Plain(GetAbandonQuestName()) end
    if not id and GetQuestLogSelection then
        local idx = tonumber(Plain(GetQuestLogSelection()))
        if idx and idx > 0 then
            if C_QuestLog and C_QuestLog.GetInfo then
                local info = C_QuestLog.GetInfo(idx)
                id = info and tonumber(Plain(info.questID))
                title = title or (info and Plain(info.title))
            elseif GetQuestLogTitle then
                local t, _, _, _, _, _, _, qid = GetQuestLogTitle(idx)
                id, title = tonumber(Plain(qid)), title or Plain(t)
            end
        end
    end
    if type(title) ~= "string" or title == "" then title = nil end
    return id, title
end

function QR:Abandoned(id, title)
    id = tonumber(id)
    if not id or id <= 0 then return end
    local entry = { id = id, title = title or E:QuestTitle(id), at = time and time() or 0 }
    QR.Push(self.session, entry, QR.CAP)
    if E:GetSetting("keepAbandoned") then QR.Push(Saved(), entry, QR.CAP) end
    if E:GetSetting("abandonRecovery") then
        Say((L["You abandoned %s."]):format(entry.title or ("#" .. id)))
        self:Tell(id, entry.title)
        Say(L["/ag recover 1 points the arrow to the quest giver."])
    end
end

if hooksecurefunc then
    if type(SetAbandonQuest) == "function" then
        hooksecurefunc("SetAbandonQuest", E:Guard("quest recovery", function()
            local id, title = SelectedQuest()
            pending = id and { id = id, title = title } or nil
        end))
    end
    if type(AbandonQuest) == "function" then
        hooksecurefunc("AbandonQuest", E:Guard("quest recovery", function()
            local p = pending
            pending = nil
            if not p then
                local id, title = SelectedQuest()
                p = id and { id = id, title = title }
            end
            if p then QR:Abandoned(p.id, p.title) end
        end))
    end
end

---------------------------------------------------------------------------
-- /ag recover
---------------------------------------------------------------------------
E:RegisterSlash("recover", function(rest)
    rest = rest or ""
    -- 7.0 (7019): /ag recover failed, quests that failed (QuestFailure.lua).
    local failedRest = rest:match("^%s*failed%s*(.*)$")
    if failedRest and E.QuestFailure then return E.QuestFailure:Slash(failedRest) end
    if rest:match("^%s*clear") then
        QR.session = {}
        if AetherGuideCharDB then AetherGuideCharDB.abandonLog = {} end
        return Say(L["Forgot the quests you abandoned."])
    end
    local list = QR:List()
    local QI = E.QuestIntel
    local n = tonumber(rest:match("^%s*(%d+)%s*$"))
    local q
    if n and n <= #list then q = list[n].id
    elseif rest:match("%S") then q = QI and QI.FindQuest(rest) end
    if q then
        if QI and not QI:Ready(true) then return Say(L["Reading the quest giver data. Try again in a moment."]) end
        local facts = QR:Facts(q, n and list[n] and list[n].title)
        for _, line in ipairs(QR.Lines(facts)) do Say(line) end
        local g = facts.givers[1]
        if g and g.map and not facts.done then
            QI.Arrow(g.map, g.x, g.y)
            Say((L["The arrow points to %s."]):format(g.name))
        end
        return
    end
    if #list == 0 then return Say(L["You haven't abandoned a quest. /ag recover <quest name> says where to get any quest."]) end
    Say(L["Quests you abandoned (newest first):"])
    for i, e in ipairs(list) do
        if i > 10 then break end
        local done = E.IsQuestDone and E:IsQuestDone(e.id)
        local state = (C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(e.id)) and L["back in your quest log"]
            or done and L["done"] or L["not taken again"]
        AetherGuide.Out(("  %d. %s (%s)"):format(i, e.title or E:QuestTitle(e.id) or ("#" .. e.id), state))
    end
    Say(L["/ag recover 1 says where to get the first one back and points the arrow there."])
end, L["get an abandoned quest back: who gives it and where; /ag recover clear forgets the list"])
