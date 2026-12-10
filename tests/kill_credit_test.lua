-- Kill credit check (KillCredit.lua).
-- Run from the repo root: lua5.1 tests/kill_credit_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestTooltip.lua", "KillCredit.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local KC = Engine.KillCredit
print("Kill credit check")

local target
UnitExists = function(u) return u == "target" and target ~= nil end
UnitIsPlayer = function() return false end
UnitIsDead = function() return target and target.dead or false end
UnitIsTapDenied = function() return target and target.tapped or false end
UnitGUID = function() return target and target.guid end
UnitName = function() return target and target.name end
local log = { { questID = 7, title = "Kobold Camp Cleanup" } }
C_QuestLog.GetNumQuestLogEntries = function() return #log end
C_QuestLog.GetInfo = function(i) return log[i] end
H.objectives[7] = { { type = "monster", text = "Kobold Vermin slain: 3/10", numRequired = 10, numFulfilled = 3 } }
local printed = {}
local realPrint = print
print = function(s) printed[#printed + 1] = tostring(s) end

test("warns once when a quest monster is tagged by someone else", function()
    target = { name = "Kobold Vermin", guid = "Creature-0-1-2-3-6-0001", tapped = true }
    fire("PLAYER_TARGET_CHANGED")
    eq(#printed, 1, "warned")
    assert(printed[1]:find("someone else tagged this Kobold Vermin"), printed[1])
    fire("UNIT_FLAGS", "target")
    eq(#printed, 1, "once per monster")
end)

test("quiet for untagged, dead, or monsters no quest needs", function()
    target = { name = "Kobold Vermin", guid = "Creature-0-1-2-3-6-0002" }
    eq(KC:Check("target"), nil, "yours to tag")
    target = { name = "Kobold Vermin", guid = "Creature-0-1-2-3-6-0003", tapped = true, dead = true }
    eq(KC:Check("target"), nil, "dead")
    target = { name = "Forest Spider", guid = "Creature-0-1-2-3-30-0004", tapped = true }
    eq(KC:Check("target"), nil, "not a quest monster")
end)

test("guidance data for the current step counts too; setting off", function()
    Engine.Guidance = { Data = function() return { questMobs = { [9] = { 30 } } } end }
    local g = H.newGuide({ H.at("COMPLETE", { questId = 9 }) })
    Engine:SelectGuide(g.id, 1)
    target = { name = "Forest Spider", guid = "Creature-0-1-2-3-30-0005", tapped = true }
    Engine:SetSetting("killCreditCheck", false)
    eq(KC:Check("target"), nil, "off")
    Engine:SetSetting("killCreditCheck", true)
    assert(KC:Check("target"), "step's monster")
end)

print = realPrint
H.done()
