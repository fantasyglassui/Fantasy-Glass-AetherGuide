-- AetherGuide/QuestLogSpace.lua
-- Quest log space warning (4.5): before a run of pickups that would overfill
-- your quest log, the step says so, while there's still time to drop a
-- quest. It plays the route forward from the current step (up to LOOK_AHEAD
-- steps): each pickup you don't have takes a slot, each hand-in of a quest
-- you'd have frees one. When the count goes over the game's limit, the
-- warning names the pickup that won't fit. /ag tidy lists what could go.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Tidy = Engine.QuestLogTidy
if not Tidy then return end

local LS = {}
Engine.QuestLogSpace = LS

LS.LOOK_AHEAD = 40

Engine:RegisterSetting({
    key = "logSpaceWarning", section = "quests", default = true,
    label = "Warn before the quest log fills up",
    tooltip = "When the next pickups on the route would overfill your quest log, the step says so before you get there, so you can drop a quest first.",
})

local function Done(q)
    return Engine.IsQuestDone and Engine:IsQuestDone(q) or false
end

-- Plays the route forward. inLog = { [questId] = true } for quests in your
-- log now, count = how many, max = the game's limit. Returns nil when it all
-- fits, else { idx = the pickup that won't fit, questId, free = pickups that
-- still fit before it }.
function LS.Forecast(guide, idx, inLog, count, max)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or not max then return nil end
    -- At most one pickup per applicable step. Once even that upper bound
    -- fits, no later pickup in this forecast can trigger a warning.
    if max - count >= LS.LOOK_AHEAD then return nil end
    local have, n, pickups = {}, count, 0
    for q in pairs(inLog) do have[q] = true end
    local seen = 0
    local i = idx
    while i <= #guide.steps and seen < LS.LOOK_AHEAD do
        local s = guide.steps[i]
        if Engine:IsStepApplicable(s) and not Engine:IsStepSkipped(guide.id, i) then
            seen = seen + 1
            local q = tonumber(s.questId)
            if q and s.action == "ACCEPT" and not have[q] and not Done(q)
                and Engine:QuestAvailability(s, guide) ~= "closed" then
                if n >= max then
                    return { idx = i, questId = q, free = pickups }
                end
                have[q], n, pickups = true, n + 1, pickups + 1
            elseif q and s.action == "TURNIN" and have[q] then
                have[q], n = nil, n - 1
            end
        end
        if max - n >= LS.LOOK_AHEAD - seen then return nil end
        i = i + 1
    end
    return nil
end

local cache = { key = nil, result = nil }
function LS:Invalidate() cache.key = nil end

function LS:Check(guide, idx)
    local quests = Tidy:LogQuests()
    local max = Tidy:MaxQuests()
    local key = tostring(guide and guide.id) .. ":" .. tostring(idx) .. ":" .. #quests .. ":" .. tostring(max)
    if cache.key == key then return cache.result end
    local inLog = {}
    for _, q in ipairs(quests) do if q.questID then inLog[tonumber(q.questID) or q.questID] = true end end
    local result = LS.Forecast(guide, idx, inLog, #quests, max)
    cache.key, cache.result = key, result
    return result
end

function LS:Line(step, guide, idx)
    if not Engine:GetSetting("logSpaceWarning") or not guide or not idx then return nil end
    local f = self:Check(guide, idx)
    if not f then return nil end
    local title = Engine:QuestTitle(f.questId) or ("#" .. f.questId)
    local text
    if f.free == 0 then
        text = (L["Your quest log is full: %s won't fit. Drop a quest first (/ag tidy)."]):format(title)
    elseif f.free == 1 then
        text = (L["Your quest log has room for one more pickup: %s won't fit. Drop a quest first (/ag tidy)."]):format(title)
    else
        text = (L["Your quest log fills up in %d pickups: %s won't fit. Drop a quest first (/ag tidy)."]):format(f.free, title)
    end
    return AetherGuide:ThemeText("|cffffb366") .. text .. "|r"
end
Engine:RegisterNoteLine("logSpaceWarning", function(step, guide, idx) return LS:Line(step, guide, idx) end, 36)

if CreateFrame then
    local events = AetherGuide:EventFrame("QuestLogSpace")
    AetherGuide.SafeRegister(events, "QUEST_LOG_UPDATE")
    AetherGuide.SafeRegister(events, "QUEST_TURNED_IN")
    events:SetScript("OnEvent", function() LS:Invalidate() end)
end
Engine:RegisterCallback("STEP_CHANGED", function() LS:Invalidate() end)
