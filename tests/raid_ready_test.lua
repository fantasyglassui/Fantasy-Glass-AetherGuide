-- Raid readiness score.
-- Run from the repo root: lua5.1 tests/raid_ready_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RaidReady.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RR = Engine.RaidReady
print("AetherGuide raid readiness")

test("the score weighs its parts, and scales up without the Endgame pack", function()
    eq(RR.Score({ attune = 1, gear = 1, supplies = 1, fire = 1 }), 100, "all done")
    eq(RR.Score({ attune = 0, gear = 0, supplies = 0, fire = 0 }), 0, "nothing")
    eq(RR.Score({ attune = 1, gear = 0, supplies = 0, fire = 0 }), 40, "attunements only")
    eq(RR.Score({ gear = 1, fire = 0 }), 75, "gear only, no pack: 30 of 40")
end)

test("gear share from item level", function()
    eq(RR.GearShare(45), 0, "45"); eq(RR.GearShare(63), 1, "63"); eq(RR.GearShare(54), 0.5, "54"); eq(RR.GearShare(nil), 0, "none")
end)

test("a full check with the Endgame guides", function()
    UnitFactionGroup = function() return "Alliance" end
    local att = H.newGuide({ H.at("ACCEPT", { questId = 701 }), H.at("TURNIN", { questId = 701 }) })
    att.id = "endgame_alliance_test_att"; att.purpose = "attunement"; att.title = "Test attunement"
    Engine:RegisterGuide(att)
    local prep = { id = "endgame_alliance_test_prep", title = "Prep", purpose = "raid_preparation", category = "Endgame pack",
        steps = { H.at("ACQUIRE", { itemId = 13457, count = 5, note = "Consumables: Greater Fire Protection Potion x5, for Molten Core." }) } }
    Engine:RegisterGuide(prep)
    GetItemCount = function() return 0 end
    UnitResistance = function() return 0, 20 end
    GetInventoryItemLink = function() return nil end
    local score, fixes = RR:Check()
    eq(score, 2, "only 20 fire resistance: 2 of 10 points")
    local text = table.concat(fixes, " | ")
    assert(text:find("Finish Test attunement", 1, true), text)
    assert(text:find("Greater Fire Protection Potion", 1, true), text)
    assert(text:find("Fire resistance 20", 1, true), text)
    H.completedQuests[701] = true
    H.items[13457] = 5
    UnitResistance = function() return 0, 100 end
    score = RR:Check()
    eq(score, 70, "attunement, supplies and fire: 70 of 100 (no gear)")
    assert(pcall(Engine.slashCommands.ready.fn, ""), "/ag ready runs")
end)

test("attunements are kept per character and listed", function()
    local c = { name = "Main" }
    RR:SaveAttunements(c)
    eq(c.attunements["Test attunement"], true, "done (quest 701 is done)")
    local line = RR.AttunementLine(c)
    assert(line and line:find("Test", 1, true), tostring(line))
    eq(RR.AttunementLine({}), nil, "nothing saved")
end)

H.done()
