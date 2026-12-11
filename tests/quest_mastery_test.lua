-- 8.1 phase 04, advanced quest completion help: the objective inspector
-- (8031), escort preparation (8032), timed quests (8033), quest items
-- (8034), group readiness (8035), elite alternatives (8036), chain
-- completion (8037), either-or choices (8038), progress prediction (8039)
-- and missed content (8040).
-- Run from the repo root: lua5.1 tests/quest_mastery_test.lua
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
local function has(text, part, m) if not tostring(text):find(part, 1, true) then error((m or "") .. ": no '" .. part .. "' in: " .. tostring(text), 2) end end
local function Capture(fn, ...)
    local out = {}
    local oldPrint = print
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end; out[#out + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn, ...)
    print = oldPrint
    assert(ok, err)
    return table.concat(out, "\n")
end
realPrint("AetherGuide 8.1: advanced quest completion help")

C_QuestLog.GetTitleForQuestID = function(q) return E.questNames[q] end
local QM = E.QuestMastery
assert(QM and QM.Explain and QM.EscortLines and QM.FindChoices, "loaded")

-- Test data: the documented facts and a few NPCs.
E.questNames[91001] = "Kobold Trouble"
E.questNames[91002] = "Kobold Trouble Two"
E.questNames[91003] = "Kobold Trouble Three"
E.questNames[91004] = "The Left Path"
E.questNames[91005] = "The Right Path"
E.questNames[91006] = "Word in the Village"
E.questNames[91007] = "Items of Power"
E.questNames[91008] = "Walk Me Home"
E.GuidanceData = { zoneLevels = {}, escorts = { [91008] = true } }
E.QuestFactsData = {
    questFacts = {
        [91001] = { k = { 9001 }, i = { 5001 }, s = 5003, n = { 5002 }, nx = 91002, e = { 9002 } },
        [91002] = { o = { 7001 }, t = { "Scout the camp", 1429, 40, 50 }, nx = 91003 },
        [91003] = { r = { 72, 3000 } },
        [91004] = { x = { 91005 } },
        [91006] = { bc = 91004 },
        [91007] = {},
    },
    questItems = {
        [5001] = { "Kobold Candle", { 9001, 9003 }, { 7001 }, { 9004 }, {} },
        [5002] = { "Old Map", {}, {}, {}, {} },
    },
    questObjects = { [7001] = { "Candle Crate", 1429, 41, 51, 3 } },
    escortPaths = { [91008] = { 9005, 1429, { 10, 10, 10, 20, 20, 20 } } },
    escortFoes = { [91008] = { 9001 } },
}
E.ReferenceWorld.npcs = E.ReferenceWorld.npcs or {}
local npcs = E.ReferenceWorld.npcs
npcs[9001] = { name = "Kobold Miner", minLevel = 5, maxLevel = 7, elite = false, spawns = "1429,30,30;1429,31,31;1430,5,5" }
npcs[9002] = { name = "Kobold Boss", minLevel = 9, maxLevel = 9, elite = true, spawns = "1429,60,60" }
npcs[9003] = { name = "Far Kobold", minLevel = 6, maxLevel = 6, spawns = "1430,50,50" }
npcs[9004] = { name = "Candle Seller", minLevel = 20, spawns = "1430,10,10" }
npcs[9005] = { name = "Lost Farmer", minLevel = 10, spawns = "1429,10,10" }

---------------------------------------------------------------------------
-- 8031 objective inspector
---------------------------------------------------------------------------
local function FakeLook(over)
    local look = {
        facts = function(q) return E.QuestFactsData.questFacts[q] end,
        npc = function(id) return npcs[id] end,
        itemName = function(i) local r = E.QuestFactsData.questItems[i]; return r and r[1] or ("item " .. i) end,
        object = function(id) local r = E.QuestFactsData.questObjects[id]; return r and { name = r[1], map = r[2], x = r[3], y = r[4], spots = r[5] } end,
        faction = function() return "Stormwind" end, spell = function() return "A Spell" end,
        level = 6, map = 1429, ref = function(q) return q == 91002 and { level = 5, pre = { 91001 } } or nil end,
        questLevel = function(q) return q == 91001 and 9 or 6 end,
        done = function(q) return q == 91001 end, onQuest = function() return false end,
        log = function() return {} end,
        ender = function() return { name = "Marshal", map = 1429, x = 50, y = 50 } end,
    }
    for k, v in pairs(over or {}) do look[k] = v end
    return look
end

local function Flat(sections)
    local t = {}
    for _, s in ipairs(sections) do t[#t + 1] = s.head; for _, l in ipairs(s.lines) do t[#t + 1] = l end end
    return table.concat(t, "\n")
end

test("explain: needs, each objective and the hand-in", function()
    local text = Flat(QM.Explain(91001, FakeLook()))
    has(text, "Quest level 9, 3 levels above you", "level gap")
    has(text, "hands you item 5003", "item given at the start")
    has(text, "Bring Old Map", "item it needs besides")
    has(text, "Kill Kobold Miner (level 5-7)", "kill line")
    has(text, "Elwynn Forest (30, 30) and 2 more spots", "spawn on your map first, with the rest counted")
    has(text, "Collect Kobold Candle", "collect line")
    has(text, "Hand it in to Marshal", "hand-in")
    local two = Flat(QM.Explain(91002, FakeLook()))
    has(two, "Needs Kobold Trouble done first (done)", "prerequisite with its state")
    has(two, "Use Candle Crate", "object"); has(two, "Go there: Scout the camp", "place to reach")
    has(Flat(QM.Explain(91003, FakeLook())), "Reach Friendly with Stormwind", "standing")
    has(Flat(QM.Explain(91007, FakeLook({ ender = function() return nil end }))), "likely a delivery", "nothing documented")
    local logged = Flat(QM.Explain(91001, FakeLook({ log = function() return { { text = "Kobold Miner slain: 3/8", done = false } } end })))
    has(logged, "In your quest log:", "the log's own objectives"); has(logged, "3/8", "progress")
    eq(#QM.Explain(nil, FakeLook()), 0, "no quest")
end)

---------------------------------------------------------------------------
-- 8034 quest items
---------------------------------------------------------------------------
test("item sources: vendors, then objects, then creatures nearest first", function()
    local look = FakeLook({ item = function(i) return E.QuestFactsData.questItems[i] end })
    local yards = function(m, x) return m == 1429 and x * 10 or nil end
    local src = QM.Sources(5001, look, yards)
    eq(#src, 4, "four sources")
    eq(src[1].kind, "vendor", "vendor first"); eq(src[2].kind, "object", "then the object")
    eq(src[3].name, "Kobold Miner", "the creature on your map first"); eq(src[4].name, "Far Kobold", "then the far one")
    has(QM.SourceText(src[3]), "Dropped by Kobold Miner (level 5-7)", "text")
    has(QM.SourceText(src[3]), "300 yards away", "distance")
    eq(#QM.Sources(5002, look, yards), 0, "no documented source")
    eq(#QM.Sources(424242, look, yards), 0, "unknown item")
    local need = QM.NeededItems(E.QuestFactsData.questFacts[91001])
    eq(#need, 2, "objective item and the one it needs besides")
end)

---------------------------------------------------------------------------
-- 8039 progress prediction
---------------------------------------------------------------------------
test("progress: percent done, pace after a little progress, breaks left out", function()
    local objs = { { have = 4, need = 10 }, { done = true } }
    local p = QM.Predict(objs, nil, 60)
    eq(p.pct, 45, "5 of 11"); eq(p.left, 6, "six to go"); eq(p.paced, nil, "no pace yet"); eq(p.seconds, nil, "no time")
    local paced = QM.Predict(objs, { units = 4, secs = 120 }, 60)
    eq(paced.seconds, 6 * 30 + 60, "30 s a unit, plus the trip"); assert(paced.conf < 0.8, "an estimate, not verified")
    local doneP = QM.Predict({ { have = 10, need = 10 } }, nil, 90)
    eq(doneP.pct, 100, "done"); eq(doneP.seconds, 90, "just the trip")
    eq(QM.Predict({}, nil, nil).pct, 100, "no objectives")

    local pace = {}
    QM.NotePace(pace, 1, 0, 0)
    QM.NotePace(pace, 1, 2, 60)
    eq(pace[1].units, 2, "two units"); eq(pace[1].secs, 60, "in a minute")
    QM.NotePace(pace, 1, 3, 60 + QM.PACE_GAP + 1)
    eq(pace[1].units, 2, "a break isn't counted"); eq(pace[1].sum, 3, "but the count moves on")
    QM.NotePace(pace, 1, 0, 2000)
    eq(pace[1].units, 0, "taken again: starts over")
    for q = 2, QM.PACE_CAP + 5 do QM.NotePace(pace, q, 0, q) end
    local n = 0
    for _ in pairs(pace) do n = n + 1 end
    eq(n, QM.PACE_CAP, "capped")
    local text = QM.ProgressText(91001, paced)
    has(text, "45% done"); has(text, "estimate")
end)

---------------------------------------------------------------------------
-- 8033 timed quests
---------------------------------------------------------------------------
test("timed: enough, tight, unlikely, unknown", function()
    eq(QM.Feasibility(600, 300), "likely", "plenty")
    eq(QM.Feasibility(330, 300), "tight", "just")
    eq(QM.Feasibility(200, 300), "unlikely", "not in time")
    eq(QM.Feasibility(200, nil), "unknown", "no estimate")
    local text = QM.TimedText({ id = 91001, left = 200, need = 300, what = "both", verdict = "unlikely" })
    has(text, "Kobold Trouble"); has(text, "estimate"); has(text, "unlikely")
    -- In the game: the timer from the quest log.
    GetQuestTimers = function() return 125 end
    GetQuestIndexForTimer = function() return 1 end
    local oldTitle = GetQuestLogTitle
    GetQuestLogTitle = function() return "Kobold Trouble", 9, 0, false, false, 0, nil, 91001 end
    local t = QM.Timers()
    eq(#t, 1, "one timer"); eq(t[1].id, 91001, "its quest"); eq(t[1].left, 125, "seconds left")
    local out = Capture(QM.SayTimed, QM)
    has(out, "Kobold Trouble: 2", "says it with the time left")
    GetQuestTimers = function() end
    eq(#QM.Timers(), 0, "none running")
    has(Capture(QM.SayTimed, QM), "No quest in your log has a timer")
    GetQuestLogTitle = oldTitle
end)

---------------------------------------------------------------------------
-- 8035 group readiness, 8036 elite alternatives
---------------------------------------------------------------------------
local hardLook = { facts = function(q) return E.QuestFactsData.questFacts[q] end, questLevel = function(q) return q == 91001 and 9 or 6 end,
    level = 6, risk = function() return nil end, suggested = function(q) return q == 91001 and 3 or nil end,
    routeGroup = function() return nil end, npcName = function(id) return npcs[id] and npcs[id].name or "?" end }

test("hardness: elites, group size and level", function()
    local h = QM.Hardness(91001, hardLook)
    eq(h.hard, true, "hard"); eq(h.groupish, true, "needs help"); eq(h.group, 3, "three players")
    has(table.concat(h.why, "; "), "Kobold Boss", "the elite named")
    has(table.concat(h.why, "; "), "3 levels above you", "level")
    eq(QM.ComeBackAt(h), 12, "a few levels above the quest")
    local easy = QM.Hardness(91003, hardLook)
    eq(easy.hard, false, "nothing hard"); eq(QM.ComeBackAt(easy), nil, "no level to wait for")
end)

test("group readiness: short, low, offline, away, without the quest", function()
    local r = QM.GroupReadiness({ need = 3, level = 9, you = { level = 9 }, members = {
        { name = "Ann", level = 5, online = true, sameZone = true, hasQuest = false },
        { name = "Bo", level = 9, online = false },
        { name = "Cy", level = 9, online = true, sameZone = false } } })
    local text = table.concat(r.lines, "\n")
    eq(r.ready, false, "not ready"); eq(r.short, 1, "you and Ann are here: one short")
    has(text, "Below the quest's level 9: Ann"); has(text, "Offline: Bo"); has(text, "In another zone: Cy")
    has(text, "Without the quest: Ann")
    local ok = QM.GroupReadiness({ need = 2, level = 9, you = { level = 9 }, members = { { name = "Ann", level = 10, online = true, sameZone = true } } })
    eq(ok.ready, true, "ready"); has(table.concat(ok.lines, "\n"), "looks ready")
    local solo = QM.GroupReadiness({ need = 1, elite = true, you = { level = 9 }, members = {} })
    eq(solo.ready, false, "an elite alone"); has(solo.lines[1], "bring help")
end)

test("alternatives: near your level and not hard", function()
    local rows = { { quest = 91001, level = 6 }, { quest = 91003, level = 6 }, { quest = 91002, level = 15 }, { quest = 91004, level = 5 } }
    local alts = QM.Alternatives(rows, { level = 6, hard = function(q) return QM.Hardness(q, hardLook) end }, 91004)
    eq(#alts, 1, "only the easy one near your level"); eq(alts[1].quest, 91003, "which one")
end)

---------------------------------------------------------------------------
-- 8032 escort preparation
---------------------------------------------------------------------------
test("escort: who, path, end, creatures, clashes, group", function()
    local look = { isEscort = function(q) return q == 91008 end, facts = function() return {} end,
        path = function(q) return E.QuestFactsData.escortPaths[q] end, foes = function(q) return E.QuestFactsData.escortFoes[q] end,
        npc = function(id) return npcs[id] end, level = 6, questLevel = function() return 10 end,
        between = function(_, x1, y1, _, x2, y2) return math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) * 10 end,
        giver = function() return { name = "Lost Farmer", map = 1429, x = 10, y = 10 } end,
        ender = function() return { name = "Farmer's Wife", map = 1429, x = 20, y = 20 } end,
        ready = function() return "Escort check: you're ready." end,
        log = { 91008, 91001 }, timed = { 91001 }, missing = { "Ann" } }
    local text = table.concat(QM.EscortLines(91008, look), "\n")
    has(text, "Escorts this far above you are hard alone"); has(text, "Lost Farmer"); has(text, "Documented path"); has(text, "about 200 yards")
    has(text, "Farmer's Wife"); has(text, "Kobold Miner (level 5-7)"); has(text, "doesn't list ambushes")
    has(text, "Escort check"); has(text, "timer is running on Kobold Trouble"); has(text, "without the quest: Ann")
    local none = table.concat(QM.EscortLines(91008, { isEscort = look.isEscort, facts = function() return {} end, npc = look.npc,
        level = 10, questLevel = function() return 10 end }), "\n")
    has(none, "doesn't document the escort's path", "no path")
    has(QM.EscortLines(91001, look)[1], "isn't an escort", "not an escort")
    eq(QM.PathYards(1429, { 0, 0, 3, 4 }, function(_, a, b, _, c, d) return math.sqrt((c - a) ^ 2 + (d - b) ^ 2) end), 5, "path length")
end)

---------------------------------------------------------------------------
-- 8037 chains
---------------------------------------------------------------------------
test("chains from the documented links, with percent done", function()
    local facts = E.QuestFactsData.questFacts
    local ix = QM.BuildIndex(facts)
    local c = QM.ChainFromFacts(91002, facts, ix)
    eq(#c.quests, 3, "three quests"); eq(c.quests[1], 91001, "back to the start"); eq(c.quests[3], 91003, "on to the end")
    eq(QM.ChainFromFacts(91004, facts, ix), nil, "a lone quest")
    local p = QM.ChainProgress(c, { done = function(q) return q == 91001 end, onQuest = function(q) return q == 91002 end })
    eq(p.done, 1); eq(p.pct, 33, "a third"); eq(p.active, 91002, "on the second"); eq(p.nextQuest, 91002, "next")
    has(QM.ChainText({ name = "Kobolds", progress = p }), "1 of 3 quests (33%)")
    -- The chain map finds it too.
    local chain = E.QuestChains:ChainFor(91003)
    assert(chain and #chain.quests == 3, "QuestChains uses the documented links")
end)

---------------------------------------------------------------------------
-- 8038 either-or choices
---------------------------------------------------------------------------
test("choices: either-or both ways, lead-ins, and what's already decided", function()
    local ix = QM.BuildIndex(E.QuestFactsData.questFacts)
    eq(ix.excl[91005][1], 91004, "both ways")
    local doneSet, onSet = {}, {}
    local look = { excl = function(q) return ix.excl[q] end, leads = function(q) return ix.leads[q] end,
        bc = function(q) local f = E.QuestFactsData.questFacts[q]; return f and f.bc end,
        done = function(q) return doneSet[q] end, onQuest = function(q) return onSet[q] end }
    local list = QM.FindChoices({ 91004, 91005, 91006 }, look)
    local kinds = {}
    for _, c in ipairs(list) do kinds[c.kind] = (kinds[c.kind] or 0) + 1 end
    eq(kinds.either, 1, "one either-or pair, once"); eq(kinds.lead, 1, "one lead-in")
    has(QM.ChoiceText(list[1]), "rule each other out")
    doneSet[91005] = true
    local left = QM.FindChoices({ 91004 }, look)
    eq(#left, 1, "the either-or is decided; the lead-in is still open"); eq(left[1].kind, "lead", "lead-in")
    onSet[91004] = true
    eq(#QM.FindChoices({ 91004, 91006 }, look), 0, "taken: nothing left to choose")
    onSet[91004] = nil
    doneSet[91005] = nil
    local warn = QM.DetailWarning(91004, look)
    eq(#warn, 2, "rules out and closes a lead-in")
    has(warn[1], "rules out The Right Path"); has(warn[2], "Word in the Village")
    -- Conflicts everywhere see the documented ones.
    local ro = E.QuestGraph:RulesOut(91004)
    local found = false
    for _, x in ipairs(ro) do if x == 91005 then found = true end end
    assert(found, "QuestGraph:RulesOut includes the documented either-or")
    local oldCands = QM.ChoiceCandidates
    QM.ChoiceCandidates = function() return { 91004, 91006 } end
    local out = Capture(E.slashCommands.quest.fn, "choices")
    QM.ChoiceCandidates = oldCands
    has(out, "Choices that can't be undone", "the words, through /ag quest"); has(out, "rule each other out")
end)

---------------------------------------------------------------------------
-- 8040 missed content
---------------------------------------------------------------------------
test("missed: pickups behind you, open to you, grey last", function()
    local guide = { id = "mg", steps = {
        { action = "ACCEPT", questId = 91001, zoneMapId = 1429, x = 30, y = 30 },
        { action = "ACCEPT", questId = 91003, zoneMapId = 1429, x = 31, y = 31, optional = true },
        { action = "ACCEPT", questId = 91004, zoneMapId = 1429 },
        { action = "ACCEPT", questId = 91005, zoneMapId = 1429 },
        { action = "ACCEPT", questId = 91002, zoneMapId = 1429 },
        { action = "TURNIN", questId = 91002 } } }
    local look = { applicable = function() return true end, skipped = function(i) return i == 1 end,
        done = function(q) return q == 91004 end, onQuest = function() return false end,
        availability = function() return "ok" end, closed = function(q) return q == 91005 end,
        grey = function(lvl) return lvl < 4 end, questLevel = function(q) return q == 91003 and 2 or 6 end }
    local rows = QM.MissedOnRoute(guide, 5, look)
    eq(#rows, 2, "done, closed and ahead are left out")
    eq(rows[1].quest, 91001, "not grey first"); eq(rows[1].skipped, true, "you skipped it")
    eq(rows[2].grey, true, "grey last")
    has(QM.MissedText(rows[1]), "you skipped it"); has(QM.MissedText(rows[2]), "grey")
    eq(#QM.MissedOnRoute(guide, 1, look), 0, "nothing behind the first step")
    eq(#QM.MissedOnRoute(nil, 3, look), 0, "no guide")
end)

---------------------------------------------------------------------------
-- The /ag quest words
---------------------------------------------------------------------------
test("every /ag quest word runs, and a quest's whole name still wins", function()
    local cmd = E.slashCommands.quest
    has(Capture(cmd.fn, "help"), "/ag quest explain", "help lists the words")
    has(Capture(cmd.fn, "explain 91001"), "Kill Kobold Miner", "explain")
    has(Capture(cmd.fn, "items 91001"), "Kobold Candle", "items")
    has(Capture(cmd.fn, "items Kobold Trouble go"), "arrow", "items with the arrow")
    has(Capture(cmd.fn, "items of power"), "Items of Power", "the quest called that, not the word")
    for _, rest in ipairs({ "left", "left 91001", "timed", "escort 91008", "escort", "group 91001", "elite 91001",
                            "elite 91003", "chains", "chains 91002", "choices", "missed", "missed 1", "explain", "group" }) do
        local out = Capture(cmd.fn, rest)
        assert(out ~= "", "/ag quest " .. rest .. " says something")
    end
    has(Capture(cmd.fn, "91001"), "/ag quest explain 91001", "the card points to the inspector")
end)

test("the step lines and home row don't break", function()
    local steps = { { action = "ACCEPT", questId = 91001 }, { action = "COMPLETE", questId = 91008 }, { action = "TURNIN", questId = 91003 }, {} }
    for _, nl in ipairs(E.noteProviders or {}) do
        if nl.id == "timedQuest" or nl.id == "questChain" or nl.id == "questConflicts" then
            for _, s in ipairs(steps) do
                local ok, err = pcall(nl.fn, s, E:GetActiveGuide(), 1)
                assert(ok, nl.id .. ": " .. tostring(err))
            end
        end
    end
    local ok, items = pcall(QM.HomeItems)
    assert(ok, tostring(items)); assert(type(items) == "table", "a list")
    local found
    for _, s in ipairs(E.Dashboard.homeSections) do if s.id == "questProgress" then found = s end end
    assert(found and found.order == 86, "home row at 86")
    local opps = E:Opportunities({ level = 6 })
    assert(type(opps) == "table", "opportunities still work")
end)

---------------------------------------------------------------------------
-- The generated data loads and holds what the tool says
---------------------------------------------------------------------------
test("the shipped quest facts load", function()
    local saved = AetherGuide.QuestFactsData
    AetherGuide.QuestFactsData = nil
    local chunk = assert(loadfile("AetherGuide_QuestFacts/Data.lua"))
    chunk()
    local d = AetherGuide.QuestFactsData
    AetherGuide.QuestFactsData = saved
    assert(d and d.questFacts and d.questItems and d.questObjects and d.escortPaths and d.escortFoes, "every table")
    eq(d.questFacts[7].k[1], 6, "Kobold Camp Cleanup: kill Kobold Vermin")
    local n = 0
    for _ in pairs(d.questFacts) do n = n + 1 end
    assert(n > 1000, "thousands of quests")
end)

realPrint(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
