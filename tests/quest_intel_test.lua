-- 6.0 phase 02, quest intelligence: QuestIntel.lua (links, radar, hidden
-- quests), QuestForecast.lua, QuestRecovery.lua, QuestItemGuard.lua,
-- QuestCombos.lua and QuestStories.lua.
-- Run from the repo root: lua5.1 tests/quest_intel_test.lua
local load = dofile("tests/harness.lua")

-- The game's abandon functions and hooksecurefunc, before the files load.
local abandonId
function SetAbandonQuest() end
function AbandonQuest() end
function GetAbandonQuestName() return "Kobold Camp Cleanup" end
C_QuestLog.GetAbandonQuest = function() return abandonId end
function hooksecurefunc(a, b, c)
    if type(a) == "table" then
        local orig = a[b]
        a[b] = function(...) local r = { orig(...) }; c(...); return unpack(r) end
    else
        local orig = _G[a]
        _G[a] = function(...) orig(...); b(...) end
    end
end
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}

local H = load({ "Locales.lua", "Locales/enUS.lua", "QuestLogTidy.lua", "Bags.lua", "QuestChains.lua", "SidePanel.lua",
    "QuestIntel.lua", "QuestForecast.lua", "QuestRecovery.lua", "QuestItemGuard.lua", "QuestCombos.lua", "QuestStories.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local QI, QF, QR, QG, QC, QS = Engine.QuestIntel, Engine.QuestForecast, Engine.QuestRecovery, Engine.QuestItemGuard,
    Engine.QuestCombos, Engine.QuestStories
local said = {}
Engine.Print = function(_, text) said[#said + 1] = tostring(text) end
local function heard(word)
    for _, s in ipairs(said) do if s:find(word, 1, true) then return s end end
end
print("AetherGuide quest intelligence")

local REF = {
    [1] = "1|A|", [2] = "2|A|1", [3] = "3|A|2", [4] = "4|A|3", [5] = "4|A|3",
    [10] = "5|H|", [11] = "12||", [12] = "1|A|99",
}

test("the reference says what a quest needs and what it opens (6009)", function()
    local r = QI.Ref(3, REF)
    eq(r.level, 3, "level"); eq(r.side, "A", "Alliance"); eq(r.pre[1], 2, "needs quest 2")
    eq(QI.Ref(11, REF).side, nil, "both factions")
    local opens = QI.BuildOpens(REF)
    eq(#opens[3], 2, "quest 3 opens two quests"); eq(opens[1][1], 2, "1 opens 2")
    local chain = QI:ReferenceChain(2, REF)
    eq(table.concat(chain.quests, ","), "1,2,3", "back to the start, on until the chain splits")
    eq(QI:ReferenceChain(11, REF), nil, "a quest on its own isn't a chain")
    local needs, after = QI.RouteLinks({ steps = { { action = "ACCEPT", questId = 21, pre = { 20 } } } }, 20)
    eq(#needs, 0, "nothing before 20"); eq(after[1], 21, "the route's pickup of 21 needs 20")
end)

test("a quest is found by id, link or name", function()
    Engine.questNames[777] = "Kobold Camp Cleanup"
    eq(QI.FindQuest("777"), 777, "id")
    eq(QI.FindQuest("|cffffff00|Hquest:888:5|h[x]|h|r"), 888, "link")
    eq(QI.FindQuest("kobold camp cleanup"), 777, "name, any case")
    eq(QI.FindQuest("camp clean"), 777, "part of the name")
    eq(QI.FindQuest(""), nil, "nothing typed")
end)

local function ctx(level, done)
    return { level = level, side = "A", ref = REF, done = function(q) return done[q] == true end,
             onQuest = function() return false end, questLevel = function() return nil end }
end

test("only quests you can take now count (6012)", function()
    local c = ctx(3, { [1] = true })
    eq(QI.Available(2, c), true, "level 2, needs 1 (done)")
    eq(QI.Available(3, c), false, "needs 2, not done")
    eq(QI.Available(10, c), false, "Horde")
    eq(QI.Available(1, c), false, "already done")
    eq(QI.Available(11, c), false, "level 12 needed")
    eq(QI.Available(12345, c), false, "nothing known: not guessed")
end)

test("only quests your character can take count: class, race, profession, rules-out (6.0 final #9)", function()
    local REF2 = { [30] = "1||", [31] = "1||", [32] = "1||", [33] = "1||", [34] = "1||", [35] = "1||", [36] = "1||" }
    local pickups = QI.BuildPickups({
        a = { steps = {
            { action = "ACCEPT", questId = 30, class = "MAGE" },
            { action = "ACCEPT", questId = 31, class = { "WARRIOR", "PALADIN" } },
            { action = "ACCEPT", questId = 32, race = "Dwarf" },
            { action = "ACCEPT", questId = 33, profession = "Mining", minSkill = 50 },
            { action = "ACCEPT", questId = 34, excl = { 35 } },
            { action = "ACCEPT", questId = 36, pre = { 98, 99 }, preNeed = 1 },
            { action = "TURNIN", questId = 30 },
        } },
        b = { steps = { { action = "ACCEPT", questId = 32 } } }, -- another guide picks 32 up for anyone
    })
    eq(#pickups[30], 1, "only pickups are indexed")
    local done = { [35] = true }
    local c = { level = 10, side = "A", ref = REF2, class = "WARRIOR", race = "Human", faction = "Alliance",
        done = function(q) return done[q] == true end, onQuest = function() return false end,
        questLevel = function() return nil end, pickups = pickups,
        hasProfession = function(p, skill) return p == "Mining" and (tonumber(skill) or 0) <= 30 end }
    local ok, why = QI.Eligibility(30, c)
    eq(ok, false, "a mage quest"); eq(why, "It's for another class.", "says why")
    eq(QI.Available(31, c), true, "warrior or paladin: yes")
    eq(QI.Available(32, c), true, "one guide's pickup is open to anyone")
    ok, why = QI.Eligibility(33, c)
    eq(ok, false, "mining 30, needs 50"); eq(why, "It needs a profession you don't have, or a higher skill.", "profession")
    ok, why = QI.Eligibility(34, c)
    eq(ok, false, "35 done rules 34 out"); eq(why, "You've done or taken a quest that rules it out.", "rules out")
    eq(QI.Available(36, c), false, "needs one of 98, 99")
    done[99] = true
    eq(QI.Available(36, c), true, "one of two is enough")
    c.class = "MAGE"
    eq(QI.Available(30, c), true, "the mage can")
    eq(QI.Available(31, c), false, "the mage can't take the warrior's")
    c.race = "Dwarf"
    c.pickups[32] = { { action = "ACCEPT", questId = 32, race = "Dwarf" } }
    eq(QI.Available(32, c), true, "the dwarf can")
    c.race = "Human"
    eq(QI.Available(32, c), false, "a human can't when every pickup is for dwarves")
    -- The radar uses the same check.
    local idx = QI.NewIndex()
    QI.AddGiver(idx, 200, { questStarts = { 30, 31 }, friendlyToFaction = "AH", spawns = "1429,50,50" })
    local rows = QI.Radar(idx, 1429, c, 0, function() return 5 end)
    eq(#rows, 1, "one of two on the radar"); eq(rows[1].quest, 30, "the mage quest")
    -- The live context reads you (the harness: a human warrior) and the loaded guides.
    local g = H.newGuide({ { action = "ACCEPT", questId = 4242, class = "PRIEST", zoneMapId = 1429, x = 50, y = 50 } })
    assert(g)
    local live = QI.Context()
    eq(live.class, "WARRIOR", "your class"); eq(#(live.pickups[4242] or {}), 1, "the new guide's pickup")
    live.questLevel = function() return 5, 1 end
    eq(QI.Available(4242, live), false, "a priest quest isn't offered to a warrior")
    local lines = table.concat(QI:LinkLines(4242), "\n")
    assert(lines:find("You can't take it now: ", 1, true), lines)
end)

test("the radar lists givers' quests near you, nearest first", function()
    local idx = QI.NewIndex()
    QI.AddGiver(idx, 100, { questStarts = { 2 }, friendlyToFaction = "AH", spawns = "1429,50,50" })
    QI.AddGiver(idx, 101, { questStarts = { 1, 12 }, friendlyToFaction = "A", spawns = "1429,52,50;1429,90,90" })
    QI.AddGiver(idx, 102, { questStarts = { 2 }, friendlyToFaction = "H", spawns = "1429,50,51" })
    QI.AddGiver(idx, 103, { name = "Mob" })
    eq(idx.count, 3, "three givers"); eq(#idx.givers[2], 2, "two NPCs start quest 2")
    local yards = function(_, x, y) return math.sqrt((x - 50) ^ 2 + (y - 50) ^ 2) * 10 end
    local rows = QI.Radar(idx, 1429, ctx(5, {}), 400, yards)
    eq(#rows, 1, "quest 1 only: 2 needs 1, 12 needs 99, the Horde giver is left out")
    eq(rows[1].quest, 1, "quest 1"); eq(rows[1].npc, 101, "from 101"); eq(rows[1].x, 52, "the near spawn")
    rows = QI.Radar(idx, 1429, ctx(5, { [1] = true }), 10, yards)
    eq(#rows, 1, "within 10 yards: quest 2 at 0 yards"); eq(rows[1].quest, 2, "quest 2")
    eq(#QI.Radar(idx, 1429, ctx(5, { [1] = true }), 0, yards), 1, "whole map: quest 2 once; 12 still needs 99")
    eq(#QI.Radar(idx, 1429, ctx(5, { [1] = true, [99] = true }), 0, yards), 2, "with 99 done, 12 too")
end)

test("quests off the route say why they're worth it (6010)", function()
    local why, score = QI.Reasons({ upgrade = "legs", opens = 2, level = 10, playerLevel = 10, nearRoute = true })
    eq(#why, 4, "four reasons"); eq(score, 7, "score")
    assert(why[1]:find("legs", 1, true), why[1])
    local none = QI.Reasons({ level = 2, playerLevel = 10 })
    eq(#none, 0, "low level, nothing else: no reason")
    eq(QI.RouteQuests({ steps = { { questId = 5 }, { action = "TRAVEL" } } })[5], true, "the route's quests")
end)

---------------------------------------------------------------------------
test("rewards are weighed against what you wear (6011)", function()
    local items = {
        [1] = { "Tail Spike", "[Tail Spike]", "INVTYPE_LEGS" },
        [2] = { "Robe", "[Robe]", "INVTYPE_CHEST" },
        [3] = { "Potion", "[Potion]", "" },
        [4] = { "Mace", "[Mace]", "INVTYPE_WEAPON" },
        [5] = { "Boots", "[Boots]", "INVTYPE_FEET" },
    }
    local look = {
        info = function(i) local t = items[i]; if t then return t[1], t[2], t[3] end end,
        canUse = function(link) return link ~= "[Mace]" end,
        compare = function(link)
            if link == "[Tail Spike]" then return { slot = 7, gain = 0.12, wearable = true, replaces = "[Old]", reqLevel = 5 } end
            if link == "[Boots]" then return { slot = 8, gain = 0.5, wearable = false, reqLevel = 20 } end
        end,
    }
    local f = QF.Weigh({ choices = { 1, 2, 3, 4, 5, 6 }, items = {}, exact = true }, look)
    local v = {}
    for _, j in ipairs(f.choices) do v[#v + 1] = j.verdict end
    eq(table.concat(v, ","), "upgrade,same,other,notyou,later,loading", "verdicts")
    eq(QF.Text(f.choices[1]), "[Tail Spike]: +12% over your legs", "upgrade text")
    eq(QF.Text(f.choices[5]), "[Boots]: an upgrade for your feet from level 20", "later")
    eq(QF.Best(f.choices).item, 1, "best upgrade you can wear")
    local line = QF:OfferLine(f)
    assert(line and line:find("Tail Spike", 1, true), tostring(line))
    eq(QF:OfferLine(QF.Weigh({ choices = { 2 }, items = {} }, look)), nil, "no upgrade: no line")
end)

---------------------------------------------------------------------------
test("the quest giver data is read a little at a time, then the radar and recovery use it", function()
    local npcs = { [500] = { name = "Marshal Dughan", questStarts = { 7 }, friendlyToFaction = "A", spawns = "1429,42.1,65.9" },
                   [501] = { name = "Kobold", spawns = "1429,40,60" } }
    local realR = Engine.ReferenceWorld
    Engine.ReferenceWorld = { Data = function() return npcs end, npcs = npcs }
    QI.index, QI.indexing, QI.noData, QI.cache = nil, nil, nil, nil
    eq(QI:Ready(false), false, "not asked: nothing loads")
    eq(QI.indexing, nil, "no job")
    eq(QI:Ready(true), false, "asked: reading starts")
    for _ = 1, 5 do Engine:RunJobsOnce(0.016) end
    eq(QI:Ready(false), true, "ready")
    local g = QI:Givers(7, 1429)
    eq(g[1].name, "Marshal Dughan", "who"); eq(g[1].x, 42.1, "where")
    said = {}
    QR:Abandoned(7, "Kobold Camp Cleanup")
    assert(heard("talk to Marshal Dughan"), table.concat(said, " | "))
    Engine.GuideQuestReference = Engine.GuideQuestReference or {}
    Engine.GuideQuestReference[7] = "1|A|"
    H.player.x, H.player.y = 0.42, 0.66
    local rows = QI:Nearby("force")
    eq(#rows, 1, "quest 7 on the radar"); eq(rows[1].quest, 7, "quest 7")
    local SP = Engine.SidePanel
    if SP then
        local found
        for _, r in ipairs(SP.Rows("questing", { radar = 2 })) do if r.word == "radar" then found = true end end
        assert(found, "the side panel offers the radar")
    end
    Engine.ReferenceWorld = realR
    QI.index, QI.cache = nil, nil
end)

test("abandoning a quest says how to get it back (6013)", function()
    local lines = QR.Lines({ title = "Q", givers = { { name = "Marshal", map = 1429, mapName = "Elwynn Forest", x = 48.2, y = 41.9 } },
        needs = { "First" }, routeStep = 12 })
    assert(lines[1]:find("talk to Marshal in Elwynn Forest (48, 42)", 1, true), lines[1])
    assert(lines[2]:find("First", 1, true) and lines[3]:find("step 12", 1, true), lines[2])
    eq(QR.Lines({ title = "Q", givers = {} })[1]:find("don't know", 1, true) ~= nil, true, "no giver known")
    local list = {}
    for i = 1, 25 do QR.Push(list, { id = i }, 20) end
    QR.Push(list, { id = 10 }, 20)
    eq(#list, 20, "capped"); eq(list[1].id, 6, "oldest dropped"); eq(list[20].id, 10, "again: moved to newest")

    QI.index = QI.NewIndex()
    QR.session = {}
    said = {}
    abandonId = 7
    SetAbandonQuest(); AbandonQuest()
    assert(heard("You abandoned Kobold Camp Cleanup"), table.concat(said, " | "))
    eq(QR:List()[1].id, 7, "in this session's list")
    eq(AetherGuideCharDB.abandonLog == nil or #AetherGuideCharDB.abandonLog == 0, true, "not saved: Remember abandoned quests is off")
    Engine:SetSetting("keepAbandoned", true)
    abandonId = 8
    SetAbandonQuest(); AbandonQuest()
    eq(#AetherGuideCharDB.abandonLog, 1, "saved once turned on")
    Engine.slashCommands.recover.fn("clear")
    eq(#AetherGuideCharDB.abandonLog, 0, "/ag recover clear"); eq(#QR.session, 0, "and the session list")
    Engine:SetSetting("keepAbandoned", false)
end)

---------------------------------------------------------------------------
test("quest items are named before you lose them (6014)", function()
    local obj = { { text = "tail spike: 3/10", quest = "Spikes" } }
    eq(QG.Why({ kind = "keep", why = "a later route step needs this" }, "X", obj), "a later route step needs this", "the bag helper's keep")
    eq(QG.Why(nil, "Tail Spike", obj), "Spikes needs it", "named in an objective")
    eq(QG.Why({ kind = "sell", why = "done" }, "Rock", obj), nil, "not needed")
    -- Destroying: the item on the cursor.
    local B = Engine.Bags
    local realStatus = B.Status
    B.Status = function(_, id) if id == 4242 then return { kind = "keep", why = "a quest in your log needs this" } end end
    function GetCursorInfo() return "item", 4242, "[Kobold Candle]" end
    said = {}
    local text = QG:OnDelete("Kobold Candle")
    assert(text and text:find("[Kobold Candle]", 1, true) and text:find("gone", 1, true), tostring(text))
    function GetCursorInfo() return "item", 1, "[Rock]" end
    eq(QG:OnDelete("Rock"), nil, "nothing needs a rock")
    -- Selling: after the right-click at a merchant.
    C_Container = { GetContainerItemInfo = function() return { itemID = 4242, hyperlink = "[Kobold Candle]" } end,
                    UseContainerItem = function() end }
    local realInfo = GetItemInfo
    GetItemInfo = function(i) if i == 4242 then return "Kobold Candle", "[Kobold Candle]", 1, 1, 1, "", "", 1, "", 0, 25 end return realInfo(i) end
    QG:SetOpen(true, false)
    local sold = QG:OnUse(0, 1)
    assert(sold and sold:find("Buyback", 1, true), tostring(sold))
    QG:SetOpen(false, true)
    local banked = QG:OnUse(0, 1)
    assert(banked and banked:find("bank", 1, true), tostring(banked))
    QG:SetOpen(false, false)
    eq(QG:OnUse(0, 1), nil, "elsewhere a right-click is just using it")
    Engine:SetSetting("questItemGuard", false)
    QG:SetOpen(true, false)
    eq(QG:OnUse(0, 1), nil, "off")
    Engine:SetSetting("questItemGuard", true)
    QG:SetOpen(false, false)
    B.Status, GetItemInfo, C_Container = realStatus, realInfo, nil
end)

---------------------------------------------------------------------------
test("quests whose objectives share a place are grouped (6015)", function()
    local near = function(a, b) return math.abs(a.x - b.x) + math.abs(a.y - b.y) <= 5 end
    local g = QC.Group({
        { id = 1, places = { { m = 1, x = 10, y = 10 } } },
        { id = 2, places = { { m = 1, x = 12, y = 11 }, { m = 1, x = 60, y = 60 } } },
        { id = 3, places = { { m = 1, x = 61, y = 61 } } },
        { id = 4, places = { { m = 2, x = 10, y = 10 } } },
        { id = 5, places = { { m = 1, x = 90, y = 10 } } },
    }, near)
    eq(#g, 2, "two places: 2's objectives are in two places")
    eq(table.concat(g[1].quests, ","), "1,2", "1 and 2 meet; 4 is on another map, 5 alone")
    eq(g[1].map, 1, "map"); eq(g[1].x, 11, "between the two places")
    eq(table.concat(g[2].quests, ","), "2,3", "2 and 3 meet at 2's other place")
    eq(g[2].x, 60.5, "there")
    -- 6.0 final #14: 1 and 3 are 50 apart: never one group (it used to chain 1-2-3).
    for _, grp in ipairs(g) do
        local has = {}
        for _, id in ipairs(grp.quests) do has[id] = true end
        eq(has[1] and has[3], nil, "1 and 3 aren't in one place")
    end
    -- Three quests at one spot, seen from each one's place: one group, not three.
    local three = QC.Group({
        { id = 7, places = { { m = 1, x = 30, y = 30 } } },
        { id = 8, places = { { m = 1, x = 31, y = 30 } } },
        { id = 9, places = { { m = 1, x = 30, y = 31 } } },
    }, near)
    eq(#three, 1, "one place"); eq(table.concat(three[1].quests, ","), "7,8,9", "all three")
    local spots = QC.BusySpots("1,10,10;1,11,10;1,10,11;1,80,80;2,5,5")
    eq(#spots, 2, "a spot per map"); eq(spots[1].x, 10, "the busy one, not the stray")
end)

---------------------------------------------------------------------------
test("story summaries come from the quest's own text (6016)", function()
    local text = "Greetings, $N.$B$BThe kobolds have taken the mine! Kill 10 of them. Then return to me."
    eq(QS.Summary(text, "opening"), "Greetings, $N.", "first sentence")
    eq(QS.Summary(text, "short", 70), "Greetings, $N. The kobolds have taken the mine! Kill 10 of them.", "as many as fit")
    eq(QS.Summary("no stop at the end", "short"), "no stop at the end", "no full stop")
    eq(QS.Cut("one two three four", 12), "one two...", "cut at a word")
    local c = {}
    for i = 1, 5 do c[i] = { at = i } end
    QS.Trim(c, 3)
    eq(c[1], nil, "oldest dropped"); eq(c[5].at, 5, "newest kept")
end)

test("stories of quests you haven't taken stay hidden", function()
    QS.session = {}
    AetherGuideDB.storyCache = { [900] = { d = "A secret plot twist. More.", at = 1 } }
    local s, why = QS:Story(900)
    eq(s, nil, "not taken"); eq(why, "spoiler", "a spoiler")
    Engine:SetSetting("storySpoilers", true)
    s = QS:Story(900)
    eq(s.story, "A secret plot twist. More.", "shown when you ask for it")
    Engine:SetSetting("storySpoilers", false)
    -- Reading it at the quest giver counts as taken; kept only with the setting on.
    QS:Note(901, "d", "The road is long.")
    eq(AetherGuideDB.storyCache[901], nil, "not kept: Keep quest stories is off")
    QS.session[901].seen = true
    eq(QS:Story(901).story, "The road is long.", "read at the giver")
    Engine:SetSetting("keepQuestStories", true)
    QS:Note(902, "d", "Kept.")
    eq(AetherGuideDB.storyCache[902].d, "Kept.", "kept with the setting on")
    Engine.slashCommands.story.fn("clear")
    eq(next(AetherGuideDB.storyCache), nil, "/ag story clear")
    Engine:SetSetting("keepQuestStories", false)
end)

test("the commands are there and in the help", function()
    for _, w in ipairs({ "links", "radar", "hidden", "questrewards", "recover", "combos", "story" }) do
        assert(Engine.slashCommands[w], "/ag " .. w)
    end
    for _, k in ipairs({ "keepAbandoned", "keepQuestStories", "storySpoilers", "storyLine" }) do
        eq(Engine:GetSetting(k), false, k .. " is off until you turn it on")
    end
end)

H.done()
