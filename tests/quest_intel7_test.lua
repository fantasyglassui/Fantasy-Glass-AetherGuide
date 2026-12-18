-- 7.0 phase 02, advanced questing intelligence: the quest graph, conflicts,
-- the quest log plan, reputation impact, the XP forecast, reward chains,
-- heatmaps, zone routes, failure recovery and the quest knowledge center.
-- Run from the repo root: lua5.1 tests/quest_intel7_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local realPrint = print
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; realPrint("  ok   " .. name)
    else failed = failed + 1; realPrint("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function Capture(fn, ...)
    local out = {}
    local oldPrint = print
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end; out[#out + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn, ...)
    print = oldPrint
    assert(ok, err)
    return table.concat(out, "\n")
end
realPrint("AetherGuide 7.0: advanced questing intelligence")

---------------------------------------------------------------------------
-- 7011 quest graph
---------------------------------------------------------------------------
local QG = E.QuestGraph
local graphLinks = {
    pre = { [3] = { 1, 2 }, [4] = { 3 }, [5] = { 3 }, [2] = { 9 } },
    any = { [3] = 1 },
    excl = { [4] = { 5 }, [5] = { 4 } },
}
local function opensOf(q)
    local out = {}
    for c, list in pairs(graphLinks.pre) do for _, p in ipairs(list) do if p == q then out[#out + 1] = c end end end
    table.sort(out)
    return out
end
local look = { pre = function(q) return graphLinks.pre[q] or {} end, opens = opensOf,
    any = function(q) return graphLinks.any[q] end, excl = function(q) return graphLinks.excl[q] or {} end }

test("the graph follows every branch back and on", function()
    local g = QG.Build(3, look)
    eq(g.byId[3].depth, 0, "centre")
    eq(g.byId[1].depth, -1, "needed first"); eq(g.byId[2].depth, -1, "needed first too")
    eq(g.byId[9].depth, -2, "two back")
    eq(g.byId[4].depth, 1, "opened"); eq(g.byId[5].depth, 1, "branch")
    eq(#g.edges, 5, "links: 1>3, 2>3, 9>2, 3>4, 3>5")
    eq(g.byId[3].opens, 2, "it branches")
    eq(QG.NeedText(g.byId[3]), "needs any 1 of 2 quests first", "any-of")
    eq(#g.byId[4].excl, 1, "rules out")
    local cols = QG.Columns(g)
    eq(#cols, 4, "four columns"); eq(cols[1].depth, -2, "leftmost is furthest back")
    local small = QG.Build(3, look, 1, 1, 3)
    eq(small.cut, true, "capped"); eq(#small.nodes, 3, "at most 3")
    eq(QG.Build(nil, look), nil, "no quest")
end)

test("the guides' pickups give links both ways", function()
    local links = QG.PickupLinks({ [20] = { { pre = { 10, 11 }, preNeed = 1, excl = { 21 } } } })
    eq(links.any[20], 1, "any one"); eq(links.opens[10][1], 20, "10 opens 20")
    eq(links.excl[21][1], 20, "ruling out goes both ways")
end)

---------------------------------------------------------------------------
-- 7012 conflicts
---------------------------------------------------------------------------
local QX = E.QuestConflicts
test("conflicts: rules out, either-or, escorts, timers, lost standing", function()
    local list = QX.Find({
        log = { 1, 7, 8 }, ahead = { { quest = 2, idx = 10 }, { quest = 3, idx = 12 }, { quest = 4, idx = 20 } },
        rulesOut = function(q) return ({ [1] = { 2 }, [2] = { 1 }, [3] = { 4 }, [4] = { 3 } })[q] or {} end,
        escort = function(q) return q == 7 or q == 8 end,
        timed = { 1 },
        losses = function(q) return q == 3 and { { name = "Bloodsail", amount = -25 } } or {} end,
    })
    local kinds = {}
    for _, c in ipairs(list) do kinds[c.kind] = (kinds[c.kind] or 0) + 1 end
    eq(kinds.rulesOut, 1, "log quest rules out a pickup ahead")
    eq(kinds.eitherOr, 1, "two pickups ahead rule each other out")
    eq(kinds.escorts, 1, "two escorts"); eq(kinds.timedEscort, 2, "timer with each escort")
    eq(kinds.repLoss, 1, "lost standing")
    for _, c in ipairs(list) do assert(QX.Text(c, function(q) return "Q" .. q end), c.kind) end
    eq(#QX.Find({ log = {}, ahead = {}, rulesOut = function() return {} end, escort = function() return false end }), 0, "none")
end)

---------------------------------------------------------------------------
-- 7013 log plan
---------------------------------------------------------------------------
local LP = E.QuestLogPlan
test("keep scores: ready and soon first, grey and off-route last", function()
    local ready = LP.Score({ complete = true, turnInIn = 2 })
    local grey = LP.Score({ grey = true, onRoute = false })
    local failedScore, why = LP.Score({ failed = true, complete = true })
    assert(ready > 0 and grey < 0, "scores")
    eq(failedScore, -10, "failed goes first"); assert(why[1]:find("failed"))
    local drop = LP.DropFirst({ { score = 5, complete = true }, { score = -3, id = "g" }, { score = 1, id = "b" } }, 1)
    eq(drop[1].id, "g", "lowest score first"); eq(#drop, 1, "as many as short")
    eq(#LP.DropFirst({ { score = -9, complete = true } }, 2), 0, "never one ready to hand in")
end)

test("the peak: pickups ahead against the log's size", function()
    local guide = { id = "g", steps = {
        { action = "ACCEPT", questId = 1 }, { action = "ACCEPT", questId = 2 }, { action = "TURNIN", questId = 1 },
        { action = "ACCEPT", questId = 3 }, { action = "ACCEPT", questId = 4 } } }
    local lk = { applies = function() return true end, done = function() return false end, closed = function() return false end }
    local p = LP.Peak(guide, 1, { [9] = true }, 1, 3, lk)
    eq(p.peak, 4, "1 + 2 pickups - 1 hand-in + 2 pickups"); eq(p.short, 1, "one short"); eq(p.at, 5, "at the last pickup")
    eq(LP.Peak(guide, 1, {}, 0, 20, lk).short, 0, "fits")
end)

---------------------------------------------------------------------------
-- 7014 reputation impact
---------------------------------------------------------------------------
local QRp = E.QuestRep
test("reputation: share of the way, reaching, losses, sums", function()
    local im = QRp.Impact(250, { standing = 5, current = 2300, maximum = 6000 })
    eq(im.left, 3700, "to go"); eq(im.reaches, false)
    eq(QRp.Impact(500, { standing = 5, current = 5800, maximum = 6000 }).reaches, true, "reaches Honored")
    eq(QRp.Impact(-25, { standing = 4, current = 100, maximum = 3000 }).loss, true, "a loss")
    eq(QRp.Impact(10, { standing = 8, current = 0, maximum = 1000 }).capped, true, "Exalted")
    local t = QRp.Text("Darnassus", 250, { standing = 5, current = 2300, maximum = 6000 }, true)
    assert(t:find("Darnassus %+250") and t:find("7%%") and t:find("Honored"), t)
    local sums = QRp.Sum({ { name = "A", amount = 10 }, { name = "B", amount = 50 }, { name = "A", amount = 5 } })
    eq(sums[1].name, "B", "biggest first"); eq(sums[2].amount, 15, "summed"); eq(sums[2].quests, 2)
end)

test("learned losses are kept as negative amounts", function()
    AetherGuideDB.questLearn = {}
    E.QuestLearn:TurnedIn(77, 100)
    assert(E.QuestLearn:Gain("Your Bloodsail Buccaneers reputation has decreased by 25.", 101))
    eq(AetherGuideDB.questLearn[77].rep["Bloodsail Buccaneers"], -25, "loss")
    eq(#QX.Losses(77), 1, "the conflict detector sees it")
    AetherGuideDB.questLearn = {}
end)

---------------------------------------------------------------------------
-- 7015 XP forecast
---------------------------------------------------------------------------
local QXP = E.QuestXP
test("XP: the game's rule for low quests, learned and estimated", function()
    eq(QXP.Factor(5), 1); eq(QXP.Factor(6), 0.8); eq(QXP.Factor(9), 0.2); eq(QXP.Factor(15), 0.1)
    local levels = { [1] = 10, [2] = 11, [3] = 9, [4] = 10, [5] = 30 }
    local levelOf = function(q) return levels[q] end
    local data = { [1] = { xp = 800, level = 10 }, [2] = { xp = 900, level = 11 }, [3] = { xp = 700, level = 9 } }
    local xp, how = QXP.Estimate(1, 16, data, levelOf)
    eq(how, "learned"); eq(xp, 640, "80% at 6 levels over")
    xp, how = QXP.Estimate(4, 10, data, levelOf)
    eq(how, "estimate"); eq(xp, 800, "the middle of the quests near its level")
    eq(QXP.Estimate(5, 30, data, levelOf), nil, "nothing near level 30")
    local f = QXP.Forecast({ 1, 2, 5 }, { level = 10, xp = 0, max = 1000 },
        function(q, l) return QXP.Estimate(q, l, data, levelOf) end, function() return 1500 end)
    eq(f.learned, 2); eq(f.unknown, 1); eq(f.total, 1700); eq(f.level, 11, "levelled"); eq(f.xp, 700, "carried over")
end)

---------------------------------------------------------------------------
-- 7016 reward chains
---------------------------------------------------------------------------
local RC = E.QuestRewardChains
test("reward chains: the shortest way to an upgrade or a hub", function()
    local opens = function(q) return ({ [1] = { 2 }, [2] = { 3 }, [3] = { 4 }, [10] = { 11, 12, 13 } })[q] or {} end
    local judge = function(q) if q == 3 then return { gain = 0.2, text = "Sword", exact = false } end end
    local done = function(q) return q == 1 end
    local list = RC.Find({ 1, 10 }, opens, judge, done)
    local gear, hub
    for _, r in ipairs(list) do if r.kind == "gear" then gear = r elseif r.kind == "unlock" then hub = r end end
    eq(gear.target, 3); eq(gear.left, 2, "quest 1 is done: 2 left"); eq(#gear.path, 3, "1 > 2 > 3")
    eq(hub, nil, "a start isn't its own hub")
    list = RC.Find({ 9 }, function(q) return q == 9 and { 10 } or opens(q) end, judge, done)
    eq(list[1].kind, "unlock"); eq(list[1].unlocks, 3)
    assert(RC.RowText(gear):find("Sword"))
end)

---------------------------------------------------------------------------
-- 7017 heatmap
---------------------------------------------------------------------------
local QH = E.QuestHeat
test("heatmap: squares count each quest once, hottest first", function()
    local cells, top = QH.Bin({ { quest = 1, x = 51, y = 51 }, { quest = 1, x = 52, y = 52 }, { quest = 2, x = 50.5, y = 52 },
        { quest = 3, x = 10, y = 10, weight = 0.5 }, { quest = 4, x = 101, y = 5 } }, 16)
    eq(#cells, 2, "two squares, the bad point left out")
    eq(cells[1].heat, 2, "two quests"); eq(#cells[1].quests, 2)
    eq(top, 2); eq(cells[2].heat, 0.5, "a quest ahead counts less")
    eq(E.mapLayers and #E.mapLayers >= 1, true, "a world map layer")
end)

test("objective marks (10.0): at the middle of their objectives, small, off by default", function()
    local cells = QH.Bin({ { quest = 1, x = 50.2, y = 50.4 }, { quest = 2, x = 52.6, y = 52.0 } }, 16)
    eq(#cells, 1, "one mark")
    assert(math.abs(cells[1].mx - 51.4) < 0.01 and math.abs(cells[1].my - 51.2) < 0.01, "at the middle of the points, not the square's")
    eq(QH.Mode(), "off", "off by default")
    eq(E.CHOICE_SETTINGS.questHeatmap.key, "questObjectiveMarks", "the old yes/no setting carries over")
    eq(E.CHOICE_SETTINGS.questHeatmap[true], "all", "on becomes all my quests")
    -- Drawn: small round marks that keep their size on screen.
    local QC = E.QuestCombos
    local places0, active0 = QC.Places, E.GetActiveStep
    QC.Places = function(_, q)
        if q == 7 then return { { m = 1429, x = 20, y = 20 }, { m = 1429, x = 21, y = 21 } } end
        return { { m = 1429, x = 80, y = 80 } }
    end
    E.GetActiveStep = function() return { action = "COMPLETE", questId = 7 }, 1 end
    local parent = CreateFrame("Frame")
    E:SetSetting("questObjectiveMarks", "current")
    QH.cache = nil
    QH.Show(parent, 1429, 1000, 1000)
    local shown = {}
    for _, m in ipairs(QH.marks) do if m.shown then shown[#shown + 1] = m end end
    eq(#shown, 1, "only the current step's quest")
    assert(shown[1].markSize >= QH.SIZE_MIN and shown[1].markSize <= QH.SIZE_MAX, "small: " .. tostring(shown[1].markSize))
    eq(shown[1].cell.quests[1], 7, "its quest")
    E:SetSetting("questObjectiveMarks", "off")
    QH.Hide()
    QC.Places, E.GetActiveStep = places0, active0
    QH.cache = nil
end)

---------------------------------------------------------------------------
-- 7018 zone route
---------------------------------------------------------------------------
local ZR = E.ZoneRoute
test("zone route: nearest first, prerequisites first, shorter after moving", function()
    local stops = {
        { key = "a", x = 10, y = 10, after = {} }, { key = "b", x = 90, y = 10, after = {} },
        { key = "c", x = 11, y = 11, after = { "b" } }, { key = "d", x = 50, y = 10, after = {} } }
    local order = ZR.Order(stops, { x = 0, y = 0 })
    assert(ZR.Valid(order), "c after b")
    local pos = {}
    for i, s in ipairs(order) do pos[s.key] = i end
    assert(pos.b < pos.c, "prerequisite first")
    local nn = ZR.Order(stops, { x = 0, y = 0 }, nil, { passes = 0 })
    eq(nn[1].key, "a", "nearest first")
    assert(ZR.Length(order, { x = 0, y = 0 }) <= ZR.Length(nn, { x = 0, y = 0 }), "moving stops never makes it longer")
    eq(ZR.Valid({ stops[3], stops[2] }), false, "c before b")
end)

test("zone route: from the Explorer guide's steps", function()
    local steps = {
        { action = "ACCEPT", questId = 1, zoneMapId = 5, x = 10, y = 10 },
        { action = "COMPLETE", questId = 1, zoneMapId = 5, x = 50, y = 50 },
        { action = "TURNIN", questId = 1, zoneMapId = 5, x = 10, y = 11 },
        { action = "ACCEPT", questId = 2, zoneMapId = 5, x = 10, y = 12 },
        { action = "ACCEPT", questId = 3, zoneMapId = 5, x = 20, y = 12 },
        { action = "ACCEPT", questId = 4, zoneMapId = 6, x = 20, y = 12 },
    }
    local lk = { done = function(q) return q == 3 end, onQuest = function() return false end, complete = function() return false end,
        applies = function() return true end, pre = function(q) return q == 2 and { 1 } or {} end,
        canTake = function(q, planned) if q == 2 then return planned[1] == true end return true end }
    local stops = ZR.FromSteps(steps, 5, lk)
    local kinds, acc2 = {}, nil
    for _, s in ipairs(stops) do
        kinds[s.kind .. s.quest] = true
        if s.kind == "accept" and s.quest == 2 then acc2 = s end
    end
    assert(kinds.accept1 and kinds.do1 and kinds.turnin1 and kinds.accept2, "the plan")
    assert(not kinds.accept3, "done left out"); assert(not kinds.accept4, "other map left out")
    eq(#acc2.after, 1, "quest 2 after quest 1's hand-in")
    local order = ZR.Order(stops, nil)
    assert(ZR.Valid(order), "a valid order")
end)

---------------------------------------------------------------------------
-- 7019 failure recovery
---------------------------------------------------------------------------
local QFl = E.QuestFailure
test("failure: what to say and only once", function()
    local lines = QFl.Lines({ title = "Escort", kind = "escort", giver = { name = "Bob", mapName = "Elwynn", x = 40, y = 50 }, routeStep = 12 })
    local text = table.concat(lines, "\n")
    assert(text:find("didn't make it") and text:find("Bob in Elwynn %(40, 50%)") and text:find("step 12"), text)
    assert(table.concat(QFl.Lines({ title = "T", kind = "timed" }), "\n"):find("timer starts again"))
    local told = {}
    local new = QFl.New({ 5, 6 }, told)
    eq(#new, 2); told[5], told[6] = true, true
    eq(#QFl.New({ 5 }, told), 0, "said once"); eq(told[6], nil, "6 isn't failed any more")
end)

---------------------------------------------------------------------------
-- 7020 knowledge center and the shared plug-in points
---------------------------------------------------------------------------
local QK = E.QuestKnowledge
test("quest search: an id, an exact name, then the rest", function()
    local names = { [10] = "The Fargodeep Mine", [11] = "Fargodeep", [12] = "Into the Mine" }
    local r = QK.Match(names, "fargodeep", 5)
    eq(r[1].id, 11, "exact first"); eq(r[2].id, 10, "starts with")
    eq(QK.Match(names, "12", 5)[1].id, 12, "by id")
    eq(#QK.Match(names, "", 5), 0)
    eq(#QK.Match(names, "mine", 1), 1, "limit")
end)

test("the quest provider and the opportunity sources are registered", function()
    local kinds = E:KnowledgeKinds()
    local has = false
    for _, k in ipairs(kinds) do if k == "quest" then has = true end end
    assert(has, "quest provider")
    for _, id in ipairs({ "questRadar", "questLogRoom", "questRewardChains", "zoneCompletion", "questFailed" }) do
        assert(E.Ascension.sources[id], id)
    end
    local list = E:Opportunities({})
    assert(type(list) == "table")
    E.questNames = E.questNames or {}
    E.questNames[90001] = "A Test Quest of Phase Two"
    local hits = E:KnowledgeSearch("a test quest of phase", 5, { quest = true })
    eq(hits[1] and hits[1].id, 90001, "found by name")
    assert(#E:KnowledgeInspect("quest", 90001) >= 2, "inspect lines")
end)

test("every new command runs", function()
    E.questNames[90002] = "Second Test Quest"
    -- The graph goes in the chain window when there is one.
    Capture(E.slashCommands.chain.fn, "graph 90001")
    local panel = E.QuestChains.EnsurePanel()
    if panel then eq(panel.mode, "graph", "the chain window shows the graph") end
    local runs = {
        { "chain", "graph chat 90001" }, { "clashes", "" }, { "tidy", "plan" },
        { "questrep", "" }, { "questrep", "90001" }, { "xprate", "next" }, { "xprate", "next 20" },
        { "questrewards", "chains" }, { "combos", "heat" }, { "combos", "heat on" }, { "combos", "heat off" },
        { "mastery", "route" }, { "recover", "failed" }, { "recover", "failed 1" }, { "quest", "90001" },
        { "quest", "" }, { "quest", "no such quest at all" },
    }
    for _, r in ipairs(runs) do
        local cmd = E.slashCommands[r[1]]
        assert(cmd, r[1])
        local out = Capture(cmd.fn, r[2])
        assert(out ~= "", "/ag " .. r[1] .. " " .. r[2] .. " says something")
    end
end)

test("the step lines don't break on any step", function()
    local steps = { { action = "ACCEPT", questId = 90001 }, { action = "TURNIN", questId = 90001 },
        { action = "COMPLETE", questId = 90001, zoneMapId = 1429, x = 40, y = 40 }, {} }
    for _, id in ipairs({ "questConflicts", "questRep", "questFailed" }) do
        local found
        for _, nl in ipairs(E.noteProviders or {}) do if nl.id == id then found = nl end end
        if found then
            for _, s in ipairs(steps) do
                local ok, err = pcall(found.fn, s, E:GetActiveGuide(), 1)
                assert(ok, id .. ": " .. tostring(err))
            end
        end
    end
    if E.RefreshWorldMapPins then assert(pcall(E.RefreshWorldMapPins, E)) end
end)

realPrint(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
