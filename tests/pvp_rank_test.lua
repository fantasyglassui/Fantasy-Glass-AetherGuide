-- PvP rank planner.
-- Run from the repo root: lua5.1 tests/pvp_rank_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PvPRank.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local PR = Engine.PvPRank
print("AetherGuide PvP rank planner")

local rankId, progress, last = 9, 0.5, { 200, 0, 30000, 900 }
UnitPVPRank = function() return rankId end
GetPVPRankInfo = function(id) return "Sergeant", id - 4 end
GetPVPRankProgress = function() return progress end
GetPVPThisWeekStats = function() return 50, 12000 end
GetPVPLastWeekStats = function() return unpack(last) end

test("where you stand comes from the game", function()
    local c = PR.Current()
    eq(c.rank, 5, "rank 5"); eq(c.pos, 5.5, "halfway"); eq(c.weekHonor, 12000, "this week"); eq(c.lastHonor, 30000, "last week")
end)

test("a week is saved once, at the reset", function()
    local list = {}
    eq(PR.Record(list, PR.Current(), 1), true, "first week")
    eq(PR.Record(list, PR.Current(), 2), false, "same week again")
    rankId, progress, last = 10, 0.0, { 300, 0, 40000, 700 }
    eq(PR.Record(list, PR.Current(), 3), true, "after the reset")
    eq(#list, 2, "two weeks")
    local l = PR.Learn(list)
    eq(l.weeks, 1, "one full week"); eq(l.gainPerWeek, 0.5, "half a rank"); eq(l.honorPerWeek, 40000, "40000 honor")
end)

test("the plan: weeks at your pace and honor a week for a deadline", function()
    local learned = { weeks = 2, gainPerWeek = 0.5, honorPerWeek = 40000, gainPerHonor = 0.5 / 40000 }
    local p = PR.Plan(6, 8, learned, 2)
    eq(p.weeks, 4, "two ranks at half a rank a week"); eq(p.honorPerWeek, 80000, "twice the honor to do it in two")
    eq(PR.Plan(8, 7, learned).done, true, "already there")
    eq(PR.Learn({}), nil, "nothing learned without weeks")
    eq(PR.Plan(1, 3, nil).weeks, nil, "no estimate without history")
end)

test("the command runs with and without history", function()
    AetherGuideCharDB = {}
    assert(pcall(Engine.slashCommands.rank.fn, ""), "plain")
    assert(pcall(Engine.slashCommands.rank.fn, "10 6"), "target and weeks")
    UnitPVPRank = nil
    assert(pcall(Engine.slashCommands.rank.fn, ""), "no API")
end)

H.done()
