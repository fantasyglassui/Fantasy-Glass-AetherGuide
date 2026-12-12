-- AetherGuide/OptionalSummary.lua
-- Optional step summary (4.5): when the route leaves a zone, a line in chat
-- lists the optional quests there that you skipped, and what each gave you
-- last time if you've done it before (QuestRate.lua's records; nothing is
-- guessed). Once per zone each session.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local OS = {}
Engine.OptionalSummary = OS

OS.MAX_NAMES = 6

Engine:RegisterSetting({
    key = "optionalSummary", section = "quests", default = false,
    label = "Skipped optional quests when leaving a zone",
    tooltip = "When the route leaves a zone, list the optional quests there you skipped, with the experience they gave you before if you've done them.",
})

local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) and true or false end
local function Done(q) return Engine.IsQuestDone and Engine:IsQuestDone(q) or false end

-- Optional quests picked up in zone before idx that you neither have nor did.
function OS.Skipped(guide, idx, zone)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or not zone then return {} end
    local out, seen = {}, {}
    for i = 1, math.min((idx or 1) - 1, #guide.steps) do
        local s = guide.steps[i]
        local q = tonumber(s.questId)
        if q and s.optional and s.action == "ACCEPT" and s.zoneMapId == zone and not seen[q]
            and Engine:IsStepApplicable(s) and not OnQuest(q) and not Done(q) then
            seen[q] = true
            out[#out + 1] = q
        end
    end
    return out
end

local function MapName(id)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
    return info and Engine.Plain(info.name) or nil
end

OS.told = {}
OS.lastZone = nil

-- The step changed: if the route left a zone, say what was skipped there.
function OS:StepChanged(guide, idx)
    local step = guide and idx and guide.steps[idx]
    local zone = step and step.zoneMapId
    local left = self.lastZone
    if zone then self.lastZone = zone end
    if not (left and zone and left ~= zone) or not Engine:GetSetting("optionalSummary") then return nil end
    local key = tostring(guide.id) .. ":" .. tostring(left)
    if self.told[key] then return nil end
    local list = OS.Skipped(guide, idx, left)
    if #list == 0 then return nil end
    self.told[key] = true
    local rates = Engine.QuestRate and Engine.QuestRate.Data() or {}
    local fmt = Engine.Pace and Engine.Pace.FormatXP or tostring
    local names = {}
    for i, q in ipairs(list) do
        if i > OS.MAX_NAMES then names[#names + 1] = (L["%d more"]):format(#list - OS.MAX_NAMES); break end
        local name = Engine:QuestTitle(q) or ("#" .. q)
        local rec = rates[q]
        if type(rec) == "table" and tonumber(rec.xp) then
            name = name .. " " .. (L["(%s XP when you did it before)"]):format(fmt(tonumber(rec.xp)))
        end
        names[#names + 1] = name
    end
    local text = (L["leaving %s: optional quests you skipped there: %s."]):format(MapName(left) or L["this zone"], table.concat(names, ", "))
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text)
    return text
end

Engine:RegisterCallback("STEP_CHANGED", function()
    local _, idx, guide = Engine:GetActiveStep()
    OS:StepChanged(guide, idx)
end)
