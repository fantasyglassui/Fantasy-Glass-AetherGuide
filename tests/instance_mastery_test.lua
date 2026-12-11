-- 8.1 phase 10, dungeon and raid mastery: progression tree, learning mode,
-- loot comparison, quest chains, route alternatives, role library, supply
-- scenarios, encounter journal, mastery and the raid preparation tree.
-- Run from the repo root: lua5.1 tests/instance_mastery_test.lua
local now = 1000
function GetTime() return now end
local clock = 100000
time = function() return clock end
local where = { inside = false, kind = "party", iid = nil, name = "The Deadmines" }
IsInInstance = function() return where.inside, where.inside and where.kind or "none" end
GetInstanceInfo = function() return where.name, where.kind, 1, "Normal", 5, 0, false, where.iid end
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteNotice.lua", "Session.lua", "Pace.lua",
    "Comms.lua", "Party.lua", "Walkthrough.lua", "PreRun.lua", "RunHistory.lua", "DungeonData.lua", "DungeonLoot.lua",
    "DungeonGear.lua", "RoleCards.lua", "RaidTactics.lua", "RaidChecklist.lua", "Consumables.lua", "PackData.lua",
    "Ascension.lua", "EndgamePlan.lua", "RaidReady.lua", "DungeonAtlas.lua", "DungeonBriefing.lua", "DungeonSync.lua",
    "DungeonIntel.lua", "DungeonPrep.lua", "RaidJournal.lua", "QuestGraph.lua", "InstanceMastery.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local IM, DD = Engine.InstanceMastery, Engine.DungeonData
realPrint("AetherGuide dungeon and raid mastery")
assert(IM, "InstanceMastery loaded")

local printed = {}
local function quiet(fn)
    printed = {}
    print = function(s) printed[#printed + 1] = tostring(s) end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
    return table.concat(printed, "\n")
end
local function texts(rows)
    local t = {}
    for _, r in ipairs(rows) do t[#t + 1] = r.text end
    return table.concat(t, "\n")
end
local function page(name)
    local fn = Engine.ActivityPages[name:match("^[^:]+")]
    assert(fn, "no page " .. name)
    local rows = {}
    fn(name, rows, function() end)
    return rows
end
local function has(hay, needle) assert(hay:find(needle, 1, true), ("missing %q in:\n%s"):format(needle, hay)) end
local function hasnt(hay, needle) assert(not hay:find(needle, 1, true), ("unexpected %q in:\n%s"):format(needle, hay)) end

AetherGuideCharDB = AetherGuideCharDB or {}
Engine:RegisterGuide({ id = "wt_dm", title = "Deadmines walkthrough", kind = "walkthrough", faction = "Both", dungeon = "The Deadmines",
    instanceId = 36, minLevel = 15, maxLevel = 21,
    bosses = { { name = "Rhahk'Zor", npcId = 644, encounterId = 2741, where = "in the first room" }, { name = "Sneed", npcId = 643 },
        { name = "Edwin VanCleef", npcId = 639, where = "on the ship" } },
    tips = { { text = "Edwin VanCleef calls two helpers at half health." }, { text = "Bring food." } },
    steps = {
        H.at("TRAVEL", { optional = true, note = "In." }),
        { action = "COMPLETE", questId = 166, zoneMapId = 291, x = 40, y = 50, note = "The Defias Brotherhood: kill Edwin VanCleef." },
        { action = "BOSS", bossIndex = 1, note = "Kill Rhahk'Zor." },
        { action = "BOSS", bossIndex = 3, note = "Kill Edwin VanCleef." },
    } })
Engine:RegisterGuide({ id = "wt_sm", title = "Scarlet Monastery walkthrough", kind = "walkthrough", faction = "Both", dungeon = "Scarlet Monastery",
    instanceId = 189, minLevel = 30, maxLevel = 40,
    bosses = { { name = "Interrogator Vishas", npcId = 3983, wing = "Graveyard" }, { name = "Bloodmage Thalnos", npcId = 4543, wing = "Graveyard" },
        { name = "Houndmaster Loksey", npcId = 3974, wing = "Library" }, { name = "Herod", npcId = 3975, wing = "Armory" } },
    steps = { H.at("TRAVEL", { note = "In." }) } })
Engine:RegisterGuide({ id = "endgame_raid_onyxia_s_lair", title = "Onyxia's Lair raid walkthrough", kind = "walkthrough", purpose = "raid_walkthrough",
    faction = "Both", dungeon = "Onyxia's Lair", instanceId = 249, minLevel = 60, maxLevel = 60, raidSize = 40,
    bosses = { { name = "Onyxia", npcId = 10184, tactics = { all = "Three phases.", tank = "Hold her sideways.", healer = "Stay at her side." },
        loot = { 18423, 17068 }, checklist = { all = { "Fire resistance on" }, tank = { "Fear Ward ready" } } } },
    tips = { { text = "You need the Drakefire Amulet (Alliance) or the Horde attunement to enter." }, { text = "Bring fire resistance." } },
    steps = { H.at("TRAVEL", { note = "In." }) } })
Engine:RegisterGuide({ id = "endgame_raid_molten_core", title = "Molten Core raid walkthrough", kind = "walkthrough", purpose = "raid_walkthrough",
    faction = "Both", dungeon = "Molten Core", instanceId = 409, minLevel = 60, maxLevel = 60, raidSize = 40,
    bosses = { { name = "Lucifron", npcId = 12118 } }, steps = { H.at("TRAVEL", { note = "In." }) } })
Engine:RegisterGuide({ id = "endgame_alliance_onyxia_s_lair_attunement", title = "Onyxia's Lair attunement", purpose = "attunement",
    faction = "Alliance", steps = { H.at("ACCEPT", { questId = 4182, note = "Take Dragonkin Menace." }), H.at("TURNIN", { questId = 4182, note = "Hand in Dragonkin Menace." }),
        H.at("TURNIN", { questId = 6502, note = "Hand in Drakefire Amulet." }) } })
Engine:RegisterGuide({ id = "route_x", title = "Route", category = "Complete Campaign (12-60)", steps = {
    H.at("ACCEPT", { questId = 165, note = "Take The Defias Brotherhood part one." }),
    H.at("TURNIN", { questId = 165, note = "Hand in part one." }),
    H.at("ACCEPT", { questId = 166, dungeon = "The Deadmines", pre = { 165 }, note = "Take The Defias Brotherhood from Gryan." }),
    H.at("TURNIN", { questId = 166, note = "Hand it in to Gryan in Sentinel Hill." }),
    H.at("ACCEPT", { questId = 167, pre = { 166 }, note = "Take the follow-up." }),
} })
AetherGuide.DungeonExtras = {
    items = { [872] = { 3, 18, 17, 2, 1, -1 }, [5193] = { 3, 20, 16, 4, 1, -1 }, [5194] = { 3, 19, 16, 4, 1, -1 },
        [6446] = { 3, 20, 16, 4, 1, 128 } },
    loot = { [36] = { { npc = 644, name = "Rhahk'Zor", items = { 872, 5194 } }, { npc = 639, name = "Edwin VanCleef", items = { 5193, 6446 } } } },
    roles = { [36] = { [639] = { tank = "Pick up the helpers.", healer = "Heal through it.", damage = "Kill the helpers first." } } },
    tank = { [36] = { "Pull the casters around corners." } },
    tankGeneral = { "Mark the kill order before you pull." },
    master = { [36] = { lines = { "Worth killing: Edwin VanCleef (quest).", "Nothing else." } } },
}
Engine:RegisterPackData("consumables", {
    endgame_raid_onyxia_s_lair = { raid = "Onyxia's Lair", items = {
        { id = 13457, n = 5, roles = { "tank", "healer", "melee", "caster" }, why = "fire protection", src = "Alchemy" },
        { id = 13444, n = 10, roles = { "healer" }, why = "mana", src = "Alchemy" } } },
    endgame_raid_molten_core = { raid = "Molten Core", items = {
        { id = 13457, n = 10, roles = { "tank", "melee" }, why = "fire protection" },
        { id = 3825, n = 2, roles = { "tank" }, why = "health" } } },
})
local dm = Engine:GetGuide("wt_dm")
local sm = Engine:GetGuide("wt_sm")
local ony = Engine:GetGuide("endgame_raid_onyxia_s_lair")
H.player.level = 18

---------------------------------------------------------------------------
test("8091 the progression tree: requirements, bosses in order, quests and what's after", function()
    local st = { level = 18, quests = { { questId = 166, title = "The Defias Brotherhood", state = "log" }, { questId = 9, title = "X", state = "take" } },
        links = { [3] = { quests = { { questId = 166, title = "The Defias Brotherhood", state = "log" } }, wishes = 2 } },
        kills = function(i) return i == 1 and 3 or 0 end, down = function(i) return i == 2 end, learned = function(i) return i == 1 end }
    local nodes = IM.Tree(dm, st)
    local all = {}
    for _, n in ipairs(nodes) do all[#all + 1] = n.text end
    local s = table.concat(all, "\n")
    has(s, "Before you go in"); has(s, "Level 15 to 21 (you're 18)"); has(s, "1 quests to take first")
    has(s, "1. Rhahk'Zor (killed 3 times) (learned)"); has(s, "2. Sneed (down this run)"); has(s, "Usually after Sneed")
    has(s, "Quest: The Defias Brotherhood"); has(s, "2 drops on your wishlist"); has(s, "After the run")
    eq(nodes[2].ok, true, "level met")
    for _, n in ipairs(nodes) do
        if n.text:find("Edwin", 1, true) then eq(n.ok, false, "not killed yet"); eq(n.page, "imlearn:36:3", "a boss opens learning") end
    end
    -- Too low.
    st.level = 10
    eq(IM.Tree(dm, st)[2].ok, false, "under the range")
    -- Wings.
    local w = IM.Wings(sm)
    eq(#w, 3, "three wings"); eq(w[1].wing, "Graveyard"); eq(#w[1].list, 2, "two bosses in the graveyard")
    eq(#IM.Wings(dm), 1, "no wings: one group"); eq(IM.Wings(dm)[1].wing, nil)
    local smTree = IM.Tree(sm, { level = 35 })
    local t2 = {}
    for _, n in ipairs(smTree) do t2[#t2 + 1] = n.text end
    has(table.concat(t2, "\n"), "Wing: Library")
    -- A raid's attunement and the walkthrough's need.
    local rt = IM.Tree(ony, { level = 60, attune = { { title = "Onyxia's Lair attunement", done = false } }, needs = { "You need the amulet." } })
    eq(rt[3].text, "Attunement: Onyxia's Lair attunement"); eq(rt[3].ok, false); eq(rt[3].page, "imraidprep:249")
    -- The page in the game, and the boss links read from the walkthrough.
    local links = IM.BossLinks(dm, { { questId = 166, title = "Q", state = "log" } }, function(id) return id == 5193 end)
    eq(#links[3].quests, 1, "VanCleef's quest"); eq(links[3].wishes, 1, "one wishlist drop"); eq(#links[1].quests, 0)
    local p = texts(page("imtree:36"))
    has(p, "Progression tree: The Deadmines"); has(p, "Rhahk'Zor"); has(p, "Ways through it")
    has(texts(page("imtree")), "pick a dungeon or raid")
end)

test("8092 learning mode: basics first, then your role, the group and your own notes", function()
    local d = { role = "damage", x = AetherGuide.DungeonExtras, card = AetherGuide.DungeonExtras.roles[36][639], kills = 2, avg = 600 }
    local st = IM.Stages(dm, 3, d)
    eq(#st, 4, "four stages")
    local function lines(k) local t = {}; for _, l in ipairs(st[k].lines) do t[#t + 1] = l.text end; return table.concat(t, "\n") end
    has(lines(1), "Boss 3 of 3 in The Deadmines."); has(lines(1), "Where: on the ship.")
    eq(lines(2), "Kill the helpers first.", "your role only")
    has(lines(3), "tank: Pick up the helpers."); has(lines(3), "healer: Heal through it.")
    has(lines(3), "Edwin VanCleef calls two helpers"); hasnt(lines(3), "Bring food")
    has(lines(3), "At 60: Worth killing: Edwin VanCleef"); hasnt(lines(3), "Pulls here")
    has(lines(4), "Killed 2 times"); eq(st[4].lines[1].learned, true, "labelled as learned")
    eq(IM.Documented(st), true)
    -- A tank sees the pull notes; a raid boss reads its tactics and checklist.
    has(table.concat((function() local t = {}; for _, l in ipairs(IM.Stages(dm, 3, { role = "tank", x = d.x, card = d.card })[3].lines) do t[#t + 1] = l.text end; return t end)(), "\n"), "Pulls here")
    local o = IM.Stages(ony, 1, { role = "tank" })
    eq(o[1].lines[2].text, "Three phases.", "the general line in the basics")
    has(o[1].lines[3].text, "Everyone: Fire resistance on")
    eq(o[2].lines[1].text, "Hold her sideways."); has(o[2].lines[2].text, "Fear Ward ready")
    -- Nothing documented: says so, invents nothing.
    local bare = IM.Stages(sm, 2, { role = "healer" })
    eq(IM.Documented(bare), false, "only its place in the order")
    eq(#bare[2].lines, 0); eq(#bare[3].lines, 0); eq(#bare[4].lines, 0)
    eq(IM.Stages(dm, 9, {}), nil, "no such boss")
    -- The page shows stage by stage, and marking it learned is kept.
    local p1 = texts(page("imlearn:36:3"))
    has(p1, "Stage 1: The basics"); hasnt(p1, "Stage 2"); has(p1, "Show more: Your role")
    local p4 = texts(page("imlearn:36:3:4"))
    has(p4, "Stage 4: Your own notes"); hasnt(p4, "Show more")
    has(texts(page("imlearn:189:2:3")), "No documented tactics for this boss yet")
    eq(IM:IsLearned(36, dm.bosses[3]), false)
    local rows = page("imlearn:36:3")
    for _, r in ipairs(rows) do if r.text == "Mark this boss as learned" then r.onClick() end end
    eq(IM:IsLearned(36, dm.bosses[3]), true, "marked")
    has(texts(page("imlearn:36:3")), "You marked this boss as learned.")
    -- Capped.
    local store = {}
    for i = 1, 5 do store["k" .. i] = { at = i } end
    IM.Trim(store, 3)
    eq(store.k1, nil, "oldest gone"); eq(store.k2, nil); assert(store.k5)
end)

test("8093 loot compared slot by slot across bosses, best for you first", function()
    local entries = { { id = 5193, iid = 36, npc = 639, boss = "Edwin VanCleef" }, { id = 5194, iid = 36, npc = 644, boss = "Rhahk'Zor" },
        { id = 872, iid = 36, npc = 644, boss = "Rhahk'Zor" }, { id = 6446, iid = 36, npc = 639, boss = "Edwin VanCleef" },
        { id = 5193, iid = 36, npc = 639, boss = "again" }, { id = 999, iid = 36, npc = 1, boss = "?" } }
    local x = AetherGuide.DungeonExtras
    local look = {
        slot = function(id) local r = x.items[id]; return r and IM.INV_SLOT[r[3]] end,
        usable = function(id) return id ~= 6446 end,
        score = function(id) return ({ [5193] = 10, [5194] = 20, [872] = 5 })[id] end,
        upgrade = function(id) return id == 5193 and 3 or nil end,
        level = function(id) return x.items[id] and x.items[id][2] end,
        wished = function(id) return id == 872 end,
    }
    local slots = IM.LootBySlot(entries, look)
    eq(#slots, 2, "back and two-hand"); eq(slots[1].slot, "Back"); eq(slots[2].slot, "Two-hand")
    eq(#slots[1].items, 2, "the cloth one for mages only is left out, each item once")
    eq(slots[1].items[1].id, 5193, "the upgrade first, before a higher score")
    eq(slots[1].items[2].id, 5194); eq(slots[2].items[1].wished, true)
    local capped = IM.LootBySlot(entries, look, 1)
    eq(#capped[1].items, 1); eq(capped[1].more, 1, "one more counted")
    eq(#IM.LootBySlot({}, look), 0, "nothing listed")
    -- The page in the game (no stat weights in the test: listed drops in level order).
    local p = texts(page("imloot:36"))
    has(p, "Loot in The Deadmines, slot by slot"); has(p, "Rhahk'Zor")
    has(texts(page("imloot")), "Loot in the dungeons for your level")
end)

test("8094 the quest chains around a dungeon: before, inside and after", function()
    local pre = { [166] = { 165 }, [165] = { 164 }, [164] = { 163 }, [163] = { 162 } }
    local opens = { [166] = { 167 }, [167] = { 168, 166 } }
    local look = { pre = function(q) return pre[q] end, opens = function(q) return opens[q] end }
    local c = IM.Chains({ 166 }, look)
    eq(table.concat(c.inside, ","), "166"); eq(table.concat(c.before, ","), "165,164,163", "three steps back")
    eq(table.concat(c.after, ","), "167,168", "inside isn't repeated after"); eq(c.cut, false)
    local small = IM.Chains({ 166 }, look, 3, 3, 2)
    eq(small.cut, true, "capped"); eq(#small.before, 1)
    eq(#IM.Chains({}, look).before, 0, "no quests")
    -- In the game, from the route's pickups.
    local p = texts(page("imquests:36"))
    has(p, "Quest chains around The Deadmines"); has(p, "Before the dungeon"); has(p, "After the dungeon")
end)

test("8095 route alternatives: full clear, wings, only what you need, your usual order", function()
    local o = IM.RouteOptions(sm, { need = { [4] = true }, median = 2400 })
    eq(o[1].key, "full"); eq(#o[1].bosses, 4); eq(o[1].seconds, 2400); eq(o[1].timed, "runs")
    eq(o[2].key, "wing:Graveyard"); eq(#o[2].bosses, 2); eq(o[2].seconds, 1200); eq(o[2].timed, "estimate")
    eq(o[5].key, "need"); eq(o[5].bosses[1], 4); assert(o[5].note, "says bosses may block the way")
    -- No runs: no times.
    local none = IM.RouteOptions(dm, {})
    eq(#none, 1, "one way: no wings, nothing needed"); eq(none[1].seconds, nil); eq(none[1].timed, nil)
    -- Everything needed: no separate option.
    eq(#IM.RouteOptions(dm, { need = { true, true, true } }), 1)
    -- Your usual order, when it differs.
    local t = { rows = { { index = 1, median = 300 }, { index = 2, median = 900 }, { index = 3, median = 600 } } }
    local u = IM.RouteOptions(dm, { timeline = t })
    eq(u[#u].key, "usual"); eq(table.concat(u[#u].bosses, ","), "1,3,2"); eq(u[#u].seconds, 900)
    t.rows[2].median = 500
    eq(IM.RouteOptions(dm, { timeline = t })[1].key, "full"); eq(#IM.RouteOptions(dm, { timeline = t }), 1, "same order: not repeated")
    local p = texts(page("imroutes:189"))
    has(p, "Only the Library wing"); has(p, "no time yet")
end)

test("8096 the role library lists only documented jobs", function()
    local x = AetherGuide.DungeonExtras
    local lines = IM.RoleLines(dm, x, "healer")
    eq(#lines, 1); eq(lines[1].boss, "Edwin VanCleef"); eq(lines[1].text, "Heal through it.")
    local raid = IM.RoleLines(ony, x, "tank")
    eq(#raid, 2, "tactics and the checklist"); has(raid[2].text, "Fear Ward ready")
    eq(#IM.RoleLines(ony, x, "damage"), 0, "no damage line documented")
    local lib = IM.RoleLibrary({ dm, sm, ony }, x, "healer")
    eq(#lib, 2, "Scarlet Monastery has nothing for healers")
    local p = texts(page("imroles:tank"))
    has(p, "Mark the kill order before you pull."); has(p, "Hold her sideways.")
    hasnt(texts(page("imroles:tank:36")), "Mark the kill order")
    has(texts(page("imroles:damage:189")), "Nothing documented for this role here yet.")
end)

test("8097 supply scenarios compare raids for your role", function()
    local CP = Engine.Consumables
    local data = Engine:PackData("consumables")
    local have = function(id) return id == 13457 and 3 or 0 end
    local a = IM.SupplyList(data.endgame_raid_onyxia_s_lair, "tank", have, CP.ForRoles)
    local b = IM.SupplyList(data.endgame_raid_molten_core, "tank", have, CP.ForRoles)
    eq(#a, 1, "the healer's mana isn't a tank's"); eq(#b, 2)
    local t = IM.SupplyTotals(b)
    eq(t.kinds, 2); eq(t.units, 12); eq(t.missing, 9)
    eq(IM.SupplyTotals(IM.SupplyList(data.endgame_raid_molten_core, "tank", nil, CP.ForRoles)).unknown, 2, "counts unknown")
    local rows = IM.CompareSupplies(a, b)
    eq(rows[1].id, 13457, "shared first"); eq(rows[1].a, 5); eq(rows[1].b, 10)
    eq(rows[2].id, 3825); eq(rows[2].a, nil); eq(rows[2].b, 2)
    eq(#IM.SupplyList(nil, "tank"), 0, "no list")
    AetherGuideCharDB.dungeonRole = "tank"
    local p = texts(page("imsupplies"))
    has(p, "Raid supplies for a tank"); has(p, "Molten Core: 2 kinds, 12 in all")
    local cmp = texts(page("imsupplies:249:409"))
    has(cmp, "Onyxia's Lair compared with Molten Core"); has(cmp, ": 5 / 10")
    AetherGuideCharDB.dungeonRole = nil
end)

test("8098 the encounter journal notes pulls only when on, and is capped", function()
    local store = {}
    IM.Observe(store, { id = 2741, name = "Rhahk'Zor", success = false, seconds = 40, deaths = 2 }, 10)
    local e = IM.Observe(store, { id = 2741, name = "Rhahk'Zor", success = true, seconds = 95.4 }, 20)
    eq(e.pulls, 2); eq(e.kills, 1); eq(e.wipes, 1); eq(e.best, 95); eq(e.deaths, 2)
    IM.Observe(store, { id = 2741, success = true, seconds = 80 }, 30)
    eq(store["2741"].best, 80); eq(store["2741"].last, 80); eq(store["2741"].name, "Rhahk'Zor", "name kept")
    eq(IM.Observe(store, {}, 1), nil, "nothing to key it by")
    eq(IM.JournalFor(store, dm.bosses[1]), store["2741"], "by encounter ID")
    IM.Observe(store, { name = "Sneed", success = true }, 40)
    eq(IM.JournalFor(store, dm.bosses[2]).kills, 1, "by name"); eq(IM.JournalFor(store, dm.bosses[3]), nil)
    has(table.concat(IM.JournalLines(store["2741"], function(s) return s .. "s" end), "\n"), "Fastest kill 80s")
    local big = {}
    for i = 1, IM.JOURNAL_MAX + 5 do IM.Observe(big, { id = i, success = true }, i) end
    local n = 0
    for _ in pairs(big) do n = n + 1 end
    eq(n, IM.JOURNAL_MAX, "capped"); eq(big["1"], nil, "oldest first")
    -- Events: nothing while off.
    AetherGuideCharDB.encounterObservations = nil
    fire("ENCOUNTER_START", 2741, "Rhahk'Zor", 1, 5)
    fire("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 5, 1)
    eq(AetherGuideCharDB.encounterObservations, nil, "off by default")
    quiet(function() Engine.slashCommands.instance.fn("journal on") end)
    eq(Engine:GetSetting("encounterJournal"), true)
    where.iid = 36
    fire("ENCOUNTER_START", 2741, "Rhahk'Zor", 1, 5)
    now = now + 75
    fire("PLAYER_DEAD")
    fire("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 5, 1)
    local j = AetherGuideCharDB.encounterObservations["2741"]
    eq(j.kills, 1); eq(j.best, 75); eq(j.deaths, 1); eq(j.iid, 36); eq(j.instance, "The Deadmines")
    has(texts(page("imlearn:36:1:4")), "Pulls 1: 1 kills, 0 wipes. (learned from your play)")
    has(texts(page("imjournal")), "Rhahk'Zor")
    quiet(function() Engine.slashCommands.instance.fn("journal clear") end)
    eq(next(AetherGuideCharDB.encounterObservations), nil, "cleared")
    quiet(function() Engine.slashCommands.instance.fn("journal off") end)
    eq(Engine:GetSetting("encounterJournal"), false)
end)

test("8099 mastery adds up kills, quests, learned bosses and a full clear", function()
    local s, w = IM.MasteryScore({ bosses = 4, killed = 4, quests = 2, questsDone = 2, learned = 4, full = true })
    eq(s, 100); eq(w, "mastered")
    s, w = IM.MasteryScore({ bosses = 4, killed = 2, quests = 0, questsDone = 0, learned = 0, full = false })
    eq(s, 33, "quests left out: 25 of 75"); eq(w, "learning")
    eq(select(2, IM.MasteryScore({ bosses = 0 })), "not started")
    eq(IM.Kills(dm.bosses[1], 36, { { instanceId = 36, bosses = { "Rhahk'Zor" } }, { instanceId = 43, bosses = { "Rhahk'Zor" } } }), 1, "only this dungeon's runs")
    eq(IM.Kills(ony.bosses[1], 249, {}, { bosses = { Onyxia = { n = 3 } } }), 3, "the raid journal counts")
    AetherGuideCharDB.dungeonRuns = { { name = "The Deadmines", instanceId = 36, seconds = 1800, bosses = { "Rhahk'Zor", "Sneed", "Edwin VanCleef" }, full = true } }
    local f = IM:MasteryFacts(dm)
    eq(f.killed, 3); eq(f.full, true); eq(f.learned, 1, "VanCleef was marked learned")
    has(texts(page("immastery:36")), "Bosses killed: 3 of 3")
    has(texts(page("immastery")), "Scarlet Monastery: 0% (not started)")
end)

test("8100 the raid preparation tree: attunement, equipment and supplies", function()
    local nodes = IM.RaidPrepTree({ attune = { { title = "Onyxia's Lair attunement", done = false, open = { "Drakefire Amulet" } } },
        needs = { "You need the amulet." }, ilvl = 55.4, ilvlTo = 63, resist = { "Bring fire resistance." }, fire = 20, wishes = 1,
        supplies = { { id = 13457, n = 5, have = 5, why = "fire" }, { id = 13444, n = 10, have = 2, src = "Alchemy" } },
        name = function(id) return "item" .. id end })
    local t = {}
    for _, n in ipairs(nodes) do t[#t + 1] = n.depth .. ":" .. n.text .. ":" .. tostring(n.ok) end
    local s = table.concat(t, "\n")
    has(s, "1:Attunement: Onyxia's Lair attunement:false"); has(s, "2:Hand in: Drakefire Amulet:false")
    has(s, "Your gear averages item level 55 (raid ready around 63).:false"); has(s, "Fire resistance: 20:false")
    has(s, "1:5/5 item13457, fire:true"); has(s, "1:2/10 item13444:false"); has(s, "2:Where to get it: Alchemy")
    hasnt(s, "Where to get it: nil")
    local empty = IM.RaidPrepTree({})
    local e = {}
    for _, n in ipairs(empty) do e[#e + 1] = n.text end
    has(table.concat(e, "\n"), "No attunement or key in our data"); has(table.concat(e, "\n"), "No supply list")
    -- In the game, with the attunement guide's hand-ins.
    local p = texts(page("imraidprep:249"))
    has(p, "Raid preparation tree: Onyxia's Lair"); has(p, "Attunement: Onyxia's Lair attunement")
    has(texts(page("imraidprep:36")), "pick a raid")
end)

test("/ag instance hands the mastery words over and keeps the rest", function()
    local opened
    Engine.Adaptive = { Open = function(_, p) opened = p end }
    quiet(function() Engine.slashCommands.instance.fn("tree deadmines") end); eq(opened, "imtree:36")
    quiet(function() Engine.slashCommands.instance.fn("learn vancleef") end); eq(opened, "imlearn:36:3")
    quiet(function() Engine.slashCommands.instance.fn("roles healer scarlet") end); eq(opened, "imroles:healer:189")
    quiet(function() Engine.slashCommands.instance.fn("roles deadmines") end); eq(opened, "imroles:damage:36")
    quiet(function() Engine.slashCommands.instance.fn("supplies onyxia molten") end); eq(opened, "imsupplies:249:409")
    quiet(function() Engine.slashCommands.instance.fn("mastery") end); eq(opened, "immastery")
    local out = quiet(function() Engine.slashCommands.instance.fn("raidprep deadmines") end)
    has(out, "isn't a raid")
    out = quiet(function() Engine.slashCommands.instance.fn("learn nobody") end)
    has(out, "no boss called nobody")
    quiet(function() Engine.slashCommands.instance.fn("scarlet") end); eq(opened, "instance:189", "a dungeon name still works")
    eq(IM:Command("deadmines"), false)
    has(texts(page("instance:36")), "Progression tree")
    -- Home: the next boss to learn where you are.
    Engine.GetActiveGuide = function() return dm end
    eq(#IM.HomeItems(), 1); has(IM.HomeItems()[1].text, "Rhahk'Zor")
    Engine.Adaptive = nil
end)

H.done()
