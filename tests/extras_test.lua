-- Extras: undo for settings, history, version check, faq and credits.
-- Run from the repo root: lua5.1 tests/extras_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "SkipChain.lua", "Why.lua", "Comms.lua", "Extras.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local X = Engine.Extras
print("AetherGuide extras")

test("undo puts back the last setting changed", function()
    Engine:RegisterSetting({ key = "undoTest", section = "display", label = "Undo test", default = false })
    Engine:SetSetting("undoTest", true)
    Engine:SetSetting("undoTest", false)
    Engine:SetSetting("undoTest", true)
    Engine.slashCommands.undo.fn("")
    eq(Engine:GetSetting("undoTest"), false, "one back")
    Engine.slashCommands.undo.fn("")
    eq(Engine:GetSetting("undoTest"), true, "two back")
end)

test("undo itself isn't recorded", function()
    X.undo = {}
    Engine:SetSetting("undoTest", false)
    X:Undo()
    eq(#X.undo, 0, "nothing left to undo")
end)

test("newer versions", function()
    eq(X.Newer("4.0", "3.6.1"), true, "4.0 > 3.6.1")
    eq(X.Newer("3.6.1", "3.6.1"), false, "same")
    eq(X.Newer("3.6", "3.6.1"), false, "older")
    eq(X.Newer("3.10", "3.9"), true, "by number, not text")
end)

test("you're told about a newer version once", function()
    X.toldAbout = nil
    eq(X:HeardVersion("99.0", "Friend"), true, "told")
    eq(X:HeardVersion("99.0", "Other"), false, "not twice")
    eq(X:HeardVersion("1.0", "Old"), false, "older isn't news")
end)

test("history, faq and credits run", function()
    assert(pcall(Engine.slashCommands.history.fn, ""), "history")
    assert(pcall(Engine.slashCommands.faq.fn, ""), "faq")
    assert(pcall(Engine.slashCommands.credits.fn, ""), "credits")
end)

H.done()
