-- Target button: the macro it builds and when it may change.
-- Run from the repo root: lua5.1 tests/quest_target_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestTooltip.lua", "NameplateQuests.lua", "QuestTarget.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local QT = Engine.QuestTarget
print("AetherGuide target button")

test("each press targets one kind, then moves on", function()
    local names = { "Kobold Vermin", "Kobold Worker" }
    eq(QT.Pick(names, nil), "Kobold Vermin", "first")
    eq(QT.Pick(names, "Kobold Vermin"), "Kobold Worker", "next after the current target")
    eq(QT.Pick(names, "Kobold Worker"), "Kobold Vermin", "wraps round")
    eq(QT.Pick({}, nil), nil, "none")
    eq(QT.Macro("Kobold Vermin"), "/targetexact Kobold Vermin", "macro")
    eq(QT.Macro(nil), "", "empty")
end)

test("it updates from nameplates out of combat, not in it", function()
    QT.Names = function() return { "Young Wolf" } end
    local inCombat = true
    InCombatLockdown = function() return inCombat end
    QT.macro = ""
    QT:Update()
    eq(QT.macro, "", "held in combat")
    eq(QT.dirty, true, "remembered")
    inCombat = false
    QT:Update()
    eq(QT.macro, "/targetexact Young Wolf", "set after combat")
end)

test("the binding exists", function()
    local xml = io.open("Bindings.xml"):read("*a")
    assert(xml:find("CLICK AetherGuideTargetButton:LeftButton", 1, true), "binding")
    assert(BINDING_NAME_CLICK_AetherGuideTargetButton_LeftButton, "named")
end)

H.done()
