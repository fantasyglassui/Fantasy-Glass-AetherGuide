-- AetherGuide/KillCredit.lua
-- Kill credit check (4.5): when you target a monster your quest needs and
-- someone else has already tagged it (the game greys its name:
-- UnitIsTapDenied), a line says killing it won't count, once per monster.
-- "Your quest needs it": the quest tooltip lines (QuestTooltip.lua: route
-- data or a kill objective named like it), or the current step's quest
-- monsters from the guidance data.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local KC = {}
Engine.KillCredit = KC

Engine:RegisterSetting({
    key = "killCreditCheck", section = "quests", default = true,
    label = "Warn about monsters tagged by others",
    tooltip = "When you target a monster your quest needs and someone else tagged it first, say that killing it won't count for you.",
})

local function NpcId(guid)
    guid = Plain(guid)
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
end

-- Does a quest you're on need this monster?
function KC.Needed(name, guid)
    local id = NpcId(guid)
    local QT = Engine.QuestTooltip
    if QT and name and #QT:Lines(name, id, "unit") > 0 then return true end
    local step = Engine:GetActiveStep()
    local G = Engine.Guidance
    local d = G and G.Data and G:Data()
    local mobs = id and step and step.questId and d and d.questMobs and d.questMobs[step.questId]
    for _, m in ipairs(mobs or {}) do if m == id then return true end end
    return false
end

KC.told = {}
-- Checks a unit. Returns the warning said, or nil.
function KC:Check(unit)
    if not Engine:GetSetting("killCreditCheck") then return nil end
    if not (UnitExists and Plain(UnitExists(unit))) then return nil end
    if UnitIsPlayer and Plain(UnitIsPlayer(unit)) then return nil end
    if UnitIsDead and Plain(UnitIsDead(unit)) then return nil end
    if not (UnitIsTapDenied and Plain(UnitIsTapDenied(unit))) then return nil end
    local guid = Plain(UnitGUID and UnitGUID(unit))
    if not guid or self.told[guid] then return nil end
    local name = Plain(UnitName and UnitName(unit))
    if not KC.Needed(name, guid) then return nil end
    self.told[guid] = true
    local text = (L["someone else tagged this %s: killing it won't count for your quest."]):format(name or L["monster"])
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. AetherGuide:ThemeText("|cffffb366") .. text .. "|r")
    return text
end

if CreateFrame then
    local events = AetherGuide:EventFrame("KillCredit")
    AetherGuide.SafeRegister(events, "PLAYER_TARGET_CHANGED")
    AetherGuide.SafeRegister(events, "UNIT_FLAGS")
    events:SetScript("OnEvent", Engine:Guard("killCredit", function(_, event, unit)
        if event == "UNIT_FLAGS" and Plain(unit) ~= "target" then return end
        KC:Check("target")
    end))
end
