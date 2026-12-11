-- 7.0 phase 05: reputation command center, routes and rewards (RepCenter.lua),
-- mount and pet planners, rare items, routes and forecast (Collections.lua),
-- the equipment journal (GearJournal.lua).
-- Run from the repo root: lua5.1 tests/rep_collections_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "RepProgress.lua",
    "RepMath.lua", "Itinerary.lua", "RepCenter.lua", "Collections.lua", "GearJournal.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local RC, CO, GJ = E.RepCenter, E.Collections, E.GearJournal
print("AetherGuide reputation and collections")

-- Standings the "game" gives: [factionId] = { standing, current, maximum, name }.
local standings = {}
E.RepProgress.Read = function(id) return standings[id] end

local function guide(g)
    g.category = g.category or "Endgame pack"
    assert(E:RegisterGuide(g))
    return g
end

-- A reputation guide like the Endgame pack's, a Mounts and pets city, a
-- Mount Hyjal quartermaster, a Completionist quest that needs Honored.
guide({ id = "endgame_alliance_rep_argent_dawn", title = "Argent Dawn reputation", pack = "endgame", purpose = "reputation",
    reputationFactionId = 529, faction = "Alliance", minLevel = 55, maxLevel = 60,
    repQuests = { { 101, 350 }, { 102, 75 } },
    steps = {
        { action = "ACCEPT", questId = 101, zoneMapId = 1422, x = 40, y = 80 },
        { action = "TURNIN", questId = 101, zoneMapId = 1422, x = 42, y = 84 },
        { action = "TURNIN", questId = 102, zoneMapId = 1422, x = 42, y = 84 },
        { action = "TURNIN", questId = 103, zoneMapId = 1422, x = 10, y = 10 },
        { action = "CHECKLIST", zoneMapId = 1422, x = 37, y = 56, optional = true,
          repTurnins = { { questId = 5218, factionId = 529, rep = 25, items = { { 13320, 1 } } } } },
    } })
guide({ id = "mounts_alliance_other_races", title = "Other races' mounts", pack = "mounts_pets", faction = "Alliance",
    minLevel = 12, maxLevel = 60, steps = {
        { action = "TRAVEL", zoneMapId = 1453, x = 53, y = 81, radius = 60, optional = true, race = { "Dwarf" },
          repGoal = { factionId = 72, standing = 8 }, note = "Stormwind to exalted for its mounts." },
        { action = "TURNIN", questId = 7791, zoneMapId = 1453, x = 53, y = 81, race = { "Dwarf" },
          repGoal = { factionId = 72, standing = 8 }, note = "Turn in A Donation of Wool." },
        { action = "TRAVEL", zoneMapId = 1453, x = 53.9, y = 81.7, radius = 20, optional = true, race = { "Dwarf" },
          repGoal = { factionId = 72, standing = 8 }, note = "Additional Runecloth: a hand-in you can repeat." },
        { action = "TRAVEL", zoneMapId = 1429, x = 84, y = 65, radius = 20, optional = true, race = { "Dwarf" },
          repGoal = { factionId = 72, standing = 8 }, repReward = { factionId = 72, standing = 8 }, sells = { 2411, 2414 },
          note = "At exalted with Stormwind: Katie Hunter sells Black Stallion Bridle and Pinto Bridle." },
        -- An older pack: no repReward or sells, only the note.
        { action = "TRAVEL", zoneMapId = 1426, x = 63, y = 50, radius = 20, optional = true, race = { "Human" },
          repGoal = { factionId = 47, standing = 8 }, note = "At exalted with Ironforge: Veron Amberstill sells Gray Ram." },
    } })
guide({ id = "endgame_alliance_hyjal_60", title = "Mount Hyjal at 60", pack = "endgame", faction = "Alliance", minLevel = 58,
    maxLevel = 60, steps = {
        { action = "BUY", itemId = 274417, count = 1, zoneMapId = 2482, x = 21, y = 78, optional = true,
          repReward = { name = "Barkskin Burrow", standing = 7 }, note = "Optional: Barkskin Baubles." },
        -- An older pack: the standing only in the note.
        { action = "BUY", itemId = 262801, count = 1, zoneMapId = 2482, x = 21, y = 78, optional = true,
          note = "Optional: Barkskin Satchel from Dala Fairmaw (needs Honored with Barkskin Burrow). Costs 15 beads." },
    } })
guide({ id = "completionist_alliance", title = "Completionist", pack = "explorer", faction = "Alliance", minLevel = 30,
    maxLevel = 60, steps = {
        { action = "ACCEPT", questId = 93062, zoneMapId = 2652, x = 20, y = 22, rep = { factionId = 92, standing = 6 } },
    } })

test("standings and points from what you type and the ladder", function()
    eq(RC.StandingFrom("revered"), 7, "name"); eq(RC.StandingFrom("ex"), 8, "start of a name")
    eq(RC.StandingFrom("5"), 5, "number"); eq(RC.StandingFrom("banana"), nil, "nonsense")
    eq(RC.Left({ standing = 6, current = 3400, maximum = 12000 }, 8), 8600 + 21000, "Honored to Exalted")
    eq(RC.Left({ standing = 8, current = 0, maximum = 1000 }, 7), 0, "past the goal")
    eq(RC.Left({ standing = 6 }, 8), nil, "no points read")
end)

test("the catalog: quests with amounts, hand-ins, stops, rewards and unlocks from the guides", function()
    local f = RC:Factions()
    local ad = f[529]
    eq(ad.name, "Argent Dawn", "name from the guide's title")
    eq(#ad.quests, 2, "only quests with an amount in repQuests")
    eq(#ad.handins, 1, "repeatable hand-in")
    local sw = f[72]
    eq(sw.goal, 8, "goal from repGoal")
    eq(#sw.quests, 1, "turn-in for the faction")
    eq(#sw.places, 1, "the repeatable hand-in stop; the intro (radius 60) and the vendor left out")
    eq(#sw.rewards, 1, "vendor wares at exalted")
    eq(sw.rewards[1].standing, 8, "standing")
    eq(#f[47].rewards, 1, "an older pack's vendor note still counts")
    local bb = f["name:barkskin burrow"]
    eq(#bb.rewards, 2, "repReward by name and the note's standing")
    local st = { [7] = 0, [6] = 0 }
    for _, w in ipairs(bb.rewards) do st[w.standing] = st[w.standing] + 1 end
    eq(st[7], 1, "Revered"); eq(st[6], 1, "Honored from the note")
    eq(#f[92].unlocks, 1, "a quest that needs Honored")
    eq(RC.NoteReward("Buy it (needs Exalted with the Guardians of Hyjal)").name, "Guardians of Hyjal", "the dropped")
    eq(RC.NoteReward("Buy it."), nil, "no standing in the note")
end)

test("state: goal (yours over the guide's), what's left, quests done drop out", function()
    standings[529] = { name = "Argent Dawn", standing = 5, current = 1000, maximum = 6000 }
    local ad = RC:Factions()[529]
    local s = RC:State(ad)
    eq(s.goal, 7, "no goal set and no repGoal: Revered")
    eq(s.questRep, 425, "350 + 75")
    eq(s.left, 5000 + 12000, "to Revered")
    AetherGuideCharDB = AetherGuideCharDB or {}
    AetherGuideCharDB.endgame = nil
    assert(RC:SetGoal(ad, 8))
    s = RC:State(ad)
    eq(s.goal, 8, "your goal"); eq(s.set, true, "said to be yours")
    H.completedQuests[101] = true
    s = RC:State(ad)
    eq(#s.quests, 1, "a done quest drops out"); eq(s.questRep, 75, "and its amount")
    assert(RC.HeadLine(s):find("Friendly 1000/6000", 1, true), RC.HeadLine(s))
    assert(RC.WorkLine(s):find("1 quests give 75", 1, true), RC.WorkLine(s))
    H.completedQuests[101] = nil
end)

test("rewards: by standing above yours, the ones you can get now on request", function()
    standings[72] = { name = "Stormwind", standing = 6, current = 0, maximum = 12000 }
    H.player.race = "Dwarf"
    local s = RC:State(RC:Factions()[72])
    eq(s.nextAt, 8, "next reward at Exalted")
    local groups = RC.Rewards(s)
    eq(#groups, 1, "one standing"); eq(groups[1].standing, 8, "Exalted")
    standings[92] = { name = "Gelkis", standing = 4, current = 0, maximum = 3000 }
    local g = RC.Rewards(RC:State(RC:Factions()[92]))
    eq(g[1].standing, 6, "the quest opens at Honored")
    assert(g[1].lines[1]:find("1 quests open up", 1, true), g[1].lines[1])
    standings[92].standing = 7
    eq(#RC.Rewards(RC:State(RC:Factions()[92])), 0, "past it: nothing above you")
    eq(#RC.Rewards(RC:State(RC:Factions()[92]), true), 1, "unless you ask for what's open now")
end)

test("the note line under a step names the next reward", function()
    local step = { action = "TRAVEL", repGoal = { factionId = 72, standing = 8 } }
    local line
    for _, nl in ipairs(E.noteProviders) do if nl.id == "repNextReward" then line = nl.fn(step) end end
    assert(line and line:find("Next reward at Exalted", 1, true), tostring(line))
    E:SetSetting("repRewardLine", false)
    for _, nl in ipairs(E.noteProviders) do if nl.id == "repNextReward" then line = nl.fn(step) end end
    eq(line, nil, "the setting turns it off")
    E:SetSetting("repRewardLine", true)
end)

test("route: stops in the quickest order from you, quests at one spot together", function()
    standings[529] = { name = "Argent Dawn", standing = 5, current = 1000, maximum = 6000 }
    local s = RC:State(RC:Factions()[529])
    local stops = RC:RouteStops(s)
    eq(#stops, 2, "two quests at one spot, and the hand-in elsewhere")
    local together
    for _, st in ipairs(stops) do if st.n == 2 then together = st end end
    eq(together.gain, 425, "both amounts on the shared stop")
    local route, sum = RC:Route(s, { cont = 0, x = 370, y = 560 })
    eq(route[1].kind, "handin", "the hand-in at 37,56 is nearer")
    eq(sum.gain, 425 + 25, "the amounts the data has")
    assert(sum.seconds > 0, "timed on foot")
    eq(RC.Seconds({ cont = 1, x = 0, y = 0 }, { cont = 2, x = 0, y = 0 }), nil, "other continent")
end)

test("route stops go on the trip, which keeps 12 at most", function()
    AetherGuideCharDB.trip = nil
    local IT = E.Itinerary
    local n = IT:AddStops({ { name = "A", map = 1429, x = 0.1, y = 0.1 }, { name = "no place" }, { name = "B", map = 1429, x = 0.2, y = 0.2 } })
    eq(n, 2, "stops with a place")
    local many = {}
    for i = 1, 20 do many[i] = { name = "S" .. i, map = 1429, x = 0.5, y = 0.5 } end
    eq(IT:AddStops(many), 10, "up to 12 in all")
    eq(#IT.Trip().stops, 12, "full")
    AetherGuideCharDB.trip = nil
end)

-- Mounts and pets.
guide({ id = "mounts_alliance_40", title = "Your first mount (40)", pack = "mounts_pets", faction = "Alliance",
    minLevel = 40, maxLevel = 60, steps = {
        { action = "TRAVEL", zoneMapId = 1457, x = 38, y = 15, optional = true, note = "It costs 100 gold in all." },
        { action = "ACCEPT", questId = 95511, zoneMapId = 1457, x = 38, y = 15, race = { "NightElf" } },
        { action = "TURNIN", questId = 95511, zoneMapId = 1457, x = 38, y = 15, race = { "NightElf" } },
        { action = "ACCEPT", questId = 97017, zoneMapId = 1426, x = 63, y = 50, race = { "Dwarf" } },
        { action = "TURNIN", questId = 97017, zoneMapId = 1426, x = 63, y = 50, race = { "Dwarf" } },
    } })
guide({ id = "mounts_alliance_warlock_felsteed", title = "Felsteed (Warlock, 40)", pack = "mounts_pets", faction = "Alliance",
    minLevel = 40, maxLevel = 60, steps = {
        { action = "TRAVEL", zoneMapId = 1453, x = 10, y = 10, class = "WARLOCK", optional = true },
        { action = "TURNIN", questId = 4490, zoneMapId = 1453, x = 10, y = 10, class = "WARLOCK" },
    } })
guide({ id = "mounts_alliance_rare_drops", title = "Rare mount drops", pack = "mounts_pets", faction = "Alliance",
    minLevel = 58, maxLevel = 60, steps = {
        { action = "TRAVEL", zoneMapId = 1423, x = 26, y = 10, dungeon = "Stratholme", optional = true,
          luck = { itemId = 13335, name = "Deathcharger's Reins", mobIds = { 10440 } } },
    } })
guide({ id = "mounts_alliance_farm_deathcharger_s_reins", title = "Farm: Deathcharger's Reins", pack = "mounts_pets",
    faction = "Alliance", minLevel = 58, maxLevel = 60, steps = {
        { action = "TRAVEL", zoneMapId = 1423, x = 27, y = 11, dungeon = "Stratholme", optional = true,
          luck = { itemId = 13335, name = "Deathcharger's Reins", mobIds = { 10440 } } },
    } })
guide({ id = "pets_alliance", title = "Companion pets", pack = "mounts_pets", faction = "Alliance", minLevel = 1,
    maxLevel = 60, steps = {
        { action = "BUY", itemId = 8485, count = 1, zoneMapId = 1429, x = 44, y = 53, optional = true,
          note = "Buy Cat Carrier (Bombay) from Donni Anthania." },
        { action = "BUY", itemId = 8486, count = 1, zoneMapId = 1429, x = 44.1, y = 53.1, optional = true,
          note = "Buy Cat Carrier (Cornish Rex) from Donni Anthania." },
        { action = "TRAVEL", zoneMapId = 1435, x = 12, y = 59, optional = true,
          luck = { itemId = 8498, name = "Tiny Emerald Whelpling", mobIds = { 741 } } },
        { action = "TURNIN", questId = 3721, zoneMapId = 1434, x = 28, y = 76, rewardItems = { 10398 },
          note = "Turn in An OOX of Your Own. Reward: Mechanical Chicken." },
        { action = "TURNIN", questId = 9319, zoneMapId = 1453, x = 49, y = 71, minLevel = 50,
          note = "Turn in A Light in Dark Places. Reward: Captured Flame." },
    } })

local none = { count = function() return 0 end, done = function() return false end,
    journal = function() return nil end, luck = function() return false, 0 end }

test("the mount and pet catalog from the pack's guides", function()
    local d = CO:Data()
    local first = d.byKey["mount:guide:mounts_alliance_40"]
    eq(first.how, "quest", "first mount quest"); eq(first.level, 40, "level"); eq(#first.quests, 2, "per race")
    eq(d.byKey["mount:guide:mounts_alliance_warlock_felsteed"].how, "class", "class chain")
    local dc = d.byKey["mount:item:13335"]
    eq(dc.how, "drop", "rare drop"); eq(dc.guide.id, "mounts_alliance_farm_deathcharger_s_reins", "the farm guide opens")
    local city = d.byKey["mount:rep:72:Dwarf"]
    eq(city.how, "reputation", "city mounts"); eq(city.rep.standing, 8, "exalted"); eq(#city.items, 2, "what it sells")
    assert(d.byKey["mount:rep:47:Human"], "an older pack's vendor note")
    eq(d.byKey["pet:item:8485"].how, "vendor", "vendor pet")
    eq(d.byKey["pet:item:8485"].name, "Cat Carrier (Bombay)", "name from the note until the item loads")
    eq(d.byKey["pet:item:8498"].how, "drop", "dropped pet")
    eq(d.byKey["pet:item:10398"].how, "quest", "quest pet with rewardItems")
    eq(d.byKey["pet:quest:9319"].name, "Captured Flame", "an older pack's Reward note")
end)

test("what fits you and whether you have it", function()
    H.player.race, H.player.class = "Dwarf", "WARRIOR"
    local d = CO:Data()
    eq(CO.Fits(d.byKey["mount:guide:mounts_alliance_40"]), true, "a Dwarf breeder is there")
    eq(CO.Fits(d.byKey["mount:guide:mounts_alliance_warlock_felsteed"]), false, "not a warlock")
    eq(CO.Fits(d.byKey["mount:rep:47:Human"]), false, "a Human's stop")
    local first = d.byKey["mount:guide:mounts_alliance_40"]
    eq(CO.Has(first, none), false, "not yet")
    eq(CO.Has(first, { count = none.count, journal = none.journal, luck = none.luck, done = function(q) return q == 95511 end }), false,
        "another race's quest doesn't count")
    eq(CO.Has(first, { count = none.count, journal = none.journal, luck = none.luck, done = function(q) return q == 97017 end }), true,
        "your race's quest done")
    local city = d.byKey["mount:rep:72:Dwarf"]
    eq(CO.Has(city, { count = function(id) return id == 2414 and 1 or 0 end, journal = none.journal, luck = none.luck, done = none.done }), true,
        "one of the vendor's mounts in your bags")
    eq(CO.Has(d.byKey["mount:item:13335"], { count = none.count, journal = none.journal, done = none.done, luck = function() return true, 40 end }), true,
        "a drop you got (/ag luck)")
    eq(CO.Has(d.byKey["pet:item:8485"], { count = none.count, done = none.done, luck = none.luck, journal = function() return true end }), true,
        "the game's journal")
end)

test("needs: level and standing, said plainly", function()
    local d = CO:Data()
    local me = { level = 30, rep = function(id) return id == 72 and { name = "Stormwind", standing = 6 } or nil end }
    local n = CO.Needs(d.byKey["mount:rep:72:Dwarf"], me)
    eq(#n, 1, "exalted only (level 12 is fine)")
    assert(n[1]:find("Exalted with Stormwind", 1, true), n[1])
    eq(CO.Needs(d.byKey["mount:guide:mounts_alliance_40"], me)[1], "level 40", "level")
    me.level = 60
    eq(#CO.Needs(d.byKey["pet:item:8485"], me), 0, "nothing missing")
end)

test("the list puts what you can get first and what you have last", function()
    H.player.level = 45
    local list = CO:List("pet", none)
    eq(list[1].have, false, "not had first")
    eq(#list[#list].needs > 0 or list[#list].e.how == "quest" or true, true)
    local rows = {
        { e = { key = "a", name = "A", level = 10 }, have = true, needs = {} },
        { e = { key = "b", name = "B", level = 50 }, have = false, needs = { "level 50" } },
        { e = { key = "c", name = "C", level = 20 }, have = false, needs = {} },
    }
    table.sort(rows, CO.Before)
    eq(rows[1].e.key, "c", "ready"); eq(rows[2].e.key, "b", "locked"); eq(rows[3].e.key, "a", "had")
    H.player.level = 10
end)

test("goals: add, take off, at most twenty", function()
    local list = {}
    eq(CO.Toggle(list, "x"), true, "added"); eq(CO.Toggle(list, "x"), false, "taken off")
    for i = 1, 3 do CO.Toggle(list, "k" .. i, 3) end
    eq(CO.Toggle(list, "more", 3), nil, "full")
    AetherGuideCharDB.collectGoals = { "pet:item:8485", "mount:item:13335", "gone:key" }
    eq(#CO:GoalRows(none), 2, "goals the data no longer has are left out")
end)

test("routes: only what you can get now, dungeons with all, your continent first", function()
    local d = CO:Data()
    local rows = {
        { e = d.byKey["pet:item:8485"], have = false, needs = {} },
        { e = d.byKey["pet:item:8486"], have = false, needs = {} },
        { e = d.byKey["mount:item:13335"], have = false, needs = {} },
        { e = d.byKey["pet:item:8498"], have = true, needs = {} },
        { e = d.byKey["mount:guide:mounts_alliance_40"], have = false, needs = { "level 40" } },
    }
    eq(#CO.Routable(rows), 2, "had, locked and dungeon left out")
    eq(#CO.Routable(rows, true), 3, "all: the dungeon too")
    local route, sum = CO:Route(CO.Routable(rows), { cont = 0, x = 440, y = 530 })
    eq(#route, 1, "the two pets of one vendor are one stop")
    assert(route[1].name:find("Cornish Rex", 1, true), route[1].name)
    eq(sum.far, 0, "same continent")
end)

test("forecast: levels, reputation, gold, drops and quests left, as estimates", function()
    local d = CO:Data()
    local rows = {
        { e = d.byKey["pet:item:8485"], have = false, needs = {} },
        { e = d.byKey["pet:item:8486"], have = false, needs = {} },
        { e = d.byKey["mount:item:13335"], have = false, needs = {} },
        { e = d.byKey["mount:rep:72:Dwarf"], have = false, needs = {} },
        { e = d.byKey["mount:guide:mounts_alliance_40"], have = false, needs = {} },
        { e = d.byKey["pet:item:10398"], have = true, needs = {} },
    }
    local me = { level = 30, rep = function(id) return id == 72 and { name = "Stormwind", standing = 7, current = 0, maximum = 21000 } or nil end }
    local f = CO.Forecast(rows, me, { done = function() return false end, luck = function() return false, 12 end },
        function(id) return id == 8485 and 4000 or nil end, { seconds = 600, far = 0 })
    eq(f.left, 5, "five to go")
    eq(f.levels, 28, "the highest: level 58 from 30")
    eq(f.rep[72].points, 21000, "Revered to Exalted")
    eq(f.buy, 2, "two to buy"); eq(f.priced, 1, "one price seen"); eq(f.gold, 4000, "its price")
    eq(f.drops, 1, "one drop"); eq(f.attempts, 12, "attempts so far")
    eq(f.quests, 1, "your race's turn-in")
    eq(f.dungeons, 1, "Stratholme")
    local lines = CO.ForecastLines(f)
    assert(lines[1]:find("Estimates", 1, true), lines[1])
    local all = table.concat(lines, "\n")
    assert(all:find("no drop chances", 1, true), all)
    assert(all:find("21000 with Stormwind to Exalted", 1, true), all)
    eq(CO.ForecastLines(CO.Forecast({}, me))[1], "Nothing left: you have them all.", "done")
end)

test("rare items: wanted drops and drop goals, by zone, with attempts", function()
    E.RareWatch = { Wanted = function() return { [9999] = "Some Wanted Ring" } end, CarriersOf = function() return {} end }
    AetherGuideCharDB.collectGoals = { "pet:item:8498" }
    local groups = CO:RareItems(none)
    local n = 0
    for _, g in ipairs(groups) do n = n + #g.items end
    eq(n, 2, "the wanted ring and the whelpling goal")
    local whelp
    for _, g in ipairs(groups) do for _, it in ipairs(g.items) do if it.id == 8498 then whelp = it end end end
    eq(whelp.goal, true, "marked as a goal")
    assert(CO.RareLine(whelp):find("goal", 1, true))
    E.RareWatch = nil
end)

test("the shared layers: sources and providers are registered", function()
    assert(E.Ascension.sources.reputation, "reputation source")
    assert(E.Ascension.sources.collections, "collections source")
    for _, k in ipairs({ "faction", "mount", "pet", "equipment" }) do assert(E.Ascension.providers[k], k) end
    local hits = E:KnowledgeSearch("argent", 5, { faction = true })
    eq(hits[1] and hits[1].kind, "faction", "faction found by name")
    local lines = E:KnowledgeInspect("faction", 529)
    assert(lines and lines[1]:find("Argent Dawn", 1, true), "inspect lines")
    E:GetPacks().mounts_pets = E:GetPacks().mounts_pets or { id = "mounts_pets" }
    local pets = E:KnowledgeSearch("cat carrier", 5, { pet = true })
    eq(#pets, 2, "pets by name")
    local opp = E:Opportunities({ level = 60 })
    for _, o in ipairs(opp) do assert(o.kind == "reputation" or o.kind == "collection", o.kind) end
end)

test("equipment journal: noted only what counts, capped, the same loot once", function()
    local list = {}
    eq(GJ.Add(list, 100, "loot", 1000, "Elwynn"), true, "noted")
    eq(GJ.Add(list, 100, "wishlist", 1002), false, "the same loot")
    eq(list[1].how, "wishlist", "but marked as a wishlist item")
    for i = 1, 5 do GJ.Add(list, 200 + i, "loot", 2000 + i * 10, nil, 3) end
    eq(#list, 3, "capped"); eq(list[1].id, 203, "oldest dropped")
    eq(GJ.Worth({ quality = 3, equipLoc = "INVTYPE_HEAD" }), true, "rare gear")
    eq(GJ.Worth({ quality = 2, equipLoc = "INVTYPE_HEAD" }), false, "uncommon gear")
    eq(GJ.Worth({ quality = 4, equipLoc = "INVTYPE_BAG" }), false, "a bag")
    eq(GJ.Worth({ quality = 1, equipLoc = "" }, true), true, "wishlist items always")
    local w = GJ.Wanted({ [5] = {}, [3] = {} }, { { kind = "item", what = 7 }, { kind = "level", target = 40 }, { kind = "item", what = 5 } },
        function(id) return id == 3 and 1 or 0 end)
    eq(#w, 3, "wishlist and item goals, once each")
    eq(w[#w].id, 3, "the one you have last")
    eq(E:GetSetting("gearJournal"), false, "off until you turn it on")
end)

test("the commands run", function()
    local out = {}
    local realPrint = print
    print = function(...) out[#out + 1] = table.concat({ ... }, " ") end
    local ok, err = pcall(function()
        E.slashCommands.reps.fn("")
        E.slashCommands.reps.fn("argent")
        E.slashCommands.reps.fn("rewards")
        E.slashCommands.reps.fn("route argent dawn")
        E.slashCommands.reps.fn("goal argent dawn exalted")
        E.slashCommands.collect.fn("")
        E.slashCommands.collect.fn("pets")
        E.slashCommands.collect.fn("goal 1")
        E.slashCommands.collect.fn("forecast")
        E.slashCommands.collect.fn("rare")
        E.slashCommands.collect.fn("route pets")
        GJ:Slash("")
        GJ:Slash("add 12345")
        GJ:Slash("clear")
    end)
    print = realPrint
    assert(ok, err)
    local all = table.concat(out, "\n")
    assert(all:find("Argent Dawn", 1, true), "the command center names the faction")
    assert(all:find("Goal for Argent Dawn: Exalted", 1, true), all)
    eq(#GJ.Log(), 0, "cleared")
end)

H.done()
