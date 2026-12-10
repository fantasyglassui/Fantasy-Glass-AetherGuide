-- Fight warnings: low health sound, too many enemies, low mana.
-- Run from the repo root: lua5.1 tests/fight_watch_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Sounds.lua", "FightWatch.lua" })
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

H.done()
