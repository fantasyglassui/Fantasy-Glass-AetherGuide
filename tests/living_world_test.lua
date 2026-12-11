-- 7.0 phase 08, Aether Living World: the chronicle, biography, anniversaries
-- and replay (Chronicle.lua), the memory book (MemoryBook.lua), zone story
-- completion (ZoneStories.lua), feats and campaigns (Feats.lua), the legacy
-- journey (Legacy.lua) and the statistics cards (StatCards.lua).
-- Run from the repo root: lua5.1 tests/living_world_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name) else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function has(lines, text, what)
    for _, l in ipairs(lines) do if tostring(l):find(text, 1, true) then return l end end
    error((what or "lines") .. ": no line with \"" .. text .. "\" in:\n         " .. table.concat(lines, "\n         "), 2)
end

-- Real dates: the stub's time() and date() ignore their arguments.
local DAY = 86400
local NOW = os.time({ year = 2026, month = 12, day = 10, hour = 15 })
function time(t) if t then return os.time(t) end return NOW end
date = os.date

-- Chat capture.
local said = {}
local realPrint = print
local function capture(fn)
    said = {}
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end; said[#said + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn)
    print = realPrint
    if not ok then error(err, 2) end
    return said
end
local function slash(word, rest) return capture(function() E.slashCommands[word].fn(rest or "") end) end

local CR, MB, ZS, FT, LG, CARD = E.Chronicle, E.MemoryBook, E.ZoneStories, E.Feats, E.Legacy, E.StatCards
print("AetherGuide living world")

test("every file loaded with no errors", function()
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
    assert(CR and MB and ZS and FT and LG and CARD, "modules")
    for _, w in ipairs({ "chronicle", "memories", "feats", "card", "legacy" }) do assert(E.slashCommands[w], "/ag " .. w) end
end)

test("recording is off until turned on, and nothing is saved before", function()
    for _, k in ipairs({ "chronicleKeep", "legacyJourney" }) do eq(E:GetSetting(k), false, k .. " off by default") end
    eq(AetherGuideCharDB.chronicle, nil, "no chronicle table")
    eq(AetherGuideDB.legacy, nil, "no legacy table")
    eq(CR:Add("level", "x"), nil, "nothing written while off")
    CR:OnLevel(12)
    eq(AetherGuideCharDB.chronicle and #AetherGuideCharDB.chronicle.entries or 0, 0, "level not written while off")
    LG:Touch()
    eq(AetherGuideDB.legacy, nil, "legacy not written while off")
    eq(AetherGuideCharDB.feats, nil, "feats only when you make one")
end)

test("every new history is bounded through HistoryBounds", function()
    local paths = {}
    for _, r in ipairs(E.HistoryBounds.RULES) do paths[r.path] = r end
    for _, p in ipairs({ "chronicle.entries", "chronicle.zones", "chronicle.dungeons", "memoryBook", "feats.list", "feats.campaigns",
        "legacy.chars", "legacy.past" }) do assert(paths[p], p .. " has a rule") end
    local cdb = { chronicle = { entries = {} }, memoryBook = {} }
    for i = 1, 700 do cdb.chronicle.entries[i] = { at = NOW - (700 - i) * 60, text = "e" .. i } end
    for i = 1, 150 do cdb.memoryBook[i] = { text = "m" .. i } end
    E.HistoryBounds:PruneAll({}, cdb, NOW)
    eq(#cdb.chronicle.entries, CR.KEEP, "chronicle capped"); eq(cdb.chronicle.entries[CR.KEEP].text, "e700", "newest kept")
    eq(#cdb.memoryBook, MB.KEEP, "memory book capped")
end)

-- 7071 ---------------------------------------------------------------------
test("the chronicle gathers every journal you kept, the same moment once", function()
    local data = {
        own = { { at = NOW - 5 * DAY, k = "level", text = "Reached level 20", lvl = 20, key = "level:20" } },
        survival = { { k = "level", lvl = 20, at = NOW - 5 * DAY + 3 }, { k = "death", at = NOW - 4 * DAY, zone = "Duskwood", by = "Stitches", x = 50, y = 40, map = 1431 },
            { k = "close", at = NOW - 3 * DAY, zone = "Westfall", low = 0.12 } },
        adventure = { { at = NOW - 4 * DAY + 10, kind = "death", info = "Duskwood" }, { at = NOW - 2 * DAY, kind = "quest", value = 1 } },
        discovery = { { kind = "area", name = "Moonbrook", at = NOW - 6 * DAY, map = 1436, x = 40.5, y = 70 } },
        milestones = { level20 = NOW - 5 * DAY + 9, flight = NOW - 7 * DAY },
        memories = { { at = NOW - DAY, text = "the lighthouse", map = 1436, x = 0.3, y = 0.8 } },
    }
    local all = CR.Collect(data)
    local levels, deaths = 0, 0
    for _, e in ipairs(all) do
        if e.k == "level" then levels = levels + 1 end
        if e.k == "death" then deaths = deaths + 1 end
        assert(e.at, "dated")
    end
    eq(levels, 1, "level 20 from three logs shows once")
    eq(deaths, 1, "a death in two logs shows once")
    for i = 2, #all do assert(all[i - 1].at <= all[i].at, "oldest first") end
    eq(all[1].k, "milestone", "first flight first")
    local find
    for _, e in ipairs(all) do if e.k == "find" then find = e end end
    eq(find.x, 0.405, "journal spots become map fractions")
    eq(#CR.Collect(data, { quests = true }) - #all, 1, "quests only when asked")
    eq(#CR.Filter(all, CR.KIND_WORDS.deaths), 1, "by kind")
    eq(#CR.Filter(all, nil, "lighthouse"), 1, "by words")
end)

test("with the chronicle on, the big moments are written once each", function()
    E:SetSetting("chronicleKeep", true)
    CR:OnLevel(11)
    CR:OnGuide({ id = "g1", title = "Elwynn Forest" })
    CR:OnRun({ name = "The Deadmines", seconds = 1800 })
    CR:OnRun({ name = "The Deadmines", seconds = 1500 })
    local s = AetherGuideCharDB.chronicle
    eq(#s.entries, 3, "level, guide, the first run only")
    eq(s.entries[3].text, "First run of The Deadmines", "text")
    local out = slash("chronicle", "add we won|the duel")
    has(out, "we won/the duel", "your own words, pipes made safe")
    out = slash("chronicle", "")
    has(out, "Your chronicle", "list"); has(out, "Reached level 11", "level in the list")
    out = slash("chronicle", "dungeons")
    has(out, "First run of The Deadmines", "filter")
    slash("chronicle", "clear")
    eq(AetherGuideCharDB.chronicle, nil, "cleared")
    E:SetSetting("chronicleKeep", false)
end)

-- 7072 ---------------------------------------------------------------------
test("the biography tells chapters of ten levels from the entries", function()
    local entries = {
        { at = NOW - 30 * DAY, k = "zone", text = "First time in Elwynn Forest", lvl = 1 },
        { at = NOW - 29 * DAY, k = "level", text = "Reached level 8", lvl = 8 },
        { at = NOW - 28 * DAY, k = "guide", text = "Finished Northshire", lvl = 8 },
        { at = NOW - 20 * DAY, k = "level", text = "Reached level 10", lvl = 10 },
        { at = NOW - 19 * DAY, k = "zone", text = "First time in Westfall" },
        { at = NOW - 18 * DAY, k = "death", text = "Died to Defias Pillager in Westfall" },
        { at = NOW - 17 * DAY, k = "close", text = "Survived Hogger at 9% health in Elwynn Forest", low = 0.09 },
        { at = NOW - 16 * DAY, k = "note", text = "we finally beat the Deadmines" },
    }
    local lines = CR.Biography(entries, { name = "Tester", level = 14, race = "Human", class = "Warrior" })
    has(lines, "Tester, a level 14 Human Warrior", "opening")
    has(lines, "Chapter 1: levels 1 to 9", "first chapter"); has(lines, "Chapter 2: levels 10 to 19", "second chapter")
    has(lines, "New places: Elwynn Forest", "places")
    has(lines, "Guides: Finished Northshire", "guides")
    has(lines, "Died 1 times", "deaths"); has(lines, "The closest: Survived Hogger", "close call")
    has(lines, "\"we finally beat the Deadmines\"", "your words")
    eq(#CR.Biography({}, {}), 0, "nothing kept: nothing to tell")
    local text = CR.PlainText({ "|cffffd966Chapter|r 1" })
    eq(text, "Chapter 1", "copy text is plain")
end)

-- 7075 ---------------------------------------------------------------------
test("anniversaries: a year to the day, and round numbers of days", function()
    local entries = {
        { at = NOW - 365 * DAY, k = "level", text = "Reached level 60", lvl = 60 },
        { at = NOW - 365 * DAY, k = "zone", text = "First time in Silithus" },
        { at = NOW - 2 * 365 * DAY - DAY, k = "guide", text = "Finished Durotar" },
    }
    local list = CR.Anniversaries(entries, NOW)
    local l = has((function() local t = {}; for _, a in ipairs(list) do t[#t + 1] = a.text end; return t end)(), "A year ago today")
    assert(l:find("Reached level 60", 1, true), l)
    for _, a in ipairs(list) do assert(not a.text:find("Silithus", 1, true), "a zone isn't an anniversary") end
    local starts = CR.Anniversaries({}, NOW, { { at = NOW - 100 * DAY, start = true, text = "you first played Tester" } })
    eq(#starts, 1, "a hundred days")
    assert(starts[1].text:find("100 days since you first played Tester", 1, true), starts[1].text)
    eq(#CR.Anniversaries({}, NOW, { { at = NOW - 99 * DAY, start = true, text = "x" } }), 0, "99 days: nothing")
    -- Once a day at login, and only with something to say.
    AetherGuideCharDB.anniversaryDay = nil
    local out = capture(function() CR:MaybeAnniversaries(NOW) end)
    eq(AetherGuideCharDB.anniversaryDay, CR.DayKey(NOW), "today noted")
    eq(capture(function() eq(CR:MaybeAnniversaries(NOW), false, "not twice") end)[1], nil, "silent the second time")
    E:SetSetting("chronicleAnniversaries", false)
    AetherGuideCharDB.anniversaryDay = nil
    eq(CR:MaybeAnniversaries(NOW), false, "off: nothing")
    E:SetSetting("chronicleAnniversaries", true)
end)

-- 7080 ---------------------------------------------------------------------
test("the replay walks the journey a day at a time", function()
    local entries = {
        { at = NOW - 3 * DAY, k = "level", text = "Reached level 5", lvl = 5 },
        { at = NOW - 3 * DAY + 60, k = "zone", text = "First time in Elwynn Forest", map = 1429, x = 0.4, y = 0.6 },
        { at = NOW - DAY, k = "level", text = "Reached level 12", lvl = 12 },
    }
    local days = CR.Days(entries)
    eq(#days, 2, "two days"); eq(#days[1].list, 2, "two things that day")
    eq(CR.FindDay(days, "level 10"), 2, "from a level")
    eq(CR.FindDay(days, os.date("%Y-%m-%d", NOW - DAY)), 2, "from a date")
    eq(CR.FindDay(days, "2030-01-01"), nil, "after the end")
    CR.replay = { days = days, i = 1 }
    local lines = CR:DayLines(1)
    has(lines, "Day 1 of 2", "head"); has(lines, "First time in Elwynn Forest", "event")
    capture(function() CR:ReplayStep(1) end)
    eq(CR.replay.i, 2, "next day")
    local out = capture(function() CR:ReplayStep(1) end)
    has(out, "That was the last day", "stops at the end")
    CR.replay.i = 1
    local pointed
    local MP = E.MyPins
    local real = MP.PointAt
    MP.PointAt = function(_, map, x, y) pointed = { map, x, y }; return true end
    capture(function() CR:ReplayGo() end)
    MP.PointAt = real
    eq(pointed and pointed[1], 1429, "the arrow goes to the day's spot")
    CR.replay = nil
end)

-- 7073 ---------------------------------------------------------------------
test("the memory book keeps places and your words, capped", function()
    AetherGuideCharDB.memoryBook = nil
    local out = slash("memories", "")
    has(out, "Your memory book is empty", "empty")
    out = slash("memories", "add the view from the falls")
    has(out, "Kept in your memory book", "kept")
    local list = AetherGuideCharDB.memoryBook
    eq(#list, 1, "one"); eq(list[1].text, "the view from the falls", "your words"); eq(list[1].kind, "place", "a place")
    assert(list[1].map, "where you stood")
    slash("memories", "text 1 sunset")
    eq(list[1].words, "sunset", "words changed")
    out = slash("memories", "encounter")
    has(out, "Target someone first", "nobody to keep")
    has(slash("memories", "search falls"), "the view from the falls", "search")
    for i = 1, MB.KEEP + 5 do MB.Add(list, { text = "m" .. i, kind = "place" }) end
    eq(#list, MB.KEEP, "capped"); eq(MB.At(list, 1).text, "m" .. (MB.KEEP + 5), "newest is 1")
    slash("memories", "del 1")
    eq(#list, MB.KEEP - 1, "removed")
    slash("memories", "clear")
    eq(AetherGuideCharDB.memoryBook, nil, "cleared")
end)

-- 7074 ---------------------------------------------------------------------
test("zone stories: progress by zone and region, the next quest, once when done", function()
    local chains = {
        { id = "a", title = "The Defias", map = 1436, quests = { 1, 2, 3 }, done = 3 },
        { id = "b", title = "The Lighthouse", map = 1436, quests = { 4, 5 }, done = 1 },
        { id = "c", title = "The Bridge", map = 1433, quests = { 6 }, done = 0 },
        { id = "d", title = "Empty", map = 1433, quests = {}, done = 0 },
    }
    local zones = ZS.ByZone(chains)
    eq(#zones, 2, "two zones with stories")
    eq(zones[1].map, 1436, "the most finished first"); eq(zones[1].done, 1, "one story done"); eq(zones[1].qdone, 4, "quests")
    local regions = ZS.ByRegion(zones, function() return 1415, "Eastern Kingdoms" end)
    eq(#regions, 1, "one region"); eq(regions[1].total, 3, "three stories there")
    eq(ZS.NextQuest(chains[2], function(q) return q == 4 end), 5, "the first quest not done")
    eq(ZS.NextQuest(chains[1], function() return true end), nil, "all done")
    local fresh = ZS.NewlyDone(chains, {})
    eq(#fresh, 1, "a finished story"); eq(fresh[1].id, "a", "which")
    eq(#ZS.NewlyDone(chains, { a = 1 }), 0, "said once")
    -- Told once, only for a story the quest just handed in finished.
    local live = { { id = "x", title = "The Lighthouse", map = 1436, quests = { 4, 5 }, done = 1 },
        { id = "y", title = "Old News", map = 1436, quests = { 7 }, done = 0 } }
    local realChains = ZS.Chains
    ZS.Chains = function() return live end
    ZS.known = nil
    eq(#capture(function() ZS:Check() end), 0, "what's done at login is learned quietly")
    live[1].done, live[2].done = 2, 1
    ZS.turned = { [5] = true }
    local told = capture(function() ZS:Check() end)
    eq(#told, 1, "one story told"); has(told, "Story finished: The Lighthouse", "the one you just finished")
    eq(#capture(function() ZS:Check() end), 0, "not twice")
    ZS.Chains = realChains
    local out = slash("lore", "stories")
    assert(#out > 0, "/ag lore stories answers")
    assert(E.Ascension.sources.zoneStories, "the next story quest is offered to the Adventure Director")
    assert(E.Ascension.providers.story, "stories are in search")
end)

-- 7077 ---------------------------------------------------------------------
test("feats are made from what you type and judged from your counts", function()
    local f = FT.Parse("Explorer = finds 50")
    eq(f.name, "Explorer"); eq(f.c, "finds"); eq(f.target, 50)
    local h = FT.Parse("Herbalist = skill first aid 150 nodeaths")
    eq(h.what, "First Aid", "a profession"); eq(h.nodeaths, true, "no deaths")
    eq(select(2, FT.Parse("= finds 5")), "name", "a name")
    eq(select(2, FT.Parse("x = finds")), "target", "a number")
    eq(select(2, FT.Parse("x = bananas 5")), "counter", "a known count")
    eq(select(2, FT.Parse("x = finds 900")), "cap", "more than can be counted")
    eq(select(2, FT.Parse("x = zonequests 5")), "zone", "a zone count needs a zone")
    local counts = { quests = 100, level = 20 }
    local read = { deaths = 0, get = function(c) return counts[c] end }
    local q = FT.Start(FT.Parse("Busy = quests 10 nodeaths"), read, NOW)
    eq(q.base, 100, "counted from now"); eq(q.d0, 0, "deaths now")
    eq(FT.Judge(q, read), nil, "not yet")
    counts.quests = 110
    eq(FT.Judge(q, read), "done", "ten more")
    read.deaths = 1
    eq(FT.Judge(FT.Start(FT.Parse("Iron = level 30 nodeaths"), { deaths = 0, get = read.get }, NOW), read), "failed", "a death breaks it")
    local g = FT.Parse("Rich = gold 10")
    local have, need = FT.Progress(g, { get = function() return 50000 end })
    eq(need, 100000, "gold in copper"); eq(have, 50000)
    -- Through the command, and shared.
    AetherGuideCharDB.feats = nil
    local out = slash("feats", "new Questing = level 5")
    has(out, "Feat made: Questing", "made")
    has(out, "Feat done: Questing", "the stub's level 10 already counts")
    eq(AetherGuideCharDB.feats.list[1].done ~= nil, true, "done")
    local text = FT.ShareFeat(FT.Parse("Herbalist = skill first aid 150"))
    eq(text, "AGFEAT1:Herbalist=skill First_Aid 150", "share string")
    local kind, back = FT.Import(text)
    eq(kind, "feat"); eq(back.what, "First Aid", "round trip")
    eq(FT.Import("hello"), nil, "not a share string")
    has(slash("feats", "counters"), "finds:", "counters listed")
end)

-- 7078 ---------------------------------------------------------------------
test("campaigns: themes from the data, all done together, shared", function()
    local read = { deaths = 0, now = NOW, get = function(c) return ({ finds = 10, mastered = 1, dungeons = 2, quests = 40, level = 12 })[c] end }
    local facts = { level = 12, map = 1436, zone = "Westfall", read = read,
        parts = { quests = { done = 5, total = 40 }, explore = { done = 12, total = 12 } },
        story = { done = 1, total = 3 }, storiesAll = { done = 2, total = 10 } }
    local z = FT.MakeCampaign("zone", facts, NOW)
    eq(z.name, "All of Westfall"); eq(#z.objs, 2, "quests and stories (areas are done)")
    eq(z.objs[1].what, 1436, "the zone is kept")
    local lv = FT.MakeCampaign("level", facts, NOW)
    eq(lv.objs[1].target, 20, "the next ten levels"); eq(lv.objs[2].base, 40, "quests from now")
    eq(FT.MakeCampaign("stories", facts, NOW).objs[1].target, 5, "three more stories")
    eq(FT.MakeCampaign("explorer", facts, NOW).objs[1].target, 35, "25 more finds")
    eq(select(2, FT.MakeCampaign("bogus", facts, NOW)), "theme", "a known theme")
    facts.level = 60
    eq(select(2, FT.MakeCampaign("level", facts, NOW)), "done", "nothing past 60")
    -- Judged together.
    local c = { name = "Mine", objs = { FT.Start({ c = "level", target = 10 }, read, NOW), FT.Start({ c = "finds", target = 20 }, read, NOW) } }
    local done, state = FT.CampaignState(c, read)
    eq(done, 1, "one of two"); eq(state, nil, "going")
    local d = FT.Start({ c = "dungeons", target = 9, nodeaths = true }, read, NOW)
    local c2 = { name = "Careful", objs = { d } }
    read.deaths = 1
    eq(select(2, FT.CampaignState(c2, read)), "failed", "a death breaks a no-deaths campaign")
    local share = FT.ShareCampaign({ name = "All of Westfall", objs = z.objs })
    local kind, back = FT.Import(share)
    eq(kind, "campaign"); eq(#back.objs, 2, "objectives"); eq(back.objs[1].what, 1436, "zone kept")
    -- Through the command.
    AetherGuideCharDB.feats = nil
    local out = slash("feats", "campaign start level")
    has(out, "Campaign started: Onward to level 20", "started")
    slash("feats", "campaign new My summer")
    slash("feats", "campaign add 2 finds 3")
    eq(#AetherGuideCharDB.feats.campaigns[2].objs, 1, "added to your own")
    local line
    for _, p in ipairs(E.noteProviders) do if p.id == "feats" then line = p.fn() end end
    assert(line and line:find("Campaign:", 1, true), "a line under the step: " .. tostring(line))
    assert(E.Ascension.sources.feats and E.Ascension.providers.feat, "director and search")
    slash("feats", "campaign drop 1"); slash("feats", "campaign drop 1")
    eq(#AetherGuideCharDB.feats.campaigns, 0, "dropped")
end)

-- 7079 ---------------------------------------------------------------------
test("the legacy keeps each character's journey and their playthroughs", function()
    local facts = { name = "Ana", realm = "R", class = "MAGE", level = 9 }
    local rec = LG.Update(nil, facts, NOW - 10 * DAY)
    eq(rec.first, NOW - 10 * DAY, "first played")
    facts.level, facts.levelUp = 10, true
    rec = LG.Update(rec, facts, NOW - 9 * DAY)
    eq(rec.levels[10], NOW - 9 * DAY, "level 10 noted when reached")
    facts.level, facts.levelUp = 24, nil
    rec = LG.Update(rec, facts, NOW - 2 * DAY)
    eq(rec.levels[20], nil, "a level not seen reached isn't made up")
    eq(rec.peak, 24, "peak")
    facts.level = 1
    local fresh, old = LG.Update(rec, facts, NOW)
    eq(old.peak, 24, "the old playthrough is kept"); eq(old.why, "restart")
    eq(fresh.n, 2, "playthrough two"); eq(fresh.level, 1)
    local chars = {}
    for i = 1, 70 do chars["c" .. i] = { last = i } end
    eq(LG.TrimChars(chars, LG.KEEP_CHARS), 10, "capped"); assert(chars.c70 and not chars.c10, "the most recent kept")
    local t = LG.Totals({ a = { peak = 60, deaths = 2, played = { [60] = 400000 }, name = "A" }, b = { peak = 20, deaths = 1, name = "B" } },
        { { peak = 24, deaths = 1 } })
    eq(t.chars, 2); eq(t.levels, 104, "levels across playthroughs"); eq(t.deaths, 4); eq(t.at60, 1); eq(t.fastest.name, "A")
    -- Live: on, a login, a retire.
    E:SetSetting("legacyJourney", true)
    local s = AetherGuideDB.legacy
    assert(s and next(s.chars), "seeded from the characters you have")
    local out = slash("legacy", "")
    has(out, "Your legacy", "summary"); has(out, "Tester", "this character")
    out = slash("legacy", "retire died to Hogger")
    has(out, "Playthrough 2 starts now", "retired")
    eq(s.past[#s.past].why, "died to Hogger", "why kept")
    has(slash("legacy", "Tester"), "Past playthroughs", "detail")
    local b = LG:Birthdays()
    assert(#b > 0 and b[1].start, "first days for the anniversaries")
    slash("legacy", "clear"); E:SetSetting("legacyJourney", false)
    eq(AetherGuideDB.legacy, nil, "cleared")
end)

-- 7076 ---------------------------------------------------------------------
test("statistics cards are plain chat text, copyable and sendable", function()
    eq(CARD.Plain("|cffffd966Gold|r |Hitem:1|h[Linen]|h a|b"), "Gold [Linen] a/b", "no codes or pipes")
    local card = CARD.Make("Title", { "one", "", "two" })
    eq(#card.lines, 2, "empty lines left out")
    eq(CARD.Text(card), "Title\none\ntwo")
    eq(CARD.OneLine(card), "Title - one - two")
    eq(CARD.OneLine(CARD.Make("T", { string.rep("x", 300) })), "T", "too long for one line")
    E.completedQuests = { [1] = true, [2] = true, [3] = true }
    local out = slash("card", "")
    has(out, "AetherGuide card: me", "the default card")
    has(out, "Quests handed in", "quests")
    for _, l in ipairs(out) do assert(#l < 400, "short lines") end
    out = slash("card", "legacy")
    has(out, "Nothing to put on that card yet", "nothing kept")
    has(out, "/ag legacy on", "and how to start")
    has(slash("card", "survival"), "No deaths since level", "the challenges count")
    out = slash("card", "me guild")
    has(out, "You're not in one", "no guild: nothing sent")
    local sent = {}
    SendChatMessage = function(msg, chan) sent[#sent + 1] = chan .. ":" .. msg end
    IsInGuild = function() return true end
    slash("card", "me guild")
    assert(#sent >= 2 and #sent <= CARD.SEND, "sent a few lines: " .. #sent)
    for _, m in ipairs(sent) do assert(not m:find("|", 1, true), "no pipes sent: " .. m) end
    IsInGuild = function() return false end
    local copied
    local real = E.OpenCopyText
    E.OpenCopyText = function(_, text) copied = text end
    slash("card", "me copy")
    E.OpenCopyText = real
    assert(copied and copied:find("AetherGuide card: me", 1, true), "copy text")
    E:SetSetting("streamerMode", true)
    out = slash("card", "")
    for _, l in ipairs(out) do assert(not l:find("Tester", 1, true), "streamer mode hides the name") end
    E:SetSetting("streamerMode", false)
end)

test("the dashboard has the new home rows and the help lists the commands", function()
    local ids = {}
    for _, s in ipairs(E.Dashboard.homeSections) do ids[s.id] = true end
    for _, id in ipairs({ "chronicle", "memories", "feats", "zoneStories" }) do assert(ids[id], "home row " .. id) end
    local words = {}
    for _, t in ipairs(E.SlashHelp.TOPICS) do for _, w in ipairs(t.words) do words[w] = true end end
    for _, w in ipairs({ "chronicle", "memories", "feats", "card", "legacy" }) do assert(words[w], w .. " in /ag help") end
    eq(#UI.errors, 0, "no errors along the way: " .. table.concat(UI.errors, "; "))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
