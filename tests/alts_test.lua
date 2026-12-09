-- Alts dashboard: money and rest formatting, the saved summary, the lines.
-- Run from the repo root: lua5.1 tests/alts_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Panels.lua", "Packs.lua", "Branches.lua", "Alts.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Alts, Packs = Engine.Alts, Engine.Packs
print("AetherGuide alts dashboard")

test("money reads like the game's", function()
    eq(Alts.FormatMoney(123456), "12g 34s", "gold")
    eq(Alts.FormatMoney(3405), "34s 5c", "silver")
    eq(Alts.FormatMoney(7), "7c", "copper")
    eq(Alts.FormatMoney(nil), "0c", "nothing")
end)

test("rested share of a level, capped at 150%", function()
    eq(Alts.RestedPercent(500, 1000), 50, "half")
    eq(Alts.RestedPercent(5000, 1000), 150, "capped")
    eq(Alts.RestedPercent(nil, 1000), 0, "none")
end)

test("gold adds up by realm", function()
    local by, total = Alts.GoldByRealm({ { realm = "A", money = 100 }, { realm = "A", money = 50 }, { realm = "B", money = 10 }, { realm = "B" } })
    eq(by.A, 150, "A"); eq(by.B, 10, "B"); eq(total, 160, "total")
end)

GetMoney = function() return 98765 end
GetRealZoneText = function() return "Westfall" end
UnitXPMax = function() return 2000 end
GetXPExhaustion = function() return 1000 end
UnitName = function() return "Tester" end
GetRealmName = function() return "Forever" end
Engine.Branches.GetProfessionSkill = function(_, name)
    if name == "Tailoring" then return 120 elseif name == "First Aid" then return 75 end
end
Engine.Branches.ReadProfessions = function() return {} end

test("saving a character adds gold, zone, rest and professions", function()
    AetherGuideDB.characters = {}
    local c = Packs:SaveCharacter()
    eq(c.money, 98765, "money"); eq(c.zone, "Westfall", "zone"); eq(c.rested, 1000, "rested")
    eq(#c.professions, 2, "two professions")
    eq(c.professions[1].name, "Tailoring", "in the listed order")
    eq(AetherGuideDB.characters["Tester-Forever"].money, 98765, "kept account-wide")
end)

test("the lines show it all", function()
    local c = Packs:SaveCharacter()
    local head, detail = Alts.HeadLine(c), Alts.DetailLine(c)
    assert(head:find("Tester, level 10", 1, true), head)
    assert(head:find("Westfall", 1, true) and head:find("9g 87s", 1, true), head)
    assert(detail:find("Tailoring 120", 1, true) and detail:find("50% rested", 1, true), detail)
    assert(detail:find("no guide picked", 1, true), detail)
end)

test("the window lists the total and each character", function()
    AetherGuideDB.characters["Other-Forever"] = { name = "Other", realm = "Forever", level = 60, class = "MAGE", money = 1000000 }
    local items = Alts:Items()
    assert(items[1].text:find("Gold on all characters", 1, true), items[1].text)
    assert(items[1].text:find("109g", 1, true), items[1].text)
    local n = 0
    for _, it in ipairs(items) do if it.text:find("level 60", 1, true) then n = n + 1 end end
    eq(n, 1, "the level 60 character")
end)

test("/ag alts is a command", function()
    assert(Engine.slashCommands.alts, "alts")
    -- No window in the test stubs: the command prints the list instead.
    local toggle = Alts.Toggle
    Alts.Toggle = function() return false end
    local ok, err = pcall(Engine.slashCommands.alts.fn, "")
    Alts.Toggle = toggle
    assert(ok, tostring(err))
end)

H.done()
