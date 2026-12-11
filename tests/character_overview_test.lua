-- 5.0 phase 10 (CharacterOverview.lua): the one-page overview and weapon masters.
-- Run from the repo root: lua5.1 tests/character_overview_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
assert(loadfile("CharacterOverview.lua"))("AetherGuide", {})
local CO = Engine.CharacterOverview
print("AetherGuide character overview")

test("the overview: level and experience, talents, guide, what's next", function()
    UnitLevel = function() return 20 end
    UnitXP = function() return 500 end
    UnitXPMax = function() return 1000 end
    Engine.Talents = { Unspent = function() return 2 end }
    local text = table.concat(CO:Lines(), "\n")
    assert(text:find("Level 20, 50% of the way to 21.", 1, true), text)
    assert(text:find("2 talent points to spend", 1, true), text)
    assert(text:find("Next:", 1, true), text)
end)

test("weapon masters for your side only", function()
    local data = { [1453] = { { 1, "Woo Ping", "trainer", "Alliance", 63.9, 69.1, "Weapon Master" },
        { 2, "Someone", "trainer", "Alliance", 10, 10, "Mage Trainer" } },
        [1454] = { { 3, "Sayoc", "trainer", "Horde", 81, 19, "Weapon Master" } } }
    local list = CO.WeaponMasters(data, "Alliance")
    eq(#list, 1, "one for the Alliance"); eq(list[1].name, "Woo Ping", "name"); eq(list[1].map, 1453, "map")
end)

H.done()
