-- Fight warnings: low health sound, too many enemies, low mana.
-- Run from the repo root: lua5.1 tests/fight_watch_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "HardcoreSafeWay.lua", "Sounds.lua", "FightWatch.lua" })
-- Off by default (on by itself for Hardcore characters for the safety ones); these tests turn it on.
AetherGuideDB = AetherGuideDB or {}; AetherGuideDB.lowHealthSound = true
AetherGuideDB = AetherGuideDB or {}; AetherGuideDB.overpullWarning = true
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local FW = Engine.FightWatch
print("AetherGuide fight warnings")

local hp = 100
UnitHealth = function() return hp end
UnitHealthMax = function() return 100 end
UnitIsDeadOrGhost = function() return false end
local played = 0
PlaySound = function() played = played + 1 end

test("one sound under 30%, again only after half health", function()
    eq(select(2, FW.Health(true, 0.25)), true, "drops under")
    eq(select(2, FW.Health(false, 0.10)), false, "still low: no repeat")
    eq((FW.Health(false, 0.6)), true, "re-armed")
    hp = 25; fire("UNIT_HEALTH", "player")
    hp = 20; fire("UNIT_HEALTH", "player")
    hp = 40; fire("UNIT_HEALTH", "player")
    hp = 29; fire("UNIT_HEALTH", "player")
    eq(played, 1, "once")
    hp = 60; fire("UNIT_HEALTH", "player")
    hp = 10; fire("UNIT_HEALTH", "player")
    eq(played, 2, "again after recovering")
    hp = 60; fire("UNIT_HEALTH", "player")
    Engine:SetSetting("lowHealthSound", false)
    hp = 10; fire("UNIT_HEALTH", "player")
    eq(played, 2, "off")
    Engine:SetSetting("lowHealthSound", true)
end)

test("weights: elites and higher levels count double", function()
    eq(FW.Weight({ level = 10 }, 10), 1, "same level")
    eq(FW.Weight({ level = 12 }, 10), 2, "two above")
    eq(FW.Weight({ level = 9, classification = "elite" }, 10), 2, "elite")
    eq(FW.Weight({ level = -1 }, 10), 2, "skull")
    eq(FW.Total({ { level = 10 }, { level = 10 } }, 10), 2, "two of your level")
end)

test("too many enemies on you: said once per fight", function()
    local units = {
        nameplate1 = { name = "Defias Thug", level = 10, on = true },
        nameplate2 = { name = "Defias Thug", level = 10, on = true },
        nameplate3 = { name = "Defias Pillager", level = 10, on = false },
    }
    local function u(t) return units[t] or units[(t:gsub("target$", ""))] end
    UnitExists = function(t) return u(t) ~= nil end
    UnitIsPlayer = function(t) return t == "player" end
    UnitCanAttack = function() return true end
    UnitIsDead = function() return false end
    UnitAffectingCombat = function() return true end
    UnitIsUnit = function(a, b) local x = u(a); return a:find("target$") and b == "player" and x and x.on or false end
    UnitName = function(t) return u(t) and u(t).name end
    UnitLevel = function(t) if t == "player" then return 10 end return u(t) and u(t).level end
    UnitClassification = function() return "normal" end
    for p in pairs(units) do fire("NAME_PLATE_UNIT_ADDED", p) end
    eq(FW:CheckPull(), nil, "two is fine")
    units.nameplate3.on = true
    local out = {}
    local old = print; print = function(s) out[#out + 1] = s end
    local list = FW:CheckPull()
    local again = FW:CheckPull()
    print = old
    eq(#list, 3, "three on you"); eq(again, nil, "once")
    assert(out[1]:find("Defias Pillager", 1, true), out[1])
    fire("PLAYER_REGEN_ENABLED")
    Engine:SetSetting("overpullWarning", false)
    eq(FW:CheckPull(), nil, "off")
    Engine:SetSetting("overpullWarning", true)
end)

test("low mana with enemies still on you", function()
    eq(FW.FightLeft(2, 0.1), true, "two enemies")
    eq(FW.FightLeft(1, 0.8), true, "one, fresh")
    eq(FW.FightLeft(1, 0.2), false, "one, nearly dead")
    local mana = 100
    UnitPowerType = function() return 0 end
    UnitPower = function() return mana end
    UnitPowerMax = function() return 100 end
    eq(FW:CheckMana(), nil, "plenty of mana")
    mana = 20
    local old = print; print = function() end
    eq(FW:CheckMana(), true, "low, three enemies on you")
    eq(FW:CheckMana(), nil, "once a fight")
    print = old
    fire("PLAYER_REGEN_ENABLED")
    UnitPowerType = function() return 1 end
    eq(FW:CheckMana(), nil, "a warrior's rage")
end)

test("enemies hitting someone else in your group don't count as on you", function()
    local units = {
        nameplate1 = { name = "Defias Thug", level = 10 },
        nameplate2 = { name = "Defias Thug", level = 10 },
        nameplate3 = { name = "Defias Pillager", level = 10 },
    }
    local function u(t) return units[t] or units[(t:gsub("target$", ""))] end
    UnitExists = function(t) return u(t) ~= nil end
    UnitIsUnit = function() return false end -- all three target the tank
    local threat = 0
    UnitThreatSituation = function() return threat end
    for p in pairs(units) do fire("NAME_PLATE_UNIT_ADDED", p) end
    eq(#FW:Attackers(), 0, "on the threat list only (0)")
    threat = 1
    eq(#FW:Attackers(), 0, "higher threat but not tanking (1)")
    threat = 3
    eq(#FW:Attackers(), 3, "tanking them (3)")
    UnitThreatSituation = nil
    fire("PLAYER_REGEN_ENABLED")
end)

H.done()
