-- 10.0 new-player experience in the Modern Glass look (10-201 to 10-206):
-- the start-here card, picking up where a character is, the tour, help for
-- each Glass page, Basic and Advanced settings and the What's new card.
-- Run from the repo root: lua5.1 tests/glass_newplayer_test.lua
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
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
local function has(text, part, what) if not tostring(text):find(part, 1, true) then error(("%s: %q not in %q"):format(what or "", part, tostring(text)), 2) end end
print("AetherGuide: new-player experience (Modern Glass)")

local faction, level, map = "Alliance", 14, 1436
function UnitFactionGroup() return faction end
function UnitLevel() return level end
C_Map.GetBestMapForUnit = function() return map end
local onQuest, done = {}, {}
C_QuestLog.IsOnQuest = function(q) return onQuest[q] == true end
C_QuestLog.IsQuestFlaggedCompleted = function(q) return done[q] == true end
AetherGuideDB = nil
UI.login()
UI.runTimers(10)

local C, GW, GH, GS, SA, W = E.ConceptA, E.GlassWelcome, E.GlassHelp, E.GlassSettings, E.StartAnywhere, E.Welcome
local function Press(b) b.scripts.OnClick(b) end
local function Fight(on)
    InCombatLockdown = function() return on end
    UI.fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
end

-- Two routes of the shapes the campaign has (the campaign and its
-- Hardcore-safe family), quest ids 9100.. and 9200.., in Westfall.
local function Route(id, category, base)
    local steps = {}
    for k = 1, 15 do
        local q = base + k
        steps[#steps + 1] = { action = "ACCEPT", questId = q, zoneMapId = 1436, x = 50, y = 50, minLevel = 12 + math.floor(k / 2) }
        steps[#steps + 1] = { action = "COMPLETE", questId = q, zoneMapId = 1436, x = 50, y = 50 }
        steps[#steps + 1] = { action = "TURNIN", questId = q, zoneMapId = 1436, x = 50, y = 50 }
    end
    assert(E:RegisterGuide({ id = id, title = id, shortTitle = id .. " short", category = category, faction = "Alliance",
        minLevel = 12, maxLevel = 20, steps = steps }))
end
Route("np_campaign_12_20", "Complete Campaign (12-60)", 9100)
Route("np_hardcore_12_20", "Hardcore-safe route (12-60)", 9200)
SA:InvalidateRank()

local function Reset()
    for k in pairs(onQuest) do onQuest[k] = nil end
    for k in pairs(done) do done[k] = nil end
    E.completedQuests = {}
    AetherGuideCharDB.guideProgress, AetherGuideCharDB.skippedSteps = {}, {}
    AetherGuideCharDB.activeGuideId, AetherGuideCharDB.stepIndex, AetherGuideCharDB.startOffer = nil, 1, nil
    faction, level, map = "Alliance", 14, 1436
    SA:InvalidateRank()
    GW:EndTour(); GW:Hide(); C:Hide()
    Fight(false)
end

test("loads without an error, the three files in the TOC", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(GW and GH and GS, "loaded")
    eq(GW:GlassOn(), true, "Modern Glass is the look")
end)

---------------------------------------------------------------------------
-- 10-202: start here
---------------------------------------------------------------------------
test("10-202 the first login shows the start-here card in the Glass look, not the classic welcome", function()
    Reset()
    AetherGuideDB.firstRun, AetherGuideDB.seenNews, AetherGuideDB.glassTourSeen = true, nil, nil
    W:Check()
    eq(GW:IsOpen(), true, "card")
    eq(GW.last.kind, "start", "start here")
    eq(#GW.last.rows, 3, "three choices")
    eq(GW.last.rows[1], "Level a new character"); eq(GW.last.rows[2], "Continue a character"); eq(GW.last.rows[3], "Hardcore")
    eq(AetherGuideDB.firstRun, nil, "once")
    eq(AetherGuideDB.seenNews, GW:NewsVersion(), "no What's new on top of it")
    assert(not (_G.AetherGuideWelcomeFrame and AetherGuideWelcomeFrame:IsShown()), "no classic window")
    -- closing it starts the tour once (10-201)
    GW:Hide()
    UI.runTimers(2)
    eq(GW:TourShown(), true, "the tour after it")
    eq(AetherGuideDB.glassTourSeen, true, "once per account")
    GW:EndTour()
end)

test("10-202 Hardcore picks the Hardcore-safe route and selects it keeping your place", function()
    Reset()
    AetherGuideCharDB.guideProgress.np_hardcore_12_20 = 7
    GW:ShowStartHere()
    GW:Choose("hardcore")
    eq(E:GetActiveGuide().id, "np_hardcore_12_20", "guide")
    eq(AetherGuideCharDB.stepIndex, 7, "your place kept")
    eq(GW:IsOpen(), false, "card closed")
    eq(C:IsShown(), true, "Today open")
    eq(C.tab, "home", "on Today")
end)

test("10-202 Level a new character picks the campaign family, not the Hardcore one", function()
    Reset()
    GW:ShowStartHere()
    GW:Choose("new")
    eq(E:GetActiveGuide().id, "np_campaign_12_20", "guide")
end)

test("10-202 nothing fits: says so and offers the Guides page; Continue shows the pick-up card", function()
    Reset()
    faction = "Horde"
    GW:ShowStartHere()
    eq(GW:Choose("hardcore"), false, "nothing chosen")
    eq(GW.last.kind, "none", "says so")
    eq(GW.last.actions[1].label, "Find a guide", "the Guides page")
    eq(E:GetActiveGuide(), nil, "nothing selected")
    faction = "Alliance"
    GW:ShowStartHere()
    GW:Choose("continue")
    eq(GW.last.kind, "pickup", "pick-up card")
end)

test("10-202 not in a fight: the card waits for the fight to end", function()
    Reset()
    Fight(true)
    eq(GW:ShowStartHere(), nil, "not now")
    eq(GW:IsOpen(), false, "hidden")
    Fight(false)
    eq(GW:IsOpen(), true, "after the fight")
    GW:Hide()
end)

---------------------------------------------------------------------------
-- 10-203: pick up where you are
---------------------------------------------------------------------------
test("10-203 from level, zone, log and history: start at step N of the chapter, with why; nothing moves by itself", function()
    Reset()
    level = 16
    for k = 1, 6 do done[9100 + k] = true; E.completedQuests[9100 + k] = true end
    onQuest[9107], onQuest[9108] = true, true
    SA:InvalidateRank()
    local best = SA:Rank()[1]
    eq(best.guide.id, "np_campaign_12_20", "the route the quests are from")
    GW:ShowPickup()
    has(GW.last.title, ("Start at step %d of np_campaign_12_20 short"):format(best.idx), "title")
    local why = table.concat(GW.last.lines, " | ")
    has(why, "You're level 16", "level")
    has(why, "2 of your quests", "quests in the log")
    has(why, "6 quests already done", "quests done")
    has(why, "you're in the zone", "zone")
    eq(E:GetActiveGuide(), nil, "nothing selected until you click")
    eq(GW.last.actions[1].label, "Start there", "the click")
    GW:StartAt(GW.view and GW.view.place or best)
    eq(E:GetActiveGuide().id, "np_campaign_12_20", "selected")
    eq(AetherGuideCharDB.stepIndex, best.idx, "at that step")
end)

test("10-203 Not now asks again later, as the route notice does; already there says so", function()
    Reset()
    GW:ShowPickup()
    local s = GW.view.place
    GW:NotNow(s)
    eq(AetherGuideCharDB.startOffer.guide, s.guide.id, "remembered")
    eq(GW:IsOpen(), false, "closed")
    SA:Apply(s)
    GW:ShowPickup()
    has(GW.last.title, "You're in the right place", "already there")
    GW:Hide()
end)

test("10-203 /ag start and the empty Today offer the pick-up card", function()
    Reset()
    SlashCmdList["AETHERGUIDE"]("start")
    eq(GW:IsOpen(), true, "card")
    eq(GW.last.kind, "pickup", "pick-up")
    GW:Hide()
    local cards = C:GlassToday(nil)
    local found
    for _, a in ipairs(cards[2].actions) do if a.label == "Pick up where you are" then found = a end end
    assert(found, "on Today without a guide")
end)

---------------------------------------------------------------------------
-- 10-201: the tour
---------------------------------------------------------------------------
test("10-201 three pointers: Today's Continue guide, the tracker's Next, the Guides tab", function()
    Reset()
    E:SelectGuide("np_campaign_12_20")
    AetherGuideDB.glassTourSeen = true
    eq(GW:StartTour(false), nil, "once per account")
    GW:StartTour(true)
    eq(GW.tourLast.stop, "continue", "first")
    eq(C:IsShown(), true, "Today open")
    eq(GW.tourLast.target.label:GetText(), "Continue guide", "points at Continue guide")
    eq(GW.tourLast.ring, true, "ring round it")
    GW:ShowStop(2)
    eq(GW.tourLast.stop, "next", "second")
    eq(GW.tourLast.target, C.glassTrackerButtons[#C.glassTrackerButtons].button, "the tracker's Next")
    eq(C:IsShown(), false, "the dashboard out of the way")
    GW:ShowStop(3)
    eq(GW.tourLast.stop, "guides", "third")
    eq(GW.tourLast.target, C.frame.tabs.guides, "the Guides tab")
    eq(GW.tourLast.where, "below", "under it")
    GW:ShowStop(4)
    eq(GW:TourShown(), false, "done")
    eq(GW.tourFinished, true, "finished")
end)

test("10-201 skippable, and never in a fight: paused by a fight, back where it was after", function()
    Reset()
    GW:StartTour(true)
    GW:EndTour(false)
    eq(GW:TourShown(), false, "skipped")
    Fight(true)
    eq(GW:StartTour(true), nil, "not in a fight")
    eq(GW:TourShown(), false, "nothing shown")
    Fight(false)
    eq(GW:TourShown(), true, "after the fight")
    GW:ShowStop(2)
    Fight(true)
    eq(GW:TourShown(), false, "steps aside in a fight")
    Fight(false)
    eq(GW:TourShown(), true, "back")
    eq(GW.tourLast.at, 2, "where it was")
    GW:EndTour()
end)

test("10-201 /ag tour shows it again (and the older tours keep their words)", function()
    Reset()
    SlashCmdList["AETHERGUIDE"]("tour")
    eq(GW:TourShown(), true, "Glass tour")
    GW:EndTour()
end)

---------------------------------------------------------------------------
-- 10-204: help pages
---------------------------------------------------------------------------
test("10-204 a ? on each Glass page opens its help in the Glass look", function()
    Reset()
    C:Show(); C:SetTab("home")
    assert(C.frame.help and C.frame.help:IsShown(), "the header's ?")
    Press(C.frame.help)
    eq(C.embedded, "@help:today", "Today's help")
    local card = C.glassLayout.cards[1]
    eq(card.title, "Today", "title")
    assert(card.rows >= 5, "a line for each part")
    C:SetTab("guides"); Press(C.frame.help)
    eq(C.embedded, "@help:guides", "Guides' help")
    C:SetTab("tools"); Press(C.frame.help)
    eq(C.embedded, "@help:tools", "Tools' help")
    C:Hide()
    local tracker = C.glassTrackerButtons[1].button:GetParent()
    assert(tracker.help, "the tracker's ?")
    Press(tracker.help)
    eq(C.embedded, "@help:tracker", "tracker help")
    eq(C:IsShown(), true, "in the dashboard")
    C:Hide()
    C:GlassTrackerMenu(true)
    local rows = table.concat(C.glassTrackerMenuRows, "|")
    has(rows, "Help", "the menu's Help")
    GH:Open("trackermenu")
    eq(C.embedded, "@help:trackermenu", "menu help")
    eq(C.glassMenu:IsShown(), false, "menu closed")
    C:Hide()
end)

test("10-204 every help page has its words in all ten languages, and the tour from it", function()
    local PH = E.ProductHelp
    eq(#PH.GLASS, 5, "five pages")
    for _, p in ipairs(PH.GLASS) do
        local words = { p.about }
        for _, l in ipairs(p.lines) do words[#words + 1] = l end
        for _, w in ipairs(words) do
            for loc, t in pairs(E.locales) do
                assert(t[w], ("%s: %q missing"):format(loc, w))
            end
        end
    end
    local cards = GH.Cards("today")
    local tour
    for _, a in ipairs(cards[1].actions) do if a.label == "Show the tour again" then tour = a end end
    assert(tour, "re-openable from Help")
    tour.run()
    eq(GW:TourShown(), true, "tour")
    GW:EndTour(); C:Hide()
end)

test("10-204 the help never opens in a fight", function()
    Reset()
    Fight(true)
    eq(GH:Open("today"), false, "not in a fight")
    Fight(false)
end)

---------------------------------------------------------------------------
-- 10-205: Basic and Advanced
---------------------------------------------------------------------------
test("10-205 settings: Basic (about a dozen) first, then Advanced by section", function()
    Reset()
    E:ShowSettingsSection()
    eq(C.embedded, GS.HOME, "the Glass settings")
    local cards = C.glassLayout.cards
    eq(cards[1].title, "Basic", "Basic first")
    eq(cards[2].title, "Advanced", "then Advanced")
    local basic = GS.Basic()
    assert(#basic >= 10 and #basic <= 14, "about twelve: " .. #basic)
    -- every row is in exactly one of Basic or an Advanced section
    local all = GS.AllRows()
    local n = #basic
    for _, sec in ipairs(E.SETTING_SECTIONS) do n = n + #GS.Advanced(sec.id) end
    eq(n, #all, "every setting once")
    C:Hide()
end)

test("10-205 one search over both: Basic matches first, Advanced after", function()
    Reset()
    local found = GS.Search("arrow")
    assert(#found.basic >= 2, "Basic: Show the arrow, Arrow above the tracker")
    assert(#found.advanced >= 3, "Advanced: the other arrow settings")
    for _, r in ipairs(found.basic) do eq(GS.IsBasic(r), true, r.id) end
    GS:OpenHome()
    C.INPUT_PAGES[GS.HOME].submit("arrow")
    local cards = C.glassLayout.cards
    eq(cards[1].title, "Basic", "Basic results first")
    eq(cards[2].title, "Advanced", "then Advanced")
    C.INPUT_PAGES[GS.HOME].submit("zzqqxx")
    has(C.glassLayout.cards[1].title, "Settings", "nothing matches")
    GS.query = nil
    C:Hide()
end)

test("10-205 a click changes the setting through its own row; a section opens its Advanced page", function()
    Reset()
    local row
    for _, r in ipairs(GS.Basic()) do if r.id == "setting:arrowShown" then row = r end end
    assert(row, "Show the arrow is Basic")
    local before = E:GetSetting("arrowShown")
    GS.Click(row)
    eq(E:GetSetting("arrowShown"), not before, "changed")
    GS.Click(row)
    eq(E:GetSetting("arrowShown"), before, "back")
    E:ShowSettingsSection("map")
    eq(C.embedded, "@settingsadv/map", "the section's Advanced page")
    local text = {}
    for _, l in ipairs(GS.SectionCards("map")[1].lines) do text[#text + 1] = type(l) == "table" and l.label or l end
    text = table.concat(text, "|")
    assert(not text:find("Show the arrow:", 1, true), "Basic rows aren't repeated")
    C:Hide()
end)

---------------------------------------------------------------------------
-- 10-206: What's new
---------------------------------------------------------------------------
test("10-206 What's new: once after an update, the release's highlights from Changes.lua, in the Glass look", function()
    Reset()
    AetherGuideDB.firstRun, AetherGuideDB.seenNews = nil, "8.0"
    W:Check()
    eq(GW:IsOpen(), true, "card")
    eq(GW.last.kind, "news", "What's new")
    local entry = E.Changes.VERSIONS[1]
    has(GW.last.title, entry[1], "the release")
    eq(#GW.last.lines, math.min(GW.HIGHLIGHTS, #entry[2]), "its highlights")
    eq(GW.last.lines[1], entry[2][1], "from Changes.lua")
    eq(AetherGuideDB.seenNews, entry[1], "version-keyed")
    eq(type(AetherGuideDB.seenNews), "string", "one string, bounded")
    GW:Hide()
    W:Check()
    eq(GW:IsOpen(), false, "only once")
end)

test("the new saved key has a HistoryBounds rule", function()
    local HB = E.HistoryBounds
    eq(HB.EXEMPT.glassTourSeen, "state", "one flag")
    local src = io.open("HistoryBounds.lua"):read("*a")
    assert(src:find("glassTourSeen", 1, true), "glassTourSeen in HistoryBounds.lua")
end)

test("no Lua errors", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
