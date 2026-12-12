-- AetherGuide/Why.lua
-- "Why did this step skip?" (roadmap, 4.0): says in plain words why a step
-- was passed, ticked off, or is still waiting. It asks the same questions the
-- engine asks (Core.lua's IsStepDone and MovedPast) without changing them.
--
--   /ag why        the current step, and the steps the route passed on its
--                  own most recently, each with the reason at that moment
--   /ag why <n>    step n of the guide you're on
--   Right-click a row in the step list for that step.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Why = {}
Engine.Why = Why

Why.HISTORY = 15 -- passed steps remembered

local CONDITION_TEXT = {
    profession = "It needs a profession you don't have, or a higher skill.",
    rep = "It needs a reputation standing you don't have.",
    choice = "It's on a route choice you didn't pick.",
    wing = "It's for another part of the dungeon.",
}

local function Checks() return Engine.StepChecks or {} end

local function QuestName(guide, q)
    if Engine.SkipChain and Engine.SkipChain.QuestName then return Engine.SkipChain.QuestName(guide, q) end
    return (L["Quest #%s"]):format(tostring(q))
end

local function StepNote(guide, idx)
    local step = guide.steps[idx]
    local note = Engine.GetStepNote and Engine:GetStepNote(step, guide, idx) or step.note
    if type(note) ~= "string" or note == "" then
        note = step.questId and (L["Quest #%s"]):format(tostring(step.questId)) or tostring(step.action or "")
    end
    return note
end

-- Why a step doesn't apply to this character, or nil when it does.
function Why:NotForYou(step)
    local C = Checks()
    if C.MatchesFilter and C.PlayerIdentity then
        local class, race, faction = C.PlayerIdentity()
        if not C.MatchesFilter(step.class, class) then return L["It's for another class."] end
        if not C.MatchesFilter(step.race, race) then return L["It's for another race."] end
        if not C.MatchesFilter(step.faction, faction) then return L["It's for the other faction."] end
    end
    for field, check in pairs(Engine.stepConditions or {}) do
        if step[field] ~= nil then
            local ok, applies = pcall(check, step[field], step)
            if ok and applies == false then
                return L[CONDITION_TEXT[field] or "It doesn't apply to this character."]
            end
        end
    end
    if Engine.TrainerVisits and Engine.TrainerVisits.Hidden(step) then return L["Trainer visits are off in the settings."] end
    if not Engine:IsStepApplicable(step) then return L["It doesn't apply to this character."] end
    return nil
end

-- Why a step counts as finished on its own terms, or nil.
function Why:Finished(guide, step, idx)
    local C = Checks()
    if not (C.IsStepComplete and C.IsStepComplete(step, idx, guide)) then return nil end
    local a, q = step.action, step.questId
    local done = q and C.IsQuestDone and C.IsQuestDone(q)
    if a == "GRIND" then return (L["You've reached level %d."]):format(tonumber(step.level) or 0)
    elseif a == "BUY" then return L["You already have the items it asks for."]
    elseif a == "TRAIN" or a == "FLY" or a == "HEARTH" then return L["AetherGuide saw you do it."]
    elseif a == "TRAVEL" then return L["You got there."]
    elseif a == "ACCEPT" then
        return done and L["You've already done this quest."] or L["You already have this quest."]
    elseif a == "COMPLETE" then
        if done then return L["You've already handed this quest in."] end
        return L["This part of the quest is done."]
    elseif a == "TURNIN" then return L["You've handed this quest in."]
    end
    return L["Its goal is met."]
end

-- Everything that makes step idx done or passed, and if it isn't, what it's
-- waiting for. Returns done (boolean) and a list of reasons (strings).
function Why:Explain(guide, idx)
    local step = guide and guide.steps and guide.steps[idx]
    if not step then return false, { L["There's no such step in this guide."] } end
    local C = Checks()
    local q = step.questId

    local other = self:NotForYou(step)
    if other then return true, { other } end
    if Engine:IsStepSkipped(guide.id, idx) then
        return true, { L["You skipped it. /ag unskip brings back your last skip, or click it in the step list."] }
    end
    local finished = self:Finished(guide, step, idx)
    if finished then return true, { finished } end
    local special = (Engine.Adaptive and Engine.Adaptive:IsAction(step.action))
        or (Engine.Endgame and Engine.Endgame:IsAction(step.action))

    if not special then
        local passed = Engine.passedPoint and Engine.passedPoint[guide.id] or 0
        if idx < passed then
            local keep = q and C.IsOnQuest and C.IsOnQuest(q) and (step.action == "COMPLETE" or step.action == "TURNIN")
            if not keep then
                return true, { (L["You've already handed in a quest further along the route (step %d), so the steps before it count as done."]):format(passed) }
            end
        end
        if step.action == "ACCEPT" and Engine:QuestAvailability(step, guide) == "closed" then
            for _, x in ipairs(type(step.excl) == "table" and step.excl or {}) do
                if (C.IsQuestDone and C.IsQuestDone(x)) or (C.IsOnQuest and C.IsOnQuest(x)) then
                    return true, { (L["You can't get it any more: %s closes it off."]):format(QuestName(guide, x)) }
                end
            end
            return true, { L["You can't get it any more: a quest that comes first was skipped or is out of reach."] }
        end
        if (step.action == "COMPLETE" or step.action == "TURNIN") and q
            and not (C.IsOnQuest and C.IsOnQuest(q)) and not (C.IsQuestDone and C.IsQuestDone(q)) then
            local acc = C.FirstAccept and C.FirstAccept(guide, q)
            if not acc then return true, { L["You don't have this quest, and this route never picks it up for you."] } end
            if acc > idx then return true, { (L["You don't have this quest yet: the route picks it up later, at step %d."]):format(acc) } end
            if acc < passed then return true, { (L["You don't have this quest, and the route is past its pickup (step %d)."]):format(acc) } end
            if Engine:IsStepSkipped(guide.id, acc) then return true, { (L["You don't have this quest: its pickup (step %d) was skipped."]):format(acc) } end
            if Engine:QuestAvailability(guide.steps[acc], guide) == "closed" then
                return true, { (L["You don't have this quest, and its pickup (step %d) can't be offered any more."]):format(acc) }
            end
            if Engine.MovedPast and Engine.MovedPast(Engine, guide, acc) then
                return true, { (L["You don't have this quest, and you've moved on past its pickup (step %d)."]):format(acc) }
            end
        end
        if Engine.MovedPast and Engine.MovedPast(Engine, guide, idx) then
            for k = idx + 1, math.min(#guide.steps, idx + 40) do
                local s = guide.steps[k]
                if s.questId and Engine:IsStepApplicable(s)
                    and ((C.IsOnQuest and C.IsOnQuest(s.questId)) or (C.IsQuestDone and C.IsQuestDone(s.questId))) then
                    local acc = C.FirstAccept and C.FirstAccept(guide, s.questId)
                    if acc and acc > idx then
                        return true, { (L["You've moved on: you already have or finished %s, which the route picks up later, so this step no longer holds you up."]):format(QuestName(guide, s.questId)) }
                    end
                end
            end
            return true, { L["You've moved on, so this step no longer holds you up."] }
        end
    end

    -- Not done: say what it's waiting for.
    local reasons = { L["Not done yet."] }
    if step.action == "ACCEPT" and Engine:QuestAvailability(step, guide) == "wait" then
        local level = math.max(UnitLevel and UnitLevel("player") or 0, Engine.knownLevel or 0)
        if tonumber(step.minLevel) and level < tonumber(step.minLevel) then
            reasons[#reasons + 1] = (L["It's waiting for you to reach level %d."]):format(tonumber(step.minLevel))
        elseif Engine.IsWaitingForSkill and Engine:IsWaitingForSkill(step) then
            reasons[#reasons + 1] = L["It's waiting for your profession skill to go up."]
        else
            reasons[#reasons + 1] = L["It's waiting for a quest that comes first."]
        end
    end
    local _, current = Engine:GetActiveStep()
    if Engine:IsSmartOrderOn() and current and current ~= idx then
        reasons[#reasons + 1] = L["Closest task first is pointing at a nearer step for now; this one is still to do."]
    end
    return false, reasons
end

---------------------------------------------------------------------------
-- Steps the route passed on its own, with the reason at that moment
---------------------------------------------------------------------------
Why.history = {}

local function Remember(guide, idx)
    local done, reasons = Why:Explain(guide, idx)
    if not done then return end
    table.insert(Why.history, 1, { guide = guide.id, idx = idx, note = StepNote(guide, idx), reasons = reasons })
    while #Why.history > Why.HISTORY do table.remove(Why.history) end
end

-- When the focus jumps forward, the steps it jumped over were passed by the
-- engine, not by you: note why while the reason still holds.
function Why:OnStepChanged(guide, idx)
    if not guide or not idx then return end
    local last = self.lastFocus
    self.lastFocus = { guide = guide.id, idx = idx }
    if not last or last.guide ~= guide.id or idx <= last.idx + 1 then return end
    local first = math.max(last.idx, idx - 1 - self.HISTORY + 1)
    for i = first, idx - 1 do
        if guide.steps[i] then Remember(guide, i) end
    end
end

Engine:RegisterCallback("STEP_CHANGED", function(guide, _, idx) Why:OnStepChanged(guide, idx) end)

---------------------------------------------------------------------------
-- Printing
---------------------------------------------------------------------------
local function Head(text) return AetherGuide:ThemeText("|cff66d9ff" .. text .. "|r") end

function Why:Lines(guide, idx)
    local done, reasons = self:Explain(guide, idx)
    -- A number past the end (a typo in /ag why 999): just say there's no such step.
    if not (guide and guide.steps and guide.steps[idx]) then return reasons, done end
    local out = { (L["Step %d: %s"]):format(idx, StepNote(guide, idx)) }
    for _, r in ipairs(reasons) do out[#out + 1] = "  - " .. r end
    return out, done
end

function Why:Print(guide, idx)
    local lines = self:Lines(guide, idx)
    AetherGuide.Out(Head(L["AetherGuide, why:"]))
    for _, line in ipairs(lines) do AetherGuide.Out(line) end
end

function Why:PrintCurrent()
    local _, idx, guide = Engine:GetActiveStep()
    if not guide or not idx then
        AetherGuide.Out(Head("AetherGuide: ") .. L["No guide is active."])
        return
    end
    self:Print(guide, idx)
    local shown = 0
    for _, h in ipairs(self.history) do
        if h.guide == guide.id then
            if shown == 0 then AetherGuide.Out(Head(L["Passed on their own just before it:"])) end
            AetherGuide.Out((L["Step %d: %s"]):format(h.idx, h.note))
            for _, r in ipairs(h.reasons) do AetherGuide.Out("  - " .. r) end
            shown = shown + 1
            if shown >= 5 then break end
        end
    end
    if shown == 0 then AetherGuide.Out(L["No steps were passed on their own just before this one."]) end
end

Engine:RegisterSlash("why", function(rest)
    local n = tonumber((rest or ""):match("%d+"))
    if not n then return Why:PrintCurrent() end
    local guide = Engine:GetActiveGuide()
    if not guide then
        AetherGuide.Out(Head("AetherGuide: ") .. L["No guide is active."])
        return
    end
    Why:Print(guide, n)
end, L["why a step was skipped, ticked off or is still waiting (/ag why, or /ag why <step number>)"])
