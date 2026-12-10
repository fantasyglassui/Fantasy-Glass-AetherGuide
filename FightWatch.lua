-- AetherGuide/FightWatch.lua
-- Fight warnings (4.5):
--   * Low health sound: one clear sound when your health drops under 30%
--     (the warning sound you picked with /ag sound). It plays again only
--     after you're back over half health.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local FW = {}
Engine.FightWatch = FW

FW.LOW = 0.30
FW.REARM = 0.50

Engine:RegisterSetting({
    key = "lowHealthSound", section = "quests", default = true,
    label = "Sound at low health",
    tooltip = "Play one clear warning sound when your health drops under 30%. It plays again once you're back over half health.",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

local function Share(unit, kind)
    local cur, max
    if kind == "power" then
        cur, max = P(UnitPower and UnitPower(unit, 0)), P(UnitPowerMax and UnitPowerMax(unit, 0))
    else
        cur, max = P(UnitHealth and UnitHealth(unit)), P(UnitHealthMax and UnitHealthMax(unit))
    end
    if not cur or not max or max <= 0 then return nil end
    return cur / max
end
FW.Share = Share

local function Warn()
    if Engine.PlayWarningSound then return Engine.PlayWarningSound() end
    if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
end

---------------------------------------------------------------------------
-- Low health sound
---------------------------------------------------------------------------
-- New armed state, and whether to play now. Pure.
function FW.Health(armed, share)
    if not share then return armed, false end
    if armed and share < FW.LOW then return false, true end
    if not armed and share >= FW.REARM then return true, false end
    return armed, false
end

FW.armed = true
function FW:OnHealth()
    if UnitIsDeadOrGhost and P(UnitIsDeadOrGhost("player")) then self.armed = true return false end
    local play
    self.armed, play = FW.Health(self.armed, Share("player"))
    if play and Engine:GetSetting("lowHealthSound") then Warn() return true end
    return false
end

local events = CreateFrame("Frame")
FW.frame = events
AetherGuide.SafeRegister(events, "UNIT_HEALTH")
events:SetScript("OnEvent", Engine:Guard("fightWatch", function(_, event, unit)
    if event == "UNIT_HEALTH" and unit == "player" then FW:OnHealth() end
end))
