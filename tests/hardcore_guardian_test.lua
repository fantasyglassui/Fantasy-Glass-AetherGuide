-- 8.1 phase 06, the advanced Hardcore guardian: journey risk (8051), route
-- comparison (8054), preparation warnings (8055), dangerous quest chains
-- (8056), the emergency panel (8057) and safe picks only (8060).
-- Run from the repo root: lua5.1 tests/hardcore_guardian_test.lua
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
print("AetherGuide: advanced Hardcore guardian")

function UnitLevel() return 20 end
function UnitClass() return "Warrior", "WARRIOR" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Thalwyn" end end
UI.login()

local HG, HC, HP, AD, Asc = E.HardcoreGuardian, E.HardcoreCompanion, E.HardcorePanel, E.AdventureDirector, E.Ascension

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
local function has(text, part) assert(tostring(text):find(part, 1, true), ("expected %q in:\n%s"):format(part, tostring(text))) end

-- A small route and the game around it.
local risks = { [101] = { maxLevel = 26, elite = true }, [102] = { maxLevel = 19 } }
local R = E.ReferenceWorld
R.Risk = function(_, q) return risks[tonumber(q)] end
local guide = { id = "hgTest", title = "Test Vale", steps = {
    { action = "ACCEPT", questId = 101, zoneMapId = 1429, note = "Take A" },
    { action = "COMPLETE", questId = 101, zoneMapId = 1429, note = "Kill the brutes" },
    { action = "COMPLETE", questId = 102, zoneMapId = 1429, note = "Wolves" },
    { action = "COMPLETE", questId = 103, zoneMapId = 1436, note = "Unknown fight" },
    { action = "COMPLETE", questId = 104, zoneMapId = 1436, groupSize = 5, note = "Group quest" },
    { action = "TURNIN", questId = 104, zoneMapId = 1436, note = "Hand in" },
} }
local other = { id = "hgOther", title = "Quiet Glen", steps = {
    { action = "COMPLETE", questId = 102, zoneMapId = 1429 },
    { action = "COMPLETE", questId = 102, zoneMapId = 1429 },
} }
local active = guide
local oldStep, oldGuide = E.GetActiveStep, E.GetActiveGuide
E.GetActiveStep = function() return active.steps[1], 1, active end
E.GetActiveGuide = function() return active end
local oldGet = E.GetGuide
E.GetGuide = function(self, id) if id == guide.id then return guide elseif id == other.id then return other end return oldGet and oldGet(self, id) end
local function Hardcore(on) E.SafeWay.IsHardcore = function() return on end end

test("loaded with no errors, its words and the home row (order 87) are there", function()
    assert(HG and HP and E.HardcoreIncidents, "modules")
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
    for _, w in ipairs({ "journey", "compare", "prep", "chains", "lock", "panel", "retreat", "note" }) do assert(HC.SUB[w], "no /ag risk " .. w) end
    local found
    for _, s in ipairs(E.Dashboard.homeSections) do if s.id == "hardcoreGuardian" then found = s end end
    assert(found and found.order == 87, "home section 87")
    for _, k in ipairs({ "guardianPrep", "guardianChains", "conservativeLock", "recordIncidents", "survivalMilestones" }) do
        eq(E:GetSetting(k), false, k .. " off by default")
    end
    for w in pairs(E.slashWordsRegisteredTwice or {}) do error("registered twice: " .. w) end
end)

-- 8051 ----------------------------------------------------------------------
test("each step's risk says where it comes from; no data is no data", function()
    local s, c = HG.Sources({ action = "COMPLETE", groupSize = 5 }, nil, 0)
    eq(s[1].id, "route", "route notes"); eq(E:ConfidenceLevel(c), "verified", "route notes are checked")
    s, c = HG.Sources({ action = "COMPLETE" }, { elite = true }, 0)
    eq(s[1].id, "quest", "quest data"); eq(E:ConfidenceLevel(c), "unverified", "quest data is unverified")
    s, c = HG.Sources({ action = "COMPLETE" }, { elite = true }, 1)
    eq(s[1].id, "record", "your record first"); eq(E:ConfidenceLevel(c), "estimated", "one try: estimated")
    eq(E:ConfidenceLevel(select(2, HG.Sources({}, nil, 3))), "verified", "three tries")
    s, c = HG.Sources({ action = "COMPLETE" }, nil, 0)
    eq(#s, 0, "nothing"); eq(c, nil, "no confidence")
    eq(HG.IsFight({ action = "COMPLETE" }), true, "fight"); eq(HG.IsFight({ action = "TURNIN" }), false, "hand-in")
    eq(HG.IsFight({ action = "TURNIN", groupSize = 3 }), true, "group")
    has(HG.SourceText({ { id = "quest", conf = 0.35 } }), "quest data (unverified)")
end)

test("a journey adds up, finds the riskiest stretch, half-way point and the gaps", function()
    local rows = {
        { idx = 1, map = 1, fight = true, points = 6, rating = "high", why = {}, sources = { { id = "quest", conf = 0.35 } }, conf = 0.35, elite = true },
        { idx = 2, map = 1, fight = true, points = 2, rating = "medium", why = {}, sources = { { id = "route", conf = 0.9 } }, conf = 0.9 },
        { idx = 3, map = 2, fight = true, points = 0, rating = "low", why = {}, sources = {} },
        { idx = 4, map = 2, fight = false, points = 1, rating = "low", why = {}, sources = {}, group = true },
    }
    local s = HG.Tally(rows)
    eq(s.n, 4, "steps"); eq(s.total, 9, "points"); eq(s.high, 1, "high"); eq(s.medium, 1, "medium")
    eq(s.fights, 3, "fights"); eq(s.known, 2, "known"); eq(s.unknown, 1, "unknown")
    eq(s.stretch.map, 1, "riskiest stretch"); eq(s.stretch.to, 2, "to step 2"); eq(s.half, 1, "half the risk by step 1")
    eq(s.per30, 9 * 30 / 4, "per 30 steps"); eq(s.rating, "high", "rating")
    eq(s.conf, 0.35, "least sure wins"); eq(s.elites, 1, "elites"); eq(s.groups, 1, "groups")
    eq(s.riskiest[1].idx, 1, "worst first")
    local e = HG.Tally({})
    eq(e.n, 0, "empty"); eq(e.coverage, 1, "nothing to cover"); eq(e.half, nil, "no half")
end)

test("/ag risk journey reads the route, labels its data and counts unknown fights", function()
    E.DangerEvidence:Changed()
    local out = Slash("risk", "journey")
    has(out, "Risk over the whole way ahead (6 steps)")
    has(out, "quest data (unverified)")
    has(out, "fighting steps have no risk data")
    local n = Slash("risk", "journey 2")
    has(n, "Risk over the next 2 steps")
    active = { id = "empty", steps = {} }
    has(Slash("risk", "journey"), "Nothing left on this route")
    active = guide
    has(Slash("risk", ""), "risk over the next")
end)

-- 8054 ----------------------------------------------------------------------
test("two routes compared: safer only when the data covers both", function()
    local a = { per30 = 3, high = 0, coverage = 1 }
    local b = { per30 = 12, high = 2, coverage = 0.8 }
    eq(HG.Safer(a, b), "a", "a safer"); eq(HG.Safer(b, a), "b", "b safer")
    eq(HG.Safer(a, { per30 = 3.2, high = 0, coverage = 1 }), "same", "about the same")
    eq(HG.Safer(a, { per30 = 20, high = 3, coverage = 0.2 }), nil, "too little data")
    HG:Forget()
    local RC = E.RouteCompare
    local oldFind = RC.Find
    RC.Find = function(_, t) if tostring(t):lower():find("quiet", 1, true) then return other end end
    local out = Slash("risk", "compare Quiet Glen")
    has(out, "Test Vale: risk"); has(out, "Quiet Glen: risk")
    has(Slash("risk", "compare nowhere-at-all"), "Name a route")
    RC.Find = oldFind
    local lines = E.RouteCompare.Lines(other, 7)
    local joined = table.concat(lines, "\n")
    has(joined, "Danger:")
end)

-- 8055 ----------------------------------------------------------------------
test("what a risky step calls for; unknown isn't missing", function()
    local m = HG.Deficits({ potions = 0, bandages = 0, food = 3, durability = 0.9 }, "medium")
    eq(#m, 1, "one missing"); eq(m[1].id, "heal", "potions or bandages")
    m = HG.Deficits({ potions = 2, bandages = 0, food = 0, hearth = false, escape = true, durability = 0.2, questLevel = 25, level = 20 }, "high")
    local ids = {}
    for _, x in ipairs(m) do ids[x.id] = x.text end
    assert(ids.bandage and ids.food and ids.hearth and ids.repair and ids.level, "all missing")
    assert(not ids.potion and not ids.escape, "what you have isn't missing")
    has(ids.repair, "20%"); has(ids.level, "level 25")
    local miss, unknown = HG.Deficits({}, "high")
    eq(#miss, 0, "nothing known, nothing missing"); assert(#unknown >= 5, "unknown listed")
    eq(#HG.Deficits({ potions = 0 }, "low"), 0, "low needs nothing")
end)

test("a line under the step when a risky step is near and you're short; /ag risk prep", function()
    local HR = E.HardcoreReadiness
    local oldBag, oldHearth = HR.BagKit, HR.Hearth
    HR.BagKit = function() return { potions = 0, bandages = 0, food = 0, potionNames = {} } end
    HR.Hearth = function() return 0 end
    Hardcore(true)
    HG.lines = {}
    local function Line(id, step, idx)
        for _, nl in ipairs(E.noteProviders) do if nl.id == id then return nl.fn(step, guide, idx) end end
    end
    local text = Line("guardianPrep", guide.steps[1], 1)
    has(text, "Risky step")
    HG.lines = {}
    E.SafeWay.IsHardcore = function() return false end
    eq(Line("guardianPrep", guide.steps[1], 1), nil, "not hardcore, not asked: no line")
    Hardcore(true)
    local QG = E.QuestGraph
    local oldLook = QG.Look
    QG.Look = function() return { opens = function(q) if q == 101 then return { 104 } end return {} end } end
    HG.lines = {}
    has(Line("guardianChains", guide.steps[1], 1), "This quest leads to")
    QG.Look = oldLook
    local out = Slash("risk", "prep")
    has(out, "Step 2"); has(out, "Missing:")
    Hardcore(false)
    HR.BagKit, HR.Hearth = oldBag, oldHearth
end)

-- 8056 ----------------------------------------------------------------------
test("chains that end in a hard fight, the shortest way, each target once", function()
    local opens = { [1] = { 2 }, [2] = { 3, 4 }, [3] = { 5 }, [5] = {}, [9] = { 3 } }
    local hazard = function(q) if q == 5 or q == 3 then return { "elite" } end end
    local list = HG.Chains({ 1, 9 }, function(q) return opens[q] end, hazard, 4, 50)
    eq(#list, 2, "3 and 5, once each")
    eq(table.concat(list[1].path, ">"), "1>2>3", "path to 3"); eq(list[2].target, 5, "then 5")
    eq(#HG.Chains({ 1 }, function(q) return opens[q] end, hazard, 1, 50), 0, "too deep")
    eq(#HG.Chains({ 1 }, function(q) return opens[q] end, hazard, 4, 50, function(q) return q == 2 end), 0, "done quests stop it")
    eq(#HG.Chains({ 1 }, function(q) return opens[q] end, hazard, 4, 2), 0, "node cap")
end)

test("/ag risk chains follows the quest graph to a group quest on the route", function()
    local QG = E.QuestGraph
    local oldLook = QG.Look
    QG.Look = function() return { opens = function(q) if q == 101 then return { 104 } end return {} end, pre = function() return {} end } end
    local out = Slash("risk", "chains")
    has(out, "meant for 5 players"); has(out, "your route takes it at step 5")
    local why = HG:QuestHazard(101, guide)
    has(table.concat(why, ";"), "possible elite monsters (quest data, unverified)")
    QG.Look = function() return { opens = function() return {} end } end
    has(Slash("risk", "chains"), "No quest ahead leads")
    QG.Look = oldLook
end)

-- 8060 ----------------------------------------------------------------------
test("safe picks only leaves out what has no risk data, high danger and group content", function()
    local kept, left = HG.Filter({ { id = "a" }, { id = "b" } }, function(o) if o.id == "b" then return false, "why" end return true end)
    eq(#kept, 1, "kept"); eq(left[1].lockWhy, "why", "reason")
    local k, why = HG:JudgeIdea({ kind = "handin" }); eq(k, true, "hand-ins need no data")
    k, why = HG:JudgeIdea({ kind = "dungeon" }); eq(k, false, "dungeons out"); eq(why, "group content", "why")
    k, why = HG:JudgeIdea({ kind = "quest", id = "radar:103" }); eq(k, false, "unknown quest"); eq(why, "no risk data", "why")
    k = HG:JudgeIdea({ kind = "quest", id = "radar:102" }); eq(k, true, "documented, not high")
    k, why = HG:JudgeIdea({ kind = "grind" }); eq(k, false, "no data for a grind")
    k = HG:JudgeIdea({ kind = "grind", riskEvidence = { known = true, rating = "low" } }); eq(k, true, "a source can vouch")
    k, why = HG:JudgeIdea({ kind = "guide", id = "pick:hgOther" }); eq(k, true, "a guide with data on its fights")
    k, why = HG:JudgeIdea({ kind = "guide", id = "pick:nope" }); eq(k, false, "an unknown guide")
end)

test("with it on, the Director leaves them out and /ag risk lock says why", function()
    local saved = Asc.sources
    Asc.sources = { zz = function() return {
        { id = "handin", kind = "handin", title = "Hand in", reward = 0.9, relevance = 0.8 },
        { id = "pick:dz", kind = "dungeon", title = "Dungeon: Deep", reward = 0.9, relevance = 0.9 },
        { id = "radar:103", kind = "quest", title = "Take C now", reward = 0.5, relevance = 0.5 },
    } end }
    AD:Forget()
    local list = AD:List(nil, true)
    eq(#list, 3, "off: all three")
    has(Slash("risk", "lock on"), "Safe picks only: on")
    list = AD:List(nil, true)
    eq(#list, 1, "on: only the hand-in"); eq(list[1].id, "handin", "hand-in kept")
    local out = Slash("risk", "lock")
    has(out, "2 ideas left out"); has(out, "group content"); has(out, "no risk data")
    local lines = table.concat(AD.Explain(list[1], {}, 1, 1), "\n")
    has(lines, "Safe picks only is on")
    local chips = HG.Items()
    local seen
    for _, c in ipairs(chips) do if c.text == "Safe picks only" then seen = true end end
    assert(seen, "a chip says it's on")
    has(Slash("risk", "lock off"), "Safe picks only: off")
    eq(#AD:List(nil, true), 3, "off again")
    Asc.sources = saved
    AD:Forget()
end)

test("the home row shows only on Hardcore characters (or with safe picks on)", function()
    Hardcore(false)
    eq(#HG.Items(), 0, "not hardcore: nothing")
    Hardcore(true)
    HG:Forget()
    local chips = HG.Items()
    assert(#chips >= 2, "journey and panel chips")
    has(chips[1].text, "Journey risk:")
    local title, lines = chips[1].tip()
    assert(title and #lines > 0, "tip")
    Hardcore(false)
end)

-- 8057 ----------------------------------------------------------------------
test("retreat spots: capped, nearest first; notes trimmed oldest first", function()
    local list = {}
    for i = 1, 5 do HP.AddSpot(list, 1429, i * 10, 50, "S" .. i, i, 3) end
    eq(#list, 3, "capped"); eq(list[1].name, "S3", "oldest went")
    eq(HP.AddSpot(list, nil, 1, 1), nil, "needs a place")
    local near = HP.OnMap(list, 1429, 49, 50)
    eq(near[1].name, "S5", "nearest"); eq(near[1].n, 3, "its number in the list")
    eq(#HP.OnMap(list, 1436, 1, 1), 0, "other maps left out")
    local notes = { [1] = { at = 1 }, [2] = { at = 3 }, [3] = { at = 2 } }
    eq(HP.TrimNotes(notes, 2), 1, "one went"); eq(notes[1], nil, "the oldest")
    eq(HP.Clean("a|cffhi\nthere", 8), "acffhi t", "no pipes or new lines, cut")
end)

test("the panel's lines say what's known and what isn't", function()
    local lines = HP.Lines({})
    local text = HP.Text(lines)
    has(text, "Where to retreat"); has(text, "No retreat known here"); has(text, "Nothing recorded near you")
    has(text, "No risky step documented")
    text = HP.Text(HP.Lines({ retreats = { "Camp: about 100 yards north" }, town = "Documented: the inn", hazards = { "Hogger killed you here" },
        incidents = { d = 1, c = 2, h = 0 }, prep = { step = 4, rating = "high", missing = { "potions" } }, kit = { ready = 2, known = 4 }, note = "Run west" }))
    has(text, "Camp: about 100 yards north"); has(text, "1 deaths, 2 close calls"); has(text, "Step 4 is risky (high): you have no potions")
    has(text, "Escape kit: 2 of 4 ready"); has(text, "Run west")
end)

test("/ag risk retreat, note and panel", function()
    local oldPoint = R.PlayerPoint
    R.PlayerPoint = function() return 1429, 0.40, 0.50 end
    AetherGuideDB.hcRetreats, AetherGuideDB.hcZoneNotes = nil, nil
    has(Slash("risk", "retreat"), "No retreat spots in this zone")
    has(Slash("risk", "retreat add Goldshire bridge"), "Retreat spot marked")
    eq(#AetherGuideDB.hcRetreats, 1, "kept"); eq(AetherGuideDB.hcRetreats[1].name, "Goldshire bridge", "named")
    has(Slash("risk", "retreat"), "Goldshire bridge")
    has(Slash("risk", "note Run to the bridge, not the farm"), "Note kept")
    eq(AetherGuideDB.hcZoneNotes[1429].text, "Run to the bridge, not the farm", "note")
    has(Slash("risk", "note"), "Run to the bridge")
    Slash("risk", "panel")
    assert(HP:Shown(), "panel shown")
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
    Slash("risk", "panel")
    assert(not HP:Shown(), "panel hidden")
    has(Slash("risk", "retreat remove 1"), "removed")
    eq(#AetherGuideDB.hcRetreats, 0, "gone")
    has(Slash("risk", "note clear"), "Note removed")
    has(Slash("risk", "retreat remove 4"), "Name the spot's number")
    R.PlayerPoint = oldPoint
end)

E.GetActiveStep, E.GetActiveGuide, E.GetGuide = oldStep, oldGuide, oldGet
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
