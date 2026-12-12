-- 9.0 (9029, 9030): the leveling lab against what happened. Quest XP the
-- model gives against what the game gave (QuestRate.lua); routes timed over
-- the same levels; a route's time per level against your split times.
-- Run from the repo root: lua5.1 tests/leveling_observed_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Splits.lua", "QuestRate.lua", "QuestXP.lua",
    "RouteData.lua", "DataLayer.lua", "LevelingLab.lua", "XPSources.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local Lab = E.LevelingLab
print("Leveling lab against what happened (9029, 9030)")

local out = {}
E.Out = function(t) out[#out + 1] = tostring(t) end
E.Print = function(_, t) out[#out + 1] = tostring(t) end
local function Heard(text) for _, l in ipairs(out) do if l:find(text, 1, true) then return l end end end
local function Jobs() for _ = 1, 500 do E:RunJobsOnce(0.016); if #E:JobsPending() == 0 then break end end end

-- 9029 -------------------------------------------------------------------
test("9029: modeled quest XP comes from the route data at the hand-in level, never from the hand-in itself", function()
    local data = { [1] = { 1000, 10 }, [2] = { 2000, 20 } }
    local rows = Lab.QuestErrorRows({
        { quest = 1, level = 10, observed = 1000 },  -- exact
        { quest = 2, level = 27, observed = 500 },   -- seven under: 60% = 1200 modeled
        { quest = 3, level = 15, observed = 900 },   -- no data: left out
        { quest = 1, level = 60, observed = 5 },     -- top level: left out
    }, function(q) local v = data[q]; if v then return v[1], v[2] end end)
    eq(#rows, 2, "two compared")
    eq(rows[2].modeled, 1200, "the game's share at seven under")
    local e = Lab.PredictionError(rows)
    eq(e.n, 2, "two"); eq(e.mae, (0 + 700) / 2, "mean error in XP")
    eq(e.mape, (0 + 1.4) / 2, "mean share"); eq(e.bias, 0.7, "the model gives too much")
    eq(e.within10, 0.5, "half within 10%"); eq(e.worst.quest, 2, "furthest off")
    eq(Lab.PredictionError({}), nil, "nothing to compare")
end)

test("9029: /ag lab error reads your hand-ins and the route data, and names the assumptions", function()
    AetherGuideDB = AetherGuideDB or {}
    AetherGuideDB.questRate = { [9001] = { xp = 450, sec = 300, level = 12 }, [9002] = { xp = 800, sec = 200, level = 12 } }
    E:RegisterRouteData({ questXP = { [9001] = { 12, 500 }, [9002] = { 12, 800 } } })
    Lab:Forget()
    local rows = Lab:ObservedQuests()
    eq(#rows, 2, "both known")
    out = {}
    E.slashCommands.lab.fn("error")
    assert(Heard("2 quests: the model is off by"), table.concat(out, "|"))
    assert(Heard("too high"), "leans high: 500 modeled, 450 given")
    assert(Heard("Monsters on the way: the model counts 100%"), "the kill share assumption")
    assert(Heard("Assumptions:"), "assumptions")
    AetherGuideDB.questRate = {}
    out = {}
    E.slashCommands.lab.fn("error")
    assert(Heard("No hand-ins to compare yet"), "nothing yet")
end)

-- 9030 -------------------------------------------------------------------
local function XPFor() return 1000 end
local function Route(id, minLevel, quests, minutesEach)
    local steps = {}
    for _, q in ipairs(quests) do
        steps[#steps + 1] = { action = "ACCEPT", questId = q }
        steps[#steps + 1] = { action = "TURNIN", questId = q }
    end
    return { id = id, title = id, minLevel = minLevel, steps = steps }, minutesEach
end

test("9030: each level's first minute is kept as the route is played", function()
    local g = Route("r", 10, { 1, 2, 3 })
    local run = Lab.NewRun({ level = 10, xpFor = XPFor, source = function() return 1000, 10, "data", 0.9 end,
        minutes = function() return 5 end })
    Lab.PlayAll(run, { g })
    eq(run.level, 13, "three levels"); eq(run.reached[10], 0, "start")
    eq(run.reached[11], 10, "after the first hand-in (two steps)"); eq(run.reached[13], 30, "the last")
    local per = Lab.LevelMinutes(run.reached)
    eq(per[10], 10, "minutes at 10"); eq(per[12], 10, "minutes at 12"); eq(per[13], nil, "not finished")
end)

test("9030: routes starting at different levels are ranked over the levels they all cover", function()
    -- A starts at 10 and is slow early, quick late; B starts at 12.
    -- By levels an hour over their own ranges A looks better; over 12-14 B is quicker.
    local A = { title = "A", s = { startLevel = 10, endLevel = 16, minutes = 60, reached = { [10] = 0, [11] = 5, [12] = 10, [13] = 25, [14] = 40, [15] = 50, [16] = 60 } } }
    local B = { title = "B", s = { startLevel = 12, endLevel = 14, minutes = 20, reached = { [12] = 0, [13] = 10, [14] = 20 } } }
    local from, to = Lab.CommonRange({ A, B })
    eq(from, 12, "highest start"); eq(to, 14, "lowest end")
    local rows = Lab.BenchRows({ A, B })
    eq(rows[1].title, "B", "quicker over 12-14"); eq(rows[1].span, 20, "B: 20 minutes"); eq(rows[2].span, 30, "A: 30 minutes")
    eq(rows[1].range[1], 12, "the range is kept")
    -- Without a shared stretch: levels an hour, as before.
    local C = { title = "C", s = { startLevel = 30, endLevel = 31, minutes = 100, reached = { [30] = 0, [31] = 100 } } }
    local rows2 = Lab.BenchRows({ B, C })
    eq(rows2[1].range, nil, "no shared levels: no range")
end)

test("9030: modeled time per level against your split times, leaving out levels started part-way", function()
    local rows, e = Lab.ModelVsObserved({ [10] = 20, [11] = 30, [12] = 40 }, { [10] = 600, [11] = 3600, [12] = 1200 }, { [12] = true })
    eq(#rows, 2, "two levels"); eq(rows[1].observed, 10, "10 minutes at 10")
    eq(e.n, 2, "two"); eq(e.mae, (10 + 30) / 2, "mean minutes off")
    eq(e.bias, ((20 - 10) / 10 + (30 - 60) / 60) / 2, "slower at 10, quicker at 11")
    local none, ne = Lab.ModelVsObserved({ [20] = 5 }, { [10] = 60 })
    eq(#none, 0, "nothing shared"); eq(ne, nil, "no error")
end)

test("9030: /ag lab observed compares the active route with your splits", function()
    local g = Route("lab_observed_route", 1, { 9101, 9102 })
    g.title = "Observed route"
    E:RegisterRouteData({ questXP = { [9101] = { 1, 400 }, [9102] = { 2, 900 } } })
    Lab:Forget()
    E:RegisterGuide(g)
    AetherGuideCharDB.splits = { levels = { [1] = 900, [2] = 1800 }, zones = {}, partial = {} }
    out = {}
    E.slashCommands.lab.fn("observed lab_observed_route")
    Jobs()
    assert(Heard("modeled time per level against your own"), table.concat(out, "|"))
    assert(Heard("level 1: modeled"), "a row")
    AetherGuideCharDB.splits = nil
    out = {}
    E.slashCommands.lab.fn("observed lab_observed_route")
    assert(Heard("No split times on this character yet"), "no splits")
end)

H.done()
