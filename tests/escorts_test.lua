-- Escort helper (Escorts.lua).
-- Run from the repo root: lua5.1 tests/escorts_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "Escorts.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local ES = Engine.Escorts
print("Escort helper")

Engine.GuidanceData = { zoneLevels = {}, escorts = { [219] = true } }
local units = {}
UnitGUID = function(u) return units[u] and units[u].guid end
UnitName = function(u) return units[u] and units[u].name end
UnitIsDead = function(u) return units[u] and units[u].dead or false end
local near = true
CheckInteractDistance = function() return near end
InCombatLockdown = function() return false end

test("escort steps get tips, others don't", function()
    local function has(step)
        for _, l in ipairs(Engine:GetNoteLines(step, nil, 1)) do if l:find("[Ee]scort") then return true end end
        return false
    end
    assert(has(H.at("ACCEPT", { questId = 219 })), "accept tip")
    assert(has(H.at("COMPLETE", { questId = 219 })), "complete tip")
    eq(has(H.at("COMPLETE", { questId = 7 })), false, "not an escort")
end)

test("taking an escort remembers who gave it", function()
    units.npc = { guid = "Creature-0-1-2-3-349-1", name = "Corporal Keeshan" }
    H.onQuest[219] = true
    fire("QUEST_ACCEPTED", 219)
    eq(ES.active and ES.active.name, "Corporal Keeshan", "remembered")
    eq(ES:Accepted(7, "x", "y"), false, "ordinary quests aren't")
end)

test("warns when they fall behind or die, if you can see them", function()
    units.npc = nil
    eq(ES:Check(0), nil, "can't see them: nothing to say")
    units.target = { guid = "Creature-0-1-2-3-349-1" }
    eq(ES:Check(1), nil, "close by")
    near = false
    assert((ES:Check(2) or ""):find("falling behind"), "behind")
    eq(ES:Check(3), nil, "not every second")
    units.target.dead = true
    assert((ES:Check(30) or ""):find("died"), "died")
    eq(ES.active, nil, "done")
end)

H.done()
