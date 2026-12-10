-- AetherGuide/EscortReady.lua
-- Party ready check for escorts (4.5): on an escort quest step in a group,
-- a line says who still lacks the quest (everyone needs it before the escort
-- starts), and the group leader or an assistant gets a "Ready check" button
-- above the tracker. The ready check only starts when you click it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local ER = {}
Engine.EscortReady = ER

ER.REST = 30 -- seconds the button rests after a ready check

Engine:RegisterSetting({
    key = "escortReady", section = "party",
    label = "Ready check before escorts",
    tooltip = "On escort quest steps in a group, say who doesn't have the quest yet, and give the group leader a ready check button.",
    default = true,
    onChange = function() if Engine.GroupBar then Engine.GroupBar:Refresh() end end,
})

local function P(v) return Engine.Plain(v) end
local function Now() return (GetTime and GetTime()) or os.time() end

local function Grouped()
    return IsInGroup and P(IsInGroup()) and true or false
end

-- The escort quest of the step you're on, or nil.
function ER:Quest(step)
    if Engine:GetSetting("escortReady") == false then return nil end
    step = step or Engine:GetActiveStep()
    local ES = Engine.Escorts
    local qid = step and tonumber(step.questId)
    if not (qid and ES and ES:IsEscort(qid)) then return nil end
    if step.action ~= "ACCEPT" and step.action ~= "COMPLETE" then return nil end
    return qid, step
end

function ER:CanLead()
    if UnitIsGroupLeader and P(UnitIsGroupLeader("player")) then return true end
    if UnitIsGroupAssistant and P(UnitIsGroupAssistant("player")) then return true end
    return false
end

local checkedAt = -100
function ER:CanCheck()
    if not Grouped() or not self:Quest() or not DoReadyCheck then return false end
    return self:CanLead() and Now() - checkedAt >= self.REST
end

function ER:ReadyCheck()
    if not DoReadyCheck then return false end
    checkedAt = Now()
    DoReadyCheck()
    return true
end

-- Pure: the line. missing = names without the quest; accept = on the
-- accept step.
function ER.Text(missing, accept)
    if missing and #missing > 0 then
        return (L["Escort: everyone needs the quest before it starts. Missing: %s."]):format(table.concat(missing, ", "))
    end
    if accept then return L["Escort: take it once everyone is here; a ready check helps."] end
    return L["Escort: check everyone is ready before you start it."]
end

function ER:Line(step)
    local qid
    qid, step = self:Quest(step)
    if not qid or not Grouped() then return nil end
    local missing
    if step.action == "COMPLETE" and Engine.Party then missing = Engine.Party:Missing(qid) end
    return AetherGuide:ThemeText("|cffffd966") .. ER.Text(missing, step.action == "ACCEPT") .. "|r"
end

Engine:RegisterNoteLine("escortReady", function(step) return ER:Line(step) end, 12)

if Engine.GroupBar then
    Engine.GroupBar:Add({
        id = "escortReady", order = 5, width = 90,
        label = function() return L["Ready check"] end,
        tooltip = function() return L["Ask your group if everyone is ready to start the escort."] end,
        shown = function() return ER:CanCheck() end,
        click = function() ER:ReadyCheck() end,
    })
end
