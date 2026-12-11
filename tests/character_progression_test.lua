-- 7.0 phase 04 (CharacterGrowth.lua, GearPaths.lua, AbilityCenter.lua,
-- PrepProfiles.lua): advanced character progression.
-- Run from the repo root: lua5.1 tests/character_progression_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "Panels.lua", "Packs.lua",
    "Branches.lua", "Alts.lua", "Goals.lua", "CharacterGrowth.lua", "GearPaths.lua", "AbilityCenter.lua", "PrepProfiles.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local CG, GP, AC, PP, CH = E.CharacterGrowth, E.GearPaths, E.AbilityCenter, E.PrepProfiles, E.CharacterHub
print("AetherGuide advanced character progression")

local printed = {}
local realPrint = print
local function Capture(fn)
    printed = {}
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[i] = tostring(select(i, ...)) end; printed[#printed + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
    return table.concat(printed, "\n")
end

test("one command, many parts; settings are off by default", function()
    for _, w in ipairs({ "tree", "power", "alts", "portfolio", "gear", "set", "resist", "abilities", "talents", "prep" }) do
        assert(CH.subs[w], "part " .. w)
    end
    assert(E.slashCommands.character, "/ag character")
    eq(E:GetSetting("trackPower"), false, "progression history off")
    eq(E:GetSetting("keepPortfolio"), false, "portfolio off")
    local a, b = CH.Split("  set add Tank 1234 ")
    eq(a, "set"); eq(b, "add Tank 1234")
    local out = Capture(function() CH:Run("nonsense") end)
    assert(out:find("Parts of /ag character", 1, true), out)
end)

test("development tree: branches with done and next marks", function()
    local nodes = CG.TreeNodes({ level = 24, xp = 0.5, abilities = 18, trainAt = 24, trainCost = "1g",
        trainNames = { "Rend (Rank 3)" }, spec = "Arms", picks = 51, followed = 14, unspent = 1, nextTalent = "Deep Wounds (1/3)",
        nextWhy = "Bleeds.", ilvl = 21.4, wish = 3, wishHere = 1, sets = { { name = "tank", have = 2, total = 2 } },
        professions = { { name = "Mining", rank = 160 } }, attune = { { name = "Onyxia", done = true } },
        weapon = { name = "Swords", rank = 80, max = 120 } })
    local text = table.concat(CG.TreeText(nodes), "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    assert(text:find("Level 24, 50%% to 25"), text)
    assert(text:find("[next] New spells waiting at your trainer (1g)", 1, true), text)
    assert(text:find("Then: Rend (Rank 3)", 1, true), text)
    assert(text:find("14 of 51 build points", 1, true), text)
    assert(text:find("[next] Next talent: Deep Wounds (1/3)", 1, true), text)
    assert(text:find("[done] Gear set tank: 2 of 2", 1, true), text)
    assert(text:find("Mining 160, next mark 225", 1, true), text)
    assert(text:find("[done] Onyxia", 1, true), text)
    assert(text:find("Swords 80 of 120", 1, true), text)
    local low = table.concat(CG.TreeText(CG.TreeNodes({ level = 5 })), "\n")
    assert(low:find("Open your class trainer once", 1, true), low)
    assert(low:find("Professions: none yet", 1, true), low)
    local out = Capture(function() CH:Run("") end)
    assert(out:find("Character development", 1, true), out)
end)

test("power snapshots: only changes kept, capped, with slots changed", function()
    local function Snap(lvl, il, sta, items)
        return CG.Snapshot({ level = lvl, ilvl = il, score = 10, stat = function(i) return i == 3 and sta or 10 end,
            armor = 100, resist = function() return 0 end, items = items }, lvl * 100)
    end
    local log = {}
    eq(CG.PushPower(log, Snap(10, 12, 20, { [1] = 5 })), true, "first")
    eq(CG.PushPower(log, Snap(10, 12, 20, { [1] = 5 })), false, "nothing changed")
    eq(CG.PushPower(log, Snap(11, 14, 25, { [1] = 6 })), true, "level and gear")
    eq(log[1].items, nil, "only the newest keeps its items")
    eq(log[2].ch[1], 1, "head slot changed")
    local d = CG.DiffText(CG.PowerDiff(log[1], log[2]))
    assert(d:find("Item level +2", 1, true) and d:find("Stamina +5", 1, true), d)
    for i = 1, 10 do CG.PushPower(log, Snap(11 + i, 14 + i, 25, nil), 5) end
    eq(#log, 5, "capped"); eq(log[5].lvl, 21, "newest kept")
    eq(CG.AtLevel(log, 18).lvl, 18, "snapshot at a level")
end)

test("power history is off until turned on and can be cleared", function()
    AetherGuideCharDB = {}
    eq(CG:NotePower(), false, "off")
    eq(AetherGuideCharDB.powerLog, nil, "nothing saved")
    E:SetSetting("trackPower", true)
    UnitStat = function(_, i) return i, 10 + i end
    eq(CG:NotePower(), true, "on: noted")
    eq(#AetherGuideCharDB.powerLog, 1)
    local out = Capture(function() CH:Run("power") end)
    assert(out:find("Character power", 1, true), out)
    Capture(function() CH:Run("power clear") end)
    eq(#AetherGuideCharDB.powerLog, 0, "cleared")
    E:SetSetting("trackPower", false)
end)

test("alts: pace from levels this computer saw", function()
    local day = 86400
    local week, per = CG.Pace({ [10] = 0, [11] = day, [12] = 3 * day, [20] = 9 * day }, 9 * day)
    eq(week, 2, "levels this week"); eq(per, 1.5, "days a level from consecutive levels")
    local rec = CG.UpdateAlt({}, { lvl = 12, il = 15.5 }, 50)
    eq(rec.levels[12], 50); eq(rec.il, 15.5)
    CG.UpdateAlt(rec, { lvl = 12, il = 16 }, 99)
    eq(rec.levels[12], 50, "first time kept")
    local rows = CG.AltRows({ { key = "a", name = "Ann", level = 30, professions = { { name = "Mining", rank = 150 } } },
        { key = "b", name = "Bob", level = 40 } }, { a = { il = 30, levels = { [29] = 0, [30] = day } } }, day)
    eq(rows[1].name, "Bob", "highest level first")
    eq(rows[2].ilvl, 30); eq(rows[2].perLevel, 1)
    local text = table.concat(CG.AltLines(rows), "\n")
    assert(text:find("Mining 150", 1, true) and text:find("about 1.0 days a level", 1, true), text)
end)

test("portfolio: milestones once, capped, off by default, own entries", function()
    local p = { list = {}, seen = {} }
    local new = CG.NewMilestones(p.seen, { level = 34, ilvl = 27, professions = { { key = "Mining", name = "Mining", rank = 160 } },
        attune = { { name = "Molten Core", done = true }, { name = "Onyxia", done = false } } })
    local texts = {}
    for _, m in ipairs(new) do texts[#texts + 1] = m.text; CG.AddMilestone(p, m.key, m.text, 1) end
    local all = table.concat(texts, "|")
    assert(all:find("Reached level 30", 1, true) and not all:find("level 40", 1, true), all)
    assert(all:find("Item level 20", 1, true) and all:find("Mining 150", 1, true), all)
    assert(all:find("Attuned: Molten Core", 1, true) and not all:find("Onyxia", 1, true), all)
    eq(#CG.NewMilestones(p.seen, { level = 34 }), 0, "noted once")
    for i = 1, 10 do CG.AddMilestone(p, nil, "x" .. i, i, 4) end
    eq(#p.list, 4, "capped")
    AetherGuideCharDB = {}
    eq(CG:CheckMilestones(), 0, "off: nothing noted")
    Capture(function() CH:Run("portfolio add Killed Hogger alone") end)
    eq(AetherGuideCharDB.portfolio.list[1].text, "Killed Hogger alone", "your own entry")
    local out = Capture(function() CH:Run("portfolio") end)
    assert(out:find("Killed Hogger alone", 1, true), out)
    Capture(function() CH:Run("portfolio clear") end)
    eq(AetherGuideCharDB.portfolio, nil, "cleared")
end)

test("acquisition paths: checked first, estimates marked, done quests last", function()
    local paths = GP.Rank({
        { kind = "auction", verified = false, text = "Auction house: about 1g", needs = { "from your own scans, 2 days old" } },
        { kind = "quest", verified = false, done = true, text = "Quest reward: Old", needs = {} },
        { kind = "drop", verified = true, lo = 18, text = "Drops from VanCleef in The Deadmines", needs = { "a dungeon for levels 18 to 23" } },
        { kind = "drop", verified = true, lo = 50, text = "Drops from Later in Far", needs = {} },
    }, 20)
    eq(paths[1].text, "Drops from VanCleef in The Deadmines", "the dungeon at your level first")
    eq(paths[#paths].kind, "quest", "a quest you've done last")
    local lines = table.concat(GP.GraphLines("Cruel Barb", "One-Hand", paths), "\n")
    assert(lines:find("Cruel Barb (One-Hand)", 1, true), lines)
    assert(lines:find("(estimate)", 1, true) and lines:find("needs: a dungeon for levels 18 to 23", 1, true), lines)
    assert(table.concat(GP.GraphLines("X", nil, {}), "\n"):find("No way to get it", 1, true))
    eq(GP.RewardQuests({ [5] = { 1, 2 }, [9] = { 2 } }, 2)[2], 9, "quests listing an item")
    eq(GP.RewardQuests({ [5] = { 1, 2 }, [9] = { 2 } }, 7)[1], nil, "none")
    local r = GP.Recipes({ recipes = { [10] = { name = "A", makes = 99, from = 100 }, [11] = { name = "B", makes = 99, from = 50 }, [12] = { makes = 1 } } }, 99)
    eq(#r, 2); eq(r[1].recipe.name, "B", "easiest recipe first")
    local drops = GP.GuideDrops({ g = { kind = "walkthrough", id = "g", bosses = { { name = "Rag", loot = { 5, 6 } } } } }, 6)
    eq(drops[1].boss.name, "Rag", "raid boss loot")
end)

test("gear sets: names, limits, progress and goals", function()
    local sets = {}
    eq(select(2, GP.NewSet(sets, "two words")), "name", "one word")
    local s = GP.NewSet(sets, "Tank")
    eq(select(2, GP.NewSet(sets, "tank")), "exists", "same name")
    eq(GP.AddItem(s, 10), true); eq(select(2, GP.AddItem(s, 10)), "there", "once")
    GP.AddItem(s, 11); GP.AddItem(s, 12)
    local worn = function(id) return id == 10 end
    local have = function(id) return id == 11 and 1 or 0 end
    eq(GP.State(10, worn, have), "worn"); eq(GP.State(11, worn, have), "have"); eq(GP.State(12, worn, have), "missing")
    local got, total = GP:SetProgress(s, worn, have)
    eq(got, 2); eq(total, 3)
    local goals = { { kind = "item", what = 12, target = 1 } }
    local n = GP.ToGoals(s, goals, 8, function(id) return GP.State(id, worn, have) end)
    eq(n, 0, "already a goal")
    goals = {}
    n = GP.ToGoals(s, goals, 8, function(id) return GP.State(id, worn, have) end)
    eq(n, 1); eq(goals[1].what, 12)
    eq(GP.RemoveItem(s, 11), true); eq(#s.items, 2)
    AetherGuideCharDB = {}
    Capture(function() CH:Run("set new fire") end)
    Capture(function() CH:Run("set add fire 1234") end)
    eq(AetherGuideCharDB.gearSets[1].items[1], 1234, "added by command")
    local out = Capture(function() CH:Run("set fire") end)
    assert(out:find("fire: 0 of 1", 1, true), out)
    Capture(function() CH:Run("set goals fire") end)
    eq(AetherGuideCharDB.goals[1].what, 1234, "missing piece is a goal")
    Capture(function() CH:Run("set delete fire") end)
    eq(#AetherGuideCharDB.gearSets, 0, "deleted")
end)

test("resistances: only encounters the walkthroughs name", function()
    eq(table.concat(GP.SchoolsIn("Bring frost and nature resistance."), ","), "nature", "only '<school> resistance'")
    eq(table.concat(GP.SchoolsIn("Frost resistance needed."), ","), "frost")
    local guides = {
        raid = { kind = "walkthrough", id = "raid", dungeon = "Naxx", minLevel = 60,
            bosses = { { name = "Sapphiron", tactics = { all = "Frost resistance needed." }, checklist = { all = { "Frost resistance gear on" } } },
                       { name = "Patchwerk", tactics = { all = "Hit hard." } } } },
        brd = { kind = "walkthrough", id = "brd", dungeon = "BRD", minLevel = 52, bosses = {},
            tips = { { text = "Fire resistance helps against the lava elementals." } } },
        quest = { kind = "leveling", id = "q", steps = {}, tips = { { text = "Fire resistance." } } },
    }
    local enc = GP.ResistEncounters(guides)
    eq(#enc, 2, "Sapphiron once, BRD once, not a leveling guide")
    eq(enc[1].school, "fire"); eq(enc[1].boss, nil); eq(enc[2].boss, "Sapphiron")
    local best = GP.BestFor({ 1, 2, 3 }, "frost", function(id) return ({ 10, 0, 25 })[id] end, function(id) return id ~= 3 end)
    eq(#best, 1, "unusable and none left out"); eq(best[1].id, 1)
end)

test("abilities: trainer names, later ranks, documented uses", function()
    local book = {}
    eq(AC.RecordTrainer(book, { { name = "Rend", sub = "Rank 3", level = 20 }, { name = "Rend", sub = "Rank 3", level = 20 },
        { name = "Cleave", sub = "Rank 1", level = 20 }, { name = "Rend", sub = "Rank 4", level = 30 }, { name = "X", level = 0 } }), 2)
    eq(#book[20], 2, "each once"); eq(book[20][1], "Cleave (Rank 1)", "sorted")
    local later = AC.LaterRanks(book, "Rend", 20)
    eq(#later, 1); eq(later[1].level, 30)
    local uses = AC.Uses("Rend", {
        escapes = { { name = "Sprint", level = 10 } },
        advice = { all = { { kind = "play", text = "Keep Rend up on bosses." } }, arms = { { kind = "skip", text = "Skip X." } } },
        builds = { { id = "arms", name = "Arms", why = { ["Arms: Improved Rend"] = "More bleed." } } },
        notes = { "Train Rend at level 10.", "Buy food." },
    })
    eq(#uses, 3, "tip, talent, guide")
    local kinds = {}
    for _, u in ipairs(uses) do kinds[u.kind] = u.text end
    assert(kinds.tip:find("Keep Rend up", 1, true)); assert(kinds.talent:find("Improved Rend", 1, true))
    eq(kinds.guide, "Train Rend at level 10.")
    eq(AC.Uses("Sprint", { escapes = { { name = "Sprint", level = 10 } } })[1].kind, "escape")
    eq(#AC.Uses("", {}), 0, "no name")
end)

test("talent builds: points by tree, your match, strengths and cautions, differences", function()
    local a = { id = "arms", name = "Arms", picks = { "Arms: A", "Arms: A", "Arms: B", "Fury: C" }, why = { ["Arms: A"] = "x" } }
    local b = { id = "fury", name = "Fury", picks = { "Fury: C", "Fury: C", "Arms: A" } }
    local map = { ["Arms: A"] = { rank = 1 }, ["Fury: C"] = { rank = 0 } }
    local advice = { arms = { { kind = "play", text = "Hits hard." }, { kind = "skip", text = "Skip elites alone." } } }
    local r = AC.CompareBuild(a, map, advice)
    eq(r.points, 4); eq(r.trees.Arms, 3); eq(r.treeOrder[1], "Arms")
    eq(r.followed, 1, "one point matches"); eq(r.missing, 1, "Arms: B isn't in the game")
    eq(r.reasons, 1); eq(r.strengths[1], "Hits hard."); eq(r.cautions[1], "Skip elites alone.")
    local d = AC.Differences(a, b)
    eq(d.a[1].key, "Arms: A"); eq(d.a[1].n, 1); eq(#d.a, 2)
    eq(d.b[1].key, "Fury: C"); eq(d.b[1].n, 1)
    local out = Capture(function() CH:Run("talents") end)
    assert(out:find("Dungeons and classes pack", 1, true), out)
end)

test("training opportunities: waiting spells and points to spend", function()
    local list = AC.TrainingOpportunities({ level = 20, money = 100, trainAt = 20, trainCost = 500, moneyText = "5s", unspent = 2, nextTalent = "Deep Wounds" })
    eq(#list, 2)
    eq(list[1].kind, "training"); eq(list[1].command, "/ag training"); assert(list[1].reward < 0.5, "can't afford it")
    eq(list[2].title, "Spend 2 talent points")
    eq(#AC.TrainingOpportunities({ level = 20, trainAt = 22, unspent = 0 }), 0, "nothing yet")
    assert(E.Ascension.sources.abilities and E.Ascension.sources.gear, "sources registered")
    local ok = pcall(E.Opportunities, E, { level = 20 })
    assert(ok, "the Director can ask them")
end)

test("knowledge providers: item, ability and talent", function()
    assert(E.Ascension.providers.item and E.Ascension.providers.ability and E.Ascension.providers.talent)
    local r = E:KnowledgeSearch("1234", 5, { item = true })
    eq(r[1].kind, "item"); eq(r[1].command, "/ag character gear 1234")
    local lines = E:KnowledgeInspect("item", 1234)
    assert(type(lines) == "table" and lines[1], "the graph")
    E.ProfData = { data = { itemNames = { [77] = "Copper Chain Belt" }, recipes = { [5] = { name = "Copper Chain Belt", makes = 77, from = 35, profession = "Blacksmithing" } } } }
    GP.cache = {}
    r = E:KnowledgeSearch("chain belt", 5, { item = true })
    eq(r[1].id, 77, "a name the add-on knows")
    lines = table.concat(E:KnowledgeInspect("item", 77), "\n")
    assert(lines:find("Crafted: Copper Chain Belt", 1, true) and lines:find("Blacksmithing 35", 1, true), lines)
    E.ProfData = nil
    eq(#E:KnowledgeSearch("zzz", 5, { ability = true, talent = true }), 0, "nothing known")
end)

test("by dungeon: items you want that drop at your level", function()
    local paths = { [1] = { { kind = "drop", iid = 36, lo = 18, dungeon = "Deadmines" } },
        [2] = { { kind = "drop", iid = 36, lo = 18, dungeon = "Deadmines" } }, [3] = { { kind = "drop", iid = 99, lo = 50 } }, [4] = {} }
    local by = GP.ByDungeon({ 1, 2, 3, 4 }, function(id) return paths[id] end, 17)
    eq(#by[36].ids, 2); eq(by[99], nil, "too high")
end)

test("preparation profiles: your own lines, items counted, built-ins", function()
    local list = {}
    eq(select(2, PP.New(list, "dungeon")), "builtin")
    local p = PP.New(list, "Fishing")
    eq(p.name, "fishing")
    eq(PP.ParseLine("|cffffffff|Hitem:6256::|h[Fishing Pole]|h|r 1").id, 6256)
    eq(PP.ParseLine("4592 20").n, 20, "id and count")
    eq(PP.ParseLine("Bait from the vendor").text, "Bait from the vendor")
    eq(PP.ParseLine("  "), nil)
    PP.AddLine(p, PP.ParseLine("4592 20")); PP.AddLine(p, PP.ParseLine("Bait"))
    local items = PP.CustomItems(p, function() return 5 end, function() return "Oily Blackmouth" end)
    eq(items[1].ok, false); assert(items[1].text:find("5 of 20", 1, true))
    eq(items[2].ok, false); eq(items[2].manual, true)
    p.lines[2].done = true
    local rows, todo = PP.Rows("Fishing", PP.CustomItems(p, function() return 20 end))
    eq(todo, 0); assert(rows[1].text:find("all set", 1, true))
    for i = 1, 20 do PP.AddLine(p, { text = "x" }) end
    eq(#p.lines, PP.MAX_LINES, "capped")
    AetherGuideCharDB = {}
    Capture(function() CH:Run("prep new fishing") end)
    Capture(function() CH:Run("prep add fishing Bring bait") end)
    local out = Capture(function() CH:Run("prep fishing") end)
    assert(out:find("Bring bait", 1, true) and out:find("1 to do", 1, true), out)
    Capture(function() CH:Run("prep tick fishing 1") end)
    eq(AetherGuideCharDB.prepProfiles[1].lines[1].done, true)
    out = Capture(function() CH:Run("prep raid") end)
    assert(out:find("Endgame pack", 1, true), out)
    out = Capture(function() CH:Run("prep") end)
    assert(out:find("questing", 1, true) and out:find("fishing", 1, true), out)
end)

test("the dashboard row lists the parts", function()
    local items = CG.HomeItems()
    assert(#items >= 10, "every part with a label")
    local labels = {}
    for _, it in ipairs(items) do labels[it.text] = true end
    assert(labels["Development"] and labels["Gear paths"] and labels["Preparation"] and labels["Portfolio"])
end)

H.done()
