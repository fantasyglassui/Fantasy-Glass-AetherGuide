-- Spell rank reminder: buttons still on an old rank.
-- Run from the repo root: lua5.1 tests/spell_ranks_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "SpellRanks.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SR = Engine.SpellRanks
print("AetherGuide spell ranks")

test("rank numbers in any language", function()
    eq(SR.RankNumber("Rank 3"), 3, "English")
    eq(SR.RankNumber("Rang 4"), 4, "German")
    eq(SR.RankNumber("Passive"), nil, "no rank")
    eq(SR.RankNumber(nil), nil, "nothing")
end)

test("old ranks are found once per spell", function()
    local out = SR.Outdated({ Fireball = 4, Frostbolt = 2 }, {
        { name = "Fireball", rank = 3 }, { name = "Fireball", rank = 2 }, { name = "Frostbolt", rank = 2 }, { name = "Shoot", rank = 1 },
    })
    eq(#out, 1, "one spell"); eq(out[1].name, "Fireball", "Fireball"); eq(out[1].best, 4, "rank 4 known")
end)

test("the scan reads the book and the bars", function()
    GetNumSpellTabs = function() return 1 end
    GetSpellTabInfo = function() return "General", nil, 0, 2 end
    local book = { { "Fireball", "Rank 4" }, { "Frost Armor", "Rank 2" } }
    GetSpellBookItemName = function(i) return book[i][1], book[i][2] end
    local actions = { [1] = 133, [2] = 168 }
    GetActionInfo = function(slot) if actions[slot] then return "spell", actions[slot] end end
    GetSpellInfo = function(id) return id == 133 and "Fireball" or "Frost Armor" end
    GetSpellSubtext = function(id) return id == 133 and "Rank 3" or "Rank 2" end
    SR:Scan()
    local line = SR:NoteLine()
    assert(line and line:find("Fireball (rank 3, you know rank 4)", 1, true), tostring(line))
    assert(not line:find("Frost Armor", 1, true), "up to date isn't named")
end)

test("the setting turns it off", function()
    Engine:SetSetting("spellRankReminder", false)
    eq(SR:NoteLine(), nil, "off")
    Engine:SetSetting("spellRankReminder", true)
end)

H.done()
