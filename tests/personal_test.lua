-- 5.0 phases 11-12 (Personal.lua): notices, search, minimal mode, timeline,
-- playstyles, liked kinds of guides and reminders.
-- Run from the repo root: lua5.1 tests/personal_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, Engine, at, newGuide = H.test, H.eq, H.Engine, H.at, H.newGuide
assert(loadfile("Personal.lua"))("AetherGuide", {})
local P = Engine.Personal
print("AetherGuide personal")

test("everything said in chat is kept as a notice", function()
    AetherGuideCharDB.notices = nil
    Engine:Print("first"); Engine:Print("second")
    eq(#AetherGuideCharDB.notices, 2, "two"); eq(AetherGuideCharDB.notices[2].text, "second", "newest last")
    for i = 1, 60 do Engine:Print("n" .. i) end
    eq(#AetherGuideCharDB.notices, P.KEEP_NOTICES, "kept to 50")
end)

test("search finds guides, settings and commands", function()
    local r = P.Search("flight path", { { title = "Flight path checklist" }, { title = "Westfall" } },
        { { label = "Flight path alerts", tooltip = "" } }, { flights = { help = "the flight path checklist" }, x = { help = "other", hidden = true } })
    eq(#r.guides, 1, "a guide"); eq(#r.settings, 1, "a setting"); eq(r.commands[1].word, "flights", "a command")
    eq(#P.Search("", { { title = "a" } }).guides, 0, "nothing typed: nothing found")
end)

test("minimal mode leaves the lines under the step out", function()
    Engine:RegisterNoteLine("testline", function() return "extra" end, 1)
    local g = newGuide({ at("TRAVEL") })
    local before = #Engine:GetNoteLines(g.steps[1], g, 1)
    assert(before >= 1, "lines normally")
    Engine:SetSetting("minimalMode", true)
    eq(#Engine:GetNoteLines(g.steps[1], g, 1), 0, "none in minimal mode")
    Engine:SetSetting("minimalMode", false)
end)

test("a playstyle sets its settings", function()
    Engine:RegisterSetting({ key = "skipOutleveled", section = "quests", default = false, label = "x" })
    Engine:SetSetting("playstyle", "speed")
    eq(Engine:GetSetting("skipOutleveled"), true, "speed skips outleveled quests")
    Engine:SetSetting("playstyle", "casual")
    eq(Engine:GetSetting("skipOutleveled"), false, "casual doesn't")
end)

test("the kind you start most moves up the picks", function()
    eq(P:Favourite({ A = 2 }), nil, "too few starts")
    eq(P:Favourite({ A = 2, B = 5 }), "B", "B")
    local picks = { { entry = { category = "A" } }, { entry = { category = "A" } }, { entry = { category = "B" } } }
    P.Reorder(picks, "B")
    eq(picks[2].entry.category, "B", "moved to second")
    assert(picks[2].why, "with a reason")
end)

test("reminders come due and leave the list", function()
    AetherGuideCharDB.reminders = nil
    local now = 1000
    P.Now = function() return now end
    eq(P:Remind(10, "check mail"), true, "set")
    eq(P:Remind(0, "x"), false, "no minutes")
    eq(#P:Due(), 0, "not yet")
    now = 1000 + 601
    local due = P:Due()
    eq(#due, 1, "due"); eq(due[1].text, "check mail", "text"); eq(#P.Reminders(), 0, "gone from the list")
end)

H.done()
