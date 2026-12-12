-- 8.2 phase 11: collections and completionism. The wardrobe planner
-- (Wardrobe.lua), the account-wide atlas, rarity, duplicates, wishlist
-- ranking, event calendar, preparation, zones and completionist runs
-- (Completionist.lua), and the world feat tree (FeatGraph.lua).
-- Run from the repo root: lua5.1 tests/completionist_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "DataLayer.lua", "RepProgress.lua",
    "RepMath.lua", "Itinerary.lua", "RepCenter.lua", "Collections.lua", "WorldFeats.lua", "Wardrobe.lua", "Completionist.lua",
    "FeatGraph.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local CO, WD, CP, WF = E.Collections, E.Wardrobe, E.Completionist, E.WorldFeats
print("AetherGuide collections and completionism")

local function guide(g)
    g.category = g.category or "Mounts and pets"
    assert(E:RegisterGuide(g))
    return g
end

-- A looks guide like the pack's: two steps with the new look table, two with
-- only the older pack's note, one vendor piece.
guide({ id = "looks_alliance", title = "Matching looks while leveling", pack = "mounts_pets", faction = "Alliance", minLevel = 10,
    maxLevel = 60, steps = {
        { action = "TRAVEL", zoneMapId = 1436, x = 42.5, y = 71.7, optional = true, note = "Matching looks while leveling." },
        { action = "ACQUIRE", itemId = 10400, count = 1, zoneMapId = 1436, x = 42.5, y = 71.7, dungeon = "The Deadmines", optional = true,
          luck = { itemId = 10400, name = "Blackened Defias Leggings", mobIds = { 634, 4417 } },
          look = { set = "Defias Leather", slot = "legs", armor = "leather", level = 14, itemSet = true },
          note = "Blackened Defias Leggings (legs, level 14), part of the Defias Leather set (leather; its set bonuses are on the item tooltip): drops." },
        { action = "ACQUIRE", itemId = 10399, count = 1, zoneMapId = 1436, x = 42.5, y = 71.7, dungeon = "The Deadmines", optional = true,
          luck = { itemId = 10399, name = "Blackened Defias Armor", mobIds = { 639 } },
          look = { set = "Defias Leather", slot = "chest", armor = "leather", level = 17, itemSet = true },
          note = "Blackened Defias Armor (chest, level 17), part of the Defias Leather set (leather; its set bonuses are on the item tooltip): drops." },
        { action = "ACQUIRE", itemId = 11729, count = 1, zoneMapId = 1427, x = 34.8, y = 85.3, dungeon = "Blackrock Depths", optional = true,
          luck = { itemId = 11729, name = "Savage Gladiator Helm", mobIds = { 9032 } },
          note = "Savage Gladiator Helm (head, level 52), part of The Gladiator set (mail; its set bonuses are on the item tooltip): drops." },
        { action = "ACQUIRE", itemId = 10413, count = 1, zoneMapId = 1413, x = 46, y = 36.5, dungeon = "Wailing Caverns", optional = true,
          luck = { itemId = 10413, name = "Gloves of the Fang", mobIds = { 3840 } },
          note = 'Gloves of the Fang (hands, level 14), part of the "...of the Fang" leather look: drops from Druid of the Fang.' },
        { action = "BUY", itemId = 2000, count = 1, zoneMapId = 1429, x = 40, y = 60, optional = true,
          look = { set = "Rustic", slot = "feet", armor = "cloth", level = 12 },
          note = "Rustic Boots (feet, level 12), part of the Rustic cloth look: a vendor sells it." },
    } })
-- Mounts and pets, as in the pack.
guide({ id = "mounts_alliance_rare_drops", title = "Rare mount drops", pack = "mounts_pets", faction = "Alliance", minLevel = 58,
    maxLevel = 60, steps = {
        { action = "ACQUIRE", itemId = 19872, zoneMapId = 1434, x = 53.89, y = 17.6, dungeon = "Zul'Gurub",
          luck = { itemId = 19872, name = "Swift Razzashi Raptor", mobIds = { 11382 } },
          note = "Swift Razzashi Raptor: a rare drop. A raid: one try per raid lockout. This drop is from the classic loot list; it isn't confirmed on WoW: Forever yet." },
        { action = "ACQUIRE", itemId = 13335, zoneMapId = 1423, x = 26.5, y = 10.4, dungeon = "Stratholme",
          luck = { itemId = 13335, name = "Deathcharger's Reins", mobIds = { 10440 } }, note = "Deathcharger's Reins: a rare drop." },
    } })
guide({ id = "pets_alliance", title = "Companion pets", pack = "mounts_pets", faction = "Alliance", minLevel = 1, maxLevel = 60, steps = {
    { action = "BUY", itemId = 8485, count = 1, zoneMapId = 1429, x = 44, y = 53, optional = true, note = "Buy Cat Carrier (Bombay) from Donni Anthania." },
    { action = "BUY", itemId = 8486, count = 1, zoneMapId = 1429, x = 44.1, y = 53.1, optional = true, minLevel = 30,
      note = "Buy Cat Carrier (Cornish Rex) from Donni Anthania." },
    { action = "TURNIN", questId = 3721, zoneMapId = 1434, x = 28, y = 76, rewardItems = { 10398 }, pre = { 3701, 3702 }, preNeed = 2,
      note = "Turn in An OOX of Your Own. Reward: Mechanical Chicken." },
} })
E:GetPacks().mounts_pets = E:GetPacks().mounts_pets or { id = "mounts_pets" }

local none = { count = function() return 0 end, done = function() return false end,
    journal = function() return nil end, luck = function() return false, 0 end }

local function capture(fn)
    local out, realPrint, realSay = {}, print, E.Print
    print = function(...) out[#out + 1] = table.concat({ ... }, " ") end
    E.Print = function(_, text) out[#out + 1] = text end
    local ok, err = pcall(fn)
    print, E.Print = realPrint, realSay
    assert(ok, err)
    return table.concat(out, "\n")
end

---------------------------------------------------------------------------
-- 8107 Wardrobe
---------------------------------------------------------------------------
test("a look from a step's note (older packs)", function()
    local l = WD.ParseNote("Scarlet Boots (feet, level 30), part of the Chain of the Scarlet Crusade set (mail; its set bonuses are on the item tooltip): x")
    eq(l.set, "Chain of the Scarlet Crusade", "set"); eq(l.slot, "feet", "slot"); eq(l.armor, "mail", "armor"); eq(l.level, 30, "level")
    eq(l.itemSet, true, "a real item set")
    l = WD.ParseNote("Savage Gladiator Helm (head, level 52), part of The Gladiator set (mail; its set bonuses): x")
    eq(l.set, "The Gladiator", "a set name starting with The")
    l = WD.ParseNote('Gloves of the Fang (hands, level 14), part of the "...of the Fang" leather look: drops.')
    eq(l.set, "...of the Fang", "a look"); eq(l.armor, "leather", "its armor"); eq(l.itemSet, nil, "not an item set")
    eq(WD.ParseNote("Matching looks while leveling."), nil, "the intro isn't a piece")
    eq(WD.ParseNote(nil), nil, "no note")
end)

test("the looks catalog groups pieces into sets, slot by slot", function()
    local d = WD:Data()
    eq(#d.entries, 5, "five pieces")
    eq(#d.sets, 4, "four looks")
    local defias = d.setBy["Defias Leather|leather"]
    eq(#defias.pieces, 2, "two Defias pieces"); eq(defias.pieces[1].look.slot, "chest", "chest before legs")
    eq(defias.level, 14, "lowest level"); eq(defias.itemSet, true, "item set")
    eq(d.byKey["look:item:2000"].how, "vendor", "a vendor piece"); eq(d.byKey["look:item:10400"].how, "drop", "a drop")
    eq(d.sets[1].name, "Rustic", "sets by level")
    eq(d.byKey["look:item:10413"].look.set, "...of the Fang", "read from the note")
end)

-- The armor this character knows, as the game's skill list shows it.
local ARMOR_NAMES = { "Cloth", "Leather", "Mail", "Plate Mail" }
local function KnowArmor(list)
    GetItemSubClassInfo = function(class, sub) if class == 4 then return ({ "Cloth", "Leather", "Mail", "Plate" })[sub] end end
    GetNumSkillLines = function() return #list + 1 end
    GetSkillLineInfo = function(i) if i == 1 then return "Armor Proficiencies", true end return list[i - 1], nil end
end

test("what you can wear comes from the game's armor skills", function()
    KnowArmor({ "Cloth", "Leather" })
    local known = WD.KnownArmor()
    eq(WD.CanWear(known, "leather"), true, "leather skill known")
    eq(WD.CanWear(known, "mail"), false, "no mail skill")
    KnowArmor({ "Cloth", "Leather", "Mail", "Plate Mail" })
    known = WD.KnownArmor()
    eq(WD.CanWear(known, "plate"), true, "Plate Mail is the plate skill")
    eq(WD.CanWear(known, "mail"), true, "and mail")
    KnowArmor({ "Plate Mail" })
    eq(WD.CanWear(WD.KnownArmor(), "mail"), false, "Plate Mail alone isn't the mail skill")
    eq(WD.CanWear(nil, "plate"), nil, "the game didn't say: not ruled out")
    GetNumSkillLines = nil
    eq(WD.KnownArmor(), nil, "no skill list")
end)

test("looks you have and looks you wish for", function()
    H.player.class, H.player.level = "ROGUE", 20
    KnowArmor({ "Cloth", "Leather" })
    H.items[10400] = 1
    local list = WD:List()
    local defias
    for _, r in ipairs(list) do if r.set.name == "Defias Leather" then defias = r end end
    eq(defias.have, 1, "one piece in your bags"); eq(defias.total, 2, "of two"); eq(defias.wear, true, "a rogue wears leather")
    local glad
    for _, r in ipairs(list) do if r.set.name == "The Gladiator" then glad = r end end
    eq(glad.wear, false, "a rogue can't wear mail")
    assert(WD.SetLine(glad):find("can't wear", 1, true), WD.SetLine(glad))
    local out = capture(function() WD:Slash("goal Defias") end)
    assert(out:find("You wish for Defias Leather", 1, true), out)
    local rows = WD:GoalRows()
    eq(#rows, 2, "both pieces on the wishlist"); eq(rows[1].wardrobe, true, "marked as a look")
    out = capture(function() WD:Slash("goal Defias") end)
    assert(out:find("off your wished-for", 1, true), out)
    eq(#WD.Goals(), 0, "taken off")
    out = capture(function() WD:Slash("Defias") end)
    assert(out:find("1 of 2 pieces", 1, true), out)
    out = capture(function() WD:Slash("goal nothing like it") end)
    assert(out:find("Which look", 1, true), out)
    for i = 1, WD.MAX_GOALS do WD.Goals()[i] = "x" .. i end
    out = capture(function() WD:Slash("goal Rustic") end)
    assert(out:find("10 looks already", 1, true), out)
    AetherGuideCharDB.wardrobeGoals = nil
    H.items[10400] = nil
end)

---------------------------------------------------------------------------
-- 8101 / 8103 Across your characters, duplicates
---------------------------------------------------------------------------
local raptor = { key = "mount:item:19872", kind = "mount", itemId = 19872, name = "Swift Razzashi Raptor" }
local felsteed = { key = "mount:guide:felsteed", kind = "mount", name = "Felsteed" }
local chars = {
    ["Me-Realm"] = { name = "Me", bags = { [19872] = 1 } },
    ["Alt-Realm"] = { name = "Alt", bags = {}, bank = { [19872] = 1 } },
    ["Bare-Realm"] = { name = "Bare", bags = {} },
}
local snaps = { ["Lock-Realm"] = { name = "Lock", at = 5, have = { ["mount:guide:felsteed"] = true } } }

test("who else has it: bags, banks and the characters' own records", function()
    local h = CP.HoldersOf(raptor, chars, snaps, "Me-Realm")
    eq(#h, 1, "one other"); eq(h[1].name, "Alt", "in the bank")
    h = CP.HoldersOf(felsteed, chars, snaps, "Me-Realm")
    eq(#h, 1, "a quest mount from a record"); eq(h[1].name, "Lock", "the warlock")
    eq(#CP.HoldersOf(felsteed, chars, {}, "Me-Realm"), 0, "without records, quest mounts can't be seen")
    eq(#CP.HoldersOf(raptor, {}, {}, nil), 0, "no data")
end)

test("the atlas counts per kind and per character", function()
    local k = CP.Atlas({ raptor, felsteed }, function(e) return e == raptor end, chars, snaps, "Me-Realm")
    eq(k.mount.total, 2, "two mounts"); eq(k.mount.me, 1, "one here"); eq(k.mount.account, 2, "both somewhere")
    eq(k.mount.chars.Alt, 1, "Alt has one"); eq(k.mount.chars.Lock, 1, "Lock has one"); eq(k.mount.chars.Bare, nil, "Bare has none")
end)

test("a character's record, and the oldest go past the cap", function()
    local s = CP.Snapshot({ { e = raptor, have = true }, { e = felsteed, have = false } }, 100, { name = "Me", realm = "Realm" })
    eq(s.have["mount:item:19872"], true, "kept"); eq(s.have["mount:guide:felsteed"], nil, "not had"); eq(s.at, 100, "when")
    local t = { a = { at = 3 }, b = { at = 1 }, c = { at = 2 } }
    eq(CP.Trim(t, 2), 1, "one went"); eq(t.b, nil, "the oldest"); assert(t.a and t.c, "the others stay")
    eq(CP.Trim(t, 5), 0, "under the cap")
end)

test("the record is only written with the setting on", function()
    UnitName = UnitName or function() return "Me" end
    GetRealmName = GetRealmName or function() return "Realm" end
    AetherGuideDB.collectAtlas = nil
    eq(CP:Remember(), false, "off by default")
    eq(AetherGuideDB.collectAtlas, nil, "nothing written")
    E:SetSetting("rememberCollections", true)
    H.items[8485] = 1
    eq(CP:Remember(), true, "written")
    local _, mine = next(AetherGuideDB.collectAtlas)
    eq(mine.have["pet:item:8485"], true, "the cat carrier")
    E:SetSetting("rememberCollections", false)
    H.items[8485] = nil
    AetherGuideDB.collectAtlas = nil
end)

test("duplicates: twice here, or here and on another character", function()
    local count = function(id) return id == 19872 and 1 or (id == 8485 and 2 or 0) end
    local cat = { key = "pet:item:8485", kind = "pet", itemId = 8485, name = "Cat" }
    local list = CP.Dupes({ raptor, felsteed, cat }, count, function(e) return CP.HoldersOf(e, chars, snaps, "Me-Realm") end)
    eq(#list, 2, "two")
    eq(list[1].e, cat, "by name"); eq(list[1].here, 2, "two here")
    eq(list[2].others[1].name, "Alt", "the raptor is on Alt too")
    assert(CP.DupeLine(list[2]):find("also on Alt", 1, true), CP.DupeLine(list[2]))
end)

test("the tooltip line", function()
    eq(CP.TooltipText(nil, 0, {}), nil, "not a collectible")
    eq(CP.TooltipText(raptor, 0, {}), "Collection: not on any of your characters yet", "new")
    eq(CP.TooltipText(raptor, 1, {}), "Collection: you have it", "had")
    eq(CP.TooltipText(raptor, 2, {}), "Collection: you have 2 already", "twice")
    eq(CP.TooltipText(raptor, 0, { { name = "Alt" } }), "Collection: Alt has it", "on an alt")
    eq(CP.TooltipText(raptor, 1, { { name = "Alt" } }), "Collection: you have it, and so does Alt", "both")
end)

---------------------------------------------------------------------------
-- 8102 Rarity, 8106 preparation
---------------------------------------------------------------------------
local function ctx(over)
    local c = { level = 60, money = 50000, rep = function() return nil end, done = function() return false end,
        price = function() return nil end, lockouts = {}, eventOf = {}, goals = {}, seconds = {}, setLeft = {},
        luck = function() return 7 end }
    for k, v in pairs(over or {}) do c[k] = v end
    return c
end

test("how hard: from what the data says", function()
    local d = CO:Data()
    local r = CP.Rarity(d.byKey["pet:item:8485"])
    eq(r.word, "Easy", "a vendor pet"); eq(E:ConfidenceLevel(r.confidence), "estimated", "the tier is an estimate")
    r = CP.Rarity(d.byKey["mount:item:19872"])
    eq(r.word, "Very hard", "an unconfirmed raid drop")
    local all = table.concat(r.reasons, "; ")
    assert(all:find("one try per lockout", 1, true) and all:find("not confirmed", 1, true) and all:find("no drop chance", 1, true), all)
    eq(CP.IsRaid(d.byKey["mount:item:19872"]), true, "Zul'Gurub is a raid")
    eq(CP.IsRaid(d.byKey["mount:item:13335"]), false, "Stratholme isn't")
    r = CP.Rarity({ how = "class", quests = { 1, 2, 3 } })
    eq(r.word, "Some effort", "a class chain")
end)

test("preparation: level, quests before it, lockouts, gold, luck, events", function()
    local d = CO:Data()
    local chicken = d.byKey["pet:item:10398"]
    local p = CP.Prep(chicken, ctx({ done = function(q) return q == 3701 end }))
    local pre
    for _, x in ipairs(p) do if x.text:find("quests before it") then pre = x end end
    eq(pre.done, false, "one of two done"); assert(pre.text:find("1 of 2", 1, true), pre.text)
    local raptorE = d.byKey["mount:item:19872"]
    p = CP.Prep(raptorE, ctx({ lockouts = { [CP.Norm("Zul'Gurub")] = 7200 } }))
    local saved, luck
    for _, x in ipairs(p) do
        if x.text:find("saved to") then saved = x end
        if x.text:find("Luck") then luck = x end
    end
    eq(saved.done, false, "saved this lockout"); assert(luck.text:find("7 attempts", 1, true), luck.text)
    local rex = d.byKey["pet:item:8486"]
    p = CP.Prep(rex, ctx({ level = 20, price = function() return 40000 end }))
    eq(p[1].done, false, "level 30 needed"); eq(p[2].done, true, "can afford it")
    p = CP.Prep(rex, ctx({ eventOf = { [8486] = { title = "Children's Week", cal = { on = false, secs = 86400 } } } }))
    local ev = p[#p]
    eq(ev.done, false, "event not on"); assert(ev.text:find("Only during Children's Week", 1, true), ev.text)
end)

---------------------------------------------------------------------------
-- 8104 Ranking, 8105 events
---------------------------------------------------------------------------
test("the wishlist ranked, with its reasons", function()
    local a = { key = "a", how = "vendor", itemId = 1, step = {} }
    local b = { key = "b", how = "drop", itemId = 2, dungeon = "Zul'Gurub", step = {} }
    local c = { key = "c", how = "vendor", itemId = 3, step = {} }
    local dd = { key = "d", how = "vendor", itemId = 4, step = {} }
    local rows = { { e = b, needs = {} }, { e = a, needs = { "level 30" } }, { e = c, needs = {} }, { e = dd, needs = {} },
        { e = { key = "had" }, have = true, needs = {} } }
    local r = CP.Rank(rows, ctx({ lockouts = { [CP.Norm("Zul'Gurub")] = 3600 }, price = function(id) return id == 3 and 100 or nil end,
        eventOf = { [4] = { title = "Hallow's End", cal = { on = true, secs = 100 } } }, goals = { c = 1 } }))
    eq(#r, 4, "what you have is left out")
    eq(r[1].row.e, dd, "an event on now first"); eq(r[2].row.e, c, "then ready, affordable and top of your goals")
    eq(r[#r].row.e, b, "saved to the raid last"); eq(r[#r].blocked, true, "blocked")
    local why = table.concat(r[2].reasons, ", ")
    assert(why:find("you can afford it", 1, true) and why:find("high on your goals", 1, true), why)
    local _, _, blocked = CP.Score({ e = dd, needs = {} }, ctx({ eventOf = { [4] = { title = "X", cal = nil } } }))
    eq(blocked, true, "an event that isn't on blocks it")
end)

test("the last piece of a look scores higher", function()
    local set = { key = "s", name = "Defias Leather" }
    local e = { key = "p", how = "drop", set = set, step = {} }
    local s1 = CP.Score({ e = e, needs = {} }, ctx({ setLeft = { s = 2 } }))
    local s2, why = CP.Score({ e = e, needs = {} }, ctx({ setLeft = { s = 1 } }))
    eq(s2 - s1, 10, "ten more"); assert(table.concat(why, ","):find("last piece of Defias Leather", 1, true), "said")
end)

test("events with collectibles: on now first, then soonest", function()
    local events = { { title = "Hallow's End", id = "h" }, { title = "Lunar Festival", id = "l" }, { title = "Empty", id = "e" },
        { title = "Darkmoon Faire", id = "d" } }
    local guides = {
        h = { rewards = { { id = 1, name = "Hat" } } }, l = { rewards = { 2 }, steps = { { rewardItems = { 3, 2 } } } },
        e = { rewards = {} }, d = { rewards = { { id = 4, name = "Card" } } } }
    local cal = { ["Hallow's End"] = { on = false, secs = 500 }, ["Lunar Festival"] = { on = true, secs = 900 } }
    local list = CP.EventItems(events, function(ev) return guides[ev.id] end, function(t) return cal[t] end)
    eq(#list, 3, "the one without rewards is left out")
    eq(list[1].title, "Lunar Festival", "on now"); eq(#list[1].items, 2, "rewards and step reward items, once each")
    eq(list[2].title, "Hallow's End", "soonest next"); eq(list[3].title, "Darkmoon Faire", "not on the calendar last")
    eq(CP.EventOf(list)[3].title, "Lunar Festival", "item to event")
end)

---------------------------------------------------------------------------
-- 8109 Zones, 8110 runs
---------------------------------------------------------------------------
test("collectibles by zone and dungeon", function()
    local rows = {
        { e = { key = "1", step = { zoneMapId = 1429 } }, have = true },
        { e = { key = "2", step = { zoneMapId = 1429 } }, have = false },
        { e = { key = "3", step = { zoneMapId = 1436 }, dungeon = "The Deadmines" }, have = false },
        { e = { key = "4", step = { zoneMapId = 1436 } }, have = true },
        { e = { key = "5" }, have = false },
    }
    local g = CP.Regions(rows, function(m) return "Zone " .. m end)
    eq(#g, 4, "four places")
    eq(g[1].name, "Zone 1429", "the closest to done first (1 of 2)")
    eq(g[#g].name, "Zone 1436", "complete last")
    assert(CP.RegionLine(g[#g]):find("complete", 1, true), "said")
    local dm
    for _, x in ipairs(g) do if x.dungeon then dm = x end end
    eq(dm.name, "The Deadmines", "a dungeon on its own"); eq(dm.map, 1436, "its entrance zone")
end)

test("completionist runs: objectives grouped by place, blocked ones left out", function()
    local function R(key, score, dungeon, map, extra)
        local r = { row = { e = { key = key, name = key, dungeon = dungeon, step = { zoneMapId = map, x = 50, y = 50 } }, needs = {} },
            score = score, reasons = {} }
        for k, v in pairs(extra or {}) do r[k] = v end
        return r
    end
    local ranked = { R("a", 60, "The Deadmines", 1436), R("b", 55, "The Deadmines", 1436), R("c", 80, nil, 1429),
        R("d", 90, "Zul'Gurub", 1434, { blocked = true }), R("e", 50, nil, 1440), R("f", 40, nil, 1441) }
    ranked[6].row.needs = { "level 30" }
    local runs = CP.Runs(ranked, 2)
    eq(#runs, 2, "at most two")
    eq(runs[1].dungeon, "The Deadmines", "two together beat one"); eq(#runs[1].items, 2, "two items"); eq(runs[1].score, 125, "summed plus 10")
    eq(runs[2].map, 1429, "then the best single")
    local all = CP.Runs(ranked, 10)
    for _, g in ipairs(all) do assert(g.key ~= "Zul'Gurub" and g.map ~= 1441, "blocked or needs-something left out") end
    assert(CP.RunLine(runs[1], 1):find("Run The Deadmines: a, b", 1, true), CP.RunLine(runs[1], 1))
end)

---------------------------------------------------------------------------
-- 8108 The feat tree
---------------------------------------------------------------------------
test("the feat tree: chains, what comes next, what counts toward what", function()
    local p = WF.Progress({ areas = 30, zonesExplored = 0, mounts = 1 }, {})
    local graph = WF.Graph(p)
    local explore = graph[1].chains[1]
    eq(explore.fact, "areas", "areas first"); eq(#explore.feats, 3, "three tiers")
    eq(explore.next.feat.id, "areas150", "next after Wanderer")
    eq(explore.feats[3].after.id, "areas150", "World walker comes after Pathfinder")
    local line = WF.ChainLine(explore)
    assert(line:find("Wanderer (done)", 1, true) and line:find("Pathfinder (30/150)", 1, true)
        and line:find("World walker (after Pathfinder)", 1, true), line)
    eq(graph[1].chains[2].feeds, "areas", "zones explored count toward areas")
    local col = graph[#graph]
    eq(col.group, "Collections", "collections last"); eq(col.chains[1].next.feat.id, "mount3", "one mount: next is three")
end)

test("collection feats count from your collections", function()
    H.items[19872] = 1
    local f = WF:Facts()
    eq(f.mounts, 1, "one mount in your bags")
    H.items[19872] = nil
    local out = capture(function() WF:ShowGraph() end)
    assert(out:find("no achievements", 1, true) and out:find("also counts toward", 1, true), out)
end)

---------------------------------------------------------------------------
-- The commands
---------------------------------------------------------------------------
test("every /ag collect word answers without errors", function()
    AetherGuideCharDB.collectGoals = { "mount:item:19872", "pet:item:8485" }
    AetherGuideCharDB.wardrobeGoals = { "Defias Leather|leather" }
    local out = capture(function() CO:Slash("plan") end)
    assert(out:find("best next first", 1, true), out)
    out = capture(function() CO:Slash("about 1") end)
    assert(out:find("How hard", 1, true), out)
    out = capture(function() CO:Slash("about Deathcharger") end)
    assert(out:find("Deathcharger", 1, true), out)
    out = capture(function() CO:Slash("about Blackened Defias Armor") end)
    assert(out:find("Before you can get it", 1, true), out)
    out = capture(function() CO:Slash("about nothing at all") end)
    assert(out:find("Which one", 1, true), out)
    out = capture(function() CO:Slash("atlas") end)
    assert(out:find("across your characters", 1, true), out)
    out = capture(function() CO:Slash("atlas on") end)
    assert(out:find("remembered", 1, true), out)
    capture(function() CO:Slash("atlas off") end)
    capture(function() CO:Slash("atlas clear") end)
    eq(AetherGuideDB.collectAtlas, nil, "cleared")
    out = capture(function() CO:Slash("dupes") end)
    assert(out:find("No duplicates", 1, true), out)
    out = capture(function() CO:Slash("prep") end)
    assert(out:find("needs first", 1, true) or out:find("Nothing is in the way", 1, true), out)
    out = capture(function() CO:Slash("events") end)
    assert(out:find("No world event", 1, true), out)
    out = capture(function() CO:Slash("zones") end)
    assert(out:find("by zone", 1, true), out)
    out = capture(function() CO:Slash("here") end)
    assert(out ~= "", "answers")
    out = capture(function() CO:Slash("adventure") end)
    assert(out:find("completionist adventure", 1, true), out)
    AetherGuideCharDB.trip = nil
    out = capture(function() CO:Slash("adventure go") end)
    assert(out:find("added to your trip", 1, true), out)
    AetherGuideCharDB.trip = nil
    out = capture(function() CO:Slash("looks") end)
    assert(out:find("Matching looks", 1, true), out)
    out = capture(function() CO:Slash("mounts") end)
    assert(out:find("Mounts", 1, true), out)
    AetherGuideCharDB.collectGoals, AetherGuideCharDB.wardrobeGoals = nil, nil
end)

test("the pages, the home section and the opportunity source", function()
    AetherGuideCharDB.wardrobeGoals = { "Defias Leather|leather" }
    for _, page in ipairs({ "collect", "collectplan", "collectlooks", "collectzones" }) do
        local rows = {}
        E.ActivityPages[page](page, rows, function() end)
        assert(#rows > 1, page .. " has rows")
    end
    local opp = E.Opportunities and E:Opportunities({}) or {}
    local found = false
    for _, o in ipairs(opp) do if tostring(o.id):find("^completionist:") then found = true end end
    eq(found, true, "two Defias pieces in one run")
    AetherGuideCharDB.wardrobeGoals = nil
end)

H.done()
