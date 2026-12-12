-- AetherGuide/FightWatch.lua
-- Fight warnings (4.5):
--   * Low health sound: one clear sound when your health drops under 30%
--     (the warning sound you picked with /ag sound). It plays again only
--     after you're back over half health.
--   * Too many enemies: in a fight, when the enemies attacking you add up to
--     more than you can usually handle (three of your level; an elite or a
--     monster two levels above you counts double), say so once per fight,
--     with their names. Read from enemy nameplates (they need to be on); it
--     can't see enemies before they attack, only the ones already on you.
--   * Running out of mana: for mana users, when mana drops under 25% in a
--     fight with two or more enemies still on you (or one with more than
--     half its health), say so once per fight.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local FW = {}
Engine.FightWatch = FW

FW.LOW = 0.30
FW.REARM = 0.50

Engine:RegisterSetting({
    key = "lowHealthSound", section = "safety", default = false, hardcoreOnly = true,
    label = "Sound at low health",
    tooltip = "Play one clear warning sound when your health drops under 30%. It plays again once you're back over half health. On by itself for Hardcore characters.",
})

Engine:RegisterSetting({
    key = "overpullWarning", section = "safety", default = false, hardcoreOnly = true,
    label = "Warn when too many enemies attack you",
    tooltip = "In a fight, say once when the enemies attacking you add up to more than you can usually handle (elites and higher levels count double). Needs enemy nameplates on. On by itself for Hardcore characters.",
})

Engine:RegisterSetting({
    key = "lowManaWarning", section = "safety", default = true,
    label = "Warn when mana runs low in a fight",
    tooltip = "For mana users: when your mana drops under 25% with enemies still on you, say so once per fight.",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
-- The pull warning gets through focus mode for a Hardcore character (6.0 final #35).
local function SayCritical(text) AetherGuide:PrintCritical(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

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
    if play and Engine:HardcoreOnly("lowHealthSound") then Warn() return true end
    return false
end

---------------------------------------------------------------------------
-- Enemies on you
---------------------------------------------------------------------------
FW.TOO_MANY = 3       -- weight that counts as more than you can handle
FW.plates = {}        -- nameplate unit -> true
FW.told = false       -- said it this fight

local ELITE = { elite = true, rareelite = true, worldboss = true }

-- How heavy one enemy is for you. Pure: info = { level, classification }.
function FW.Weight(info, myLevel)
    local level = tonumber(info.level) or 0
    if level < 0 or ELITE[info.classification or ""] then return 2 end
    if level >= (tonumber(myLevel) or 1) + 2 then return 2 end
    return 1
end

-- Total weight of a list of enemies. Pure.
function FW.Total(list, myLevel)
    local n = 0
    for _, e in ipairs(list) do n = n + FW.Weight(e, myLevel) end
    return n
end

local function OnYou(unit)
    if not (UnitExists and P(UnitExists(unit))) then return false end
    if UnitIsPlayer and P(UnitIsPlayer(unit)) then return false end
    if not (UnitCanAttack and P(UnitCanAttack("player", unit))) then return false end
    if UnitIsDead and P(UnitIsDead(unit)) then return false end
    if not (UnitAffectingCombat and P(UnitAffectingCombat(unit))) then return false end
    if UnitIsUnit and P(UnitIsUnit(unit .. "target", "player")) then return true end
    -- 0 and 1 mean you're only on its threat list (it's hitting someone
    -- else in your group); 2 and 3 mean it's on you.
    local threat = UnitThreatSituation and tonumber(P(UnitThreatSituation("player", unit)))
    if threat and threat >= 2 then return true end
    return false
end

-- Enemies attacking you now: { { name, level, classification } }.
function FW:Attackers()
    local out = {}
    for unit in pairs(self.plates) do
        local ok, on = pcall(OnYou, unit)
        if ok and on then
            out[#out + 1] = { name = P(UnitName and UnitName(unit)) or "?", level = P(UnitLevel and UnitLevel(unit)),
                              classification = P(UnitClassification and UnitClassification(unit)) }
        end
    end
    table.sort(out, function(a, b) return tostring(a.name) < tostring(b.name) end)
    return out
end

local function Names(list)
    local parts = {}
    for i = 1, math.min(4, #list) do parts[#parts + 1] = list[i].name end
    return table.concat(parts, ", ") .. (#list > 4 and (L[" and %d more"]):format(#list - 4) or "")
end
FW.Names = Names

function FW:CheckPull()
    if self.told or not Engine:HardcoreOnly("overpullWarning") then return nil end
    local list = self:Attackers()
    local myLevel = P(UnitLevel and UnitLevel("player")) or 1
    if FW.Total(list, myLevel) < FW.TOO_MANY then return nil end
    self.told = true
    SayCritical(AetherGuide:ThemeText("|cffff7777") .. (L["%d enemies on you (%s): more than you can usually handle. Back off, or get ready to escape."])
        :format(#list, Names(list)) .. "|r")
    Warn()
    return list
end

---------------------------------------------------------------------------
-- Running out of mana
---------------------------------------------------------------------------
FW.LOW_MANA = 0.25
FW.manaTold = false

-- Does the fight still need mana? Pure: enemies on you, the strongest one's health share.
function FW.FightLeft(count, topHealth)
    if count >= 2 then return true end
    return count == 1 and (topHealth or 0) > 0.5
end

function FW:CheckMana()
    if self.manaTold or not Engine:GetSetting("lowManaWarning") then return nil end
    if UnitPowerType and P(UnitPowerType("player")) ~= 0 then return nil end -- rage, energy
    local mana = Share("player", "power")
    if not mana or mana >= FW.LOW_MANA then return nil end
    local list = self:Attackers()
    local top = 0
    for unit in pairs(self.plates) do
        local ok, on = pcall(OnYou, unit)
        if ok and on then top = math.max(top, Share(unit) or 0) end
    end
    if not FW.FightLeft(#list, top) then return nil end
    self.manaTold = true
    Say(AetherGuide:ThemeText("|cffffcc66") .. (L["Mana at %d%% with %d enemies still on you. Use a mana potion, or get out while you can."])
        :format(math.floor(mana * 100 + 0.5), #list) .. "|r")
    return true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = AetherGuide:EventFrame("FightWatch")
FW.frame = events
for _, e in ipairs({ "UNIT_HEALTH", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED" }) do
    AetherGuide.SafeRegister(events, e)
end
local elapsed = 0
local function Tick(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < 1 then return end
    elapsed = 0
    FW:InFight()
end
-- Once a second in a fight.
function FW:InFight()
    self:CheckPull()
    if self.CheckMana then self:CheckMana() end
end
events:SetScript("OnEvent", Engine:Guard("fightWatch", function(_, event, unit)
    if event == "UNIT_HEALTH" then
        if unit == "player" then FW:OnHealth() end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        unit = P(unit)
        if unit then FW.plates[unit] = true end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        unit = P(unit)
        if unit then FW.plates[unit] = nil end
    elseif event == "PLAYER_REGEN_DISABLED" then
        elapsed = 0.5
        events:SetScript("OnUpdate", Tick)
    elseif event == "PLAYER_REGEN_ENABLED" then
        events:SetScript("OnUpdate", nil)
        FW.told, FW.manaTold = false, false
    end
end))
