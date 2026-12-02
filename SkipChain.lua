-- AetherGuide/SkipChain.lua
-- Skip and the route keeps up (roadmap #34).
--
-- 1. Skipping a quest drops the rest of it and its follow-ups: the quests whose
--    pickup needs it (step.pre / preNeed) and can't be had any more. They are
--    marked skipped together, the tracker says what was dropped, and Undo
--    (or /ag unskip) brings the whole group back. If you take or hand in a
--    dropped quest anyway, its steps come back by themselves.
-- 2. Level-up stops move up: when the route is held up by a pickup you're too
--    low for (and there's nothing else to do nearby), the next level-up stop is
--    brought forward to now, with the level that pickup needs, so you still
--    reach the next part of the route ready. Skip it to carry on without it.
--
-- Hooks: wraps Engine:SkipStep, Engine:UnskipStep, Engine:GetActiveStep and
-- Engine:EvaluateProgress (each calls the original).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SkipChain = {}
Engine.SkipChain = SkipChain

local QUEST_ACTIONS = { ACCEPT = true, COMPLETE = true, TURNIN = true }
local BARRIER = { TRAVEL = true, FLY = true, HEARTH = true, TRAIN = true, GRIND = true }
local WINDOW = 15

local function IsOnQuest(q)
    return q and C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) or false
end
local function IsDone(q) return q and Engine:IsQuestDone(q) or false end
local function IsReady(q)
    if not IsOnQuest(q) then return false end
    if C_QuestLog.ReadyForTurnIn then return C_QuestLog.ReadyForTurnIn(q) end
    return C_QuestLog.IsComplete and C_QuestLog.IsComplete(q) or false
end
local function PlayerLevel()
    return math.max(UnitLevel and UnitLevel("player") or 0, Engine.knownLevel or 0)
end

local function SkippedList(guideId, create)
    local cdb = AetherGuideCharDB
    if not cdb then return nil end
    if create then
        cdb.skippedSteps = cdb.skippedSteps or {}
        cdb.skippedSteps[guideId] = cdb.skippedSteps[guideId] or {}
    end
    return cdb.skippedSteps and cdb.skippedSteps[guideId]
end

-- Groups of steps dropped together, saved per character so Undo and the
-- automatic bring-back work after a reload: skipGroups[guideId][idx] =
-- { quest = id, quests = { ids dropped along with it }, steps = { idx, ... } }
local function Groups(guideId, create)
    local cdb = AetherGuideCharDB
    if not cdb then return nil end
    if create then
        cdb.skipGroups = cdb.skipGroups or {}
        cdb.skipGroups[guideId] = cdb.skipGroups[guideId] or {}
    end
    return cdb.skipGroups and cdb.skipGroups[guideId]
end

-- A quest's name for messages: the game's title, or the route note's.
function SkipChain.QuestName(guide, q)
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, q)
        if ok and type(title) == "string" and title ~= "" then return title end
    end
    for _, s in ipairs(guide and guide.steps or {}) do
        if s.questId == q and type(s.note) == "string" then
            local name = s.note:match("^Accept (.-) from ") or s.note:match("^Turn in (.-) to ")
            if name then return name end
        end
    end
    return "quest " .. tostring(q)
end

---------------------------------------------------------------------------
-- Working out what a skip drops
---------------------------------------------------------------------------
-- Steps (indices) in the guide that still count for this quest: they apply to
-- this character and aren't skipped or done already.
local function OpenStepsFor(guide, q, skipped, extra)
    local list = {}
    for i, s in ipairs(guide.steps) do
        if s.questId == q and QUEST_ACTIONS[s.action] and not (skipped and skipped[i]) and not (extra and extra[i])
            and Engine:IsStepApplicable(s) then
            list[#list + 1] = i
        end
    end
    return list
end

-- What skipping step idx drops. Returns { quest = id or nil, quests = {...},
-- steps = {...} } (steps not counting idx itself), or nil when the skip
-- drops nothing beyond the step.
function SkipChain:Plan(guide, idx)
    local step = guide and guide.steps[idx]
    if not step or not QUEST_ACTIONS[step.action] or not step.questId then return nil end
    local q = step.questId
    if IsDone(q) then return nil end
    local skipped = SkippedList(guide.id) or {}
    if step.action == "ACCEPT" and IsOnQuest(q) then return nil end
    if step.action == "COMPLETE" then
        -- One objective of several, or the quest is ready anyway: only this step.
        if IsReady(q) then return nil end
        for i, s in ipairs(guide.steps) do
            if i ~= idx and s.questId == q and s.action == "COMPLETE" and not skipped[i]
                and Engine:IsStepApplicable(s) and not Engine.IsStepDone(Engine, guide, i) then
                return nil
            end
        end
    end

    local drop = { [q] = true }
    local marked = { [idx] = true }
    local plan = { quest = q, quests = {}, steps = {} }
    local function DropQuest(id)
        for _, i in ipairs(OpenStepsFor(guide, id, skipped, marked)) do
            marked[i] = true
            plan.steps[#plan.steps + 1] = i
        end
    end
    DropQuest(q)

    -- Follow-ups, until nothing more changes: a pickup whose prerequisites
    -- can't be met any more once the dropped quests are gone.
    local turnIn = {}
    for i, s in ipairs(guide.steps) do
        if s.action == "TURNIN" and s.questId then turnIn[s.questId] = i end
    end
    local changed = true
    while changed do
        changed = false
        for i, s in ipairs(guide.steps) do
            local f = s.questId
            if s.action == "ACCEPT" and f and not drop[f] and type(s.pre) == "table" and #s.pre > 0
                and not skipped[i] and not marked[i] and Engine:IsStepApplicable(s)
                and not IsDone(f) and not IsOnQuest(f) then
                local need = tonumber(s.preNeed) or #s.pre
                local could, touches = 0, false
                for _, p in ipairs(s.pre) do
                    if drop[p] then
                        touches = true
                    elseif IsDone(p) or IsOnQuest(p) or (turnIn[p] and not skipped[turnIn[p]] and not marked[turnIn[p]]) then
                        could = could + 1
                    end
                end
                if touches and could < need then
                    drop[f] = true
                    plan.quests[#plan.quests + 1] = f
                    DropQuest(f)
                    changed = true
                end
            end
        end
    end
    table.sort(plan.steps)
    return plan
end

---------------------------------------------------------------------------
-- Level-up stops that move up
---------------------------------------------------------------------------
local origGetActiveStep = Engine.GetActiveStep
local virtualCache = {}

local function LevelStopKey(guide, idx, need)
    return ("%s:%d:%d"):format(guide.id, idx, need)
end

local function Dismissed(create)
    local cdb = AetherGuideCharDB
    if not cdb then return {} end
    if create then cdb.levelStopsDismissed = cdb.levelStopsDismissed or {} end
    return cdb.levelStopsDismissed or {}
end

-- Is something other than step idx doable in the stretch of route around it?
local function OtherWorkNearby(guide, idx)
    local cdb = AetherGuideCharDB
    local anchor = math.min(idx, (cdb and cdb.guideProgress and cdb.guideProgress[guide.id]) or idx)
    local steps = guide.steps
    for i = anchor, math.min(#steps, anchor + WINDOW - 1) do
        local s = steps[i]
        if i > anchor and BARRIER[s.action] then break end
        if i ~= idx and not Engine.IsStepDone(Engine, guide, i) then
            if s.action == "COMPLETE" and IsOnQuest(s.questId) then return true end
            if s.action == "TURNIN" and IsReady(s.questId) then return true end
            if s.action == "ACCEPT" and Engine:QuestAvailability(s, guide) == "ok" then return true end
            if not QUEST_ACTIONS[s.action] and i == anchor then return true end
        end
    end
    return false
end

-- The level-up stop to show instead of step idx, or nil. It shows when step
-- idx is a pickup you're too low for (its other requirements are met) and,
-- with closest task first on, nothing else nearby can be done.
function SkipChain:FindLevelStop(guide, idx)
    local step = guide and guide.steps[idx]
    if not step or step.action ~= "ACCEPT" then return nil end
    local need = tonumber(step.minLevel)
    local level = PlayerLevel()
    if not need or level >= need then return nil end
    if IsOnQuest(step.questId) or IsDone(step.questId) then return nil end
    local key = LevelStopKey(guide, idx, need)
    if Dismissed()[key] then return nil end
    -- Held up by level only: check the rest with the level out of the way.
    local saved = Engine.knownLevel
    Engine.knownLevel = 1000
    local ok, avail = pcall(Engine.QuestAvailability, Engine, step, guide)
    Engine.knownLevel = saved
    if not ok or avail ~= "ok" then return nil end
    if Engine:IsSmartOrderOn() and OtherWorkNearby(guide, idx) then return nil end

    local cacheKey = key .. ":" .. level
    local v = virtualCache[cacheKey]
    if v then return v end
    -- Bring the route's next level-up stop forward when it's in this zone;
    -- otherwise level up where the pickup is.
    local spot = step
    for i = idx + 1, #guide.steps do
        local s = guide.steps[i]
        if s.action == "GRIND" and Engine:IsStepApplicable(s) then
            if s.zoneMapId and s.zoneMapId == step.zoneMapId then spot = s end
            break
        end
    end
    v = {
        action = "GRIND", level = need, virtual = true, forStep = idx, key = key, showKey = cacheKey,
        zoneMapId = spot.zoneMapId, x = spot.x, y = spot.y,
        note = (L["You need level %d for %s and you're level %d, so the level-up stop moved up: kill monsters around here, then carry on. (Skip hides this stop.)"])
            :format(need, SkipChain.QuestName(guide, step.questId), level),
    }
    virtualCache[cacheKey] = v
    return v
end

-- The tracker's step: the moved-up level stop while it applies.
function Engine:GetActiveStep()
    local step, idx, guide = origGetActiveStep(self)
    if step and guide then
        local ok, v = pcall(SkipChain.FindLevelStop, SkipChain, guide, idx)
        if ok and v then return v, idx, guide end
    end
    return step, idx, guide
end

function SkipChain:GetShownLevelStop()
    local step = Engine:GetActiveStep()
    return step and step.virtual and step or nil
end

-- Keep the tracker in step when the level stop appears or goes away.
local shownKey, refiring = nil, false
local function SyncShown()
    local step, idx, guide = Engine:GetActiveStep()
    local key = step and step.virtual and step.showKey or nil
    if key == shownKey then return end
    shownKey = key
    if guide and step and not refiring then
        refiring = true
        if key then Engine:SetWaypoint(step) end
        Engine:FireEvent("STEP_CHANGED", guide, step, idx)
        refiring = false
    end
end

local origEvaluate = Engine.EvaluateProgress
function Engine:EvaluateProgress(...)
    local r = origEvaluate(self, ...)
    SyncShown()
    return r
end

Engine:RegisterCallback("STEP_CHANGED", function(guide, step, idx)
    if refiring or not guide then return end
    local shown, shownIdx = Engine:GetActiveStep()
    if shown and shown.virtual and shownIdx == idx and step ~= shown then
        -- The engine announced the pickup; the level stop stands in for it.
        shownKey = nil
        SyncShown()
    elseif not (shown and shown.virtual) then
        shownKey = nil
    end
end)

---------------------------------------------------------------------------
-- Skip and Undo
---------------------------------------------------------------------------
local function ListNames(guide, quests, max)
    local names = {}
    for i, q in ipairs(quests) do
        if i > max then
            names[#names + 1] = ("%d more"):format(#quests - max)
            break
        end
        names[#names + 1] = SkipChain.QuestName(guide, q)
    end
    return table.concat(names, ", ")
end

local origSkip = Engine.SkipStep
function Engine:SkipStep(...)
    local step, idx, guide = self:GetActiveStep()
    if step and step.virtual then
        -- Skipping a moved-up level stop: carry on without it.
        Dismissed(true)[step.key] = true
        shownKey = nil
        SyncShown()
        return
    end
    local plan = guide and SkipChain:Plan(guide, idx)
    if plan and #plan.steps > 0 then
        local list = SkippedList(guide.id, true)
        for _, i in ipairs(plan.steps) do list[i] = true end
        Groups(guide.id, true)[idx] = plan
    end
    local r = origSkip(self, ...)
    if plan and #plan.quests > 0 then
        local text = (L["Skipped %s, and %d %s that need%s it: %s."]):format(
            SkipChain.QuestName(guide, plan.quest), #plan.quests,
            #plan.quests == 1 and "quest" or "quests", #plan.quests == 1 and "s" or "",
            ListNames(guide, plan.quests, 3))
        Engine:ShowRouteNotice({
            id = "skip", text = text, timeout = 30,
            buttons = { { text = L["Undo"], fn = function() Engine:UnskipStep(guide.id, idx) end },
                        { text = "OK" } },
        })
        if print then print("|cff66d9ffAetherGuide:|r " .. text .. L[" Type /ag unskip to bring them back."]) end
    end
    return r
end

-- Undo a skip, with everything it dropped.
local function RestoreGroup(guideId, idx)
    local groups = Groups(guideId)
    local plan = groups and groups[idx]
    if not plan then return false end
    local list = SkippedList(guideId)
    if list then
        for _, i in ipairs(plan.steps or {}) do list[i] = nil end
    end
    groups[idx] = nil
    return true
end

local origUnskip = Engine.UnskipStep
function Engine:UnskipStep(guideId, stepIdx, ...)
    if not guideId and self.lastSkipped then
        guideId, stepIdx = self.lastSkipped.guide, self.lastSkipped.idx
    end
    if guideId and stepIdx then RestoreGroup(guideId, stepIdx) end
    self:HideRouteNotice("skip")
    return origUnskip(self, guideId, stepIdx, ...)
end

-- Took or handed in a dropped quest after all: bring its steps back, and for
-- the quest that was skipped, its follow-ups too.
function SkipChain:QuestCameBack(q)
    local guide = Engine:GetActiveGuide()
    local groups = guide and Groups(guide.id)
    if not groups or not q then return false end
    local list = SkippedList(guide.id) or {}
    local changed = false
    for idx, plan in pairs(groups) do
        if plan.quest == q then
            RestoreGroup(guide.id, idx)
            list[idx] = nil
            changed = true
        else
            for _, f in ipairs(plan.quests or {}) do
                if f == q then
                    for _, i in ipairs(plan.steps) do
                        if guide.steps[i] and guide.steps[i].questId == q then list[i] = nil end
                    end
                    changed = true
                end
            end
        end
    end
    if changed then Engine:EvaluateProgress() end
    return changed
end

local events = CreateFrame("Frame")
events:RegisterEvent("QUEST_ACCEPTED")
events:RegisterEvent("QUEST_TURNED_IN")
events:SetScript("OnEvent", Engine:Guard("skip chain", function(_, event, a1, a2)
    -- QUEST_ACCEPTED gives (questID) on modern clients and (logIndex, questID) on older ones.
    local q = event == "QUEST_ACCEPTED" and (tonumber(a2) or tonumber(a1)) or tonumber(a1)
    if q then SkipChain:QuestCameBack(q) end
end))
