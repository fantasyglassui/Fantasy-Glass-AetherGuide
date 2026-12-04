-- Start anywhere (#32): the best guide and step from level, zone, quest log and history.
-- Run from the repo root: lua5.1 tests/start_anywhere_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua" })
local test, eq, Engine, at, fire = H.test, H.eq, H.Engine, H.at, H.fire
local onQuest, completed, player = H.onQuest, H.completedQuests, H.player
local SA = Engine.StartAnywhere
print("AetherGuide start anywhere tests")

local function reset(level)
    for _, t in ipairs({ onQuest, completed, H.readyQuests }) do for k in pairs(t) do t[k] = nil end end
    Engine.completedQuests = {}
    AetherGuideCharDB.skippedSteps, AetherGuideCharDB.guideProgress = {}, {}
    AetherGuideCharDB.activeGuideId, AetherGuideCharDB.stepIndex, AetherGuideCharDB.startOffer = nil, 1, nil
    Engine.knownLevel = nil
    player.level, player.map, player.faction = level or 10, 1429, "Alliance"
    SA.askedThisSession = false
    Engine:HideRouteNotice()
end
local function done(q) completed[q] = true; Engine.completedQuests[q] = true end

-- A guide of n quests (accept, do, turn in), ids base+1..base+n, in zone map.
local function questGuide(id, base, n, lo, hi, map, extra)
    local steps = {}
    for k = 1, n do
        local q = base + k
        steps[#steps + 1] = { action = "ACCEPT", questId = q, zoneMapId = map, x = 50, y = 50, minLevel = lo + math.floor((hi - lo) * (k - 1) / n) }
        steps[#steps + 1] = { action = "COMPLETE", questId = q, zoneMapId = map, x = 50, y = 50 }
        steps[#steps + 1] = { action = "TURNIN", questId = q, zoneMapId = map, x = 50, y = 50 }
    end
    local g = { id = id, title = id, category = "Complete Campaign (12-60)", faction = "Alliance", minLevel = lo, maxLevel = hi, steps = steps }
    for k, v in pairs(extra or {}) do g[k] = v end
    assert(Engine:RegisterGuide(g))
    return g
end

local A = questGuide("sa_a_1_12", 1000, 20, 1, 12, 1429, { nextGuideId = "sa_b_12_20" })
local B = questGuide("sa_b_12_20", 2000, 20, 12, 20, 1436, { nextGuideId = "sa_c_20_30" })
local C = questGuide("sa_c_20_30", 3000, 20, 20, 30, 1431)
questGuide("sa_horde_12_20", 4000, 20, 12, 20, 1413, { faction = "Horde" })

-- Only these guides count here (others come from other harness tests? none, but be sure).
test("passed point: one stray quest far ahead doesn't skip everything before it", function()
    reset(14)
    for k = 1, 8 do done(2000 + k) end
    done(2018)
    eq(SA:DensePassedPoint(B), 24, "after the 8th turn-in (step 24), not the 18th")
    for k = 9, 14 do done(2000 + k) end
    eq(SA:DensePassedPoint(B), 54, "the stray counts once the quests before it are done")
end)

test("level 22 with nothing done: the 20-30 guide from the start", function()
    reset(22)
    local s = SA:Suggest()
    eq(s.guide.id, "sa_c_20_30", "guide")
    eq(s.idx, 1, "step")
end)

test("level 15 with half of the 12-20 guide done: picks up where you left off", function()
    reset(15)
    for k = 1, 10 do done(2000 + k) end
    local s = SA:Suggest()
    eq(s.guide.id, "sa_b_12_20", "guide")
    eq(s.idx, 31, "first quest not done")
end)

test("quests in your log pull towards their guide", function()
    reset(20)
    for k = 1, 12 do done(2000 + k) end
    onQuest[2015], onQuest[2016], onQuest[2017] = true, true, true
    local s = SA:Suggest()
    eq(s.guide.id, "sa_b_12_20", "guide with your quests")
    assert(s.why[1]:find("3 of your quests", 1, true), s.why[1])
end)

test("other faction's guides and finished guides aren't suggested", function()
    reset(14)
    player.faction = "Alliance"
    for _, r in ipairs(SA:Rank()) do assert(r.guide.id ~= "sa_horde_12_20", "horde guide offered") end
    for k = 1, 20 do done(1000 + k) end
    for _, r in ipairs(SA:Rank()) do assert(r.guide.id ~= "sa_a_1_12", "finished guide offered") end
end)

test("first load: offered, and Go there opens that guide at that step", function()
    reset(16)
    for k = 1, 6 do done(2000 + k) end
    Engine.charDataFresh = true
    AetherGuideCharDB.activeGuideId = "sa_a_1_12" -- what the engine picked by itself
    AetherGuideCharDB.stepIndex = 1
    Engine:FireEvent("ENGINE_READY")
    local n = Engine:GetRouteNotice()
    eq(n and n.id, "start", "offered")
    assert(n.text:find("Welcome", 1, true), n.text)
    n.buttons[2].fn() -- Go there
    local _, idx, guide = Engine:GetActiveStep()
    eq(guide.id, "sa_b_12_20", "guide")
    eq(idx, 19, "step")
    Engine.charDataFresh = false
end)

test("on track: nothing offered", function()
    reset(16)
    for k = 1, 6 do done(2000 + k) end
    Engine:SelectGuide("sa_b_12_20")
    eq(SA:Check("check"), nil, "no offer")
    eq(Engine:GetRouteNotice(), nil, "no notice")
end)

test("far off route: offered; Not now waits a few levels", function()
    reset(25)
    Engine:SelectGuide("sa_a_1_12")
    local s = SA:Check("check")
    eq(s and s.guide.id, "sa_c_20_30", "offered the 20-30 guide")
    Engine:GetRouteNotice().buttons[1].fn() -- Not now
    eq(AetherGuideCharDB.startOffer.level, 25, "remembered for this character")
    SA.askedThisSession = false
    player.level = 26
    eq(SA:Check("check"), nil, "not again one level later")
    player.level = 28
    eq(SA:Check("check") ~= nil, true, "again three levels later")
end)

test("/ag start lists the best places and offers the first", function()
    reset(22)
    Engine:SelectGuide("sa_a_1_12")
    local out = {}
    local realPrint = print
    print = function(s) out[#out + 1] = s end
    Engine.slashCommands.start.fn("", "start")
    print = realPrint
    assert(out[2] and out[2]:find("sa_c_20_30", 1, true), table.concat(out, "\n"))
    eq(Engine:GetRouteNotice().id, "start", "offered")
    -- Asking again when already there says so.
    Engine:GetRouteNotice().buttons[2].fn()
    out = {}
    print = function(s) out[#out + 1] = s end
    Engine.slashCommands.start.fn("", "start")
    print = realPrint
    assert(out[1]:find("already", 1, true), out[1])
end)

test("a brand-new level 1 character isn't asked", function()
    reset(1)
    Engine.charDataFresh = true
    Engine:SelectGuide("sa_a_1_12")
    Engine:FireEvent("ENGINE_READY")
    eq(Engine:GetRouteNotice(), nil, "left where it is")
    Engine.charDataFresh = false
end)

-- A guide with a route choice: option "north" (quests 5001-5010) is the
-- first (default) option, then option "south" (5101-5110), in one step list.
-- Every pickup asks for level 30 only, so the level a step expects comes
-- from where it is on your path.
local function choiceGuide()
    local steps = {}
    for _, o in ipairs({ { id = "north", base = 5000 }, { id = "south", base = 5100 } }) do
        for k = 1, 10 do
            local q = o.base + k
            steps[#steps + 1] = { action = "ACCEPT", questId = q, choice = o.id, zoneMapId = 1440, x = 50, y = 50, minLevel = 30 }
            steps[#steps + 1] = { action = "COMPLETE", questId = q, choice = o.id, zoneMapId = 1440, x = 50, y = 50 }
            steps[#steps + 1] = { action = "TURNIN", questId = q, choice = o.id, zoneMapId = 1440, x = 50, y = 50 }
        end
    end
    local g = { id = "sa_choice_30_40", title = "sa_choice_30_40", category = "Complete Campaign (12-60)", faction = "Alliance", minLevel = 30, maxLevel = 40,
        nextGuideId = "sa_after_40_50", steps = steps,
        choices = { { group = "30-40", text = "Where to go", options = { { id = "north", text = "North" }, { id = "south", text = "South" } } } } }
    assert(Engine:RegisterGuide(g))
    return g
end
local CH = choiceGuide()
questGuide("sa_after_40_50", 5200, 20, 40, 50, 1441)

test("route choice: near the end of your path, the level fits there (other path's steps don't count)", function()
    reset(39)
    AetherGuideCharDB.routeChoices = nil
    for k = 1, 9 do done(5000 + k) end
    local e = SA:ExpectedLevel(CH, 28)
    assert(e >= 38, "expected level at the last quest of your path: " .. e)
    local s = SA:Suggest()
    eq(s.guide.id, "sa_choice_30_40", "guide")
    eq(s.idx, 28, "the last quest of your path")
end)

test("route choice: quests of the path you didn't take don't count as yours", function()
    reset(36)
    AetherGuideCharDB.routeChoices = { sa_choice_30_40 = { ["30-40"] = "north" } }
    for k = 1, 5 do done(5100 + k) end -- done on the south path, but north is picked
    onQuest[5106] = true
    local r = SA:Evaluate(CH)
    eq(r.doneHere, 0, "south turn-ins aren't done here")
    eq(r.inLog, 0, "a south quest in your log isn't one of this path's")
    AetherGuideCharDB.routeChoices = nil
end)

test("route choice: with no pick saved, the path your quests show is used, and Go there keeps it", function()
    reset(35)
    AetherGuideCharDB.routeChoices = nil
    for k = 1, 5 do done(5100 + k) end -- the south path, half done
    local s = SA:Suggest()
    eq(s.guide.id, "sa_choice_30_40", "guide")
    eq(s.idx, 46, "south path, sixth quest")
    eq(s.choices and s.choices["30-40"], "south", "path")
    eq(AetherGuideCharDB.routeChoices, nil, "nothing saved just by looking")
    SA:Apply(s)
    eq(Engine.Branches:GetChoice(CH, "30-40"), "south", "path saved when you go there")
    local _, idx, guide = Engine:GetActiveStep()
    eq(guide.id, "sa_choice_30_40", "active guide")
    eq(idx, 46, "active step")
    AetherGuideCharDB.routeChoices = nil
end)

test("route choice: a path you picked yourself is kept", function()
    reset(35)
    AetherGuideCharDB.routeChoices = { sa_choice_30_40 = { ["30-40"] = "north" } }
    for k = 1, 5 do done(5100 + k) end
    local r = SA:Evaluate(CH)
    eq(r.choices, nil, "no other path suggested")
    eq(r.idx, 1, "north from the start")
    AetherGuideCharDB.routeChoices = nil
end)

H.done()
