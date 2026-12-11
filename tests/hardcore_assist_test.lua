-- 6.0 phase 04 (Hardcore assistance): readiness, survival history, escape
-- kit, hazard map, recovery route, risk against reward, danger calibration.
-- Run from the repo root: lua5.1 tests/hardcore_assist_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "StepDanger.lua", "DeathReport.lua",
    "HardcoreCompanion.lua", "HardcoreSafeWay.lua", "HardcoreTravel.lua", "DangerEvidence.lua", "HardcoreStyle.lua",
    "SurvivalHistory.lua", "HazardMap.lua", "HardcoreReadiness.lua", "RecoveryRoute.lua", "RiskReward.lua",
    "DangerCalibration.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SH, HM, HR, RC, RW, DC = Engine.SurvivalHistory, Engine.HazardMap, Engine.HardcoreReadiness,
    Engine.RecoveryRoute, Engine.RiskReward, Engine.DangerCalibration
print("AetherGuide hardcore assistance")

local function near(a, b, what) assert(math.abs(a - b) < 1e-6, ("%s: expected %s, got %s"):format(what, b, a)) end

-- 6026 ---------------------------------------------------------------------
test("a close call starts low in a fight and ends when you're safe or the fight is over", function()
    local where = { zone = "Westfall" }
    local s, done = SH.Watch(nil, 0.5, true, 0.2, 1, where)
    eq(s, nil, "not low"); eq(done, nil, "nothing")
    s, done = SH.Watch(nil, 0.15, false, 0.2, 1, where)
    eq(s, nil, "low out of a fight isn't a close call (a fall, a debuff)")
    local made = 0
    s = SH.Watch(nil, 0.15, true, 0.2, 1, function() made = made + 1; return where end)
    eq(made, 1, "where is read once, when it starts"); eq(s.where.zone, "Westfall", "where")
    s, done = SH.Watch(s, 0.08, true, 0.2, 2)
    eq(done, nil, "still on"); near(s.low, 0.08, "lowest kept")
    s, done = SH.Watch(s, 0.3, true, 0.2, 3)
    eq(done, nil, "not safe yet")
    s, done = SH.Watch(s, 0.3, false, 0.2, 4)
    eq(s, nil, "over"); near(done.low, 0.08, "the finished close call with its lowest health")
    local s2 = SH.Watch(nil, 0.1, true, 0.2, 1, where)
    local _, d2 = SH.Watch(s2, 0.6, true, 0.2, 2)
    assert(d2, "back over half health ends it too")
end)

test("the history is off until you turn it on, capped and summed up", function()
    AetherGuideCharDB.survivalHistory = nil
    eq(SH:Add({ k = "close" }), nil, "off: nothing kept")
    Engine:SetSetting("keepSurvivalHistory", true)
    local list = {}
    for i = 1, 5 do SH.Push(list, { n = i }, 3) end
    eq(#list, 3, "capped"); eq(list[1].n, 3, "oldest dropped")
    local events = {
        { k = "close", by = "Hogger", bl = 11, be = true, zone = "Elwynn Forest", low = 0.05 },
        { k = "close", by = "Riverpaw Gnoll", zone = "Westfall", low = 0.15 },
        { k = "death", by = "Hogger", zone = "Elwynn Forest" },
        { k = "level", lvl = 12 }, { k = "zone", zone = "Westfall" }, { k = "guide", text = "Elwynn" },
    }
    local sum = SH.Summary(events)
    eq(sum.close, 2, "close calls"); eq(sum.deaths, 1, "deaths")
    eq(sum.causes[1].name, "Hogger", "deadliest first"); eq(sum.zones[1].name, "Elwynn Forest", "riskiest zone")
    eq(sum.survived[1].by, "Hogger", "toughest fight: lowest health")
    eq(sum.levels, 1, "levels"); eq(sum.newZones, 1, "zones"); eq(sum.guides, 1, "guides")
    eq(SH.Text(events[1]), "Survived Hogger (elite, level 11) at 5% health in Elwynn Forest", "close call line")
    eq(SH.Text(events[3]), "Died to Hogger in Elwynn Forest", "death line")
    eq(SH.Text(events[4]), "Reached level 12", "level line")
end)

test("turning it on brings in the close calls already noted", function()
    AetherGuideCharDB.survivalHistory = nil
    AetherGuideCharDB.closeCalls = { { zone = "Westfall", at = 200, map = 1436, x = 50, y = 50, by = "Defias Thug" },
        { zone = "Elwynn Forest", at = 100 } }
    eq(SH:Seed(), 2, "two brought in")
    local ev = SH:Store().events
    eq(ev[1].at, 100, "oldest first"); eq(ev[2].by, "Defias Thug", "cause kept")
    eq(SH:Seed(), 0, "only once")
    AetherGuideCharDB.closeCalls = nil
end)

test("a death after the death report is recorded with its cause and tells the others", function()
    AetherGuideCharDB.survivalHistory = nil
    local heard
    Engine:RegisterCallback("SURVIVAL_INCIDENT", function(ev) heard = ev end)
    local DR = Engine.DeathReport
    DR.hits = { { source = "Hogger", amount = 80, at = 9, spell = "Bash" } }
    DR:OnDeath(10)
    assert(heard and heard.k == "death", "heard")
    eq(heard.by, "Hogger", "the killing blow's source"); eq(heard.spell, "Bash", "and spell")
    eq(#SH:Store().events, 1, "kept (history on)")
end)

-- 6028 ---------------------------------------------------------------------
test("hazards near each other are one place; a death wins over a close call", function()
    local out = HM.Merge({ { kind = "close", x = 10, y = 10, by = "Gnoll" }, { kind = "death", x = 11, y = 10.5, by = "Hogger" },
        { kind = "close", x = 40, y = 40 }, { kind = "patrol", x = 10, y = 10, name = "Mor'Ladim" } })
    eq(#out, 3, "merged one pair")
    eq(out[1].kind, "death", "death wins"); eq(out[1].by, "Hogger", "its cause"); eq(out[1].n, 2, "count")
    eq(out[1].deaths, 1, "deaths"); eq(out[1].close, 1, "close calls")
    eq(out[3].kind, "patrol", "patrols aren't merged")
    local pts = {}
    for i = 1, 12 do pts[i] = { x = i, y = 0 } end
    local s = HM.Sample(pts, 5)
    eq(#s, 5, "five along the path"); eq(s[1].x, 1, "first"); eq(s[5].x, 12, "last")
    local by = HM.ByDistance({ { x = 50, y = 50 }, { x = 11, y = 10 } }, 10, 10)
    eq(by[1].x, 11, "nearest first")
    eq(HM.Text({ kind = "patrol", name = "Mor'Ladim", rank = 1, level = 35 }), "Mor'Ladim patrols here (elite, level 35)", "patrol text")
end)

test("the hazard map collects your deaths on the map", function()
    AetherGuideDB.dangerEvidence = { events = { { k = "d", m = 1429, x = 25, y = 77, by = "Hogger" },
        { k = "c", m = 1429, x = 25.5, y = 77, by = "Hogger" }, { k = "c", m = 1436, x = 5, y = 5 } }, attempts = {}, seen = {} }
    Engine.DangerEvidence:Changed(); HM:Changed()
    local list = HM:OnMap(1429)
    eq(#list, 1, "one place on this map"); eq(list[1].kind, "death", "a death")
    eq(list[1].deaths, 1, "1 death"); eq(list[1].close, 1, "1 close call")
end)

-- 6025, 6027 --------------------------------------------------------------
test("readiness scores level, gear, supplies and escapes, worst fix first", function()
    eq(HR.LevelShare(10, 10), 1, "at level"); near(HR.LevelShare(10, 12), 1 / 3, "two under")
    eq(HR.LevelShare(10, 15), 0, "far under")
    local d, i = HR.GearShares(0.5, 20, 20)
    eq(d, 1, "half durability is fine"); eq(i, 1, "gear at your level")
    d, i = HR.GearShares(0.1, 9, 20)
    eq(d, 0, "nearly broken"); eq(i, 0, "11 item levels behind")
    local score, fixes = HR.Score({
        { key = "level", weight = 30, share = 1 }, { key = "gear", weight = 15, share = 0, fix = "Repair" },
        { key = "itemLevel", weight = 15, share = nil, fix = "unknown" }, { key = "escapes", weight = 25, share = 0.5, fix = "Kit" } })
    eq(score, math.floor((30 + 12.5) / 70 * 100 + 0.5), "unknown parts don't count")
    eq(#fixes, 2, "two fixes"); eq(fixes[1].text, "Repair", "the one losing most first")
    eq((HR.Score({ { weight = 10 } })), nil, "nothing known")
    eq(HR.Verdict(85), "Ready.", "ready")
    local ready, known, missing = HR.Kit({ { ok = true }, { ok = false, id = "bandage" }, { text = "pack" } })
    eq(ready, 1, "ready"); eq(known, 2, "unknown left out"); eq(missing[1].id, "bandage", "missing")
end)

test("the escape kit reads your bags and Hearthstone", function()
    local bag = { [0] = { { itemID = 118, stackCount = 2 }, { itemID = 1251, stackCount = 5 }, { itemID = 6948, stackCount = 1 } } }
    C_Container = {
        GetContainerNumSlots = function(b) return bag[b] and #bag[b] or 0 end,
        GetContainerItemInfo = function(b, s) return bag[b] and bag[b][s] end,
        GetItemCooldown = function() return 0, 0 end,
    }
    local class = { [118] = { 0, 1 }, [1251] = { 0, 7 }, [6948] = { 15, 0 } }
    C_Item.GetItemInfoInstant = function(id) local c = class[id]; if c then return id, "", "", "", 0, c[1], c[2] end end
    C_Item.GetItemCount = function(id) return id == 6948 and 1 or 0 end
    local items = HR:EscapeItems(nil)
    local by = {}
    for _, it in ipairs(items) do by[it.id] = it end
    eq(by.potion.ok, true, "a potion"); assert(by.potion.text:find("Potions: 2", 1, true), by.potion.text)
    eq(by.bandage.ok, true, "bandages"); eq(by.bandage.text, "Bandages: 5", "count")
    eq(by.hearth.ok, true, "Hearthstone ready")
    eq(by.escapes.ok, nil, "no pack: unknown, not missing")
    C_Container = nil
end)

-- 6029 ---------------------------------------------------------------------
test("the way back avoids danger and the spot where it went wrong", function()
    local here = { x = 0, y = 0 }
    local hazards = { { x = 50, y = 0 } }
    assert(not RC.Clear(here, { x = 100, y = 0 }, hazards, 40), "straight through a hazard")
    assert(RC.Clear(here, { x = 0, y = 100 }, hazards, 40), "around it")
    assert(RC.Clear({ x = 45, y = 0 }, { x = 45, y = 100 }, hazards, 40), "a hazard you're leaving doesn't block")
    local cands = { { id = "step", x = 100, y = 0 }, { id = "alt", x = 0, y = 100 } }
    local ranked = RC.Rank(here, nil, cands, hazards, {}, 40)
    eq(ranked[1].id, "alt", "the clear spot wins over this step")
    ranked = RC.Rank(here, nil, { cands[1], { id = "later", x = 50, y = -10 } }, hazards, { { x = 50, y = 80, label = "the way you came" } }, 40)
    eq(ranked[1].id, "step", "a safe point to go by beats a later step that's in the danger")
    eq(ranked[1].via.label, "the way you came", "by the way you came")
    eq(ranked[2].via, nil, "no safe way to the one in the danger")
    ranked = RC.Rank(here, { x = 0, y = 110 }, { { id = "step", x = 0, y = 100 }, { id = "later", x = -100, y = 0 } }, {}, {}, 40)
    eq(ranked[1].id, "later", "back where it went wrong ranks after another clear step")
    eq(ranked[2].back, true, "marked as back where it went wrong")
end)

test("a close call is remembered for the way back", function()
    RC.incident = nil
    Engine:FireEvent("SURVIVAL_INCIDENT", { k = "close", map = 1429, x = 50, y = 50, by = "Hogger" })
    assert(RC:Fresh(), "fresh")
    eq(RC.incident.by, "Hogger", "cause")
end)

-- 6030 ---------------------------------------------------------------------
test("risk against reward: little reward on a deadly quest is a bad deal", function()
    local data = { [1] = { xp = 800, level = 10 }, [2] = { xp = 1000, level = 11 }, [3] = { xp = 1200, level = 9 },
        [4] = { xp = 9000, level = 40 } }
    eq(RW.Usual(data, 10), 1000, "the middle near your level")
    eq(RW.Usual({ [1] = { xp = 5 } }, 10), nil, "too few")
    local r, known = RW.Reward(500, 1000, 0, false, 0)
    near(r, 1.5, "half your usual, nothing else"); eq(known, true, "known")
    eq(RW.Deal("high", 6, r), "bad", "deadly and poor")
    local r2 = RW.Reward(2000, 1000, 1, true, 2)
    eq(r2, 10, "capped at 10")
    eq(RW.Deal("high", 6, r2), "good", "deadly but worth it")
    eq((RW.Reward(nil, 1000, 0, false, 0)), 2, "unknown xp is neither good nor bad")
    eq(RW.Deal("medium", 3, 2), "fair", "fair")
    local g = { steps = { { action = "ACCEPT", questId = 2, pre = { 1 } }, { action = "ACCEPT", questId = 3, pre = { 1, 9 } },
        { action = "ACCEPT", questId = 2, pre = { 1 } } } }
    eq(RW.Opens(g, 1), 2, "opens two quests")
    eq(RW.Gives({ xp = 1200, upgrade = true, opens = 2 }):find("an upgrade", 1, true) ~= nil, true, "words")
end)

-- 6032 ---------------------------------------------------------------------
test("danger calibration needs enough quests and stays within bounds", function()
    eq((DC.Factor({ low = 5 }, { low = 3 })), 1, "too few quests: no change")
    local f = DC.Factor({ low = 20, medium = 20, high = 5 }, { low = 4, medium = 8, high = 3 })
    assert(f > 1.2, "much more trouble than usual raises it: " .. f)
    local g = DC.Factor({ low = 40, medium = 30, high = 10 }, {})
    assert(g < 1 and g >= DC.MIN_F, "clean play lowers it: " .. g)
    eq(DC.Factor({ low = 100 }, { low = 100 }), DC.MAX_F, "capped")
    eq(DC.Style(1.3), "careful", "careful"); eq(DC.Style(0.7), "bold", "bolder"); eq(DC.Style(1), "balanced", "balanced")
    eq(DC.Gap({ 2, 3, 1 }), nil, "too few gaps")
    eq(DC.Gap({ 2, 3, 1, 2, 5 }), 2, "the middle gap")
    eq(DC.Gap({ -1, 0, -2, 0, 0 }), 1, "at least one level")
end)

test("quests count once and trouble counts under its rating", function()
    local s = { tries = {}, hits = {}, gaps = {}, seen = {}, seenList = {} }
    eq(DC.CountTry(s, "100|", "high"), true, "counted")
    eq(DC.CountTry(s, "100|", "high"), false, "once")
    DC.CountHit(s, "death", "high", 3)
    DC.CountHit(s, "close", "high")
    eq(s.tries.high, 1, "tries"); eq(s.hits.high, 3, "a death counts double"); eq(s.gaps[1], 3, "gap")
end)

test("with it on, the danger score is multiplied by your factor", function()
    Engine:SetSetting("personalDanger", true)
    local step = { action = "COMPLETE", questId = 999, warn = "careful", zoneMapId = 1429, x = 1, y = 1 }
    local SD = Engine.StepDanger
    DC.factor = 1
    local _, base = SD:Rate(step)
    DC.factor = 1.5
    local _, more = SD:Rate(step)
    near(more, base * 1.5, "raised")
    eq(DC:BaseRating(step), (SD.Rating(base)), "learning reads the score without it")
    Engine:SetSetting("personalDanger", false)
    local _, off = SD:Rate(step)
    near(off, base, "off: unchanged")
    DC.factor = 1
end)

H.done()
