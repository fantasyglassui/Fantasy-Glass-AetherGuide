-- 6.0 phase 07, the dungeon companion: atlas, briefing, wishlist by boss,
-- run details, encounter cards, group sync, checklist and after the run.
-- Run from the repo root: lua5.1 tests/dungeon_companion_test.lua
local now = 1000
function GetTime() return now end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
function IsInGroup(cat) if cat == 2 then return false end return true end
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
local where = { inside = false, iid = nil }
IsInInstance = function() return where.inside, where.inside and "party" or "none" end
GetInstanceInfo = function() return "The Deadmines", "party", 1, "Normal", 5, 0, false, where.iid end
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteNotice.lua", "Session.lua", "Pace.lua",
    "Comms.lua", "SharingConsent.lua", "Party.lua", "Walkthrough.lua", "PreRun.lua", "RunHistory.lua", "DungeonData.lua", "DungeonLoot.lua",
    "DungeonGear.lua", "RoleCards.lua", "DungeonAtlas.lua", "DungeonBriefing.lua", "DungeonSync.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local DD, DG, DA, DC, DS, RH, WT = Engine.DungeonData, Engine.DungeonGear, Engine.DungeonAtlas, Engine.DungeonCompanion,
    Engine.DungeonSync, Engine.RunHistory, Engine.Walkthrough
realPrint("AetherGuide dungeon companion")

local printed = {}
local function quiet(fn)
    print = function(s) printed[#printed + 1] = tostring(s) end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
end

AetherGuideCharDB = AetherGuideCharDB or {}
Engine:RegisterGuide({ id = "wt_dm", title = "Deadmines walkthrough", kind = "walkthrough", faction = "Both", dungeon = "The Deadmines",
    instanceId = 36, minLevel = 15, maxLevel = 21, mapIds = { 291 },
    bosses = { { name = "Rhahk'Zor", npcId = 644, where = "in the first room" }, { name = "Edwin VanCleef", npcId = 639, where = "on the ship" } },
    tips = { { text = "VanCleef calls two helpers at half health." }, { text = "Pull carefully." } },
    steps = {
        H.at("TRAVEL", { optional = true, note = "In." }),
        { action = "COMPLETE", questId = 166, zoneMapId = 291, x = 40, y = 50, note = "The Defias Brotherhood: kill Edwin VanCleef." },
        { action = "BOSS", bossIndex = 1, note = "Kill Rhahk'Zor." },
        { action = "BOSS", bossIndex = 2, note = "Kill Edwin VanCleef." },
    } })
Engine:RegisterGuide({ id = "route_x", title = "Route", category = "Complete Campaign (12-60)", steps = {
    H.at("ACCEPT", { questId = 166, dungeon = "The Deadmines", note = "Take The Defias Brotherhood from Gryan." }),
    H.at("ACCEPT", { questId = 167, dungeon = "Deadmines", minLevel = 30, note = "Take a later one." }),
    H.at("TRAVEL", { dungeon = "The Deadmines", note = "Go to the Deadmines." }),
    H.at("TURNIN", { questId = 166, note = "Hand it in to Gryan in Sentinel Hill." }),
} })
AetherGuide.DungeonExtras = {
    items = {},
    loot = { [36] = { { npc = 644, name = "Rhahk'Zor", items = { 872 } }, { npc = 639, name = "Edwin VanCleef", items = { 5193 } } } },
    roles = { [36] = { [639] = { tank = "Pick up the helpers.", healer = "Heal through it.", damage = "Kill the helpers first." } } },
    tank = { [36] = { "Bring a stack of food: the ship is long.", "Pull the casters around corners." } },
}
AetherGuide.DungeonLootReference = { [36] = { [639] = { 5193, 10399 } } }
AetherGuide.DungeonFloors = { [36] = { { name = "The Deadmines", floors = {
    { id = 291, name = "The Mine", paths = {}, stops = { { "Rhahk'Zor", "boss", 300, 400 }, { "Miner Johnson", "rare", 500, 500 } } },
    { id = 292, name = "Ironclad Cove", paths = {}, stops = { { "Edwin VanCleef", "boss", 600, 200 } } },
} } } }
local guide = Engine:GetGuide("wt_dm")

test("drops are matched to bosses from the loot rows and the loot references", function()
    local src = DD:Sources(10399)
    eq(#src, 1, "one source"); eq(src[1][1], 36, "Deadmines"); eq(src[1][2], 639, "VanCleef")
    eq(#DD:Sources(5193), 1, "listed twice, one boss")
    eq(#DD:BossItems(36, 639), 2, "VanCleef: the row and the reference, each once")
    eq(DD:GuideFor("deadmines"), guide, "by name"); eq(DD:GuideFor(36), guide, "by instance")
end)

test("the wishlist knows which boss drops what", function()
    AetherGuideCharDB.lootWishlist = {}
    DG:Add(10399); DG:Add(872)
    eq(AetherGuideCharDB.lootWishlist[10399].npc, 639, "source from the reference")
    eq(#DG:ForBoss(36, 639), 1, "VanCleef drops one wish")
    local by = DG:ByBoss(guide)
    eq(#by, 2, "two bosses"); eq(by[1].boss.name, "Rhahk'Zor", "roster order")
    local line = DG:NoteLine({ action = "BOSS", bossIndex = 2 }, guide)
    assert(line and line:find("Wishlist from Edwin VanCleef", 1, true), tostring(line))
    local here = DG:NoteLine({ action = "TRAVEL" }, guide)
    assert(here and here:find("Wishlist here", 1, true), tostring(here))
    -- An old wish with no source gets one.
    AetherGuideCharDB.lootWishlist[5193] = { at = 1 }
    DG:Resolve()
    eq(AetherGuideCharDB.lootWishlist[5193].iid, 36, "resolved")
end)

test("run details are off until you turn them on, and can be cleared", function()
    AetherGuideCharDB.dungeonRuns = {}
    eq(Engine:GetSetting("dungeonRunDetails"), false, "off by default")
    RH:Start("The Deadmines", "party", 36); now = now + 300
    RH:BossDown("Rhahk'Zor")
    eq(RH.run.times, nil, "no boss times while off")
    Engine:SetSetting("dungeonRunDetails", true)
    now = now + 600
    RH:BossDown("Edwin VanCleef")
    RH:NoteWish("[Cape]")
    now = now + 100
    local e = RH:Finish()
    eq(e.times[2], 900, "VanCleef 15 minutes in"); eq(e.wished[1], "[Cape]", "wish noted")
    local times = RH.BossTimes(e, function(s) return tostring(s) end)
    eq(times[1], "Rhahk'Zor", "no time"); eq(times[2], "Edwin VanCleef (900)", "with time")
    local sum = RH.Summary({ e, { name = "The Deadmines", seconds = 500, deaths = 1, full = true }, { name = "Wailing Caverns", seconds = 900 } })
    eq(sum[1].name, "The Deadmines", "most runs first"); eq(sum[1].best, 500, "best"); eq(sum[1].full, 1, "full clears")
    local rows = {}
    RH:PageRows("runs", rows, function() end)
    assert(#rows >= 4, "summary and runs")
    rows = {}
    RH:PageRows("run:1", rows, function() end)
    assert(rows[2].text:find("The Deadmines", 1, true), rows[2].text)
    RH:Clear()
    eq(#AetherGuideCharDB.dungeonRuns, 0, "cleared")
    Engine:SetSetting("dungeonRunDetails", false)
end)

test("quest states and the checklist", function()
    local api = { done = function(q) return q == 1 end, ready = function(q) return q == 2 end, onQuest = function(q) return q == 3 end }
    eq(DC.State({ questId = 1 }, 20, api), "done", "done")
    eq(DC.State({ questId = 2 }, 20, api), "ready", "ready")
    eq(DC.State({ questId = 3 }, 20, api), "log", "log")
    eq(DC.State({ questId = 4, pickup = "x", minLevel = 30 }, 20, api), "later", "too low")
    eq(DC.State({ questId = 4, pickup = "x" }, 20, api), "take", "to take")
    eq(DC.State({ questId = 4 }, 20, api), "none", "no way to it")
    H.onQuest[166] = nil
    local quests = DC:Quests(guide, false)
    eq(#quests, 2, "this dungeon's two quests")
    eq(quests[1].questId, 166, "the one to take first"); eq(quests[1].state, "take", "not taken")
    eq(quests[1].turnin, "Hand it in to Gryan in Sentinel Hill.", "where to hand it in")
    eq(quests[2].state, "later", "from level 30")
    local n = DC.Count(quests)
    eq(n.take, 1, "one to take"); eq(n.later, 1, "one later")
    local rows = DC.ChecklistRows(quests, { { name = "A", down = true }, { name = "B" } }, { "Cape (VanCleef)" },
        function() return {} end, function(q) return q == 166 and "Anna" or nil end)
    local text = {}
    for _, r in ipairs(rows) do text[#text + 1] = r.text end
    text = table.concat(text, "\n")
    assert(text:find("Take The Defias Brotherhood from Gryan.", 1, true), "where to take it")
    assert(text:find("also: Anna", 1, true), "who else needs it")
    assert(text:find("Bosses: 1 of 2 down", 1, true), "bosses")
    assert(text:find("Cape (VanCleef)", 1, true), "wishes")
    H.onQuest[166] = true
    local short = DC.ChecklistShort(DC.Count(DC:Quests(guide, false)), "group: Anna has 1")
    assert(short:find("0 of 1 done, 1 in your log; group: Anna has 1", 1, true), short)
    H.onQuest[166] = nil
end)

test("the briefing says what's ahead and what to sort out", function()
    local f = DC:BriefFacts(guide, false)
    eq(f.take, 1, "one quest to take"); eq(#f.bosses, 2, "two bosses")
    local lines = table.concat(DC.BriefLines(f), "\n")
    assert(lines:find("Levels 15 to 21", 1, true), lines)
    assert(lines:find("Bosses (2): Rhahk'Zor, Edwin VanCleef.", 1, true), lines)
    assert(lines:find("Before you go: Bring a stack of food", 1, true), "the pack's own bring note")
    local bring = DC.BringLines({ durability = 20, freeSlots = 2, short = { "food (1)" }, low = {}, notes = {} })
    eq(#bring, 3, "repair, bags, food")
    local short = DC.BriefShort({ name = "The Deadmines", take = 1, bosses = { "a" } })
    assert(short:find("Briefing for The Deadmines:", 1, true) and short:find("1 quests to take first", 1, true), short)
    -- On the way there (a route step about the dungeon), not inside, not for a pickup.
    local route = Engine:GetGuide("route_x")
    eq(DC:BriefFor(route.steps[3], route), guide, "the trip there")
    eq(DC:BriefFor(route.steps[1], route), nil, "the pickup")
    where.inside, where.iid = true, 36
    eq(DC:BriefFor(guide.steps[2], guide), nil, "inside: the checklist instead")
    where.inside = false
end)

test("after the run: hand-ins, training, repairs and the next step", function()
    local f = { name = "The Deadmines", ready = { { title = "Defias", where = "Gryan, Sentinel Hill" } }, open = { "Red Silk" },
        levelFrom = 18, levelTo = 19, durability = 30, freeSlots = 10, wishLeft = 1, nextStep = "Go to Lakeshire." }
    local lines = DC.AfterLines(f)
    local text = table.concat(lines, "\n")
    assert(text:find("Hand in 1 quests: Defias.", 1, true), text)
    assert(text:find("Gryan, Sentinel Hill", 1, true), "where")
    assert(text:find("level 19", 1, true), "training")
    assert(text:find("30%", 1, true), "repair")
    assert(text:find("Next on your route: Go to Lakeshire.", 1, true), "next step")
    local short = DC.AfterShort(f)
    assert(short:find("hand in 1 quests, visit your trainer, repair", 1, true), short)
    eq(DC.AfterShort({ name = "x", ready = {}, open = {} }), nil, "nothing to do")
    Engine:FireEvent("DUNGEON_RUN_FINISHED", { name = "The Deadmines", instanceId = 36, level = 18 })
    eq(AetherGuideCharDB.dungeonAfter.iid, 36, "remembered for /ag afterrun")
end)

test("the atlas places bosses, quest spots and marks what's down", function()
    local floor = AetherGuide.DungeonFloors[36][1].floors[1]
    local marks = DA.Marks(guide, floor, function(i) return i == 1 end, function(npc) return npc == 644 and 1 or 0 end,
        function() return true end, function(s) return s.note end)
    eq(#marks, 3, "two stops and a quest spot")
    eq(marks[1].down, true, "Rhahk'Zor down"); eq(marks[1].wish, 1, "a wishlist drop")
    eq(marks[2].kind, "rare", "the rare"); eq(marks[2].boss, nil, "not a boss of the roster")
    eq(marks[3].kind, "quest", "quest spot"); eq(marks[3].x, 400, "percent to the map's scale")
    local route, f2 = DA.FloorOf(AetherGuide.DungeonFloors[36], "Edwin VanCleef")
    eq(f2.name, "Ironclad Cove", "VanCleef's floor"); assert(route)
    local rows = {}
    Engine.ActivityPages.atlas("atlas:36", rows, function() end)
    local text = {}
    for _, r in ipairs(rows) do text[#text + 1] = r.text end
    text = table.concat(text, "\n")
    assert(text:find("Floor: The Mine", 1, true) and text:find("Boss: Edwin VanCleef", 1, true), text)
    rows = {}
    Engine.ActivityPages.atlas("atlas", rows, function() end)
    assert(rows[2].text:find("Deadmines walkthrough", 1, true) or rows[2].text:find("The Deadmines", 1, true), rows[2].text)
end)

test("an encounter card has the boss's place, roles, tips, quests, drops and your record", function()
    eq(#DA.TipsFor(guide.tips, "Edwin VanCleef"), 1, "the tip naming VanCleef")
    local kills, avg = DA.Record({ { instanceId = 36, bosses = { "Rhahk'Zor", "Edwin VanCleef" }, times = { [2] = 600 } },
        { instanceId = 36, bosses = { "Edwin VanCleef" } } }, 36, "Edwin VanCleef")
    eq(kills, 2, "two kills"); eq(avg, 600, "timed once")
    local lines = table.concat(DA:Card(guide, 2), "\n")
    assert(lines:find("Where: on the ship", 1, true), lines)
    assert(lines:find("Floor: Ironclad Cove", 1, true), lines)
    assert(lines:find("You (damage dealer): Kill the helpers first.", 1, true), lines)
    assert(lines:find("Tip: VanCleef calls", 1, true), lines)
    assert(lines:find("Quest: ", 1, true), lines)
    assert(lines:find("Drops: ", 1, true) and lines:find("(wishlist)", 1, true), lines)
end)

test("group sync: messages, kills shared, quests heard", function()
    eq(DS.EncodeKills(36, { true, nil, true }, 3), "1^36^1,3", "kills")
    local iid, k = DS.DecodeKills("1^36^1,3,9", 3)
    eq(iid, 36, "instance"); eq(k[1] and k[3] and not k[9], true, "out of the roster dropped")
    eq(DS.DecodeKills("2^36^1"), nil, "a newer format")
    eq(DS.EncodeQuests(36, { { questId = 166, state = "log" }, { questId = 167, state = "later" } }), "1^36^166:1", "states")
    local _, q = DS.DecodeQuests("1^36^166:1,99:7")
    eq(q[166], 1, "in the log"); eq(q[99], nil, "bad state")
    where.inside, where.iid = true, 36
    AetherGuideCharDB.walkthroughRuns = {}
    Engine:SetSetting("dungeonGroupSync", true) -- opt-in (6.0 #10)
    quiet(function()
        eq(#DS:HeardKills("1^36^2", "Stranger", "PARTY"), 0, "not in the group")
        eq(#DS:HeardKills("1^36^2", "Anna", "GUILD"), 0, "not the group channel")
        eq(#DS:HeardKills("1^43^2", "Anna", "PARTY"), 0, "another dungeon")
        eq(#DS:HeardKills("2^36^2", "Anna", "PARTY"), 0, "a newer format")
        local names = DS:HeardKills("1^36^2", "Anna", "PARTY")
        eq(names[1], "Edwin VanCleef", "VanCleef reported")
        eq(#DS:HeardKills("1^36^2", "Anna", "PARTY"), 0, "the same report twice: once")
    end)
    -- v11: a member's report is advisory; only your own observations change the run.
    eq(WT:IsKilled(guide, 2), false, "not ticked off on our own boss list")
    local reports = DS:Reports(guide)
    eq(#reports, 1, "one report"); eq(reports[1].sender, "Anna", "Anna's"); eq(reports[1].index, 2, "VanCleef")
    eq(DS:HeardQuests("1^36^166:1", "Anna", "PARTY"), true, "quests heard")
    eq(DS:NeedsQuest(166), "Anna", "Anna needs it")
    eq(DS.NeedLine(DS.members), "group: Anna has 1", "the line")
    Engine:SetSetting("dungeonGroupSync", false)
    quiet(function() eq(#DS:HeardKills("1^36^1", "Anna", "PARTY"), 0, "off: nothing taken in") end)
    eq(next(DS.members), nil, "forgotten when off")
    Engine:SetSetting("dungeonGroupSync", true)
    -- Sending: the group channel, the add-on's prefix, throttled.
    sent = {}
    Engine.Comms:Reset()
    now = now + 100
    eq(DS:SendKills(), true, "sent")
    eq(DS:SendKills(), false, "too soon: waits")
    eq(DS.pendingKills, true, "goes out later")
    eq(sent[1].prefix, "AetherGuide", "prefix"); eq(sent[1].channel, "PARTY", "group")
    assert(sent[1].text:find("^WK:1%^36%^"), sent[1].text)
    where.inside = false
end)

test("pages and commands run", function()
    where.inside, where.iid = true, 36
    for _, page in ipairs({ "briefing:36", "checklist:36", "after", "cards:36", "card:36:2", "runs", "atlas" }) do
        local rows = {}
        Engine.ActivityPages[page:match("^[^:]+")](page, rows, function() end)
        assert(#rows > 0, page)
    end
    quiet(function()
        for _, cmd in ipairs({ { "briefing", "" }, { "briefing", "deadmines" }, { "checklist", "" }, { "afterrun", "" },
            { "groupsync", "" }, { "groupsync", "now" }, { "wishlist", "here" }, { "runs", "clear" } }) do
            Engine.slashCommands[cmd[1]].fn(cmd[2])
        end
    end)
    local items = DC.HomeItems()
    assert(#items >= 2, "dashboard chips")
    where.inside = false
end)

H.done()
