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

test("escort start check: health, mana and hostile nameplates", function()
    local hp, mana, ptype = 100, 100, 0
    UnitHealth = function() return hp end
    UnitHealthMax = function() return 100 end
    UnitPowerType = function() return ptype end
    UnitPower = function() return mana end
    UnitPowerMax = function() return 100 end
    UnitExists = function(u) return units[u] ~= nil end
    UnitIsPlayer = function() return false end
    UnitCanAttack = function(_, u) return units[u] and units[u].hostile or false end
    units = {}
    assert(ES:StartCheck(219):find("you're ready"), "ready")
    eq(ES:StartCheck(7), nil, "not an escort")
    hp, mana = 55, 30
    units.nameplate1 = { hostile = true }
    units.nameplate2 = { hostile = true }
    units.nameplate3 = { hostile = false }
    units.nameplate4 = { hostile = true, dead = true }
    local msg = ES:StartCheck(219)
    assert(msg:find("health 55%%, mana 30%%, 2 hostile monsters nearby"), msg)
    ptype = 1
    msg = ES:StartCheck(219)
    eq(msg:find("mana"), nil, "rage users aren't told about mana")
    local said
    local realSay = Engine.Guidance.Say
    Engine.Guidance.Say = function(m) said = m end
    GetQuestID = function() return 219 end
    fire("QUEST_DETAIL")
    assert(said and said:find("Escort check"), "said when the quest opens")
    Engine:SetSetting("escortStartCheck", false)
    eq(ES:StartCheck(219), nil, "setting off")
    Engine:SetSetting("escortStartCheck", true)
    Engine.Guidance.Say = realSay
end)

H.done()
