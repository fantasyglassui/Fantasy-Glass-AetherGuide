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

test("a trainer's title says the profession", function()
    eq(PR.TitleProfession("Journeyman Alchemist"), "Alchemy", "alchemist")
    eq(PR.TitleProfession("Expert Leathercrafter"), "Leatherworking", "leathercrafter")
    eq(PR.TitleProfession("Trauma Surgeon"), "First Aid", "first aid")
    eq(PR.TitleProfession("Horse Riding Instructor"), nil, "riding")
    eq(PR.TitleProfession("Mage Trainer"), nil, "a class trainer")
end)

test("passing a trainer you need, once", function()
    Engine:SetSetting("professionTrainerNearby", true)
    local skills = { Alchemy = { 150, 150 }, Mining = { 80, 150 } }
    Engine.Branches.GetProfessionSkill = function(_, n) return skills[n] and skills[n][1] end
    Engine.Branches.GetProfessionCap = function(_, n) return skills[n] and skills[n][2] end
    Engine.ReferenceWorld = {
        PlayerPoint = function() return 1429, 0.50, 0.50 end,
        Services = function() return {
            { 1, "Lien Farner", "trainer", "Alliance", 50.5, 50.5, "Expert Alchemist" },
            { 2, "Far Away", "trainer", "Alliance", 90, 90, "Journeyman Alchemist" },
            { 3, "Mining Joe", "trainer", "Alliance", 50.2, 50.2, "Mining Trainer" },
        } end,
    }
    local out = {}
    local old = print; print = function(s) out[#out + 1] = s end
    local found = PR:CheckTrainers()
    local again = PR:CheckTrainers()
    print = old
    eq(#found, 1, "only the near alchemy trainer (mining isn't capped)"); eq(found[1].name, "Lien Farner", "who")
    eq(#again, 0, "once")
    assert(out[1]:find("150 of 150", 1, true), out[1])
    PR.passed = {}
    Engine:SetSetting("professionTrainerNearby", false)
    eq(#PR:CheckTrainers(), 0, "off")
end)

H.done()
