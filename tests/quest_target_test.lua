-- Target button: the macro it builds and when it may change.
-- Run from the repo root: lua5.1 tests/quest_target_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestTooltip.lua", "NameplateQuests.lua", "QuestTarget.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local QT = Engine.QuestTarget
print("AetherGuide target button")

test("the macro targets each needed name", function()
    eq(QT.Macro({ "Kobold Vermin", "Kobold Worker" }), "/targetexact Kobold Vermin\n/targetexact Kobold Worker", "two")
    eq(QT.Macro({}), "", "none")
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
