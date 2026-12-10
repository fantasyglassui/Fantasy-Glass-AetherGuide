-- Hardcore zone skip: the riskiest quests in a zone, and skipping them.
-- Run from the repo root: lua5.1 tests/zone_skip_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "HardcoreSafeWay.lua", "SkipChain.lua",
    "StepDanger.lua", "ZoneSkip.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local ZS = Engine.ZoneSkip
print("AetherGuide hardcore zone skip")

local risks = { [2] = { maxLevel = 30, elite = true }, [3] = { maxLevel = 12 } }
Engine.ReferenceWorld = { Risk = function(_, q) return risks[q] end, risks = risks }
C_QuestLog.GetTitleForQuestID = function(q) return ({ [2] = "The Ogre Camp", [3] = "Wolves" })[q] end
H.player.level = 12

local g = H.newGuide({
    H.at("ACCEPT", { questId = 3 }),
    H.at("ACCEPT", { questId = 2 }),
    H.at("COMPLETE", { questId = 2 }),
    H.at("COMPLETE", { questId = 3 }),
    H.at("TURNIN", { questId = 2 }),
    H.at("ACCEPT", { questId = 4, zoneMapId = 1436 }),
})

test("the high-danger quests in the zone", function()
    local list = ZS:Risky(g, 1)
    eq(#list, 1, "only the ogre camp"); eq(list[1].name, "The Ogre Camp", "name")
    eq(#list[1].steps, 3, "all three of its steps")
    assert(ZS.Text(list):find("The Ogre Camp (elite monsters)", 1, true), ZS.Text(list))
end)

test("said when entering the zone, on hardcore only", function()
    Engine.SafeWay.IsHardcore = function() return false end
    eq(ZS:OnStep(g, 1), nil, "not hardcore")
    ZS.lastZone = nil
    Engine.SafeWay.IsHardcore = function() return true end
    local old = print; print = function() end
    assert(ZS:OnStep(g, 1), "hardcore")
    eq(ZS:OnStep(g, 2), nil, "same zone: once")
    print = old
end)

test("/ag hcskip all and undo", function()
    Engine:SelectGuide(g.id, 1)
    local old = print; print = function() end
    Engine.slashCommands.hcskip.fn("all")
    eq(Engine:IsStepSkipped(g.id, 3), true, "ogre steps skipped")
    eq(Engine:IsStepSkipped(g.id, 4), false, "wolves stay")
    Engine.slashCommands.hcskip.fn("undo")
    eq(Engine:IsStepSkipped(g.id, 3), false, "back")
    assert(pcall(Engine.slashCommands.hcskip.fn, ""), "list")
    print = old
end)

H.done()
