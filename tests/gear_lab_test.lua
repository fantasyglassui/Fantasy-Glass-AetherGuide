-- 8.1 phase 17, Aether Equipment Laboratory (GearLab.lua, GearProfiles.lua,
-- GearEnchants.lua, the Rewards.lua weights hook, GearPaths.lua path fields).
-- Run from the repo root: lua5.1 tests/gear_lab_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DataLayer.lua", "Ascension.lua", "Panels.lua",
    "Packs.lua", "Branches.lua", "Alts.lua", "Goals.lua", "CharacterGrowth.lua", "GearPaths.lua",
    "GearProfiles.lua", "GearEnchants.lua", "GearLab.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local GL, GPR, GE, GP, CH = E.GearLab, E.GearProfiles, E.GearEnchants, E.GearPaths, E.CharacterHub
print("AetherGuide equipment lab")

local STR, STA, AGI, INT = "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_INTELLECT_SHORT"

-- A small item world: id -> { loc, class, sub, stats, req, name }
local ITEMS = {
    [101] = { loc = "INVTYPE_2HWEAPON", class = 2, sub = 1, stats = { [STR] = 10 }, req = 20, name = "Axe A" },
    [102] = { loc = "INVTYPE_2HWEAPON", class = 2, sub = 1, stats = { [STR] = 20 }, req = 25, name = "Axe B" },
    [103] = { loc = "INVTYPE_HEAD", class = 4, sub = 3, stats = { [STA] = 10 }, req = 20, name = "Helm" },
    [104] = { loc = "INVTYPE_HEAD", class = 4, sub = 3, stats = { [STA] = 30, [INT] = 20 }, req = 22, name = "Cloth-ish" },
}
local worn = {}
local function Id(x) return tonumber(tostring(x):match("(%d+)")) end
C_Item.GetItemInfoInstant = function(x)
    local id = Id(x); local it = ITEMS[id]
    if not it then return nil end
    return id, "", "", it.loc, 0, it.class, it.sub
end
C_Item.GetItemInfo = function(x)
    local id = Id(x); local it = ITEMS[id]
    if not it then return nil end
    local link = "item:" .. id
    return it.name, link, 2, 20, it.req, "", "", 1, it.loc, 0, 1
end
GetItemInfo = C_Item.GetItemInfo
function GetItemStats(link) local it = ITEMS[Id(link)]; return it and it.stats end
function GetInventoryItemLink(_, slot) return worn[slot] end
function GetInventoryItemID(_, slot) return worn[slot] and Id(worn[slot]) end
H.player.class = "WARRIOR"
H.player.level = 20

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

test("one part of /ag character with fourteen pieces (9.0: inspect, hands, setbonus, choose), listed on the menu", function()
    assert(CH.subs.lab, "lab part")
    eq(CH.subs.lab.label, "Equipment lab")
    eq(#GL.PARTS, 14)
    local out = Capture(function() CH:Run("lab") end)
    for _, p in ipairs(GL.PARTS) do assert(out:find(p.word .. ":", 1, true), p.word) end
end)

test("8161 quest chain: prerequisites first, done ones left out, no loops", function()
    local pre = { [3] = { 2 }, [2] = { 1, 3 }, [1] = {} }
    local done = { [1] = true }
    local chain = GL.QuestChain(3, function(q) return pre[q] end, function(q) return done[q] end)
    eq(table.concat(chain, ","), "2,3")
    eq(#GL.QuestChain(1, function(q) return pre[q] end, function(q) return done[q] end), 0, "done")
end)

local function Look(over)
    local look = {
        level = 20, chain = function(q) return q == 7 and { 6, 7 } or {} end, title = function(q) return "Q" .. q end,
        questState = function(q) return q == 6 and "in your quest log" or nil end,
        dropText = function() return "Boss in Deadmines (levels 17 to 26)" end,
        recipeFrom = function() return "Tailoring trainer" end,
        reagents = function() return { { id = 900, count = 4 }, { id = 901, count = 1 } } end,
        have = function(id) return id == 900 and 4 or 0 end,
        name = function(id) return "Mat" .. id end,
        source = function(id) return id == 901 and "sold by Vendor (Town)" or nil end,
        vendorPrice = function() return 1500 end,
        craftCost = function(m) return #m == 2 and 2000 or nil end,
        trainerCost = function() return 500 end,
        runMinutes = function() return nil end,
        guessMinutes = 45,
        stepSeconds = function() return 60 end,
    }
    for k, v in pairs(over or {}) do look[k] = v end
    return look
end

test("8161 needs: quests, boss, crafting with materials, level", function()
    local needs = GL.Needs({ kind = "quest", q = 7 }, Look())
    eq(needs[1].text, "1. Q6 (in your quest log)"); eq(needs[2].text, "2. Q7")
    local craft = GL.Needs({ kind = "craft", spell = 5, skill = 80, recipe = { profession = "Tailoring", from = 100, makes = 50 } }, Look())
    eq(craft[1].group, "craft"); eq(craft[1].ok, false, "skill short")
    assert(craft[1].text:find("100 (you have 80)", 1, true), craft[1].text)
    eq(craft[3].ok, true, "4 of 4"); eq(craft[4].ok, false)
    assert(craft[4].text:find("sold by Vendor", 1, true), "where to get what's missing")
    local drop = GL.Needs({ kind = "drop", lo = 22 }, Look())
    eq(drop[1].group, "level"); eq(drop[2].group, "boss")
    local lines = table.concat(GL.PlanLines("Thing", { { kind = "quest", q = 7, text = "Quest reward: Q7", verified = false } }, Look()), "\n")
    assert(lines:find("Estimated", 1, true), lines)
    assert(lines:find("[ ] 1. Q6", 1, true), lines)
    assert(GL.PlanLines("Nothing", {}, Look())[2]:find("No way", 1, true))
end)

test("8163 cost: labelled gold and time, nothing made up", function()
    local c = GL.Cost({ kind = "craft", spell = 5, skill = 120, recipe = { from = 100, makes = 50 } }, Look())
    eq(c.gold, 2500, "materials plus trainer fee"); eq(c.goldConf, GL.ESTIMATE)
    local none = GL.Cost({ kind = "craft", spell = 5, recipe = {} }, Look({ craftCost = function() return nil end }))
    eq(none.gold, nil, "unpriced material: no total")
    local drop = GL.Cost({ kind = "drop", iid = 1 }, Look())
    eq(drop.minutes, 45); eq(drop.minutesConf, GL.GUESS, "a guess until you've run it")
    local mine = GL.Cost({ kind = "drop", iid = 1 }, Look({ runMinutes = function() return 30, 4 end }))
    eq(mine.minutes, 30); eq(mine.minutesConf, GL.ESTIMATE)
    local q = GL.Cost({ kind = "quest", q = 7 }, Look())
    eq(q.minutes, 6, "2 quests x 3 steps x a minute")
    local unknown = GL.Cost({ kind = "quest", q = 7 }, Look({ stepSeconds = function() return nil end }))
    eq(unknown.minutes, nil, "no pace: no time")
    eq(GL.Cost({ kind = "auction", price = 900, age = 2 }, Look()).gold, 900)
    eq(GL.Cost({ kind = "vendor" }, Look()).goldConf, GL.SURE)
    assert(GL.CostText({ notes = {} }):find("no cost", 1, true))
    local text = GL.CostText({ gold = 10000, goldConf = 0.5, minutes = 30, minutesConf = 0.2 })
    assert(text:find("Estimated", 1, true) and text:find("Unverified", 1, true), text)
end)

test("8164 longevity: the next better item for the slot", function()
    local item = { id = 1, slot = "head", score = 10, at = 20 }
    local cands = { { id = 2, slot = "head", score = 10.2, at = 22 }, { id = 3, slot = "head", score = 15, at = 28 },
        { id = 4, slot = "head", score = 20, at = 34 }, { id = 5, slot = "legs", score = 99, at = 21 } }
    local nextUp, levels, outdated = GL.NextUpgrade(item, cands, 20, 40)
    eq(nextUp.id, 3, "not a hair better, not another slot"); eq(levels, 8); eq(outdated, nil)
    local none, left = GL.NextUpgrade({ id = 1, slot = "head", score = 50, at = 20 }, cands, 20, 40)
    eq(none, nil); eq(left, 20, "to the horizon")
    local _, _, old = GL.NextUpgrade({ id = 1, slot = "head", score = 5, at = 30 }, cands, 30, 50)
    eq(old.id, 3, "a better one is there already")
end)

test("8165 alternatives: easier, close enough, easiest first", function()
    local target = { id = 1, slot = "head", score = 20, rank = 6, at = 30 }
    local cands = { { id = 2, slot = "head", score = 18, rank = 2, at = 30 }, { id = 3, slot = "head", score = 19, rank = 3, at = 30 },
        { id = 4, slot = "head", score = 10, rank = 1, at = 20 }, { id = 5, slot = "head", score = 25, rank = 8, at = 40 } }
    local alts = GL.Alternatives(target, cands)
    eq(#alts, 2, "too weak and harder left out"); eq(alts[1].id, 2); eq(alts[2].id, 3)
end)

test("8167 weapon roadmap: each step better than the last", function()
    local cands = { { id = 1, slot = "mainhand", score = 12, at = 22 }, { id = 2, slot = "mainhand", score = 12.1, at = 23 },
        { id = 3, slot = "mainhand", score = 20, at = 30 }, { id = 4, slot = "mainhand", score = 8, at = 21 },
        { id = 5, slot = "ranged", score = 3, at = 25 } }
    local road = GL.Roadmap(cands, { mainhand = 10, ranged = 0 })
    eq(#road.mainhand, 2); eq(road.mainhand[1].id, 1); eq(road.mainhand[2].id, 3)
    eq(#road.ranged, 1); eq(#road.offhand, 0)
end)

test("8162 loadouts: best per slot, two rings, totals", function()
    local a = { { id = 1, slot = "finger", score = 3 }, { id = 2, slot = "finger", score = 5 }, { id = 3, slot = "finger", score = 1 },
        { id = 4, slot = "head", score = 10 } }
    local b = { { id = 5, slot = "head", score = 12 }, { id = 6, slot = "feet", score = 4 } }
    local rows, ta, tb = GL.CompareLoadouts(a, b)
    eq(ta, 18); eq(tb, 16)
    eq(rows[1].slot, "head"); eq(rows[#rows].slot, "finger")
    local ring = rows[#rows]
    eq(#ring.a, 2); eq(ring.sa, 8)
    local lines = table.concat(GL.CompareLines("A", "B", rows, ta, tb, "weights"), "\n")
    assert(lines:find("Total: 18.0 against 16.0 (-11%)", 1, true), lines)
end)

test("8169 conflicts: one quest's choices, quests that rule each other out, the plan", function()
    local wanted = { [10] = "wishlist", [11] = "set tank", [20] = "goal", [30] = "wishlist" }
    local index = { [1] = { 10, 11, 12 }, [2] = { 20 }, [3] = { 30, 31 } }
    local excl = function(q) return q == 2 and { 3 } or q == 3 and { 2 } or {} end
    local plan = { [3] = 31 }
    local list = GL.Conflicts(wanted, index, excl, plan, function() return nil end)
    local kinds = {}
    for _, c in ipairs(list) do kinds[c.kind] = c end
    eq(kinds.choice.sure, false, "from the reference: maybe"); eq(#kinds.choice.items, 2)
    eq(kinds.excl.sure, true); eq(kinds.excl.quests[1], 2); eq(kinds.excl.quests[2], 3)
    eq(kinds.plan.planned, 31)
    -- From the quest log: only real choices count, and a fixed reward is no conflict.
    local exact = function(q) if q == 1 then return { choices = { [10] = true, [12] = true }, fixed = { [11] = true } } end end
    local l2 = GL.Conflicts(wanted, index, function() return {} end, {}, exact)
    eq(#l2, 0, "11 comes anyway")
    local exact2 = function(q) if q == 1 then return { choices = { [10] = true, [11] = true }, fixed = {} } end end
    local l3 = GL.Conflicts(wanted, index, function() return {} end, {}, exact2)
    eq(#l3, 1); eq(l3[1].sure, true)
    assert(GL.ConflictLines({})[1]:find("No conflicts", 1, true))
end)

test("8170 worth: value for the cost, gold as time when known", function()
    local rows = GL.Worth({
        { id = 1, gain = 10, lasts = 2, minutes = 60 },
        { id = 2, gain = 5, lasts = 10, gold = 100000 },
        { id = 3, gain = 4, lasts = 5 },
    }, 50000)
    eq(rows[1].id, 3, "free beats costly"); eq(rows[1].value, 20)
    eq(rows[2].id, 2, "50 per 2.25h beats 20 per 1.25h"); eq(rows[3].id, 1)
    local noRate = GL.Worth({ { id = 2, gain = 5, lasts = 10, gold = 100000 }, { id = 1, gain = 10, lasts = 2, minutes = 60 } })
    eq(noRate[1].id, 2, "without a rate gold isn't counted as time")
end)

test("8168 profiles: presets, weights, use and off change scoring", function()
    AetherGuideCharDB = {}
    local base = E:ClassStatWeights("WARRIOR")
    eq(base[STR], 1.0)
    base[STR] = 99
    eq(E:ClassStatWeights("WARRIOR")[STR], 1.0, "a copy")
    local s = GPR.Store()
    eq(select(2, GPR.New(s, "two words")), "name")
    eq(select(2, GPR.New(s, "x", "fishing")), "activity")
    local tank = GPR.New(s, "tank", "tank", "WARRIOR", E:ClassStatWeights("WARRIOR"))
    eq(tank.w[STA], 1.2, "stamina doubled"); eq(tank.w["ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"], 1.5)
    local heal = GPR.Preset(E:ClassStatWeights("PRIEST"), "healer")
    eq(heal["ITEM_MOD_MANA_REGENERATION_SHORT"], 1.5); eq(heal[STR], nil)
    eq(select(2, GPR.SetWeight(tank, "luck", 1)), "stat")
    eq(select(2, GPR.SetWeight(tank, "sta", 11)), "value")
    eq(GPR.SetWeight(tank, "int", 2), true); eq(tank.w[INT], 2)
    eq(GPR.SetWeight(tank, "int", 0), true); eq(tank.w[INT], nil, "zero removes it")
    for i = 2, GPR.MAX do GPR.New(s, "p" .. i, nil, "WARRIOR", {}) end
    eq(select(2, GPR.New(s, "more")), "full")

    worn = {}
    local plain = E:ScoreItemForClass("item:103", "WARRIOR", 20)
    eq(plain, 6 + 0.3, "usual: 10 stamina x 0.6 plus mail")
    local said = Capture(function() CH:Run("lab profile use tank") end)
    eq(s.active, "tank", said)
    eq(E:ScoreItemForClass("item:103", "WARRIOR", 20), 12 + 0.3, "stamina weighs 1.2 now")
    eq(E:ScoreItemForClass("item:103", "PALADIN", 20) ~= 12.3, true, "only for the profile's class")
    Capture(function() CH:Run("lab profile set tank stamina 3") end)
    eq(E:ScoreItemForClass("item:103", "WARRIOR", 20), 30.3)
    local out = Capture(function() CH:Run("lab profile") end)
    assert(out:find("tank (tanking) - in use", 1, true), out)
    Capture(function() CH:Run("lab profile off") end)
    eq(E:ScoreItemForClass("item:103", "WARRIOR", 20), plain, "off: the usual weights")
    eq(GPR.With(tank, function() return E:ScoreItemForClass("item:103", "WARRIOR", 20) end), 30.3, "scored with it for a moment")
    eq(E:ScoreItemForClass("item:103", "WARRIOR", 20), plain, "and back")
    Capture(function() CH:Run("lab profile use tank") end)
    Capture(function() CH:Run("lab profile delete tank") end)
    eq(s.active, nil, "deleting the one in use turns it off")
    eq(E:ScoreItemForClass("item:103", "WARRIOR", 20), plain)
    assert(GPR.WeightText({ [STA] = 2, [STR] = 1 }):find("^stamina 2, strength 1"), GPR.WeightText({ [STA] = 2, [STR] = 1 }))
end)

test("8166 enchants: parsed from recipe names, fitted to what you wear", function()
    eq(select(1, GE.Parse("Enchant Bracer - Lesser Stamina")), "bracer")
    eq(select(2, GE.Parse("Enchant 2H Weapon - Impact")), "Impact")
    eq(GE.Parse("Enchanted Leather"), nil); eq(GE.Parse("Enchant Ring - Nope"), nil)
    eq(GE.Fits("weapon", 16, "INVTYPE_WEAPON"), true)
    eq(GE.Fits("2h weapon", 16, "INVTYPE_WEAPON"), false)
    eq(GE.Fits("shield", 17, "INVTYPE_HOLDABLE"), false)
    eq(GE.Fits("bracer", 9, "INVTYPE_WRIST"), true)
    eq(GE.Enchanted("|Hitem:100:0:0:0|h"), false); eq(GE.Enchanted("|Hitem:100:15:0:0|h"), true); eq(GE.Enchanted("x"), nil)
    local data = { recipes = {
        [1] = { name = "Enchant Bracer - Minor Health", profession = "Enchanting", from = 1, reagents = { { 900, 1 } } },
        [2] = { name = "Enchant Bracer - Strength", profession = "Enchanting", from = 180, reagents = { { 901, 2 } } },
        [3] = { name = "Light Armor Kit", profession = "Leatherworking", from = 1, makes = 5 },
    } }
    local cat = GE.Catalog(data, { ["enchant bracer - strength"] = true, ["enchant boots - stamina"] = true })
    eq(#cat, 3, "two from the pack, one from your window")
    eq(cat[1].name, "Enchant Bracer - Strength"); eq(cat[1].known, true)
    local boots = GE.ForSlot(cat, 8, "INVTYPE_FEET")
    eq(#boots, 1); eq(boots[1].from, "window"); eq(boots[1].name, "Enchant Boots - Stamina")
    eq(#GE.ForSlot(cat, 9, "INVTYPE_WRIST"), 2)
    local lines = table.concat(GE.EnchantLines(cat[2], { skill = 50, count = function() return 0 end, name = function(id) return "Mat" .. id end,
        cost = function() return "5s" end, source = function() return "Enchanting trainer" end }), "\n")
    assert(lines:find("Enchanting 1, you have 50", 1, true), lines)
    assert(lines:find("1 Mat900 (0)", 1, true), lines)
    assert(lines:find("Estimated", 1, true), lines)
    assert(lines:find("Recipe from: Enchanting trainer", 1, true), lines)
end)

test("gear paths carry what each way came from", function()
    E.GuideRewardIndex = { [77] = { 103 } }
    GP.cache = {}
    local paths = GP:Paths(103)
    local q
    for _, p in ipairs(paths) do if p.kind == "quest" then q = p end end
    assert(q, "quest path")
    eq(q.q, 77)
    E.GuideRewardIndex = nil
end)

test("commands run without the packs and say what's missing", function()
    AetherGuideCharDB = {}
    worn = { [1] = "item:103", [16] = "item:101" }
    local out = Capture(function() CH:Run("lab plan") end)
    assert(out:find("Which item?", 1, true), out)
    out = Capture(function() CH:Run("lab cost 103") end)
    assert(out:find("Helm", 1, true), out)
    out = Capture(function() CH:Run("lab plan 103") end)
    assert(out:find("No way to get it", 1, true), out)
    out = Capture(function() CH:Run("lab lasts") end)
    assert(out:find("Helm", 1, true) or out:find("item:103", 1, true), out)
    out = Capture(function() CH:Run("lab weapons") end)
    assert(out:find("Weapon", 1, true), out)
    out = Capture(function() CH:Run("lab conflicts") end)
    assert(out:find("No conflicts", 1, true), out)
    out = Capture(function() CH:Run("lab worth") end)
    assert(out:find("Upgrades", 1, true), out)
    out = Capture(function() CH:Run("lab enchants") end)
    assert(out:find("No enchant", 1, true), out)
    out = Capture(function() CH:Run("lab compare worn nothing") end)
    assert(out:find("Compare two loadouts", 1, true), out)
    Capture(function() CH:Run("set new alt") end)
    Capture(function() CH:Run("set add alt 102") end)
    Capture(function() CH:Run("set add alt 104") end)
    out = Capture(function() CH:Run("lab compare worn alt") end)
    assert(out:find("Total:", 1, true), out)
    out = Capture(function() CH:Run("lab instead 103") end)
    assert(out:find("Helm", 1, true) or out:find("item:103", 1, true), out)
end)

H.done()
