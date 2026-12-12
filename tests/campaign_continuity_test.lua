-- 9.0 work order 18, leveling pacing and campaign continuity (9151-9160):
-- entry points, outleveled review, XP ranges, branch checkpoints, catch-up
-- plans, downtime, the resumption briefing, pace by band, optional step
-- labels and the max-level checklist.
-- Run from the repo root: lua5.1 tests/campaign_continuity_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "CampaignLoader.lua", "Pace.lua",
    "StartAnywhere.lua", "PaceLog.lua", "EndgamePlan.lua", "QuestIntel.lua", "QuestXP.lua", "Resume.lua", "QuestObjectives.lua",
    "QuestLogTidy.lua", "LevelingLab.lua", "QuestState.lua", "CampaignContinuity.lua" })
local test, eq, E, at, player = H.test, H.eq, H.Engine, H.at, H.player
local CC = E.CampaignContinuity
print("AetherGuide 9.0: leveling pacing and campaign continuity")

local function has(text, part, m) if not tostring(text):find(part, 1, true) then error((m or "") .. ": no '" .. part .. "' in: " .. tostring(text), 2) end end

local function Look(over)
    local look = { applies = function() return true end, done = function() return false end, onQuest = function() return false end,
        pre = function(s) return s.pre or {} end, level = 20, expected = function() return 20 end }
    for k, v in pairs(over or {}) do look[k] = v end
    return look
end

---------------------------------------------------------------------------
-- 9151
---------------------------------------------------------------------------
test("9151 the entry point is a step you can do, not mid-chain", function()
    local g = { steps = {
        at("COMPLETE", { questId = 2 }), at("TURNIN", { questId = 2 }),        -- a chain you never started
        at("ACCEPT", { questId = 3, pre = { 2 } }),                           -- needs 2
        at("ACCEPT", { questId = 4 }),                                        -- open
    } }
    local idx, passed = CC.EntryPoint(g, 1, Look())
    eq(idx, 4, "the first pickup you can take"); eq(passed, 3, "three steps passed by")
    eq(CC.EntryPoint(g, 1, Look({ onQuest = function(q) return q == 2 end })), 1, "a quest in your log is a place to start")
    eq(CC.EntryPoint(g, 1, Look({ done = function(q) return q == 2 end })), 3, "its quest needed first is done")
    local idx2, why = CC.EntryPoint(g, 1, Look({ expected = function(i) return i == 4 and 30 or 20 end }))
    eq(idx2, nil, "nothing in reach of your level"); eq(why, "above", "why")
end)

test("9151 start anywhere uses it when you join late", function()
    player.level = 30
    local g = H.newGuide({
        at("ACCEPT", { questId = 501, minLevel = 10 }), at("TURNIN", { questId = 501 }),
        at("ACCEPT", { questId = 502 }), at("COMPLETE", { questId = 502 }), at("TURNIN", { questId = 502 }),
        at("ACCEPT", { questId = 503 }), at("COMPLETE", { questId = 503 }), at("TURNIN", { questId = 503 }),
        at("ACCEPT", { questId = 504, pre = { 503 } }), at("TURNIN", { questId = 504 }),
        at("ACCEPT", { questId = 505 }), at("TURNIN", { questId = 505 }),
    })
    g.minLevel, g.maxLevel = 10, 31
    local SA = E.StartAnywhere
    local base = SA:CatchUpIndex(g, 1)
    eq(base, 9, "catch-up alone lands on a pickup whose quest needed first you never did")
    local r = SA:EvaluatePath(g)
    eq(r.idx, 11, "start anywhere moves on to a pickup you can take")
    eq(r.midChain, 2, "the chain's steps passed by are counted")
    local why = table.concat(r.why, ", ")
    has(why, "chains you haven't started", "and said")
    player.level = 10
end)

---------------------------------------------------------------------------
-- 9152
---------------------------------------------------------------------------
test("9152 an outleveled quest that still opens something is kept", function()
    local g = { steps = { at("ACCEPT", { questId = 11 }), at("ACCEPT", { questId = 12 }), at("ACCEPT", { questId = 13, pre = { 11 } }) } }
    local look = { level = 30, questLevel = function() return 10 end, done = function() return false end,
        opens = function(q) return q == 12 and {} or {} end, facts = function() return nil end, rep = function() return nil end,
        routeFollowers = function(q) return q == 11 and { 13 } or {} end }
    local rows = CC.OutleveledReview(g, 1, 3, look)
    eq(#rows, 2, "two grey pickups reviewed")
    eq(rows[1].keep, true, "11 opens 13 later"); eq(rows[2].keep, false, "12 opens nothing")
    has(CC.ReviewLine(rows[1]), "keep it", "keep line"); has(CC.ReviewLine(rows[2]), "safe to skip", "skip line")
    look.rep = function(q) return q == 12 and { r = { 72, 250 } } or nil end
    eq(CC.OutleveledReview(g, 1, 3, look)[2].keep, true, "reputation is a reason to keep")
    look.questLevel = function() return 28 end
    eq(#CC.OutleveledReview(g, 1, 3, look), 0, "not outleveled: not reviewed")
end)

---------------------------------------------------------------------------
-- 9153
---------------------------------------------------------------------------
test("9153 XP ranges with written assumptions", function()
    local rows = { { xp = 1000, how = "learned" }, { xp = 800, how = "estimate" }, { xp = nil } }
    local r = CC.XPInterval(rows, { level = 20 })
    eq(r.low, 1600, "learned + estimate - 25%"); eq(r.high, 1000 + 1000 + 900, "learned + estimate + 25% + one average quest")
    eq(r.mid, 1800, "middle")
    local a = table.concat(r.assumptions, "\n")
    has(a, "25% less or more", "estimate spread"); has(a, "1 quests have no experience", "unknown counted")
    has(a, "aren't counted", "fighting left out")
    local c = CC.XPInterval({ { xp = 1000, how = "learned" } }, { level = 20, combatMinutes = 10, killsAMinute = 1, rested = 500 })
    eq(c.low, 1000, "low end: no fighting"); eq(c.high, 1000 + 10 * 145 + 500, "high end: fighting and rested")
    has(table.concat(c.assumptions, "\n"), "Rested XP doubles monster experience only", "rested assumption")
    has(table.concat(CC.XPInterval({}, { rested = 100 }).assumptions, "\n"), "doesn't add to quest experience", "rested without fighting")
end)

---------------------------------------------------------------------------
-- 9154
---------------------------------------------------------------------------
test("9154 checkpoints by quest survive the route changing", function()
    local store = {}
    CC.Record(store, "g", at("TURNIN", { questId = 21 }), 21, 100, 12)
    CC.Record(store, "g", at("TURNIN", { questId = 22, choice = "west" }), 22, 110, 13)
    CC.Record(store, "g", at("TURNIN", { questId = 23 }), 23, 120, 14)
    eq(#store.g.list, 2, "one per path"); eq(store.g.list[2].quest, 23, "main path moved on")
    local g = { steps = { at("ACCEPT", { questId = 23 }), at("TURNIN", { questId = 23 }), at("ACCEPT", { questId = 24 }) } }
    eq(CC.Resolve(g, store.g.list[2]), 3, "the step after its hand-in")
    table.insert(g.steps, 1, at("TRAVEL", {}))
    table.insert(g.steps, 1, at("TRAVEL", {}))
    eq(CC.Resolve(g, store.g.list[2]), 5, "found again after steps were added in front")
    eq(CC.Resolve(g, store.g.list[1]), nil, "a path the route lost")
    for i = 1, CC.MAX_ROUTES + 3 do CC.Record(store, "r" .. i, at("TURNIN", {}), 1, 200 + i, 1) end
    local n = 0
    for _ in pairs(store) do n = n + 1 end
    eq(n, CC.MAX_ROUTES, "routes capped")
end)

test("9154 recorded on a hand-in only with the setting on", function()
    local g = H.newGuide({ at("ACCEPT", { questId = 601 }), at("TURNIN", { questId = 601 }), at("ACCEPT", { questId = 602 }) })
    E:SelectGuide(g.id, 1)
    AetherGuideCharDB.campaignCheckpoints = nil
    E:SetSetting("branchCheckpoints", false)
    H.fire("QUEST_TURNED_IN", 601, 100, 0)
    eq(AetherGuideCharDB.campaignCheckpoints, nil, "off: nothing kept")
    E:SetSetting("branchCheckpoints", true)
    H.fire("QUEST_TURNED_IN", 601, 100, 0)
    local list = AetherGuideCharDB.campaignCheckpoints[g.id].list
    eq(list[1].quest, 601, "kept by quest")
    eq(CC.Resolve(g, list[1]), 3, "resolves to the step after")
    assert(pcall(CC.CampaignWords.checkpoints, ""), "/ag campaign checkpoints runs")
    CC.CampaignWords.checkpoints("1")
    eq(select(2, E:GetActiveStep()), 3, "goes back to it")
    E:SetSetting("branchCheckpoints", false)
end)

---------------------------------------------------------------------------
-- 9155
---------------------------------------------------------------------------
test("9155 catch-up plan for a documented level gap", function()
    local range = function(g) return g.minLevel, g.maxLevel end
    local from, to = CC.Gap({ minLevel = 10, maxLevel = 20 }, { minLevel = 23, maxLevel = 30 }, range)
    eq(from, 20, "gap from"); eq(to, 23, "gap to")
    eq(CC.Gap({ minLevel = 10, maxLevel = 20 }, { minLevel = 20, maxLevel = 30 }, range), nil, "no gap")
    local reps = {
        [1] = { lv = 21, rl = 18, sd = "A", g = { 1436, 50, 50 } },
        [2] = { lv = 22, rl = 19, g = { 1436, 52, 48 } },
        [3] = { lv = 21, rl = 18, sd = "H", g = { 1436, 50, 50 } },  -- other faction
        [4] = { lv = 22, rl = 22, g = { 1436, 50, 50 } },            -- you can't take it at 20
        [5] = { lv = 21, rl = 18, g = { 1436, 50, 50 } },            -- on a route already
        [6] = { lv = 21, rl = 18, p = 1, g = { 1436, 50, 50 } },     -- repeatable
        [7] = { lv = 22, rl = 18, g = { 1431, 10, 10 } },
    }
    local plan = CC.BridgePlan(20, 23, { reps = reps, side = "A", done = function() return false end,
        onRoute = function(q) return q == 5 end, grindMinutes = function() return 90 end })
    eq(#plan.quests, 3, "three quests fit")
    eq(plan.quests[1].map, 1436, "the map with the most quests first")
    eq(plan.grindMinutes, 90, "grinding alternative")
end)

---------------------------------------------------------------------------
-- 9156
---------------------------------------------------------------------------
test("9156 the pace log keeps time by kind, away time apart", function()
    local PL = E.PaceLog
    AetherGuideDB.paceLog = nil
    PL.session = {}
    local clock = 0
    PL.clock = function() return clock end
    local g = { id = "dt" }
    PL:Begin(g, at("TRAVEL", {}), 1); clock = 60
    PL:Begin(g, at("BUY", {}), 2); clock = 90
    PL:Begin(g, at("COMPLETE", { questId = 1 }), 3); clock = 390
    PL:Begin(g, at("COMPLETE", { questId = 2 }), 4); clock = 390 + 20 * 60
    PL:Close()
    local t = CC.Downtime(AetherGuideDB.paceLog, "dt")
    eq(t.travel, 60, "travel"); eq(t.prep, 30, "getting ready"); eq(t.objective, 300, "objectives")
    eq(t.away, 1200, "a step open past 15 minutes is away"); eq(t.unknown, 0, "nothing unknown")
    -- An older entry without kinds counts as unknown.
    AetherGuideDB.paceLog.old = { ["1429"] = { seconds = 500, steps = 5 } }
    eq(CC.Downtime(AetherGuideDB.paceLog).unknown, 500, "older log is unknown time")
    has(table.concat(CC.DowntimeLines(t, function(s) return s .. "s" end), "\n"), "travel: 60s", "lines")
    eq(PL.session.objective, 300, "the session keeps it too")
end)

---------------------------------------------------------------------------
-- 9157
---------------------------------------------------------------------------
test("9157 the briefing after a long break", function()
    local g = { id = "b", steps = {
        at("ACCEPT", { questId = 31 }), at("COMPLETE", { questId = 31 }), at("TURNIN", { questId = 31 }),
        at("ACCEPT", { questId = 32, pre = { 30 } }), at("ACCEPT", { questId = 33 }),
    } }
    local b = CC.Briefing(g, 3, Look({ logIds = { 31 }, onQuest = function(q) return q == 31 end }))
    local text = table.concat(b.lines, "\n")
    has(text, "In your log for this route", "unfinished quests")
    has(text, "needs", "a quest needed first that isn't done")
    has(text, "You can carry on from step 3", "continuation")
    local b2 = CC.Briefing(g, 4, Look())
    eq(b2.entry, 5, "nearest step you can do"); has(table.concat(b2.lines, "\n"), "Nearest step you can continue at: 5", "line")
    -- The login card after a long break carries it.
    local guide = H.newGuide({ at("ACCEPT", { questId = 701 }), at("ACCEPT", { questId = 702 }) })
    E:SelectGuide(guide.id, 1)
    E:SetSetting("interruptionRecovery", true)
    local RS = E.Resume
    RS.last = { t = 1000, guide = guide.id, idx = 1, clean = true }
    RS.Capture = function() end
    local lines = RS:LoginLines(1000 + 3 * 3600)
    assert(lines, "card shown after a long break")
    has(table.concat(lines, "\n"), "carry on from step", "briefing in the card")
end)

---------------------------------------------------------------------------
-- 9158
---------------------------------------------------------------------------
test("9158 sessions compared by level band and kind of time", function()
    local xpFor = function(l) return l * 1000 end
    local rows = CC.Normalize({
        { fromLevel = 12, xp = 12000, seconds = 3600, cats = { objective = 1800, travel = 1800 } },
        { fromLevel = 15, xp = 7500, seconds = 3600, cats = { objective = 3600 } },
        { fromLevel = 14, xp = 14000, seconds = 3600 },
        { fromLevel = 25, xp = 25000, seconds = 7200 },
        { fromLevel = 30, xp = 100, seconds = 60 },     -- too short
    }, xpFor)
    eq(#rows, 2, "two bands")
    eq(rows[1].band, 10, "10-19"); eq(rows[1].sessions, 3, "three sessions")
    eq(rows[1].share, 1, "median share of a level an hour")
    eq(rows[1].objective, 5400 / 7200, "share of time on objectives")
    eq(rows[2].share, 0.5, "half a level an hour at 25")
    eq(rows[2].objective, nil, "no kinds recorded")
end)

test("9158 a saved session keeps its time by kind", function()
    local P = E.Pace
    AetherGuideCharDB.paceLog = {}
    E.PaceLog.session = { objective = 120, travel = 30 }
    P:Start()
    local s = P:Session()
    s.xp = 500
    P:SaveSession()
    eq(AetherGuideCharDB.paceLog[1].cats.objective, 120, "kinds saved with the session")
end)

---------------------------------------------------------------------------
-- 9159
---------------------------------------------------------------------------
test("9159 why an optional step is in the route", function()
    local g = { id = "o", steps = {
        at("COMPLETE", { questId = 40, x = 50, y = 50 }),
        at("ACCEPT", { questId = 41, optional = true, x = 52, y = 51 }),
        at("TURNIN", { questId = 40, x = 53, y = 50 }),
        at("ACCEPT", { questId = 42, optional = true, x = 10, y = 90 }),
    } }
    local look = { opens = function(q) return q == 41 and { 43 } or {} end, rep = function(q) return q == 41 and { r = { 72, 100 } } or nil end }
    local labels = CC.OptionalValue(g, 2, look)
    local text = CC.OptionalLine(labels)
    has(text, "it opens", "unlock"); has(text, "reputation", "reputation"); has(text, "on the way", "travel convenience")
    has(CC.OptionalLine(CC.OptionalValue(g, 4, { opens = function() return {} end })), "doesn't say why", "nothing documented")
end)

---------------------------------------------------------------------------
-- 9160
---------------------------------------------------------------------------
test("9160 the max-level checklist, auto and by hand", function()
    local plan = CC.TransitionPlan({ level = 58, maxLevel = 60, greyInLog = 2, routeLeft = 10,
        path = { { text = "Pre-raid gear", done = false }, { text = "Attunements", done = true } } }, { train = true })
    eq(plan[1].done, false, "not at 60"); eq(plan[3].done, false, "grey quests in the log")
    eq(plan[4].done, true, "trainer ticked by hand"); eq(plan[4].manual, true, "by hand")
    eq(plan[5].text, "Pre-raid gear", "the documented path follows"); eq(plan[6].done, true, "path item done by the check")
    AetherGuideCharDB.maxLevelChecklist = nil
    E.slashCommands.at60.fn("tick 4")
    eq(AetherGuideCharDB.maxLevelChecklist.train, true, "/ag at60 tick saves it")
    E.slashCommands.at60.fn("untick 4")
    eq(AetherGuideCharDB.maxLevelChecklist.train, nil, "untick")
end)

test("slash words run", function()
    for _, w in ipairs({ "range", "downtime", "compare" }) do assert(pcall(E.slashCommands.pace.fn, w), "/ag pace " .. w) end
    assert(pcall(E.slashCommands.campaign.fn, "bridge"), "/ag campaign bridge")
    assert(pcall(E.slashCommands.start.fn, "review"), "/ag start review")
    assert(pcall(E.slashCommands.resume.fn, "brief"), "/ag resume brief")
    assert(pcall(E.slashCommands.at60.fn, "list"), "/ag at60 list")
end)

H.done()
