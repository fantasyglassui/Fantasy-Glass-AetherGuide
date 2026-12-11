-- The leveling lab (LevelingLab.lua, XPSources.lua, LabAdvisors.lua; 8.0 phase 16).
-- Run from the repo root: lua5.1 tests/leveling_lab_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "ClassTime.lua", "RestedPlan.lua",
    "TrainerVisits.lua", "QuestRate.lua", "QuestXP.lua", "RouteData.lua", "DataLayer.lua",
    "LevelingLab.lua", "XPSources.lua", "LabAdvisors.lua" })
local test, eq, fire, E, at = H.test, H.eq, H.fire, H.Engine, H.at
local Lab, XS, LA, RP = E.LevelingLab, E.XPSources, E.LabAdvisors, E.RestedPlan
print("Leveling lab")

local said = {}
local realPrint = print
local function Capture(fn)
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end; said[#said + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn)
    print = realPrint
    if not ok then error(err, 2) end
end
local function Heard(text)
    for _, l in ipairs(said) do if l:find(text, 1, true) then return true end end
    return false
end
local function Jobs() Capture(function() for _ = 1, 200 do E:RunJobsOnce(0.016); if #E:JobsPending() == 0 then break end end end) end
local function Run(word, rest) said = {}; Capture(function() E.slashCommands.lab.fn((word or "") .. " " .. (rest or "")) end) end

-- Quest levels (the QuestNames add-on's table) for the quests below.
E.questLevels = E.questLevels or {}
for q, v in pairs({ [101] = { 10, 8 }, [102] = { 11, 9 }, [103] = { 12, 10 }, [104] = { 12, 10 }, [105] = { 14, 12 },
    [106] = { 4, 1 }, [107] = { 20, 18 }, [108] = { 13, 11 } }) do E.questLevels[q] = v end

test("experience arithmetic", function()
    eq(Lab.Factor(5), 1, "full up to five under"); eq(Lab.Factor(6), 0.8, "80%"); eq(Lab.Factor(12), 0.1, "10%")
    eq(Lab.AtLevel(1000, 10, 12), 1000, "full"); eq(Lab.AtLevel(1000, 10, 17), 600, "seven under")
    eq(Lab.AtLevel(1000, 10, 60), 0, "nothing at the top")
    eq(Lab.KillXP(10), 95, "same-level kill")
    eq(Lab.XPToReach(1, 0, 3), 400 + 900, "levels 1 and 2")
    eq(Lab.XPToReach(1, 100, 2), 300, "with xp already")
    eq(Lab.XPToReach(5, 0, 5), 0, "already there")
    local m = Lab.GrindMinutes(1, 0, 2)
    eq(math.floor(m * 10 + 0.5), math.floor(400 / 50 * 10 + 0.5), "kills a minute")
    assert(Lab.GrindMinutes(10, 0, 12, nil, true) < Lab.GrindMinutes(10, 0, 12), "dungeons are quicker")
end)

test("where a quest's experience comes from, best first", function()
    eq(Lab:Source(101), nil, "nothing known")
    E:RegisterRouteData({ questXP = { [101] = { 10, 1000 }, [102] = { 11, 1100 }, [103] = { 12, 0 }, bad = 5 } })
    local base, ql, how, conf = Lab:Source(101)
    eq(base, 1000, "the pack's XP"); eq(ql, 10, "its level"); eq(how, "data", "from data")
    eq(E:ConfidenceLevel(conf), "verified", "data is verified")
    eq(E:Entity("quest", 101).xp, 1000, "the entity layer has it too")
    eq(Lab:Source(103), nil, "a zero is not data")
    -- Your own hand-in.
    AetherGuideDB.questRate = { [104] = { xp = 1200, sec = 300, level = 12 } }
    Lab:Forget()
    local b, _, h = Lab:Source(104)
    eq(b, 1200, "learned"); eq(h, "learned", "how")
    -- Estimated from quests of about the same level (QuestXP needs three).
    AetherGuideDB.questRate[201] = { xp = 1000, sec = 60, level = 12 }
    AetherGuideDB.questRate[202] = { xp = 1100, sec = 60, level = 12 }
    E.questLevels[201], E.questLevels[202] = { 12, 10 }, { 13, 11 }
    Lab:Forget()
    local e, _, eh, ec = Lab:Source(108)
    eq(eh, "estimate", "estimated"); assert(e and e > 0, "an estimate")
    eq(E:ConfidenceLevel(ec), "estimated", "estimate word")
    eq(Lab:Source(107), nil, "too far from any hand-in")
end)

local function NewCtx(extra)
    local ctx = { level = 10, xp = 0, source = function(q) return Lab:Source(q) end, rows = true, trace = true }
    for k, v in pairs(extra or {}) do ctx[k] = v end
    return ctx
end

test("the simulator plays a route: levels, stuck steps, gaps, level-up stops", function()
    local g1 = { id = "lab_a", title = "Lab A", minLevel = 10, maxLevel = 14, nextGuideId = "lab_b", steps = {
        at("ACCEPT", { questId = 101 }), at("COMPLETE", { questId = 101 }), at("TURNIN", { questId = 101 }),
        at("ACCEPT", { questId = 102 }), at("TURNIN", { questId = 102 }),
        at("TURNIN", { questId = 999 }),                       -- never given: stuck
        at("TURNIN", { questId = 998, optional = true }),      -- optional: not stuck
        at("COMPLETE", { questId = 997 }),                     -- never given: stuck
        at("ACCEPT", { questId = 107, minLevel = 18 }),        -- a gap: needs 18
        at("TURNIN", { questId = 107 }),                       -- unknown XP
    } }
    local g2 = { id = "lab_b", title = "Lab B", minLevel = 18, maxLevel = 20, steps = {
        at("GRIND", { level = 19 }), at("ACCEPT", { questId = 104 }), at("TURNIN", { questId = 104 }),
        at("TURNIN", { questId = 104 }), -- twice: counted once
    } }
    local run = Lab.NewRun(NewCtx())
    local s = Lab.PlayAll(run, Lab.Chain(g1, function(id) return id == "lab_b" and g2 or nil end))
    eq(#s.parts, 2, "two parts"); eq(s.parts[1].id, "lab_a", "first part")
    eq(#s.stuck, 2, "two stuck"); eq(s.stuck[1].quest, 999, "the hand-in"); eq(s.stuck[2].action, "COMPLETE", "the objective")
    eq(#s.gaps, 1, "one gap"); eq(s.gaps[1].need, 18, "needs 18")
    eq(s.parts[1].endLevel, 18, "the gap is ground through")
    eq(s.endLevel, 19, "the level-up stop")
    eq(s.unknown, 1, "107 unknown"); eq(s.known, 3, "two data, one learned")
    eq(s.questXP, 1000 + 1100 + Lab.AtLevel(1200, 12, 19), "quest experience at the levels then")
    assert(s.grindMinutes > 0 and s.grindXP > 0, "grinding counted")
    eq(#run.rows, 4, "a row per hand-in (not the optional one never given)")
    eq(#run.trace, 14, "every step traced")
    eq(run.rows[1].level, 10, "the level at the hand-in")
end)

test("monsters on the way, the top level and confidence", function()
    local g = { id = "lab_c", steps = { at("ACCEPT", { questId = 101 }), at("TURNIN", { questId = 101 }) } }
    local s = Lab.PlayAll(Lab.NewRun(NewCtx({ killRatio = 1 })), { g })
    eq(s.killXP, 1000, "as much again"); eq(s.questXP, 1000, "quests")
    eq(E:ConfidenceLevel(s.confidence), "estimated", "monsters make it an estimate")
    local q = Lab.PlayAll(Lab.NewRun(NewCtx({ killRatio = 0 })), { g })
    eq(E:ConfidenceLevel(q.confidence), "verified", "quests from data only")
    local top = Lab.PlayAll(Lab.NewRun(NewCtx({ level = 60, killRatio = 1 })), { g })
    eq(top.questXP, 0, "nothing at 60"); eq(top.endLevel, 60, "stays 60")
    local none = Lab.PlayAll(Lab.NewRun(NewCtx()), { { id = "x", steps = { at("ACCEPT", { questId = 107 }), at("TURNIN", { questId = 107 }) } } })
    eq(E:ConfidenceLevel(none.confidence), "unverified", "nothing known: unverified")
    eq(#Lab.Chain(nil), 0, "no route")
    local loop = { id = "loop" }; loop.nextGuideId = "loop"
    eq(#Lab.Chain(loop, function() return loop end), 1, "a loop stops")
end)

-- Guides in the add-on for the in-game commands.
local main = H.newGuide({
    at("ACCEPT", { questId = 101 }), at("COMPLETE", { questId = 101 }), at("TURNIN", { questId = 101 }),
    at("ACCEPT", { questId = 102 }), at("TURNIN", { questId = 102 }),
    at("ACCEPT", { questId = 105, zoneMapId = 1436 }), at("TURNIN", { questId = 105, zoneMapId = 1436 }),
})
main.minLevel, main.maxLevel, main.title = 10, 14, "Lab main route"
local other = H.newGuide({ at("ACCEPT", { questId = 106 }), at("TURNIN", { questId = 106 }), at("GRIND", { level = 14 }) })
other.minLevel, other.maxLevel, other.title = 10, 14, "Lab grindy route"

test("a simulation runs a little each frame and reports", function()
    local got
    assert(Lab:Simulate(main, { job = "t1" }, function(s) got = s end), "started")
    eq(Lab:Simulate(main, { job = "t1" }, function() end), false, "not twice at once")
    Jobs()
    assert(got, "finished"); eq(got.startLevel, 10, "from the route's level")
    Run("sim", "Lab main")
    Jobs()
    assert(Heard("Simulated Lab main route"), "printed: " .. table.concat(said, "|"))
    assert(Heard("No stuck steps."), "no stuck")
    Run("sim", "no such route at all")
    assert(Heard("Name a route"), "unknown route")
end)

test("the benchmark plays every route with the same assumptions", function()
    local rows = Lab.BenchRows({
        { title = "slow", s = { startLevel = 10, endLevel = 11, minutes = 100 } },
        { title = "fast", s = { startLevel = 10, endLevel = 14, minutes = 100 } },
        { title = "none", s = { startLevel = 10, endLevel = 10, minutes = 0 } },
    })
    eq(rows[1].title, "fast", "most levels an hour first"); eq(rows[3].title, "none", "nothing last")
    Run("bench")
    Jobs()
    assert(Heard("routes with the same assumptions"), table.concat(said, "|"))
    assert(Heard("Lab main route") and Heard("Lab grindy route"), "both routes")
end)

test("strategy comparison", function()
    local list = Lab.Strategies(10, 12, { { id = "r", title = "Route", minutes = 1, conf = 0.9 } }, { pace = 60000, grind = 1 }, nil, 50)
    eq(list[1].key, "route:r", "quickest first")
    local keys = {}
    for _, s in ipairs(list) do keys[s.key] = s end
    assert(keys.grind and keys.dungeon and keys.pace and keys.grindmine and keys.questdungeon, "every way")
    eq(E:ConfidenceLevel(keys.grind.conf), "estimated", "the model is an estimate")
    eq(#Lab.Strategies(12, 12), 0, "no range, nothing")
    local run = { parts = { { startLevel = 10, endLevel = 12, minutes = 60, grindMinutes = 0 },
        { startLevel = 12, endLevel = 14, minutes = 60, grindMinutes = 30 } } }
    local m = Lab.RangeMinutes(run, 10, 12)
    eq(m, 60, "only the overlapping part")
    eq(Lab.RangeMinutes(run, 30, 40), nil, "no overlap")
    Run("compare", "10 14")
    Jobs()
    assert(Heard("Ways to go from level 10 to 14"), table.concat(said, "|"))
    assert(Heard("Killing monsters only"), "the grind line")
    Run("compare", "30 30")
    assert(Heard("Give a level range"), "a bad range")
end)

test("experience sources: reading the game's lines", function()
    eq(XS.Pattern("%s dies, you gain %d experience."), ".- dies, you gain (%d+) experience%.", "a pattern")
    eq(XS.Pattern("%1$s dies (%2$d)"), ".- dies %((%d+)%)", "positional")
    local kind, n = XS.Parse("Kobold Vermin dies, you gain 45 experience. (+45 exp Rested bonus)")
    eq(kind, "kill", "a kill"); eq(n, 45, "its xp")
    kind, n = XS.Parse("Discovered Goldshire: 50 experience gained")
    eq(kind, "explore", "exploring"); eq(n, 50, "its xp")
    eq(XS.Parse("You gain 100 experience."), nil, "quest lines come from the hand-in event")
    eq(XS.Parse(nil), nil, "nothing")
    eq(XS.Gained({ level = 5, xp = 100, max = 2800 }, { level = 5, xp = 300 }), 200, "same level")
    eq(XS.Gained({ level = 5, xp = 2700, max = 2800 }, { level = 6, xp = 50 }), 150, "a level-up")
    eq(XS.Gained({ level = 6, xp = 0 }, { level = 5, xp = 10 }), 0, "never backwards")
end)

test("experience sources: the summary from events, capped per level", function()
    AetherGuideCharDB.xpSources = nil
    XS.session = {}
    local xp, pool, inside = 0, 500, false
    UnitXP = function() return xp end
    UnitXPMax = function() return 7600 end
    GetXPExhaustion = function() return pool end
    IsInInstance = function() return inside, inside and "party" or "none" end
    H.player.level = 10
    fire("PLAYER_ENTERING_WORLD")
    fire("QUEST_TURNED_IN", 101, 1000, 0)
    xp = 1000; fire("PLAYER_XP_UPDATE", "player")
    fire("CHAT_MSG_COMBAT_XP_GAIN", "Defias Thug dies, you gain 190 experience. (+95 exp Rested bonus)")
    xp, pool = 1190, 405; fire("PLAYER_XP_UPDATE", "player")
    inside = true
    fire("CHAT_MSG_COMBAT_XP_GAIN", "Defias Pirate dies, you gain 100 experience.")
    xp = 1290; fire("PLAYER_XP_UPDATE", "player")
    fire("CHAT_MSG_SYSTEM", "Discovered Moonbrook: 60 experience gained")
    xp = 1350; fire("PLAYER_XP_UPDATE", "player")
    xp = 1400; fire("PLAYER_XP_UPDATE", "player") -- something else
    local rec = AetherGuideCharDB.xpSources[10]
    eq(rec.q, 1000, "quests"); eq(rec.k, 190, "monsters"); eq(rec.d, 100, "dungeon"); eq(rec.e, 60, "exploring")
    eq(rec.r, 95, "the rested bonus from the pool"); eq(rec.t, 1400, "the bar's total")
    local s = XS.Shares(rec)
    eq(s.quests, 71, "quest share"); eq(s.o, 50, "other")
    eq(XS:KillRatio(), nil, "too little to use yet")
    AetherGuideCharDB.xpSources[11] = { q = 30000, k = 15000, d = 0, t = 45000 }
    eq(math.floor(XS:KillRatio() * 100), 49, "your own monster share")
    local r, how = Lab:KillRatio()
    eq(how, "learned", "the lab uses it")
    XS:Record("q", 10, 99)
    eq(AetherGuideCharDB.xpSources[99], nil, "never past the top level")
    eq(type(AetherGuideCharDB.xpSources[60]), "table", "clamped to it")
    AetherGuideCharDB.xpSources[60] = nil
    E:SetSetting("xpBreakdown", false)
    fire("QUEST_TURNED_IN", 102, 5000, 0)
    eq(AetherGuideCharDB.xpSources[10].q, 1000, "off records nothing")
    Run("xp")
    assert(Heard("is off"), "says it's off")
    E:SetSetting("xpBreakdown", true)
    Run("xp")
    assert(Heard("Quests") and Heard("Rested bonus"), table.concat(said, "|"))
    inside = false
end)

test("rested plan: an estimate before the rate is seen, and rest while away", function()
    eq(RP.EstimateMinutes(6000, 60000, 0.5), 12, "pool / monster XP a minute")
    eq(RP.EstimateMinutes(0, 60000, 0.5), nil, "no pool")
    eq(RP.EstimateMinutes(100, nil, 0.5), nil, "no pace")
    eq(RP.BuiltWhileAway(0, 1000, 8), 50, "5% in 8 hours")
    eq(RP.BuiltWhileAway(1400, 1000, 80), 1500, "a level and a half at most")
    Run("rested")
    assert(Heard("Rested XP"), table.concat(said, "|"))
end)

test("zone advice", function()
    local function T(map, action, q, level, extra)
        local s = { action = action, questId = q, zoneMapId = map }
        for k, v in pairs(extra or {}) do s[k] = v end
        return { guide = { id = "z" }, idx = 0, step = s, level = level }
    end
    local trace = { T(1, "ACCEPT", 1, 20), T(1, "TURNIN", 1, 20), T(2, "NOTE", nil, 20), T(1, "TURNIN", 2, 20) }
    for i = 1, 9 do trace[#trace + 1] = T(3, i == 1 and "ACCEPT" or "NOTE", i == 1 and 106 or nil, 21) end
    for i, t in ipairs(trace) do t.idx = i end
    eq(LA.LeavePoint(trace), 5, "a short trip out isn't leaving")
    local rows = { { guide = "z", idx = 2, quest = 1, level = 20, xp = 100, base = 1000, ql = 10 },
        { guide = "z", idx = 4, quest = 2, level = 20, xp = 100, base = 1000, ql = 10 } }
    local levelOf = function(q) if q == 106 then return 30, 28 end end
    local a = LA.ZoneAdvice({ trace = trace, rows = rows }, levelOf)
    eq(a.left, 2, "two hand-ins left"); eq(a.verdict, "leave", "low quests: leave")
    eq(a.next.map, 3, "the next zone"); eq(a.next.lo, 30, "its quests")
    rows[1].xp, rows[2].xp = 1000, 1000
    a = LA.ZoneAdvice({ trace = trace, rows = rows }, levelOf)
    eq(a.verdict, "stay", "arriving ten under: stay")
    a = LA.ZoneAdvice({ trace = trace, rows = rows }, function() return 21 end)
    eq(a.verdict, "ontrack", "on track")
    a = LA.ZoneAdvice({ trace = { T(1, "NOTE", nil, 5) }, rows = {} }, levelOf)
    eq(a.verdict, "end", "the route stays")
    eq(LA.ZoneAdvice({ trace = {}, rows = {} }, levelOf), nil, "nothing ahead")
    assert(#LA.ZoneLines(a) >= 2, "lines")
end)

test("quest density keeps quests of your level", function()
    local run = { trace = {
        { guide = {}, step = { action = "COMPLETE", questId = 101 }, level = 10 },
        { guide = {}, step = { action = "COMPLETE", questId = 101 }, level = 10 },
        { guide = {}, step = { action = "COMPLETE", questId = 107 }, level = 10 },
        { guide = {}, step = { action = "TURNIN", questId = 102 }, level = 10 },
        { guide = {}, step = { action = "COMPLETE", questId = 106 }, level = 12 },
    } }
    local list = LA.Compatible(run, function(q) return E:QuestLevel(q) end)
    eq(#list, 1, "only 101: 107 is too high, 106 too low, 102 is a hand-in")
    eq(list[1].id, 101, "101")
end)

test("trainer visits: make the ones with something new", function()
    local v = LA.PlanTraining({ { level = 10, detour = 1 }, { level = 11, detour = 1 }, { level = 12, detour = 5 }, { level = 12, detour = 2 } }, nil, 10)
    eq(v[1].keep, false, "nothing since 10"); eq(v[1].why, "soon", "too soon")
    eq(v[3].keep, false, "the next stop at the same level walks less"); eq(v[3].why, "later", "later")
    eq(v[4].keep, true, "train at 12")
    v = LA.PlanTraining({ { level = 13 }, { level = 14 }, { level = 16 } }, { [14] = 100, [16] = 300 }, 12)
    eq(v[1].keep, false, "no training at 13"); eq(v[1].why, "nothing", "nothing new")
    eq(v[2].keep, true, "14 has training"); eq(v[3].keep, true, "16 too")
    eq(#LA.PlanTraining({}, nil, nil), 0, "no stops")
end)

test("experience overflow", function()
    local list = LA.Overflow({
        { quest = 1, level = 20, base = 1000, ql = 10, xp = 100, idx = 1 },
        { quest = 2, level = 17, base = 1000, ql = 10, xp = 600, idx = 2 },
        { quest = 3, level = 12, base = 1000, ql = 10, xp = 1000, idx = 3 },
        { quest = 4, level = 20, ql = 10, idx = 4 },
    })
    eq(#list, 2, "two give less"); eq(list[1].quest, 1, "most lost first"); eq(list[1].lost, 900, "lost")
    eq(#LA.Overflow({ { quest = 1, level = 60, base = 1000, ql = 10, xp = 0 } }), 0, "nothing at the top")
end)

test("guide checks from the simulation", function()
    local g = H.newGuide({
        at("ACCEPT", { questId = 101 }), at("TURNIN", { questId = 101 }),
        at("TURNIN", { questId = 555 }),
        at("ACCEPT", { questId = 102, minLevel = 13 }), at("TURNIN", { questId = 102 }),
        at("ACCEPT", { questId = 106 }), at("TURNIN", { questId = 106 }),
    })
    g.minLevel = 10
    E.questLevels[555] = { 10, 8 }
    E:RegisterRouteData({ questXP = { [106] = { 4, 300 } } })
    Lab:Forget()
    local found = E:CheckGuide(g)
    local by = {}
    for _, f in ipairs(found) do by[f.check .. ":" .. (f.idx or 0)] = f end
    assert(by["labStuck:3"], "the hand-in never given")
    assert(by["labStuck:4"], "the level gap")
    assert(by["labOverflow:7"], "quest 106 handed in far above it")
    -- A part before gives the quest: not stuck.
    local before = H.newGuide({ at("ACCEPT", { questId = 555 }) })
    before.nextGuideId = g.id
    found = E:CheckGuide(g)
    for _, f in ipairs(found) do assert(not (f.check == "labStuck" and f.idx == 3), "given before") end
    eq(#LA.Before(g, E:GetAllGuides()) == 0 and LA.Before(g, E:GetAllGuides())[555], true, "the part before")
    local walk = { id = "w", kind = "walkthrough", steps = { at("TURNIN", { questId = 1 }) } }
    eq(LA.CheckRun(walk), nil, "walkthroughs bring their quests")
end)

test("the lab's words and help", function()
    Run("")
    assert(Heard("/ag lab sim") and Heard("/ag lab zone") and Heard("/ag lab xp") and Heard("/ag lab trainer"), table.concat(said, "|"))
    E:SelectGuide(main.id, 1)
    for _, w in ipairs({ "zone", "density", "gear", "trainer", "overflow" }) do
        Run(w)
        assert(#said > 0, w .. " says something")
    end
    E:SelectGuide(main.id, 1)
    local items = LA.HomeItems()
    assert(type(items) == "table", "home items")
end)

H.done()
