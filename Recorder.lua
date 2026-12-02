-- AetherGuide/Recorder.lua
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Recorder = {}
Engine.Recorder = Recorder

local recording = false
local recordedSteps = {}
local completedObjectiveQuests = {}
local sessionMeta = nil

local function GetPlayerCoords()
    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not mapId then return 0, 0, 0 end
    local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapId, "player")
    if not pos then return mapId, 0, 0 end
    local x = tonumber(("%.1f"):format((pos.x or 0) * 100)) or 0
    local y = tonumber(("%.1f"):format((pos.y or 0) * 100)) or 0
    return mapId, x, y
end

local function GetQuestName(questId)
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        return C_QuestLog.GetTitleForQuestID(questId) or L["Quest #%s"]:format(tostring(questId))
    end
    return L["Quest #%s"]:format(tostring(questId))
end

local function AppendStep(action, questId, customNote)
    if not recording then return end
    local mapId, x, y = GetPlayerCoords()
    local qName = GetQuestName(questId)
    local defaultNote = (action == "ACCEPT" and L["Accept %s"]:format(qName))
        or (action == "COMPLETE" and L["Complete objectives for %s"]:format(qName))
        or (action == "TURNIN" and L["Turn in %s"]:format(qName))
        or qName

    table.insert(recordedSteps, {
        action = action,
        questId = questId,
        zoneMapId = mapId,
        x = x,
        y = y,
        note = customNote or defaultNote,
    })

    print((AetherGuide:ThemeText("|cff66d9ff[AetherGuide Rec]|r ") .. L["#%d [%s] %s (Map %d @ %.1f, %.1f)"]):format(
        #recordedSteps, action, qName, mapId, x, y
    ))
end

function Recorder:Start(title, category)
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "Both"
    local lvl = UnitLevel and UnitLevel("player") or 1
    local stamp = tostring(GetTime and math.floor(GetTime()) or math.random(1000, 9999))

    sessionMeta = {
        id = "rec_" .. stamp,
        title = (title and title ~= "") and title or L["Recorded Route %s"]:format(stamp),
        category = (category and category ~= "") and category or L["Recorded Routes"],
        faction = faction,
        minLevel = lvl,
        maxLevel = math.min(60, lvl + 5),
        steps = {},
    }
    recordedSteps = {}
    completedObjectiveQuests = {}
    recording = true

    print(AetherGuide:ThemeText("|cff66d9ff") .. L["AetherGuide Recorder STARTED."] .. "|r " .. L["Quest accepts, completions, and turn-ins will be captured."])
end

function Recorder:AddManualMark(note)
    if not recording then
        print(AetherGuide:ThemeText("|cffff4444") .. L["Start recording first with /ag rec start."] .. "|r")
        return
    end
    local step = Engine:GetActiveStep()
    local qid = (step and step.questId) or 0
    AppendStep("COMPLETE", qid, (note and note ~= "") and note or L["Waypoint marker"])
end

function Recorder:Stop()
    if not recording then
        print(AetherGuide:ThemeText("|cffff8800") .. L["AetherGuide Recorder is not running."] .. "|r")
        return nil
    end
    recording = false
    if sessionMeta then
        sessionMeta.steps = recordedSteps
    end
    print(AetherGuide:ThemeText("|cff66d9ff") .. L["AetherGuide Recorder STOPPED."] .. "|r " .. L["Captured %d steps. Use /ag rec load to play or /ag export to copy."]:format(#recordedSteps))
    return self:BuildGuideTable()
end

function Recorder:BuildGuideTable()
    if not sessionMeta or #recordedSteps == 0 then
        return nil, L["No recorded steps available."]
    end
    return {
        id = sessionMeta.id,
        title = sessionMeta.title,
        category = sessionMeta.category,
        faction = sessionMeta.faction,
        minLevel = sessionMeta.minLevel,
        maxLevel = sessionMeta.maxLevel,
        steps = recordedSteps,
    }
end

function Recorder:LoadIntoEngine()
    local guide = self:BuildGuideTable()
    if not guide then
        print(AetherGuide:ThemeText("|cffff4444") .. L["No recorded steps to load."] .. "|r")
        return false
    end

    if Engine:GetGuide(guide.id) then
        guide.id = guide.id .. "_" .. tostring(math.random(10, 99))
    end

    local ok = Engine:RegisterGuide(guide)
    if ok then
        if AetherGuideDB then
            AetherGuideDB.recordedGuides = AetherGuideDB.recordedGuides or {}
            AetherGuideDB.recordedGuides[guide.id] = guide
        end
        Engine:SelectGuide(guide.id)
        print(AetherGuide:ThemeText("|cff66d9ff") .. L["Loaded & saved recorded guide:"] .. "|r " .. guide.title)
        return true
    end
    return false
end

function Recorder:LoadSavedRecordings()
    if not AetherGuideDB or type(AetherGuideDB.recordedGuides) ~= "table" then
        return
    end
    for id, guide in pairs(AetherGuideDB.recordedGuides) do
        if type(guide) == "table" and type(guide.steps) == "table" and #guide.steps > 0 then
            guide.id = id
            Engine:RegisterGuide(guide)
        end
    end
end

function Recorder:IsRecording()
    return recording
end

local recFrame = CreateFrame("Frame")
recFrame:RegisterEvent("QUEST_ACCEPTED")
recFrame:RegisterEvent("QUEST_TURNED_IN")
recFrame:RegisterEvent("QUEST_LOG_UPDATE")

recFrame:SetScript("OnEvent", Engine:Guard("recorder", function(_, event, arg1)
    if not recording then return end

    if event == "QUEST_ACCEPTED" and type(arg1) == "number" then
        AppendStep("ACCEPT", arg1)

    elseif event == "QUEST_TURNED_IN" and type(arg1) == "number" then
        AppendStep("TURNIN", arg1)

    elseif event == "QUEST_LOG_UPDATE" and C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
        local numEntries = C_QuestLog.GetNumQuestLogEntries()
        for i = 1, numEntries do
            local info = C_QuestLog.GetInfo(i)
            if info and info.questID and not info.isHeader and not completedObjectiveQuests[info.questID] then
                local ready = (C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(info.questID))
                    or (C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID))
                if ready then
                    completedObjectiveQuests[info.questID] = true
                    AppendStep("COMPLETE", info.questID)
                end
            end
        end
    end
end))
