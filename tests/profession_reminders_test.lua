-- Profession reminders: First Aid ranks, and trainers you pass.
-- Run from the repo root: lua5.1 tests/profession_reminders_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Branches.lua", "ProfessionReminders.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local PR = Engine.ProfessionReminders
print("AetherGuide profession reminders")

test("what First Aid needs next", function()
    eq(PR.FirstAidNext(60, 75, 12), nil, "still climbing")
    eq(PR.FirstAidNext(75, 75, 12), "trainer", "Journeyman")
    eq(PR.FirstAidNext(150, 150, 22), "book", "Expert")
    eq(PR.FirstAidNext(225, 225, 30), "wait", "too low for Triage")
    eq(PR.FirstAidNext(225, 225, 35), "triage", "Artisan")
    eq(PR.FirstAidNext(300, 300, 60), nil, "done")
end)

test("said once per rank, with the book's sellers from the data", function()
    local fa = { rank = 150, cap = 150 }
    Engine.Branches.ReadProfessions = function() end
    Engine.Branches.GetProfessionSkill = function(_, n) return n == "First Aid" and fa.rank or nil end
    Engine.Branches.GetProfessionCap = function(_, n) return n == "First Aid" and fa.cap or nil end
    Engine.ReferenceWorld = { NPC = function(_, id) return ({ [2805] = { name = "Deneb Walker" }, [13476] = { name = "Balai Lok'Wein" } })[id] end }
    GetItemInfo = function(id) return id == 16084 and "Expert First Aid - Under Wraps" or nil end
    local out = {}
    local old = print; print = function(s) out[#out + 1] = s end
    eq(PR:CheckFirstAid(), "book", "book")
    eq(PR:CheckFirstAid(), nil, "once")
    fa.rank, fa.cap = 75, 75
    eq(PR:CheckFirstAid(), "trainer", "a new rank")
    print = old
    assert(out[1]:find("Deneb Walker or Balai Lok'Wein", 1, true), out[1])
    fa.rank, fa.cap = 225, 225
    H.player.level = 30
    eq(PR:CheckFirstAid(), nil, "waits for level 35")
    Engine:SetSetting("firstAidReminder", false)
    H.player.level = 40
    eq(PR:CheckFirstAid(), nil, "off")
end)

H.done()
