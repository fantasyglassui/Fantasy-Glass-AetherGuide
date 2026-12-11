-- 7.0 phase 06, dungeon and raid intelligence: route designer, encounter
-- preview, timeline, role readiness, bring list, loot planner, efficiency,
-- raid journal, group preparation and the instance knowledge center.
-- Run from the repo root: lua5.1 tests/dungeon_intel_test.lua
local now = 1000
function GetTime() return now end
local clock = 100000
time = function() return clock end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
local grouped = true
function IsInGroup(cat) if cat == 2 then return false end return grouped end
local party = { "Anna" }
function GetNumSubgroupMembers() return #party end
function UnitExists() return true end
function UnitName(unit)
    if unit == "player" then return "Me" end
    local i = tonumber((unit or ""):match("^party(%d)$"))
    return i and party[i] or nil
end
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { prefix = prefix, text = text, channel = channel } end,
}
local where = { inside = false, kind = "party", iid = nil }
IsInInstance = function() return where.inside, where.inside and where.kind or "none" end
GetInstanceInfo = function() return "Onyxia's Lair", where.kind, 1, "Normal", 40, 0, false, where.iid end
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteNotice.lua", "Session.lua", "Pace.lua",
    "Comms.lua", "Party.lua", "Walkthrough.lua", "PreRun.lua", "RunHistory.lua", "DungeonData.lua", "DungeonLoot.lua",
    "DungeonGear.lua", "RoleCards.lua", "RaidTactics.lua", "RaidChecklist.lua", "Consumables.lua", "PackData.lua",
    "Ascension.lua", "EndgamePlan.lua", "DungeonAtlas.lua", "DungeonBriefing.lua", "DungeonSync.lua",
    "DungeonIntel.lua", "DungeonPrep.lua", "RaidJournal.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local DD, DI, DP, RJ, RH = Engine.DungeonData, Engine.DungeonIntel, Engine.DungeonPrep, Engine.RaidJournal, Engine.RunHistory
realPrint("AetherGuide dungeon and raid intelligence")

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

AetherGuideCharDB = AetherGuideCharDB or {}
Engine:RegisterGuide({ id = "wt_dm", title = "Deadmines walkthrough", kind = "walkthrough", faction = "Both", dungeon = "The Deadmines",
    instanceId = 36, minLevel = 15, maxLevel = 21, mapIds = { 291 }, entrance = { zoneMapId = 1436, x = 42.5, y = 71.7 },
    bosses = { { name = "Rhahk'Zor", npcId = 644, where = "in the first room" }, { name = "Sneed", npcId = 643 },
        { name = "Edwin VanCleef", npcId = 639, where = "on the ship" } },
    tips = { { text = "VanCleef calls two helpers at half health." }, { text = "Bring a healing potion for VanCleef." } },
    steps = {
        H.at("TRAVEL", { optional = true, note = "In." }),
        { action = "COMPLETE", questId = 166, zoneMapId = 291, x = 40, y = 50, note = "The Defias Brotherhood: kill Edwin VanCleef." },
        { action = "BOSS", bossIndex = 1, note = "Kill Rhahk'Zor." },
        { action = "BOSS", bossIndex = 3, note = "Kill Edwin VanCleef." },
    } })
Engine:RegisterGuide({ id = "wt_wc", title = "Wailing Caverns walkthrough", kind = "walkthrough", faction = "Both", dungeon = "Wailing Caverns",
    instanceId = 43, minLevel = 17, maxLevel = 24, bosses = { { name = "Lady Anacondra", npcId = 3671 } }, steps = { H.at("TRAVEL", { note = "In." }) } })
Engine:RegisterGuide({ id = "wt_sm", title = "Scarlet Monastery walkthrough", kind = "walkthrough", faction = "Both", dungeon = "Scarlet Monastery",
    instanceId = 189, minLevel = 30, maxLevel = 40, bosses = { { name = "Herod", npcId = 3975 } }, steps = { H.at("TRAVEL", { note = "In." }) } })
Engine:RegisterGuide({ id = "endgame_raid_onyxia_s_lair", title = "Onyxia's Lair raid walkthrough", kind = "walkthrough", purpose = "raid_walkthrough",
    faction = "Both", dungeon = "Onyxia's Lair", instanceId = 249, minLevel = 60, maxLevel = 60, raidSize = 40,
    bosses = { { name = "Onyxia", npcId = 10184, tactics = { all = "Three phases.", tank = "Hold her sideways.", healer = "Stay at her side." },
        loot = { 18423, 17068 }, checklist = { all = { "Fire resistance on" }, tank = { "Fear Ward ready" } } } },
    tips = { { text = "You need the Drakefire Amulet (Alliance) or the Horde attunement to enter." }, { text = "Bring fire resistance." } },
    steps = { H.at("TRAVEL", { note = "In." }) } })
Engine:RegisterGuide({ id = "route_x", title = "Route", category = "Complete Campaign (12-60)", steps = {
    H.at("ACCEPT", { questId = 166, dungeon = "The Deadmines", note = "Take The Defias Brotherhood from Gryan." }),
    H.at("TURNIN", { questId = 166, note = "Hand it in to Gryan in Sentinel Hill." }),
} })
AetherGuide.DungeonExtras = {
    items = {},
    loot = { [36] = { { npc = 644, name = "Rhahk'Zor", items = { 872 } }, { npc = 639, name = "Edwin VanCleef", items = { 5193 } } },
        [43] = { { npc = 3671, name = "Lady Anacondra", items = { 5193, 6446 } } } },
    roles = { [36] = { [639] = { tank = "Pick up the helpers.", healer = "Heal through it.", damage = "Kill the helpers first." } } },
    tank = { [36] = { "Bring a stack of food: the ship is long.", "Pull the casters around corners." } },
}
AetherGuide.DungeonFloors = { [36] = { { name = "The Deadmines", floors = {
    { id = 291, name = "The Mine", paths = {}, stops = { { "Rhahk'Zor", "boss", 300, 400 } } },
    { id = 292, name = "Ironclad Cove", paths = {}, stops = { { "Edwin VanCleef", "boss", 600, 200 } } },
} } } }
Engine:RegisterPackData("consumables", { endgame_raid_onyxia_s_lair = { raid = "Onyxia's Lair",
    items = { { id = 13457, n = 5, roles = { "tank", "healer", "melee", "caster" }, why = "fire protection", src = "Alchemy" },
        { id = 13444, n = 10, roles = { "healer" }, why = "mana", src = "Alchemy" } } } })
local dm = Engine:GetGuide("wt_dm")
local ony = Engine:GetGuide("endgame_raid_onyxia_s_lair")
H.player.level = 18

---------------------------------------------------------------------------
test("7051 the dungeon plan adds, moves, suggests and ticks off runs", function()
    local list = {}
    eq(DI.PlanAdd(list, 36, "The Deadmines", 10), true, "added")
    eq(select(2, DI.PlanAdd(list, 36, "The Deadmines", 11)), "already", "once")
    DI.PlanAdd(list, 43, "Wailing Caverns", 12)
    eq(DI.PlanMove(list, 2, -1), true, "up"); eq(list[1].iid, 43, "moved")
    eq(DI.PlanMove(list, 1, -1), false, "already first")
    eq(DI.PlanRemove(list, 1).iid, 43, "removed")
    local full = {}
    for i = 1, DI.PLAN_MAX do DI.PlanAdd(full, i, "d" .. i, 0) end
    eq(select(2, DI.PlanAdd(full, 999, "x", 0)), "full", "capped")
    -- Done once a run there starts after it was added; later and past by level.
    local entry = { iid = 36, name = "The Deadmines", at = 50 }
    eq(DI.PlanStatus(entry, { { instanceId = 36, seconds = 900, at = 40 } }, 18, dm), "next", "an older run doesn't count")
    eq(DI.PlanStatus(entry, { { instanceId = 36, seconds = 900, at = 60 } }, 18, dm), "done", "run since")
    eq(DI.PlanStatus(entry, {}, 10, dm), "later", "too low")
    eq(DI.PlanStatus(entry, {}, 30, dm), "past", "outgrown")
    eq(DI.PlanStatus({ iid = 36, done = true }, {}, 18, dm), "done", "ticked by hand")
    local s = DI.Suggest({ { iid = 1, name = "B", minLevel = 20, maxLevel = 30 }, { iid = 2, name = "A", minLevel = 15, maxLevel = 21 },
        { iid = 3, name = "R", minLevel = 60, maxLevel = 60, raid = true }, { iid = 4, name = "Old", minLevel = 5, maxLevel = 10 },
        { iid = 5, name = "Far", minLevel = 40, maxLevel = 50 } }, 18, { [1] = nil })
    eq(#s, 2, "in range, not raids, not outgrown, not far ahead"); eq(s[1].name, "A", "lowest first")
    -- The command.
    AetherGuideCharDB.dungeonPlanList = nil
    local out = quiet(function() Engine.slashCommands.dungeonplan.fn("suggest") end)
    assert(out:find("added to your dungeon plan", 1, true), out)
    eq(#DI.PlanList(), 2, "Deadmines and Wailing Caverns (Scarlet Monastery is 12 levels ahead)")
    quiet(function() Engine.slashCommands.dungeonplan.fn("down 1") end)
    eq(DI.PlanList()[2].iid, 36, "moved down")
    quiet(function() Engine.slashCommands.dungeonplan.fn("add scarlet") end)
    eq(#DI.PlanList(), 3, "added by name")
    eq(DI:NextPlanned().guide, Engine:GetGuide("wt_wc"), "the first one to run now")
    assert(texts(page("dplan")):find("Your dungeon plan (3 of 20)", 1, true))
    out = quiet(function() Engine.slashCommands.dungeonplan.fn("") end)
    assert(out:find("Your own order of dungeons", 1, true), "the old plan still prints, with a pointer")
end)

test("7053 the timeline puts the walkthrough's order beside your times", function()
    local runs = {
        { name = "The Deadmines", instanceId = 36, seconds = 1800, bosses = { "Rhahk'Zor", "Edwin VanCleef" }, times = { 200, 1500 } },
        { name = "The Deadmines", instanceId = 36, seconds = 2000, bosses = { "Rhahk'Zor", "Sneed", "Edwin VanCleef" }, times = { 300, 700, 1700 } },
        { name = "The Deadmines", instanceId = 36, seconds = 1600, bosses = { "Edwin VanCleef", "Rhahk'Zor" } },
    }
    local t = DI.Timeline({ "Rhahk'Zor", "Sneed", "Edwin VanCleef" }, runs)
    eq(t.rows[1].kills, 3, "three kills"); eq(t.rows[1].timed, 2, "two timed"); eq(t.rows[1].median, 250, "median")
    eq(t.rows[1].fastest, 200, "fastest"); eq(t.rows[3].median, 1600, "VanCleef"); eq(t.median, 1800, "run median")
    local lines = table.concat(DI.TimelineLines(t, tostring, nil, true), "\n")
    assert(lines:find("1. Rhahk'Zor: about 250 into the run (2 of your runs, fastest 200)", 1, true), lines)
    assert(lines:find("checked data", 1, true), "verified apart from observed")
    local swapped = DI.Timeline({ "A", "B" }, { { seconds = 10, bosses = { "B", "A" }, times = { 100, 300 } } })
    eq(DI.OutOfOrder(swapped)[1][2], "B", "B usually before A")
    local diff, name = DI.Pace(t, { bosses = { "Rhahk'Zor" }, times = { 100 } })
    eq(diff, -150, "ahead"); eq(name, "Rhahk'Zor", "at")
    local off = table.concat(DI.TimelineLines(DI.Timeline({ "X" }, {}), tostring, nil, false), "\n")
    assert(off:find("No saved runs here yet.", 1, true) and off:find("Dungeon run details", 1, true), off)
    AetherGuideCharDB.dungeonRuns = runs
    local out = quiet(function() Engine.slashCommands.runs.fn("timeline deadmines") end)
    assert(out:find("encounter timeline for The Deadmines", 1, true), out)
    assert(texts(page("timeline:36")):find("Sneed", 1, true))
end)

test("7057 efficiency compares time, coverage, clears, deaths and the trend", function()
    local runs = {}
    for i = 1, 5 do
        runs[#runs + 1] = { name = "The Deadmines", instanceId = 36, seconds = i <= 3 and 1200 or 2400, deaths = 1,
            bosses = { "a", "b", "c" }, full = i == 1, wished = i == 1 and { "[Cape]" } or nil }
    end
    runs[#runs + 1] = { name = "Wailing Caverns", instanceId = 43, seconds = 3600, bosses = { "x" }, deaths = 0 }
    runs[#runs + 1] = { name = "Bad", seconds = 0 }
    local list = DI.Efficiency(runs, function(iid) return iid == 36 and 3 or 1 end)
    eq(#list, 2, "two dungeons, a zero-length run ignored")
    local d = list[1]
    eq(d.name, "The Deadmines", "more bosses an hour first")
    eq(d.runs, 5, "runs"); eq(d.coverage, 1, "every boss"); eq(d.fullRate, 0.2, "one full clear")
    eq(d.deaths, 1, "a death a run"); eq(d.best, 1200, "best"); eq(d.trend, -1200, "the last three are faster")
    eq(d.wished, 1, "wishlist drops")
    local lines = table.concat(DI.EfficiencyLines(list, tostring), "\n")
    assert(lines:find("Getting faster", 1, true), lines)
    assert(lines:find("100% of the bosses", 1, true), lines)
    eq(DI.EfficiencyLines({}, tostring)[1], "no dungeon runs saved yet. They're noted as you run them.", "empty")
    local out = quiet(function() Engine.slashCommands.runs.fn("stats") end)
    assert(out:find("dungeon efficiency", 1, true), out)
end)

test("7056 the loot plan covers the most wanted items in the fewest runs", function()
    local wants = {
        { id = 1, sources = { { 36, 639 }, { 43, 3671 } } },
        { id = 2, sources = { { 43, 3671 } } },
        { id = 3, sources = { { 36, 644 } } },
        { id = 4, sources = { { 249, 10184 } } },
        { id = 5, sources = {} },
    }
    local info = function(iid)
        return ({ [36] = { name = "DM", minLevel = 15, minutes = 30, order = { [644] = 1, [639] = 3 }, size = 3 },
            [43] = { name = "WC", minLevel = 17, order = { [3671] = 1 }, size = 1 },
            [249] = { name = "Ony", minLevel = 60, order = { [10184] = 1 }, size = 1 } })[iid]
    end
    local steps, unplaced = DI.LootPlan(wants, info, 18)
    eq(#steps, 3, "three runs"); eq(unplaced[1], 5, "no source")
    eq(steps[1].iid, 36, "a tie of two: the shorter, known run first")
    eq(#steps[1].items, 2, "items 1 and 3 there"); eq(steps[1].deepest, 3, "as far as VanCleef")
    eq(steps[2].iid, 43, "then WC for item 2"); eq(#steps[2].items, 1, "item 1 isn't counted twice")
    eq(steps[3].iid, 249, "the raid last: not for your level")
    local lines = table.concat(DI.LootPlanLines(steps, unplaced, 18, function(id) return "item" .. id end, function() return "boss" end), "\n")
    assert(lines:find("from level 60", 1, true) and lines:find("No dungeon in the data drops: item5", 1, true), lines)
    -- Raid walkthroughs list their own drops.
    local src = DI.SourcesFor(18423)
    eq(src[1][1], 249, "Onyxia's own loot list"); eq(src[1][2], 10184, "her npc")
    AetherGuideCharDB.lootWishlist = {}
    Engine.DungeonGear:Add(5193); Engine.DungeonGear:Add(872)
    local out = quiet(function() Engine.slashCommands.wishlist.fn("plan") end)
    assert(out:find("The Deadmines: 2 of your items", 1, true), out)
    assert(texts(page("lootplan")):find("Loot plan", 1, true))
end)

test("7054 role readiness scores tanks, healers and damage dealers apart", function()
    local f = { level = 18, minLevel = 15, maxLevel = 21, durability = 60, freeSlots = 10, supplies = true,
        wants = { food = true, water = true }, water = { have = 2, target = 20 }, low = {}, take = 1, bosses = 3,
        cards = { tank = 1, healer = 1, damage = 1 }, tankNotes = 2, consumables = {}, checklist = {} }
    local tank = DP.RoleChecks(f, "tank")
    local byKey = {}
    for _, c in ipairs(tank) do byKey[c.key] = c end
    eq(byKey.repair.ok, false, "60% isn't enough for a tank"); eq(byKey.pulls.ok, nil, "pull plan is a note")
    local dmg = DP.RoleChecks(f, "damage")
    for _, c in ipairs(dmg) do byKey[c.key] = c end
    eq(byKey.repair.ok, true, "60% is fine for damage")
    local heal = DP.RoleChecks(f, "healer")
    local hText = {}
    for _, c in ipairs(heal) do hText[#hText + 1] = c.text end
    assert(table.concat(hText, "\n"):find("A healer drinks after most pulls.", 1, true), "drinks matter to healers")
    local met, total = DP.Score(tank)
    eq(total, 7, "level, repair, bags, food, drinks, ammo, quests"); eq(met, 4, "level, bags, food, ammo")
    eq(DP.RoleOrder("healer")[1], "healer", "yours first")
    AetherGuideCharDB.dungeonRole = "healer"
    local out = quiet(function() Engine.slashCommands.role.fn("ready deadmines") end)
    assert(out:find("role readiness for The Deadmines", 1, true) and out:find("As healer", 1, true), out)
    assert(texts(page("roleready:36")):find("As tank", 1, true))
    -- Raid supplies for a role come from the Endgame pack.
    H.items[13457] = 5
    local rf = DP:Facts(ony)
    eq(#rf.consumables.healer, 2, "healers bring both"); eq(#rf.consumables.tank, 1, "tanks one")
    local rc = DP.RoleChecks(rf, "tank")
    local sup
    for _, c in ipairs(rc) do if c.key == "supplies" then sup = c end end
    eq(sup.ok, true, "the tank has the fire protection")
    AetherGuideCharDB.dungeonRole = nil
end)

test("7052 the encounter preview lists requirements and what's met", function()
    local lines, met, total = DP.PreviewLines({ name = "Edwin VanCleef", index = 3, count = 3, before = { "Sneed" },
        quests = { { title = "The Defias Brotherhood", state = "take" } }, role = "tank", card = "Pick up the helpers.",
        checklist = { { text = "Fear Ward ready", ok = true } }, checks = { { ok = true, text = "Gear fine." }, { ok = nil, text = "note" } },
        wishes = { "Cape" }, kills = 2, avg = 1500 }, tostring)
    eq(met, 2, "checklist and gear"); eq(total, 3, "the quest isn't in the log")
    local text = table.concat(lines, "\n")
    assert(text:find("Ready: 2 of 3 checks met.", 1, true), text)
    assert(text:find("On the way, still up: Sneed", 1, true), "bosses before it")
    assert(text:find("[ ] Quest: The Defias Brotherhood (take it before you go in)", 1, true), text)
    assert(text:find("Wishlist drops: Cape", 1, true) and text:find("about 1500 into the run", 1, true), text)
    local g, i = DP.FindBoss("vancleef")
    eq(g, dm, "found in the walkthroughs"); eq(i, 3, "third boss")
    eq(select(2, DP.FindBoss("onyxia")), 1, "raid boss too")
    eq(DP.FindBoss("nobody"), nil, "unknown")
    local live = table.concat((DP:Preview(dm, 3)), "\n")
    assert(live:find("Quest: The Defias Brotherhood", 1, true), live)
    assert(live:find("Floor: Ironclad Cove", 1, true), live)
    assert(texts(page("prep:36:3")):find("Preparation preview", 1, true))
    assert(texts(page("card:36:3")):find("Get ready for it", 1, true), "the boss card links to it")
    local raid = table.concat((DP:Preview(ony, 1)), "\n")
    assert(raid:find("Everyone: Three phases.", 1, true) and raid:find("Fire resistance on", 1, true), raid)
end)

test("7055 the bring list follows the picked encounters", function()
    local picks = DP.Picked("3,1,1,9", 3)
    eq(#picks, 2, "valid and once"); eq(picks[1], 1, "sorted")
    local items = DP.BringItems({ durability = 40, freeSlots = 2, supplies = true, wants = { food = true }, food = { have = 1, target = 10 },
        low = { "arrows (20)" }, notes = { "Bring a stack of food." },
        consumables = { tank = { { id = 13457, n = 5, have = 2, why = "fire", src = "Alchemy" } } } },
        { { name = "Onyxia", checklist = { all = { "Fire resistance on" }, tank = { "Fear Ward ready" }, healer = { "x" } }, tips = { "Bring fire resistance." } } },
        "tank", function() return "Fire Protection" end)
    local text = {}
    for _, it in ipairs(items) do text[#text + 1] = tostring(it.ok) .. " " .. it.text end
    text = table.concat(text, "\n")
    assert(text:find("false Repairs: gear at 40%", 1, true), text)
    assert(text:find("false 2/5 Fire Protection, fire", 1, true), text)
    assert(text:find("For Onyxia: Fear Ward ready", 1, true) and not text:find("For Onyxia: x", 1, true), "your role's lines")
    assert(text:find("For Onyxia: Bring fire resistance.", 1, true), text)
    eq(#DP.BringTips(dm, dm.bosses[3]), 1, "the potion tip about VanCleef")
    local out = quiet(function() Engine.slashCommands.briefing.fn("bring deadmines: vancleef") end)
    assert(out:find("what to bring to The Deadmines", 1, true), out)
    local rows = texts(page("bring:36:3"))
    assert(rows:find("Encounters (click to add or leave out)", 1, true), rows)
end)

test("7059 group preparation is opt-in, checked and capped", function()
    eq(Engine:GetSetting("groupPrepShare"), false, "off by default")
    eq(DP:Send(true), false, "nothing goes out while off")
    local payload = DP.EncodePrep(36, "healer", 18, 15, 13, 4, 6)
    local m = DP.DecodePrep(payload)
    eq(m.role, "healer", "role"); eq(m.level, 18, "level"); eq(m.met, 4, "met")
    eq(DP.DecodePrep("1^36^h^18^999^1^1^1"), nil, "bad mask")
    eq(DP.DecodePrep("1^36^h^18^1^1^5^1"), nil, "met over total")
    eq(DP.DecodePrep("junk"), nil, "junk")
    eq(DP.Bit(13, 15, "bags"), false, "bags missing"); eq(DP.Bit(13, 15, "repair"), true, "repaired")
    eq(DP.Bit(13, 15, "ammo"), nil, "not known")
    local known, ok = DP.Masks({ { key = "repair", ok = true }, { key = "bags", ok = false }, { key = "cards", ok = nil } })
    eq(known, 3, "repair and bags known"); eq(ok, 1, "repair ok")
    local line = DP.MemberLine("Anna", m)
    assert(line:find("Anna (healer, level 18): 4 of 6 ready; to sort out: bag space", 1, true), line)
    eq(DP:Heard(payload, "Anna", "PARTY"), false, "not taken in while off")
    Engine:SetSetting("groupPrepShare", true)
    eq(DP:Heard(payload, "Stranger", "PARTY"), false, "only from your group")
    eq(DP:Heard(payload, "Anna", "WHISPER"), false, "only the group channel")
    eq(DP:Heard(payload, "Anna", "PARTY"), true, "taken in")
    local lines = DP:GroupLines()
    eq(#lines, 2, "you and Anna")
    sent = {}
    eq(DP:Send(true), true, "sent when on")
    Engine.Comms:Pump()
    assert(sent[1] and sent[1].text:find("^WP:1%^"), "a WP message")
    local out = quiet(function() Engine.slashCommands.groupsync.fn("prep") end)
    assert(out:find("group preparation", 1, true), out)
    quiet(function() Engine.slashCommands.groupsync.fn("prep off") end)
    eq(Engine:GetSetting("groupPrepShare"), false, "turned off")
    eq(next(DP.members), nil, "forgotten when turned off")
    assert(texts(page("groupprep")):find("Sharing is off", 1, true))
end)

test("7058 the raid journal notes kills only when on, capped, and clears", function()
    local store = {}
    eq(RJ.Record(store, "Onyxia's Lair", 249, "Onyxia", 100), true, "first kill")
    eq(RJ.Record(store, "Onyxia's Lair", 249, "Onyxia", 200), false, "the same kill seen twice")
    eq(RJ.Record(store, "Onyxia's Lair", 249, "Onyxia", 100 + RJ.SAME_KILL + 1), true, "next week")
    eq(store["Onyxia's Lair"].bosses.Onyxia.n, 2, "two kills"); eq(store["Onyxia's Lair"].bosses.Onyxia.first, 100, "first kept")
    for i = 1, RJ.RAIDS do RJ.Record(store, "Raid" .. i, i, "B", 1000 + i) end
    eq(store["Onyxia's Lair"], nil, "the raid touched longest ago goes first")
    local n = 0
    for _ in pairs(store) do n = n + 1 end
    eq(n, RJ.RAIDS, "capped")
    local att = RJ.AttunementsFor({ { title = "Onyxia's Lair attunement" }, { title = "Molten Core attunement" } }, "Onyxia's Lair",
        function() return true end)
    eq(#att, 1, "its own attunement"); eq(att[1].done, true, "done")
    eq(#RJ.Needs(ony), 1, "the tip on what you need")
    -- Off: nothing noted.
    AetherGuideCharDB.raidKillLog = nil
    Engine:FireEvent("WALKTHROUGH_BOSS_DOWN", ony, 1)
    eq(next(RJ.Store()), nil, "off by default")
    Engine:SetSetting("raidJournal", true)
    Engine:FireEvent("WALKTHROUGH_BOSS_DOWN", ony, 1)
    eq(RJ.Store()["Onyxia's Lair"].bosses.Onyxia.n, 1, "noted")
    Engine:FireEvent("WALKTHROUGH_BOSS_DOWN", dm, 1)
    eq(RJ.Store()["The Deadmines"], nil, "dungeons aren't raids")
    local lines = table.concat(RJ:LinesFor(ony), "\n")
    assert(lines:find("Encounters: 1 of 1 killed at least once", 1, true), lines)
    assert(lines:find("You need the Drakefire Amulet", 1, true), lines)
    assert(lines:find("Raid supplies for your role", 1, true), lines)
    assert(texts(page("raidj:249")):find("Raid journal: Onyxia's Lair", 1, true))
    assert(texts(page("raidj")):find("Onyxia's Lair: 1 of 1 bosses killed", 1, true))
    quiet(function() Engine.slashCommands.raidjournal.fn("clear") end)
    eq(next(RJ.Store()), nil, "cleared")
    quiet(function() Engine.slashCommands.raidjournal.fn("off") end)
    eq(Engine:GetSetting("raidJournal"), false, "off again")
end)

test("7060 the knowledge center, search providers and opportunities", function()
    local rows = texts(page("instance:36"))
    for _, want in ipairs({ "Instance: The Deadmines", "Levels 15 to 21", "Floor maps, floor by floor", "Edwin VanCleef",
        "Quests:", "Loot:", "Mechanics and tips", "Role readiness", "What to bring", "Encounter timeline" }) do
        assert(rows:find(want, 1, true), want .. " missing:\n" .. rows)
    end
    local raid = texts(page("instance:249"))
    assert(raid:find("Raid for 40 players", 1, true) and raid:find("Raid journal", 1, true), raid)
    assert(texts(page("instance")):find("Onyxia's Lair (raid)", 1, true), "the list")
    assert(texts(page("iloot:249")):find("#18423", 1, true) or texts(page("iloot:249")):find("18423", 1, true), "raid loot")
    local mech = texts(page("mechanics:36"))
    assert(mech:find("For tanks: Pull the casters", 1, true), mech)
    local found = Engine:KnowledgeSearch("deadmines", 10)
    eq(found[1].kind, "dungeon", "a dungeon"); eq(found[1].command, "/ag instance The Deadmines", "opens the center")
    local boss = Engine:KnowledgeSearch("vancleef", 10, { boss = true })
    eq(boss[1].title, "Edwin VanCleef", "a boss"); eq(boss[1].detail, "Boss in The Deadmines", "where")
    local card = Engine:KnowledgeInspect("boss", boss[1].id)
    assert(card and card[1]:find("Edwin VanCleef", 1, true), "its card")
    local over = Engine:KnowledgeInspect("dungeon", 36)
    assert(over and table.concat(over, " "):find("Bosses (3)", 1, true), "overview")
    local ops = Engine:Opportunities({ level = 18 })
    local ids = {}
    for _, o in ipairs(ops) do ids[o.source] = o end
    assert(ids.dungeonPlan, "the plan's next dungeon")
    eq(ids.dungeonPlan.verified, false, "no runs there: an estimate")
    assert(ids.dungeonLoot and ids.dungeonLoot.title:find("The Deadmines", 1, true), "the loot run")
    local out = quiet(function() Engine.slashCommands.instance.fn("nowhere") end)
    assert(out:find("no dungeon called nowhere", 1, true), out)
    local menu = {}
    Engine.DungeonCompanion:MenuRows(menu, function() end)
    assert(texts(menu):find("Instance knowledge center", 1, true), "on the dungeon page")
end)

H.done()
