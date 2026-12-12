-- AetherGuide/QuestTooltip.lua
-- Quest needs on tooltips: point at a creature or object and the tooltip
-- says which of your current quests it counts for and how many you still
-- need ("Goretusk Liver Pie: Goretusk Liver 3/8, 5 to go").
--
-- Where the answer comes from, most sure first:
--   * If the game's own tooltip already lists quest progress, we add nothing.
--   * Route data: a step for the quest that names what counts for it
--       mobs = { "Goretusk", "Bellygrub" }   creature names (English)
--       mobIds = { 157, 345 }                creature (NPC) IDs
--       objects = { "Sack of Oats" }         object names (English)
--       objectIds = { 3657 }                 object IDs
--     The step's objective / objectiveType / objectiveSlot pick which
--     objective it is; without them, only a quest with one objective left
--     is shown.
--   * The quest log: a kill objective named exactly like the creature
--     ("Kobold Vermin slain: 3/10").
-- When none of these is sure, no line is added.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local QT = {}
Engine.QuestTooltip = QT

Engine:RegisterSetting({
    key = "questTooltips", section = "quests",
    label = "Quest needs on tooltips",
    tooltip = "When you point at a creature or object, show which of your quests it counts for and how many you still need.",
    default = true,
})

local Plain = Engine.Plain
local function Lower(s) s = Plain(s); return type(s) == "string" and s:lower() or nil end

local function List(v)
    if v == nil then return nil end
    if type(v) == "table" then return v end
    return { v }
end

-- Creature or object ID from a GUID ("Creature-0-1465-0-2105-448-000043F59F").
function QT.IdFromGUID(guid)
    guid = Plain(guid)
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if not kind then return nil end
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id), "unit" end
    if kind == "GameObject" then return tonumber(id), "object" end
    return nil
end

-- The objective's name without its count: "Kobold Vermin slain: 3/10" and
-- "3/10 Kobold Vermin slain" both give "kobold vermin".
local function ObjectiveName(text)
    if type(text) ~= "string" then return nil end
    local t = text:gsub("^%s*%d+%s*/%s*%d+%s+", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
    t = t:gsub("%s+[Ss]lain$", ""):gsub("%s+[Kk]illed$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    return t ~= "" and t:lower() or nil
end
QT.ObjectiveName = ObjectiveName

---------------------------------------------------------------------------
-- Your quest log, read once and kept until it changes.
---------------------------------------------------------------------------
local questLog
function QT:Invalidate() questLog = nil end

function QT:QuestLog()
    if questLog then return questLog end
    local list = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.GetQuestObjectives then
        local n = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, n do
            local info = C_QuestLog.GetInfo(i)
            local qid = info and not info.isHeader and tonumber(info.questID)
            if qid and qid > 0 then
                list[#list + 1] = {
                    id = qid,
                    title = info.title,
                    objectives = C_QuestLog.GetQuestObjectives(qid) or {},
                }
            end
        end
    end
    questLog = list
    return list
end

---------------------------------------------------------------------------
-- Route data: which quests each creature or object counts for, per guide.
---------------------------------------------------------------------------
local routeIndex = setmetatable({}, { __mode = "k" })
function QT:RouteIndex(guide)
    if not guide then return nil end
    local idx = routeIndex[guide]
    if idx then return idx end
    idx = { unitName = {}, unitId = {}, objectName = {}, objectId = {} }
    local function add(map, key, qid, step)
        if key == nil then return end
        map[key] = map[key] or {}
        local t = map[key]
        t[#t + 1] = { questId = qid, step = step }
    end
    for _, step in ipairs(guide.steps or {}) do
        local qid = tonumber(step.questId)
        if qid then
            for _, v in ipairs(List(step.mobs) or {}) do add(idx.unitName, Lower(v), qid, step) end
            for _, v in ipairs(List(step.mobIds) or {}) do add(idx.unitId, tonumber(v), qid, step) end
            for _, v in ipairs(List(step.objects) or {}) do add(idx.objectName, Lower(v), qid, step) end
            for _, v in ipairs(List(step.objectIds) or {}) do add(idx.objectId, tonumber(v), qid, step) end
        end
    end
    routeIndex[guide] = idx
    return idx
end

local function Unfinished(obj)
    if not obj or obj.finished then return false end
    local need, have = tonumber(obj.numRequired) or 0, tonumber(obj.numFulfilled) or 0
    return need > 0 and have < need
end

-- The tooltip lines for a creature or object. kind = "unit" or "object".
-- Returns a list (empty when there's nothing sure to say).
function QT:Lines(name, id, kind)
    local lname = Lower(name)
    if not lname and not id then return {} end
    local log = self:QuestLog()
    if #log == 0 then return {} end

    -- Route steps that name this creature or object, by quest.
    local byQuest = {}
    local idx = self:RouteIndex(Engine:GetActiveGuide())
    if idx then
        local names = kind == "object" and idx.objectName or idx.unitName
        local ids = kind == "object" and idx.objectId or idx.unitId
        for _, hits in ipairs({ lname and names[lname] or false, id and ids[id] or false }) do
            for _, hit in ipairs(hits or {}) do
                byQuest[hit.questId] = byQuest[hit.questId] or {}
                table.insert(byQuest[hit.questId], hit.step)
            end
        end
    end

    local lines = {}
    for _, q in ipairs(log) do
        local found, seen = {}, {}
        local function take(obj)
            if obj and not seen[obj] and Unfinished(obj) then
                seen[obj] = true
                found[#found + 1] = obj
            end
        end
        for _, step in ipairs(byQuest[q.id] or {}) do
            local obj = Engine:FindStepObjective(step, q.objectives)
            if obj then
                take(obj)
            elseif not step.objective and not step.objectiveType then
                -- No objective named: only sure when one is left.
                local open = {}
                for _, o in ipairs(q.objectives) do if Unfinished(o) then open[#open + 1] = o end end
                if #open == 1 then take(open[1]) end
            end
        end
        if kind ~= "object" and lname and #lname >= 3 then
            for _, o in ipairs(q.objectives) do
                if o.type == "monster" and ObjectiveName(o.text) == lname then take(o) end
            end
        end
        for _, o in ipairs(found) do
            local need, have = tonumber(o.numRequired), tonumber(o.numFulfilled) or 0
            local what = ObjectiveName(o.text)
            local label = o.text and o.text:gsub("^%s*%d+%s*/%s*%d+%s+", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "") or ""
            if label == "" or not what then label = L["Objective"] end
            lines[#lines + 1] = (AetherGuide:ThemeText(L["|cffffd966%s|r: %s %d/%d, %d to go"])):format(q.title or ("Quest " .. q.id), label, have, need, need - have)
        end
    end
    return lines
end

---------------------------------------------------------------------------
-- Tooltip hooks
---------------------------------------------------------------------------
-- The game's own tooltip already shows quest progress for this one.
local function GameShowsQuests(data)
    local types = Enum and Enum.TooltipDataLineType
    if not types or type(data) ~= "table" or type(data.lines) ~= "table" then return false end
    for _, line in ipairs(data.lines) do
        local t = Engine.Plain(line.type)
        if t ~= nil and (t == types.QuestObjective or t == types.QuestTitle or t == types.QuestPlayer) then
            return true
        end
    end
    return false
end
QT.GameShowsQuests = GameShowsQuests

function QT:Decorate(tooltip, name, guid, kind, data)
    if not Engine:GetSetting("questTooltips") then return end
    if GameShowsQuests(data) then return end
    local id, guidKind = QT.IdFromGUID(guid)
    if guidKind and guidKind ~= kind then id = nil end
    local lines = self:Lines(name, id, kind)
    if #lines == 0 then return end
    for _, text in ipairs(lines) do tooltip:AddLine(text, 0.92, 0.95, 1.0, true) end
    if tooltip.Show then tooltip:Show() end
end

local function OnUnit(tooltip, data)
    if tooltip ~= GameTooltip or not tooltip.GetUnit then return end
    -- The unit token can be a secret value too, and the game refuses one in
    -- UnitIsPlayer and the like: then go by the tooltip's own data (its GUID
    -- and first line) and never touch the unit.
    local _, unit = tooltip:GetUnit()
    unit = Plain(unit)
    local first = type(data) == "table" and type(data.lines) == "table" and data.lines[1]
    local guid = Plain(type(data) == "table" and data.guid) or (unit and Plain(UnitGUID and UnitGUID(unit)))
    if type(guid) == "string" and guid:match("^Player%-") then return end
    if unit and UnitIsPlayer and AetherGuide.Plain(UnitIsPlayer(unit)) then return end
    if not unit and not guid then return end
    local name = (unit and Plain(UnitName and UnitName(unit))) or Plain(first and first.leftText)
    if not name then return end
    QT:Decorate(tooltip, name, guid, "unit", data)
end

local function OnObject(tooltip, data)
    if tooltip ~= GameTooltip or type(data) ~= "table" then return end
    local first = type(data.lines) == "table" and data.lines[1]
    local name = Plain(first and first.leftText)
    if not name then return end
    QT:Decorate(tooltip, name, Plain(data.guid), "object", data)
end
QT.OnUnit, QT.OnObject = OnUnit, OnObject

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    if Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, Engine:Guard("quest tooltip", OnUnit))
    end
    if Enum.TooltipDataType.Object then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, Engine:Guard("quest tooltip", OnObject))
    end
elseif GameTooltip and GameTooltip.HookScript then
    -- Older tooltip code: creatures only.
    GameTooltip:HookScript("OnTooltipSetUnit", Engine:Guard("quest tooltip", function(tt) OnUnit(tt, nil) end))
end

local events = AetherGuide:EventFrame("QuestTooltip")
AetherGuide.SafeRegister(events, "QUEST_LOG_UPDATE")
AetherGuide.SafeRegister(events, "QUEST_ACCEPTED")
AetherGuide.SafeRegister(events, "QUEST_REMOVED")
AetherGuide.SafeRegister(events, "UNIT_QUEST_LOG_CHANGED")
events:SetScript("OnEvent", function() questLog = nil end)
