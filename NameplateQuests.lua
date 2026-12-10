-- AetherGuide/NameplateQuests.lua
-- Quest marks on nameplates (roadmap #91): a small quest badge over the
-- nameplate of any creature that still counts for one of your quests, so a
-- pack of mobs shows at a glance which ones you need.
--
-- It asks the same question as quest tooltips (QuestTooltip.lua: route data
-- first, then the quest log), so a creature gets a mark only when that answer
-- is sure. Marks update as your quest log changes: once you have all 8
-- livers, the boars lose their mark.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local NQ = {}
Engine.NameplateQuests = NQ

Engine:RegisterSetting({
    key = "nameplateQuests", section = "quests",
    label = "Quest marks on nameplates",
    tooltip = "Put a small quest mark over the nameplate of creatures you still need for a quest. Nameplates must be turned on (V by default).",
    default = true,
})

NQ.ICON = Engine.Icons and Engine.Icons.Path("questmob") or "Interface\\TargetingFrame\\PortraitQuestBadge"
NQ.SIZE = 16

local marks = {} -- unit token -> mark texture (reused per plate)

local function Plate(unit)
    return C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit) or nil
end

-- Does this unit still count for a quest?
function NQ:Needed(unit)
    if not (UnitExists and Engine.Plain(UnitExists(unit))) then return false end
    -- A secret answer can't be tested: only a plain "not a player" goes on.
    if UnitIsPlayer and Engine.Plain(UnitIsPlayer(unit)) ~= false then return false end
    if Engine.Plain(UnitIsDead and UnitIsDead(unit)) then return false end
    local QT = Engine.QuestTooltip
    if not QT then return false end
    local guid = Engine.Plain(UnitGUID and UnitGUID(unit))
    local id = guid and QT.IdFromGUID(guid)
    local name = Engine.Plain(UnitName and UnitName(unit))
    if not name then return false end
    local lines = QT:Lines(name, id, "unit")
    return #lines > 0, #lines
end

local function MarkFor(plate)
    if plate.AetherGuideQuestMark then return plate.AetherGuideQuestMark end
    local tex = plate:CreateTexture(nil, "OVERLAY")
    tex:SetTexture(NQ.ICON)
    tex:SetSize(NQ.SIZE, NQ.SIZE)
    -- Left of the health bar, where it doesn't cover the name or raid marks.
    local anchor = plate.UnitFrame and plate.UnitFrame.healthBar or plate
    tex:SetPoint("RIGHT", anchor, "LEFT", -2, 0)
    tex:Hide()
    plate.AetherGuideQuestMark = tex
    return tex
end

function NQ:Update(unit)
    local plate = Plate(unit)
    if not plate then marks[unit] = nil; return end
    local mark = MarkFor(plate)
    marks[unit] = mark
    local on = Engine:GetSetting("nameplateQuests")
    if on and self:Needed(unit) then mark:Show() else mark:Hide() end
end

function NQ:Hide(unit)
    local mark = marks[unit]
    if mark then mark:Hide() end
    marks[unit] = nil
end

function NQ:UpdateAll()
    if Engine.QuestTooltip then Engine.QuestTooltip:Invalidate() end
    for unit in pairs(marks) do self:Update(unit) end
end

local events = AetherGuide:EventFrame("NameplateQuests")
AetherGuide.SafeRegister(events, "NAME_PLATE_UNIT_ADDED")
AetherGuide.SafeRegister(events, "NAME_PLATE_UNIT_REMOVED")
AetherGuide.SafeRegister(events, "QUEST_LOG_UPDATE")
AetherGuide.SafeRegister(events, "UNIT_QUEST_LOG_CHANGED")
-- Quest log updates come in bursts; repaint at most a few times a second.
local pending = false
local function Soon()
    if pending then return end
    pending = true
    local run = function() pending = false; NQ:UpdateAll() end
    if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
end
events:SetScript("OnEvent", Engine:Guard("nameplateQuests", function(_, event, unit)
    unit = Engine.Plain(unit) -- a secret unit token can't be used: skip it
    if (event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED") and not unit then return end
    if event == "NAME_PLATE_UNIT_ADDED" then
        NQ:Update(unit)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        NQ:Hide(unit)
    elseif event == "UNIT_QUEST_LOG_CHANGED" and unit ~= "player" then
        return
    else
        Soon()
    end
end))

-- Turning the setting off or on repaints the plates on screen.
Engine:RegisterCallback("SETTING_CHANGED", function(key)
    if key == "nameplateQuests" then NQ:UpdateAll() end
end)
Engine:RegisterCallback("STEP_CHANGED", function() Soon() end)
