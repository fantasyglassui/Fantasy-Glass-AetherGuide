-- Weapon skill warning: the weapon you hold uses a skill far under its cap.
-- Run from the repo root: lua5.1 tests/weapon_skill_warning_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "WeaponSkills.lua", "WeaponSkillWarning.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local WW = Engine.WeaponSkillWarning
print("AetherGuide weapon skill warning")

test("a weapon type finds its skill", function()
    local skills = { { name = "Swords", rank = 1, max = 100 }, { name = "Two-Handed Swords", rank = 90, max = 100 },
                     { name = "Daggers", rank = 50, max = 100 } }
    eq(WW.Match("One-Handed Swords", skills).name, "Swords", "one-hander")
    eq(WW.Match("Two-Handed Swords", skills).name, "Two-Handed Swords", "exact wins")
    eq(WW.Match("Daggers", skills).name, "Daggers", "daggers")
    eq(WW.Match("Bows", skills), nil, "not trained")
end)

test("a low skill on the weapon you hold is said once per level", function()
    WEAPON_SKILLS = "Weapon Skills"
    local rows = { { "Weapon Skills", true }, { "Swords", false, 30, 100 }, { "Maces", false, 2, 100 } }
    GetNumSkillLines = function() return #rows end
    GetSkillLineInfo = function(i) local r = rows[i]; return r[1], r[2], nil, r[3], nil, nil, r[4] end
    GetInventoryItemLink = function(_, slot) return slot == 16 and "[Sword]" or nil end
    C_Item.GetItemInfoInstant = function(link) if link == "[Sword]" then return 1, "Weapon", "One-Handed Swords", "INVTYPE_WEAPON", 0, 2, 7 end end
    local out = {}
    local old = print; print = function(s) out[#out + 1] = s end
    local said = WW:Check()
    local again = WW:Check()
    print = old
    eq(#said, 1, "swords"); eq(said[1].name, "Swords", "the sword's skill, not maces")
    eq(#again, 0, "once")
    assert(out[1]:find("30 of 100", 1, true), out[1])
    rows[2][3] = 90
    AetherGuideCharDB.weaponSkillTold = {}
    eq(#WW:Check(), 0, "close to the cap")
    rows[2][3] = 10
    Engine:SetSetting("weaponSkillWarning", false)
    eq(#WW:Check(), 0, "off")
end)

H.done()
