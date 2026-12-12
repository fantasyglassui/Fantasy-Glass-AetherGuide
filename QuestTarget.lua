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

-- The macro for a list of needed names. Each press targets the nearest
-- creature of one kind (the game's /targetexact picks the nearest with that
-- name); with several kinds about, it starts with the one after your current
-- target's, so pressing again moves on. Pure: names sorted, current = the
-- target's name or nil.
function QT.Pick(names, current)
    if #names == 0 then return nil end
    for i, n in ipairs(names) do
        if n == current then return names[i % #names + 1] end
    end
    return names[1]
end

function QT.Macro(name)
    return name and ("/targetexact " .. name) or ""
end

local button = CreateFrame("Button", "AetherGuideTargetButton", UIParent, "SecureActionButtonTemplate")
local function Set(k, v) if button.SetAttribute then button:SetAttribute(k, v) end end
Set("type", "macro")
Set("macrotext", "")
if button.RegisterForClicks then button:RegisterForClicks("AnyUp", "AnyDown") end
QT.button = button

-- Names of creatures on nameplates that still count for a quest, sorted.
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
    -- The button is secure: in combat its macro waits for the fight to end (9122).
    if InCombatLockdown and Engine.Plain(InCombatLockdown()) == true then
        self.dirty = true
        if Engine.OutOfCombat then Engine:OutOfCombat("questTarget", function() if QT.dirty then QT:Update() end end) end
        return
    end
    self.dirty = false
    local current = Engine.Plain(UnitName and UnitName("target"))
    local text = QT.Macro(QT.Pick(self:Names(), current))
    if text ~= self.macro then
        self.macro = text
        Set("macrotext", text)
    end
end

local events = AetherGuide:EventFrame("QuestTarget")
for _, e in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "QUEST_LOG_UPDATE", "PLAYER_TARGET_CHANGED" }) do
    AetherGuide.SafeRegister(events, e)
end
-- Nameplates come and go in storms: one update per burst (9125).
local refresh = Engine.Coalesce and Engine:Coalesce("questTarget", function() QT:Update() end, 0.3)
    or function() QT:Update() end
events:SetScript("OnEvent", Engine:Guard("questTarget", function() refresh() end))
