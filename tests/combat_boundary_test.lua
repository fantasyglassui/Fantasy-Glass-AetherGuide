-- 9.0 (9122): the combat boundary. A change to a protected (secure) frame
-- waits for the fight to end, once, with the latest state; a plain frame and
-- advice update in combat as usual; /ag combatcheck lists what waits.
-- Run from the repo root: lua5.1 tests/combat_boundary_test.lua
local inCombat = false
InCombatLockdown = function() return inCombat end
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "CombatSafety.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local CS = Engine.CombatSafety
print("AetherGuide combat boundary")

local secure = { IsProtected = function() return true end }
local plain = { IsProtected = function() return false end }

test("which operations may run in a fight", function()
    eq(CS.CanRunNow(secure, "SetAttribute"), true, "out of combat anything runs")
    inCombat = true
    eq(CS.CanRunNow(secure, "SetAttribute"), false, "a secure button's attribute waits")
    eq(CS.CanRunNow(secure, "SetPoint"), false, "so does moving it")
    eq(CS.CanRunNow(plain, "Show"), true, "a plain frame shows in combat")
    eq(CS.CanRunNow(secure, "GetName"), true, "reading is never blocked")
    inCombat = false
end)

test("a protected change waits for the fight and runs once with the latest state", function()
    local applied = {}
    inCombat = true
    eq(CS:Run("arrowItem", secure, "SetAttribute", function() applied[#applied + 1] = "item:1" end), false, "waits")
    CS:Run("arrowItem", secure, "SetAttribute", function() applied[#applied + 1] = "item:2" end)
    eq(CS:Run("tracker", plain, "SetText", function() applied[#applied + 1] = "text" end), true, "advice runs now")
    eq(#applied, 1, "only the plain update ran")
    local said = {}
    local out = Engine.Guidance.Say
    Engine.Guidance.Say = function(t) said[#said + 1] = t end
    Engine.slashCommands.combatcheck.fn("")
    Engine.Guidance.Say = out
    assert(table.concat(said, "\n"):find("Waiting for the fight to end: the quest item button by the arrow.", 1, true), table.concat(said, "\n"))
    inCombat = false
    H.fire("PLAYER_REGEN_ENABLED")
    eq(#applied, 2, "ran once after the fight")
    eq(applied[2], "item:2", "with the latest item")
    eq(#Engine:CombatWaitingKeys(), 0, "nothing left waiting")
end)

test("the number of waiting changes is bounded", function()
    inCombat = true
    for i = 1, Engine.COMBAT_WAIT_MAX + 10 do Engine:OutOfCombat("k" .. i, function() end) end
    eq(#Engine:CombatWaitingKeys(), Engine.COMBAT_WAIT_MAX, "capped")
    inCombat = false
    eq(Engine:RunCombatWaiting(), Engine.COMBAT_WAIT_MAX, "all ran after the fight")
end)

test("the arrow's item button and the target button use the boundary", function()
    local arrow = io.open("ArrowWindow.lua"):read("*a")
    assert(arrow:find('OutOfCombat("arrowItem"', 1, true), "arrow item button")
    local target = io.open("QuestTarget.lua"):read("*a")
    assert(target:find('OutOfCombat("questTarget"', 1, true), "target button")
end)

H.done()
