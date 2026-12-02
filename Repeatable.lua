-- AetherGuide/Repeatable.lua
-- Guides you do again and again (daily writs, crate hand-ins, gathering
-- loops) and starting any guide over.
--
--   guide.repeatable = true   when you finish it, or pick it again once it's
--                             finished, it starts over from step 1 (a new lap).
--                             Its travel stops are walked again on every lap.
--   /ag restart               start the current guide over, any guide.
--
-- Starting over forgets this guide's place, skips and trainer/flight/hearth
-- ticks. Quests the game no longer counts as done (repeatable quests turned
-- in this session) can be done again; quests the game still counts as done
-- (today's dailies, one-time quests) stay done, so their steps tick off.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RP = {}
Engine.Repeatable = RP

local function Say(text) if print then print("|cff66d9ffAetherGuide:|r " .. text) end end

local function Laps(create)
    local cdb = AetherGuideCharDB
    if not cdb then return {} end
    if create then cdb.repeatLaps = cdb.repeatLaps or {} end
    return cdb.repeatLaps or {}
end

function RP:Lap(guideId) return Laps()[guideId] or 1 end

function RP:IsFinished(guide)
    local cdb = AetherGuideCharDB
    local progress = cdb and cdb.guideProgress and cdb.guideProgress[guide.id]
    if progress and progress > #guide.steps then return true end
    return cdb and cdb.activeGuideId == guide.id and (cdb.stepIndex or 0) > #guide.steps or false
end

-- A repeatable guide's laps don't count turn-ins from earlier laps as passed.
local origPassed = Engine.RefreshPassedPoint
function Engine:RefreshPassedPoint(guide)
    if type(guide) == "table" and guide.repeatable then
        self.passedPoint[guide.id] = 0
        return
    end
    return origPassed(self, guide)
end

-- Forget everything about where you are in a guide, without selecting it.
function RP:Reset(guide)
    local cdb = AetherGuideCharDB
    if not cdb then return end
    if cdb.guideProgress then cdb.guideProgress[guide.id] = nil end
    if cdb.skippedSteps then cdb.skippedSteps[guide.id] = nil end
    if cdb.skipGroups then cdb.skipGroups[guide.id] = nil end
    if cdb.activeGuideId == guide.id then cdb.stepIndex = 1 end
    if Engine.ClearStepFlags then Engine:ClearStepFlags(guide.id) end
    Engine.passedPoint[guide.id] = 0
    -- Quests turned in earlier this session that the game no longer counts as
    -- done (repeatable ones) can be done again.
    local flagged = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    for _, s in ipairs(guide.steps) do
        local q = s.questId
        if q and Engine.completedQuests[q] and not (flagged and flagged(q)) then
            Engine.completedQuests[q] = nil
        end
    end
end

-- Start a guide over from step 1 and make it the active guide.
function Engine:StartGuideOver(guideId)
    local guide = self:GetGuide(guideId or (self:GetActiveGuide() or {}).id or "")
    if not guide then return false end
    RP:Reset(guide)
    local laps = Laps(true)
    laps[guide.id] = (laps[guide.id] or 1) + 1
    RP.restarting = guide.id
    RP.finishedWhileRestarting = false
    self:SelectGuide(guide.id)
    RP.restarting = nil
    if RP.finishedWhileRestarting then
        -- Everything ticked off straight away: nothing to do on this lap yet.
        Say((L["nothing left to do on %s right now. It starts over when you pick it again."]):format(guide.title or guide.id))
        return false
    end
    return true
end

-- Picking a finished repeatable guide starts it over.
local origSelect = Engine.SelectGuide
function Engine:SelectGuide(guideId, stepIndex)
    local guide = self:GetGuide(guideId)
    if guide and guide.repeatable and not stepIndex and RP.restarting ~= guideId and RP:IsFinished(guide) then
        return self:StartGuideOver(guideId)
    end
    return origSelect(self, guideId, stepIndex)
end

local function OfferStartOver(guide)
    if not Engine.ShowRouteNotice then return end
    Engine:ShowRouteNotice({
        id = "startover",
        text = (L["You've finished %s."]):format(guide.title or guide.id),
        buttons = { { text = L["Start over"], fn = function() Engine:StartGuideOver(guide.id) end } },
        timeout = 60,
    })
end

Engine:RegisterCallback("GUIDE_COMPLETED", function(guide)
    if type(guide) ~= "table" then return end
    if RP.restarting == guide.id then
        RP.finishedWhileRestarting = true
        return
    end
    if not guide.repeatable then
        OfferStartOver(guide)
        return
    end
    -- A lap is done: start the next one (after this event, not inside it).
    local function Next()
        local active = Engine:GetActiveGuide()
        if not (active and active.id == guide.id and RP:IsFinished(guide)) then return end
        if Engine:StartGuideOver(guide.id) then
            Say((L["%s: lap %d. Starting over from the first step."]):format(guide.title or guide.id, RP:Lap(guide.id)))
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(1, Engine:Guard("repeatable", Next))
    else
        Next()
    end
end)

Engine:RegisterSlash("restart", function()
    local guide = Engine:GetActiveGuide()
    if not guide then
        Say(L["no guide is selected yet."])
        return
    end
    if Engine:StartGuideOver(guide.id) then
        Say((L["started %s over from the first step."]):format(guide.title or guide.id))
    end
end, "start the current guide over from the first step")
