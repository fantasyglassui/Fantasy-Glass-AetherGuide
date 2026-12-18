-- AetherGuide/ConceptATrackerBody.lua
-- The tracker's notes in sections, for the Modern Glass tracker
-- (GlassTracker.lua): the warnings (the danger lines) apart from the other
-- note lines, which are grouped by the feature that wrote them (route,
-- quests, bags, professions, reputation, pace, the rest); a quest step's
-- objectives with their counts; and the live refresh of the dashboard's
-- route view. (The Concept A tracker body this file once drew is retired,
-- 10-110.)
--
-- The lines come from TRACKER_NOTES (UI.lua): the note's main text and the
-- feature lines with their ids (.providers) and danger marks (.critical),
-- before the layout trims them, and in minimal mode the whole list (.all).
-- Lines are sorted by the id of the feature that wrote them, never by
-- reading their (translated) words.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Str, Finite, Clamp, Setting = U.Safe, U.Str, U.Finite, U.Clamp, U.Setting
local Fighting = U.Fighting

---------------------------------------------------------------------------
-- Which feature line goes where (by the id it was registered with)
---------------------------------------------------------------------------
C.TRACKER_GROUPS = {
    { "route", L["Route preview"] }, { "quests", L["Quests"] }, { "prep", L["Bags and supplies"] },
    { "profession", L["Profession side task"] }, { "reputation", L["Reputation"] }, { "analytics", L["Pace and progress"] },
    { "other", L["More tips"] },
}

-- Warnings: the engine's danger lines (CRITICAL_NOTE_LINES) and these
-- safety lines besides. Always shown.
C.SAFETY_LINES = {}
for _, id in ipairs({ "danger", "stepDanger", "patrolWarning", "hardcoreProfile", "safeWayOut", "dangerAhead",
    "dangerEvidence", "saferChoice", "referenceRisk", "riskReward", "death", "deathSkip", "hardcoreTravel",
    "escapePrep", "guardianChains", "guardianPrep", "recoveryRoute", "safeLevel", "safeSpot", "breath",
    "combatElite", "escortReady", "readinessCheck", "groupSize", "stepMistakes", "wrongWay", "dataConfidence",
    "stepConfidence" }) do
    C.SAFETY_LINES[id] = true
end

-- The other lines by group; an id not listed here goes to "other".
C.NOTE_GROUP = {}
for group, ids in pairs({
    route = { "travelHandoff", "campaignRecovery", "backOnRoute", "boatTimes", "caveEntrances", "flightNearby", "flightTime", "floorHints", "gpsTurn",
        "hearthWait", "returnToRoute", "routeAdvice", "routeRecording", "smartDetours", "stuck", "swimShortcut",
        "timeToStep", "walkOrFly", "wanderingNpcs", "waterTips", "zoneCrowds" },
    quests = { "catchUp", "escortHelper", "handInPreview", "hiddenQuest", "itemStart", "killSpot", "levelCheck",
        "logSpaceWarning", "missedQuest", "questBank", "questChain", "questCombos", "questConflicts", "questFailed",
        "questBuy", "questLearn", "questStory", "questSummary", "questTimers", "rewardForecast", "timedQuest", "turnInBatch",
        "stepTips", "stepContextHelp", "stepGlossary" },
    prep = { "bags", "bindAdvice", "departure", "durabilityForecast", "gearCheck", "logisticsVendor", "repair",
        "runningLow", "shopping", "suppliesAmmo", "suppliesFood", "vendorStock", "weaponSkills", "raidChecklist",
        "dungeonBriefing" },
    profession = { "craftProject", "craftQueue", "farmOpportunity", "gatheringDetours", "makeOrBuy", "profAlts",
        "profCost", "profMaterials", "profStock", "professionPlan", "recipeSources", "skill", "trainingForecast" },
    reputation = { "questRep", "repGoal", "repMath", "repNextReward" },
    analytics = { "adventurePace", "classTime", "pace", "questXpRate", "rested", "restedPlan", "routeProfit" },
}) do
    for _, id in ipairs(ids) do C.NOTE_GROUP[id] = group end
end

function C.IsSafetyLine(id)
    if type(id) ~= "string" then return false end
    return C.SAFETY_LINES[id] == true or (type(E.CRITICAL_NOTE_LINES) == "table" and E.CRITICAL_NOTE_LINES[id] == true)
end

-- The note in sections: { primary, critical = { lines }, groups = { id =
-- { lines } }, count }. lines: as TRACKER_NOTES gives it (its .all first
-- when there is one). minimal: the warnings only. Pure.
function C.SplitTrackerNotes(primary, lines, minimal)
    local out = { primary = type(primary) == "string" and primary or "", critical = {}, criticalProviders = {}, groups = {}, count = 0 }
    for _, g in ipairs(C.TRACKER_GROUPS) do out.groups[g[1]] = {} end
    if type(lines) ~= "table" then return out end
    if type(lines.all) == "table" then lines = lines.all end
    local ids = type(lines.providers) == "table" and lines.providers or {}
    local crit = type(lines.critical) == "table" and lines.critical or {}
    local said = {}
    for j, line in ipairs(lines) do
        if type(line) == "string" and line ~= "" then
            local id = ids[j]
            if crit[j] or C.IsSafetyLine(id) then
                -- The same warning from two features shows once.
                if not said[line] then
                    said[line] = true
                    out.critical[#out.critical + 1] = line
                    out.criticalProviders[#out.critical] = id
                end
            elseif not minimal then
                local list = out.groups[C.NOTE_GROUP[id] or "other"]
                list[#list + 1] = line
                out.count = out.count + 1
            end
        end
    end
    return out
end

-- Minimal: the engine's minimal mode or the minimal tracker density.
function C:TrackerMinimal()
    return Setting("minimalMode") == true or C.Density() == "minimal"
end

-- The last TRACKER_NOTES: kept as it came (cheap); sorted when drawn.
function C:CaptureTrackerNotes(step, primary, lines)
    if type(step) ~= "table" then
        self.trackerNotes = nil
        return
    end
    self.trackerNotes = { step = step, primary = primary, lines = lines }
end
E:RegisterCallback("TRACKER_NOTES", function(step, primary, lines) C:CaptureTrackerNotes(step, primary, lines) end)

-- The sections for the current step, or nil when the notes are for another one.
function C:TrackerSnapshot()
    local n = self.trackerNotes
    local step, i, g = self:Active()
    if not (n and step and n.step == step) then return nil end
    local snap = C.SplitTrackerNotes(n.primary, n.lines, self:TrackerMinimal())
    snap.step, snap.index, snap.guide = step, i, g
    return snap
end

-- A quest step's objectives, one each, from the quest log
-- (C_QuestLog.GetQuestObjectives): its words and how far you are; nil
-- when the game doesn't give them in a form that can be read.
C.MAX_OBJECTIVES = 12
function C.ObjectiveRows(step)
    if type(step) ~= "table" or step.action ~= "COMPLETE" or not Finite(step.questId) then return nil end
    local api = C_QuestLog
    local raw = api and api.GetQuestObjectives and Safe(api.GetQuestObjectives, step.questId)
    if type(raw) ~= "table" or #raw == 0 or #raw > C.MAX_OBJECTIVES then return nil end
    local out = {}
    for _, o in ipairs(raw) do
        if type(o) ~= "table" or type(U.Plain(o.text)) ~= "string" then return nil end
        local have, need = Finite(U.Plain(o.numFulfilled)), Finite(U.Plain(o.numRequired))
        if (have and have < 0) or (need and need < 0) then return nil end
        local done = U.Plain(o.finished) == true or (have ~= nil and need ~= nil and need > 0 and have >= need)
        -- The words without the count the game puts in front or behind.
        local label = Str(o.text):gsub("^%s*%d+%s*/%s*%d+%s+", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
        label = label:gsub("^%s+", ""):gsub("%s+$", "")
        if label == "" then label = L["Objective"] end
        out[#out + 1] = { label = label, done = done, have = have, need = need,
            progress = have and need and need > 0 and Clamp(have / need, 0, 1) or nil }
    end
    return out
end

-- The active route is a live view. Coalesce rapid step advances and defer
-- rendering during combat. Other dashboard pages retain their refresh policy.
local function LiveRouteOpen(self)
    return self.IsShown and self:IsShown()
        and (self.embedded == "@travelitinerary" or (self.tab == "routes" and not self.embedded))
end

function C:QueueRouteRefresh()
    if self.embedded == "@travelitinerary" then self.embedRows = nil end
    if not LiveRouteOpen(self) then return end
    if Fighting() then self.routeDeferred=true; return end
    if self.routeRefreshPending then return end
    self.routeRefreshPending=true
    local function refresh()
        self.routeRefreshPending=nil
        if not LiveRouteOpen(self) then return end
        if Fighting() then self.routeDeferred=true; return end
        self.cardCache=nil
        self:Render()
    end
    if C_Timer and C_Timer.After then C_Timer.After(.15,refresh) else refresh() end
end
E:RegisterCallback("STEP_CHANGED",function() C:QueueRouteRefresh() end)
E:RegisterCallback("NAVIGATION_CONTEXT_CHANGED",function() C:QueueRouteRefresh() end)
E:OnGameEvent("PLAYER_REGEN_ENABLED","ConceptARouteRefresh",function()
    if C.routeDeferred then C.routeDeferred=nil; C:QueueRouteRefresh() end
end)

-- Terminal chapters do not emit STEP_CHANGED. Drop the previous route preview.
E:RegisterCallback("GUIDE_COMPLETED", function()
    C.cardCache = nil
    if C.TrackerPreview then C:TrackerPreview() end
    if C.QueueHomeRefresh then C:QueueHomeRefresh() end
    C:QueueRouteRefresh()
end)
