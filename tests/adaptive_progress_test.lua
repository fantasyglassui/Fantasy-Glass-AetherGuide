-- Class progression in the activity center (AdaptiveProgress.lua): class
-- guides send you to class quests and name the next talent of your spec, not
-- to trainers.
-- Run from the repo root: lua5.1 tests/adaptive_progress_test.lua
local H = dofile("tests/harness.lua")({ "AdaptiveCatalog.lua", "AdaptiveProgress.lua", "Talents.lua", "TalentOrder.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local A = Engine.Adaptive
local TT = dofile("tests/talent_fixture.lua")
print("Adaptive progress tests")

H.player.class = "MAGE"
H.player.level = 10
TT.installClient()
local points = 0
UnitCharacterPoints = function() return points end

-- An older-style class guide shape: a training checklist and a wait at level
-- 10, then a class quest.
local g = TT.classGuide()
g.steps = {
    g.steps[1],
    { action = "GRIND", zoneMapId = 1429, x = 50, y = 50, level = 10, note = "Mage: reach level 10." },
    { action = "CHECKLIST", zoneMapId = 1429, x = 50, y = 50, optional = true, note = "Mage level 10: train with your trainer." },
    { action = "ACCEPT", questId = 1919, zoneMapId = 1429, x = 50, y = 50, note = "Mage: accept a class quest." },
}
Engine:RegisterGuide(g)

test("no training detour from a class guide", function()
    local tasks = A:ClassTasks()
    for _, t in ipairs(tasks) do
        assert(not (t.s and t.s.action == "CHECKLIST"), "no checklist detour: " .. tostring(t.s and t.s.note))
    end
    eq(#tasks, 1, "just the class quest")
    eq(tasks[1].s.questId, 1919, "the class quest")
end)

test("points to spend: the next talent of your spec", function()
    points = 1
    TT.ranks["Frost: Improved Frostbolt"] = 4
    local tasks = A:ClassTasks()
    eq(#tasks, 2, "quest and talent")
    eq(tasks[2].talent, "next: Improved Frostbolt (rank 5/5)", "the next talent")
    eq(tasks[2].g, g, "from the class guide")
    points = 0
    TT.reset()
end)

H.done()
