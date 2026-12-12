-- 8.3 Aether Lore and Storytelling: the story timeline, who's who, faction
-- backgrounds, the story-first route, regional recap, story previews and the
-- quest story archive (Storytelling.lua, FactionLore.lua), lore tours and
-- story places (StoryPlaces.lua, Challenges.lua's "lore" challenge) and the
-- storybook (Storybook.lua).
-- Run from the repo root: lua5.1 tests/aether_lore_test.lua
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
local function hasNo(lines, text, what)
    for _, l in ipairs(lines) do if tostring(l):find(text, 1, true) then error((what or "lines") .. ": unexpected \"" .. text .. "\" in " .. l, 2) end end
end

local DAY = 86400
local NOW = os.time({ year = 2026, month = 12, day = 10, hour = 15 })
function time(t) if t then return os.time(t) end return NOW end
date = os.date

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

local ST, SP, SB, FL, Ch, LO = E.Storytelling, E.StoryPlaces, E.Storybook, E.FactionLore, E.Challenges, E.Lore
print("AetherGuide lore and storytelling")

-- Two story chains, the way the Explorer pack ships them.
local function chainGuide(id, title, map, lo, hi, intro, quests, giver, ender)
    local steps = { { action = "TRAVEL", zoneMapId = map, x = 50, y = 50, optional = true,
        note = title .. ", as a story: " .. intro .. " " .. #quests .. " quests, in story order." } }
    for i, q in ipairs(quests) do
        steps[#steps + 1] = { action = "ACCEPT", questId = q, zoneMapId = map, x = 50, y = 50, minLevel = lo,
            pre = i > 1 and { quests[i - 1] } or nil, note = "Accept Quest " .. q .. " from " .. giver .. "." }
        steps[#steps + 1] = { action = "COMPLETE", questId = q, zoneMapId = map, x = 20 + i * 10, y = 70, note = "Quest " .. q .. ": do it." }
        steps[#steps + 1] = { action = "TURNIN", questId = q, zoneMapId = map, x = 80, y = 20, note = "Turn in Quest " .. q .. " to " .. ender .. "." }
    end
    return { id = id, title = "Lore: " .. title, category = "Lore chains", pack = "explorer", faction = "Both",
        minLevel = lo, maxLevel = hi, steps = steps }
end
assert(E:RegisterGuide(chainGuide("lore_test_brotherhood", "The Test Brotherhood", 1429, 14, 22,
    "A missing scout and a curse on the farms. The Argent Dawn wants answers.", { 9101, 9102, 9103 }, "Captain Rook", "Old Mara")))
assert(E:RegisterGuide(chainGuide("lore_test_tower", "The Tower Test", 1429, 30, 35,
    "Dragons circle the tower in Felwood.", { 9201, 9202 }, "Old Mara", "Keeper Vell")))
E.ZoneStories:Forget()

test("every file loaded with no errors; recording is off", function()
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
    assert(ST and SP and SB and FL, "modules")
    eq(E:GetSetting("storyPlaceVisits"), false, "story place visits off by default")
    eq(E:GetSetting("storyPreview"), "themes", "previews show themes by default")
    eq(E:GetSetting("loreJournal"), false, "quest dialogue archive off by default")
    eq(AetherGuideCharDB.loreVisits, nil, "nothing saved")
    eq(E.slashWordsRegisteredTwice.lore, nil, "no new slash words")
end)

-- 8201 ---------------------------------------------------------------------
test("the timeline orders stories by level and marks where you are", function()
    local list = ST.Timeline({
        { id = "b", title = "B", quests = { 1 }, done = 0, lo = 30, hi = 35 },
        { id = "a", title = "A", quests = { 2, 3 }, done = 2, lo = 10, hi = 15 },
        { id = "c", title = "C", quests = { 4 }, done = 0, lo = false },
        { id = "e", title = "Empty", quests = {}, done = 0, lo = 1 },
    })
    eq(#list, 3, "a chain with no quests is left out")
    eq(list[1].id, "a"); eq(list[2].id, "b"); eq(list[3].id, "c", "unknown level last")
    local lines = ST.TimelineLines(list, { a = NOW }, 20)
    has(lines, "Levels 10-19:")
    has(lines, "you are here (level 20)")
    has(lines, "A (")
    has(lines, "finished")
    has(lines, "ahead, 1 quests")
    has(lines, "Any level:")
    local mine = ST.MyTimeline({ { id = "x", title = "X", quests = { 1 }, done = 1 }, { id = "y", title = "Y", quests = { 1 }, done = 1 },
        { id = "z", title = "Z", quests = { 1 }, done = 0 } }, { x = 200, y = 100 })
    eq(#mine, 2, "only finished"); eq(mine[1].id, "y", "earliest first")
    local f = ST.FinishedTimes({ { k = "story", text = "Finished the story X", at = 5 }, { k = "level", text = "X", at = 1 } }, { { id = "x", title = "X" } })
    eq(f.x, 5, "the chronicle's day")
end)

test("/ag lore timeline lists the shipped stories", function()
    local out = slash("lore", "timeline")
    has(out, "Story timeline for your side: 0 of 2 finished")
    has(out, "The Test Brotherhood")
    has(out, "The Tower Test")
    has(slash("lore", "timeline mine"), "haven't finished a story yet")
end)

-- 8207 ---------------------------------------------------------------------
test("themes are found by whole words, without telling the story", function()
    local th = ST.Themes("A missing scout and a curse on the farms.")
    eq(th[1], "a curse"); eq(th[2], "someone lost")
    eq(#ST.Themes("The road through Felwood is long."), 0, "Felwood is not a demon")
    local o = ST.Themes("The Defias Brotherhood")
    eq(#o, 1, "brotherhood is not family"); eq(o[1], "outlaws")
    eq(#ST.Themes("war ghosts dragons curse ruins"), ST.THEMES_MAX, "capped")
end)

test("previews tell only as much as the setting allows", function()
    local c = { title = "Secret Title", map = 1429, quests = { 1, 2 }, done = 0, lo = 10, hi = 12,
        intro = "The farmer's son is missing. Nobody knows the end." }
    local hidden = table.concat(ST.PreviewLines(c, "hidden"), " ")
    assert(not hidden:find("Secret Title", 1, true), "hidden leaves the name out")
    assert(hidden:find("2 quests", 1, true), "but says how long")
    local themes = ST.PreviewLines(c, "themes")
    has(themes, "Secret Title"); has(themes, "About: someone lost")
    hasNo(themes, "farmer's son", "no intro text with themes")
    local opening = ST.PreviewLines(c, "opening")
    has(opening, "The farmer's son is missing."); hasNo(opening, "Nobody knows", "only the first sentence")
    has(ST.PreviewLines(c, "full"), "Nobody knows the end.")
    local up = ST.Upcoming({ c, { title = "Far", quests = { 1 }, done = 0, lo = 40, hi = 44 },
        { title = "Done", quests = { 1 }, done = 1, lo = 10 } }, 10)
    eq(#up, 1, "only stories not started, near your level"); eq(up[1].title, "Secret Title")
    eq(#ST.Upcoming({ { title = "Far", map = 7, quests = { 1 }, done = 0, lo = 40 } }, 10, 7), 1, "a zone shows all its levels")
    local out = slash("lore", "preview hidden")
    has(out, "A story in"); hasNo(out, "Test Brotherhood", "hidden")
    has(slash("lore", "preview"), "About:")
end)

-- 8208 ---------------------------------------------------------------------
test("the archive merges both keepers, newest first, and searches", function()
    local list = ST.ArchiveEntries(
        { { q = 1, title = "One", text = "Kept by the log.", at = 30 }, { q = 2, title = "Two", text = "Also the log.", at = 10 } },
        { [2] = { d = "Cached two.", at = 50 }, [3] = { d = "Cached three.", e = "The end.", at = 40 }, [4] = { o = "no story" } },
        function(q) return "Quest " .. q end)
    eq(#list, 3, "quest 2 once, quest 4 has no story")
    eq(list[1].q, 3, "newest first"); eq(list[1].text, "Cached three. ... The end.", "story and ending")
    eq(list[1].title, "Quest 3")
    eq(list[3].text, "Also the log.", "the log's copy wins")
    eq(#ST.ArchiveFilter(list, "log"), 2)
    eq(#ST.ArchiveFilter(list, "log one"), 1, "every word")
    local inChain = ST.ArchiveFilter(list, nil, { 2, 9, 1 })
    eq(#inChain, 2); eq(inChain[1].q, 2, "story order")
end)

test("/ag lore archive needs the player's own kept text", function()
    has(slash("lore", "archive"), "/ag lore on keeps the text", "off: says how")
    AetherGuideCharDB.loreLog = { { q = 9101, title = "Quest 9101", text = "What my game showed me.", at = NOW - DAY, map = 1429 } }
    local out = slash("lore", "archive")
    has(out, "What my game showed me.")
    has(slash("lore", "archive test brotherhood"), "The story The Test Brotherhood, as you kept it")
    has(slash("lore", "archive nothingmatches"), "No kept story like that")
    AetherGuideCharDB.loreLog = nil
end)

-- 8202 ---------------------------------------------------------------------
test("route notes say who gives and takes a quest", function()
    eq(ST.NoteNpc("Accept The Defias Brotherhood from Gryan Stoutmantle.", "ACCEPT"), "Gryan Stoutmantle")
    eq(ST.NoteNpc("Story: a deserter. Accept Letter from the Front from Sgt. Rook.", "ACCEPT"), "Sgt. Rook", "the last from")
    eq(ST.NoteNpc("Turn in Report to Gryan Stoutmantle to Gryan Stoutmantle.", "TURNIN"), "Gryan Stoutmantle")
    eq(ST.NoteNpc("Kill ten wolves.", "ACCEPT"), nil)
    eq(ST.NoteNpc("Accept X from (somewhere).", "ACCEPT"), nil, "not a name")
    local idx = { giver = { [1] = "Ann", [2] = "Bob", [3] = "Ann" }, taker = { [1] = "Bob", [2] = "Ann", [3] = "Ann" } }
    local r = ST.Relations("ann", idx)
    eq(#r.gives, 2); eq(#r.takes, 2)
    eq(#r.to.Bob, 1, "sends you to Bob"); eq(#r.from.Bob, 1, "Bob sends you here")
    eq(r.to.Ann, nil, "not to herself")
    eq(ST.MatchName("bo", ST.Names(idx)), "Bob"); eq(ST.MatchName("zed", ST.Names(idx)), nil)
end)

test("/ag lore who tells an NPC's place in the stories", function()
    ST.index = nil
    local out = slash("lore", "who old mara")
    has(out, "Old Mara: gives 2 quests and takes 3")
    has(out, "Sends you to: Keeper Vell")
    has(out, "Sent to them by: Captain Rook")
    has(out, "In the stories: The Test Brotherhood, The Tower Test")
    has(out, "Nothing more is claimed")
    has(slash("lore", "who nobody here"), "No quests known")
    has(slash("lore", "who"), "Name someone", "no target")
end)

-- 8203 ---------------------------------------------------------------------
test("faction backgrounds are short, ours and findable", function()
    for id, f in pairs(FL.LIST) do
        assert(type(f.name) == "string" and type(f.text) == "string", "faction " .. id)
        assert(#f.text < 320, "short: " .. f.name)
    end
    eq(FL.Find("argent dawn").id, 529); eq(FL.Find("dawn").id, 529, "part of the name")
    eq(FL.Find("nobody"), nil)
    has(slash("lore", "faction"), "Argent Dawn")
    local out = slash("lore", "faction argent dawn")
    has(out, "Plaguelands"); has(out, "own words"); has(out, "/ag reps intro Argent Dawn")
    has(out, "Stories that tell of them: The Test Brotherhood", "a story whose intro names it")
    has(slash("lore", "faction forever folk"), "No background written")
end)

-- 8204 ---------------------------------------------------------------------
local function route()
    return {
        { action = "ACCEPT", questId = 1, zoneMapId = 10, x = 1, y = 1, minLevel = 10 },            -- 1
        { action = "ACCEPT", questId = 50, zoneMapId = 10, x = 1, y = 1, minLevel = 10 },           -- 2
        { action = "COMPLETE", questId = 1, zoneMapId = 10, x = 5, y = 5 },                         -- 3
        { action = "TURNIN", questId = 1, zoneMapId = 10, x = 1, y = 1 },                           -- 4
        { action = "COMPLETE", questId = 50, zoneMapId = 10, x = 9, y = 9 },                        -- 5
        { action = "TURNIN", questId = 50, zoneMapId = 10, x = 1, y = 1 },                          -- 6
        { action = "ACCEPT", questId = 60, zoneMapId = 20, x = 1, y = 1, minLevel = 12 },           -- 7
        { action = "TURNIN", questId = 60, zoneMapId = 20, x = 1, y = 1 },                          -- 8
        { action = "ACCEPT", questId = 2, zoneMapId = 20, x = 3, y = 3, minLevel = 10, pre = { 1 } }, -- 9
        { action = "TURNIN", questId = 2, zoneMapId = 20, x = 3, y = 3 },                           -- 10
        { action = "ACCEPT", questId = 3, zoneMapId = 20, x = 3, y = 3, minLevel = 16, pre = { 2 } }, -- 11
        { action = "TURNIN", questId = 3, zoneMapId = 20, x = 3, y = 3 },                           -- 12
    }
end

test("story lines are one-to-one quest links in the route", function()
    local steps = route()
    steps[#steps + 1] = { action = "ACCEPT", questId = 70, minLevel = 10, pre = { 50 } }
    steps[#steps + 1] = { action = "ACCEPT", questId = 71, minLevel = 10, pre = { 50 } }
    local of, chains = ST.RouteChains(steps)
    eq(of[1], 1); eq(of[2], 1); eq(of[3], 1, "1 -> 2 -> 3")
    eq(#chains[1], 3)
    eq(of[50], nil, "a quest leading to two isn't a line")
    eq(of[60], nil, "a single quest isn't a story")
end)

test("story-first order keeps a chain together until a level stops it", function()
    local out, moved, kept, waited = ST.StoryOrder(route())
    local q = {}
    for i, s in ipairs(out) do q[i] = s.questId .. s.action:sub(1, 1) end
    eq(table.concat(q, " "), "1A 1C 1T 2A 2T 50A 50C 50T 60A 60T 3A 3T", "quest 2 follows quest 1; quest 3 waits for level 16")
    eq(moved, 4); eq(kept, 0, "the chain waited"); eq(waited, 1)
    local early = route()
    early[9].minLevel = 11
    out = ST.StoryOrder(early)
    eq(out[4].questId, 50, "quest 2 needs level 11, which the route hasn't reached yet")
    local steps = route()
    steps[11].minLevel = 10
    out, moved, kept, waited = ST.StoryOrder(steps)
    eq(out[6].questId, 3, "all of it pulled up"); eq(kept, 1); eq(waited, 0)
    steps = route()
    steps[9].choice = "other"
    out, moved = ST.StoryOrder(steps)
    eq(out[4].questId, 50, "never across route branches")
    out = ST.StoryOrder(route(), function(qq) return qq == 2 and 30 or nil end)
    eq(out[4].questId, 50, "a quest far over the route's level waits")
end)

test("/ag lore campaign makes a reviewed-later draft of the route", function()
    assert(E.GuideGen.KINDS.story, "a draft kind")
    local g = { id = "test_story_route", title = "Test route", faction = "Both", minLevel = 10, maxLevel = 20, steps = route() }
    for _, s in ipairs(g.steps) do
        s.questId = 90000 + s.questId   -- quests the shipped data doesn't know
        if s.pre then s.pre = { 90000 + s.pre[1] } end
        s.note = "Do " .. s.questId .. "."
    end
    assert(E:RegisterGuide(g))
    local d, why = ST.StoryFirstDraft(E:GetGuide("test_story_route"))
    assert(d, tostring(why))
    eq(d.generated.kind, "story"); eq(d.generated.reviewed, false, "labelled as a draft")
    assert(d.generated.note:find("4 steps moved", 1, true), d.generated.note)
    local travel = 0
    for _, s in ipairs(d.steps) do if s.drafted and s.action == "TRAVEL" then travel = travel + 1 end end
    assert(travel >= 2, "written steps to follow the story and come back")
    local plain = { id = "test_plain_route", title = "Plain", faction = "Both", minLevel = 1, maxLevel = 2,
        steps = { { action = "ACCEPT", questId = 5, zoneMapId = 10, x = 1, y = 1, note = "x" } } }
    assert(E:RegisterGuide(plain))
    local none, why2 = ST.StoryFirstDraft(E:GetGuide("test_plain_route"))
    eq(none, nil); assert(why2:find("already", 1, true))
    local out = slash("lore", "campaign test_story_route")
    assert(#out > 0, "says what it made")
end)

-- 8206 ---------------------------------------------------------------------
test("the recap tells finished and going stories by region", function()
    local c1 = { id = "a", title = "Done Story", map = 1429, quests = { 1, 2 }, done = 2, intro = "First line. Second line." }
    local c2 = { id = "b", title = "Going Story", map = 1429, quests = { 3, 4 }, done = 1 }
    local c3 = { id = "c", title = "Not Yet", map = 1429, quests = { 5 }, done = 0 }
    local regions = { { name = "Eastern Kingdoms", done = 1, total = 3, zones = { { map = 1429, chains = { c1, c2, c3 } } } } }
    local lines = ST.RecapLines(regions, { a = NOW }, { { q = 2 } }, nil)
    has(lines, "Eastern Kingdoms: 1 of 3 stories finished")
    has(lines, "Done Story in"); has(lines, "First line."); hasNo(lines, "Second line.", "only the opening")
    has(lines, "You kept 1 of its 2 quest stories")
    has(lines, "Still going: Going Story, 1 of 2")
    hasNo(lines, "Not Yet", "stories not started stay out")
    eq(#ST.RecapLines(regions, {}, {}, "kalimdor"), 0, "another region")
    has(slash("lore", "recap"), "No story finished or started yet")
end)

-- 8205 and 8209 --------------------------------------------------------------
test("story places come from the chains' steps, found by quests or visits", function()
    SP.cache = nil
    local places = SP.FromStories({ { chain = { id = "x", title = "X" }, steps = {
        { action = "ACCEPT", questId = 1, zoneMapId = 5, x = 10, y = 10, note = "Accept Q from Ann." },
        { action = "TURNIN", questId = 1, zoneMapId = 5, x = 10.5, y = 10.5, note = "Turn in Q to Bob." },
        { action = "COMPLETE", questId = 1, zoneMapId = 5, x = 60, y = 60, note = "Q: kill." },
        { action = "TRAVEL", zoneMapId = 5, x = 90, y = 90 },
    } } })
    eq(#places, 2, "near spots are one place; travel steps aren't places")
    eq(places[1].name, "Ann"); eq(places[2].name, "a place in X")
    eq(SP.Found(places[1], nil, function() return false end), false)
    eq(SP.Found(places[1], nil, function(q) return q == 1 end), true, "quest done")
    eq(SP.Found(places[2], { [places[2].key] = { at = 1 } }, function() return false end), true, "visited")
    local c = SP.Count(places, 5, nil, function() return false end)
    eq(c.done, 0); eq(c.total, 2)
    local v = {}
    for i = 1, 5 do SP.Remember(v, "k" .. i, i, 3) end
    local n = 0
    for _ in pairs(v) do n = n + 1 end
    eq(n, 3, "capped"); eq(v.k1, nil, "oldest gone"); assert(v.k5, "newest kept")
    local order = SP.TourOrder(places, nil, function(q) return false end, 1)
    eq(#order, 1, "room on the trip")
end)

test("/ag lore places and tour use the zone's stories; walking by counts only when on", function()
    SP.cache = nil
    local out = slash("lore", "places")
    has(out, "Story places in")
    has(out, "Captain Rook")
    has(out, "not yet")
    has(out, "Note story places you visit", "how to count visits")
    AetherGuideCharDB.trip = nil
    out = slash("lore", "tour")
    has(out, "stops on your trip")
    assert(#AetherGuideCharDB.trip.stops > 0, "stops added")
    assert(AetherGuideCharDB.trip.stops[1].x <= 1, "trip stops are 0-1")
    -- Off: nothing kept.
    SP:Check()
    eq(AetherGuideCharDB.loreVisits, nil, "nothing kept while off")
    has(slash("lore", "tour the tower test"), "A tour of the story The Tower Test")
end)

test("the lore challenge counts story places", function()
    assert(Ch.KINDS.lore, "a kind")
    eq(Ch.AdventureText({ kind = "lore" }, "Elwynn"), "Find every story place in Elwynn")
    local a = Ch.NewAdventure("lore", 1429, { level = 10, parts = { lore = { done = 0, total = 3 } } }, NOW)
    assert(a, "started")
    eq(Ch.Judge(a, { parts = { lore = { done = 3, total = 3 } } }), "done")
    local none, why = Ch.NewAdventure("lore", 1429, { level = 10, parts = {} }, NOW)
    eq(none, nil); eq(why, "data", "no places, no challenge")
    local out = slash("challenges", "start lore")
    has(out, "challenge started: Find every story place in")
    has(slash("challenges", ""), "0/")
end)

-- 8210 ---------------------------------------------------------------------
test("the storybook follows you from place to place", function()
    local zoneOf = function(map) return ({ [1] = "Elwynn", [2] = "Westfall", [3] = "Duskwood" })[map] end
    local entries = {
        { at = NOW - 10 * DAY, k = "zone", text = "First time in Elwynn", map = 1, lvl = 1 },
        { at = NOW - 9 * DAY, k = "level", text = "Reached level 5", lvl = 5, map = 1 },
        { at = NOW - 8 * DAY, k = "zone", text = "First time in Duskwood", map = 3, lvl = 8 },
        { at = NOW - 7 * DAY, k = "zone", text = "First time in Westfall", map = 2, lvl = 10 },
        { at = NOW - 6 * DAY, k = "story", text = "Finished the story The Defias", map = 2, lvl = 14 },
        { at = NOW - 5 * DAY, k = "level", text = "Reached level 1", lvl = 1, map = 1 },
        { at = NOW - 4 * DAY, k = "note", text = "home again", map = 1, lvl = 16 },
    }
    local ch = SB.Chapters(entries, zoneOf)
    eq(#ch, 3, "the one-moment stop in Duskwood joins Elwynn")
    eq(ch[1].place, "Elwynn"); eq(ch[1].also[1], "Duskwood")
    eq(ch[2].place, "Westfall"); eq(ch[3].back, true, "back in Elwynn")
    local lines = SB.Book(entries, { name = "Ann", level = 20 }, zoneOf)
    local texts = {}
    for _, l in ipairs(lines) do texts[#texts + 1] = l.text end
    has(texts, "The adventures of Ann")
    has(texts, "Chapter 1: Elwynn"); has(texts, "Chapter 3: back in Elwynn")
    has(texts, "You arrived on"); has(texts, "You came back on")
    has(texts, "On the way: Duskwood")
    has(texts, "Stories: Finished the story The Defias")
    has(texts, "To be continued, at level 20.")
    local page, p, pages = SB.Page(lines, 1, 2)
    eq(p, 1); eq(pages, 2)
    eq(page[1].text, "The adventures of Ann", "title on every page")
    local last = SB.Page(lines, 2, 2)
    has((function() local t = {}; for _, l in ipairs(last) do t[#t + 1] = l.text end; return t end)(), "To be continued", "the ending on the last page")
    eq(#SB.Book({}, {}, zoneOf), 0)
    has(slash("chronicle", "book"), "storybook is empty", "nothing kept yet")
    E:SetSetting("chronicleKeep", true)
    E.Chronicle:Add("note", "a first entry", { map = 1429 })
    E.Chronicle:Add("note", "a second entry", { map = 1429 })
    has(slash("chronicle", "book"), "Chapter 1")
    has(slash("chronicle", "bio"), "your story so far", "the chronicle's other words still work")
    E:SetSetting("chronicleKeep", false)
    AetherGuideCharDB.chronicle = nil
end)

test("the old /ag lore words still work, and the home has a story section", function()
    has(slash("lore", "stories"), "Your stories")
    has(slash("lore", "chains"), "The Test Brotherhood")
    local D = E.Dashboard
    local found
    for _, s in ipairs(D.homeSections) do if s.id == "storytelling" then found = s end end
    assert(found, "home section"); eq(found.order, 98)
    local items = ST.HomeItems()
    assert(#items >= 2, "timeline and the next story")
    assert(items[1].text:find("Story timeline", 1, true))
    local KC = E.KnowledgeSearch and E:KnowledgeSearch("argent")
    assert(KC ~= nil, "search works")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
