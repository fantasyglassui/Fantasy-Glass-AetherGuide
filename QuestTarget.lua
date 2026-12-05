-- AetherGuide/QuestTarget.lua
-- Target button (roadmap, 4.0): one key (Key Bindings, AddOns, AetherGuide,
-- "Target a quest monster") targets the nearest creature you still need for
-- a quest. It uses the same "still needed" check as the quest marks on
-- nameplates, so nameplates must be on. Targeting is a protected action, so
-- this is a secure button: its macro is set while you're out of combat and
-- keeps working during a fight.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local QT = {}
Engine.QuestTarget = QT

BINDING_NAME_CLICK_AetherGuideTargetButton_LeftButton = L["Target a quest monster"]

-- The macro for a list of names, nearest-first order not needed: the game's
-- /targetexact takes the nearest creature with that name. Pure.
function QT.Macro(names)
    local lines = {}
    for i = 1, math.min(#names, 6) do lines[#lines + 1] = "/targetexact " .. names[i] end
    if #lines == 0 then return "" end
    return table.concat(lines, "\n")
end

local button = CreateFrame("Button", "AetherGuideTargetButton", UIParent, "SecureActionButtonTemplate")
local function Set(k, v) if button.SetAttribute then button:SetAttribute(k, v) end end
Set("type", "macro")
Set("macrotext", "")
if button.RegisterForClicks then button:RegisterForClicks("AnyUp", "AnyDown") end
QT.button = button

-- Names of creatures on nameplates that still count for a quest. The last
-- one targeted wins on a tie, so pressing again moves on to the others.
function QT:Names()
    local names, seen = {}, {}
    local NQ = Engine.NameplateQuests
    if not (NQ and C_NamePlate and C_NamePlate.GetNamePlates) then return names end
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    for _, plate in ipairs(ok and plates or {}) do
        local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if unit and NQ:Needed(unit) then
            local name = Engine.Plain(UnitName and UnitName(unit))
            if name and not seen[name] then seen[name] = true; names[#names + 1] = name end
        end
    end
    table.sort(names)
    return names
end

QT.macro = ""
function QT:Update()
    if InCombatLockdown and InCombatLockdown() then self.dirty = true return end
    self.dirty = false
    local text = QT.Macro(self:Names())
    if text ~= self.macro then
        self.macro = text
        Set("macrotext", text)
    end
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "QUEST_LOG_UPDATE", "PLAYER_REGEN_ENABLED" }) do
    events:RegisterEvent(e)
end
local pending = false
events:SetScript("OnEvent", Engine:Guard("questTarget", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        if QT.dirty then QT:Update() end
        return
    end
    if pending then return end
    if C_Timer and C_Timer.After then
        pending = true
        C_Timer.After(0.3, function() pending = false; QT:Update() end)
    else
        QT:Update()
    end
end))
