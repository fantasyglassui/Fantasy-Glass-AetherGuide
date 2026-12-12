-- 8.2 phase 20, reputation mastery: the documented reputation facts and the
-- simulator (RepFacts.lua), the history (RepHistory.lua), the laboratory,
-- planner, conflicts, repeatables, cost, sources and introductions
-- (RepMastery.lua) and the expedition generator (RepExpedition.lua).
-- Run from the repo root: lua5.1 tests/rep_mastery_test.lua
function UnitName(unit) return unit == "player" and "Me" or nil end
function GetRealmName() return "Realm" end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }
local clock = 1000
function GetTime() return clock end
local now = 1700000000
time = function() return now end
local factionNames = { [21] = "Booty Bay", [87] = "Bloodsail Buccaneers", [72] = "Stormwind", [69] = "Darnassus" }
function GetFactionInfoByID(id) return factionNames[id] end
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua", "GuideQuality.lua",
    "EngineeringAudit.lua", "Ascension.lua", "StudioPro.lua", "StudioPublish.lua", "StepDanger.lua", "QuestXP.lua",
    "ZoneRoute.lua", "DataLayer.lua", "GuideGenerator.lua", "GuideGeneratorMore.lua", "RepProgress.lua", "RepMath.lua",
    "Itinerary.lua", "RepCenter.lua", "QuestLearn.lua", "QuestRep.lua", "RepFacts.lua", "RepHistory.lua", "RepMastery.lua",
    "RepExpedition.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local RF, RH, M, EX, RC, QRp, GEN = E.RepFacts, E.RepHistory, E.RepMastery, E.RepExpedition, E.RepCenter, E.QuestRep, E.GuideGen
realPrint("AetherGuide reputation mastery")
assert(RF and RH and M and EX, "the reputation mastery files loaded")
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
H.player.race = "Dwarf"

local printed = {}
local function quiet(fn)
    printed = {}
    print = function(s) printed[#printed + 1] = tostring(s) end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
    return table.concat(printed, "\n")
end
local function has(hay, needle) assert(hay:find(needle, 1, true), ("missing %q in:\n%s"):format(needle, hay)) end
local function hasnt(hay, needle) assert(not hay:find(needle, 1, true), ("unexpected %q in:\n%s"):format(needle, hay)) end
local function joined(lines) return table.concat(lines, "\n") end

-- Your standings.
local standings = {}
E.RepProgress.Read = function(id) return standings[id] end
QRp.Standings = function()
    local out = {}
    for id, r in pairs(standings) do out[r.name] = { id = id, name = r.name, standing = r.standing, current = r.current, maximum = r.maximum } end
    return out
end
local names = { [201] = "Stranglethorn Fever", [202] = "Supply and Demand", [203] = "Bloodsail Pages", [204] = "Pirate Hats Ahoy",
    [205] = "Horde Errand", [206] = "Honored Errand", [207] = "Far Away" }
E.QuestTitle = function(_, q) return names[tonumber(q)] end
local done = {}
E.IsQuestDone = function(_, q) return done[tonumber(q)] == true end

-- The reference data, as tools/quest_facts.py writes it.
E.QuestFactsData = { questRep = {
    [201] = { r = { 21, 250, 87, -250 }, lv = 35, rl = 30, g = { 1434, 27, 77 } },
    [202] = { r = { 21, 75 }, lv = 40, rl = 35 },
    [203] = { r = { 21, 500 }, p = 1, mn = { 21, 5 } },
    [204] = { r = { 87, 100, 21, -100 }, lv = 44 },
    [205] = { r = { 72, 50 }, sd = "H" },
    [206] = { r = { 21, 10 }, mn = { 21, 6 }, lv = 45 },
    [207] = { r = { 21, 40 }, lv = 20, rl = 15, g = { 1434, 30, 30 } },
} }

-- A pack: Booty Bay's quests, a repeatable hand-in and a vendor.
assert(E:RegisterGuide({ id = "endgame_alliance_rep_booty", title = "Booty Bay reputation", pack = "endgame", purpose = "reputation",
    category = "Endgame pack", reputationFactionId = 21, faction = "Alliance", minLevel = 30, maxLevel = 60,
    repQuests = { { 201, 250 }, { 202, 75 } },
    steps = {
        { action = "ACCEPT", questId = 201, zoneMapId = 1434, x = 27, y = 77 },
        { action = "TURNIN", questId = 201, zoneMapId = 1434, x = 27, y = 77 },
        { action = "ACCEPT", questId = 202, zoneMapId = 1434, x = 28, y = 76 },
        { action = "TURNIN", questId = 202, zoneMapId = 1434, x = 28, y = 76 },
        { action = "CHECKLIST", zoneMapId = 1434, x = 26, y = 73, optional = true,
          repTurnins = { { questId = 9001, factionId = 21, rep = 25, items = { { 4306, 10 } }, upTo = 8 } } },
        { action = "BUY", itemId = 5000, count = 1, zoneMapId = 1434, x = 28, y = 75, optional = true,
          repReward = { factionId = 21, standing = 6 }, note = "Buy the Booty Bay cloak." },
    } }))
-- Another faction for planning: Stormwind's quest 207 is also Booty Bay's.
assert(E:RegisterGuide({ id = "mounts_alliance_sw", title = "Stormwind", pack = "mounts_pets", category = "Mounts", faction = "Alliance",
    minLevel = 10, maxLevel = 60, steps = {
        { action = "TURNIN", questId = 207, zoneMapId = 1453, x = 50, y = 50, repGoal = { factionId = 72, standing = 8 } },
    } }))
RF.ForgetNames()
RF.Forget()

test("the index: gains, losses, repeatables and unlocks; the other side's quests left out", function()
    local idx = RF:Index()
    local bb = idx[21]
    eq(#bb.gains, 5, "201, 202, 203, 206, 207")
    eq(#bb.losses, 1, "204 lowers Booty Bay")
    eq(#bb.repeats, 1, "203"); eq(bb.repeats[1].q, 203, "the repeatable")
    eq(#bb.unlocks, 2, "203 needs Friendly, 206 Honored")
    eq(idx[72], nil, "205 is Horde only")
    eq(#idx[87].losses, 1, "201 lowers the Bloodsail")
    eq(RF.SideFits({ sd = "H" }, "A"), false, "side"); eq(RF.SideFits({}, "A"), true, "both")
    eq(#RF.Pairs({ 1, 5, 2, 0, 3 }), 1, "a zero and an odd one left out")
end)

test("effects: what you learned beats the packs, the packs beat the documented data", function()
    local fx = RF.Effects(201)
    eq(#fx, 2, "Booty Bay and the Bloodsail")
    local by = {}
    for _, x in ipairs(fx) do by[x.name] = x end
    eq(by["Booty Bay"].source, "pack", "the pack has 201")
    eq(by["Bloodsail Buccaneers"].amount, -250, "a loss only the reference data has")
    eq(by["Bloodsail Buccaneers"].source, "documented", "documented")
    eq(E:ConfidenceLabel(by["Bloodsail Buccaneers"].confidence), "Estimated", "labelled an estimate")
    AetherGuideDB.questLearn = { [201] = { rep = { ["Booty Bay"] = 260 } } }
    by = {}
    for _, x in ipairs(RF.Effects(201)) do by[x.name] = x end
    eq(by["Booty Bay"].amount, 260, "learned"); eq(by["Booty Bay"].source, "learned", "source")
    eq(E:ConfidenceLabel(by["Booty Bay"].confidence), "Verified", "you saw it")
    AetherGuideDB.questLearn = nil
    eq(#RF.Effects(nil), 0, "no quest")
    H.player.race = "Human"
    eq(RF.Adjust(100), 110, "Humans get 10% more"); eq(RF.Adjust(-100), -100, "not on a loss")
    H.player.race = "Dwarf"
    eq(RF.IsRepeatable(203), true, "documented repeatable"); eq(RF.IsRepeatable(202), false, "one-time")
end)

test("QuestRep shows the documented loss under the hand-in", function()
    standings[87] = { name = "Bloodsail Buccaneers", standing = 2, current = 1000, maximum = 3000 }
    local list = QRp:For(201)
    local loss
    for _, x in ipairs(list) do if x.name == "Bloodsail Buccaneers" then loss = x end end
    assert(loss, "the loss is listed")
    eq(loss.amount, -250, "amount"); eq(loss.documented, true, "marked documented")
    has(QRp.Text(loss.name, loss.amount, loss.r, false), "lowers your Hostile standing")
end)

test("the simulator: quests first, then the hand-in, its limits and what's short", function()
    local r = { standing = 5, current = 5900, maximum = 6000 }
    local sim = RF.Simulate(r, 6, { quests = { { label = "a", amount = 50 }, { label = "b", amount = 250 } } })
    eq(#sim.milestones, 1, "one standing"); eq(sim.milestones[1].quests, 1, "the biggest quest is enough"); eq(sim.short, 0, "nothing short")
    sim = RF.Simulate(r, 7, { quests = { { label = "b", amount = 250 } },
        handin = { label = "cloth", gain = 25, items = { { 4306, 10 } } } })
    eq(#sim.milestones, 2, "Honored and Revered")
    eq(sim.milestones[2].handins, math.ceil((12000 - 150) / 25), "hand-ins to Revered")
    eq(sim.milestones[2].items[1].n, sim.milestones[2].handins * 10, "items")
    sim = RF.Simulate(r, 7, { quests = {}, handin = { label = "x", gain = 100, upTo = 6 }, pace = 600 })
    eq(sim.milestones[1].handins, 1, "to Honored"); assert(sim.milestones[2].short > 0, "stops counting at Honored")
    eq(sim.milestones[2].hours, sim.milestones[2].short / 600, "the rest at the pace seen")
    sim = RF.Simulate({ standing = 4, current = 0, maximum = 3000 }, 5, { handin = { label = "x", gain = 100, from = 5 } })
    eq(sim.blocked, "locked", "counts only from Friendly"); eq(sim.short, 3000, "all of it short")
    eq(#RF.Simulate({ standing = 8, current = 10, maximum = 1000 }, 7, {}).milestones, 0, "past the goal")
    eq(RF.Simulate({ standing = 5 }, 6, {}), nil, "no points read")
    eq(RF.StandingAt(RF.Start(6)), 6, "ladder"); eq(RF.Points({ standing = 5, current = 10 }), 45010, "points")
end)

test("laboratory: hand-ins by reputation per item and per gold seen; time only when seen", function()
    standings[21] = { name = "Booty Bay", standing = 5, current = 1000, maximum = 6000 }
    E.AuctionPrices = { Price = function(_, id) if id == 4306 then return 2000 end end }
    local hit = RF:Find("booty")
    eq(hit.fid, 21, "found by name"); assert(hit.f, "and its /ag reps entry")
    local text = joined(M:LabLines(hit))
    has(text, "Reputation efficiency for Booty Bay")
    has(text, "2.5 reputation an item")
    has(text, "Estimated")
    has(text, "Time is only what you were seen to take")
    hasnt(text, "an hour")
    E.AuctionPrices = nil
    eq(joined(M:LabLines(nil)):find("Which faction", 1, true) ~= nil, true, "no faction")
end)

test("simulator lines and the milestone text", function()
    local text = joined(M:SimLines(RF:Find("Booty Bay"), 7))
    has(text, "Booty Bay, from Friendly 1000/6000 to Revered:")
    has(text, "Honored: after")
    has(text, "hand-ins of")
    text = joined(M:SimLines({ fid = 69, name = "Darnassus" }, 8))
    has(text, "you haven't met them yet")
end)

test("conflicts: quests that lower a faction and its quests that lower another", function()
    local text = joined(M:ConflictLines(RF:Find("Bloodsail")))
    has(text, "Opposing effects for Bloodsail Buccaneers:")
    has(text, "Stranglethorn Fever: -250")
    has(text, "(raises Booty Bay +250)")
    text = joined(M:ConflictLines(RF:Find("Booty Bay")))
    has(text, "Pirate Hats Ahoy: -100")
    has(text, "of its quests lower another faction")
    text = joined(M:ConflictLines(nil))
    has(text, "Factions that quests are documented to lower:")
    has(text, "Bloodsail Buccaneers: 1 quests")
end)

test("repeatables: the pack's hand-in and the documented quest, with limits and places", function()
    local text = joined(M:RepeatLines(RF:Find("Booty Bay")))
    has(text, "+25, takes 10 ")
    has(text, "Bloodsail Pages: +500, from Friendly")
    has(text, "in Booty Bay reputation")
    text = joined(M:RepeatLines(nil))
    has(text, "Booty Bay: 2, best Bloodsail Pages +500")
    eq(RF.BestRepeat({ { gain = 10 }, { gain = 50, upTo = 5 } }, 5).gain, 10, "one that stopped counting is passed over")
    eq(RF.BestRepeat({ { gain = 10 }, { gain = 50, from = 6 } }, 5).gain, 10, "one that doesn't count yet is passed over")
end)

test("cost: what a reward's standing takes, with the hand-ins", function()
    local text = joined(M:CostLines(RF:Find("Booty Bay"), ""))
    has(text, "What Booty Bay's rewards take:")
    has(text, "(Honored): 5000 to go")
    text = quiet(function() RC:Slash("cost booty bay nothing like it") end)
    has(text, "No reward by that name")
end)

test("sources: quests, hand-ins and kills side by side", function()
    local text = joined(M:SourceLines(RF:Find("Booty Bay")))
    has(text, "Quests: 4 left give +375")
    has(text, "Turn-ins and repeatable quests: 2")
    has(text, "the data has no amounts")
end)

test("introductions: the first quests by level with their givers", function()
    standings[21] = nil
    local intro = RF:Intro(21)
    eq(intro.first[1].q, 207, "the lowest level first")
    eq(intro.first[1].giver.map, 1434, "giver's place")
    eq(intro.unlocks[6], 1, "a quest at Honored")
    local text = joined(M:IntroLines(RF:Find("Booty Bay")))
    has(text, "How Booty Bay starts:")
    has(text, "Level 15: Far Away")
    has(text, "At Honored: 1 quests open up.")
    standings[21] = { name = "Booty Bay", standing = 5, current = 1000, maximum = 6000 }
end)

test("planner: quests that count for two factions and ones that hurt another", function()
    local hits = { RF:Find("Booty Bay"), RF:Find("Bloodsail") }
    local c = M:Combine(hits)
    eq(#c.hurts >= 1, true, "a Booty Bay quest lowers the Bloodsail")
    local text = joined(M:PlanLines(hits))
    has(text, "Planning Booty Bay, Bloodsail Buccaneers together:")
    has(text, "Quests that lower another of them")
    standings[72] = { name = "Stormwind", standing = 5, current = 0, maximum = 6000 }
    text = joined(M:PlanLines({ RF:Find("Booty Bay"), RF:Find("Stormwind") }))
    has(text, "count for more than one")
    has(text, "Far Away: Booty Bay +40, Stormwind")
    eq(#M:PlanLines({}), 1, "nothing to plan")
end)

test("history: off by default, then gains by kind, milestones, the pace and the caps", function()
    eq(RH.On(), false, "off by default")
    eq(RH:Gained("Your Booty Bay reputation has increased by 25."), false, "nothing kept while off")
    eq(AetherGuideDB.repHistory, nil, "no store")
    E:SetSetting("repHistoryRecord", true)
    E.QuestLearn.last = { id = 203, at = clock }
    assert(RH:Gained("Your Booty Bay reputation has increased by 500.", clock, now))
    local c = RH.Mine()
    eq(c.log[1].k, "repeat", "a repeatable just handed in"); eq(c.log[1].q, 203, "which quest")
    E.QuestLearn.last = { id = 202, at = clock - 100 }
    for i = 0, 6 do assert(RH:Gained("Your Booty Bay reputation has increased by 5.", clock, now + i * 60)) end
    eq(c.log[2].k, "other", "long after a turn-in: kills or other")
    assert(RH:Gained("Your Bloodsail Buccaneers reputation has decreased by 25.", clock, now))
    eq(c.log[#c.log].a, -25, "a loss")
    eq(math.floor(RH:Pace("Booty Bay", "other") + 0.5), math.floor(35 / 360 * 3600 + 0.5), "pace over the stretch")
    eq(RH.PaceIn({ x = { log = { { n = "A", k = "other", a = 5, at = 0 } } } }, "A", "other"), nil, "a stretch too short")
    -- A standing higher than last time is a milestone.
    eq(RH:Snapshot(true, now), 0, "first look")
    standings[21].standing = 6
    eq(RH:Snapshot(true, now + 10), 1, "reached Honored")
    local text = joined(RH:Lines("Booty Bay"))
    has(text, "Me-Realm: Honored")
    has(text, "reached Honored on")
    has(text, "+500 from repeatable quests")
    text = joined(RH:Lines(nil))
    has(text, "Booty Bay: reached Honored on")
    standings[21].standing = 5
    for i = 1, RH.KEEP + 10 do RH.Push(c.log, { at = i }) end
    eq(#c.log, RH.KEEP, "kept to the cap")
    for i = 1, RH.MAX_CHARS + 2 do AetherGuideDB.repHistory["Alt" .. i] = { at = i, f = {}, log = {} } end
    UnitName = function() return "Newcomer" end
    RH:Gained("Your Booty Bay reputation has increased by 5.", clock, now)
    local n = 0
    for _ in pairs(AetherGuideDB.repHistory) do n = n + 1 end
    eq(AetherGuideDB.repHistory.Alt1, nil, "the oldest character made room")
    UnitName = function(unit) return unit == "player" and "Me" or nil end
    local HB = E.HistoryBounds
    if HB then eq(HB ~= nil, true, "bounds") end
end)

test("the command: new words, old words still work, history on and off", function()
    local text = quiet(function() RC:Slash("help") end)
    has(text, "/ag reps lab <faction>")
    text = quiet(function() RC:Slash("lab booty bay") end)
    has(text, "Reputation efficiency for Booty Bay")
    text = quiet(function() RC:Slash("sim booty bay exalted") end)
    has(text, "to Exalted")
    text = quiet(function() RC:Slash("daily booty") end)
    has(text, "Repeatable reputation for Booty Bay")
    text = quiet(function() RC:Slash("intro booty") end)
    has(text, "How Booty Bay starts")
    text = quiet(function() RC:Slash("sources booty") end)
    has(text, "Where Booty Bay reputation comes from")
    text = quiet(function() RC:Slash("conflicts") end)
    has(text, "documented to lower")
    text = quiet(function() RC:Slash("history off") end)
    has(text, "Reputation history off")
    eq(RH.On(), false, "turned off")
    text = quiet(function() RC:Slash("history on") end)
    eq(RH.On(), true, "turned on")
    text = quiet(function() RC:Slash("history clear") end)
    eq(AetherGuideDB.repHistory, nil, "forgotten")
    text = quiet(function() RC:Slash("goal booty bay exalted") end)
    has(text, "Goal for Booty Bay: Exalted.")
    text = quiet(function() RC:Slash("") end)
    has(text, "Reputation, closest goal first:")
    has(E.slashCommands.reps.help, "expedition")
    local rows = {}
    E.ActivityPages.repx("repx:lab:Booty Bay", rows, function() end)
    has(rows[2].text, "Reputation efficiency")
    rows = {}
    E.ActivityPages.reputation("reputation", rows, function() end)
    has(rows[#rows].text, "history")
end)

test("expedition: a validated draft in stages with the hand-in count", function()
    standings[21] = { name = "Booty Bay", standing = 4, current = 0, maximum = 3000 }
    AetherGuideDB.guideDrafts = nil
    local g, err = EX:Make(RF:Find("Booty Bay"), 6)
    assert(g, err)
    eq(g.generated.kind, "expedition", "kind")
    eq(g.generated.reviewed, false, "not reviewed")
    local text = {}
    for _, s in ipairs(g.steps) do text[#text + 1] = (s.action or "") .. " " .. tostring(s.note or s.questId) end
    text = table.concat(text, "\n")
    has(text, "Stage 1 of 4: meet the faction")
    has(text, "Stage 2 of 4: quests")
    has(text, "Hand in ")
    has(text, "times to reach Honored")
    has(text, "Stage 4 of 4: rewards")
    has(g.generated.note, "Quests here lower Bloodsail Buccaneers")
    has(g.generated.note, "Guide checks:")
    local ok = E:ValidateRouteData(g)
    eq(ok, true, "reads back as a route")
    local seen = {}
    for _, s in ipairs(g.steps) do
        if s.action == "ACCEPT" then assert(not seen[s.questId], "a quest only once"); seen[s.questId] = true end
    end
    -- Through the generator and /ag reps expedition: saved to the drafts.
    quiet(function() RC:Slash("expedition booty bay honored") end)
    eq(#GEN.Drafts(), 1, "saved")
    local none, why = EX:Make(nil)
    eq(none, nil, "no faction"); has(why, "No faction")
    none, why = EX:Make({ fid = 69, name = "Darnassus" }, 8)
    eq(none, nil, "nothing placed"); has(why, "place nothing")
end)

test("home: your goals with their next milestone, and a warning when the route ahead lowers one", function()
    standings[21] = { name = "Booty Bay", standing = 5, current = 1000, maximum = 6000 }
    standings[87] = { name = "Bloodsail Buccaneers", standing = 2, current = 1000, maximum = 3000 }
    RC:SetGoal(RF:Find("Booty Bay").f, 7)
    local items = M.HomeItems()
    assert(#items >= 1, "an item")
    has(items[1].text, "Booty Bay - Honored: after")
    -- Searching the repeatables.
    local res = E:KnowledgeSearch("pages")
    local found = false
    for _, r in ipairs(res or {}) do if r.title == "Bloodsail Pages" then found = true end end
    eq(found, true, "found by name")
end)

H.done()
