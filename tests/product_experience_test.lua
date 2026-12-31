-- 8.2 phase 25, Aether Product Experience: parts of AetherGuide turned off
-- and on (8242), usage insights (8247) (ProductSystems.lua), the help center
-- and tours (8244, 8245) (ProductHelp.lua), and the setup, experience level,
-- your tools on the home, suggested settings, what changed and the
-- one-page hub (8241, 8243, 8246, 8248-8250) (ProductExperience.lua).
-- Run from the repo root: lua5.1 tests/product_experience_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function has(text, part, what) if not tostring(text or ""):find(part, 1, true) then error(("%s: %q not in %q"):format(what or "text", part, tostring(text)), 2) end end
print("AetherGuide: product experience")

function UnitLevel() return 20 end
UI.login()

local PS, PH, PX = E.ProductSystems, E.ProductHelp, E.ProductExperience
local printed = {}
local function Capture(fn, ...)
    printed = {}
    local old, oldPrint = E.Print, print
    E.Print = function(_, text) printed[#printed + 1] = tostring(text) end
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end; printed[#printed + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn, ...)
    E.Print, print = old, oldPrint
    if not ok then error(err, 2) end
    return table.concat(printed, "\n")
end
local function Slash(word, rest) return Capture(E.slashCommands[word].fn, rest or "") end
local function Page(page)
    local rows = {}
    local opened
    E.ActivityPages[page:match("^[^:]+")](page, rows, function(p) opened = p end)
    local texts = {}
    for _, r in ipairs(rows) do texts[#texts + 1] = tostring(r.text) end
    return rows, table.concat(texts, "\n"), function() return opened end
end
local function RowWith(rows, part)
    for _, r in ipairs(rows) do if tostring(r.text):find(part, 1, true) then return r end end
end
local function Source()
    local all = {}
    local p = assert(io.popen("git ls-files '*.lua' | grep -v '^tests/'"))
    for file in p:lines() do local f = io.open(file); all[#all + 1] = f:read("*a"); f:close() end
    p:close()
    return table.concat(all, "\n")
end
local function Reset()
    AetherGuideDB.product = nil
    AetherGuideDB.productUsage = nil
    E:SetSetting("usageInsights", false)
    E:SetSetting("stepReadingLevel", "standard")
    PS:Apply()
end

---------------------------------------------------------------------------
-- 8242: the catalogue
---------------------------------------------------------------------------
test("every part's commands, rows, lines, timers, owners and sources exist, each in one part", function()
    eq(#UI.errors, 0, "load errors: " .. table.concat(UI.errors, "; "))
    local src = Source()
    local homes, notes, opps, owners = {}, {}, {}, E:GameEventOwners()
    for _, s in ipairs(E.Dashboard.homeSections) do homes[s.id] = true end
    for _, p in ipairs(E.noteProviders) do notes[p.id] = true end
    for id in pairs(E.Ascension.sources) do opps[id] = true end
    local seen = {}
    local function Once(kind, v) local k = kind .. ":" .. v; assert(not seen[k], kind .. " in two parts: " .. v); seen[k] = true end
    assert(#PS.SYSTEMS >= 10 and #PS.SYSTEMS <= PS.MAX_SYSTEMS, "a dozen parts")
    for _, s in ipairs(PS.SYSTEMS) do
        assert(s.label and s.blurb and PH.TEXT[s.id], s.id .. " has words and help")
        assert(E.slashCommands[s.main], s.id .. " main command")
        for _, w in ipairs(s.words) do
            Once("word", w)
            assert(E.slashCommands[w], s.id .. ": no command " .. w)
            assert(not PS.KEEP_WORDS[w], s.id .. " can't take " .. w)
        end
        for _, h in ipairs(s.homes or {}) do Once("home", h); assert(homes[h], s.id .. ": no home row " .. h) end
        for _, n in ipairs(s.notes or {}) do
            Once("note", n)
            assert(notes[n], s.id .. ": no note line " .. n)
            assert(not E.CRITICAL_NOTE_LINES[n], s.id .. " must not hide the danger line " .. n)
        end
        for _, t in ipairs(s.tasks or {}) do
            Once("task", t)
            assert(src:find('RegisterNavigationTask("' .. t .. '"', 1, true), s.id .. ": no timer " .. t)
        end
        for _, o in ipairs(s.owners or {}) do
            Once("owner", o)
            assert(owners[o], s.id .. ": no event owner " .. o)
            assert(not E.ESSENTIAL_FEATURES[o], s.id .. " can't turn off " .. o)
        end
        for _, o in ipairs(s.opps or {}) do Once("opp", o); assert(opps[o], s.id .. ": no suggestion source " .. o) end
        for _, p in ipairs(s.pages or {}) do Once("page", p) end
    end
    for _, a in ipairs(PS.ACTIVITIES) do
        for _, id in ipairs(a.systems) do assert(PS:Get(id), a.id .. ": no part " .. id) end
    end
    eq(PS:Find("Dungeons and raids").id, "dungeons", "by label")
    eq(PS:Find("instance").id, "dungeons", "by a command")
    eq(PS:Find("gold").id, "gold", "by id")
    eq(PS:Find("nothing like it"), nil, "none")
end)

test("turning a part off takes away its commands, rows, lines, timers, events, suggestions and pages; on gives them back", function()
    Reset()
    local cmd = Slash("instance")
    assert(not cmd:find("turned off", 1, true), "on at first")
    PS:Set("dungeons", false)
    has(Slash("instance"), "Dungeons and raids is turned off. /ag setup on dungeons", "the command says so")
    -- home rows
    E.Dashboard.homeSections[#E.Dashboard.homeSections + 1] = { id = "zzTest", order = 99, items = function() return { { text = "x" } } end }
    local probe = E.Dashboard.homeSections[#E.Dashboard.homeSections]
    probe.id = "instanceMastery"
    local orig = E.Dashboard.homeSections
    local found = false
    for _, sec in ipairs(E.Dashboard.HomeSections({})) do if sec.def.id == "instanceMastery" then found = true end end
    eq(found, false, "home row gone")
    table.remove(orig)
    -- note lines
    for _, p in ipairs(E.noteProviders) do
        if p.id == "dungeonBriefing" then eq(p.fn({ action = "TRAVEL" }, { steps = {} }, 1), nil, "note line quiet") end
    end
    -- timers, event owners
    eq(E.pausedNavigationTasks.dungeonSync, "dungeons", "timer paused")
    local d = E.disabledFeatures.InstanceMastery
    assert(type(d) == "table" and d.chosen and d.system == "dungeons", "events off, as a choice")
    -- suggestions
    E:RegisterOpportunitySource("dungeonPlan", function() return { { id = "dp1", title = "A dungeon" } } end, { replace = true })
    local any = false
    for _, o in ipairs(E:Opportunities({})) do if o.source == "dungeonPlan" then any = true end end
    eq(any, false, "suggestions gone")
    -- pages
    local A = E.Adaptive
    local seenPage
    local open0 = E.ActivityPages.psoff
    E.ActivityPages.psoff = function(page, rows, open) seenPage = page; return open0(page, rows, open) end
    pcall(A.Open, A, "immastery")
    E.ActivityPages.psoff = open0
    eq(seenPage, "psoff:dungeons", "page says it's off")
    local _, text = Page("psoff:dungeons")
    has(text, "Turn it on")
    -- on again
    PS:Set("dungeons", true)
    assert(not Slash("instance"):find("turned off", 1, true), "command back")
    eq(E.pausedNavigationTasks.dungeonSync, nil, "timer back")
    eq(E.disabledFeatures.InstanceMastery, nil, "events back")
    any = false
    for _, o in ipairs(E:Opportunities({})) do if o.source == "dungeonPlan" then any = true end end
    eq(any, true, "suggestions back")
end)

test("a feature off after errors stays off when its part is turned on; /ag features tells them apart", function()
    Reset()
    E.disabledFeatures.RaidJournal = { at = 1, error = "boom" }
    PS:Set("dungeons", false)
    eq(E.disabledFeatures.RaidJournal.error, "boom", "the error stays")
    local out = Slash("features")
    has(out, "RaidJournal is off after repeated errors")
    has(out, "more are off because you turned their part of AetherGuide off")
    has(Slash("features", "on InstanceMastery"), "you turned off a part of AetherGuide")
    PS:Set("dungeons", true)
    eq(E.disabledFeatures.RaidJournal.error, "boom", "turning the part on doesn't clear an error")
    E.disabledFeatures.RaidJournal = nil
end)

test("the danger lines and the guide's own commands are never part of a part", function()
    Reset()
    PS:Set("safety", false)
    for _, p in ipairs(E.noteProviders) do
        if E.CRITICAL_NOTE_LINES[p.id] then eq(PS.offNotes[p.id], nil, p.id) end
    end
    for _, w in ipairs({ "help", "setup", "config", "skip", "start", "tour", "features" }) do
        eq(PS:ForWord(w), nil, w)
        local c = E.slashCommands[w]
        eq(c and c.psWrapped, nil, w .. " is never wrapped")
    end
    PS:AllOn()
    eq(#select(2, PS:OnList()), 0, "all on")
end)

---------------------------------------------------------------------------
-- 8247: usage, off by default
---------------------------------------------------------------------------
test("usage counts nothing until it's turned on, then a number per part, capped", function()
    Reset()
    eq(E:GetSetting("usageInsights"), false, "off by default")
    Slash("radar")
    eq(AetherGuideDB.productUsage and next(AetherGuideDB.productUsage.systems or {}), nil, "nothing recorded")
    eq(PS.sessionWords.radar, true, "the session knows (tours use it; not saved)")
    E:SetSetting("usageInsights", true)
    Slash("radar"); Slash("radar"); Slash("wealth")
    local u = AetherGuideDB.productUsage
    eq(u.systems.quests.n, 2, "two uses")
    eq(u.systems.gold.n, 1, "one use")
    assert(u.since, "since when")
    u.systems.quests.n = PS.MAX_COUNT
    Slash("radar")
    eq(u.systems.quests.n, PS.MAX_COUNT, "a count stops at its cap")
    local n = 0
    for _ in pairs(u.systems) do n = n + 1 end
    assert(n <= PS.MAX_SYSTEMS, "one entry per part at most")
    E:SetSetting("usageInsights", false)
    Slash("wealth")
    eq(u.systems.gold.n, 1, "stops when turned off")
end)

test("insights: most used, never used, not lately, and too early to say", function()
    Reset()
    E:SetSetting("usageInsights", true)
    local now = 2000000000
    local u = PS:Usage()
    u.since = now - 30 * 86400
    u.systems.gold = { n = 9, last = now - 3600 }
    u.systems.quests = { n = 4, last = now - 40 * 86400 }
    PS:Set("studio", false)
    local ins = PS:Insights(now)
    eq(ins.used[1].system.id, "gold", "most used first")
    eq(ins.lately[1].id, "quests", "not lately")
    eq(ins.early, false, "a month in")
    local unused = {}
    for _, s in ipairs(ins.unused) do unused[s.id] = true end
    eq(unused.dungeons, true, "never used")
    eq(unused.studio, nil, "a part that's off isn't counted as unused")
    eq(unused.gold, nil, "used")
    eq(PS:UseWeight("gold"), 1, "the top weight")
    u.since = now - 86400
    eq(PS:Insights(now).early, true, "a day in is too early")
    local _, text = Page("product:usage")
    has(text, "Most used"); has(text, "Gold and market")
    PS:ClearUsage()
    eq(next(PS:Usage().systems), nil, "forgotten")
    E:SetSetting("usageInsights", false)
    local _, off = Page("product:usage")
    has(off, "Notice which tools you use", "how to turn it on")
end)

---------------------------------------------------------------------------
-- 8243: experience level = the step text's reading level
---------------------------------------------------------------------------
test("beginner, intermediate and expert are the step text's reading level, not a second setting", function()
    Reset()
    eq(PX:Mode(), "intermediate", "standard reads as intermediate")
    PX:SetMode("beginner")
    eq(E:GetSetting("stepReadingLevel"), "beginner", "sets the reading level")
    eq(E:GetSetting("stepContextHelp"), true, "and beginner's help lines, as StepExperience does")
    E:SetSetting("stepReadingLevel", "expert")
    eq(PX:Mode(), "expert", "follows the reading level")
    eq(PX:SetMode("wizard"), false, "unknown")
    for _, def in ipairs(E.settingDefs) do assert(not def.key:lower():find("productmode"), "no mode setting of its own") end
    has(Slash("setup", "mode standard"), "Intermediate")
    eq(E:GetSetting("stepReadingLevel"), "standard")
    E:SetSetting("stepContextHelp", false)
end)

test("the help says more for beginners and lists every command first for experts", function()
    Reset()
    local beg = PH:Lines("dungeons", "beginner")
    has(beg[1], "Dungeons and raids puts everything", "explanation first")
    has(beg[#beg], "...and", "a few commands, then a pointer")
    local exp = PH:Lines("dungeons", "expert")
    has(exp[1], "/ag instance", "commands first")
    eq(#exp >= #PS:Get("dungeons").words, true, "every command")
    E:SetSetting("stepReadingLevel", "expert")
    local studio = table.concat(PH:Lines("studio"), "\n")
    has(studio, "/ag routeopt", "route-maker tools for experts")
    E:SetSetting("stepReadingLevel", "standard")
    assert(not table.concat(PH:Lines("studio"), "\n"):find("/ag routeopt", 1, true), "not for others")
end)

---------------------------------------------------------------------------
-- 8245: help center
---------------------------------------------------------------------------
test("help search finds parts, commands and the basics, from /ag setup help, /ag help and the Knowledge Center", function()
    Reset()
    local r = PH:Search("dungeon boss")
    eq(r[1].system, "dungeons", "the dungeons part")
    r = PH:Search("makeorbuy")
    eq(r[1].command, "/ag makeorbuy", "a command by its word")
    r = PH:Search("reading level")
    eq(r[1].id, "general:steptext", "the basics")
    eq(#PH:Search(""), 0, "no words")
    eq(#PH:Search("zzzz qqqq"), 0, "nothing")
    has(Slash("setup", "help sell plan"), "Gold and market")
    local h = Slash("help", "boss cards")
    has(h, "Help about", "/ag help falls back to the help center")
    has(Slash("help", "instance"), "/ag instance", "a command is still a command")
    has(Slash("help", "zzzz qqqq"), "no command or topic", "and nothing found is as before")
    local k = E:KnowledgeSearch("dungeon boss", 20, { help = true })
    eq(k[1] and k[1].kind, "help", "the Knowledge Center finds help")
    eq(type(k[1].run), "function", "and opens it")
    eq(E.KnowledgeCenter.KIND_LABELS.help, "Help", "with a label")
    local rows, text = Page("phelp:dungeons")
    has(text, "Show me how it works")
    local _, list = Page("phelp")
    has(list, "Help center"); has(list, "The basics")
    local _, find = Page("phelp:find:gold")
    has(find, "Gold and market")
    PS:Set("gold", false)
    local _, off = Page("phelp:gold")
    has(off, "Turn it on", "a part that's off offers to come back")
    PS:Set("gold", true)
end)

---------------------------------------------------------------------------
-- 8244: tours
---------------------------------------------------------------------------
test("Show me opens the tool, waits for you to try a command, and remembers the part was toured", function()
    Reset()
    local T = E.Tour
    local ran = 0
    local c = E.slashCommands.instance
    local fn0 = c.fn
    c.fn = function(...) ran = ran + 1; return fn0(...) end
    assert(PH:Demo("dungeons"), "started")
    eq(ran, 1, "the first stop opened the tool")
    eq(T.at, 1)
    T:Next()
    eq(T.at, 2, "try it")
    has(T:Stops()[2].try, "/ag briefing")
    eq(T:CheckStop(), false, "waits")
    Slash("briefing")
    eq(T:CheckStop(), true, "moves on once tried")
    T:Next()
    eq(T.at, nil, "done")
    eq(PH:Toured("dungeons"), true, "toured")
    c.fn = fn0
    PS:Set("gold", false)
    eq(PH:Demo("gold"), false, "no demonstration of a part that's off")
    PS:Set("gold", true)
end)

test("the tour of your tools visits parts that are on, your picks first, and is a Getting started tutorial", function()
    Reset()
    PX:Activities().professions = true
    PS:Set("dungeons", false)
    local list = PH:TourSystems()
    eq(list[1].id, "professions", "your pick first")
    assert(#list <= PH.TOUR_MAX, "capped")
    for _, s in ipairs(list) do assert(s.id ~= "dungeons", "not a part that's off") end
    local stops = PH:TourStops()
    eq(#stops, #list + 2, "a start, each part and an end")
    local O = E.Onboarding
    assert(O.byId.tools and O.byId.tools.tutorial, "a tutorial")
    eq(#O.Stops(O.byId.tools), #stops, "with the same stops")
    Capture(E.slashCommands.tour.fn, "tools")
    eq(E.Tour.at, 1, "/ag tour tools runs it")
    E.Tour:Stop()
    assert(Slash("setup", "tour") ~= nil)
    eq(E.Tour.at, 1, "/ag setup tour runs it")
    E.Tour:Stop()
    PS:Set("dungeons", true)
end)

---------------------------------------------------------------------------
-- 8241: the setup
---------------------------------------------------------------------------
test("the setup suggests parts from your activities, experience and character", function()
    local all = PX.Suggest({}, "intermediate", false)
    for _, s in ipairs(PS.SYSTEMS) do eq(all[s.id], true, "nothing picked: all of " .. s.id) end
    eq(PX.Suggest({}, "beginner", false).studio, nil, "beginners start without the advanced ones")
    local dun = PX.Suggest({ dungeons = true }, "intermediate", false)
    eq(dun.dungeons, true); eq(dun.character, true); eq(dun.director, true); eq(dun.quests, true)
    eq(dun.gold, nil, "not picked")
    eq(PX.Suggest({ dungeons = true }, "intermediate", true).safety, true, "Hardcore keeps safety")
    eq(PX.Suggest({ routes = true }, "beginner", false).studio, true, "picked beats beginner")
end)

test("the setup's five pages: activities, experience, parts, suggestions, done", function()
    Reset()
    local rows, text = Page("psetup:1")
    has(text, "Setup 1 of 5")
    RowWith(rows, "Making gold").onClick()
    eq(PX:Activities().gold, true, "picked")
    RowWith(rows, "Making gold").onClick()
    eq(PX:Activities().gold, nil, "unpicked")
    PX:ToggleActivity("gold")
    local _, t2 = Page("psetup:2")
    has(t2, "Beginner"); has(t2, "How you play")
    local r2 = Page("psetup:2")
    RowWith(r2, "Expert").onClick()
    eq(PX:Mode(), "expert")
    local r3, t3 = Page("psetup:3")
    has(t3, "suggested for you")
    RowWith(r3, "Use the suggestion").onClick()
    eq(PS:IsOn("gold"), true); eq(PS:IsOn("dungeons"), false, "the rest off")
    local _, t4 = Page("psetup:4")
    has(t4, "Setup 4 of 5")
    eq(PX:SetupDone(), false)
    eq(E.Onboarding:IsDone("setup"), false, "a Getting started chapter")
    local _, t5 = Page("psetup:5")
    has(t5, "All set")
    eq(PX:SetupDone(), true, "finished")
    eq(E.Onboarding:IsDone("setup"), true, "the chapter ticks")
    PS:AllOn()
    E:SetSetting("stepReadingLevel", "standard")
end)

---------------------------------------------------------------------------
-- 8246: your tools on the home
---------------------------------------------------------------------------
test("tools are ranked by your picks, where you are and what you use", function()
    local sys = PS.SYSTEMS
    local r = PX.Rank(sys, { activities = { gold = true } })
    eq(r[1].system.id, "gold", "your pick")
    has(r[1].why[1], "You picked Making gold")
    r = PX.Rank(sys, { inInstance = true, instanceType = "party" })
    eq(r[1].system.id, "dungeons", "in a dungeon")
    r = PX.Rank(sys, { hardcore = true })
    eq(r[1].system.id, "safety", "Hardcore")
    r = PX.Rank(sys, {}, nil, function(id) return id == "story" and 1 or 0 end)
    eq(r[1].system.id, "story", "used most")
    r = PX.Rank(sys, { activities = { gold = true } }, function(id) return id ~= "gold" end)
    for _, x in ipairs(r) do assert(x.system.id ~= "gold", "a part that's off isn't ranked") end
end)

test("the home row: the next thing first, then as many tools as the experience level allows", function()
    Reset()
    local found
    for _, s in ipairs(E.Dashboard.homeSections) do if s.id == "productHome" then found = s end end
    assert(found, "registered")
    eq(found.order, 94, "order 94")
    local items = PX.HomeItems()
    eq(items[1].text, "Set AetherGuide up your way", "setup first while not done")
    PX:FinishSetup()
    PX:Activities().gold = true
    items = PX.HomeItems()
    eq(items[1].text, "Gold and market", "your pick")
    local title, lines = items[1].tip()
    eq(title, "Gold and market")
    has(table.concat(lines, " "), "You picked")
    E:SetSetting("stepReadingLevel", "beginner")
    assert(#PX.HomeItems() <= PX.HOME_CHIPS.beginner, "fewer for beginners")
    E:SetSetting("stepReadingLevel", "standard")
    E:SetSetting("stepContextHelp", false); E:SetSetting("stepMistakes", false); E:SetSetting("stepAboutYou", false)
end)

test("putting your activities first on the dashboard home keeps its own panels on top", function()
    Reset()
    PX:Activities().dungeons = true
    assert(PX:ArrangeHome())
    local list = AetherGuideCharDB.dashPanels
    eq(list[1].id, "now", "the home's own panels first")
    local at = {}
    for i, p in ipairs(list) do at[p.id] = i end
    assert(at.productHome < at.instanceMastery, "your tools, then your activities")
    assert(at.instanceMastery < at.goldOpportunities, "your activities before the rest")
    AetherGuideCharDB.dashPanels = nil
end)

---------------------------------------------------------------------------
-- 8248: suggested settings
---------------------------------------------------------------------------
test("every suggestion is a real setting with a value it accepts", function()
    for _, r in ipairs(PX.RECS) do
        local def = E:GetSettingDef(r.key)
        assert(def, r.id .. ": no setting " .. r.key)
        assert(E:SettingValueOK(def, r.value), r.id .. ": bad value")
        assert(r.why and type(r.when) == "function", r.id)
        if r.system then assert(PS:Get(r.system), r.id .. ": no part " .. r.system) end
    end
end)

test("suggestions fit you, say why, apply or skip, and leave parts that are off alone", function()
    Reset()
    eq(#PX:Recommendations(), 0, "nothing to suggest without picks at the usual level")
    E:SetSetting("stepReadingLevel", "beginner")
    E:SetSetting("stepContextHelp", false)
    local recs = PX:Recommendations()
    local byId = {}
    for _, x in ipairs(recs) do byId[x.rec.id] = x end
    assert(byId.beginnerHelp, "how-to help for a beginner")
    has(PX.RecText(byId.beginnerHelp), "turn on")
    PX:ApplyRec("beginnerHelp")
    eq(E:GetSetting("stepContextHelp"), true, "applied")
    for _, x in ipairs(PX:Recommendations()) do assert(x.rec.id ~= "beginnerHelp", "gone once applied") end
    E:SetSetting("stepReadingLevel", "standard")
    PX:Activities().gold = true
    E:SetSetting("wealthHistory", false)
    byId = {}
    for _, x in ipairs(PX:Recommendations()) do byId[x.rec.id] = x end
    assert(byId.goldWealth, "gold suggestions")
    has(PX.RecText(byId.goldWealth), "Keeps a record on this computer", "says it records")
    PX:SkipRec("goldWealth")
    for _, x in ipairs(PX:Recommendations()) do assert(x.rec.id ~= "goldWealth", "skipped stays skipped") end
    PS:Set("gold", false)
    for _, x in ipairs(PX:Recommendations()) do assert(x.rec.system ~= "gold", "not for a part that's off") end
    PS:Set("gold", true)
    E:SetSetting("priceConfidence", false)
    local n = PX:ApplyAllRecs()
    assert(n > 0, "apply all")
    eq(#PX:Recommendations(), 0, "nothing left")
    has(Slash("setup", "tips all"), "0 settings changed")
    E:SetSetting("stepContextHelp", false); E:SetSetting("stepMistakes", false); E:SetSetting("stepAboutYou", false)
end)

---------------------------------------------------------------------------
-- 8249: what changed
---------------------------------------------------------------------------
test("a new player has no update; someone who played an older version sees what changed", function()
    Reset()
    AetherGuideDB.firstRun = true
    PX:NoteVersion("8.2.0")
    eq(PX:HasNews(), false, "first install")
    AetherGuideDB.firstRun = nil
    AetherGuideDB.product = nil
    AetherGuideDB.seenNews = "6.0"
    PX:NoteVersion("8.2.0")
    eq(PS:Data().updatedFrom, "6.0", "from the last What's new seen")
    eq(PX:HasNews(), true)
    eq(PX:NextSteps()[2].id, "news", "next after the setup")
    PX:Activities().dungeons = true
    local list = PX:Changes("6.0")
    assert(#list > 0, "7.0's lines")
    for _, c in ipairs(list) do eq(c.version == "7.0" or c.version == "8.0" or c.version == "9.0" or c.version == "10.0" or c.version == "10.1" or c.version == "11.0", true, "only newer versions") end
    eq(list[1].mine, true, "your activities first")
    local inst
    for i, c in ipairs(list) do if c.word == "instance" then inst = i end end
    assert(inst and list[inst].system == "dungeons" and list[inst].mine, "the dungeons line, with a command to try")
    for i = 1, inst do eq(list[i].mine, true, "mine before the rest") end
    eq(list[#list].mine, false, "the rest after")
    PS:Set("dungeons", false)
    local rows, text = Page("pnew")
    has(text, "What changed since 6.0")
    local row = RowWith(rows, "/ag instance")
    has(row.tooltip, "turned off", "a part that's off offers to come back")
    eq(PX:HasNews(), false, "seen")
    row.onClick()
    eq(PS:IsOn("dungeons"), true, "turned on from there")
    -- a part added in a later version is new
    PS:Data().knownSystems.studio = nil
    PS:Data().lastVersion = "8.1.0"
    PX:NoteVersion("8.2.0")
    eq(PS:Data().newSystems.studio, true, "new part noticed")
    local _, t = Page("pnew")
    has(t, "New:")
    eq(#PX:Changes(E.PRODUCT_VERSION), 0, "nothing newer than now")
    AetherGuideDB.seenNews = nil
end)

test("the What's new window gets a button for what changed for you", function()
    local f = E.Welcome:ShowNews()
    if E.GlassWelcome and E.GlassWelcome:GlassOn() then
        -- Modern Glass: the What's new card (GlassWelcome.lua) has it as an action.
        local found = false
        for _, a in ipairs(E.GlassWelcome.last.actions) do if a.label == "What changed for you" then found = true end end
        assert(found, "action")
    else
        assert(f.pxButton, "button")
    end
    f:Hide()
end)

---------------------------------------------------------------------------
-- 8250: one place
---------------------------------------------------------------------------
test("Your AetherGuide: the next thing to do, and every part of the experience from one page", function()
    Reset()
    local steps = PX:NextSteps()
    eq(steps[1].id, "setup", "setup first")
    PX:FinishSetup()
    steps = PX:NextSteps()
    eq(steps[1].id, "tour", "then the tour")
    PS:Data().toured = { all = true }
    E:SetSetting("stepReadingLevel", "expert")
    for _, s in ipairs(PX:NextSteps()) do assert(s.id ~= "tour", "no tour offered to experts") end
    E:SetSetting("stepReadingLevel", "standard")
    local rows, text = Page("product")
    for _, part in ipairs({ "Your AetherGuide", "Parts of AetherGuide", "Experience: Intermediate", "Suggested settings",
        "Tour of your tools", "Help center", "Getting started", "What's new for you", "What you use" }) do
        has(text, part)
    end
    local _, tools = Page("product:tools")
    has(tools, "Turn everything on")
    local tr = Page("product:tools")
    RowWith(tr, "Rares, events and collections").onClick()
    eq(PS:IsOn("events"), false, "a click turns it off")
    local _, mode = Page("product:mode")
    has(mode, "Expert")
    has(Slash("setup", "on events"), "is on")
    eq(PS:IsOn("events"), true)
    has(Slash("setup", "off events"), "is off")
    has(Slash("setup", "tools all"), "Every part")
    has(Slash("setup", "off nowhere"), "Which part")
    has(Slash("setup", "usage on"), "counts which parts you use")
    eq(E:GetSetting("usageInsights"), true)
    has(Slash("setup", "usage clear"), "forgotten")
    Slash("setup", "usage off")
    has(Slash("setup", "bogus"), "/ag setup, or:")
    local KC = E.KnowledgeCenter
    eq(KC.TOOLS[1].id, "product", "a Knowledge Center tool")
    local any = false
    for _, r in ipairs(E:KnowledgeSearch("setup wizard", 10, { tool = true })) do if r.id == "product" then any = true end end
    eq(any, true, "found by searching")
    local home = {}
    for _, fn in ipairs(E.ActivityHomeRows) do fn(home, function() end) end
    assert(RowWith(home, "Your AetherGuide"), "on the activity center's home")
    eq(E.SlashHelp:Line("setup") ~= nil, true, "in /ag help")
end)

test("nothing errors after all that", function()
    eq(#UI.errors, 0, table.concat(UI.errors, "; "))
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
