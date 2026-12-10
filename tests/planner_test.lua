-- Planner: session goal, level-up card, lockouts, weekly recap.
-- Run from the repo root: lua5.1 tests/planner_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Talents.lua", "Shopping.lua", "FieldNotes.lua", "Planner.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local P = Engine.Planner
print("AetherGuide planner")

test("a goal is set, shown and cleared", function()
    Engine.slashCommands.goal.fn("30")
    eq(P:Goal(), 30, "set")
    assert(P:GoalLine():find("level 30", 1, true), P:GoalLine())
    Engine.slashCommands.goal.fn("5")
    eq(P:Goal(), 30, "a level below yours isn't taken")
    Engine.slashCommands.goal.fn("")
    eq(P:Goal(), nil, "cleared")
end)

test("training is due at even levels", function()
    eq(P.TrainingDue(10), true, "10"); eq(P.TrainingDue(11), false, "11"); eq(P.TrainingDue(1), false, "1")
end)

test("the level-up card", function()
    Engine:SetSetting("talentReminder", false)
    Engine.Talents.Unspent = function() return 1 end
    Engine.FieldNotes.FinishedQuests = function() return { { ready = true, xp = 10 } } end
    P:SetGoal(12)
    local text = table.concat(P:CardLines(12), " ")
    assert(text:find("Level 12!", 1, true) and text:find("1 talent points", 1, true), text)
    assert(text:find("class trainer", 1, true) and text:find("1 quests ready", 1, true), text)
    assert(text:find("reached your goal", 1, true), text)
    eq(P:Goal(), nil, "goal done")
end)

test("the level-up card leaves talent points to the talent reminder, and says nothing for a bare level", function()
    Engine:SetSetting("talentReminder", true)
    Engine:SetSetting("levelUpCard", true)
    Engine.FieldNotes.FinishedQuests = function() return {} end
    local text = table.concat(P:CardLines(14), " ")
    assert(not text:find("talent", 1, true), text)
    local said = {}
    local p = print; print = function(s) said[#said + 1] = s end
    P:OnLevelUp(13)
    print = p
    eq(#said, 0, "odd level, nothing else to say")
end)

test("lockouts, soonest first", function()
    GetNumSavedInstances = function() return 2 end
    local data = { { "Molten Core", 0, 90000, 0, true }, { "Onyxia's Lair", 0, 3600, 0, true } }
    GetSavedInstanceInfo = function(i) return unpack(data[i]) end
    local list = P:Lockouts()
    eq(#list, 2, "two"); eq(list[1].name, "Onyxia's Lair", "soonest first")
end)

test("weeks start on Tuesday", function()
    -- 2026-12-01 was a Tuesday.
    local tue = os.time({ year = 2026, month = 12, day = 1, hour = 0 }) - (os.time() - os.time(os.date("!*t")))
    local sat = tue + 4 * 86400 + 3600
    eq(P.WeekStart(sat), P.WeekStart(tue + 60), "same week")
    assert(P.WeekStart(tue + 7 * 86400 + 60) > P.WeekStart(sat), "next Tuesday starts a new week")
end)

test("the week counts levels, quests and time", function()
    AetherGuideCharDB.week = nil
    P:OnLevelUp(13)
    P:Week().quests = P:Week().quests + 2
    local line = P.WeekLine(P:Week())
    assert(line:find("1 levels, 2 quests", 1, true), line)
end)

H.done()
