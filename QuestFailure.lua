-- AetherGuide/QuestFailure.lua
-- Quest failure recovery (7.0, 7019), on top of abandoned-quest recovery
-- (QuestRecovery.lua) and the escort helper (Escorts.lua): when a quest in
-- your log fails (the escort died, the timer ran out, the event ended),
-- chat says what happened and how to take it again: drop it, then go back
-- to the quest giver (from the NPC reference, with the arrow), with what to
-- get ready first for escorts and timed quests.
--   * Under the step of a failed quest: a line that says so.
--   * The side panel: a Recover button while a quest in your log has failed.
--   * /ag recover failed       the failed quests in your log
--   * /ag recover failed 1     how to get the first one back: opens the
--                              game's own abandon box and points the arrow
-- The Adventure Director gets "take it again" for each one. Nothing is
-- saved: the failed quests are read from your quest log.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QFl = {}
E.QuestFailure = QFl

QFl.CAP = 20
QFl.told = {}     -- [quest] = true once chat has said it failed (this session)
QFl.timed = {}    -- [quest] = true for quests seen with a timer (this session)
QFl.kinds = {}    -- [quest] = "escort" when the escort helper saw them die

E:RegisterSetting({
    key = "questFailureHelp", section = "quests", default = true,
    label = L["Help when a quest fails"],
    tooltip = L["When a quest in your log fails, say how to take it again: who gives it, where, and what to get ready first. /ag recover failed lists them."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end

---------------------------------------------------------------------------
-- What to say (pure)
---------------------------------------------------------------------------

-- facts = { title, kind ("escort", "timed" or nil), giver = { name, mapName,
-- x, y } or nil, routeStep, needs = { titles } }. Returns lines. Pure.
function QFl.Lines(facts)
    local lines = {}
    if facts.kind == "escort" then
        lines[#lines + 1] = (L["%s failed: the one you escorted didn't make it."]):format(facts.title)
    elseif facts.kind == "timed" then
        lines[#lines + 1] = (L["%s failed: the time ran out."]):format(facts.title)
    else
        lines[#lines + 1] = (L["%s failed."]):format(facts.title)
    end
    local g = facts.giver
    local where
    if g and g.x then where = (L["%s in %s (%.0f, %.0f)"]):format(g.name, g.mapName or "?", g.x, g.y)
    elseif g then where = g.name end
    if where then
        lines[#lines + 1] = (L["Abandon it, then take it again from %s."]):format(where)
    else
        lines[#lines + 1] = L["Abandon it, then take it again where you first took it."]
    end
    if facts.kind == "escort" then
        lines[#lines + 1] = L["If they aren't there yet, wait for them to come back. Rest to full first and stay close to them."]
    elseif facts.kind == "timed" then
        lines[#lines + 1] = L["The timer starts again when you take it: be ready to go first, and don't take another timed quest with it."]
    end
    if facts.needs and #facts.needs > 0 then
        lines[#lines + 1] = (L["It needs these done first: %s."]):format(table.concat(facts.needs, ", "))
    end
    if facts.routeStep then lines[#lines + 1] = (L["Your route picks it up at step %d."]):format(facts.routeStep) end
    return lines
end

-- The quests that failed, newly: failedNow = { ids }; told = { [q] = true }.
-- Returns the new ones and forgets told quests that aren't failed now. Pure.
function QFl.New(failedNow, told)
    local now, out = {}, {}
    for _, q in ipairs(failedNow) do
        now[q] = true
        if not told[q] then out[#out + 1] = q end
    end
    for q in pairs(told) do if not now[q] then told[q] = nil end end
    return out
end

---------------------------------------------------------------------------
-- Your quest log
---------------------------------------------------------------------------

-- The failed quests in your log: { { id, title, index } }.
function QFl.Failed()
    local out = {}
    if GetNumQuestLogEntries and GetQuestLogTitle then
        for i = 1, tonumber(Plain(GetNumQuestLogEntries())) or 0 do
            local title, _, _, isHeader, _, isComplete, _, qid = GetQuestLogTitle(i)
            qid = tonumber(Plain(qid))
            local failed = Plain(isComplete) == -1
            if not failed and qid and C_QuestLog and C_QuestLog.IsFailed then
                local ok, v = pcall(C_QuestLog.IsFailed, qid)
                failed = ok and Plain(v) and true or false
            end
            if not Plain(isHeader) and qid and failed then out[#out + 1] = { id = qid, title = Plain(title), index = i } end
        end
    elseif C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.IsFailed then
        for i = 1, tonumber(Plain(C_QuestLog.GetNumQuestLogEntries())) or 0 do
            local info = C_QuestLog.GetInfo(i)
            local qid = info and not Plain(info.isHeader) and tonumber(Plain(info.questID))
            if qid then
                local ok, v = pcall(C_QuestLog.IsFailed, qid)
                if ok and Plain(v) then out[#out + 1] = { id = qid, title = Plain(info.title), index = i } end
            end
        end
    end
    return out
end

function QFl:Kind(q)
    if self.kinds[q] then return self.kinds[q] end
    local ES = E.Escorts
    if ES and ES.IsEscort and ES:IsEscort(q) then return "escort" end
    if self.timed[q] then return "timed" end
    return nil
end

function QFl:Facts(q, title)
    local QR = E.QuestRecovery
    local base = QR and QR.Facts and QR:Facts(q, title) or { title = title or Title(q), givers = {}, needs = {} }
    return { title = base.title, kind = self:Kind(q), giver = base.givers and base.givers[1],
        routeStep = base.routeStep, needs = base.needs }
end

function QFl:Tell(q, title)
    local QI = E.QuestIntel
    if QI and QI.Ready and not QI:Ready(true) and not QI.noData then
        self.waiting = self.waiting or {}
        self.waiting[#self.waiting + 1] = { id = q, title = title }
        return
    end
    for _, line in ipairs(QFl.Lines(self:Facts(q, title))) do Say(line) end
    Say(L["/ag recover failed 1 opens the game's abandon box and points the arrow to the quest giver."])
end

E:RegisterCallback("QUEST_GIVERS_READY", function()
    local w = QFl.waiting
    QFl.waiting = nil
    for _, e in ipairs(w or {}) do QFl:Tell(e.id, e.title) end
end)

-- The escort helper saw the one you escort die (Escorts.lua).
function QFl:EscortDied(q)
    q = tonumber(q)
    if not q then return end
    self.kinds[q] = "escort"
end

function QFl:Scan()
    local QX = E.QuestConflicts
    for _, q in ipairs(QX and QX.TimedIds and QX.TimedIds() or {}) do
        if not self.timed[q] then
            local n = 0
            for _ in pairs(self.timed) do n = n + 1 end
            if n < QFl.CAP then self.timed[q] = true end
        end
    end
    local list = QFl.Failed()
    local ids, titles = {}, {}
    for _, f in ipairs(list) do ids[#ids + 1] = f.id; titles[f.id] = f.title end
    local new = QFl.New(ids, self.told)
    for _, q in ipairs(new) do
        self.told[q] = true
        if E:GetSetting("questFailureHelp") then self:Tell(q, titles[q]) end
    end
    self.count = #list
    return new
end

local dirty = true
E:OnGameEvent("QUEST_LOG_UPDATE", "QuestFailure", function() dirty = true end)
E:RegisterNavigationTask("questFailure", 2, function() return dirty end, function()
    dirty = false
    if InCombatLockdown and InCombatLockdown() then dirty = true; return end
    QFl:Scan()
end)

---------------------------------------------------------------------------
-- Under the step, the side panel, /ag recover failed
---------------------------------------------------------------------------
E:RegisterNoteLine("questFailed", function(step)
    if not E:GetSetting("questFailureHelp") or type(step) ~= "table" then return nil end
    local q = tonumber(step.questId)
    if not (q and QFl.told[q]) then return nil end
    return E:ColorText("danger", L["This quest failed. /ag recover failed says how to take it again."])
end, 10)

local SP = E.SidePanel
if SP and SP.AddRows then
    SP:AddRows(function(context)
        if context ~= "questing" or not E:GetSetting("questFailureHelp") then return nil end
        local n = 0
        for _ in pairs(QFl.told) do n = n + 1 end
        if n == 0 then return nil end
        return { { text = (L["Failed quests in your log: %d"]):format(n) },
                 { word = "recover", rest = "failed", label = L["Recover"] } }
    end)
end

function QFl:Slash(rest)
    local list = QFl.Failed()
    local n = tonumber(tostring(rest or ""):match("(%d+)"))
    if n then
        local f = list[n]
        if not f then return Say(L["No failed quest with that number."]) end
        local QI = E.QuestIntel
        if QI and QI.Ready and not QI:Ready(true) and not QI.noData then
            return Say(L["Reading the quest giver data. Try again in a moment."])
        end
        local facts = self:Facts(f.id, f.title)
        for _, line in ipairs(QFl.Lines(facts)) do Say(line) end
        local g = facts.giver
        if g and g.map and QI then QI.Arrow(g.map, g.x, g.y); Say((L["The arrow points to %s."]):format(g.name)) end
        local Tidy = E.QuestLogTidy
        if Tidy and Tidy.AskToDrop then Tidy:AskToDrop({ questID = f.id, index = f.index, title = f.title }) end
        return
    end
    if #list == 0 then return Say(L["No quest in your log has failed."]) end
    Say(L["Failed quests in your log:"])
    for i, f in ipairs(list) do
        local kind = self:Kind(f.id)
        AetherGuide.Out(("  %d. %s%s"):format(i, f.title or Title(f.id),
            kind == "escort" and (" (" .. L["escort"] .. ")") or kind == "timed" and (" (" .. L["timed"] .. ")") or ""))
    end
    Say(L["/ag recover failed 1 says how to get the first one back."])
end

E:RegisterOpportunitySource("questFailed", function()
    if not E:GetSetting("questFailureHelp") then return {} end
    local out = {}
    for _, f in ipairs(QFl.Failed()) do
        out[#out + 1] = { id = "questFailed:" .. f.id, kind = "quest",
            title = (L["Take %s again"]):format(f.title or Title(f.id)),
            why = L["It failed: abandon it and take it again from the quest giver."],
            minutes = 10, difficulty = 2, reward = 0.5, relevance = 0.7, verified = true,
            command = "/ag recover failed" }
    end
    return out
end)
