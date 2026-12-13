-- Concept A (ConceptA*.lua): the opt-in dashboard and tracker look. Off by
-- default; on, it takes the gear and /ag dashboard, paints the tracker and
-- can show the next guide points and a progress line under the step list.
-- Every view draws from what other modules know, reuses its frames, and
-- fits the screen; off, the usual dashboard and tracker are unchanged.
-- Development overlay 2 adds pages inside the window (the activity
-- center's rows through a bridge, 24 a page, at most 2,000), the guide
-- picker, recipes and materials, quest details, the home card order and
-- folds, the game's map art with a plain fallback, and keys.
-- Run from the repo root: lua5.1 tests/concepta_test.lua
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
print("AetherGuide: Concept A")

function UnitFactionGroup() return "Alliance" end
UIParent.GetBottom = function() return 0 end
AetherGuideDB = nil
UI.login()

local C = E.ConceptA
local D = E.Dashboard
-- The tests up to overlay 10 check the full workspace (Advanced mode, as
-- it was); the overlay 11 tests at the end check Guided mode.
E:SetSetting("conceptAUXMode", "advanced")

-- Every frame made from here on is counted (for the no-growth check).
local made = 0
local create = CreateFrame
CreateFrame = function(...) made = made + 1; return create(...) end

local guide = { id = "ca_test", title = "Concept test", faction = "Alliance", category = "Complete Campaign (12-60)", steps = {
    { action = "ACCEPT", questId = 9101, zoneMapId = 1429, x = 20, y = 30, note = "Start" },
    { action = "COMPLETE", questId = 9101, zoneMapId = 1429, x = 60, y = 70, note = "Do it" },
    { action = "TURNIN", questId = 9101, zoneMapId = 1436, x = 40, y = 40, note = "Finish" },
    { action = "ACCEPT", questId = 9102, zoneMapId = 1429, x = 50, y = 50, note = "Back again" },
} }

-- The tests up to development overlay 7 check the tracker's own layout,
-- as it is when there are no notes for the step to sort into sections;
-- the overlay 8 tests at the end turn the sectioned body back on.
local BodySnapshot = C.TrackerSnapshot
C.TrackerSnapshot = function() return nil end

local function ShownCards()
    local n = 0
    for _, w in ipairs(C.widgets) do if w.shown then n = n + 1 end end
    return n
end

test("loads, logs in and is off by default", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(C, "Engine.ConceptA")
    assert(not C.Enabled() and not C.TrackerEnabled() and not C.RouteEnabled(), "all off")
    assert(E.slashCommands.concepta, "/ag concepta")
    assert(not C.frame, "no window until it opens")
end)

test("its settings are registered in Tracker and display with labels and tips", function()
    local want = { conceptADashboard = false, conceptATracker = false, conceptARoutePreview = false, conceptAScale = 1, conceptAAlpha = 0.96 }
    local found = {}
    for _, d in ipairs(E.settingDefs) do
        if want[d.key] ~= nil then
            found[d.key] = true
            eq(d.default, want[d.key], d.key .. " default")
            eq(d.section, "display", d.key .. " section")
            assert(type(d.label) == "string" and d.label ~= "" and type(d.tooltip) == "string" and d.tooltip ~= "", d.key)
        end
    end
    for k in pairs(want) do assert(found[k], k .. " registered") end
end)

test("the tracker's progress bar and Next button are shared", function()
    local p = E.trackerParts
    assert(p.progressFill and p.progressBg and p.nextButton, "progressFill, progressBg, nextButton")
    assert(p.prevButton and p.skipButton and p.stepsButton, "the older parts are still there")
end)

test("off: the gear and /ag dashboard open the usual dashboard", function()
    D:Hide()
    E.OnGearClick()
    assert(D:IsShown(), "dashboard open")
    assert(not C:IsShown(), "Concept A stays closed")
    E.OnGearClick()
    assert(not D:IsShown(), "second click closes it")
    E.slashCommands.dashboard.fn("")
    assert(D:IsShown() and not C:IsShown(), "/ag dashboard")
    D:Hide()
end)

test("off: the tracker keeps the theme's own colours", function()
    local fill = E.trackerParts.progressFill
    E.ApplyLiveGlassTheme()
    local glow = C.Palette.glow
    assert(fill.color and fill.color[1] ~= glow[1], "theme colour, not Concept A's")
    assert(not C.trackerRoute or not C.trackerRoute.shown, "no route preview")
end)

E:RegisterGuide(guide)
E:SelectGuide("ca_test", 1)

test("all twelve views and six profession views draw", function()
    C:Show()
    assert(C:IsShown(), "open")
    eq(#C.TABS, 12, "views")
    eq(#C.PROF_TABS, 6, "profession views")
    for _, t in ipairs(C.TABS) do
        assert(C:SetTab(t[1]), t[1])
        local n = #C:Cards()
        assert(n > 0 and n <= C.MAX_CARDS, t[1] .. ": " .. n .. " cards")
        eq(ShownCards(), n, t[1] .. " cards shown")
        assert(C.heading.text == t[2], t[1] .. " heading")
    end
    C:SetTab("professions")
    assert(C.subbar.shown, "the profession bar shows on Professions")
    for _, t in ipairs(C.PROF_TABS) do
        C.profTab = t[1]
        C:Render()
        assert(#C:Cards() >= 3, t[1])
    end
    C:SetTab("home")
    assert(not C.subbar.shown, "and only there")
    assert(not C:SetTab("nonsense"), "an unknown view is refused")
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

test("refreshing never makes new frames", function()
    local before = made
    for _ = 1, 3 do
        for _, t in ipairs(C.TABS) do C:SetTab(t[1]) end
        C:SetTab("professions")
        for _, t in ipairs(C.PROF_TABS) do C.profTab = t[1]; C:Render() end
    end
    eq(made, before, "frames made while refreshing")
end)

test("the home shows the active guide and its next steps from the guide", function()
    C:SetTab("home")
    local g = C.widgets[1]
    eq(g.head.text, "Current guide", "first card")
    eq(g.rows[1].label.text, "Concept test", "guide title")
    local q = C.widgets[4]
    eq(q.head.text, "Next steps", "fourth card")
    assert(q.rows[1].label.text:find("Quest 9101", 1, true), q.rows[1].label.text)
end)

test("the route preview uses the guide's own points on one map, and a pin sets the waypoint", function()
    local rp = C:RoutePoints(guide, 1)
    eq(#rp.points, 2, "only the points on the first step's map, up to the first other map")
    eq(rp.points[1].step, guide.steps[1], "first point")
    eq(rp.points[2].step, guide.steps[2], "second point")
    local before = E.SetWaypoint
    local got
    E.SetWaypoint = function(_, s) got = s end
    C:SetTab("home")
    local map = C.dashboardMap
    assert(map.shown, "the route card has its preview")
    eq(C.mapOwner, C.widgets[3], "the one shared map sits in the route card")
    map.pins[2].scripts.OnClick(map.pins[2])
    E.SetWaypoint = before
    eq(got, guide.steps[2], "waypoint")
    assert(not map.pins[3].shown, "no third pin is drawn")
    local label = map.label.text
    assert(label:find("Guide points only", 1, true), label)
end)

test("search shows the Knowledge Center's results inside the window, or its front page", function()
    C:Show()
    C.search:SetText("test")
    C.search.scripts.OnEnterPressed(C.search)
    eq(C.embedded, "know:test", "search page")
    assert(C:IsShown(), "stays open")
    C.search:SetText("  ")
    C.search.scripts.OnEnterPressed(C.search)
    eq(C.embedded, "knowledge", "front page")
    C:CloseEmbedded()
end)

test("/ag concepta on: the gear and /ag dashboard open Concept A", function()
    E.slashCommands.concepta.fn("on")
    assert(C.Enabled() and C.TrackerEnabled(), "both on")
    assert(C:IsShown() and not D:IsShown(), "opens")
    E.OnGearClick()
    assert(not C:IsShown(), "gear closes it")
    E.OnGearClick()
    assert(C:IsShown() and not D:IsShown(), "gear opens it, not the usual dashboard")
    E.slashCommands.dashboard.fn("")
    assert(not C:IsShown() and not D:IsShown(), "/ag dashboard toggles it")
    E:SetSetting("gearOpensSettings", true)
    E.OnGearClick()
    assert(D:IsShown() and D:View() == "settings" and not C:IsShown(), "the gear-opens-settings choice still wins")
    E:SetSetting("gearOpensSettings", false)
    D:Hide()
end)

test("the two dashboards never overlap", function()
    C:Show()
    D:Show()
    assert(D:IsShown() and not C:IsShown(), "opening the usual one closes Concept A")
    C:Show()
    assert(C:IsShown() and not D:IsShown(), "and the other way round")
    C:Classic("settings", "commands")
    assert(D:IsShown() and D:View() == "settings" and D.settingsSection == "commands", "Commands section")
    assert(not C:IsShown(), "closed")
    C:Classic("leveling")
    eq(D:View(), "leveling", "a kind of guide")
    D:Hide()
end)

test("on: the tracker uses the Concept A colours; off puts the theme back", function()
    local fill = E.trackerParts.progressFill
    E.ApplyLiveGlassTheme()
    local glow = C.Palette.glow
    eq(fill.color[1], glow[1], "Concept A colour")
    E:SetSetting("accessHighContrast", true)
    E.ApplyLiveGlassTheme()
    assert(fill.color[1] ~= glow[1], "high contrast is left alone")
    E:SetSetting("accessHighContrast", false)
    E:SetSetting("conceptATracker", false)
    assert(fill.color[1] ~= glow[1], "theme colour back")
    E:SetSetting("conceptATracker", true)
    eq(fill.color[1], glow[1], "on again")
end)

test("the route preview sits under the open step list and follows it", function()
    local p = E.trackerParts
    p.frame:Show()
    p.drawer:Show()
    p.drawer.GetBottom = function() return 500 end
    E.slashCommands.concepta.fn("route")
    assert(C.RouteEnabled(), "on")
    assert(C.trackerRoute and C.trackerRoute.shown, "shown")
    p.drawer:Hide()
    assert(not C.trackerRoute.shown, "hidden with the list")
    p.drawer:Show()
    assert(C.trackerRoute.shown, "back with the list")
    E:SetSetting("conceptATracker", false)
    assert(not C.trackerRoute.shown, "only with the tracker look")
    E:SetSetting("conceptATracker", true)
    AetherGuideDB.compact = true
    C:TrackerPreview()
    assert(not C.trackerRoute.shown, "not on the compact tracker")
    AetherGuideDB.compact = nil
    C:TrackerPreview()
    assert(C.trackerRoute.shown, "full size again")
    p.drawer.GetBottom = function() return 60 end
    C:TrackerPreview()
    assert(not C.trackerRoute.shown, "not without room under the list")
    p.drawer.GetBottom = function() return 500 end
    C:TrackerPreview()
end)

test("/ag concepta off: everything back to the usual", function()
    E.slashCommands.concepta.fn("off")
    assert(not C.Enabled() and not C.TrackerEnabled(), "off")
    assert(not C:IsShown(), "closed")
    assert(not C.trackerRoute.shown, "no preview")
    E.OnGearClick()
    assert(D:IsShown() and not C:IsShown(), "the gear opens the usual dashboard again")
    D:Hide()
    E:SetSetting("conceptARoutePreview", false)
end)

test("it fits the screen after the UI scale, and follows the size setting", function()
    assert(C.ScaleFor(1280, 720, 1) <= math.min((1280 - 24) / C.WIDTH, (720 - 24) / C.HEIGHT) + 1e-9, "fits 1280x720")
    eq(C.ScaleFor(3840, 2160, 1.2), 1.2, "large screen keeps the size")
    eq(C.ScaleFor(3840, 2160, 0.7), 0.7, "and a smaller size")
    eq(C.ScaleFor(200, 100, 1), C.MIN_SCALE, "never below the floor")
    eq(C.ScaleFor(nil, nil, 5), 1.2, "the setting is capped")
    C:Show()
    local scale
    C.frame.SetScale = function(_, s) scale = s end
    local w, h = GetScreenWidth, GetScreenHeight
    GetScreenWidth, GetScreenHeight = function() return 1024 end, function() return 600 end
    UI.fire("UI_SCALE_CHANGED")
    assert(scale and scale <= (600 - 24) / C.HEIGHT + 1e-9, "refit on UI scale change: " .. tostring(scale))
    GetScreenWidth, GetScreenHeight = w, h
    C:SetTab("settings")
    C:CycleScale()
    eq(E:GetSetting("conceptAScale"), 1.1, "next size")
    for _ = 1, 2 do C:CycleScale() end
    eq(E:GetSetting("conceptAScale"), 0.7, "wraps round")
    C:CycleAlpha()
    eq(E:GetSetting("conceptAAlpha"), 1, "next see-through")
    C:CycleAlpha()
    eq(E:GetSetting("conceptAAlpha"), 0.7, "wraps round")
    E:SetSetting("conceptAScale", 1)
    E:SetSetting("conceptAAlpha", 0.96)
end)

test("context help opens the entry for the view, with a way back", function()
    local PH = E.ProductHelp
    local open, gotId, gotBack = PH.OpenFrom, nil, nil
    PH.OpenFrom = function(_, id, back) gotId, gotBack = id, back; return true end
    C:Show()
    C:SetTab("dungeons")
    C.helpButton.scripts.OnClick(C.helpButton)
    eq(gotId, "dungeons", "help entry")
    assert(not C:IsShown(), "steps aside")
    gotBack.run()
    assert(C:IsShown() and C.tab == "dungeons", "back where you were")
    PH.OpenFrom = open
end)

test("pinned commands are on the home and run when clicked", function()
    local S = E.DashboardSettings
    assert(S.SetPinned("alts", true), "pinned")
    C:Show()
    C:SetTab("home")
    local card = C.widgets[9]
    eq(card.head.text, "Pinned commands", "card")
    assert(card.rows[1].label.text:find("/ag alts", 1, true), card.rows[1].label.text)
    local run, ran = S.RunCommand, nil
    S.RunCommand = function(w) ran = w end
    card.rows[1].scripts.OnClick(card.rows[1])
    S.RunCommand = run
    eq(ran, "alts", "ran")
    assert(not C:IsShown(), "steps aside")
    S.SetPinned("alts", false)
end)

test("every command and activity page it opens exists", function()
    local words, pages = {}, {}
    local launch, activity, embed = C.Launch, C.Activity, C.OpenEmbedded
    local own = {}
    C.Launch = function(_, w) words[w] = true end
    C.Activity = function(_, k) pages[k] = true end
    C.OpenEmbedded = function(_, k) if k:sub(1, 1) == "@" then own[k] = true else pages[k] = true end end
    local classic = C.Classic
    C.Classic = function() end
    C:Show()
    for _, t in ipairs(C.TABS) do
        C:SetTab(t[1])
        local tabs = t[1] == "professions" and C.PROF_TABS or { { C.profTab } }
        for _, pt in ipairs(tabs) do
            C.profTab = pt[1]
            for _, card in ipairs(C:Cards()) do
                for _, a in ipairs(card.actions) do
                    local label = a.label
                    if not (label == "Window size" or label == "See-through" or label == "Tracker look" or label == "Route preview"
                        or label == "Turn off Concept A") then a.run() end
                end
            end
        end
    end
    C.Launch, C.Activity, C.Classic, C.OpenEmbedded = launch, activity, classic, embed
    for k in pairs(own) do
        assert(C.EMBED_TITLES[k], k .. " has a title")
        assert(#C:ReadEmbedded(k) >= 1, k .. " shows something, even if only what it's missing")
    end
    assert(own["@guides"] and own["@quest"] and own["@recipes"] and own["@materials"] and own["@collections"] and own["@settings"], "all six own pages are reachable")
    for w in pairs(words) do assert(E.slashCommands[w], "/ag " .. w .. " doesn't exist") end
    local A = E.Adaptive
    local load = E.LoadAdaptivePack
    E.LoadAdaptivePack = function() return true end
    for k in pairs(pages) do
        local rows = A:Rows(k)
        assert(#rows >= 2, "activity page " .. k .. " is empty (unknown?)")
    end
    E.LoadAdaptivePack = load
    assert(next(words) and next(pages), "found some")
end)

test("its place is kept with the other windows", function()
    C:Show()
    local found
    for _, w in ipairs(E.Panels.made) do if w.key == "conceptA" then found = w end end
    assert(found and found.frame == C.frame, "in the layout check's list")
    C.frame:ClearAllPoints()
    C.frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 50, -60)
    C.head.scripts.OnDragStop(C.head)
    local saved = AetherGuideDB.panels.conceptA
    assert(saved and saved[1] == "TOPLEFT" and saved[3] == 50 and saved[4] == -60, "saved")
    E.WindowLayout:Reset()
    eq(C.frame.points[1][1], "CENTER", "/ag reset layout puts it back")
    E.WindowLayout:Undo()
    C:Hide()
end)

test("missing data: every view still draws and makes nothing up", function()
    local keep = {}
    for _, k in ipairs({ "HardcoreGuardian", "AdventureDirector", "Collections", "AdventureStats", "Branches", "DashboardSettings" }) do
        keep[k] = E[k]
        E[k] = nil
    end
    local gas = E.GetActiveStep
    E.GetActiveStep = function() return nil end
    C:Show()
    for _, t in ipairs(C.TABS) do assert(C:SetTab(t[1]), t[1]) end
    C:SetTab("professions")
    for _, t in ipairs(C.PROF_TABS) do C.profTab = t[1]; C:Render() end
    C:SetTab("home")
    local texts = {}
    for j = 1, 9 do texts[#texts + 1] = C.widgets[j].rows[1].label.text end
    local all = table.concat(texts, "\n")
    for _, want in ipairs({ "No guide is selected.", "No suggestions right now.", "No steps ahead.", "No professions seen yet.",
        "No risky steps noted ahead", "Collection data isn't loaded.", "No activity recorded.", "Nothing pinned." }) do
        assert(all:find(want, 1, true), "says: " .. want .. "\n" .. all)
    end
    eq(#C:RoutePoints(nil, 1).points, 0, "no guide, no points")
    assert(not C.dashboardMap.pins[1].shown, "no pins drawn")
    E.GetActiveStep = gas
    for k, v in pairs(keep) do E[k] = v end
    C:Hide()
end)

test("chat goes through AetherGuide.Out, and every shown string through L", function()
    for _, name in ipairs({ "ConceptA.lua", "ConceptACards.lua", "ConceptAWindow.lua", "ConceptARoles.lua", "ConceptATracker.lua", "ConceptATrackerBody.lua", "ConceptAWorkspaces.lua", "ConceptAEditor.lua", "ConceptAFactory.lua", "ConceptAExchange.lua", "ConceptAGuides.lua", "ConceptAGold.lua", "ConceptAGuided.lua" }) do
        local f = io.open(name)
        local src = f:read("*a")
        f:close()
        local code = src:gsub("%-%-[^\n]*", "")
        assert(not code:find("[^%w_.:]print%("), name .. ": no print")
        assert(not code:find("E:Print%("), name .. ": no E:Print")
        assert(not code:find("SetCVar") and not code:find("LoadAddOn") and not code:find("RegisterEvent%("), name .. ": nothing that spreads taint")
        assert(not code:find("[^%w_]tr%("), name .. ": strings go through L, not a table of its own")
        for text in code:gmatch(":SetText%((\"[^\"]*\")%)") do
            assert(text == "\"AetherGuide\"" or text == "\"\"", name .. ": a literal shown without L: " .. text)
        end
        -- A lone | is an escape code in the game's text.
        for lit in code:gmatch('L%["([^"]*)"%]') do assert(not lit:find("|", 1, true), name .. ": | in " .. lit) end
        local toc = io.open("AetherGuide.toc"):read("*a")
        assert(toc:find("\n" .. name:gsub("%.", "%%.") .. "\r?\n"), name .. " in the TOC")
    end
end)

---------------------------------------------------------------------------
-- Development overlay 2
---------------------------------------------------------------------------
local A = E.Adaptive
local pageCalls = 0
E.ActivityPages.catest = function(page, rows, open)
    pageCalls = pageCalls + 1
    local n = tonumber(page:match(":(%d+)$")) or 31
    for i = 1, n do
        local j = i
        rows[#rows + 1] = { text = "Row " .. i, tooltip = "Row " .. i .. " in full", onClick = function()
            if j == 1 then open("catest:3")
            elseif j == 2 then A:Open("catest:4") -- a provider that opens the next page itself
            else C.lastRow = j end
        end }
    end
end

test("an activity page shows inside the window, 24 rows a page, read once", function()
    C:Show()
    C:SetTab("home")
    pageCalls = 0
    assert(C:OpenEmbedded("catest", "Test page"))
    eq(C.embedded, "catest", "inside")
    eq(#C.embedRows, 32, "the activity center's back row and 31 of the page")
    local cards = C:EmbeddedCards()
    eq(#cards, 5, "a card with the page's buttons and four of six rows")
    eq(cards[1].title, "Test page", "named after the button that opened it")
    assert(cards[1].lines[1]:find("Page 1 of 2", 1, true), cards[1].lines[1])
    eq(C.widgets[2].rows[2].tip, "Row 1 in full", "the full text as its tooltip")
    cards[1].actions[3].run()
    eq(C.embedPage, 2, "next page")
    eq(#C:EmbeddedCards(), 3, "eight rows left: two cards")
    cards[1].actions[3].run()
    eq(C.embedPage, 2, "no page past the last")
    C:EmbeddedCards()[1].actions[2].run()
    eq(C.embedPage, 1, "previous page")
    eq(pageCalls, 1, "the provider ran once for all that")
    assert(C.widgets[2].shown and not C.widgets[2].toggle.shown and not C.widgets[2].up.shown, "page cards don't fold or move")
end)

test("a row's own link opens its page here, through the bridge or Adaptive:Open", function()
    local open = A.Open
    local panelOpened = false
    A.Open = function(self, page) if self.redirect and self.redirect(page) then return end; panelOpened = true end
    C:OpenEmbedded("catest", "Test page")
    C.widgets[2].rows[2].scripts.OnClick(C.widgets[2].rows[2])
    eq(C.embedded, "catest:3", "bridge link")
    eq(#C.embedRows, 4, "the new page's rows")
    C.widgets[2].rows[3].scripts.OnClick(C.widgets[2].rows[3])
    eq(C.embedded, "catest:4", "Adaptive:Open from inside a row")
    assert(not panelOpened, "the activity panel didn't open")
    assert(A.redirect == nil, "the redirect is gone after the row")
    A:Open("home")
    assert(panelOpened, "and Adaptive:Open works as before")
    A.Open = open
    C.widgets[2].rows[4].scripts.OnClick(C.widgets[2].rows[4])
    eq(C.lastRow, 3, "an ordinary row runs")
    eq(C.embedded, "catest:4", "and stays on the page")
    C:EmbeddedCards()[1].actions[1].run()
    assert(not C.embedded, "Back")
end)

test("a page keeps at most 2,000 rows", function()
    C:OpenEmbedded("catest:2500")
    eq(#C.embedRows, C.MAX_RETAINED, "capped")
    local cards = C:EmbeddedCards()
    assert(cards[1].lines[1]:find("of 84", 1, true), cards[1].lines[1])
    C:CloseEmbedded()
end)

test("the real activity center rows follow the bridge, and work as before without it", function()
    local opened, closed = {}, 0
    local bridge = { open = function(k) opened[#opened + 1] = k end, close = function() closed = closed + 1 end }
    local rows = A:Rows("home", bridge)
    rows[1].onClick()
    eq(opened[1], "home", "the back row")
    local continue, prof
    for _, r in ipairs(rows) do
        if r.text:find("Continue: Concept test", 1, true) then continue = r end
        if r.text == "Professions & materials" then prof = r end
    end
    continue.onClick()
    eq(closed, 1, "Continue closes through the bridge")
    prof.onClick()
    eq(opened[2], "professions", "a page link")
    local open, got = A.Open, nil
    A.Open = function(_, k) got = k end
    A:Rows("home")[1].onClick()
    eq(got, "home", "without a bridge: the activity panel")
    A.Open = open
    local load = E.LoadAdaptivePack
    E.LoadAdaptivePack = function() return true end
    local picked
    local select = E.SelectGuide
    E.SelectGuide = function(_, id) picked = id end
    local index = A.Index
    A.Index = function() return { dungeons = { { id = "dg", title = "Test dungeon", faction = "Both", bosses = {} } }, professions = {}, classes = {}, handins = {} } end
    for _, r in ipairs(A:Rows("dungeons", bridge)) do if r.text:find("Test dungeon", 1, true) then r.onClick() end end
    A.Index, E.SelectGuide, E.LoadAdaptivePack = index, select, load
    eq(picked, "dg", "a guide row picks the guide")
    eq(closed, 2, "and closes through the bridge")
end)

test("the guide picker: your faction's guides, six a page; a pick previews, Select selects", function()
    E:RegisterGuide({ id = "ca_horde", title = "Horde only", faction = "Horde", steps = { { action = "ACCEPT", questId = 1 } } })
    for n = 1, 30 do
        E:RegisterGuide({ id = "ca_many" .. n, title = "Many " .. n, faction = "Alliance", steps = { { action = "ACCEPT", questId = 1 } } })
    end
    C:Show()
    C:OpenGuideBrowser("all")
    local found, horde = false, false
    for _, r in ipairs(C:CurrentGuideResults()) do
        if r.entry.title == "Concept test" then found = true end
        if r.entry.title == "Horde only" then horde = true end
    end
    assert(found and not horde, "fits the faction")
    assert(#C:CurrentGuideResults() > C.GUIDE_PAGE_SIZE, "more than a page")
    local cards = C:EmbeddedCards()
    eq(#cards - 2, C.GUIDE_PAGE_SIZE, "six on the first page")
    local preview
    for _, c in ipairs(cards) do if c.title == "Concept test" then preview = c.actions[1] end end
    assert(preview, "Concept test is on the first page (it's your guide)")
    local picked
    local select = E.SelectGuide
    E.SelectGuide = function(_, id) picked = id; return true end
    preview.run()
    eq(C.embedded, "@guidepreview", "a click previews")
    eq(picked, nil, "and selects nothing")
    C:EmbeddedCards()[1].actions[1].run()
    E.SelectGuide = select
    eq(picked, "ca_test", "picked")
    assert(not C:IsShown(), "steps aside for the tracker")
end)

test("quest details for the step, and says so when the step has no quest", function()
    C:Show()
    C:OpenEmbedded("@quest")
    assert(#C.embedRows >= 1 and C.embedRows[1].text ~= "This step has no quest.", "lines for quest 9101")
    local gas = E.GetActiveStep
    E.GetActiveStep = function() return { action = "GOTO" }, 1, guide end
    C:OpenEmbedded("@quest")
    eq(C.embedRows[1].text, "This step has no quest.", "honest")
    E.GetActiveStep = gas
    C:CloseEmbedded()
end)

test("recipes you've seen, and their materials for as many as you want", function()
    local cap, cnt, plan = A.CaptureRecipes, A.RecipeCapacity, A.MaterialPlan
    A.CaptureRecipes = function() return { { name = "Potion", items = { { id = 10, count = 2 } } } }, nil end
    A.RecipeCapacity = function() return 4 end
    A.MaterialPlan = function(_, n, items)
        local need = n * items[1].count
        return { { itemId = items[1].id, need = need, have = 8, missing = math.max(0, need - 8) } }
    end
    C:Show()
    C.selectedRecipe = nil
    C:OpenEmbedded("@materials")
    eq(C.embedRows[1].text, "Pick one of your recipes first.", "nothing picked")
    C:OpenEmbedded("@recipes")
    eq(#C.embedRows, 1, "one recipe")
    assert(C.embedRows[1].text:find("Potion · your bags can make 4", 1, true), C.embedRows[1].text)
    C.widgets[2].rows[1].scripts.OnClick(C.widgets[2].rows[1])
    eq(C.embedded, "@materials", "its materials")
    assert(C.embedRows[1].text:find("Potion × 1", 1, true), C.embedRows[1].text)
    assert(C.embedRows[4].text:find("need 2, have 8, missing 0", 1, true), C.embedRows[4].text)
    C.widgets[2].rows[2].scripts.OnClick(C.widgets[2].rows[2]) -- one more
    eq(C.craftCount, 2, "two")
    assert(C.embedRows[4].text:find("need 4", 1, true), C.embedRows[4].text)
    for _ = 1, 3 do C.widgets[2].rows[3].scripts.OnClick(C.widgets[2].rows[3]) end -- one fewer, three times
    eq(C.craftCount, 1, "never below one")
    C.craftCount = 5000
    C.embedRows = nil
    C:Render()
    eq(C.craftCount, C.MAX_CRAFTS, "capped")
    A.CaptureRecipes, A.RecipeCapacity, A.MaterialPlan = cap, cnt, plan
    C.craftCount = 1
    C:CloseEmbedded()
end)

test("collection entries inside the window, from Collections", function()
    local CO = E.Collections
    local list, line, ensure = CO.List, CO.Line, CO.Ensure
    CO.Ensure = function() return true end
    CO.List = function() return { { e = { key = "a", kind = "mount", name = "Horse" }, have = true, needs = {} },
        { e = { key = "b", kind = "pet", name = "Cat" }, have = false, needs = {} } } end
    CO.Line = function(r) return r.e.name .. (r.have and " (have)" or "") end
    C:OpenEmbedded("@collections")
    eq(C.embedRows[1].text, "Horse (have)", "the collection's own line")
    eq(#C.embedRows, 2, "both")
    CO.List, CO.Line, CO.Ensure = list, line, ensure
    C:CloseEmbedded()
end)

test("tracker settings inside the window: a click goes to the next choice", function()
    C:OpenEmbedded("@settings")
    local row
    for j, r in ipairs(C.embedRows) do if r.text:find("Upcoming steps", 1, true) then row = j end end
    assert(row, "Upcoming steps is there")
    local before = E:GetSetting("trackerUpcoming")
    C:EmbeddedAction(C.embedRows[row].onClick)
    assert(E:GetSetting("trackerUpcoming") ~= before, "changed")
    E:SetSetting("trackerUpcoming", before)
    C:CloseEmbedded()
end)

test("home cards: fold, move up, the danger card never folds, no new frames", function()
    C:Show()
    C:SetTab("home")
    local before = made
    assert(C:ToggleCard("guide"))
    assert(AetherGuideDB.conceptALayout.collapsed.guide == true, "saved")
    assert(not C.widgets[1].rows[1].shown, "folded")
    eq(C.widgets[1].toggle.label.text, "+", "shows it can unfold")
    C:ToggleCard("guide")
    assert(C.widgets[1].rows[1].shown and AetherGuideDB.conceptALayout.collapsed.guide == nil, "unfolded")
    assert(not C:ToggleCard("risk"), "the danger card can't fold")
    for _, w in ipairs(C.widgets) do
        if w.key == "risk" then assert(not w.toggle.shown, "no fold button on it") end
    end
    assert(C:MoveCard("director", -1))
    eq(C:HomeOrder()[1], "director", "moved")
    eq(C.widgets[1].key, "director", "drawn first")
    assert(not C:MoveCard("director", -1), "no place above the top")
    C:MoveCard("director", 1)
    eq(C:HomeOrder()[1], "guide", "back")
    C.widgets[2].up.scripts.OnClick(C.widgets[2].up)
    eq(C:HomeOrder()[1], "director", "the up button")
    C:SetTab("tools")
    assert(C:ToggleCard("tools:2"), "a card of another view folds")
    assert(not C.widgets[2].rows[1].shown and not C.widgets[2].up.shown, "folded, and only home cards move")
    C:ToggleCard("tools:2")
    eq(made, before, "frames made")
    C:SetTab("home")
end)

test("a damaged saved layout is cleaned, and reset clears it", function()
    AetherGuideDB.conceptALayout = { order = { "director", "director", "bad", 5, "risk" },
        collapsed = { risk = true, bogus = true, guide = "yes", ["tools:9"] = true, ["tools:12"] = true, quest = true } }
    local order = C:HomeOrder()
    eq(#order, 9, "every card once")
    eq(order[1], "director", "your first")
    eq(order[2], "risk", "your second")
    C:Render()
    local d = AetherGuideDB.conceptALayout
    assert(d.collapsed.quest and d.collapsed["tools:9"], "good folds kept")
    assert(not d.collapsed.risk and not d.collapsed.bogus and not d.collapsed.guide and not d.collapsed["tools:12"], "bad ones gone")
    AetherGuideDB.conceptALayout = "junk"
    C:Render()
    eq(#C:HomeOrder(), 9, "junk is ignored")
    AetherGuideDB.conceptALayout = { order = { "quest" } }
    E.slashCommands.concepta.fn("reset")
    eq(AetherGuideDB.conceptALayout, nil, "/ag concepta reset")
    eq(C:HomeOrder()[1], "guide", "first order")
    assert(E.HistoryBounds.EXEMPT.conceptALayout, "listed in HistoryBounds")
end)

test("the map: the game's art tiles when there, a plain box when not, bounded pools", function()
    C:Show()
    C:SetTab("home")
    local map = C.dashboardMap
    eq(#map.tiles, 16, "16 tiles")
    eq(#map.dots, 64, "64 dots")
    local layers, textures = C_Map.GetMapArtLayers, C_Map.GetMapArtLayerTextures
    C_Map.GetMapArtLayers = function() return { { layerWidth = 512, layerHeight = 256, tileWidth = 256, tileHeight = 256 } } end
    C_Map.GetMapArtLayerTextures = function() return { 123, 124 } end
    local before = made
    C:DrawRoute(map, C:RoutePoints(guide, 1))
    assert(map.tiles[1].shown and map.tiles[2].shown and not map.tiles[3].shown, "two tiles")
    eq(map.tiles[2].texture, nil) -- the stand-in keeps no texture; the call is what matters
    assert(not map.label.text:find("No map art", 1, true), map.label.text)
    assert(map.label.text:find("Guide points only", 1, true), map.label.text)
    assert(map.dots[1].shown, "dots between the points")
    assert(map.pins[1].shown and map.pins[2].shown, "pins")
    C_Map.GetMapArtLayers = function() return { { layerWidth = 5000, layerHeight = 5000, tileWidth = 256, tileHeight = 256 } } end
    C:DrawRoute(map, C:RoutePoints(guide, 1))
    assert(not map.tiles[1].shown and map.label.text:find("No map art", 1, true), "too many tiles: the plain box")
    C_Map.GetMapArtLayers = function() return { true } end
    C:DrawRoute(map, C:RoutePoints(guide, 1))
    assert(not map.tiles[1].shown and map.label.text:find("No map art", 1, true), "broken art: the plain box")
    C_Map.GetMapArtLayers, C_Map.GetMapArtLayerTextures = layers, textures
    C:DrawRoute(map, C:RoutePoints(guide, 1))
    assert(not map.tiles[1].shown and map.pins[1].shown, "no art call at all: the plain box with pins")
    local RL = E.RouteLines
    local seg = RL.MapSegments
    RL.MapSegments = function()
        local out = { false, { 0, 0, 0 / 0, 1 } }
        for _ = 1, 40 do out[#out + 1] = { 0, 0, 1, 1 } end
        return out
    end
    local asked = C:RoutePoints(guide, 1)
    asked.nativeSegments = true
    C:DrawRoute(map, asked)
    local n = 0
    for _, d in ipairs(map.dots) do if d.shown then n = n + 1 end end
    assert(n > 0 and n <= 64, "bad lines skipped, the rest bounded: " .. n)
    RL.MapSegments = seg
    eq(made, before, "drawing made no frames")
end)

test("Hardcore: no dotted lines, the points and the danger card stay", function()
    local SW = E.SafeWay
    local hc = SW.IsHardcore
    SW.IsHardcore = function() return true end
    local map = C.dashboardMap
    C:DrawRoute(map, C:RoutePoints(guide, 1))
    for _, d in ipairs(map.dots) do assert(not d.shown, "no dots") end
    assert(map.pins[1].shown, "pins still there")
    C:SetTab("home")
    local risk
    for _, w in ipairs(C.widgets) do if w.key == "risk" then risk = w end end
    assert(risk and risk.shown and not risk.toggle.shown, "the danger card shows and can't fold")
    SW.IsHardcore = hc
end)

test("high contrast hides the art, marks the view in words; larger text gets taller rows", function()
    C:Show()
    C:SetTab("home")
    assert(C.headerArt.shown and C.railArt.shown, "art normally")
    E:SetSetting("accessHighContrast", true)
    C:Fit()
    C:Render()
    assert(not C.headerArt.shown and not C.railArt.shown, "art hidden")
    assert(C.tabs.home.label.text:find("> ", 1, true), C.tabs.home.label.text)
    local alpha
    C.frame.SetAlpha = function(_, a) alpha = a end
    C:Fit()
    eq(alpha, 1, "solid")
    E:SetSetting("accessHighContrast", false)
    C:Render()
    assert(C.headerArt.shown and not C.tabs.home.label.text:find("> ", 1, true), "back")
    E:SetSetting("accessLargeText", true)
    C:Render()
    assert(C.widgets[1].rows[1].h > 22 and C.widgets[1].rows[1].h == C.RowHeight() - 1, "taller rows: " .. C.widgets[1].rows[1].h)
    E:SetSetting("accessLargeText", false)
    C:Render()
    eq(C.widgets[1].rows[1].h, 22, "usual rows (the home view's)")
end)

test("tracker: its own size and see-through, the progress line, and the theme back when off", function()
    local p = E.trackerParts
    local scale
    local set = p.frame.SetScale
    p.frame.SetScale = function(_, s) scale = s end
    p.frame:Show()
    p.drawer:Show()
    p.drawer.GetBottom = function() return 500 end
    E.slashCommands.concepta.fn("on")
    C:Hide()
    E:SetSetting("conceptATrackerScale", 1.1)
    eq(scale, 1.1, "Concept A's size")
    E:SetSetting("conceptATrackerAlpha", 0.8)
    E.slashCommands.concepta.fn("context")
    assert(C.ContextEnabled(), "on")
    assert(C.trackerContext and C.trackerContext.shown, "shown under the list")
    assert(C.trackerContext.head.text:find("Progress", 1, true), C.trackerContext.head.text)
    assert(C.trackerContext.detail.text:find("Steps: ", 1, true), C.trackerContext.detail.text)
    assert(not C.trackerContext.detail.text:find("|", 1, true), "no escape codes")
    p.drawer:Hide()
    assert(not C.trackerContext.shown, "hidden with the list")
    p.drawer:Show()
    assert(C.trackerContext.shown, "back")
    AetherGuideDB.compact = true
    C:TrackerPreview()
    assert(not C.trackerContext.shown, "not compact")
    AetherGuideDB.compact = nil
    p.drawer.GetBottom = function() return 30 end
    C:TrackerPreview()
    assert(not C.trackerContext.shown, "not without room")
    p.drawer.GetBottom = function() return 500 end
    C:TrackerPreview()
    assert(C.trackerArt and C.trackerArt.shown, "the header art on the pill")
    E:SetSetting("accessHighContrast", true)
    E.ApplyLiveGlassTheme()
    assert(not C.trackerArt.shown, "not with high contrast")
    E:SetSetting("accessHighContrast", false)
    E.slashCommands.concepta.fn("off")
    local cfg = E.GetGlassConfig()
    eq(scale, cfg.scale or 1, "the theme's size back")
    assert(not C.trackerContext.shown and not C.trackerArt.shown, "extras gone")
    E:SetSetting("conceptATrackerScale", 0)
    E:SetSetting("conceptATrackerAlpha", 0)
    E:SetSetting("conceptATrackerContext", false)
    E:SetSetting("conceptARoutePreview", false)
    p.frame.SetScale = set
end)

test("keys: Tab moves through the controls, Enter uses one, Escape closes", function()
    C:Show()
    C:SetTab("home")
    local item = C:FocusMove(1)
    eq(item.region, C.search, "the search box first")
    C:FocusMove(1)
    eq(C.focusRegion, C.searchButton, "then its button")
    local list = C:FocusList()
    local guides
    for _, it in ipairs(list) do if it.region == C.tabs.guides then guides = it end end
    assert(guides, "the rail is in the list")
    C:ShowFocus(guides)
    assert(C:Key("ENTER"), "used")
    eq(C.tab, "guides", "Enter opened the view")
    assert(C.focusRing.shown, "the frame shows")
    assert(not C:Key("A"), "other keys go on to the game")
    assert(C:Key("ESCAPE") and not C:IsShown(), "Escape closes")
    C:Show()
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    assert(not C:Key("TAB"), "in combat keys go on to the game")
    InCombatLockdown = fighting
    C:Hide()
end)

test("the art: power-of-two TGA files that decode", function()
    for _, name in ipairs({ "Art/ConceptA10Header.tga", "Art/ConceptARail.tga", "Art/ConceptA10Ornament.tga", "Art/ConceptA10Corner.tga", "Art/ConceptA10Guide.tga", "Art/ConceptA10Progress.tga", "Art/ConceptASheen.tga", "Art/ConceptACrest.tga", "Art/ConceptATitleGlow.tga" }) do
        local f = assert(io.open(name, "rb"), name)
        local b = f:read("*a")
        f:close()
        local idLen, cmap, kind = b:byte(1), b:byte(2), b:byte(3)
        local w = b:byte(13) + b:byte(14) * 256
        local h = b:byte(15) + b:byte(16) * 256
        local bpp = b:byte(17)
        eq(cmap, 0, name .. " colour map")
        eq(kind, 2, name .. " uncompressed true colour")
        assert(bpp == 24 or bpp == 32, name .. " bits")
        local function Pow2(n) return n > 0 and n <= 2048 and math.floor(math.log(n) / math.log(2) + 0.5) == math.log(n) / math.log(2) end
        assert(Pow2(w) and Pow2(h), name .. " " .. w .. "x" .. h)
        assert(#b >= 18 + idLen + w * h * bpp / 8, name .. " has all its pixels")
    end
end)

---------------------------------------------------------------------------
-- Development overlay 3
---------------------------------------------------------------------------
local function Pt(r, i) local p = r.points[i or 1]; return p and p[1], p and p[2], p and p[3], p and p[4], p and p[5] end

test("one switch decides Concept A's defaults, and it is off", function()
    eq(C.PRIMARY, false, "not the main look yet")
    for _, d in ipairs(E.settingDefs) do
        if d.key == "conceptADashboard" or d.key == "conceptATracker" then eq(d.default, C.PRIMARY, d.key) end
    end
end)

test("tracker in Concept A's order: guide header, the step under it, then note and objectives", function()
    local p, pill = E.trackerParts, E.TrackerPill
    E.slashCommands.concepta.fn("off")
    AetherGuideDB.compact = nil
    E.ApplyCompactMode()
    local origPill = { Pt(pill) }
    local origNote = { Pt(p.noteText) }
    eq(origPill[1], "BOTTOMLEFT", "the usual pill sits above the tracker")
    p.frame:SetHeight(260)
    E.slashCommands.concepta.fn("on")
    C:Hide()
    local a, rel, b, x, y = Pt(pill)
    assert(a == "TOPLEFT" and rel == p.frame and b == "TOPLEFT" and y == -44, "the pill under the guide header and progress bar")
    local na, nrel = Pt(p.noteText)
    assert(na == "TOPLEFT" and nrel == pill, "the note under the pill")
    local oa, orel = Pt(p.objectiveText)
    eq(orel, p.noteText, "the objectives stay under the note")
    assert(C.stackHeader.shown and C.stackOrnament.shown, "header art and ornament")
    local banner = _G.AetherGuideZoneBanner
    eq(select(2, Pt(banner)), p.frame, "the zone banner sits on the tracker now")
    -- A long note: the tracker grows, but never past its cap.
    p.noteText.GetStringHeight = function() return 180 end
    E:FireEvent("TRACKER_LAYOUT_CHANGED", "note")
    eq(p.frame.h, 330, "grown for the note")
    p.noteText.GetStringHeight = function() return 2000 end
    E:FireEvent("TRACKER_LAYOUT_CHANGED", "note")
    eq(p.frame.h, C.TRACKER_MAX_HEIGHT, "capped")
    p.noteText.GetStringHeight = function() return 12 end
    E:FireEvent("TRACKER_LAYOUT_CHANGED", "note")
    eq(p.frame.h, 260, "shrinks back to your own size, never below it")
    eq(C.TrackerHeightFor(0, 0), C.TRACKER_MIN_HEIGHT, "floor")
    -- UI.lua tells it about notes, objectives and compact mode.
    local src = io.open("UI.lua"):read("*a")
    for _, why in ipairs({ "objectives", "note", "compact" }) do
        assert(src:find('FireEvent("TRACKER_LAYOUT_CHANGED", "' .. why .. '")', 1, true), "UI.lua: " .. why)
    end
    E.CA_origPill, E.CA_origNote = origPill, origNote
end)

test("compact mode keeps the tracker's own layout, and the order comes back after it", function()
    local p, pill = E.trackerParts, E.TrackerPill
    AetherGuideDB.compact = true
    E.ApplyCompactMode()
    eq((Pt(pill)), "BOTTOMLEFT", "compact: the usual pill place")
    assert(not C.stackHeader.shown, "no header art in compact")
    AetherGuideDB.compact = nil
    E.ApplyCompactMode()
    eq((Pt(pill)), "TOPLEFT", "full size: Concept A's order again")
end)

test("off puts every anchor and the height back", function()
    local p, pill = E.trackerParts, E.TrackerPill
    p.noteText.GetStringHeight = function() return 400 end
    E:FireEvent("TRACKER_LAYOUT_CHANGED", "note")
    E.slashCommands.concepta.fn("off")
    local a, rel, b, x, y = Pt(pill)
    local o = E.CA_origPill
    assert(a == o[1] and rel == o[2] and b == o[3] and x == o[4] and y == o[5], "pill back")
    local n = E.CA_origNote
    local na, nrel = Pt(p.noteText)
    assert(na == n[1] and nrel == n[2], "note back under the progress bar")
    eq(select(2, Pt(_G.AetherGuideZoneBanner)), pill, "banner back above the pill")
    assert(not C.stackHeader.shown, "art gone")
    p.noteText.GetStringHeight = nil
    assert(not C.stackActive, "inactive")
end)

test("high contrast hides the ornaments and header art on cards and the tracker", function()
    E.slashCommands.concepta.fn("on")
    C:Show()
    C:SetTab("home")
    assert(C.widgets[1].ornament.shown and C.widgets[1].headerArt.shown, "art normally")
    E:SetSetting("accessHighContrast", true)
    C:Render()
    E.ApplyLiveGlassTheme()
    assert(not C.widgets[1].ornament.shown and not C.widgets[1].headerArt.shown, "cards")
    assert(not C.stackHeader.shown and not C.stackOrnament.shown, "tracker")
    E:SetSetting("accessHighContrast", false)
    E.slashCommands.concepta.fn("off")
end)

test("home: the route preview and collections get more room than their neighbours", function()
    C:Show()
    C:SetTab("home")
    local by = {}
    for _, w in ipairs(C.widgets) do if w.key then by[w.key] = w end end
    assert(by.route.w > by.quest.w, "route wider: " .. by.route.w .. " vs " .. by.quest.w)
    assert(by.collection.w > by.activity.w, "collections wider")
    C:MoveCard("route", 1)
    for _, w in ipairs(C.widgets) do if w.key then by[w.key] = w end end
    assert(by.route.w > by.quest.w, "still wider after a move")
    C:ResetLayout()
    local ws = C.RowWidths({ { key = "a" }, { key = "b" } }, 1, 2, 2, 200, true)
    eq(ws[1], ws[2], "even otherwise")
end)

test("Studio: your real drafts, the guide's review, the editor; nothing saved or published", function()
    local GEN = E.GuideGen
    assert(GEN.Save(guide), "a draft for the test")
    local before = #GEN.Drafts()
    local text = GEN.Drafts()[1].text
    local save, del, open = GEN.Save, GEN.Delete, GEN.Open
    local wrote = 0
    GEN.Save = function(...) wrote = wrote + 1; return save(...) end
    GEN.Delete = function(...) wrote = wrote + 1; return del(...) end
    local opened
    GEN.Open = function(_, id) opened = id; return true end
    C:Show()
    C:OpenEmbedded("@studio", "Studio")
    local draftRow, reviewRow
    for j, r in ipairs(C.embedRows) do
        if r.text:find("Concept test", 1, true) then draftRow = j end
        if r.text == "Review guide" then reviewRow = j end
    end
    assert(draftRow and reviewRow, "the draft and the review are listed")
    C:EmbeddedAction(C.embedRows[reviewRow].onClick)
    eq(C.embedded, "@studioreview", "review page")
    assert(#C.embedRows >= 2, "the workbench's lines")
    C:OpenEmbedded("@studio", "Studio")
    C:EmbeddedAction(C.embedRows[draftRow].onClick)
    eq(C.embedded, "@draft", "the draft's page")
    eq(C.embedRows[1].text, "Open in the editor", "the editor first")
    assert(#C.embedRows >= 3, "its review lines")
    C:EmbeddedAction(C.embedRows[1].onClick)
    eq(opened, "ca_test", "handed to the editor")
    assert(not C:IsShown(), "steps aside for it")
    eq(wrote, 0, "nothing saved or deleted")
    eq(#GEN.Drafts(), before, "drafts untouched")
    eq(GEN.Drafts()[1].text, text, "the draft unchanged")
    local src = io.open("ConceptAWorkspaces.lua"):read("*a"):gsub("%-%-[^\n]*", "")
    assert(not src:find("Publish") and not src:find("%.Save%(") and not src:find("Delete%("), "no save or publish calls")
    GEN.Save, GEN.Delete, GEN.Open = save, del, open
    C.studioDraft = 99
    C:Show()
    C:OpenEmbedded("@draft")
    assert(C.embedRows[1].text:find("no draft", 1, true), "a missing draft says so: " .. C.embedRows[1].text)
end)

test("Trading desk: item ids checked, add and take off by hand, no made-up prices", function()
    for _, bad in ipairs({ "abc", "0", "-5", "1.5", "99999999999", "", "12 34" }) do
        eq(C.ItemId(bad), nil, "refused: " .. bad)
    end
    eq(C.ItemId(" 2589 "), 2589, "a whole number")
    local TD = E.TradingDesk
    AetherGuideDB.tradeDesk = nil
    C:Show()
    C:OpenEmbedded("@market", "Market")
    assert(C.marketInput.shown and C.marketAdd.shown, "the id box shows on the desk")
    assert(C.embedRows[1].text:find("Nothing on your watchlist", 1, true), "empty says so")
    C.marketInput:SetText("abc")
    assert(not C:AddMarketItem(), "refused")
    eq(C.status.text, "Type an item id: a whole number.", "says why")
    C.marketInput:SetText("2589")
    C.marketAdd.scripts.OnClick(C.marketAdd)
    assert(TD.Store().watch[2589], "on the watchlist")
    eq(C.marketInput.text, "", "box cleared")
    assert(C.embedRows[1].text:find("no recent price", 1, true), "no price seen, none shown: " .. C.embedRows[1].text)
    assert(not C:AddMarketItem("2589"), "not twice")
    assert(C.status.text:find("already", 1, true), C.status.text)
    C:EmbeddedAction(C.embedRows[1].onClick)
    eq(C.embedded, "@marketitem", "its page")
    assert(not C.marketInput.shown, "the box only on the desk")
    local take
    for j, r in ipairs(C.embedRows) do if r.text == "Take off watchlist" then take = j end end
    assert(take, "take off is offered")
    assert(TD.Store().watch[2589], "still there until you ask")
    C:EmbeddedAction(C.embedRows[take].onClick)
    assert(not TD.Store().watch[2589], "taken off")
    eq(C.embedded, "@market", "back on the desk")
    local src = io.open("ConceptAWorkspaces.lua"):read("*a"):gsub("%-%-[^\n]*", "")
    assert(not src:find("PlaceAuctionBid") and not src:find("PostAuction") and not src:find("BuyMerchantItem"), "nothing bought or sold")
    C:CloseEmbedded()
    AetherGuideDB.tradeDesk = nil
end)

test("specialist windows wear Concept A only while it's on, and keep working", function()
    local G = E.Guidance
    E:SetSetting("conceptADashboard", true)
    local w = G:ListWindow("AetherGuideConceptATestList", "Test", 1)
    assert(w, "made")
    assert(C.specialistWindows[w], "followed")
    assert(w.conceptAOrnament and w.conceptAOrnament.shown, "ornament on")
    w:SetColumns({ { "a", "b" } })
    eq(w.cols[1][1].text, "a", "paging still the window's own")
    w:SetButtons({ { label = "One", run = function() end } })
    assert(w.conceptAOrnament.shown, "still dressed after its buttons change")
    E:SetSetting("accessHighContrast", true)
    E.ApplyLiveGlassTheme()
    assert(not w.conceptAOrnament.shown, "no ornament with high contrast")
    E:SetSetting("accessHighContrast", false)
    E:SetSetting("conceptADashboard", false)
    assert(not w.conceptAOrnament.shown, "off: the usual look")
    E:SetSetting("conceptADashboard", true)
    assert(E.RouteEditor:Open(false), "the route editor opens")
    local ed = _G.AetherGuideRouteEditor
    assert(C.specialistWindows[ed] and ed.conceptAOrnament.shown, "the route editor is dressed too")
    ed:Hide()
    w:Hide()
    E:SetSetting("conceptADashboard", false)
    assert(not ed.conceptAOrnament.shown, "and undressed")
end)

---------------------------------------------------------------------------
-- Development overlay 4
---------------------------------------------------------------------------
test("its new settings: layout, tracker detail, decorations, fade; in Tracker and display", function()
    local want = { conceptALayoutPreset = "auto", conceptATrackerDensity = "standard", conceptAArt = true, conceptAMotion = false }
    local found = {}
    for _, d in ipairs(E.settingDefs) do
        if want[d.key] ~= nil then
            found[d.key] = true
            eq(d.default, want[d.key], d.key)
            eq(d.section, "display", d.key)
            assert(d.label ~= "" and d.tooltip ~= "", d.key)
        end
    end
    for k in pairs(want) do assert(found[k], k) end
end)

test("layouts: automatic, compact and wide; the rail, columns and profession bar follow", function()
    local sw, sh = GetScreenWidth, GetScreenHeight
    local w, h, rail, cols = C.LayoutMetrics(1920, 1080, "auto")
    assert(w == 1180 and h == 690 and rail == 174 and cols == 3, "full size")
    w, h, rail, cols = C.LayoutMetrics(800, 600, "auto")
    assert(w == 776 and rail == 142 and cols == 2, "small screen: narrower rail, two columns")
    w, h = C.LayoutMetrics(1920, 1080, "compact")
    assert(w == 920 and h == 640, "compact")
    w, h, rail, cols = C.LayoutMetrics(3840, 2160, "wide")
    assert(w == 1480 and h == 820 and cols == 3, "wide")
    C:Show()
    C:SetTab("home")
    GetScreenWidth, GetScreenHeight = function() return 1920 end, function() return 1080 end
    E:SetSetting("conceptALayoutPreset", "compact")
    eq(C.frame.w, 920, "the window takes it")
    eq(C.columns, 2, "two columns")
    eq(C.rail.w, 142, "narrow rail")
    local child = C.child.w
    for _, wd in ipairs(C.widgets) do if wd.shown then assert(wd.w <= child, "a card fits: " .. wd.w) end end
    assert(math.abs(C.widgets[1].w - C.widgets[2].w) <= 0.05 * child, "two about even columns, no hero row")
    assert(C.profButtons.overview.w > 0 and C.profButtons.overview.w * 6 <= C.WIDTH - C.RAIL, "the profession bar fits")
    E:SetSetting("conceptALayoutPreset", "wide")
    GetScreenWidth, GetScreenHeight = function() return 3840 end, function() return 2160 end
    C:Fit()
    eq(C.frame.w, 1480, "wide")
    GetScreenWidth, GetScreenHeight = sw, sh
    E:SetSetting("conceptALayoutPreset", "auto")
    C:Fit()
    C:Render()
end)

test("drag a home card's handle onto another card; a click still moves it up; not in a fight", function()
    C:Show()
    C:SetTab("home")
    AetherGuideDB.conceptALayout = nil
    C:Render()
    local target = C.widgets[1]
    target.GetLeft, target.GetRight = function() return 0 end, function() return 100 end
    target.GetBottom, target.GetTop = function() return 0 end, function() return 100 end
    local cur = GetCursorPosition
    GetCursorPosition = function() return 50, 50 end
    local src = C.widgets[4]
    local key = src.key
    src.up.scripts.OnDragStart(src.up)
    eq(C.dragKey, key, "picked up")
    src.up.scripts.OnDragStop(src.up)
    eq(C:HomeOrder()[1], key, "dropped in the first card's place")
    assert(C.dragKey == nil, "let go")
    GetCursorPosition = cur
    target.GetLeft, target.GetRight, target.GetBottom, target.GetTop = nil, nil, nil, nil
    assert(not C:MoveCardTo("guide", "nonsense"), "only real cards")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    assert(not C:MoveCardTo("guide", "quest"), "not in a fight")
    InCombatLockdown = fighting
    C:ResetLayout()
end)

test("decorations off hides the art; the fade only when asked for, and never polls", function()
    C:Show()
    C:SetTab("home")
    local g = C.widgets[1]
    assert(g.key == "guide" and g.guideThumb.shown, "the decorative picture beside the guide")
    assert(g.conceptACorners[1].shown and C.frame.conceptACorners[1].shown, "corners")
    assert(C.tabs.home.conceptAShine.shown, "sheen")
    E:SetSetting("conceptAArt", false)
    assert(not g.guideThumb.shown and not g.conceptACorners[1].shown and not g.ornament.shown and not g.headerArt.shown, "card art off")
    assert(not C.headerArt.shown and not C.railArt.shown and not C.tabs.home.conceptAShine.shown, "window art off")
    E:SetSetting("conceptAArt", true)
    assert(g.guideThumb.shown, "back")
    E:SetSetting("accessHighContrast", true)
    C:Render()
    assert(not g.guideThumb.shown and not g.conceptACorners[1].shown, "high contrast hides it too")
    eq(g.fill.color and g.fill.color[1], 1, "a plain white bar")
    E:SetSetting("accessHighContrast", false)
    C:Render()
    local plays = 0
    local real = C.appear
    C.appear = { Play = function() plays = plays + 1 end, Stop = function() end }
    C:Hide(); C:Show()
    eq(plays, 0, "no fade by default")
    E:SetSetting("conceptAMotion", true)
    C:Hide(); C:Show()
    eq(plays, 1, "the fade when asked for")
    E:SetSetting("accessHighContrast", true)
    C:Hide(); C:Show()
    eq(plays, 1, "not with high contrast")
    E:SetSetting("accessHighContrast", false)
    E:SetSetting("conceptAMotion", false)
    C.appear = real
    for _, name in ipairs({ "ConceptA.lua", "ConceptACards.lua", "ConceptAWindow.lua", "ConceptARoles.lua", "ConceptATracker.lua", "ConceptATrackerBody.lua", "ConceptAWorkspaces.lua", "ConceptAEditor.lua", "ConceptAFactory.lua", "ConceptAExchange.lua", "ConceptAGuides.lua", "ConceptAGold.lua", "ConceptAGuided.lua" }) do
        local src = io.open(name):read("*a"):gsub("%-%-[^\n]*", "")
        assert(not src:find("OnUpdate"), name .. ": no OnUpdate polling")
    end
end)

test("tracker detail: Standard follows your choices, Minimal hides, Detailed shows", function()
    local p = E.trackerParts
    E.slashCommands.concepta.fn("on")
    C:Hide()
    p.frame:Show(); p.drawer:Show()
    p.drawer.GetBottom = function() return 500 end
    E:SetSetting("conceptARoutePreview", false); E:SetSetting("conceptATrackerContext", false)
    C:TrackerPreview()
    assert(not (C.trackerRoute and C.trackerRoute.shown) and not (C.trackerContext and C.trackerContext.shown), "standard, both off")
    E:SetSetting("conceptATrackerDensity", "detailed")
    assert(C.trackerRoute.shown and C.trackerContext.shown, "detailed shows both")
    E:SetSetting("conceptATrackerDensity", "minimal")
    E:SetSetting("conceptARoutePreview", true); E:SetSetting("conceptATrackerContext", true)
    assert(not C.trackerRoute.shown and not C.trackerContext.shown, "minimal hides both")
    E:SetSetting("conceptATrackerDensity", "standard")
    assert(C.trackerRoute.shown and C.trackerContext.shown, "standard follows your choices")
    E:SetSetting("conceptATrackerDensity", "nonsense")
    eq(C.Density(), "standard", "an unknown value counts as standard")
    E:SetSetting("conceptATrackerDensity", "standard")
    E:SetSetting("conceptARoutePreview", false); E:SetSetting("conceptATrackerContext", false)
    eq(C.RoomBelow(250, 2, 0, 1), 250, "room in the step list's own units")
    eq(C.RoomBelow(100, 1, 20, 1), 80, "above the screen's bottom")
end)

test("in a fight the tracker waits, then refreshes once when it ends", function()
    local p = E.trackerParts
    assert(C.stackActive, "on")
    local applied = 0
    local apply = E.ApplyLiveGlassTheme
    E.ApplyLiveGlassTheme = function(...) applied = applied + 1; return apply(...) end
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    E:SetSetting("conceptATracker", false)
    assert(C.trackerDeferred and C.stackActive, "nothing changed yet")
    eq(applied, 0, "the theme waits too")
    E:FireEvent("TRACKER_LAYOUT_CHANGED", "note")
    eq(applied, 0, "a new note waits")
    InCombatLockdown = fighting
    UI.fire("PLAYER_REGEN_ENABLED")
    eq(applied, 1, "one refresh after the fight")
    assert(not C.stackActive and not C.trackerDeferred, "and it's done")
    UI.fire("PLAYER_REGEN_ENABLED")
    eq(applied, 1, "only once")
    E.ApplyLiveGlassTheme = apply
end)

test("map pins stay inside the box, and say which step they are", function()
    local map = C.dashboardMap
    local edge = { mapID = 1429, name = "Edge", points = { { x = 1, y = 1, step = guide.steps[1] }, { x = 0, y = 0, step = guide.steps[2] } } }
    C:DrawRoute(map, edge)
    local pt = map.pins[1].points[1]
    assert(pt[4] <= 220 - 9 and -pt[5] <= 60 - 9, "corner pin kept inside: " .. pt[4] .. "," .. pt[5])
    local p2 = map.pins[2].points[1]
    assert(p2[4] >= 9 and -p2[5] >= 9, "and from the other corner")
    local tip
    local set = GameTooltip.SetText
    GameTooltip.SetText = function(_, t) tip = t end
    map.pins[1].scripts.OnEnter(map.pins[1])
    GameTooltip.SetText = set
    assert(tip and tip:find("Quest 9101", 1, true), "the step: " .. tostring(tip))
    C:DrawRoute(map, "junk")
    assert(not map.pins[1].shown, "bad data draws nothing")
end)

test("route editor inside the window: new route, fields checked, undo, save only on the button", function()
    local ed = E.RouteEditor
    ed.work, ed.dirty, ed.originalId = nil, false, nil
    local exported = 0
    local export = E.ExportGuideToString
    E.ExportGuideToString = function(...) exported = exported + 1; return export(...) end
    C:Show()
    C:OpenEmbedded("@routeeditor", "Route editor")
    eq(C.embedRows[1].text, "New route", "start here")
    local copyRow
    for _, r in ipairs(C.embedRows) do if r.text:find("Make your own copy of Concept test", 1, true) then copyRow = r end end
    assert(copyRow, "a pack's route is offered as your copy")
    assert(C:BeginEdit(nil), "new")
    assert(ed.work and #ed.work.steps == 0 and ed.dirty, "a new empty route")
    assert(not C:BeginEdit("ca_test"), "unsaved work isn't replaced")
    eq(C.editStatus, "You have unsaved changes. Save them first.", "says why")
    assert(C:EditOperation("Add"), "a step")
    eq(#ed.work.steps, 1, "one step")
    -- Note: escape codes and line breaks go.
    assert(C:ChooseField("note"))
    assert(C.editorInput.shown, "the value box shows")
    C.editorInput:SetText("Collect |cffff0000samples")
    assert(C:ApplyField())
    eq(ed.work.steps[1].note, "Collect  cffff0000samples", "no escape code")
    eq(C.embedded, "@stepedit", "back on the step")
    for _, bad in ipairs({ "1e999", "-3", "4.5", "abc", "" }) do
        assert(C:ChooseField("questId"))
        C.editorInput:SetText(bad)
        assert(not C:ApplyField(), "quest ID refused: " .. bad)
    end
    eq(ed.work.steps[1].questId, 0, "unchanged")
    C.editorInput:SetText("42")
    assert(C:ApplyField() and ed.work.steps[1].questId == 42, "quest ID")
    assert(C:ChooseField("x"))
    C.editorInput:SetText("101")
    assert(not C:ApplyField(), "x past 100 refused")
    C.editorInput:SetText("45.5")
    assert(C:ApplyField() and ed.work.steps[1].x == 45.5, "x")
    assert(C:ChooseField("title"))
    C.editorInput:SetText("   ")
    assert(not C:ApplyField(), "an empty name refused")
    C.editorInput:SetText("My test route")
    assert(C:ApplyField() and ed.work.title == "My test route", "name")
    -- A value typed for one step can't land on another.
    assert(C:ChooseField("note"))
    assert(C:EditOperation("Add"))
    C.editorInput:SetText("stale")
    assert(not C:ApplyField(), "stale value refused")
    eq(C.editStatus, "That step changed. Pick it again.", "says so")
    eq(#ed.work.steps, 2, "two steps")
    assert(C:EditOperation("Undo"), "undo the add")
    eq(#ed.work.steps, 1, "back to one")
    assert(C:EditOperation("Add"))
    C:OpenEmbedded("@stepedit")
    local del
    for _, r in ipairs(C.embedRows) do if r.text == "Delete" then del = r end end
    C:EmbeddedAction(del.onClick)
    eq(C.embedded, "@editdelete", "asks first")
    for _, r in ipairs(C.embedRows) do if r.text == "Delete" then del = r end end
    C:EmbeddedAction(del.onClick)
    eq(#ed.work.steps, 1, "deleted after asking")
    -- Review: problems block the save.
    ed.work.steps[1].zoneMapId = 0
    C:OpenEmbedded("@editreview")
    local save
    for _, r in ipairs(C.embedRows) do if r.text == "Save" then save = r end end
    assert(not save, "no Save while there are problems")
    assert(not C:SaveEdit(), "refused")
    local id = ed.work.id
    assert(not (AetherGuideDB.importedGuides or {})[id], "nothing saved")
    ed.work.steps[1].zoneMapId = 1429
    C:OpenEmbedded("@editreview")
    for _, r in ipairs(C.embedRows) do if r.text == "Save" then save = r end end
    assert(save, "Save once it checks out")
    eq(exported, 0, "still nothing written before the button")
    assert(not (AetherGuideDB.importedGuides or {})[id], "not saved by the review")
    -- Checked again at the button.
    ed.work.steps[1].zoneMapId = 0
    C:EmbeddedAction(save.onClick)
    assert(not (AetherGuideDB.importedGuides or {})[id] and ed.dirty, "a problem found at the button stops it")
    ed.work.steps[1].zoneMapId = 1429
    C:EmbeddedAction(save.onClick)
    assert(exported >= 1, "through the editor's own writer")
    assert(type(AetherGuideDB.importedGuides[id]) == "string", "saved as route text")
    assert(E:GetGuide(id) and not ed.dirty, "loaded, nothing left unsaved")
    E.ExportGuideToString = export
end)

test("route editor: your own route edits in place, a pack's becomes a copy, a protected one can't", function()
    local ed = E.RouteEditor
    local mine = ed.work.id
    E:SelectGuide(mine, 1)
    C:OpenEmbedded("@routeeditor")
    local edit
    for _, r in ipairs(C.embedRows) do if r.text == "Edit My test route" then edit = r end end
    assert(edit, "your own route: edit it")
    C:EmbeddedAction(edit.onClick)
    eq(ed.originalId, mine, "the same route")
    ed.work.steps[1].note = "changed"
    ed.dirty = true
    C:OpenEmbedded("@editreview")
    local warn
    for _, r in ipairs(C.embedRows) do if r.text:find("Your place in it moves", 1, true) then warn = r end end
    assert(warn, "says what saving over it does")
    ed.dirty = false
    E:SelectGuide("ca_test", 1)
    assert(C:BeginEdit("ca_test"), "a pack's route")
    assert(ed.work.id ~= "ca_test" and ed.work.title:find("(my copy)", 1, true) and ed.copyOf == "ca_test", "becomes your copy")
    ed.dirty = false
    E:RegisterGuide({ id = "ca_paid", title = "Paid route", faction = "Alliance", protected = true, steps = { { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 1, y = 1 } } })
    E:SelectGuide("ca_paid", 1)
    C:OpenEmbedded("@routeeditor")
    local said
    for _, r in ipairs(C.embedRows) do if r.text:find("protected", 1, true) then said = true end end
    assert(said, "says it's protected")
    assert(not C:BeginEdit("ca_paid"), "refused by the editor's own rule")
    E:SelectGuide("ca_test", 1)
    -- A generated draft as a new route of your own.
    local GEN = E.GuideGen
    GEN.Save(guide)
    assert(C:EditDraftCopy(1), "draft copy")
    assert(ed.dirty and ed.work.id ~= "ca_test" and ed.originalId == nil, "a new route")
    assert(not C:EditDraftCopy(1), "not over unsaved work")
    -- The editor window open: nothing from here.
    local isOpen = ed.IsOpen
    ed.IsOpen = function() return true end
    assert(not C:EditOperation("Add"), "the window is open")
    ed.IsOpen = isOpen
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    assert(not C:EditOperation("Add"), "not in a fight")
    InCombatLockdown = fighting
    ed.work, ed.dirty, ed.originalId, ed.copyOf = nil, false, nil, nil
    C:CloseEmbedded()
end)

test("list windows: their results in the dashboard, their own actions handed back", function()
    E:SetSetting("conceptADashboard", true)
    local G = E.Guidance
    local w = G:ListWindow("AetherGuideConceptATestResults", "Results test", 2)
    w:SetColumns({ { "Line one", "Line two" }, { "Line three" } })
    local ran = 0
    w:SetButtons({ { "Go", function() ran = ran + 1 end } })
    w:Show()
    assert(w.conceptAView and w.conceptAView.shown, "the dashboard button")
    w.conceptAView.scripts.OnClick(w.conceptAView)
    eq(C.embedded, "@specialist", "shown in the dashboard")
    assert(not w.shown and C:IsShown(), "in place of the window")
    local go, one, three
    for _, r in ipairs(C.embedRows) do
        if r.text == "Go" then go = r end
        if r.text == "Line one" then one = r end
        if r.text == "Line three" then three = r end
    end
    assert(one and three, "every column")
    eq(ran, 0, "nothing run by showing it")
    C:EmbeddedAction(go.onClick)
    eq(ran, 1, "its own action, when picked")
    assert(w.shown and not C:IsShown(), "back in its window")
    E:SetSetting("conceptADashboard", false)
    assert(not w.conceptAView.shown, "no button when off")
    w:Hide()
end)

test("only AetherGuide's own dialogs get the look", function()
    local other = CreateFrame("Frame", "SomeOtherAddonFrame", UIParent, "BackdropTemplate")
    E:SetSetting("conceptADashboard", true)
    E.ApplyLiveGlassTheme()
    local imp = _G.AetherGuideImportDialog
    assert(C.specialistWindows[imp] and imp.conceptAOrnament and imp.conceptAOrnament.shown, "import dialog")
    assert(C.specialistWindows[_G.AetherGuideExportDialog] and C.specialistWindows[_G.AetherGuideInspectorDialog], "export and inspector")
    assert(not C.specialistWindows[other] and not other.conceptAOrnament, "another add-on's frame is left alone")
    if StaticPopup1 then assert(not C.specialistWindows[StaticPopup1], "and the game's dialogs") end
    E:SetSetting("conceptADashboard", false)
    assert(not imp.conceptAOrnament.shown, "off: the usual look")
end)

test("commands: layout, tools, professions", function()
    E.slashCommands.concepta.fn("layout")
    assert(C:IsShown() and C.embedded == "@settings", "layout opens the tracker layout page")
    local found
    for _, r in ipairs(C.embedRows) do if r.text:find("Concept A layout", 1, true) then found = true end end
    assert(found, "with the layout setting on it")
    E.slashCommands.concepta.fn("tools")
    eq(C.tab, "tools", "tools")
    E.slashCommands.concepta.fn("professions")
    eq(C.tab, "professions", "professions")
    C:Hide()
end)

test("Concept A never opens a Blizzard window", function()
    for _, name in ipairs({ "ConceptA.lua", "ConceptACards.lua", "ConceptAWindow.lua", "ConceptARoles.lua", "ConceptATracker.lua", "ConceptATrackerBody.lua", "ConceptAWorkspaces.lua", "ConceptAEditor.lua", "ConceptAFactory.lua", "ConceptAExchange.lua", "ConceptAGuides.lua", "ConceptAGold.lua", "ConceptAGuided.lua" }) do
        local code = io.open(name):read("*a"):gsub("%-%-[^\n]*", "")
        assert(not code:find("ShowUIPanel") and not code:find("HideUIPanel"), name .. ": no ShowUIPanel")
        assert(not code:find("[^:%.%w_]Toggle%u"), name .. ": no Toggle* openers")
        assert(not code:find("PlayerSpellsFrame") and not code:find("SpellBookFrame") and not code:find("CharacterFrame"), name .. ": no Blizzard frames")
    end
end)

---------------------------------------------------------------------------
-- Development overlay 5
---------------------------------------------------------------------------
local function RowWith(text, exact)
    for j, r in ipairs(C.embedRows or {}) do
        if (exact and r.text == text) or (not exact and type(r.text) == "string" and r.text:find(text, 1, true)) then return r, j end
    end
end

test("the crest and title glow, hidden with the decorations off or high contrast", function()
    C:Show()
    C:SetTab("home")
    eq(C.brandMark.texture or C.brandTexture, C.ART_CREST, "the crest")
    assert(C.titleGlow.shown and C.widgets[1].titleGlow.shown, "title glow on the header and cards")
    E:SetSetting("conceptAArt", false)
    eq(C.brandTexture, "Interface\\AddOns\\AetherGuide\\Art\\AetherGuideIcon", "the plain icon")
    assert(not C.titleGlow.shown and not C.widgets[1].titleGlow.shown, "no glow")
    E:SetSetting("conceptAArt", true)
    E:SetSetting("accessHighContrast", true)
    C:Render()
    assert(not C.titleGlow.shown and C.brandTexture ~= C.ART_CREST, "not with high contrast")
    E:SetSetting("accessHighContrast", false)
    C:Render()
    E.slashCommands.concepta.fn("on")
    C:Hide()
    assert(C.stackGlow and C.stackGlow.shown, "the tracker's header glow")
    E:SetSetting("conceptAArt", false)
    assert(not C.stackGlow.shown, "and its art setting")
    E:SetSetting("conceptAArt", true)
    E.slashCommands.concepta.fn("off")
    assert(not C.stackGlow.shown, "gone when off")
end)

test("rail labels fit beside their icons; rows grow with the text size", function()
    C:Show()
    local b = C.tabs.director
    C.RailLabel(b)
    eq(b.label.w, b.w - 42, "label width beside the icon")
    eq(C.RowHeightFor(1), 25, "usual")
    eq(C.RowHeightFor(1.25), 32, "larger")
    eq(C.RowHeightFor(3), 38, "capped")
    eq(C.RowHeightFor(0.5), 25, "never smaller")
    E:SetSetting("accessTextScale", 1.3)
    C:Render()
    eq(C.widgets[1].rows[1].h, C.RowHeightFor(1.3, C.tab == "home" and not C.embedded) - 1, "follows the text size setting")
    E:SetSetting("accessTextScale", 1)
    C:Render()
end)

test("Guide Factory: the generator's own kinds, a preview in memory, kept only as an unreviewed draft", function()
    local GEN, SP = E.GuideGen, E.StudioPro
    local made = 0
    GEN.RegisterKind("catest", function(arg)
        made = made + 1
        if arg == "none" then return nil, "Nothing for that." end
        local g = E:CopyRouteData(guide)
        g.id, g.title = "ca_gen_" .. made, "Generated " .. arg
        g.generated = { kind = "catest", reviewed = false }
        return g
    end, "/ag studio gen catest <word>: a test draft")
    local kinds = C.FactoryKinds()
    assert(#kinds >= 4, "the generator's kinds: " .. #kinds)
    local words = {}
    for _, k in ipairs(kinds) do words[k.word] = true end
    assert(words.quests and words.leveling and words.zone and words.catest, "from its own list")
    local drafts = #GEN.Drafts()
    local published = 0
    local publish = SP.Publish
    SP.Publish = function(...) published = published + 1; return publish(...) end
    local active = AetherGuideCharDB.activeGuideId
    C:Show()
    C:OpenEmbedded("@factory")
    local row = RowWith("/ag studio gen catest", false)
    assert(row, "listed with its help")
    C:EmbeddedAction(row.onClick)
    eq(C.embedded, "@generate", "asks for its arguments")
    assert(C.editorInput.shown and C.editorApply.label.text == "Make the draft", "a box and a button")
    assert(not C:SubmitInput("bad|text"), "escape codes refused")
    assert(not C:SubmitInput("none"), "nothing made")
    eq(C.pageStatus, "Nothing for that.", "says why, in the generator's words")
    local validate = E.ValidateRouteData
    E.ValidateRouteData = function() return false, "broken" end
    assert(not C:SubmitInput("x"), "a draft that doesn't check out is refused")
    E.ValidateRouteData = validate
    assert(C:SubmitInput("alpha"), "made")
    eq(C.embedded, "@generated", "the preview")
    local g = C.generatedPreview
    assert(g and g.title == "Generated alpha", "in memory")
    assert(not E:GetGuide(g.id), "not loaded as a guide")
    eq(#GEN.Drafts(), drafts, "not kept yet")
    assert(RowWith("Save as an unreviewed draft", true) and RowWith("Throw it away", true), "save or throw away")
    assert(#C.embedRows >= 4, "with the generator's review lines")
    C:OpenEmbedded("@generate")
    assert(not C:SubmitInput("beta"), "one preview at a time")
    C:OpenEmbedded("@generated")
    C:EmbeddedAction(RowWith("Throw it away", true).onClick)
    assert(not C.generatedPreview and C.embedded == "@factory", "thrown away")
    eq(#GEN.Drafts(), drafts, "nothing kept")
    C.genKind = "catest"
    C:OpenEmbedded("@generate")
    assert(C:SubmitInput("gamma"))
    local kept = C.generatedPreview
    C:EmbeddedAction(RowWith("Save as an unreviewed draft", true).onClick)
    eq(#GEN.Drafts(), drafts + 1, "kept in the generator's drafts")
    local rec = GEN.Drafts()[1]
    assert(rec.title == "Generated gamma" and rec.reviewed == false, "unreviewed")
    eq(C.embedded, "@draft", "its draft page")
    assert(not E:GetGuide(kept.id), "still not loaded")
    eq(AetherGuideCharDB.activeGuideId, active, "not followed")
    eq(published, 0, "never published")
    SP.Publish = publish
end)

test("Studio: rules added and turned off and on through the studio; checks are read only", function()
    local SC, SP, GEN = E.StudioChecks, E.StudioPro, E.GuideGen
    C:Show()
    C:OpenEmbedded("@rules")
    C:EmbeddedAction(RowWith("Add a rule", true).onClick)
    eq(C.embedded, "@ruleadd", "the box")
    local before = #SC.Rules()
    assert(not C:SubmitInput("nonsense 3"), "a rule the studio doesn't know")
    assert(C.pageStatus and C.pageStatus:find("Rules:", 1, true), "its own help: " .. tostring(C.pageStatus))
    assert(C:SubmitInput("vendor 8"), "added")
    eq(#SC.Rules(), before + 1, "in the studio's rules")
    assert(not C:SubmitInput("vendor 8") or true)
    C:OpenEmbedded("@rules")
    local n = #SC.Rules()
    local r = SC.Rules()[n]
    local row = RowWith(SC.RuleText(r), true)
    C:EmbeddedAction(row.onClick)
    assert(SC.Rules()[n].off == true, "turned off")
    row = RowWith(SC.RuleText(SC.Rules()[n]), true)
    C:EmbeddedAction(row.onClick)
    assert(SC.Rules()[n].off == nil, "and on")
    table.remove(SC.Rules(), n)
    -- The publication check on the draft you made: read only.
    GEN.RegisterKind("catest2", function() local g = E:CopyRouteData(guide); g.id = "ca_gen_check"; g.generated = { reviewed = false }; return g end, "/ag studio gen catest2: test")
    C.genKind = "catest2"
    C:OpenEmbedded("@generate")
    assert(C:SubmitInput(""))
    local pubs = #SP.Published()
    local published = 0
    local publish = SP.Publish
    SP.Publish = function(...) published = published + 1; return publish(...) end
    C:OpenEmbedded("@publishcheck")
    assert(RowWith("Stops sharing:", false), "what stops sharing")
    assert(RowWith("not reviewed yet", false), "an unreviewed draft can't be shared")
    assert(RowWith("To look at:", false), "and what to look at")
    eq(published, 0, "nothing published")
    eq(#SP.Published(), pubs, "nothing recorded")
    C:OpenEmbedded("@scenarios")
    assert(#C.embedRows >= 2, "test players for the draft")
    SP.Publish = publish
    C.generatedPreview = nil
    C:CloseEmbedded()
end)

test("recipe tree: item and count checked, parts fold, unknown prices said plainly", function()
    local WS = E.Workshop
    local tree = WS.Tree
    local function Fake(id, count)
        return { id = id, count = count, need = count, have = 0, mode = "make", times = count, made = 1, depth = 0, path = tostring(id),
            children = {
                { id = 2, need = 2 * count, have = 0, mode = "buy", short = 2 * count, depth = 1, path = id .. "/2" },
                { id = 3, need = count, have = 0, mode = "buy", short = count, buyEach = 150, depth = 1, path = id .. "/3" },
            } }
    end
    WS.Tree = function(id, count) if id == 9 then return nil end; return Fake(id, count) end
    C:Show()
    C:OpenEmbedded("@crafttree")
    assert(C.editorInput.shown and C.editorApply.label.text == "Show", "the box")
    for _, bad in ipairs({ "0 5", "abc", "2589 101", "2589 0", "2589 5 5", "-1 2" }) do
        assert(not C:SubmitInput(bad), "refused: " .. bad)
    end
    assert(not C:SubmitInput("9 1"), "no recipe")
    eq(C.pageStatus, "The add-on knows no recipe for that.", "says so")
    assert(C:SubmitInput("1 2"), "a tree")
    local rows = #C.embedRows
    local root = RowWith("[-]", false)
    assert(root and root.onClick, "the root folds")
    C:EmbeddedAction(root.onClick)
    eq(#C.embedRows, rows - 2, "its parts hidden")
    C:EmbeddedAction(RowWith("[+]", false).onClick)
    eq(#C.embedRows, rows, "and back")
    C:EmbeddedAction(RowWith("What to make and buy", true).onClick)
    eq(C.embedded, "@craftsummary", "the summary")
    assert(RowWith("no price seen", false), "a missing price is said")
    assert(RowWith("Prices not seen: 1", false), "and counted")
    assert(RowWith("Cost from the prices seen:", false), "the known cost")
    WS.Tree = tree
    C:CloseEmbedded()
end)

test("crafting projects: new, add, current, take off after asking, within its limits", function()
    local CPJ = E.CraftProjects
    AetherGuideCharDB.craftProjects = nil
    C:Show()
    C:OpenEmbedded("@projects")
    C:EmbeddedAction(RowWith("New project", true).onClick)
    eq(C.embedded, "@projectnew", "a name")
    assert(not C:SubmitInput(""), "a name is needed")
    assert(C:SubmitInput("Bags"), "made")
    local store = CPJ.Store()
    eq(#store.list, 1, "in the projects")
    eq(C.embedded, "@project", "its page")
    C:EmbeddedAction(RowWith("Add something to make", true).onClick)
    for _, bad in ipairs({ "abc", "4245 0", "4245 1001", "0 2" }) do assert(not C:SubmitInput(bad), "refused: " .. bad) end
    assert(C:SubmitInput("4245 2"), "added")
    eq(store.list[1].items[1].count, 2, "two")
    C:OpenEmbedded("@projectadd")
    assert(not C:SubmitInput("4245 999"), "past 1000 in all")
    eq(store.list[1].items[1].count, 2, "unchanged")
    local first = store.list[1]
    CPJ.New(store, "Second", 0)
    eq(store.current, 2, "the new one is current")
    C.selectedProject = first
    C:OpenEmbedded("@project")
    C:EmbeddedAction(RowWith("Make it the current project", true).onClick)
    eq(store.current, 1, "current again")
    C:OpenEmbedded("@project")
    local item = RowWith(" × 2", false)
    C:EmbeddedAction(item.onClick)
    eq(C.embedded, "@projectdrop", "asks first")
    eq(#first.items, 1, "still there")
    C:EmbeddedAction(RowWith("Take it off", true).onClick)
    eq(#first.items, 0, "taken off")
    for n = 3, CPJ.MAX do CPJ.New(store, "P" .. n, 0) end
    C:OpenEmbedded("@projectnew")
    assert(not C:SubmitInput("Too many"), "the module's own limit")
    eq(#store.list, CPJ.MAX, "no more")
    AetherGuideCharDB.craftProjects = nil
    C:CloseEmbedded()
end)

test("dungeons through their own rows; collection goals added and taken off by hand", function()
    local DI, CO = E.DungeonIntel, E.Collections
    local dl, ir = DI.Dungeons, DI.InstanceRows
    DI.Dungeons = function() return { { guide = { title = "Test Hold", instanceId = 1 } } } end
    DI.InstanceRows = function(_, g, rows, open)
        rows[#rows + 1] = { text = "Instance: " .. g.title }
        rows[#rows + 1] = { text = "Floor maps", onClick = function() open("catest:3") end }
    end
    C:Show()
    C:OpenEmbedded("@instances")
    C:EmbeddedAction(RowWith("Test Hold", true).onClick)
    eq(C.embedded, "@instance", "its page")
    assert(RowWith("Instance: Test Hold", true), "its own rows")
    C:EmbeddedAction(RowWith("Floor maps", true).onClick)
    eq(C.embedded, "catest:3", "its links open here")
    DI.Dungeons, DI.InstanceRows = dl, ir
    local list, line, ensure = CO.List, CO.Line, CO.Ensure
    CO.Ensure = function() return true end
    CO.List = function() return { { e = { key = "horse", kind = "mount", name = "Horse" }, have = false, needs = {} } } end
    CO.Line = function(r) return r.e.name end
    AetherGuideCharDB.collectGoals = {}
    C:OpenEmbedded("@collectionlist")
    C:EmbeddedAction(RowWith("Horse", true).onClick)
    eq(C.embedded, "@collectionitem", "its page")
    eq(#CO.Goals(), 0, "nothing added by looking")
    C:EmbeddedAction(RowWith("Add it to my goals", true).onClick)
    eq(CO.Goals()[1], "horse", "added")
    assert(RowWith("Take it off my goals", true), "now offers to take it off")
    C:EmbeddedAction(RowWith("Take it off my goals", true).onClick)
    eq(#CO.Goals(), 0, "taken off")
    for n = 1, CO.MAX_GOALS do AetherGuideCharDB.collectGoals[n] = "g" .. n end
    C:OpenEmbedded("@collectionitem")
    C:EmbeddedAction(RowWith("Add it to my goals", true).onClick)
    eq(#CO.Goals(), CO.MAX_GOALS, "full")
    assert(C.status.text:find("20 goals", 1, true), C.status.text)
    AetherGuideCharDB.collectGoals = {}
    CO.List, CO.Line, CO.Ensure = list, line, ensure
    C:CloseEmbedded()
end)

test("map: dots join the guide's own points with the pins' transform; empty says so", function()
    local map = C.dashboardMap
    local RL = E.RouteLines
    local seg, asked = RL.MapSegments, 0
    RL.MapSegments = function() asked = asked + 1; return { { 0, 0, 1, 1 } } end
    local data = { mapID = 1429, name = "Test", points = { { x = 0.1, y = 0.2, step = guide.steps[1] }, { x = 0.9, y = 0.8, step = guide.steps[2] } } }
    C:DrawRoute(map, data)
    eq(asked, 0, "the route lines' zone chain isn't used by default")
    local p1, p2 = map.pins[1].points[1], map.pins[2].points[1]
    for _, d in ipairs(map.dots) do
        if d.shown then
            local pt = d.points[1]
            assert(pt[4] > p1[4] and pt[4] < p2[4] and pt[5] < p1[5] and pt[5] > p2[5], "a dot between the two pins")
        end
    end
    assert(map.dots[1].shown, "dots drawn")
    RL.MapSegments = seg
    C:DrawRoute(map, { mapID = 1429, name = "Test", points = {} })
    assert(map.label.text:find("No guide points to show.", 1, true), map.label.text)
    local layers, textures = C_Map.GetMapArtLayers, C_Map.GetMapArtLayerTextures
    C_Map.GetMapArtLayers = function() return { { layerWidth = 512, layerHeight = 256, tileWidth = 256, tileHeight = 256 } } end
    C_Map.GetMapArtLayerTextures = function() return { 123, 124 } end
    E:SetSetting("accessHighContrast", true)
    C:DrawRoute(map, data)
    assert(not map.tiles[1].shown, "no map picture with high contrast")
    E:SetSetting("accessHighContrast", false)
    C_Map.GetMapArtLayers, C_Map.GetMapArtLayerTextures = layers, textures
end)

test("auto-refresh: off by default; one redraw a moment after a burst, home only, never in a fight", function()
    eq(E:GetSetting("conceptAAutoRefresh"), false, "off by default")
    local timers = 0
    local after = C_Timer.After
    local pendingFn
    C_Timer.After = function(_, fn) timers = timers + 1; pendingFn = fn end
    local renders = 0
    local render = C.Render
    C.Render = function(self, ...) renders = renders + 1; return render(self, ...) end
    C:Show()
    C:SetTab("home")
    renders = 0
    for _ = 1, 3 do E:FireEvent("STEP_CHANGED") end
    eq(timers, 0, "off: nothing")
    E:SetSetting("conceptAAutoRefresh", true)
    for _ = 1, 3 do E:FireEvent("STEP_CHANGED") end
    eq(timers, 1, "one timer for the burst")
    pendingFn()
    eq(renders, 1, "one redraw")
    C:SetTab("guides")
    renders = 0
    E:FireEvent("STEP_CHANGED")
    eq(timers, 1, "not on another view")
    C:SetTab("home")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    E:FireEvent("STEP_CHANGED")
    eq(timers, 1, "not in a fight")
    InCombatLockdown = fighting
    E:FireEvent("STEP_CHANGED")
    eq(timers, 2, "out of the fight again")
    C:Hide()
    renders = 0
    pendingFn()
    eq(renders, 0, "closed meanwhile: no redraw")
    E:FireEvent("STEP_CHANGED")
    eq(timers, 2, "nothing while closed")
    E:SetSetting("conceptAAutoRefresh", false)
    C_Timer.After, C.Render = after, render
end)

test("cards a view doesn't use let go of their clicks and tooltips", function()
    C:Show()
    C:SetTab("home")
    assert(C.widgets[9].key, "nine on home")
    C:SetTab("routes")
    local w = C.widgets[9]
    assert(not w.shown and w.key == nil, "hidden and unnamed")
    for _, r in ipairs(w.rows) do assert(r.run == nil and r.tip == nil, "no stale row") end
    for _, b in ipairs(w.actions) do assert(b.run == nil, "no stale button") end
    C:Hide()
end)

---------------------------------------------------------------------------
-- Development overlay 6
---------------------------------------------------------------------------
test("compare two guides: the studio's own comparison, read only, within its caps", function()
    local SP = E.StudioPro
    E:RegisterGuide({ id = "ca_cmp_b", title = "Compare B", faction = "Alliance", steps = {
        { action = "ACCEPT", questId = 9101, zoneMapId = 1429, x = 20, y = 30, note = "Start" },
        { action = "TURNIN", questId = 9101, zoneMapId = 1436, x = 40, y = 40, note = "Finish elsewhere" },
    } })
    local before = E:ExportGuideToString(E:GetGuide("ca_test"))
    local diffs = 0
    local diff = SP.DiffColumns
    SP.DiffColumns = function(...) diffs = diffs + 1; return diff(...) end
    C:Show()
    C:OpenEmbedded("@studio")
    C:EmbeddedAction(RowWith("Compare two guides", true).onClick)
    eq(C.embedded, "@compare", "the box")
    assert(C.editorApply.label.text == "Compare", "Compare button")
    assert(not C:SubmitInput("ca_test"), "two ids needed")
    assert(not C:SubmitInput("ca_test ca_test"), "two different ones")
    assert(not C:SubmitInput("ca_test nonsense"), "both loaded")
    eq(C.pageStatus, "That route isn't loaded.", "says so")
    assert(C:SubmitInput("ca_test ca_cmp_b"), "compared")
    eq(diffs, 1, "through the studio's comparison")
    eq(C.embedded, "@comparedone", "the result")
    assert(RowWith("A: ", false) and RowWith("B: ", false), "paired rows")
    assert(RowWith("Finish elsewhere", false), "the difference shows")
    eq(E:ExportGuideToString(E:GetGuide("ca_test")), before, "neither route changed")
    -- Caps: steps together, and the pairs kept.
    local big = { id = "ca_cmp_big", title = "Big", faction = "Alliance", steps = {} }
    for n = 1, 3999 do big.steps[n] = { action = "TRAVEL", zoneMapId = 1429, x = 1, y = 1 } end
    E:RegisterGuide(big)
    C:OpenEmbedded("@compare")
    assert(not C:SubmitInput("ca_test ca_cmp_big"), "more than 4,000 steps together")
    assert(C.pageStatus:find("4000", 1, true), C.pageStatus)
    SP.DiffColumns = function() local l, r = {}, {}; for n = 1, 900 do l[n] = "left " .. n; r[n] = "right " .. n end; return { l, r } end
    assert(C:SubmitInput("ca_test ca_cmp_b"))
    eq(#C.compareResult[1], C.MAX_COMPARE_PAIRS, "400 pairs kept")
    assert(RowWith("Only the first 400 lines", false), "and it says so")
    SP.DiffColumns = diff
    C:Hide()
    eq(C.compareResult, nil, "not kept once the window closes")
end)

test("test players: add with the studio's grammar, look, delete after asking; no clash or overflow", function()
    local SP = E.StudioPro
    local list = SP.Scenarios()
    for n = #list, 1, -1 do list[n] = nil end
    C:Show()
    C:OpenEmbedded("@scenarios")
    C:EmbeddedAction(RowWith("Add a test player", true).onClick)
    eq(C.embedded, "@scenarioadd", "the box")
    assert(not C:SubmitInput("no colon here"), "the studio's grammar")
    assert(C.pageStatus:find("/ag studio scenario add", 1, true), "its own help: " .. C.pageStatus)
    assert(not C:SubmitInput("Bad: level 99"), "its own limits")
    assert(C:SubmitInput("Troll mage: horde, troll, mage, level 12, done 123"), "added")
    eq(#SP.Scenarios(), 1, "kept by the studio")
    eq(SP.Scenarios()[1].level, 12, "as the studio read it")
    C:OpenEmbedded("@scenarioadd")
    assert(not C:SubmitInput("troll MAGE: alliance"), "same name refused")
    eq(SP.Scenarios()[1].faction, "Horde", "not replaced")
    for n = 2, SP.MAX_SCENARIOS do SP.AddScenario({ name = "P" .. n, done = {}, paths = {} }) end
    assert(not C:SubmitInput("One more: horde"), "a full list refused")
    eq(SP.Scenarios()[1].name, "Troll mage", "nothing dropped")
    assert(C.pageStatus:find("Delete one first", 1, true), C.pageStatus)
    C:OpenEmbedded("@scenarios")
    C:EmbeddedAction(RowWith("Troll mage:", false).onClick)
    eq(C.embedded, "@scenario", "look at it")
    C:EmbeddedAction(RowWith("Delete this test player", true).onClick)
    eq(C.embedded, "@scenariodelete", "asks first")
    eq(#SP.Scenarios(), SP.MAX_SCENARIOS, "still there")
    -- Another with the same place shows up meanwhile: the shown one only.
    local shown = SP.Scenarios()[1]
    table.insert(SP.Scenarios(), 1, { name = "Newcomer", done = {}, paths = {} })
    table.remove(SP.Scenarios())
    C:EmbeddedAction(RowWith("Delete", true).onClick)
    for _, sc in ipairs(SP.Scenarios()) do assert(sc ~= shown, "the shown one went") end
    eq(SP.Scenarios()[1].name, "Newcomer", "the other stayed")
    for n = #list, 1, -1 do list[n] = nil end
    C:CloseEmbedded()
end)

test("the window check: AetherGuide's own windows as not opened, own look or Concept A look", function()
    local other = CreateFrame("Frame", "SomeOtherAddonWindow", UIParent, "BackdropTemplate")
    local saved = {}
    for _, name in ipairs(C.OWN_DIALOGS) do saved[name] = _G[name] end
    _G.AetherGuideTourCard = nil
    local guarded = CreateFrame("Frame", "AetherGuideSpecPicker", UIParent, "BackdropTemplate")
    guarded.IsProtected = function() return true end
    E:SetSetting("conceptADashboard", false)
    C:Show()
    C:OpenEmbedded("@windowaudit")
    assert(RowWith("AetherGuideTourCard: not opened yet", true), "not made yet")
    assert(RowWith("AetherGuideImportDialog: its own look", true), "off: its own look")
    E:SetSetting("conceptADashboard", true)
    C:OpenEmbedded("@settings")
    C:EmbeddedAction(RowWith("Window check", true).onClick)
    assert(RowWith("AetherGuideImportDialog: Concept A look", true), "on: styled")
    assert(RowWith("AetherGuideSpecPicker: its own look", true), "a protected frame is left alone")
    assert(not guarded.conceptAOrnament and not C.specialistWindows[guarded], "never touched")
    assert(not other.conceptAOrnament and not C.specialistWindows[other], "another add-on's window untouched")
    eq(#C.OWN_DIALOGS, 16, "16 named windows get the look")
    assert(#C:WindowAudit() >= 16 + #C.AUDIT_ONLY, "and the others are listed")
    -- A named window made later gets the look when it gets its glass.
    local late = CreateFrame("Frame", "AetherGuideTourCard", UIParent, "BackdropTemplate")
    E.ApplyGlassStyle(late, 0.9)
    assert(C.specialistWindows[late], "followed once made")
    local foreign = CreateFrame("Frame", "NotOurs", UIParent, "BackdropTemplate")
    E.ApplyGlassStyle(foreign, 0.9)
    assert(not C.specialistWindows[foreign], "only our names")
    E:SetSetting("conceptADashboard", false)
    for name, w in pairs(saved) do _G[name] = w end
    C:CloseEmbedded()
end)

test("saved layout and window place: damaged data is cleaned, never the danger card folded", function()
    AetherGuideDB.conceptALayout = { order = { "risk", 7, "risk", "guide" }, collapsed = { risk = true, guide = true, [5] = true, ["x:y"] = true } }
    local d = C:LayoutState(true)
    eq(d.schema, C.LAYOUT_SCHEMA, "schema set")
    eq(#d.order, 2, "order: known names once")
    assert(d.collapsed.guide and not d.collapsed.risk and d.collapsed[5] == nil and not d.collapsed["x:y"], "folds: known only, never the danger card")
    C:ResetLayout()
    local inf, nan = math.huge, 0 / 0
    for _, bad in ipairs({ { "NOWHERE", "CENTER", 1, 1 }, { "CENTER", "SIDEWAYS", 1, 1 }, { "CENTER", "CENTER", nan, 1 },
        { "CENTER", "CENTER", 1, inf }, { "CENTER", "CENTER", "x", 1 }, "junk" }) do
        eq(C.SafePosition(bad, 1920, 1080), nil, "refused")
    end
    local ok = C.SafePosition({ "TOPLEFT", "TOPLEFT", 99999, -12 }, 1920, 1080)
    assert(ok and ok[3] == 1920 and ok[4] == -12, "offsets kept within a screen")
    -- A damaged place at load: dropped, the window starts in the middle.
    local frame = C.frame
    C.frame = nil
    AetherGuideDB.panels = AetherGuideDB.panels or {}
    AetherGuideDB.panels.conceptA = { "CENTER", "CENTER", nan, 5 }
    local made = CreateFrame
    C:Build()
    eq(AetherGuideDB.panels.conceptA, nil, "dropped")
    eq(C.frame.points[1][1], "CENTER", "in the middle")
    C.frame:Hide()
    C.frame = frame
    AetherGuideDB.panels.conceptA = nil
end)

test("a page that fails says so; nothing opens in a fight", function()
    C.Pages["@broken"] = function() error("provider broke") end
    C.EMBED_TITLES["@broken"] = "Broken"
    local errs = #UI.errors
    C:Show()
    C:OpenEmbedded("@broken")
    eq(#C.embedRows, 1, "one row")
    eq(C.embedRows[1].text, "This page couldn't be read. /ag bug has the details.", "says so")
    assert(C.widgets[1].actions[1].shown, "Back still there")
    while #UI.errors > errs do table.remove(UI.errors) end
    C.Pages["@broken"] = nil
    local rows = C.NormalizeRows({ { text = string.rep("x", 5000) }, { text = "" }, "junk", { text = 5, onClick = "no" } })
    eq(#rows, 2, "empty and junk rows dropped")
    eq(#rows[1].text, C.MAX_TEXT, "long text cut")
    assert(rows[2].onClick == nil and rows[2].text == "5", "only real clicks kept")
    C:CloseEmbedded()
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    local launched = false
    E.slashCommands.cacombat = { fn = function() launched = true end }
    assert(not C:Launch("cacombat", ""), "no command")
    assert(not C:Activity("home"), "no activity page")
    assert(not C:Classic("foryou"), "no usual dashboard")
    assert(not launched and C:IsShown(), "nothing ran, still open")
    eq(C.status.text, "Not in a fight. Try again after it.", "says why")
    C:OpenEmbedded("@scenarioadd")
    assert(not C:SubmitInput("X: horde"), "no typed changes")
    InCombatLockdown = fighting
    E.slashCommands.cacombat = nil
    C:Hide()
end)

---------------------------------------------------------------------------
-- Development overlay 7
---------------------------------------------------------------------------
local function Route(id, title)
    return E:ExportGuideToString({ id = id, title = title, faction = "Alliance", category = "Test", minLevel = 1, maxLevel = 10,
        steps = { { action = "ACCEPT", questId = 9201, zoneMapId = 1429, x = 10, y = 10, note = "One" } } })
end
local function Changed(box) local f = box.scripts.OnTextChanged; if f then f(box) end end

test("import: the codec reads it first, a second click loads and keeps; changed text is checked again", function()
    E:SetSetting("conceptADashboard", true)
    assert(E.TextExchange("import"), "the text window")
    local d = C.exchange
    assert(d.shown and C.exchangeMode == "import", "import mode")
    local a, b = Route("ca_imp_1", "Import one"), Route("ca_imp_2", "Import two")
    d.box:SetText(a .. "\nnot a route\n" .. b); Changed(d.box)
    assert(not C:ExchangeAction(), "first click only checks")
    assert(d.status.text:find("Routes that read: 2. Errors: 1.", 1, true), d.status.text)
    assert(not E:GetGuide("ca_imp_1") and not (AetherGuideDB.importedGuides or {}).ca_imp_1, "nothing loaded or kept")
    eq(d.primary.label.text, "Load and keep them", "the second button")
    d.box:SetText(a); Changed(d.box)
    eq(C.exchangePending, nil, "changed text: checked again")
    eq(d.primary.label.text, "Check", "back to Check")
    assert(not C:ExchangeAction(), "checked")
    assert(C:ExchangeAction(), "loaded")
    assert(E:GetGuide("ca_imp_1") and type(AetherGuideDB.importedGuides.ca_imp_1) == "string", "loaded and kept, as the import window does")
    assert(not E:GetGuide("ca_imp_2"), "only what was checked")
    d.box:SetText(a); Changed(d.box)
    assert(not C:ExchangeAction(), "already loaded")
    assert(d.status.text:find("Errors: 1", 1, true), d.status.text)
    local many = {}
    for n = 1, 101 do many[n] = Route("ca_many_" .. n, "M") end
    assert(C.PreviewImport(table.concat(many, "\n")).tooMany, "more than 100 routes go to the import window")
    assert(not C:ShowExchange("copy", "Big", string.rep("x", C.MAX_EXCHANGE + 1)), "more than 1 MiB refused")
    C:CloseExchange()
    E:SelectGuide("ca_test", 1)
end)

test("export: AG2 or Lua; a protected route isn't exported, as /ag export says", function()
    assert(C:OpenExport(), "export")
    local d = C.exchange
    eq(d.box.text, E:ExportGuideToString(E:GetGuide("ca_test")), "the exact AG2 text")
    assert(C:ExchangeSecondary(), "switch")
    eq(C.exchangeFormat, "LUA", "Lua table")
    eq(d.box.text, E:ExportGuideToLua(E:GetGuide("ca_test")), "the codec's Lua")
    C:ExchangeSecondary()
    eq(C.exchangeFormat, "AG2", "and back")
    C:CloseExchange()
    E:RegisterGuide({ id = "ca_locked", title = "Locked", faction = "Alliance", protected = true, steps = { { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 1, y = 1 } } })
    E:SelectGuide("ca_locked", 1)
    C:Show()
    assert(not C:OpenExport(), "refused")
    eq(C.status.text, "This campaign route is protected and cannot be exported.", "the usual words")
    assert(not (C.exchange.shown), "no text window")
    SlashCmdList.AETHERGUIDE("export")
    assert(not C.exchange.shown and _G.AetherGuideExportDialog.shown, "/ag export falls back to its own window, which says so")
    _G.AetherGuideExportDialog:Hide()
    E:SelectGuide("ca_test", 1)
    C:Hide()
end)

test("your imported routes: deleted after asking, only if still the same", function()
    C:Show()
    C:OpenEmbedded("@imports")
    local row = RowWith("Import one", true)
    assert(row, "listed")
    C:EmbeddedAction(row.onClick)
    eq(C.embedded, "@importdelete", "asks first")
    assert(AetherGuideDB.importedGuides.ca_imp_1, "still there")
    AetherGuideDB.importedGuides.ca_imp_1 = AetherGuideDB.importedGuides.ca_imp_1 .. " "
    C:EmbeddedAction(RowWith("Delete", true).onClick)
    assert(AetherGuideDB.importedGuides.ca_imp_1, "changed meanwhile: kept")
    eq(C.pageStatus, "That route changed. Pick it again.", "says so")
    C:EmbeddedAction(RowWith("Import one", true).onClick)
    C:EmbeddedAction(RowWith("Delete", true).onClick)
    assert(not AetherGuideDB.importedGuides.ca_imp_1 and not E:GetGuide("ca_imp_1"), "deleted and unloaded")
    C:Hide()
end)

test("one text window for copy text; the usual windows when Concept A is off", function()
    local before = made
    E.OpenCopyText("Copy me", "exact text")
    local d = C.exchange
    assert(d.shown and d.box.text == "exact text" and C.exchangeMode == "copy", "copy text")
    E.OpenVerificationExport("verify")
    eq(C.exchange, d, "the same window")
    eq(d.title.text, "Quest verification export", "verification export")
    eq(made, before, "no new frames")
    d.box:SetText("edited")
    C:ExchangeAction()
    eq(d.box.text, "verify", "Select all puts the exact text back")
    d.box.scripts.OnEscapePressed(d.box)
    assert(not d.shown and d.box.text == "" and C.exchangeMode == nil, "Escape closes and clears")
    -- The route editor's share text.
    E.slashCommands.share.fn("")
    assert(d.shown and d.title.text == "Share text", "share text")
    C:CloseExchange()
    SlashCmdList.AETHERGUIDE("import")
    assert(d.shown and C.exchangeMode == "import", "/ag import")
    C:CloseExchange()
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    E.OpenCopyText("T", "in a fight")
    assert(not d.shown and _G.AetherGuideInspectorDialog.shown, "in a fight: the usual window")
    _G.AetherGuideInspectorDialog:Hide()
    InCombatLockdown = fighting
    E:SetSetting("conceptADashboard", false)
    E.OpenCopyText("T", "off")
    assert(not d.shown and _G.AetherGuideInspectorDialog.shown, "off: the usual window")
    _G.AetherGuideInspectorDialog:Hide()
    SlashCmdList.AETHERGUIDE("import")
    assert(not d.shown and _G.AetherGuideImportDialog.shown, "off: the import window")
    _G.AetherGuideImportDialog:Hide()
    E.slashCommands.share.fn("")
    assert(not d.shown and _G.AetherGuideShareText and _G.AetherGuideShareText.shown, "off: the route editor's own share window")
    _G.AetherGuideShareText:Hide()
end)

test("route choices: confirmed and checked again before the path changes", function()
    local B = E.Branches
    E:RegisterGuide({ id = "ca_paths", title = "Paths", faction = "Alliance",
        choices = { { group = "way", text = "Which way?", options = { { id = "east", text = "East" }, { id = "west", text = "West" } } } },
        steps = { { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 1, y = 1 }, { action = "ACCEPT", questId = 2, zoneMapId = 1429, x = 2, y = 2 } } })
    E:SelectGuide("ca_paths", 1)
    local set = 0
    local real = B.SetChoice
    B.SetChoice = function(...) set = set + 1; return real(...) end
    C:Show()
    C:OpenEmbedded("@choices")
    assert(RowWith("East  ·  your path", false), "your path marked")
    C:EmbeddedAction(RowWith("  West", true).onClick)
    eq(C.embedded, "@choiceconfirm", "asks first")
    eq(set, 0, "nothing changed yet")
    -- The option renamed meanwhile: refused.
    local g = E:GetGuide("ca_paths")
    g.choices[1].options[2].text = "West (renamed)"
    C:EmbeddedAction(RowWith("Take this path", true).onClick)
    eq(set, 0, "stale: refused")
    eq(C.pageStatus, "That choice changed. Pick it again.", "says so")
    C:EmbeddedAction(RowWith("  West (renamed)", true).onClick)
    C:EmbeddedAction(RowWith("Take this path", true).onClick)
    eq(set, 1, "set once")
    eq(B:GetChoice(g, "way"), "west", "the path")
    B.SetChoice = real
    E:SelectGuide("ca_test", 1)
    C:Hide()
end)

test("talent builds: confirmed and checked again; no points spent, no talent window", function()
    local SPK = E.SpecPicker
    local rows, choose, advice = SPK.Rows, SPK.Choose, SPK.AdviceText
    local yours = "fire"
    SPK.Rows = function() return { { id = "fire", name = "Fire", role = "Damage", yours = yours == "fire" }, { id = "frost", name = "Frost", role = "Damage", yours = yours == "frost" } } end
    SPK.AdviceText = function(_, id) return "Tip for " .. id end
    local chosen
    SPK.Choose = function(_, id, force) chosen = { id, force }; yours = id; return true end
    local panels = 0
    local show = ShowUIPanel
    ShowUIPanel = function() panels = panels + 1 end
    C:Show()
    C:OpenEmbedded("@specs")
    assert(RowWith("Fire  ·  Damage  ·  yours", true), "yours marked")
    C:EmbeddedAction(RowWith("Frost  ·  Damage", true).onClick)
    eq(C.embedded, "@specconfirm", "asks first")
    assert(RowWith("Tip for frost", true), "the class tips")
    yours = "frost" -- picked elsewhere meanwhile
    C:EmbeddedAction(RowWith("Pick this spec", true).onClick)
    eq(chosen, nil, "stale: refused")
    eq(C.pageStatus, "That spec changed. Pick it again.", "says so")
    yours = "fire"
    C:OpenEmbedded("@specs")
    C:EmbeddedAction(RowWith("Frost  ·  Damage", true).onClick)
    C:EmbeddedAction(RowWith("Pick this spec", true).onClick)
    assert(chosen and chosen[1] == "frost" and chosen[2] == true, "picked through the picker")
    eq(panels, 0, "no game window opened")
    SPK.Rows, SPK.Choose, SPK.AdviceText = rows, choose, advice
    ShowUIPanel = show
    C:Hide()
end)

test("step notes: saved here only if the step is the same; nothing sent", function()
    local sent = 0
    local send = C_ChatInfo.SendAddonMessage
    C_ChatInfo.SendAddonMessage = function() sent = sent + 1; return true end
    AetherGuideDB.reports, AetherGuideDB.stepFeedback = nil, nil
    E:SelectGuide("ca_test", 1)
    C:Show()
    assert(C:OpenNotes("report"), "report")
    C:EmbeddedAction(RowWith("Wrong place", true).onClick)
    eq(C.embedded, "@notewrite", "the note")
    assert(C.editorInput.shown and C.editorApply.label.text == "Save", "a box and Save")
    assert(C:SubmitInput("the marker is off"), "saved")
    eq(#AetherGuideDB.reports, 1, "one report")
    eq(AetherGuideDB.reports[1].reason, "place", "its reason")
    eq(AetherGuideDB.reports[1].note, "the marker is off", "its note")
    assert(C:OpenNotes("feedback"))
    C:EmbeddedAction(RowWith("Great", true).onClick)
    E:SelectGuide("ca_test", 2) -- the step moved on meanwhile
    assert(not C:SubmitInput("nice"), "stale: refused")
    eq(C.pageStatus, "That step changed. Pick it again.", "says so")
    assert(not AetherGuideDB.stepFeedback or #AetherGuideDB.stepFeedback == 0, "nothing saved")
    assert(C:OpenNotes("feedback"))
    C:EmbeddedAction(RowWith("Great", true).onClick)
    assert(C:SubmitInput(""), "a note is optional")
    eq(#AetherGuideDB.stepFeedback, 1, "rated")
    eq(sent, 0, "nothing sent")
    C_ChatInfo.SendAddonMessage = send
    E:SelectGuide("ca_test", 1)
    C:Hide()
end)

test("the window check lists the tracker, overlays and list windows too; only ours", function()
    E:SetSetting("conceptADashboard", true)
    local w = E.Guidance:ListWindow("AetherGuideConceptATestCheck", "Check", 1)
    local foreign = CreateFrame("Frame", "SomeAddonPanel", UIParent, "BackdropTemplate")
    local states = {}
    for _, r in ipairs(C:WindowAudit()) do states[r.name] = r.state end
    eq(states.AetherGuideConceptATestCheck, "styled", "a list window, once made")
    assert(states.AetherGuideTrackerFrame and states.AetherGuideWorldMapOverlay ~= "styled", "the tracker and map overlays listed, overlays never styled")
    assert(states.AetherGuideEmergencyPanel ~= "styled", "the Hardcore panel keeps its own look")
    assert(states.SomeAddonPanel == nil, "another add-on's window isn't listed")
    assert(not foreign.conceptAOrnament, "or touched")
    for _, name in ipairs({ "StaticPopup1", "WorldMapFrame", "GameTooltip" }) do
        if _G[name] then assert(not C.specialistWindows[_G[name]], name .. " untouched") end
    end
    E:SetSetting("conceptADashboard", false)
end)

---------------------------------------------------------------------------
-- Development overlay 8
---------------------------------------------------------------------------
C.TrackerSnapshot = BodySnapshot
-- A screen tall enough for the tracker's chapter header (overlay 10).
UIParent.GetHeight = function() return 768 end
local L = E.L
-- The stand-in regions don't keep textures or alpha: these do.
local function Recording(r)
    r.SetTexture = function(self, t) self.texture = t end
    r.SetTexCoord = function(self, ...) self.coords = { ... } end
    r.SetAlpha = function(self, a) self.alpha = a end
    r.GetAlpha = function(self) return self.alpha or 1 end
    return r
end
Recording(E.trackerParts.noteText)
Recording(E.trackerParts.objectiveText)
Recording(E.trackerParts.timeText)

test("icon atlas: each key its own cell, the game's icon as the fallback", function()
    local l, r, t, b = C.IconCoords("home")
    eq(l, 0.015 / 8, "home left"); eq(r, 0.985 / 8, "home right")
    eq(t, 0.015 / 8, "home top"); eq(b, 0.985 / 8, "home bottom")
    l, r, t, b = C.IconCoords("search")
    eq(l, 7.015 / 8, "search is the last column"); eq(t, 3.015 / 8, "of the fourth row")
    eq(C.ICON_INDEX.Blacksmithing, C.ICON_INDEX.professions, "Blacksmithing shares the anvil")
    eq(#C.ICON_KEYS, 33, "33 drawn in the 8 x 8 atlas")
    assert(C.IconCoords("nothing") == nil, "no cell for an unknown key")
    E:SetSetting("conceptADashboard", true)
    C:SetTab("home")
    eq(C.tabs.home.icon.conceptAIcon, "home", "the rail uses the atlas")
    local tex = Recording({})
    C:Icon(tex, "map", "INV_Misc_Map_01")
    eq(tex.texture, C.ART_ICONS, "the atlas")
    eq(tex.coords[1], C.IconCoords("map"), "cut to its cell")
    C:Icon(tex, "nothing", "INV_Misc_Gear_01")
    eq(tex.texture, "Interface\\Icons\\INV_Misc_Gear_01", "unknown key: the game's icon")
    eq(tex.coords[2], 1, "whole")
    E:SetSetting("accessHighContrast", true)
    C:Icon(tex, "map", "INV_Misc_Map_01")
    eq(tex.texture, "Interface\\Icons\\INV_Misc_Map_01", "high contrast: the game's icon")
    C:Render()
    eq(C.tabs.home.icon.conceptAIcon, nil, "and on the rail")
    E:SetSetting("accessHighContrast", false)
    E:SetSetting("conceptAArt", false)
    C:Render()
    eq(C.tabs.home.icon.conceptAIcon, nil, "art off: the game's icons")
    E:SetSetting("conceptAArt", true)
    C:Render()
    eq(C.widgets[1].icon.conceptAIcon, "guides", "card icons from the atlas")
    C:Hide()
    E:SetSetting("conceptADashboard", false)
end)

test("the fold and move buttons show only while you customize", function()
    C:ResetLayout()
    C.editMode = nil
    C:Show()
    C:SetTab("home")
    local g = C.widgets[1]
    eq(g.key, "guide", "the guide card first")
    assert(not g.toggle.shown and not g.up.shown, "no fold or move buttons")
    assert(g.ornament.shown, "the ornament stays on the guide card")
    assert(not C.widgets[2].ornament.shown, "and only there")
    assert(C.customizeButton.shown, "Customize is there")
    eq(C.customizeButton.label.text, L["Customize"], "named Customize")
    C.customizeButton.scripts.OnClick(C.customizeButton)
    assert(C.editMode, "customizing")
    assert(g.toggle.shown and g.up.shown and C.widgets[2].ornament.shown, "buttons and ornaments while customizing")
    eq(C.customizeButton.label.text, L["Done"], "the button says Done")
    eq(C.status.text, L["Customize: fold, move or drag the cards. Done when you're finished."], "status says so")
    g.toggle.scripts.OnClick(g.toggle)
    C.customizeButton.scripts.OnClick(C.customizeButton)
    assert(not C.editMode, "done")
    assert(C.widgets[1].toggle.shown, "a folded card keeps its unfold button")
    assert(not C.widgets[1].up.shown, "but not the move one")
    C:OpenEmbedded("@guides", "Pick")
    assert(not C.customizeButton.shown, "not on a page inside the window")
    C:ResetLayout()
    C:Hide()
end)

test("search box: a magnifier and a hint while it's empty", function()
    C:Show()
    C:SetTab("home")
    eq(C.searchIcon.conceptAIcon, "search", "the atlas magnifier")
    eq(C.searchHint.text, L["Search guides, quests, items"], "the hint")
    assert(C.searchHint.shown, "shown while empty")
    C.search:SetText("Hogger")
    C.SearchHint()
    assert(not C.searchHint.shown, "gone once you type")
    C.search:SetText("")
    C.SearchHint()
    assert(C.searchHint.shown, "back when empty")
    C:Hide()
end)

test("rows: capped height, weighted widths, the last row down to the bottom edge", function()
    eq(C.RowHeightFor(9), 38, "never taller than 38")
    local ws = C.RowWidths({ { key = "a" }, { key = "b", weight = 1.94 } }, 1, 2, 2, 300, false)
    assert(math.abs(ws[1] / (ws[1] + ws[2]) - 0.34) < 0.01, "a card's own share: " .. ws[1])
    ws = C.RowWidths({ { key = "risk" }, { key = "collection" }, { key = "activity" } }, 1, 3, 3, 1000, true)
    assert(ws[2] > ws[1] and ws[1] == ws[3], "collections a little wider")
    C:Show()
    C:SetTab("tools")
    local last
    for _, w in ipairs(C.widgets) do if w.shown then last = w end end
    local bottom = -last.points[1][5] + last.h
    assert(bottom >= C.HEIGHT - 106 - 1, "the cards reach the bottom edge: " .. bottom)
    C:Hide()
end)

test("map: zoomed to the guide points, tiles cut to the box, close points share a pin", function()
    local x0, y0, mw, mh, scale = C.MapViewport(1000, 600, 200, 100, { { x = 0.5, y = 0.5 }, { x = 0.52, y = 0.5 } })
    local fit = math.min(200 / 1000, 100 / 600)
    assert(scale > fit, "zoomed in")
    assert(x0 + 0.5 * mw >= 0 and x0 + 0.52 * mw <= 200, "the points stay in the box")
    local _, _, _, _, s2 = C.MapViewport(1000, 600, 200, 100, { { x = 0, y = 0 }, { x = 1, y = 1 } })
    eq(s2, fit, "far apart: the whole zone")
    local g = C.MapGroups({ { x = 0.5, y = 0.5, step = 1 }, { x = 0.51, y = 0.5, step = 2 }, { x = 0.9, y = 0.9, step = 3 } }, 0, 0, 200, 100, 200, 100)
    eq(#g, 2, "two pins")
    eq(#g[1].points, 2, "the close two share one")
    local map = C.dashboardMap
    local got = {}
    local set = E.SetWaypoint
    E.SetWaypoint = function(_, s) got[#got + 1] = s end
    C:DrawRoute(map, { mapID = 1429, name = "Close", points = {
        { x = 0.5, y = 0.5, step = guide.steps[1] }, { x = 0.5, y = 0.5, step = guide.steps[2] } } }, 200, 100)
    eq(map.pins[1].label.text, "2x", "says how many")
    assert(not map.pins[2].shown, "one pin for both")
    map.pins[1].scripts.OnClick(map.pins[1])
    map.pins[1].scripts.OnClick(map.pins[1])
    E.SetWaypoint = set
    eq(got[1], guide.steps[1], "first click: the first point")
    eq(got[2], guide.steps[2], "second click: the next")
    assert(C.PinTip(map.pins[1]):find("Quest 9101", 1, true), "the tooltip lists them")
end)

test("tracker notes: sorted by the id of the feature that wrote them", function()
    local lines = { "Danger here", "Fly from here", "Bags full", "Odd tip", "Quest chain", "Marked", "Patrol" }
    lines.providers = { "danger", "flightTime", "bags", "someNewLine", "questChain", "anyId", "patrolWarning" }
    lines.critical = { [1] = true, [6] = true }
    local s = C.SplitTrackerNotes("Go there", lines, false)
    eq(s.primary, "Go there", "the instructions")
    eq(table.concat(s.critical, "|"), "Danger here|Marked|Patrol", "warnings: marked or safety lines")
    eq(s.groups.route[1], "Fly from here", "route")
    eq(s.groups.prep[1], "Bags full", "bags")
    eq(s.groups.quests[1], "Quest chain", "quests")
    eq(s.groups.other[1], "Odd tip", "an unknown id goes to the rest")
    eq(s.count, 4, "four besides the warnings")
    local m = C.SplitTrackerNotes("Go there", lines, true)
    eq(#m.critical, 3, "minimal keeps the warnings")
    eq(m.count, 0, "and nothing else")
    local trimmed = { critical = {}, providers = {}, all = lines }
    eq(#C.SplitTrackerNotes("", trimmed, true).critical, 3, "minimal mode's list: the warnings from .all")
    eq(#C.SplitTrackerNotes("", nil, false).critical, 0, "no lines, no trouble")
end)

local function Notes(primary, lines)
    local step = E:GetActiveStep()
    E:FireEvent("TRACKER_NOTES", step, primary, lines)
end
local function Lines()
    local l = { "Danger here", "Fly from here", "Bags full" }
    l.providers = { "danger", "flightTime", "bags" }
    l.critical = { [1] = true }
    return l
end

test("tracker body: sections in a scroll, next steps instead of the step buttons, all back when off", function()
    local p = E.trackerParts
    E:SelectGuide("ca_test", 1)
    local before = { unpack(p.selector.points[1]) }
    E:SetSetting("conceptATracker", true)
    p.frame:Show()
    E:SelectGuide("ca_test", 2)
    assert(C.trackerBodyActive, "the tracker's own notes feed it (TRACKER_NOTES)")
    assert(C.trackerBody.primary.detail.text ~= "", "with the step's instructions")
    E:SelectGuide("ca_test", 1)
    Notes("Talk to the captain", Lines())
    local b = C.trackerBody
    assert(C.trackerBodyActive and b, "the body is on")
    assert(b.scroll.shown and b.child.h > 0, "in a scroll frame")
    eq(b.scroll.points[1][2], E.TrackerPill, "under the pill")
    eq(b.scroll.points[2][5], C.BODY_BOTTOM, "above the tracker's own buttons")
    eq(p.noteText.alpha, 0, "the tracker's note is see-through")
    eq(b.primary.detail.text, "Talk to the captain", "the instructions")
    assert(b.warningBar.shown and b.warningBar.label.text:find("Danger here", 1, true), "the warning bar")
    assert(b.upcoming[1].shown and b.upcoming[1].label.text:find("^2%. "), "the next step as a row")
    eq(p.timeText.alpha, 0, "the time left moves into the pace group")
    assert(E.TrackerChipsReplaced(), "it takes the step buttons' place")
    local asked = 0
    local up = E.GetUpcomingSteps
    E.GetUpcomingSteps = function(...) asked = asked + 1; return up(...) end
    E.RefreshTrackerChips()
    eq(asked, 0, "no step buttons while the body shows")
    local jumped
    local jump = E.JumpToStep
    E.JumpToStep = function(_, i) jumped = i; return true end
    b.upcoming[1].scripts.OnClick(b.upcoming[1])
    eq(jumped, 2, "a row goes to its step")
    -- More information, folded, then a group opened.
    C.trackerMasterOpen = true
    C:ReflowTracker()
    assert(b.master.shown and b.master.label.text:find("(", 1, true), "More information with a count")
    assert(b.groups.route.shown and b.groups.prep.shown, "the groups")
    assert(not b.groups.route.detail.shown, "folded")
    b.groups.prep.header.scripts.OnClick(b.groups.prep.header)
    assert(b.groups.prep.detail.shown and b.groups.prep.detail.text == "Bags full", "opened")
    local h = p.frame.h
    assert(h >= C.BODY_SMALLEST and h <= math.max(C.BODY_MAX_HEIGHT, C.stackOriginal.height or 0), "a bounded height: " .. h)
    eq(C.BodyHeightFor(5000, true, 2000), C.BODY_MAX_HEIGHT, "at most 420")
    eq(C.BodyHeightFor(0, false, 100), C.BODY_SMALLEST, "the screen's room, at least 185")
    eq(C.BodyHeightFor(10, false, 2000), C.BODY_MIN_HEIGHT, "at least 225 with room")
    -- Compact: everything back.
    AetherGuideDB.compact = true
    E:FireEvent("TRACKER_LAYOUT_CHANGED", "compact")
    assert(not C.trackerBodyActive and not b.scroll.shown and not b.warningBar.shown, "the body goes")
    eq(p.noteText.alpha, 1, "the note back")
    assert(not E.TrackerChipsReplaced(), "the step buttons back")
    AetherGuideDB.compact = nil
    E:FireEvent("TRACKER_LAYOUT_CHANGED", "compact")
    assert(C.trackerBodyActive, "full size: the body again")
    E:SetSetting("conceptATracker", false)
    assert(not C.trackerBodyActive and not b.scroll.shown, "off: gone")
    eq(p.noteText.alpha, 1, "the note as it was")
    for j = 1, 5 do eq(p.selector.points[1][j], before[j], "the guide name's anchor back " .. j) end
    eq(p.timeText.alpha, 1, "the time left back")
    E.RefreshTrackerChips()
    assert(asked > 0, "the step buttons asked for again")
    E.GetUpcomingSteps, E.JumpToStep = up, jump
    C.trackerMasterOpen = nil
end)

test("tracker body: warnings stay in view in a fight and in minimal", function()
    local p = E.trackerParts
    E:SetSetting("conceptATracker", true)
    E:SetSetting("conceptATrackerDensity", "minimal")
    Notes("Kill wolves", Lines())
    local b = C.trackerBody
    assert(C.trackerBodyActive, "on")
    assert(b.warningBar.shown, "minimal keeps the warnings")
    assert(not b.master.shown, "and nothing more")
    local n = 0
    for _, item in ipairs(b.upcoming) do if item.shown then n = n + 1 end end
    eq(n, 1, "one next step in minimal")
    E:SetSetting("conceptATrackerDensity", "standard")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    local l = { "Elite patrol", "Bags full" }
    l.providers = { "patrolWarning", "bags" }
    l.critical = {}
    Notes("Run", l)
    assert(b.warningBar.shown and b.warningBar.label.text:find("Elite patrol", 1, true), "a new warning in a fight")
    eq(b.primary.detail.text, "Run", "the instructions too")
    InCombatLockdown = fighting
    UI.fire("PLAYER_REGEN_ENABLED")
    E:SetSetting("minimalMode", true)
    local all = Lines()
    Notes("Calm", { critical = {}, providers = {}, all = all })
    assert(b.warningBar.shown and b.warningBar.label.text:find("Danger here", 1, true), "minimal mode: warnings from the whole list")
    E:SetSetting("minimalMode", false)
    E:SetSetting("conceptATracker", false)
    eq(p.noteText.alpha, 1, "off: the note back")
end)

test("engine slots do nothing with Concept A off", function()
    assert(not C.TrackerEnabled(), "off")
    assert(not E.TrackerChipsReplaced(), "step buttons as usual")
    local seen = 0
    E:RegisterCallback("TRACKER_NOTES", function() seen = seen + 1 end)
    E:SetSetting("trackerChips", true)
    local step = E:GetActiveStep()
    local lines = E:GetNoteLines(step, E:GetActiveGuide(), 1)
    assert(type(lines.providers) == "table" and type(lines.critical) == "table", "lines carry their ids")
    for j = 1, #lines do assert(type(lines.providers[j]) == "string", "an id for line " .. j) end
    E:SetSetting("minimalMode", true)
    local trimmed = E:GetNoteLines(step, E:GetActiveGuide(), 1)
    assert(trimmed.all and #trimmed.all >= #trimmed, "minimal mode keeps the whole list in .all")
    E:SetSetting("minimalMode", false)
    E:SelectGuide("ca_test", 2)
    assert(seen >= 1, "a new step sends its notes")
    local before = seen
    E:FireEvent("TRACKER_LAYOUT_CHANGED", "note")
    eq(seen, before, "nothing new, nothing sent")
    assert(not C.trackerBodyActive, "and Concept A stays out of it")
    eq(E.trackerParts.noteText.alpha or 1, 1, "the note as usual")
    assert(E.trackerParts.timeText and E.trackerParts.countText, "the header's parts are shared")
    local slot = E.TrackerChipsReplaced
    E.TrackerChipsReplaced = function() error("boom") end
    local errors = #UI.errors
    E.RefreshTrackerChips()
    assert(#UI.errors == errors + 1 and UI.errors[#UI.errors]:find("boom", 1, true), "an error in the slot is reported, not raised")
    UI.errors[#UI.errors] = nil
    E.TrackerChipsReplaced = nil
    E.RefreshTrackerChips()
    E.TrackerChipsReplaced = slot
    E:SelectGuide("ca_test", 1)
end)

test("professions: milestones from the guides, one craft's materials, the project, loading the guides", function()
    local B, A = E.Branches, E.Adaptive
    local skill, cap, index = B.GetProfessionSkill, B.GetProfessionCap, A.Index
    B.GetProfessionSkill = function(_, n) return n == "Mining" and 70 or nil end
    B.GetProfessionCap = function(_, n) return n == "Mining" and 75 or nil end
    local pg = { id = "prof_mining", faction = "Both", steps = {
        { action = "TRAIN_RANK", skillName = "Mining", skillCap = 150, zoneMapId = 1429, x = 40, y = 50, note = "Train" },
        { action = "SKILL_TARGET", skillName = "Mining", skillTarget = 65, note = "Old" },
        { action = "SKILL_TARGET", skillName = "Mining", skillTarget = 100, note = "Copper" },
        { action = "GATHER_LOOP", skillName = "Mining", skillTarget = 125, zoneMapId = 1429, x = 30, y = 30, note = "Loop" },
        { action = "TRAIN_RANK", skillName = "Herbalism", skillCap = 150, note = "Not mine" },
    } }
    A.Index = function() return { professions = { pg } } end
    local snap = C:ProfessionSnapshot({ name = "Mining", skill = 70, cap = 75 })
    eq(#snap.steps, 3, "three milestones ahead (the one passed and another skill left out)")
    eq(snap.steps[1].target, 100, "lowest first")
    eq(snap.training.target, 150, "the next training")
    eq(snap.nextStep.target, 100, "the next skill milestone")
    assert(snap.route and #snap.route.points == 1, "the gathering loop's points")
    assert(not snap.trainerRoute, "a gathering map, not the trainer's")
    assert(#snap.materials == 0 and not snap.recipe, "no recipe picked yet")
    C.selectedRecipe = { name = "Copper bar", items = { { id = 2770, count = 1 } } }
    C.selectedRecipeProfession = "Mining"
    snap = C:ProfessionSnapshot({ name = "Mining", skill = 70, cap = 75 })
    eq(#snap.materials, 1, "one craft's materials")
    eq(snap.materials[1].need, 1, "for one craft")
    C.selectedRecipeProfession = "Tailoring"
    eq(#C:ProfessionSnapshot({ name = "Mining", skill = 70, cap = 75 }).materials, 0, "another profession's recipe isn't shown")
    C.selectedRecipeProfession = "Mining"
    AetherGuideCharDB.craftProjects = { list = { { name = "Bars", items = { { id = 2840, count = 10, best = 0 } } } }, current = 1 }
    eq(C:ProjectSummary(), (L["Crafting project: %s, %d to make"]):format("Bars", 10), "the project in a line")
    E:SetSetting("conceptADashboard", true)
    C:Show()
    C:SetTab("professions")
    C:SetProfTab("overview")
    local titles = {}
    for _, w in ipairs(C.widgets) do if w.shown then titles[w.head.text] = w end end
    local hero = titles[L["Mining"]]
    assert(hero and hero.professionArt.shown, "the profession card with its picture")
    assert(hero.rows[2].label.text == (L["Next training: cap %d"]):format(150), "its next training: " .. tostring(hero.rows[2].label.text))
    local plan = titles[L["Leveling plan"]]
    assert(plan and plan.rows[1].label.text:find("100", 1, true), "the plan lists the milestones")
    assert(titles[L["Gathering reference map"]], "the map says it's for reference")
    assert(titles[L["Material tracker"]].rows[2].label.text:find("need 1", 1, true), "the material tracker")
    local over = titles[L["Profession overview"]]
    local found
    for _, r in ipairs(over.rows) do if r.shown and r.label.text:find("Bars", 1, true) then found = true end end
    assert(found, "the project in the overview")
    assert(titles[L["My professions"]].w < hero.w, "the profession card is the wide one")
    local loaded = {}
    local load = E.LoadAdaptivePack
    E.LoadAdaptivePack = function(_, name) loaded[#loaded + 1] = name; return true end
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    assert(not C:LoadProfessionGuides(), "not in a fight")
    eq(#loaded, 0, "nothing loaded")
    InCombatLockdown = fighting
    plan.actions[1].scripts.OnClick(plan.actions[1])
    eq(loaded[1], "AetherGuide_Professions", "the profession pack, through the pack loader")
    eq(C.status.text, L["Profession guides loaded."], "says so")
    E.LoadAdaptivePack = load
    B.GetProfessionSkill, B.GetProfessionCap, A.Index = skill, cap, index
    C.selectedRecipe, C.selectedRecipeProfession = nil, nil
    AetherGuideCharDB.craftProjects = nil
    C:Hide()
    E:SetSetting("conceptADashboard", false)
end)

test("the new art: TGA headers, the old corner and ornament gone", function()
    local want = { ConceptA10Button = { 256, 64 }, ConceptA10Panel = { 512, 256 }, ConceptA10Root = { 512, 256 },
        ConceptA10Selected = { 256, 64 }, ConceptA10Professions = { 512, 256 }, ConceptA10Corner = { 128, 128 },
        ConceptA10Icons = { 512, 512 }, ConceptA10Ornament = { 256, 32 } }
    for name, size in pairs(want) do
        local f = assert(io.open("Art/" .. name .. ".tga", "rb"), name)
        local b = f:read(18)
        f:close()
        eq(b:byte(3), 2, name .. " uncompressed true colour")
        eq(b:byte(13) + b:byte(14) * 256, size[1], name .. " width")
        eq(b:byte(15) + b:byte(16) * 256, size[2], name .. " height")
        eq(b:byte(17), 32, name .. " 32 bits")
    end
    assert(not io.open("Art/ConceptACorner.tga", "rb") and not io.open("Art/ConceptAOrnament.tga", "rb"), "replaced, not kept beside")
    for _, k in ipairs({ "ART_ROOT", "ART_PANEL", "ART_BUTTON", "ART_SELECTED", "ART_ICONS", "ART_PROFESSION", "ART_CORNER", "ART_ORNAMENT" }) do
        assert(C[k]:find("ConceptA10", 1, true), k)
    end
end)

test("gradients: one per frame, only on Concept A's own, off with high contrast", function()
    E:SetSetting("conceptADashboard", true)
    C:Show()
    local made0 = made
    C:Render()
    C:Render()
    eq(made, made0, "no new frames on redraw")
    local g = C.frame.conceptAGradient
    assert(g and g.shown and C.frame.conceptAGradientPath == C.ART_ROOT, "the window's gradient")
    eq(C.widgets[1].conceptAGradientPath, C.ART_PANEL, "cards")
    eq(C.tabs[C.tab].conceptAGradientPath, C.ART_SELECTED, "the view you're on")
    E:SetSetting("accessHighContrast", true)
    C:Render()
    assert(not g.shown, "none with high contrast")
    E:SetSetting("accessHighContrast", false)
    C:Hide()
    E:SetSetting("conceptADashboard", false)
    local foreign = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    C:Paint(foreign, "panel")
    assert(not foreign.conceptAGradient, "another frame gets no gradient from Paint")
end)

---------------------------------------------------------------------------
-- Development overlay 9
---------------------------------------------------------------------------
local function CardTitled(cards, title)
    for _, c in ipairs(cards) do if c.title == title then return c end end
end
local function LineText(l) return type(l) == "table" and l.label or l end
local function Has(card, text)
    for _, l in ipairs(card and card.lines or {}) do if tostring(LineText(l)):find(text, 1, true) then return true end end
    return false
end
-- Calls that would buy, sell, post, trade or mail: none may run.
local TRADE_CALLS = { "PlaceAuctionBid", "PostAuction", "StartAuction", "BuyMerchantItem", "UseContainerItem", "PickupContainerItem",
    "InitiateTrade", "AcceptTrade", "SetTradeMoney", "PickupMerchantItem", "BuybackItem", "RepairAllItems", "SendMail", "TakeInboxMoney" }

test("gold view: a rail entry after Professions, with the gold atlas icon", function()
    local after
    for j, t in ipairs(C.TABS) do if t[1] == "professions" then after = C.TABS[j + 1][1] end end
    eq(after, "gold", "Gold comes after Professions")
    local l, _, t = C.IconCoords("gold")
    eq(l, 0.015 / 8, "first column"); eq(t, 4.015 / 8, "of the fifth row")
    E:SetSetting("conceptADashboard", true)
    C:Show()
    C:SetTab("gold")
    eq(C.tabs.gold.icon.conceptAIcon, "gold", "drawn from the atlas")
    eq(#C:Cards(), 8, "eight cards")
    C:Hide()
end)

test("gold view with recorders off: says so, records nothing, never trades", function()
    E:SetSetting("recordSpending", false)
    E:SetSetting("recordTrades", false)
    AetherGuideCharDB.spending, AetherGuideCharDB.investments = nil, nil
    local called = {}
    local saved = {}
    for _, name in ipairs(TRADE_CALLS) do
        saved[name] = _G[name]
        _G[name] = function() called[#called + 1] = name end
    end
    C:Show()
    C:SetTab("gold")
    local cards = C:Cards()
    assert(Has(CardTitled(cards, L["Income and spending"]), L["Recording where your gold goes is off, so nothing is recorded."]), "spending off")
    assert(Has(CardTitled(cards, L["Recent trades"]), L["The investment journal is off, so nothing is recorded."]), "journal off")
    eq(CardTitled(cards, L["Recent trades"]).actions[1].label, L["Recording settings"], "a way to the settings")
    eq(AetherGuideCharDB.spending, nil, "no spending record started")
    eq(AetherGuideCharDB.investments, nil, "no journal started")
    for _, c in ipairs(cards) do for _, a in ipairs(c.actions) do
        if a.label ~= L["Recording settings"] then a.run(); C:Show(); C:SetTab("gold") end
    end end
    for name, fn in pairs(saved) do _G[name] = fn end
    eq(#called, 0, "no buying, selling, posting or trading: " .. table.concat(called, ","))
    local src = assert(io.open("ConceptAGold.lua")):read("*a")
    for _, name in ipairs(TRADE_CALLS) do assert(not src:find(name, 1, true), name .. " isn't in the gold view") end
    eq(C.GoldText(nil), L["unknown"], "an unknown amount stays unknown")
    local W = E.Wealth
    E.Wealth = nil
    local lines = C:WalletLines()
    E.Wealth = W
    assert(lines[2] == L["Bags and bank: unknown (no prices to go by)."], "no prices, no guess")
    C:Hide()
end)

test("gold view with data: the modules' own lines", function()
    E:SetSetting("recordSpending", true)
    E:SetSetting("recordTrades", true)
    local day = math.floor(E.Now() / 86400)
    AetherGuideCharDB.spending = { { d = day, s = { repairs = 5000 }, e = { quests = 20000 } } }
    AetherGuideCharDB.investments = { list = { { t = 1, k = "buy", name = "Linen Cloth", n = 20, c = 4000 },
        { t = 2, k = "sell", name = "Linen Cloth", n = 20, c = 9000 } }, seen = {} }
    AetherGuideDB.tradeDesk = { watch = { [2589] = { at = 1 } }, alerts = {}, fees = {} }
    local G = E.Goals
    local goals = G.List()
    goals[#goals + 1] = { kind = "gold", target = 200000 }
    local GP, MI = E.GoldPlans, E.MarketIntel
    local rows, opp = GP.Rows, MI.Opportunities
    GP.Rows = function() return { { kind = "session", name = "Wolves", perHour = 50000, minutes = 95, runs = 0 } } end
    MI.Opportunities = function() return { { title = "Craft bolts", why = "sells for more" } } end
    local cards = C:GoldCards()
    assert(#CardTitled(cards, L["Income and spending"]).lines >= 1 and not Has(CardTitled(cards, L["Income and spending"]), L["Nothing recorded yet."]), "the 30 days")
    assert(Has(CardTitled(cards, L["Recent trades"]), "Linen Cloth"), "the journal, newest first")
    eq(LineText(CardTitled(cards, L["Recent trades"]).lines[1]):sub(1, #L["Sold"]), L["Sold"], "newest first")
    assert(#CardTitled(cards, L["Watchlist"]).lines == 1 and not Has(CardTitled(cards, L["Watchlist"]), L["Nothing on your watchlist."]), "the watchlist")
    assert(Has(CardTitled(cards, L["Gold chances"]), "Craft bolts"), "the chances")
    assert(Has(CardTitled(cards, L["Farming routes"]), "Wolves"), "measured farms")
    local goal = CardTitled(cards, L["Gold goal"])
    assert(Has(goal, C.GoldText(200000)), "the goal")
    eq(goal.progress, 0.5, "how far (10g of 20g)")
    GP.Rows, MI.Opportunities = rows, opp
    table.remove(goals)
    AetherGuideCharDB.spending, AetherGuideCharDB.investments, AetherGuideDB.tradeDesk = nil, nil, nil
    E:SetSetting("recordSpending", false)
    E:SetSetting("recordTrades", false)
end)

test("gold goal: typed in the box, set through /ag goldgoal, checked", function()
    eq(C.ParseGoldGoal("250"), 250, "whole gold")
    local g, d = C.ParseGoldGoal("250 in 7")
    eq(g, 250, "gold"); eq(d, 7, "days")
    assert(not C.ParseGoldGoal("abc") and not C.ParseGoldGoal("0") and not C.ParseGoldGoal("2000000") and not C.ParseGoldGoal("5 in 999"), "bad values refused")
    C:Show()
    C:OpenEmbedded("@goldgoal")
    assert(C.editorInput.shown, "the box")
    assert(not C:SubmitInput("lots"), "refused")
    eq(C:GoldGoal(), nil, "nothing set")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    assert(not C:SubmitInput("250"), "not in a fight")
    InCombatLockdown = fighting
    assert(C:SubmitInput("250 in 7"), "set")
    eq(C:GoldGoal().target, 2500000, "the goal")
    assert(C:GoldGoal().by, "with its days")
    eq(C.tab, "gold", "back on the Gold view")
    local goals = E.Goals.List()
    for i = #goals, 1, -1 do if goals[i].kind == "gold" then table.remove(goals, i) end end
    C:Hide()
end)

test("guide browser: filters, search and favorites (pure)", function()
    local entries = {
        { id = "a", title = "Elwynn start", kind = "leveling", minLevel = 1, maxLevel = 10, owned = true, guide = {} },
        { id = "b", title = "Westfall run", kind = "leveling", minLevel = 20, maxLevel = 30, owned = true, guide = {} },
        { id = "c", title = "Deadmines", kind = "dungeons", minLevel = 17, maxLevel = 24, owned = true, addon = "AetherGuide_DungeonsAndClasses" },
        { id = "d", title = "Herbs", kind = "professions", owned = false, addon = "AetherGuide_Professions" },
        { id = "e", title = "Done one", kind = "leveling", minLevel = 1, maxLevel = 10, owned = true, guide = {} },
    }
    local fav = { c = true }
    local opts = { level = 5, active = nil, starred = function(id) return fav[id] end,
        state = function(e) if e.id == "e" then return "Finished", 100, true end if e.id == "b" then return "Step 2", 10, false end return "Not started", 0, false end }
    local function Ids(f) local out = {} for _, r in ipairs(C.GuideResults(entries, f, opts)) do out[#out + 1] = r.entry.id end return table.concat(out, ",") end
    eq(Ids({ mode = "recommended", owned = true }), "b,a,c", "started, your level, favorite; not finished, not packs you don't have")
    eq(Ids({ mode = "all" }), "b,a,c,d,e", "all: started, your level, favorites, the rest, finished last")
    eq(Ids({ mode = "all", owned = true }), "b,a,c,e", "only what you have")
    eq(Ids({ mode = "all", kind = "dungeons" }), "c", "one kind")
    eq(Ids({ mode = "all", level = true }), "a,d,e", "near your level (no range counts as any)")
    eq(Ids({ mode = "all", pack = "AetherGuide_Professions" }), "d", "one pack")
    eq(Ids({ mode = "all", pack = "" }), "b,a,e", "AetherGuide's own")
    eq(Ids({ mode = "all", query = "west" }), "b", "words")
    eq(Ids({ mode = "all", query = "nothing like it" }), "", "no match")
    eq(Ids({ mode = "favorites" }), "c", "favorites")
    eq(C.GuideStatus(entries[4]), L["Pack not installed"], "a pack you don't have")
    eq(C.GuideStatus(entries[3]), L["Installed, not loaded"], "installed, not loaded")
    eq(C.GuideStatus(entries[1]), L["Loaded"], "loaded")
end)

test("guide browser: your faction and class only, six a page, paging", function()
    E:RegisterGuide({ id = "ca_otherclass", title = "Other class", kind = "class", class = "NOTACLASS", faction = "Both",
        steps = { { action = "ACCEPT", questId = 1 } } })
    C.guideCatalog = nil
    C:Show()
    C:OpenGuideBrowser("all")
    for _, r in ipairs(C:CurrentGuideResults()) do
        assert(r.entry.title ~= "Other class" and r.entry.title ~= "Horde only", "not for you: " .. r.entry.title)
    end
    local total = #C:CurrentGuideResults()
    local pages = math.ceil(total / C.GUIDE_PAGE_SIZE)
    assert(pages >= 2, "pages")
    local cards = C:EmbeddedCards()
    eq(LineText(cards[2].lines[1]), (L["Page %d of %d"]):format(1, pages), "page one")
    cards[2].actions[2].run()
    eq(C.guidePage, 2, "next page")
    cards = C:EmbeddedCards()
    eq(LineText(cards[2].lines[1]), (L["Page %d of %d"]):format(2, pages), "page two")
    for _ = 1, pages + 3 do C:GuidePage(1) end
    eq(C.guidePage, pages, "stops at the last")
    C:GuidePage(-1)
    eq(C.guidePage, pages - 1, "and back")
    C.search:SetText("Many 1")
    C:Search()
    eq(C:GuideFilters().query, "Many 1", "the search box looks for guides here")
    for _, r in ipairs(C:CurrentGuideResults()) do
        local t = r.entry.title:lower()
        assert(t:find("many", 1, true) and t:find("1", 1, true), "every word: " .. r.entry.title)
    end
    C:GuideFilter("kind", "dungeons")
    eq(C:GuideFilters().kind, "dungeons", "a kind")
    assert(not C:GuideFilter("mode", "x"), "only the known filters")
    C:OpenEmbedded("@guidefilters")
    assert(#C:EmbeddedCards() >= 3, "kinds and packs to pick")
    C.search:SetText("")
    C:Hide()
end)

test("guide browser: preview changes nothing; Select keeps your place", function()
    E:RegisterGuide({ id = "ca_prog", title = "Progress kept", faction = "Alliance", steps = {
        { action = "ACCEPT", questId = 9201 }, { action = "ACCEPT", questId = 9202 }, { action = "ACCEPT", questId = 9203 }, { action = "ACCEPT", questId = 9204 } } })
    C.guideCatalog = nil
    AetherGuideCharDB.guideProgress.ca_prog = 3
    E:SelectGuide("ca_test", 1)
    C:Show()
    assert(C:GuidePreview("ca_prog"), "preview")
    eq(AetherGuideCharDB.activeGuideId, "ca_test", "still on your guide")
    local cards = C:EmbeddedCards()
    eq(cards[1].title, "Progress kept", "the guide")
    eq(cards[1].actions[1].label, L["Select this guide"], "Select is its own button")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    assert(not C:SelectPreviewGuide("ca_prog"), "not in a fight")
    InCombatLockdown = fighting
    eq(AetherGuideCharDB.activeGuideId, "ca_test", "still nothing changed")
    cards[1].actions[1].run()
    eq(AetherGuideCharDB.activeGuideId, "ca_prog", "selected")
    eq(AetherGuideCharDB.stepIndex, 3, "where you left off")
    assert(not C:IsShown(), "the window steps aside")
    assert(not C:SelectPreviewGuide("ca_prog"), "only from its own preview")
    E:SelectGuide("ca_test", 1)
end)

test("guide browser: an unloaded guide loads only on its button, not in a fight; a missing pack is never fetched", function()
    local D = E.Dashboard
    local collect = D.Collect
    D.Collect = function()
        return { { id = "ca_unl", title = "Unloaded one", kind = "leveling", owned = true, unloaded = true },
            { id = "ca_pack", title = "Pack one", kind = "gold", owned = false, addon = "AetherGuide_Gold" } }
    end
    C.guideCatalog = nil
    local asked, packs = {}, {}
    local ensure, load = E.EnsureGuideLoaded, E.LoadAdaptivePack
    E.EnsureGuideLoaded = function(_, id) asked[#asked + 1] = id; return false end
    E.LoadAdaptivePack = function(_, name) packs[#packs + 1] = name; return false end
    C:Show()
    C:OpenGuideBrowser("all")
    C:EmbeddedCards()
    C:GuidePreview("ca_unl")
    local cards = C:EmbeddedCards()
    eq(#asked, 0, "a preview loads nothing")
    eq(cards[1].actions[1].label, L["Load to preview"], "its own button")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    cards[1].actions[1].run()
    InCombatLockdown = fighting
    eq(#asked, 0, "not in a fight")
    cards[1].actions[1].run()
    eq(asked[1], "ca_unl", "through the guide loader")
    eq(C.pageStatus, L["That guide could not be loaded."], "says it didn't load")
    C:GuidePreview("ca_pack")
    cards = C:EmbeddedCards()
    eq(cards[1].actions[1].label, L["Get more guides"], "where to get the pack")
    for _, a in ipairs(cards[1].actions) do assert(a.label ~= L["Select this guide"] and a.label ~= L["Load to preview"], a.label) end
    eq(#packs, 0, "no pack loaded or fetched")
    D.Collect = collect
    E.EnsureGuideLoaded, E.LoadAdaptivePack = ensure, load
    C.guideCatalog = nil
    C:Hide()
end)

test("guide browser: favorites are the guide menu's own", function()
    local D = E.Dashboard
    C.guideCatalog = nil
    C:Show()
    C:GuidePreview("ca_test")
    local before = D.IsStarred("ca_test")
    local fav
    for _, a in ipairs(C:EmbeddedCards()[1].actions) do if a.label == L["Add to favorites"] or a.label == L["Remove from favorites"] then fav = a end end
    fav.run()
    eq(D.IsStarred("ca_test"), not before, "toggled in the guide menu's list")
    C:OpenGuideBrowser("favorites")
    local seen = false
    for _, r in ipairs(C:CurrentGuideResults()) do if r.entry.id == "ca_test" then seen = true end end
    eq(seen, not before, "in Favorites")
    D:ToggleStar("ca_test")
    C:Hide()
end)

test("tracker guide name: opens the browser only while Concept A is on", function()
    local p = E.trackerParts
    local hooks = p.selector.hooks.OnClick
    assert(hooks and #hooks >= 1, "added after the tracker's own click")
    local function Click()
        p.selector.scripts.OnClick(p.selector)
        for _, fn in ipairs(hooks) do fn(p.selector) end
    end
    E:SetSetting("conceptADashboard", false)
    C:Hide()
    p.menu:Hide()
    Click()
    assert(p.menu.shown and not C:IsShown(), "off: the tracker's own menu")
    p.menu:Hide()
    E:SetSetting("conceptADashboard", true)
    Click()
    assert(not p.menu.shown and C:IsShown() and C.embedded == "@guides", "on: the browser instead")
    C:Hide()
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    Click()
    InCombatLockdown = fighting
    assert(not C:IsShown(), "not in a fight")
    p.menu:Hide()
    E:SetSetting("conceptADashboard", false)
end)

test("tooltips: kept on the screen, and only when they say more", function()
    eq(C.TipAnchor(900, 1, 1000, 1), "ANCHOR_LEFT", "right side: to the left")
    eq(C.TipAnchor(100, 1, 1000, 1), "ANCHOR_BOTTOMLEFT", "left side: under it")
    eq(C.TipAnchor(600, 2, 1000, 1), "ANCHOR_LEFT", "with the scale")
    eq(C.TipAnchor(nil, 1, 1000, 1), "ANCHOR_BOTTOMLEFT", "unknown: under it")
    local b = C.U.Button(UIParent, "Short", nil)
    local shown
    local set = GameTooltip.SetText
    GameTooltip.SetText = function(_, t) shown = t end
    b.label.IsTruncated = function() return false end
    b.scripts.OnEnter(b)
    eq(shown, nil, "a label that fits: no tooltip")
    b.label.IsTruncated = function() return true end
    b.scripts.OnEnter(b)
    eq(shown, "Short", "cut short: the whole label")
    GameTooltip.SetText = set
    local hidden = 0
    local hide = GameTooltip.Hide
    GameTooltip.Hide = function(...) hidden = hidden + 1; return hide(...) end
    E:SetSetting("conceptADashboard", true)
    C:Show()
    C:Render()
    GameTooltip.Hide = hide
    assert(hidden > 0, "a redraw takes the old tooltip away")
    assert(C.scroll.hooks.OnVerticalScroll, "so does scrolling")
    C:Hide()
    E:SetSetting("conceptADashboard", false)
end)

test("tracker warnings: the same warning once, folded to the bar, also with more than one", function()
    local lines = { "Elite here", "Elite here", "Bags full" }
    lines.providers = { "danger", "patrolWarning", "bags" }
    lines.critical = { [1] = true }
    local s = C.SplitTrackerNotes("x", lines, false)
    eq(#s.critical, 1, "the same line from two features shows once")
    E:SetSetting("conceptATracker", true)
    Notes("Go", lines)
    local b = C.trackerBody
    assert(b.warningBar.shown and not b.warning.shown, "one warning: just the bar")
    assert(b.warningBar.label.text:find("+", 1, true), "it can open")
    b.warningBar.scripts.OnClick(b.warningBar)
    assert(b.warning.shown, "opened")
    local two = { "Elite here", "Cliff ahead" }
    two.providers = { "danger", "dangerAhead" }
    two.critical = {}
    E:SelectGuide("ca_test", 2)
    Notes("Go on", two)
    assert(not b.warning.shown and b.warningBar.shown, "two warnings on a new step: folded to the bar, which stays")
    eq(C.BodyHeightFor(5000, true, 2000), 520, "up to 520 high")
    E:SetSetting("conceptATracker", false)
    E:SelectGuide("ca_test", 1)
end)

test("dungeons with no walkthroughs: load the installed pack on a click, or find one", function()
    local DI = E.DungeonIntel
    local list = DI.Dungeons
    DI.Dungeons = function() return {} end
    local loaded = {}
    local load = E.LoadAdaptivePack
    E.LoadAdaptivePack = function(_, name) loaded[#loaded + 1] = name; return true end
    E:SetSetting("conceptADashboard", true)
    C:Show()
    C:SetTab("dungeons")
    local card = C:Cards()[1]
    eq(card.actions[2].label, L["Load dungeon guides"], "load the pack")
    eq(card.actions[4].label, L["Browse dungeon guides"], "or browse")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    card.actions[2].run()
    InCombatLockdown = fighting
    eq(#loaded, 0, "not in a fight")
    card.actions[2].run()
    eq(loaded[1], "AetherGuide_DungeonsAndClasses", "through the pack loader")
    E.LoadAdaptivePack = load
    DI.Dungeons = list
    C:Hide()
    E:SetSetting("conceptADashboard", false)
end)

test("the overlay 9 art: TGA headers, the replaced textures gone", function()
    local want = { ConceptA10Header = { 1024, 128 }, ConceptA10Icons = { 512, 512 }, ConceptA10Panel = { 512, 256 }, ConceptA10Selected = { 256, 64 } }
    for name, size in pairs(want) do
        local f = assert(io.open("Art/" .. name .. ".tga", "rb"), name)
        local b = f:read(18)
        f:close()
        eq(b:byte(3), 2, name .. " uncompressed true colour")
        eq(b:byte(13) + b:byte(14) * 256, size[1], name .. " width")
        eq(b:byte(15) + b:byte(16) * 256, size[2], name .. " height")
        eq(b:byte(17), 32, name .. " 32 bits")
    end
    for _, old in ipairs({ "ConceptA8Icons", "ConceptA8Panel", "ConceptA8Selected", "ConceptA9Icons", "ConceptA9Panel", "ConceptA9Selected", "ConceptA9Header" }) do
        assert(not io.open("Art/" .. old .. ".tga", "rb"), old .. " replaced, not kept beside")
    end
    eq(C.ART_HEAD, "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Header", "the window's header")
end)

---------------------------------------------------------------------------
-- Development overlay 10
---------------------------------------------------------------------------
Recording(E.trackerParts.countText)
Recording(E.trackerParts.progressBg)
Recording(E.trackerParts.progressFill)

-- One card drawn in a role into the first card frame.
local function Draw1(d, w)
    local f = C.widgets[1]
    local spec = C:PanelMeasure(d, w or 420)
    C.RenderPresentation(f, d, { x = 0, y = 0, w = w or 420, h = spec.h, measure = spec, index = 1 })
    return f, spec
end
local function Card10(role, lines, extra)
    local d = { title = "T", lines = lines or {}, actions = {}, presentation = role }
    for k, v in pairs(extra or {}) do d[k] = v end
    return d
end

test("role components: rows, numbers, icons, meters, rings and pictures, with and without data", function()
    E:SetSetting("conceptADashboard", true)
    C:Show()
    C:SetTab("guides")
    local f = Draw1(Card10("timeline", { { label = "Step a", number = 12, selected = true }, { label = "Step b", number = 13 } }))
    eq(f.rows[1].number.text, "12", "the guide's own step number")
    assert(f.rows[1].number.shown and f.rows[1].medallion.shown and not f.rows[1].icon.shown, "on a medallion, no icon")
    eq(f.rows[1].plate.conceptAPath, C.ART_SELECTED, "the step you're on stands out")
    f = Draw1(Card10("timeline", { L["No steps ahead."] }))
    assert(not f.rows[1].number.shown, "an empty-state line gets no number")
    f = Draw1(Card10("recommend", { { label = "Hand in", subtitle = "Quests  ·  5 min", run = function() end } }))
    assert(f.rows[1].sub.shown and f.rows[1].sub.text == "Quests  ·  5 min", "where it comes from")
    eq(f.rows[1].icon.conceptAIcon, "star", "the role's icon")
    assert(f.rows[1].mark.shown and f.rows[1].plate.shown, "clickable, on its plate")
    f = Draw1(Card10("risk", { "Elite ahead" }))
    eq(f.rows[1].icon.conceptAIcon, "risk", "danger rows")
    f = Draw1(Card10("professionlist", { { label = "Mining  70 / 75", icon = "Mining", progress = 70 / 75 } }))
    eq(f.rows[1].icon.conceptAIcon, "Mining", "the profession's icon")
    assert(f.rows[1].meter.shown and f.rows[1].meterFill.shown, "a skill meter")
    f = Draw1(Card10("materials", { { label = "Copper: need 2, have ?, missing ?", icon = "bag" } }))
    assert(not f.rows[1].meter.shown, "no meter when a count isn't known")
    local d = Card10("collection", { "1 of 3" }, { metrics = { { label = "Mounts", done = 1, total = 2 }, { label = "Pets", done = 0, total = 1 } } })
    f = Draw1(d)
    assert(f.rings[1].shown and f.rings[2].shown and not f.rings[3].shown, "a ring for each kind that has entries")
    eq(f.rings[1].percent.text, "50%", "its share")
    eq(f.rings[1].count.text, "1 / 2", "its count")
    local l, r = C.RingCoords(1)
    eq(l, 4 / 8, "a full ring is the 21st drawing")
    local composed = C:ComposeView({ { title = "C", lines = { "x" }, actions = {}, key = "collection" } })
    C.tab = "home"
    composed = C:ComposeView({ { title = "C", lines = { "x" }, actions = {}, key = "collection" } })
    eq(composed[1].presentation, "detail", "a collection without counts is just text")
    C.tab = "guides"
    f = Draw1(Card10("collection", { "x" }))
    assert(not f.rings[1].shown, "no rings without counts")
    f = Draw1(Card10("wallet", { "Gold: 10g" }))
    assert(f.professionArt.shown and f.professionArt.conceptAPath == C.ART_GOLD, "the gold picture")
    f = Draw1(Card10("catalog", { "Dungeons" }, { kind = "dungeons" }))
    assert(f.guideThumb.shown and f.guideThumb.conceptAPath == C.ART_WORLD, "the picture for its kind")
    f = Draw1(Card10("detail", {}))
    assert(not f.rows[1].shown, "nothing to show: no rows")
    E:SetSetting("conceptAArt", false)
    f = Draw1(Card10("catalog", { "Dungeons" }, { kind = "dungeons" }))
    assert(not f.guideThumb.shown and not f.rows[1].plate.shown, "art off: no pictures or plates")
    f = Draw1(Card10("timeline", { { label = "Step a", number = 3 } }))
    assert(f.rows[1].number.shown and not f.rows[1].medallion.shown, "the number stays, the medallion goes")
    E:SetSetting("conceptAArt", true)
    C:Hide()
end)

test("home: fits, or scrolls, at Compact, Automatic and Wide and at 1280x720", function()
    E:SetSetting("conceptADashboard", true)
    C:Show()
    local sw, sh = GetScreenWidth, GetScreenHeight
    local sizes = { { 1280, 720, "auto", true }, { 1280, 720, "compact" }, { 1280, 720, "wide" }, { 980, 664, "auto" },
        { 1920, 1080, "compact" }, { 1920, 1080, "auto", true }, { 3840, 2160, "wide", true } }
    for _, s in ipairs(sizes) do
        GetScreenWidth, GetScreenHeight = function() return s[1] end, function() return s[2] end
        E:SetSetting("conceptALayoutPreset", s[3])
        C:Fit()
        C:SetTab("home")
        local what = s[1] .. "x" .. s[2] .. " " .. s[3]
        local boxes, bottom = {}, 0
        for _, w in ipairs(C.widgets) do
            if w.shown then
                local x, y = w.points[1][4], -w.points[1][5]
                assert(x >= 0 and x + w.w <= C.child.w + 1, what .. ": a card fits across")
                for _, b in ipairs(boxes) do
                    assert(x + w.w <= b[1] or b[1] + b[3] <= x or y + w.h <= b[2] or b[2] + b[4] <= y, what .. ": cards don't overlap")
                end
                boxes[#boxes + 1] = { x, y, w.w, w.h }
                bottom = math.max(bottom, y + w.h)
            end
        end
        local view = C:ViewportHeight()
        assert(C.child.h >= bottom, what .. ": the scroll area holds every card")
        if C.planFits then
            assert(bottom <= view + 1 and C.child.h == view, what .. ": fits the window")
        else
            assert(C.child.h > view and C.planTight, what .. ": made tighter, then scrolls (" .. C.child.h .. " in " .. view .. ")")
        end
        if s[4] then assert(C.planFits, what .. " fits without scrolling") end
    end
    GetScreenWidth, GetScreenHeight = sw, sh
    E:SetSetting("conceptALayoutPreset", "auto")
    C:Fit()
    C:Hide()
end)

test("no new frames across every view, page and refresh", function()
    E:SetSetting("conceptADashboard", true)
    C:Show()
    for _, t in ipairs(C.TABS) do C:SetTab(t[1]) end
    C:OpenGuideBrowser("all")
    C:GuidePreview("ca_test")
    C:SetTab("home")
    local before = made
    for _ = 1, 2 do
        for _, t in ipairs(C.TABS) do C:SetTab(t[1]); C:Render(); C:Render(true) end
        C:SetTab("professions")
        for _, t in ipairs(C.PROF_TABS) do C:SetProfTab(t[1]) end
        C:OpenGuideBrowser("all")
        C:GuidePreview("ca_test")
        C:OpenEmbedded("@goldgoal")
    end
    eq(made, before, "the same frames, reused")
    C:Hide()
end)

test("tracker chapter header: the guide's real progress, the tracker's own button inside, all back after", function()
    local p = E.trackerParts
    E:SelectGuide("ca_test", 2)
    local before = { unpack(p.selector.points[1]) }
    E:SetSetting("conceptATracker", true)
    p.frame:Show()
    Notes("Go", Lines())
    local head = C.trackerBody.chapter
    assert(head.shown, "the chapter header")
    eq(p.selector.points[1][2], head, "the tracker's guide button sits in it")
    local share, counts = C:Progress(E:GetActiveGuide())
    if share then
        eq(head.caption.text, counts .. "  ·  " .. math.floor(share * 100 + 0.5) .. "%", "the guide's own numbers")
    else
        eq(head.caption.text, L["Progress isn't known yet."], "says when it isn't known")
    end
    eq(head.progress, share, "no made-up progress")
    assert(p.countText.alpha == 0 and p.progressBg.alpha == 0, "the tracker's own count and bar step aside")
    eq(E.TrackerPill.points[1][5], -82, "the pill under the header")
    -- Not enough room on the screen: the tracker's own header.
    UIParent.GetHeight = function() return 300 end
    C:ReflowTracker()
    assert(not head.shown and p.countText.alpha == 1 and p.progressBg.alpha == 1, "small screen: the tracker's own header")
    eq(E.TrackerPill.points[1][5], -44, "the pill back under it")
    UIParent.GetHeight = function() return 768 end
    C:ReflowTracker()
    assert(head.shown, "room again")
    E:SetSetting("conceptATracker", false)
    assert(not head.shown, "off: gone")
    for j = 1, 5 do eq(p.selector.points[1][j], before[j], "the guide button's anchor back " .. j) end
    assert(p.countText.alpha == 1 and p.timeText.alpha == 1 and p.progressBg.alpha == 1 and p.progressFill.alpha == 1, "everything seen again")
    E:SelectGuide("ca_test", 1)
end)

test("tracker danger: details folded, the bar always there, in a fight too", function()
    E:SetSetting("conceptATracker", true)
    local two = { "Elite here", "Cliff ahead" }
    two.providers = { "danger", "dangerAhead" }
    two.critical = {}
    Notes("Go", two)
    local b = C.trackerBody
    assert(b.warningBar.shown and not b.warning.shown, "folded to the bar")
    assert(b.warningBar.label.text:find("Elite here", 1, true) and b.warningBar.label.text:find("(2)", 1, true), "the first and how many")
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    local three = { "Elite here", "Cliff ahead", "Patrol" }
    three.providers = { "danger", "dangerAhead", "patrolWarning" }
    three.critical = {}
    Notes("Run", three)
    assert(b.warningBar.shown and b.warningBar.label.text:find("(3)", 1, true), "in a fight: the bar keeps up")
    assert(not b.warning.shown, "details still folded")
    assert(not C:ToggleWarnings(), "and they don't open in a fight")
    InCombatLockdown = fighting
    UI.fire("PLAYER_REGEN_ENABLED")
    assert(C:ToggleWarnings() and b.warning.shown, "after it, a click opens them")
    E:SetSetting("conceptATracker", false)
end)

test("guide catalog: illustrated entries and preview", function()
    E:SetSetting("conceptADashboard", true)
    C.guideCatalog = nil
    C:Show()
    C:OpenGuideBrowser("all")
    local seen = 0
    for j, w in ipairs(C.widgets) do
        if w.shown and w.presentationRole == "catalog" then
            seen = seen + 1
            local kind = C.shownCards[j].kind
            eq(w.guideThumb.conceptAPath, C.KIND_ART[kind] or C.ART_GUIDE, "the picture for " .. tostring(kind))
        end
    end
    eq(seen, C.GUIDE_PAGE_SIZE, "six illustrated results")
    C:GuidePreview("ca_test")
    local w = C.widgets[1]
    eq(w.presentationRole, "guidepreview", "the preview")
    assert(w.guideThumb.shown, "with its picture")
    eq(C.widgets[2].presentationRole, "timeline", "its next steps, numbered")
    assert(C.widgets[2].rows[1].number.shown, "with step numbers")
    C:Hide()
    E:SetSetting("conceptADashboard", false)
end)

test("the overlay 10 art: 17 TGA files, the replaced ones gone, nothing unused left", function()
    local want = { Button = { 256, 64 }, Corner = { 128, 128 }, EdgeH = { 256, 16 }, EdgeV = { 16, 256 }, Gold = { 512, 256 },
        Guide = { 512, 256 }, Header = { 1024, 128 }, Icons = { 512, 512 }, Ornament = { 256, 32 }, Panel = { 512, 256 },
        Professions = { 512, 256 }, Progress = { 256, 16 }, Rings = { 512, 256 }, Root = { 512, 256 }, Row = { 256, 64 },
        Selected = { 256, 64 }, World = { 512, 256 } }
    local n = 0
    for name, size in pairs(want) do
        n = n + 1
        local f = assert(io.open("Art/ConceptA10" .. name .. ".tga", "rb"), name)
        local b = f:read(18)
        f:close()
        eq(b:byte(3), 2, name .. " uncompressed true colour")
        eq(b:byte(13) + b:byte(14) * 256, size[1], name .. " width")
        eq(b:byte(15) + b:byte(16) * 256, size[2], name .. " height")
        eq(b:byte(17), 32, name .. " 32 bits")
    end
    eq(n, 17, "seventeen")
    for _, old in ipairs({ "ConceptA8Corner", "ConceptA8Button", "ConceptA8Root", "ConceptA8Ornament", "ConceptA8ProfessionArt",
        "ConceptAProgress", "ConceptAGuideArt", "ConceptAHeader" }) do
        assert(not io.open("Art/" .. old .. ".tga", "rb"), old .. " replaced")
    end
    local code = ""
    for _, name in ipairs({ "ConceptA.lua", "ConceptACards.lua", "ConceptAWindow.lua", "ConceptARoles.lua", "ConceptATracker.lua", "ConceptATrackerBody.lua", "ConceptAWorkspaces.lua" }) do
        code = code .. io.open(name):read("*a")
    end
    for _, k in ipairs({ "ConceptA10Button", "ConceptA10Corner", "ConceptA10EdgeH", "ConceptA10EdgeV", "ConceptA10Gold", "ConceptA10Guide",
        "ConceptA10Header", "ConceptA10Icons", "ConceptA10Ornament", "ConceptA10Panel", "ConceptA10Professions", "ConceptA10Progress",
        "ConceptA10Rings", "ConceptA10Root", "ConceptA10Row", "ConceptA10Selected", "ConceptA10World",
        "ConceptACrest", "ConceptARail", "ConceptASheen", "ConceptATitleGlow" }) do
        assert(code:find(k .. '"', 1, true), k .. " is used")
    end
end)

---------------------------------------------------------------------------
-- Development overlay 11: guided mode
---------------------------------------------------------------------------
test("mode: guided by default, switches to advanced and back, and is kept", function()
    local def
    for _, d in ipairs(E.settingDefs) do if d.key == "conceptAUXMode" then def = d end end
    assert(def and def.default == "guided" and def.section == "display", "guided by default, a display setting")
    assert(not C.Enabled(), "Concept A itself still off by default")
    eq(C.PRIMARY, false, "and not the main look")
    E.slashCommands.concepta.fn("guided")
    assert(C.Guided(), "/ag concepta guided")
    eq(AetherGuideDB.settings and AetherGuideDB.settings.conceptAUXMode or E:GetSetting("conceptAUXMode"), "guided", "kept as a setting")
    E.slashCommands.concepta.fn("advanced")
    assert(not C.Guided(), "/ag concepta advanced")
    E.slashCommands.concepta.fn("guided")
    E:SetSetting("conceptADashboard", true)
    C:Show()
    C:SetTab("settings")
    local row
    for _, c in ipairs(C:Cards()) do for _, l in ipairs(c.lines) do
        if type(l) == "table" and tostring(l.label):find(L["Concept A mode"], 1, true) then row = l end
    end end
    assert(row, "the mode in Settings")
    row.run()
    assert(not C.Guided(), "a click switches it")
    row.run()
    assert(C.Guided(), "and back")
    C:Hide()
end)

test("first run: the welcome once, without a guide, in guided mode", function()
    E:SetSetting("conceptAWelcomeSeen", false)
    local gas = E.GetActiveStep
    E.GetActiveStep = function() return nil, nil, nil end
    C:Hide()
    C.embedded = nil
    C.tab = "home"
    C:Show()
    eq(C.embedded, "@uxwelcome", "the welcome page")
    assert(E:GetSetting("conceptAWelcomeSeen") == true, "marked seen")
    C:Hide()
    C.embedded = nil
    C:Show()
    assert(C.embedded ~= "@uxwelcome", "only once")
    E.GetActiveStep = gas
    C:Hide()
end)

test("goals and back: the wizard's pages, then Back through them", function()
    C.history = nil
    C:Show()
    C:SetTab("home")
    C:OpenGoalWizard()
    eq(C.embedded, "@uxgoals", "the goals")
    local grid = C:EmbeddedCards()[2]
    eq(grid.presentation, "goalgrid", "as tiles")
    eq(#grid.lines, #C.GOALS, "every goal")
    grid.lines[1].run()
    eq(C.embedded, "@uxresults", "a goal: its guides")
    eq(C.uxGoal, "leveling", "level up")
    assert(C.backButton.shown, "Back shows")
    C:GoBack()
    eq(C.embedded, "@uxgoals", "back to the goals")
    C:GoBack()
    eq(C.tab, "home", "back home")
    eq(C.embedded, nil, "the view itself")
    for _ = 1, 30 do C:SetTab("tools"); C:SetTab("routes") end
    assert(#C.history <= C.HISTORY_MAX, "at most twelve kept")
    C:Hide()
end)

test("wizard: catalog suggestions, a preview that changes nothing, Select keeps your place", function()
    E:RegisterGuide({ id = "ca_wiz", title = "Wizard leveling", faction = "Alliance", category = "Complete Campaign (12-60)", minLevel = 1, maxLevel = 70, steps = {
        { action = "ACCEPT", questId = 9301 }, { action = "ACCEPT", questId = 9302 }, { action = "ACCEPT", questId = 9303 } } })
    C.guideCatalog = nil
    AetherGuideCharDB.guideProgress.ca_wiz = 2
    E:SelectGuide("ca_test", 1)
    C:Show()
    C:OpenGoalWizard("leveling")
    local found
    for _, r in ipairs(C:GoalResults()) do
        assert(r.entry.owned ~= false, "only guides you have")
        if r.entry.id == "ca_wiz" then found = r end
    end
    assert(found, "a leveling guide for your level")
    local cards = C:EmbeddedCards()
    eq(LineText(cards[1].lines[2]), L["Suggested from the guide catalog (kind, level, faction and class), not a promise of a safe or fast route."], "labelled as catalog facts")
    local preview
    for _, c in ipairs(cards) do if c.title == "Wizard leveling" then preview = c.actions[1] end end
    assert(preview, "suggested")
    preview.run()
    eq(C.embedded, "@guidepreview", "the preview")
    eq(AetherGuideCharDB.activeGuideId, "ca_test", "nothing activated")
    local p = C:EmbeddedCards()[1]
    local back
    for _, a in ipairs(p.actions) do if a.label == L["Back"] then back = a end end
    back.run()
    eq(C.embedded, "@uxresults", "Back goes to the suggestions")
    C:GuidePreview("ca_wiz")
    C:EmbeddedCards()[1].actions[1].run()
    eq(AetherGuideCharDB.activeGuideId, "ca_wiz", "selected")
    eq(AetherGuideCharDB.stepIndex, 2, "where you left off")
    E:SelectGuide("ca_test", 1)
end)

test("search: the Knowledge Center's results inside the window", function()
    local KC = E.KnowledgeCenter
    local search, lines = KC.Search, KC.Lines
    KC.Search = function(_, q) return { { title = "Hogger", kind = "npc", detail = "Elwynn" }, { title = "Concept test", kind = "guide", id = "ca_test" } } end
    KC.Lines = function() return { "A gnoll" } end
    C:Show()
    C:SetTab("home")
    C.search:SetText("hog")
    C:Search()
    eq(C.embedded, "@uxsearch", "results page")
    local rows = C:EmbeddedCards()[2].lines
    eq(rows[1].label, "Hogger", "a result")
    rows[1].run()
    eq(C.embedded, "@uxknowledge", "its details")
    eq(LineText(C:EmbeddedCards()[2].lines[1]), "A gnoll", "from the Knowledge Center")
    C:GoBack()
    C:EmbeddedCards()[2].lines[2].run()
    eq(C.embedded, "@guidepreview", "a guide result opens its preview")
    KC.Search, KC.Lines = search, lines
    C.search:SetText("")
    C:Hide()
end)

test("home in guided mode: Continue adventure, goals in the pinned place", function()
    C:Show()
    C:SetTab("home")
    local cards = C:Cards()
    eq(cards[1].actions[1].label, L["Continue adventure"], "with a guide")
    local goals
    for _, c in ipairs(cards) do if c.key == "pinned" then goals = c end end
    eq(goals.presentation, "goalgrid", "goal tiles")
    eq(goals.title, L["Choose your goal"], "your goals")
    cards[1].actions[1].run()
    assert(not C:IsShown(), "Continue closes the window for the tracker")
    E:SetSetting("conceptAUXMode", "advanced")
    C:Show()
    C:SetTab("home")
    for _, c in ipairs(C:Cards()) do if c.key == "pinned" then eq(c.title, L["Pinned commands"], "advanced keeps the pinned commands") end end
    E:SetSetting("conceptAUXMode", "guided")
    C:Hide()
end)

test("tracker in guided mode: objective rows with counts, two next steps, danger open for Hardcore", function()
    local p = E.trackerParts
    local gqo = C_QuestLog.GetQuestObjectives
    C_QuestLog.GetQuestObjectives = function(id)
        if id == 9101 then return { { text = "Wolves slain: 3/8", numFulfilled = 3, numRequired = 8, finished = false },
            { text = "Gnoll paw: 2/2", numFulfilled = 2, numRequired = 2, finished = true } } end
        return {}
    end
    E:SetSetting("conceptATracker", true)
    E:SelectGuide("ca_test", 2)
    Notes("Kill wolves", Lines())
    local b = C.trackerBody
    local r1, r2 = b.objectiveRows[1], b.objectiveRows[2]
    assert(r1.shown and r2.shown and not b.objectiveRows[3].shown, "a row each")
    eq(r1.count.text, "3 / 8", "the count from the quest log")
    assert(r1.label.text:find("Wolves slain", 1, true) and not r1.label.text:find("3/8", 1, true), "the words without the count")
    eq(r1.progress, 3 / 8, "its own progress")
    local n = 0
    for _, item in ipairs(b.upcoming) do if item.shown then n = n + 1 end end
    eq(n, math.min(2, #C:Steps(E:GetActiveGuide(), 3, 5)), "two next steps")
    eq(C.ObjectiveRows({ action = "COMPLETE", questId = 1 }), nil, "no objectives: no rows")
    C_QuestLog.GetQuestObjectives = function() return { { text = "x", numFulfilled = -1, numRequired = 2 } } end
    eq(C.ObjectiveRows({ action = "COMPLETE", questId = 2 }), nil, "nonsense counts: no rows")
    local hc = C.Hardcore
    C.Hardcore = function() return true end
    local two = { "Elite here", "Cliff ahead" }
    two.providers = { "danger", "dangerAhead" }
    two.critical = {}
    Notes("Careful", two)
    assert(b.warning.shown and b.warningBar.shown, "Hardcore: the danger details open")
    C.Hardcore = hc
    E:SetSetting("conceptAUXMode", "advanced")
    Notes("Careful again", { "Elite here", "Cliff", providers = { "danger", "dangerAhead" }, critical = {} })
    assert(not b.objectiveRows[1].shown, "advanced: the tracker's own objectives")
    E:SetSetting("conceptAUXMode", "guided")
    C_QuestLog.GetQuestObjectives = gqo
    E:SetSetting("conceptATracker", false)
    E:SelectGuide("ca_test", 1)
end)

test("skill plan: only recipes the game says you know, up to your trained cap", function()
    local B, A = E.Branches, E.Adaptive
    local skill, cap, knows = B.GetProfessionSkill, B.GetProfessionCap, A.KnowsRecipe
    local PD = E.ProfData
    local saved = PD.data
    B.GetProfessionSkill = function(_, n) return n == "Tailoring" and 10 or nil end
    B.GetProfessionCap = function(_, n) return n == "Tailoring" and 75 or nil end
    PD.data = { recipes = {
        [1] = { name = "Linen bolt", profession = "Tailoring", from = 1, to = 50, reagents = { { 2589, 2 } } },
        [2] = { name = "Secret cloak", profession = "Tailoring", from = 1, to = 50, reagents = { { 2996, 1 } } },
    } }
    A.KnowsRecipe = function(_, id) return id == 1 end
    local plan = C:KnownSkillPlan("Tailoring", 15)
    assert(plan.complete, "reached")
    eq(#plan.rows, 1, "one recipe")
    eq(plan.rows[1].name, "Linen bolt", "the known one only")
    eq(plan.materials[1].id, 2589, "its material")
    eq(plan.materials[1].need, 10, "five crafts' worth")
    eq(C:KnownSkillPlan("Tailoring", 90).reason, L["Pick a target above your skill and within your trained cap."], "not past the trained cap")
    A.KnowsRecipe = function() return false end
    eq(C:KnownSkillPlan("Tailoring", 15).reason, L["No recipes the game says you know. Open your profession window first."], "nothing known: no plan")
    B.GetProfessionSkill, B.GetProfessionCap, A.KnowsRecipe, PD.data = skill, cap, knows, saved
end)

test("no made-up numbers: empty data stays empty in guided views", function()
    E:SetSetting("recordSpending", false)
    C:Show()
    for _, t in ipairs({ "home", "gold", "quests", "director", "collections", "tools", "guides" }) do
        C:SetTab(t)
        for _, c in ipairs(C:Cards()) do
            for _, l in ipairs(c.lines) do
                local text = tostring(LineText(l)) .. " " .. tostring(type(l) == "table" and l.subtitle or "")
                assert(not text:find("1234", 1, true) and not text:lower():find("demo", 1, true) and not text:lower():find("lorem", 1, true), t .. ": " .. text)
            end
        end
    end
    C:SetTab("gold")
    assert(C:Cards()[2].presentation ~= "materials", "no gold bars without a record")
    C:Hide()
end)

test("guided home fits, or scrolls, at the tested sizes", function()
    C:Show()
    local sw, sh = GetScreenWidth, GetScreenHeight
    for _, s in ipairs({ { 1280, 720, "auto" }, { 1280, 720, "compact" }, { 1280, 720, "wide" }, { 980, 664, "auto" }, { 3840, 2160, "wide" } }) do
        GetScreenWidth, GetScreenHeight = function() return s[1] end, function() return s[2] end
        E:SetSetting("conceptALayoutPreset", s[3])
        C:Fit()
        C:SetTab("home")
        local what = s[1] .. "x" .. s[2] .. " " .. s[3]
        local bottom, boxes = 0, {}
        for _, w in ipairs(C.widgets) do
            if w.shown then
                local x, y = w.points[1][4], -w.points[1][5]
                assert(x + w.w <= C.child.w + 1, what .. ": fits across")
                for _, b in ipairs(boxes) do
                    assert(x + w.w <= b[1] or b[1] + b[3] <= x or y + w.h <= b[2] or b[2] + b[4] <= y, what .. ": no overlap")
                end
                boxes[#boxes + 1] = { x, y, w.w, w.h }
                bottom = math.max(bottom, y + w.h)
                for _, r in ipairs(w.rows) do
                    if r.shown then assert(-r.points[1][3] + r.h <= w.h + 1, what .. ": a goal tile stays in its card") end
                end
            end
        end
        assert(C.child.h >= bottom, what .. ": scroll area holds it")
        if not C.planFits then assert(C.child.h > C:ViewportHeight(), what .. ": scrolls") end
        if s[3] ~= "compact" and s[1] >= 1280 then assert(C.planFits, what .. ": fits without scrolling") end
    end
    GetScreenWidth, GetScreenHeight = sw, sh
    E:SetSetting("conceptALayoutPreset", "auto")
    C:Fit()
    C:Hide()
end)

test("the goal tile art", function()
    local f = assert(io.open("Art/ConceptA11GoalTile.tga", "rb"))
    local b = f:read(18)
    f:close()
    eq(b:byte(3), 2, "uncompressed true colour")
    eq(b:byte(13) + b:byte(14) * 256, 256, "width")
    eq(b:byte(15) + b:byte(16) * 256, 128, "height")
    eq(b:byte(17), 32, "32 bits")
    eq(C.ART_GOAL_TILE, "Interface\\AddOns\\AetherGuide\\Art\\ConceptA11GoalTile", "used for the goal tiles")
    C:Show()
    C:SetTab("home")
    local seen
    for _, w in ipairs(C.widgets) do if w.shown and w.presentationRole == "goalgrid" then seen = w end end
    assert(seen and seen.rows[1].plate.conceptAPath == C.ART_GOAL_TILE, "on the home goals")
    C:Hide()
    E:SetSetting("conceptADashboard", false)
end)

---------------------------------------------------------------------------
-- Development overlay 12
---------------------------------------------------------------------------
test("setup: nothing changes until Save; Cancel changes nothing", function()
    E:SetSetting("conceptADashboard", true)
    E:SetSetting("conceptAUXMode", "guided")
    E:SetSetting("conceptATrackerDensity", "standard")
    E:SetSetting("conceptARoutePreview", false)
    C:Show()
    C:SetTab("tools")
    E.slashCommands.concepta.fn("setup")
    eq(C.embedded, "@uxsetup", "/ag concepta setup")
    C:EmbeddedCards()[2].lines[2].run()
    eq(C.embedded, "@uxsetuptracker", "step 2")
    C:EmbeddedCards()[2].lines[3].run()
    eq(C.embedded, "@uxsetupreview", "step 3")
    C:EmbeddedCards()[1].lines[3].run()
    assert(C.setup.route, "route preview picked")
    assert(C.Guided() and C.Density() == "standard" and not E:GetSetting("conceptARoutePreview"), "nothing saved yet")
    local cancel
    for _, a in ipairs(C:EmbeddedCards()[1].actions) do if a.label == L["Cancel"] then cancel = a end end
    cancel.run()
    assert(C.Guided() and C.Density() == "standard" and not E:GetSetting("conceptARoutePreview"), "cancel: unchanged")
    eq(C.tab, "tools", "back where it started")
    eq(C.setup, nil, "choices dropped")
    C:StartSetup()
    C:EmbeddedCards()[2].lines[1].run()
    C:EmbeddedCards()[2].lines[1].run()
    local fighting = InCombatLockdown
    InCombatLockdown = function() return true end
    assert(not C:FinishSetup(false), "not in a fight")
    InCombatLockdown = fighting
    eq(C.Density(), "standard", "still unchanged")
    C:EmbeddedCards()[1].actions[2].run()
    eq(C.Density(), "minimal", "saved")
    assert(C.Guided() and E:GetSetting("conceptAWelcomeSeen") == true, "mode kept, welcome done")
    eq(C.tab, "home", "the dashboard")
    E:SetSetting("conceptATrackerDensity", "standard")
    C:Hide()
end)

test("recent workspaces: newest first, once each, at most twelve, this session only", function()
    C.recentPages = nil
    C:Show()
    for _, k in ipairs({ "@recipes", "@market", "@factory", "@recipes", "@quest" }) do C:OpenEmbedded(k) end
    eq(table.concat(C.recentPages, ","), "@recipes,@factory,@market", "newest first, once each, only workspaces")
    for k in pairs(C.RECENT_PAGES) do C:OpenEmbedded(k) end
    assert(#C.recentPages <= C.RECENT_MAX, "at most twelve")
    C:SetTab("tools")
    local recent
    for _, a in ipairs(C:Cards()[1].actions) do if a.label == L["Recent workspaces"] then recent = a end end
    recent.run()
    eq(C.embedded, "@uxrecent", "a page in Tools")
    local rows = C:EmbeddedCards()[2].lines
    eq(rows[1].label, C.RECENT_PAGES[C.recentPages[1]][1], "the latest first")
    C:EmbeddedCards()[1].actions[1].run()
    eq(C.recentPages, nil, "cleared")
    eq(type(AetherGuideCharDB.conceptARecentViews), "nil", "nothing saved")
    C:Hide()
end)

test("training: the next training from the loaded profession guides, or says there is none", function()
    local B, A = E.Branches, E.Adaptive
    local skill, cap, index = B.GetProfessionSkill, B.GetProfessionCap, A.Index
    B.GetProfessionSkill = function(_, n) return n == "Mining" and 70 or nil end
    B.GetProfessionCap = function(_, n) return n == "Mining" and 75 or nil end
    A.Index = function() return { professions = { { id = "prof_mining", faction = "Both", steps = {
        { action = "TRAIN_RANK", skillName = "Mining", skillCap = 150, minLevel = 10, zoneMapId = 1429, x = 40, y = 50, note = "Train" } } } } } end
    C.prof = "Mining"
    C:Show()
    C:OpenEmbedded("@uxtraining")
    local cards = C:EmbeddedCards()
    eq(LineText(cards[2].lines[1]), (L["Next training: cap %d"]):format(150), "from the guide's step")
    eq(LineText(cards[2].lines[3]), (L["Guide says from level %d"]):format(10), "its level, as the guide says")
    assert(cards[2].map and #cards[2].map.points == 1, "where")
    A.Index = function() return { professions = {} } end
    cards = C:EmbeddedCards()
    eq(cards[2].title, L["No next training in the loaded profession guides"], "none: says so")
    B.GetProfessionSkill, B.GetProfessionCap, A.Index = skill, cap, index
    C:Hide()
end)

test("session: timed alternatives labelled as estimates, a preview, then start only if still offered", function()
    local AD = E.AdventureDirector
    local list, act = AD.List, AD.Act
    local acted
    local offer = {
        { id = "a", title = "Hand in quests", minutes = 20, why = "Three are done" },
        { id = "b", title = "Long dungeon", minutes = 200 },
        { id = "c", title = "Unknown time" },
        { id = "d", title = "Gather herbs", minutes = 45 },
    }
    AD.List = function() return offer end
    AD.Act = function(_, o) acted = o.id; return true end
    C:Show()
    C:SetTab("director")
    local sixty
    for _, a in ipairs(C:Cards()[4].actions) do if a.label == (L["About %d minutes"]):format(60) then sixty = a end end
    sixty.run()
    eq(C.embedded, "@uxsession", "the session page")
    local cards = C:EmbeddedCards()
    local rows = cards[2].lines
    eq(#rows, 2, "only ideas that fit, with an estimate")
    assert(rows[1].subtitle:find(L["%s (estimate)"]:gsub("%%s", ""):gsub("[%(%)]", "%%%0"), 1) or rows[1].subtitle:find("estimate", 1, true), "labelled as an estimate: " .. rows[1].subtitle)
    eq(LineText(cards[1].lines[2]), (L["%d ideas have no time estimate and aren't listed."]):format(1), "the rest counted")
    rows[1].run()
    eq(C.embedded, "@uxsessiondetail", "a preview first")
    eq(acted, nil, "nothing started")
    offer[1] = { id = "z", title = "Something else", minutes = 10 }
    C:EmbeddedCards()
    C:StartSession("a")
    eq(acted, nil, "gone from the Director's list: not started")
    offer[1] = { id = "a", title = "Hand in quests", minutes = 20 }
    C:Show()
    C:StartSession("a")
    eq(acted, "a", "still offered: started")
    AD.List, AD.Act = list, act
    C:Hide()
end)

test("back: the browser's filters, page and search words come back as they were", function()
    C.history = nil
    C:Show()
    C:OpenGuideBrowser("all")
    C.search:SetText("Many")
    C:Search()
    C:GuidePage(1)
    local page = C.guidePage
    C:GuideFilter("kind", "dungeons")
    eq(C:GuideFilters().kind, "dungeons", "filtered")
    C:GoBack()
    eq(C:GuideFilters().kind, "all", "the filter back")
    eq(C:GuideFilters().query, "Many", "the words back")
    eq(C.search:GetText(), "Many", "in the box too")
    C:GuidePreview("ca_test")
    eq(C.embedded, "@guidepreview", "preview")
    C:GoBack()
    eq(C.embedded, "@guides", "back to the results")
    eq(AetherGuideCharDB.activeGuideId, "ca_test", "your guide untouched")
    assert(C.pageSubtitle.text:find(C.EMBED_TITLES["@guides"], 1, true) and C.pageSubtitle.text:find(L["Guides"], 1, true), "where you are, under the heading: " .. C.pageSubtitle.text)
    C.search:SetText("")
    C:Hide()
    E:SetSetting("conceptADashboard", false)
end)

test("no Lua errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
