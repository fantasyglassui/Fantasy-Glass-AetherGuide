-- 8.0 phase 01, adaptive adventure intelligence: one place for every idea
-- (8001), plans that follow what's going on (8002), the dependency network
-- (8003), what if (8004), bundles (8005), little to gain (8006), learning
-- from play (8007), something else instead (8008), forecasts (8009) and
-- sharing out time and gold (8010).
-- Run from the repo root: lua5.1 tests/adventure_intelligence_test.lua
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
local function near(a, b, what) if math.abs((a or 0) - b) > 1e-6 then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
print("AetherGuide: adaptive adventure intelligence")

function UnitLevel() return 22 end
function UnitClass() return "Hunter", "HUNTER" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Thalwyn" end end
UI.login()

local AD, AI, AN, AL, AF, AC, Asc = E.AdventureDirector, E.AdventureIntelligence, E.AdventureNetwork,
    E.AdventureLearning, E.AdventureForecast, E.AdventureChoices, E.Ascension

local printed = {}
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

-- Only the test's own ideas, for the slash command tests.
local saved
local function Only(list)
    saved = saved or Asc.sources
    Asc.sources = { zz = function() local out = {}; for i, o in ipairs(list) do local c = {}; for k, v in pairs(o) do c[k] = v end; out[i] = c end; return out end }
    AD:Forget()
end
local function Restore() if saved then Asc.sources = saved; saved = nil end; AD:Forget() end

test("the files loaded, their sources and words are there, nothing registered twice", function()
    assert(AI and AN and AL and AF, "modules")
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
    for _, id in ipairs({ "nextcraft", "project", "rares", "expedition", "unlocks", "abilities", "training" }) do
        assert(Asc.sources[id], "no source " .. id)
        assert(AD.SOURCE_NAMES[id], "no name for " .. id)
    end
    for _, w in ipairs({ "changes", "bundles", "low", "instead", "learn" }) do assert(AD.SUB[w], "no /ag next " .. w) end
    for _, w in ipairs({ "needs", "forecast", "balance" }) do assert(E.Goals.subcommands[w], "no /ag goals " .. w) end
    assert(AC.SIMULATE_SUB["if"], "no /ag simulate if")
    for w in pairs(E.slashWordsRegisteredTwice or {}) do error("registered twice: " .. w) end
end)

---------------------------------------------------------------------------
-- 8001
---------------------------------------------------------------------------
test("the same idea from two places is shown once, naming the other", function()
    local list = {
        { id = "training", kind = "training", source = "training", title = "Visit your class trainer" },
        { id = "radar:12", kind = "quest", source = "radar", title = "Take A now" },
        { id = "training:24", kind = "training", source = "abilities", title = "Train your new spells" },
        { id = "hidden:12", kind = "quest", source = "hidden", title = "Side quest: A" },
        { id = "farm:1", kind = "farm", source = "farm", title = "Farm" },
        { id = "farm:2", kind = "farm", source = "farm", title = "Farm 2" },
    }
    local out = AI.Merge(list)
    eq(#out, 4, "two merged")
    eq(out[1].alsoFrom[1], "abilities", "named")
    eq(out[2].alsoFrom[1], "hidden", "quest by id")
    eq(AI.SameKey({ kind = "farm", id = "farm:1" }), nil, "farms aren't the same thing")
    eq(AI.SameKey({ same = "x" }), "x", "a source can say")
    local lines = table.concat(AD.Explain(out[1], {}, 1, 4), "\n")
    assert(lines:find("Also suggested by: Talents and training", 1, true), lines)
end)

test("a profession goal's next craft becomes an idea; no goal, nothing", function()
    local PP = E.ProfessionPlan
    local oldSkill, oldNext = PP.Skill, PP.NextLine
    PP.Skill = function() return 80 end
    PP.NextLine = function(_, prof) return "Make next: Bolt.", { r = { name = "Bolt" }, can = 3, learned = true } end
    local list = Asc.sources.nextcraft({ goals = { { kind = "skill", what = "Tailoring", target = 150 } } })
    eq(#list, 1, "one")
    assert(list[1].title:find("Bolt", 1, true), list[1].title)
    eq(list[1].minutes, 5, "you can make it now")
    eq(#Asc.sources.nextcraft({ goals = { { kind = "skill", what = "Tailoring", target = 50 } } }), 0, "already there")
    eq(#Asc.sources.nextcraft({ goals = {} }), 0, "no goal")
    PP.Skill, PP.NextLine = oldSkill, oldNext
end)

---------------------------------------------------------------------------
-- 8002
---------------------------------------------------------------------------
test("circumstances from plain facts", function()
    local c = AI.Circumstances({ bagFree = 0, logUsed = 20, logMax = 20, minutesLeft = 10, sinceLevel = 30, sinceZone = 9999, rested = 500 })
    assert(c.bagsFull and c.logFull and c.lowTime and c.leveled and c.rested, "all on")
    eq(c.newZone, nil, "zone long ago")
    eq(AI.Signature(c), "bagsFull,logFull,lowTime,leveled,rested", "signature")
    eq(AI.Signature(AI.Circumstances({ bagFree = 10, logUsed = 3, logMax = 20, minutesLeft = 50 })), "", "nothing going on")
    eq(AI.Signature(AI.Circumstances({})), "", "nothing known")
end)

test("full bags put town first and loot later; time left moves long ideas down", function()
    local ctx = { circ = { bagsFull = true } }
    local town = { id = "t", kind = "town", minutes = 10, reward = 0.5, relevance = 0.5 }
    local farm = { id = "f", kind = "farm", minutes = 10, reward = 0.5, relevance = 0.5 }
    local m1, why = AI.Adjust(town, ctx)
    assert(m1 > 1 and why:find("bags", 1, true), "town up")
    assert((AI.Adjust(farm, ctx)) < 1, "farm down")
    eq(AI.Adjust(farm, {}), 1, "nothing going on")
    local list = AD.Rank({ farm, town }, ctx)
    eq(list[1].id, "t", "town first")
    local lines = table.concat(AD.Explain(list[1], ctx, 1, 2), "\n")
    assert(lines:find("Moved up: your bags are full", 1, true), lines)
    local low = { circ = { lowTime = true }, left = 10 }
    assert((AI.Adjust({ kind = "dungeon", minutes = 60 }, low)) < 1, "too long for the time left")
    assert((AI.Adjust({ kind = "handin", minutes = 3 }, low)) > 1, "fits the time left")
    eq(AI.Adjust({ kind = "dungeon", minutes = 60 }, { circ = { lowTime = true }, left = 10, minutes = 90 }), 1, "you said how long: the Director's own fit decides")
    assert((AI.Adjust({ kind = "training" }, { circ = { leveled = true } })) > 1, "just levelled")
    assert((AI.Adjust({ kind = "rare", map = 1429 }, { circ = { newZone = true }, map = 1429 })) > 1, "new zone, here")
    assert((AI.Adjust({ kind = "quest" }, { circ = { logFull = true } })) < 1, "log full: no new quests")
end)

test("changes are read once after a burst, and a change redoes the list", function()
    local reads = 0
    local oldFacts = AI.Facts
    local free = 10
    AI.Facts = function() reads = reads + 1; return { bagFree = free, minutesLeft = 60 } end
    AI.sig = "x"
    AI:Refresh()
    eq(reads, 1, "read")
    eq(AI.sig, "", "nothing going on")
    for _ = 1, 20 do UI.fire("BAG_UPDATE", 0) end
    eq(reads, 1, "not read on every bag update")
    assert(AI.dirty, "marked")
    free = 0
    eq(AI:Refresh(), true, "changed")
    eq(AI.sig, "bagsFull", "bags full")
    eq(AI:Refresh(), false, "same again")
    local ctx = AD:Context()
    assert(ctx.circ.bagsFull, "in the context")
    -- The note in chat, when the top idea changes.
    E:SetSetting("directorReorderNote", true)
    Only({ { id = "town", kind = "town", title = "Town errands", minutes = 10, reward = 0.5, relevance = 0.5 },
           { id = "farm", kind = "farm", title = "Farm", minutes = 10, reward = 0.7, relevance = 0.5 } })
    free = 10; AI:Refresh()
    free = 0
    local out = Capture(function() AI:Refresh() end)
    assert(out:find("Your plan changed (your bags are full): first now is Town errands", 1, true), out)
    out = Slash("next", "changes")
    assert(out:find("bags are full", 1, true) and out:find("moved up", 1, true), out)
    E:SetSetting("directorReorderNote", false)
    free = 10; AI:Refresh()
    out = Slash("next", "changes")
    assert(out:find("Nothing special", 1, true), out)
    AI.Facts = oldFacts
    Restore()
end)

---------------------------------------------------------------------------
-- 8003
---------------------------------------------------------------------------
local function Facts(o)
    o = o or {}
    return {
        level = o.level or 20,
        done = function(q) return (o.done or {})[q] == true end,
        title = function(q) return "Q" .. q end,
        questMin = function(q) return (o.min or {})[q] end,
        ref = function(q) return { pre = (o.pre or {})[q] or {} } end,
        entity = function(q) return (o.entity or {})[q] end,
        skill = function(name) return (o.skills or {})[name] end,
        rep = function(fid) return (o.reps or {})[fid] end,
        repName = function(fid) return "Faction" .. fid end,
        sources = function(id) return (o.sources or {})[id] or {} end,
        preraid = function(id) return (o.preraid or {})[id] end,
    }
end

test("the network: quests ahead need levels, quests, skill and standing; the biggest blocker first", function()
    local f = Facts({ level = 20, min = { [3] = 24, [4] = 24, [5] = 18 }, pre = { [3] = { 1 }, [4] = { 1 }, [1] = { 9 } },
        done = { [9] = true }, skills = { Mining = 60 }, reps = { [72] = 5 },
        entity = { [5] = { pre = { 7 }, rep = { factionId = 72, standing = 6 }, confidence = 0.5 } } })
    local steps = {
        { idx = 10, step = { action = "ACCEPT", questId = 3 } },
        { idx = 11, step = { action = "ACCEPT", questId = 4 } },
        { idx = 12, step = { action = "ACCEPT", questId = 5 } },
        { idx = 13, step = { action = "TRAVEL", profession = "Mining", minSkill = 75 } },
        { idx = 14, step = { action = "ACCEPT", questId = 9 } },
    }
    f.skillCap = function() return 75 end
    local roots = AN.Roots(steps, { { kind = "level", target = 30 }, { kind = "skill", what = "Mining", target = 150 } }, f)
    eq(#roots, 5, "three quests, the step, the skill goal's rank (done quest and the level goal left out)")
    eq(roots[5].extra[1].kind, "rank", "the next rank")
    local g = AN.Build(roots, { needs = function(n) return AN.Needs(n, f) end })
    assert(g.nodes["level:24"] and g.nodes["quest:1"] and g.nodes["quest:9"], "levels and quests")
    assert(g.nodes["rep:72:6"] and g.nodes["quest:7"], "entity needs, guarded")
    eq(g.nodes["level:18"].met, true, "level 18 met")
    eq(g.nodes["skill:Mining:75"].met, false, "skill short")
    local u = AN.Unlocks(g)
    eq(u[1].node.key, "level:24", "level 24 holds back two")
    eq(#u[1].holds, 2, "two")
    local q1
    for _, x in ipairs(u) do if x.node.key == "quest:1" then q1 = x end end
    assert(q1 and q1.ready, "quest 1 can be done now (its own need is done)")
    eq(#q1.holds, 2, "it holds back two")
    local line = AN.UnlockLine(1, u[1])
    assert(line:find("Level 24 holds back 2: Q3, Q4", 1, true), line)
    assert(AN.UnlockLine(2, q1, function(q) return q == 1 end):find("your route does it", 1, true), "the route's own")
    assert(AN.UnlockLine(2, q1):find("you can do it now", 1, true), "off the route")
    local rep
    for _, x in ipairs(u) do if x.node.key == "rep:72:6" then rep = x end end
    assert(rep, "the standing a quest needs")
end)

test("the network: a goal's item comes from somewhere and may need a standing; the map is capped", function()
    local f = Facts({ sources = { [100] = { { text = "drops from Boss in Place" } } }, preraid = { [100] = { rep = { factionId = 59, standing = 7 } } } })
    local roots = AN.Roots({}, { { kind = "item", what = 100 }, { kind = "gold", target = 100 } }, f)
    eq(#roots, 1, "gold has no needs")
    local g = AN.Build(roots, { needs = function(n) return AN.Needs(n, f) end })
    local needs = AN.NeedsOf(g, roots[1].key)
    eq(#needs, 2, "a source and a standing")
    eq(needs[1].met, nil, "a source isn't done or not done")
    local many = {}
    for i = 1, 50 do many[i] = { key = "k" .. i, kind = "quest", met = false } end
    local big = AN.Build(many, { needs = function(n) return { { key = n.key .. "x", met = false } } end }, 3, 60)
    assert(big.cut and #big.order == 60, "capped")
    local none = AN.Build({}, { needs = function() return {} end })
    eq(#AN.Unlocks(none), 0, "empty")
    local loop = AN.Build({ { key = "a", met = false } }, { needs = function(n) return { { key = n.key == "a" and "b" or "a", met = false } } end })
    eq(#loop.order, 2, "a loop ends")
end)

test("/ag goals needs runs with and without anything ahead", function()
    local out = Slash("goals", "needs")
    assert(out ~= "", "says something")
end)

---------------------------------------------------------------------------
-- 8005, 8006, 8008
---------------------------------------------------------------------------
local IDEAS = {
    { id = "handin", kind = "handin", title = "Hand in 2 quests", minutes = 7, reward = 0.9, relevance = 0.75, source = "handin" },
    { id = "radar:5", kind = "quest", title = "Take Q5 now", minutes = 3, reward = 0.5, relevance = 0.7, source = "radar" },
    { id = "town", kind = "town", title = "Town errands", minutes = 6, reward = 0.5, relevance = 0.7, source = "town" },
    { id = "training", kind = "training", title = "Visit your class trainer", minutes = 10, reward = 0.8, relevance = 0.7, source = "training" },
    { id = "pick:dm", kind = "dungeon", title = "Dungeon: Deadmines", minutes = 60, reward = 0.8, relevance = 0.55, difficulty = 3, source = "picks" },
    { id = "grind", kind = "grind", title = "Grind: boars", minutes = 30, reward = 0.5, relevance = 0.6, source = "grind" },
    { id = "event:x", kind = "event", title = "Event: Fishing", minutes = 120, reward = 0.2, relevance = 0.2, source = "events" },
}
local function Copy(list) local out = {}; for i, o in ipairs(list) do local c = {}; for k, v in pairs(o) do c[k] = v end; out[i] = c end; return out end

test("bundles: things here together, things in town together, a session that fits", function()
    local list = AD.Rank(Copy(IDEAS), {})
    local b = AI.Bundles(list, { map = 1429 })
    eq(#b, 2, "here and town")
    local keys = {}
    for _, x in ipairs(b) do keys[x.key] = #x.list end
    eq(keys.here, 2, "hand in and take"); eq(keys.town, 2, "errands and training")
    eq(AI.Place({ kind = "rare", map = 1429 }, { map = 1429 }), "here", "same map is here")
    eq(AI.Place({ kind = "rare", map = 1430 }, { map = 1429 }), "map:1430", "another map")
    eq(AI.Place({ kind = "guide" }, {}), nil, "a guide is no place")
    local plan, used = AI.Session(list, { map = 1429 }, 30)
    assert(used <= 30, "fits")
    assert(plan[1].bundle, "bundles first")
    local none = AI.Bundles({}, {})
    eq(#none, 0, "nothing")
    Only(IDEAS)
    local out = Slash("next", "bundles 45")
    assert(out:find("A plan for 45 minutes", 1, true) and out:find("Around here", 1, true), out)
    Restore()
end)

test("little to gain: long and small, off your plans; worth-it ideas aren't named", function()
    local list = AD.Rank(Copy(IDEAS), {})
    local low = AI.LowValue(list)
    eq(#low, 1, "one")
    eq(low[1].o.id, "event:x", "the long small event")
    assert(table.concat(low[1].why, ","):find("small reward", 1, true), "why")
    eq(#AI.LowValue({ IDEAS[1], IDEAS[2] }), 0, "too few to compare")
    assert(AI.ValuePerHour({ minutes = 5, reward = 1, relevance = 1 }) > AI.ValuePerHour({ minutes = 60, reward = 1, relevance = 1 }), "per hour")
    Only(IDEAS)
    local out = Slash("next", "low")
    assert(out:find("Event: Fishing", 1, true), out)
    Only({ IDEAS[1], IDEAS[2], IDEAS[3] })
    out = Slash("next", "low")
    assert(out:find("worth its time", 1, true), out)
    Restore()
end)

test("something else instead: no group for a dungeon, a quest done, an event that's off", function()
    eq(AI.Unavailable({ kind = "dungeon" }, { solo = true }), "needs a group", "solo")
    eq(AI.Unavailable({ kind = "dungeon" }, { solo = false }), nil, "grouped")
    eq(AI.Unavailable({ questId = 5 }, { done = function(q) return q == 5 end }), "you've done that quest", "done")
    eq(AI.Unavailable({ kind = "event", on = false }, {}), "the event isn't on", "off")
    eq(AI.Unavailable({ minLevel = 30 }, { level = 22 }), "needs level 30", "too low")
    eq(AI.Unavailable({ available = false, unavailableWhy = "closed" }, {}), "closed", "a source can say")
    local list = AD.Rank(Copy(IDEAS), {})
    AI.MarkUnavailable(list, { solo = true })
    local dm
    for _, o in ipairs(list) do if o.id == "pick:dm" then dm = o end end
    eq(dm.unavailable, "needs a group", "marked")
    eq(dm.instead.id, "grind", "the closest idea for experience")
    local lines = table.concat(AD.Explain(dm, {}, 3, 7), "\n")
    assert(lines:find("Not possible right now: needs a group", 1, true) and lines:find("Instead: Grind: boars", 1, true), lines)
    eq(#AI.Substitutes({ id = "lonely", kind = "nothing" }, {}), 0, "nothing to swap")
    Only(IDEAS)
    local out = Slash("next", "")
    out = Slash("next", "instead 1")
    assert(out:find("Instead of", 1, true) or out:find("Nothing close", 1, true), out)
    out = Slash("next", "skip 1")
    assert(out:find("Left out for now", 1, true), out)
    Slash("next", "clear")
    out = Slash("next", "instead 99")
    assert(out:find("No idea with that number", 1, true), out)
    Restore()
end)

---------------------------------------------------------------------------
-- 8007
---------------------------------------------------------------------------
test("difficulty follows how it's going: off by default, capped, deaths lower hard ideas", function()
    eq(E:GetSetting("adventureLearning"), false, "off by default")
    eq((AL:ComfortNow()), 1, "off: no change")
    local now = 10 * 86400
    local c, seen = AL.Comfort({ { k = "death", at = now - 100 }, { k = "close", at = now - 50 }, { k = "death", at = now - 10 * 86400 } }, now, nil)
    near(c, 1 - 1.4 * AL.PER_TROUBLE, "one death and a close call (the old one doesn't count)")
    eq(seen.deaths, 1, "deaths"); eq(seen.close, 1, "close calls")
    local worst = AL.Comfort({ { k = "death", at = now }, { k = "death", at = now }, { k = "death", at = now }, { k = "death", at = now } }, now)
    eq(worst, AL.MIN, "capped below")
    local fast = AL.Comfort({}, now, 0.5)
    eq(fast, AL.MAX, "smooth: a little up, capped")
    eq(AL.Comfort({}, now, 1), 1, "as usual")
    local hard = { difficulty = 3 }
    assert((AL.Adjust(hard, 0.7, seen)) < 1, "hard down")
    eq(AL.Adjust({ difficulty = 1 }, 0.7, seen), 1, "easy untouched")
    local history = {}
    for i = 1, 12 do history[i] = { seconds = i <= 5 and 400 or 100 } end
    history[13] = { away = true }
    assert(AL.StepRatio(history) >= AL.SLOW_RATIO, "the last steps slow")
    eq(AL.StepRatio({ { seconds = 1 } }), nil, "too few steps")
    assert(AL.SeenText(seen):find("a death", 1, true), AL.SeenText(seen))
end)

test("learning keeps only when on, capped, and forgets on request", function()
    AetherGuideCharDB.adventureLearned = nil
    E:FireEvent("SURVIVAL_INCIDENT", { k = "death", at = 1, lvl = 22 })
    eq(AetherGuideCharDB.adventureLearned, nil, "nothing kept while off")
    local out = Slash("next", "learn")
    assert(out:find("is off", 1, true), out)
    Slash("next", "learn on")
    eq(E:GetSetting("adventureLearning"), true, "on")
    for i = 1, AL.KEEP_EVENTS + 5 do E:FireEvent("SURVIVAL_INCIDENT", { k = i % 2 == 0 and "death" or "close", lvl = 22 }) end
    E:FireEvent("SURVIVAL_INCIDENT", { k = "other" })
    eq(#AetherGuideCharDB.adventureLearned.events, AL.KEEP_EVENTS, "capped")
    local c = AL:ComfortNow()
    assert(c < 1, "recent trouble lowers comfort")
    local ctx = AD:Context()
    assert(ctx.comfort < 1, "in the context")
    local s1 = AD.Weigh({ id = "d", difficulty = 3, minutes = 30 }, ctx)
    local s0 = AD.Weigh({ id = "d", difficulty = 3, minutes = 30 }, { circ = ctx.circ })
    assert(s1 < s0, "a hard idea ranks lower")
    out = Slash("next", "learn")
    assert(out:find("Hard ideas rank lower", 1, true), out)
    -- Rates: play time and gains, a gap left out.
    local rates = {}
    local last = AL.Sample(rates, nil, { ["skill:Mining"] = 50 }, 1000)
    last = AL.Sample(rates, last, { ["skill:Mining"] = 53 }, 1120)
    last = AL.Sample(rates, last, { ["skill:Mining"] = 60 }, 5000)
    eq(rates["skill:Mining"].secs, 120, "the gap isn't play")
    eq(rates["skill:Mining"].gain, 3, "gain")
    eq(AL.Rate(rates["skill:Mining"]), nil, "too little time to tell")
    local rate, conf = AL.Rate({ gain = 30, secs = 3600 })
    eq(rate, 30, "an hour"); eq(conf, 0.45, "how sure")
    local big = {}
    for i = 1, AL.KEEP_RATES + 4 do big["k" .. i] = { gain = 1, secs = 1, at = i } end
    AL.CapRates(big)
    local n = 0; for _ in pairs(big) do n = n + 1 end
    eq(n, AL.KEEP_RATES, "rates capped"); eq(big.k1, nil, "the oldest go")
    Slash("next", "learn clear")
    eq(AetherGuideCharDB.adventureLearned, nil, "forgotten")
    Slash("next", "learn off")
    eq(E:GetSetting("adventureLearning"), false, "off again")
end)

---------------------------------------------------------------------------
-- 8009, 8010, 8004
---------------------------------------------------------------------------
test("estimates: hours, days and how sure; never verified", function()
    local e = AF.Estimate(1000, 500, 60, 0.9)
    eq(e.hours, 2, "hours"); eq(e.days, 2, "days at an hour a day")
    assert(e.conf < 0.8, "a forecast is never verified")
    eq(E:ConfidenceLevel(e.conf), "estimated", "estimated")
    eq(AF.Estimate(0, nil, 60).hours, 0, "already there")
    eq(AF.Estimate(10, 0, 60), nil, "no rate")
    eq(AF.Estimate(nil, 5, 60), nil, "nothing to go on")
    assert(AF.WhenText(AF.Estimate(100, 50, 60, 0.3)):find("unverified", 1, true), "says how sure")
    assert(AF.WhenText(nil):find("not enough", 1, true), "nothing")
end)

test("time split by work left, capped to four goals; gold to what's due first", function()
    local split, waiting = AF.SplitTime({ { name = "A", hours = 20 }, { name = "B", hours = 10 }, { name = "C", left = 0.5 },
        { name = "D", left = 0.1 }, { name = "E", left = 0.05 } }, 120)
    eq(#split, 4, "four"); eq(#waiting, 1, "one waits"); eq(waiting[1], "E", "the least left waits")
    eq(split[1].name, "A", "most work first")
    local sum = 0; for _, s in ipairs(split) do sum = sum + s.minutes; assert(s.minutes >= AF.MIN_SHARE, "at least the minimum") end
    eq(sum, 120, "all the time used")
    assert(split[1].minutes > split[4].minutes, "the most left gets the most")
    local short = AF.SplitTime({ { name = "A", hours = 1 }, { name = "B", hours = 1 } }, 15)
    eq(#short, 1, "15 minutes: one goal")
    eq(#AF.SplitTime({}, 60), 0, "no goals")
    local out, left = AF.SplitGold(5000, { { what = "training", cost = 3000 }, { what = "project", cost = 4000 } })
    eq(out[1].covered, 3000, "training first"); eq(out[2].covered, 2000, "then the project"); eq(out[2].short, 2000, "short")
    eq(left, 0, "nothing left")
    local _, more = AF.SplitGold(10000, {})
    eq(more, 10000, "nothing due")
    local clash = AF.Clashes({ [2589] = { n = 10, why = { "Bags" } } }, { { what = "Tailoring", id = 2589, n = 2 }, { what = "Tailoring", id = 2592, n = 1 } })
    eq(#clash, 1, "one clash"); eq(clash[1].project, "Bags", "names the project")
end)

test("what if: an idea first, one left out, a session either way", function()
    local list = AD.Rank(Copy(IDEAS), {})
    local a = AF.Run(list, 30)
    assert(a.minutes <= 30 and a.count > 0, "runs")
    local idx
    for i, o in ipairs(list) do if o.id == "grind" then idx = i end end
    local b = AF.Run(AF.Reorder(list, idx), 30)
    eq(b.done[1].id, "grind", "first")
    local c = AF.Reorder(list, idx, true)
    eq(#c, #list - 1, "left out")
    eq(AF.Run({}, 30).count, 0, "nothing")
    local d = AF.DaysAt({ { name = "Level 30", est = { hours = 10, conf = 0.6 } }, { name = "x" } }, 60, 30)
    eq(#d, 1, "only ones with an estimate"); eq(d[1].now, 10, "now"); eq(d[1].later, 20, "half the time, twice the days")
    Only(IDEAS)
    local out = Slash("simulate", "if 2 first")
    assert(out:find("As ranked now", 1, true) and out:find("first:", 1, true), out)
    out = Slash("simulate", "if skip 1")
    assert(out:find("Without", 1, true), out)
    out = Slash("simulate", "if quick")
    assert(out:find("Quick things first", 1, true), out)
    out = Slash("simulate", "if 99 first")
    assert(out:find("No idea with that number", 1, true), out)
    out = Slash("simulate", "if 30")
    assert(out ~= "", out)
    out = Slash("simulate", "if")
    assert(out:find("Try:", 1, true), out)
    out = Slash("simulate", "40")
    assert(out:find("Ways to level 40", 1, true), "the old /ag simulate still works: " .. out)
    Restore()
end)

test("/ag goals forecast and balance with goals, and without", function()
    local goals = E.Goals.List()
    for i = #goals, 1, -1 do goals[i] = nil end
    local out = Slash("goals", "balance")
    assert(out:find("No open goals", 1, true), out)
    Slash("goals", "level 30")
    Slash("goals", "skill tailoring 150")
    Slash("goals", "gold 100")
    out = Slash("goals", "forecast")
    assert(out:find("About when you get there", 1, true) and out:find("Level 30", 1, true), out)
    out = Slash("goals", "balance")
    assert(out:find("shared out", 1, true), out)
    assert(out:find("Toward 100 gold", 1, true), out)
    for i = #goals, 1, -1 do goals[i] = nil end
end)

test("the Director's list still works with every hook, and nothing errored", function()
    local list = AD:List(nil, true)
    assert(type(list) == "table", "list")
    local out = Slash("next", "")
    assert(out ~= "", out)
    out = Slash("next", "why 1")
    assert(out ~= "", out)
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
