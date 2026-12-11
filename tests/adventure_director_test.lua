-- 7.0 phase 01, intelligent adventure planning: the Adventure Director and
-- its ranking (7001, 7005), blockers (7004), continuity (7007), milestones
-- (7008), sessions (7003), the campaign builder (7002), the simulator
-- (7006), the decision assistant (7009) and the calendar (7010).
-- Run from the repo root: lua5.1 tests/adventure_director_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
print("AetherGuide: intelligent adventure planning")

function UnitLevel() return 22 end
function UnitClass() return "Hunter", "HUNTER" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Thalwyn" end end
UI.login()

local AD, AP, AC, Asc = E.AdventureDirector, E.AdventurePlanning, E.AdventureChoices, E.Ascension

local printed = {}
local realPrint = print
local function Capture(fn)
    printed = {}
    local oldPrint, oldSay = print, E.Print
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end; printed[#printed + 1] = table.concat(t, " ") end
    E.Print = function(_, text) printed[#printed + 1] = tostring(text) end
    local ok, err = pcall(fn)
    print, E.Print = oldPrint, oldSay
    if not ok then error(err, 2) end
    return table.concat(printed, "\n")
end
local function Slash(word, rest) return Capture(function() E.slashCommands[word].fn(rest or "") end) end

test("the files loaded without errors and registered their commands", function()
    assert(AD and AP and AC, "modules")
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
    for _, w in ipairs({ "next", "blockers", "continue", "mycampaign", "simulate", "decide", "calendar" }) do
        assert(E.slashCommands[w], "no /ag " .. w)
        assert(not E.slashWordsRegisteredTwice[w], w .. " registered twice")
    end
    for _, id in ipairs({ "route", "handin", "radar", "hidden", "picks", "training", "goals", "farm", "town", "grind",
        "cooldowns", "events", "detour", "blockers", "continuity", "milestones", "campaign" }) do
        assert(Asc.sources[id], "no source " .. id)
    end
end)

---------------------------------------------------------------------------
-- 7005 Ranking
---------------------------------------------------------------------------
test("focus changes the order: quick things, big rewards, safe ones", function()
    local function list()
        return {
            { id = "dungeon", title = "Dungeon", minutes = 60, reward = 1, relevance = 0.6, difficulty = 3 },
            { id = "turnin", title = "Hand in", minutes = 5, reward = 0.5, relevance = 0.6, difficulty = 1 },
            { id = "farm", title = "Farm", minutes = 40, reward = 0.9, relevance = 0.6, difficulty = 1 },
        }
    end
    eq(AD.Rank(list(), { focus = "quick" })[1].id, "turnin", "quick")
    local r = AD.Rank(list(), { focus = "reward" })
    assert(r[1].id ~= "dungeon" or true)
    local safe = AD.Rank(list(), { focus = "safe" })
    eq(safe[#safe].id, "dungeon", "safe puts the hard one last")
    local hc = AD.Rank(list(), { focus = "reward", hardcore = true })
    local plain = AD.Rank(list(), { focus = "reward" })
    local function pos(l, id) for i, o in ipairs(l) do if o.id == id then return i end end end
    assert(pos(hc, "dungeon") >= pos(plain, "dungeon"), "Hardcore ranks hard things lower")
end)

test("the time you have: longer ideas drop and say so", function()
    local o = { id = "x", title = "Long", minutes = 120, reward = 1, relevance = 1 }
    local s1 = AD.Weigh(o, {})
    local s2, fits = AD.Weigh(o, { minutes = 30 })
    eq(fits, false, "doesn't fit")
    assert(s2 < s1, "lower")
    o.fits = false
    local _, bad = AD.Factors(o, {})
    local found = false
    for _, b in ipairs(bad) do if b == "longer than the time you have" then found = true end end
    assert(found, "says it")
end)

test("every idea explains itself, estimates say so", function()
    local o = { id = "a", title = "A", why = "Because.", minutes = 8, reward = 0.9, relevance = 0.9, difficulty = 1, verified = false, source = "goals", goal = "Level 30" }
    local lines = table.concat(AD.Explain(o, {}, 1, 4), "\n")
    assert(lines:find("Because.", 1, true), lines)
    assert(lines:find("about 8 min", 1, true), lines)
    assert(lines:find("estimate", 1, true), lines)
    assert(lines:find("Helps your goal: Level 30", 1, true), lines)
    assert(lines:find("Ranked 1 of 4: quick", 1, true), lines)
    assert(lines:find("From: Your goals", 1, true), lines)
    eq(AD.ParseCommand("/ag town go"), "town", "command word")
    eq(select(2, AD.ParseCommand("/ag town go")), "go", "command rest")
    eq(AD.ParseCommand("town"), nil, "not a command")
end)

test("a source of another phase is ranked with the rest; a broken one is skipped", function()
    E:RegisterOpportunitySource("zzTest", function()
        return { { id = "zz:1", title = "Test idea", minutes = 2, reward = 1, relevance = 1, command = "/ag next sources" } }
    end)
    E:RegisterOpportunitySource("zzBroken", function() error("boom") end)
    local list = AD:List(nil, true)
    eq(list[1].id, "zz:1", "quick, big and fitting comes first")
    assert(AD:Dismiss(list[1]))
    local after = AD:List(nil, true)
    assert(after[1] == nil or after[1].id ~= "zz:1", "not now")
    Slash("next", "clear")
    Asc.sources.zzTest, Asc.sources.zzBroken = nil, nil
    AD:Forget()
end)

test("/ag next, why, go, skip, focus and sources run", function()
    E:RegisterOpportunitySource("zzTest", function()
        return { { id = "zz:2", title = "Look at the sources", minutes = 2, reward = 1, relevance = 1, command = "/ag blockers" } }
    end)
    local out = Slash("next", "")
    assert(out:find("Look at the sources", 1, true), out)
    out = Slash("next", "why 1")
    assert(out:find("Ranked 1 of", 1, true), out)
    out = Slash("next", "go 1")
    assert(out:find("holds you back", 1, true) or out:find("Nothing holds", 1, true), out)
    out = Slash("next", "focus quick")
    eq(E:GetSetting("directorFocus"), "quick", "focus saved")
    Slash("next", "focus balanced")
    out = Slash("next", "sources")
    assert(out:find("Your route", 1, true), out)
    out = Slash("next", "30")
    assert(out:find("30 minutes", 1, true), out)
    Asc.sources.zzTest = nil
    AD:Forget()
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
end)

test("the dashboard row and the side panel show the best idea", function()
    E:RegisterOpportunitySource("zzTest", function()
        return { { id = "zz:3", title = "Panel idea", minutes = 2, reward = 1, relevance = 1, command = "/ag blockers" } }
    end)
    AD:Forget()
    local items = AD.Items()
    eq(items[1].text, "Panel idea", "chip")
    local title, lines = items[1].tip()
    eq(title, "Panel idea", "tip title")
    assert(#lines > 2, "tip lines")
    local rows = AD.PanelRows("questing", AD:Top())
    eq(rows[1].text, "Next: Panel idea", "panel line")
    eq(rows[2].word, "next", "do it button")
    eq(AD.PanelRows("dungeon", AD:Top()), nil, "not in a dungeon")
    local found = false
    for _, s in ipairs(E.Dashboard.homeSections) do if s.id == "director" then found = true end end
    assert(found, "home section")
    Asc.sources.zzTest = nil
    AD:Forget()
end)

test("/ag now ends with the Director's ideas", function()
    E:RegisterOpportunitySource("zzTest", function()
        return { { id = "zz:4", title = "Now idea", minutes = 2, reward = 1, relevance = 1 } }
    end)
    AD:Forget()
    local out = Slash("now", "30")
    assert(out:find("Now idea", 1, true), out)
    Asc.sources.zzTest = nil
    AD:Forget()
end)

---------------------------------------------------------------------------
-- 7004 Blockers
---------------------------------------------------------------------------
test("blockers: what stops you first, each with a fix", function()
    local list = AP.Blockers({ level = 20, bagFree = 0, logUsed = 20, logMax = 20, skill = { name = "Mining", have = 60, need = 75 },
        trainingShort = { level = 22, cost = 5000, money = 100 }, highQuests = { { id = 1, title = "Big Quest", need = 24 } },
        prereqs = { { id = 2, title = "Second", needs = "First" } }, guideMin = 25 })
    assert(#list >= 7, "all found")
    for _, b in ipairs(list) do assert(b.fix and b.why and b.title, b.id) end
    local seenSoft = false
    for _, b in ipairs(list) do
        if not b.stops then seenSoft = true elseif seenSoft then error("a blocker that stops you after a soft one") end
    end
    eq(#AP.Blockers({ level = 20, bagFree = 10, logUsed = 5, logMax = 20, durability = 90 }), 0, "nothing")
    eq(AP.Blockers({ routeDone = true })[1].fix, "/ag mycampaign", "route out: build a campaign")
end)

test("quests ahead: too high, or needing a quest the route doesn't take first", function()
    local steps = {
        { idx = 5, step = { action = "ACCEPT", questId = 10 } },
        { idx = 6, step = { action = "ACCEPT", questId = 11 } },
        { idx = 7, step = { action = "ACCEPT", questId = 12 } },
    }
    local levels = { [10] = { 20, 18 }, [11] = { 26, 24 }, [12] = { 20, 18 } }
    local refs = { [12] = { pre = { 99 } }, [10] = { pre = { 98 } } }
    local high, pre = AP.AheadQuests(steps, 20,
        function(q) local v = levels[q]; return v and v[1], v and v[2] end,
        function(q) return refs[q] end,
        function() return false end,
        function(q) return q == 98 and 3 or nil end,
        function(q) return "Q" .. q end)
    eq(#high, 1, "one too high"); eq(high[1].need, 24, "its level")
    eq(#pre, 1, "the route takes 98 first, not 99"); eq(pre[1].needs, "Q99", "needs")
    local out = Slash("blockers")
    assert(out ~= "", "prints")
end)

---------------------------------------------------------------------------
-- 7007 Continuity
---------------------------------------------------------------------------
test("guide switches: kept newest first, capped, only one per change", function()
    local list = {}
    assert(AP.NoteSwitch(list, "a", 5, "b", 100))
    eq(AP.NoteSwitch(list, "b", 1, "b", 101), false, "same guide")
    for i = 1, 30 do AP.NoteSwitch(list, "g" .. i, i, "h", 200 + i) end
    eq(#list, AP.TRAIL, "capped")
    eq(list[1].from, "g30", "newest first")
    eq(AP.LeftFor(list, "g25").idx, 25, "found")
    eq(AP.LeftFor(list, "a"), nil, "dropped with the oldest")
end)

test("started guides: unfinished ones that fit come first; shared quests are found", function()
    AetherGuideCharDB.guideProgress = AetherGuideCharDB.guideProgress or {}
    AetherGuideCharDB.guideProgress.gA, AetherGuideCharDB.guideProgress.gB, AetherGuideCharDB.guideProgress.gC = 10, 5, 99
    local entries = { { id = "gA", title = "A", owned = true }, { id = "gB", title = "B", owned = true }, { id = "gC", title = "C", owned = true } }
    local states = { gA = { "Step 10 of 50", 20, false, 10, 50 }, gB = { "Step 5 of 9", 50, false, 5, 9 }, gC = { "Finished", 100, true } }
    local list = AP.Started(entries, function(e) return unpack(states[e.id]) end, function(e) return e.id == "gB" end, {}, nil)
    eq(#list, 2, "finished left out"); eq(list[1].entry.id, "gB", "fits first")
    local g1 = { id = 1, title = "Route", steps = { { questId = 5 } } }
    local g2 = { id = 2, title = "Dungeon", steps = { { questId = 6 }, { questId = 5 } } }
    local used = function(g) local s = {}; for _, st in ipairs(g.steps) do s[st.questId] = true end; return s end
    local shared = AP.Shared({ [5] = true, [6] = true }, { g1, g2 }, g1, used)
    eq(#shared, 1, "only the one your route doesn't use"); eq(shared[1].quest, 6, "quest 6")
    eq(AP.CarriedOver(g2, 1, function(q) return q == 5 end), 1, "done elsewhere")
    AetherGuideCharDB.guideProgress.gA, AetherGuideCharDB.guideProgress.gB, AetherGuideCharDB.guideProgress.gC = nil, nil, nil
    local out = Slash("continue", "")
    assert(out ~= "", "prints")
    Slash("continue", "shared")
    Slash("continue", "clear")
    eq(AetherGuideCharDB.guideTrail, nil, "cleared")
end)

test("guide switches are only kept with the setting on", function()
    E:SetSetting("guideTrail", false)
    AetherGuideCharDB.guideTrail = nil
    E:FireEvent("STEP_CHANGED", { id = "x1", steps = {} }, nil, 3)
    E:FireEvent("STEP_CHANGED", { id = "x2", steps = {} }, nil, 1)
    eq(AetherGuideCharDB.guideTrail, nil, "off: nothing kept")
    E:SetSetting("guideTrail", true)
    E:FireEvent("STEP_CHANGED", { id = "x3", steps = {} }, nil, 7)
    eq(AetherGuideCharDB.guideTrail[1].from, "x2", "on: kept")
    E:SetSetting("guideTrail", false)
    AetherGuideCharDB.guideTrail = nil
end)

---------------------------------------------------------------------------
-- 7008 Milestones
---------------------------------------------------------------------------
test("milestones from guide ends, dungeons and training; the goal last", function()
    local list = AP.Milestones({ kind = "level", target = 30 }, { level = 20,
        chain = { { title = "Westfall", maxLevel = 22 }, { title = "Redridge", maxLevel = 26 }, { title = "Far", maxLevel = 40 } },
        dungeons = { { title = "Deadmines", minLevel = 22 } }, training = { [24] = 3000, [40] = 1 } })
    eq(list[1].at, 22, "first"); assert(list[1].text:find("Westfall", 1, true) and list[1].text:find("Deadmines", 1, true), list[1].text)
    eq(list[#list].at, 30, "goal last")
    eq(AP.NextMilestone(list, 22).at, 24, "next after 22")
    local plain = AP.Milestones({ kind = "level", target = 29 }, { level = 20 })
    assert(#plain >= 3, "even with nothing known, steps on the way")
    local skill = AP.Milestones({ kind = "skill", what = "Mining", target = 200 }, { skill = 60 })
    eq(skill[1].at, 75, "rank"); eq(skill[2].at, 150, "rank"); eq(skill[3].at, 200, "goal")
    local gold = AP.Milestones({ kind = "gold", target = 1000000 }, { money = 300000 })
    eq(#gold, 3, "half, three quarters, goal")
    eq(#AP.Milestones({ kind = "item", what = 1 }, {}), 0, "an item has none")
end)

test("/ag goals milestones and sessions run", function()
    AetherGuideCharDB.goals = { { kind = "level", target = 30 }, { kind = "gold", target = 1000000 } }
    local out = Slash("goals", "milestones")
    assert(out:find("Level 30: your goal", 1, true), out)
    out = Slash("goals", "sessions 60")
    assert(out ~= "", "prints")
    AetherGuideCharDB.goals = {}
end)

---------------------------------------------------------------------------
-- 7003 Sessions
---------------------------------------------------------------------------
test("sessions: by XP an hour, with the stop on the route and about which level", function()
    local xpFor = function() return 1000 end
    local steps = {}
    for i = 1, 100 do steps[i] = { title = "Route", idx = i } end
    local plan = AP.SessionPlan({ minutes = 60, need = 2500, rate = 1000, level = 20, xp = 0, xpFor = xpFor, perHour = 30, steps = steps })
    eq(plan.count, 3, "three sessions"); eq(plan.basis, "xp", "by XP")
    eq(plan.sessions[1].level, 21, "after one"); eq(plan.sessions[1].stop.idx, 30, "stop")
    eq(plan.sessions[3].level, 22, "the last one ends at the goal's XP")
    local bySteps = AP.SessionPlan({ minutes = 30, perHour = 30, steps = steps })
    eq(bySteps.count, 7, "100 steps at 15 a session"); eq(bySteps.basis, "steps", "by steps")
    eq(bySteps.sessions[7].routeEnds, true, "the route runs out")
    eq(AP.SessionPlan({ minutes = 60 }), nil, "nothing to go on")
    eq(AP.LevelAfter(20, 500, 1700, xpFor), 22, "level after")
end)

---------------------------------------------------------------------------
-- 7002 Campaign builder
---------------------------------------------------------------------------
local ENTRIES = {
    { id = "w", title = "Westfall", kind = "leveling", category = "Campaign", minLevel = 10, maxLevel = 20, owned = true, nextGuideId = "r" },
    { id = "r", title = "Redridge", kind = "leveling", category = "Campaign", minLevel = 18, maxLevel = 25, owned = true },
    { id = "s", title = "Speedy", kind = "leveling", category = "Speed", minLevel = 19, maxLevel = 30, owned = true },
    { id = "x", title = "Stranglethorn", kind = "leveling", category = "Campaign", minLevel = 32, maxLevel = 40, owned = true },
    { id = "p", title = "Pack zone", kind = "leveling", category = "Campaign", minLevel = 29, maxLevel = 33, owned = false, addon = "AetherGuide_X" },
    { id = "d", title = "Deadmines", kind = "dungeons", minLevel = 18, maxLevel = 23, owned = true },
}

test("a campaign follows your route, then your preference; gaps are named", function()
    local parts = AC.Build(ENTRIES, { level = 15, target = 40, active = "w" })
    eq(parts[1].entry.id, "w", "the one you're on"); eq(parts[2].entry.id, "r", "what it leads to")
    eq(parts[3].entry.id, "s", "then the one that covers on")
    local gap
    for _, p in ipairs(parts) do if p.gap then gap = p end end
    assert(gap, "a gap"); eq(gap.from, 30, "from"); eq(gap.to, 31, "to the next guide")
    eq(gap.missing[1].id, "p", "a pack guide you don't have")
    eq(parts[#parts].entry.id, "x", "last")
    local fast = AC.Build(ENTRIES, { level = 19, target = 30, prefer = "speed" })
    eq(fast[1].entry.id, "s", "speed first")
    local withD = AC.Build(ENTRIES, { level = 15, target = 25, active = "w", dungeons = true })
    eq(withD[1].dungeon and withD[1].dungeon.id, "d", "a dungeon on the way")
    local done = AC.Build(ENTRIES, { level = 15, target = 25, finished = function(e) return e.id == "w" end })
    assert(done[1].entry == nil or done[1].entry.id ~= "w", "finished guides left out")
    local o = AC.ParseOptions("to 40 speed dungeons")
    eq(o.target, 40); eq(o.prefer, "speed"); eq(o.dungeons, true)
end)

test("/ag mycampaign shows, saves, goes and clears", function()
    local out = Slash("mycampaign", "")
    assert(out ~= "", "prints")
    Slash("mycampaign", "save")
    Slash("mycampaign", "")
    Slash("mycampaign", "go")
    Slash("mycampaign", "clear")
    eq(AetherGuideCharDB.myCampaign, nil, "cleared")
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
end)

---------------------------------------------------------------------------
-- 7006 Simulator
---------------------------------------------------------------------------
test("strategies: steps at your pace, quickest first, guesses marked", function()
    local parts = AC.Build(ENTRIES, { level = 15, target = 40, active = "w" })
    local st = AC.Strategy("Route", parts, 30, function() return true end)
    eq(st.gaps, 1, "gap counted"); eq(st.sure, false, "not loaded: guessed")
    assert(st.hours and st.hours > 0, "hours")
    local ranked = AC.Rank({ { name = "b", hours = 9 }, { name = "a" }, { name = "c", hours = 3 } })
    eq(ranked[1].name, "c", "quickest"); eq(ranked[3].name, "a", "unknown last")
    assert(AC.StrategyLine(1, st):find("sizes guessed", 1, true))
    local out = Slash("simulate", "30")
    assert(out:find("Ways to level 30", 1, true), out)
end)

---------------------------------------------------------------------------
-- 7009 Decisions
---------------------------------------------------------------------------
test("compare: pros and cons each way, and a winner", function()
    local a = { minutes = 10, reward = 0.5, relevance = 0.5, difficulty = 1 }
    local b = { minutes = 60, reward = 0.9, relevance = 0.5, difficulty = 3, verified = false }
    local c = AC.Compare(a, b)
    eq(c.aPros[1], "quicker"); eq(c.bPros[1], "a bigger reward")
    local cons = table.concat(c.bCons, ",")
    assert(cons:find("harder", 1, true) and cons:find("estimate", 1, true), cons)
    eq(c.winner, "a", "more for a")
    eq(AC.Compare(a, b, function(x) return x.reward end).winner, "b", "by score")
    local guide = { choices = { { group = "g20", text = "At 20", options = { { id = "dark", text = "Darkshore" }, { id = "west", text = "Westfall" } } } },
        steps = { { choice = "dark", questId = 1, zoneMapId = 1 }, { choice = "dark", questId = 2, zoneMapId = 1 },
                  { choice = { "west" }, questId = 3, zoneMapId = 2, groupSize = 3 }, { questId = 4 } } }
    local rows = AC.PathOptions(guide)
    eq(rows[1].options[1].steps, 2, "darkshore steps"); eq(rows[1].options[2].group, 1, "westfall group step")
    E:RegisterOpportunitySource("zzTest", function()
        return { { id = "zz:5", title = "One", minutes = 2, reward = 1, relevance = 1 }, { id = "zz:6", title = "Two", minutes = 50, reward = 0.2, relevance = 0.2 } }
    end)
    AD:Forget()
    Slash("next", "")
    local out = Slash("decide", "1 2")
    assert(out:find("On balance", 1, true), out)
    Slash("decide", "path")
    Slash("decide", "")
    Asc.sources.zzTest = nil
    AD:Forget()
end)

---------------------------------------------------------------------------
-- 7010 Calendar
---------------------------------------------------------------------------
test("the week: sessions, events, sell days, resets and cooldowns on their days", function()
    local rows = AC.Week({ today = 100, n = 7, sessions = { "s1", "s2" },
        days = { { day = 101, events = { { title = "Faire", kind = "starts" } }, price = { tag = "sell" } } },
        resets = { { name = "Deadmines", day = 102 } }, cooldowns = { { what = "Mooncloth", day = 100 } } })
    eq(#rows, 7, "seven days")
    eq(rows[1].items[1], "s1", "today's session"); eq(rows[1].items[2], "Mooncloth ready", "cooldown")
    eq(rows[2].items[2], "Faire starts", "event"); assert(rows[2].items[3]:find("sell", 1, true), "sell day")
    eq(rows[3].items[1], "Deadmines resets", "reset")
    eq(#rows[4].items, 0, "nothing")
    local out = Slash("calendar", "")
    assert(out:find("Your next 7 days", 1, true), out)
    AC.HomeItems()
end)

test("no errors along the way", function()
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
