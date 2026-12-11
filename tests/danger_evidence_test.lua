-- 5.0 #81-84 (DangerEvidence.lua): danger from deaths and close calls.
-- Run from the repo root: lua5.1 tests/danger_evidence_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "StepDanger.lua", "DeathReport.lua",
    "HardcoreTravel.lua", "DangerEvidence.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local DE = Engine.DangerEvidence
print("AetherGuide danger evidence")

local function near(a, b, what) assert(math.abs(a - b) < 1e-6, ("%s: expected %s, got %s"):format(what, b, a)) end

local events = {
    { k = "d", q = 100, o = "Kill Hogger", m = 1429, x = 25, y = 77, by = "Hogger", bl = 11, be = true },
    { k = "c", q = 100, o = "Kill Hogger", m = 1429, x = 26, y = 77, by = "Hogger" },
    { k = "c", q = 100, m = 1429, x = 40, y = 40, by = "Riverpaw Gnoll", bl = 9 },
    { k = "d", q = 200, m = 1436, x = 50, y = 50, by = "the world", env = true },
}

test("deaths and close calls add up per quest, objective and enemy", function()
    local agg = DE.Aggregate(events, { ["100"] = 5, ["100|Kill Hogger"] = 4 }, {
        Hogger = { level = 11, elite = true, spots = { { m = 1429, x = 30, y = 80 } } } })
    local q = agg.quests["100"]
    eq(q.deaths, 1, "deaths"); eq(q.close, 2, "close calls"); eq(q.attempts, 5, "tries")
    eq(DE.TopKiller(q), "Hogger", "Hogger did most")
    local o = agg.objectives["100|Kill Hogger"]
    eq(o.deaths, 1, "objective deaths"); eq(o.close, 1, "objective close calls")
    local h = agg.enemies.Hogger
    eq(h.deaths, 1, "Hogger kills"); eq(h.close, 1, "Hogger close calls"); eq(h.elite, true, "elite"); eq(h.level, 11, "level")
    eq(#h.spots, 2, "the death spot and the sighting (the close call was a yard away)")
    eq(agg.enemies["the world"], nil, "falls aren't an enemy")
    eq(agg.quests["200"].deaths, 1, "a fall still counts for its quest")
    eq(#agg.spots, 4, "every spot")
end)

test("evidence is rated per try and weighs more as it grows", function()
    local rec = { deaths = 1, close = 0, attempts = 5 }
    near(DE.Rate(rec), 0.2, "1 death in 5 tries")
    near(DE.EvidencePoints(rec), 5, "is high")
    eq(DE.Tries({ deaths = 2, close = 1, attempts = 0 }), 3, "at least every death and close call")
    local p0, w0 = DE.Blend(3, nil)
    eq(p0, 3, "no evidence: the shipped score"); eq(w0, 0, "no weight")
    local _, small = DE.Blend(3, { deaths = 0, close = 0, attempts = 2 })
    local _, big = DE.Blend(3, { deaths = 0, close = 0, attempts = 60 })
    assert(big > small and big > 0.9, "more tries weigh more")
    local safe = DE.Blend(6, { deaths = 0, close = 0, attempts = 60 })
    assert(safe < 1, "many safe tries bring a high shipped score down")
    local deadly = DE.Blend(0, { deaths = 6, close = 0, attempts = 12 })
    assert(deadly > 5, "half the tries died: high whatever was shipped")
end)

test("the step danger score takes the evidence in", function()
    AetherGuideDB.dangerEvidence = { events = { events[1] }, attempts = { ["100"] = 2 }, seen = {} }
    DE:Changed()
    local rating, points, why = Engine.StepDanger:Rate({ action = "COMPLETE", questId = 100 })
    eq(rating, "medium", "one death in 2 tries"); assert(points > 2, "points")
    eq(why[#why], "1 death in 2 tries", "the reason")
    AetherGuideDB.dangerEvidence.events[2] = events[1]
    AetherGuideDB.dangerEvidence.attempts["100"] = 4
    DE:Changed()
    eq((Engine.StepDanger:Rate({ action = "COMPLETE", questId = 100 })), "high", "2 deaths in 4 tries")
    local line = DE.KillerLine(DE:StepRecord({ questId = 100 }), DE:Stats().enemies.Hogger)
    assert(line:find("Hogger (elite, level 11) killed 2", 1, true), line)
    eq(DE.KillerLine({ deaths = 0, close = 0, attempts = 3, killers = {} }), nil, "nothing to say")
end)

test("a death from the death report is noted with its killer", function()
    AetherGuideDB.dangerEvidence = nil
    DE:Changed()
    DE.units["Defias Thug"] = { level = 14, elite = false }
    local DR = Engine.DeathReport
    DR.hits = { { at = 99, source = "Defias Thug", amount = 50 } }
    DR:OnDeath(100)
    local ev = AetherGuideDB.dangerEvidence.events[1]
    eq(ev.k, "d", "a death"); eq(ev.by, "Defias Thug", "killer"); eq(ev.bl, 14, "its level")
    eq(DE.TopSource({ { at = 1, source = "A", amount = 5 }, { at = 2, source = "B", amount = 9 }, { at = 3, source = "A", amount = 6 } }, 0), "A", "most damage")
    eq(DE.TopSource({ { at = 1, source = "A", amount = 50 }, { at = 5, source = "B", amount = 9 } }, 4), "B", "only from the start")
end)

test("each character's first try counts once", function()
    AetherGuideDB.dangerEvidence = nil
    AetherGuideCharDB.dangerTried = nil
    local step = { action = "COMPLETE", questId = 300, objective = "Collect 5 eggs" }
    DE:Attempt(step); DE:Attempt(step)
    local s = DE:Store()
    eq(s.attempts["300"], 1, "quest"); eq(s.attempts["300|Collect 5 eggs"], 1, "objective")
    DE:Attempt({ action = "ACCEPT", questId = 301 })
    eq(s.attempts["301"], nil, "only objective steps")
end)

test("spots and paths", function()
    local spots = { { m = 1429, x = 25, y = 77 }, { m = 1429, x = 60, y = 60 }, { m = 1436, x = 25, y = 77 } }
    eq(#DE.SpotsNear(spots, 1429, 26, 78), 1, "one near, same map only")
    eq(DE.PathClear({ { x = 0, y = 0 }, { x = 100, y = 0 } }, { { x = 50, y = 10 } }, 20), false, "passes it")
    eq(DE.PathClear({ { x = 0, y = 0 }, { x = 0, y = 50 }, { x = 100, y = 50 } }, { { x = 50, y = 10 } }, 20), true, "goes around")
    local legs = { { kind = "walk", from = { cont = 0, x = 0, y = 0 }, to = { cont = 0, x = 100, y = 0 } } }
    local h = DE.PlanHits(legs, { { cont = 0, x = 50, y = 30, radius = 45, by = "Hogger", death = true } })
    eq(h and h.by, "Hogger", "the plan walks by a death spot")
    eq(DE.PlanHits(legs, { { cont = 1, x = 50, y = 0, radius = 45 } }), nil, "other continent")
    assert(DE.TravelWarning(h):find("Hogger killed", 1, true), "warning names it")
end)

test("travel hazards leave out the spot you're going to", function()
    AetherGuideDB.dangerEvidence = { events = {
        { k = "d", q = 1, m = 1429, x = 50, y = 10, by = "Hogger" },   -- on the way (world 500, 100)
        { k = "c", q = 1, m = 1429, x = 90, y = 10 },                  -- at the goal
    }, attempts = {}, seen = {} }
    DE:Changed()
    local list = DE:TravelHazards({ cont = 0, x = 100, y = 100 }, { cont = 0, x = 900, y = 100 })
    eq(#list, 1, "only the one on the way"); eq(list[1].by, "Hogger", "Hogger's")
end)

test("hardcore travel goes around a death spot when a checked path does", function()
    local HT = Engine.HardcoreTravel
    local guide = { category = "Hardcore-safe route (12-60)", steps = {} }
    AetherGuideDB.dangerEvidence = { events = { { k = "d", q = 1, m = 1429, x = 50, y = 10, by = "Hogger" } },
        attempts = {}, seen = {} }
    DE:Changed()
    local start, goal = { cont = 0, x = 400, y = 100 }, { cont = 0, x = 600, y = 100 }
    -- Checked nodes: a straight link through the spot, and a way round it.
    AetherGuideCharDB.hardcoreTravel = { hazards = {}, nodes = {
        a = { cont = 0, x = 405, y = 100 }, b = { cont = 0, x = 595, y = 100 },
        n1 = { cont = 0, x = 410, y = 200 }, n2 = { cont = 0, x = 590, y = 200 } },
        edges = { { a = "a", b = "b", kind = "walk", risk = 0 },
            { a = "a", b = "n1", kind = "walk", risk = 0 }, { a = "n1", b = "n2", kind = "walk", risk = 0 },
            { a = "n2", b = "b", kind = "walk", risk = 0 } } }
    local hint = HT:Hint({}, guide, start, goal)
    assert(hint.text:find("around a spot", 1, true), hint.text)
    eq(hint.target.y, 200, "heads for the way round")
    -- Without the way round: the straight path, with a warning naming the killer.
    AetherGuideCharDB.hardcoreTravel.edges = { { a = "a", b = "b", kind = "walk", risk = 0 } }
    hint = HT:Hint({}, guide, start, goal)
    assert(hint.text:find("Hogger killed one of your characters on this way", 1, true), hint.text)
end)

test("a safer option has to be clearly safer", function()
    local opts = { { id = "a", points = 10 }, { id = "b", points = 4 }, { id = "c", points = 8 } }
    eq(DE.SaferOption(opts, "a").id, "b", "the safest")
    eq(DE.SaferOption({ { id = "a", points = 10 }, { id = "b", points = 7 } }, "a"), nil, "not clearly safer")
    eq(DE.SaferOption(opts, "b"), nil, "already safest")
    assert(DE.SaferText({ kind = "choice", option = { id = "w", text = "Westfall" } }):find("Westfall path is safer", 1, true), "names it")
    assert(DE.SaferText({ kind = "optional" }):find("optional", 1, true), "optional")
end)

test("the export has no personal details and reads back", function()
    local agg = DE.Aggregate(events, { ["100"] = 5 }, {})
    local text = DE.Export(agg)
    eq(text:match("^[^\n]+"), DE.EXPORT_HEAD, "header")
    assert(text:find("q;100;1;2;5;Hogger", 1, true), text)
    assert(text:find("e;Hogger;11;1;1;1;1429,25,77", 1, true), text)
    assert(not text:find("Brave", 1, true), "no character names")
    local shipped = DE.ParseExport(text)
    eq(shipped.quests["100"].d, 1, "deaths back"); eq(shipped.quests["100"].a, 5, "tries back")
    eq(shipped.objectives["100|Kill Hogger"].c, 1, "objective back")
    eq(shipped.enemies.Hogger.e, true, "elite back")
    DE.ParseExport(text, shipped)
    eq(shipped.quests["100"].d, 2, "two exports add up")
    local merged = DE.Aggregate({}, {}, {}, shipped)
    eq(merged.quests["100"].deaths, 2, "shipped evidence counts"); eq(merged.enemies.Hogger.level, 11, "with level")
end)

test("enemies are listed deadliest first", function()
    local list = DE.EnemyList(DE.Aggregate(events, {}, {}))
    eq(list[1].name, "Hogger", "a kill first"); eq(list[2].name, "Riverpaw Gnoll", "then close calls")
    eq(DE.Describe("Hogger", 11, true), "Hogger (elite, level 11)", "described")
end)

test("the /ag danger commands run", function()
    AetherGuideDB.dangerEvidence = { events = events, attempts = { ["100"] = 3 }, seen = {} }
    DE:Changed()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 100 }), H.at("COMPLETE", { questId = 100, objective = "Kill Hogger" }) })
    Engine:SelectGuide(g.id)
    local out = {}
    local realPrint = print
    print = function(s) out[#out + 1] = tostring(s) end
    local copied
    Engine.OpenCopyText = function(_, text) copied = text end
    local ok, err = pcall(function() for _, w in ipairs({ "", "quests", "enemies", "export" }) do DE:Command(w) end end)
    print = realPrint
    assert(ok, err)
    local all = table.concat(out, "\n")
    assert(all:find("Hogger (elite, level 11): killed 1, nearly killed 1.", 1, true), all)
    assert(all:find("Most dangerous: Hogger", 1, true), all)
    assert(copied and copied:find("q;100;", 1, true), "export opened to copy")
end)

H.done()
