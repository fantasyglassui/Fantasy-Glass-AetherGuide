-- Concept A (ConceptA.lua): the opt-in dashboard and tracker look. Off by
-- default; on, it takes the gear and /ag dashboard, paints the tracker and
-- can show the next guide points under the step list. Every view draws from
-- what other modules know, reuses its frames, and fits the screen; off, the
-- usual dashboard and tracker are unchanged.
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
AetherGuideDB = nil
UI.login()

local C = E.ConceptA
local D = E.Dashboard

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

test("all eleven views and six profession views draw", function()
    C:Show()
    assert(C:IsShown(), "open")
    eq(#C.TABS, 11, "views")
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
    local map = C.widgets[3].map
    assert(map.shown, "the route card has its preview")
    map.pins[2].scripts.OnClick(map.pins[2])
    E.SetWaypoint = before
    eq(got, guide.steps[2], "waypoint")
    assert(not map.pins[3].shown, "no third pin is drawn")
    local label = map.label.text
    assert(label:find("Guide points only", 1, true), label)
end)

test("search opens the Knowledge Center with the words, or its front page", function()
    local A = E.Adaptive
    local open, key = A.Open, nil
    A.Open = function(_, k) key = k end
    C:Show()
    C.search:SetText("test")
    C.search.scripts.OnEnterPressed(C.search)
    eq(key, "know:test", "search page")
    assert(not C:IsShown(), "steps aside")
    C:Show()
    C.search:SetText("  ")
    C.search.scripts.OnEnterPressed(C.search)
    eq(key, "knowledge", "front page")
    A.Open = open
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
    local launch, activity = C.Launch, C.Activity
    C.Launch = function(_, w) words[w] = true end
    C.Activity = function(_, k) pages[k] = true end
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
    C.Launch, C.Activity, C.Classic = launch, activity, classic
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
    assert(not C.widgets[3].map.pins[1].shown, "no pins drawn")
    E.GetActiveStep = gas
    for k, v in pairs(keep) do E[k] = v end
    C:Hide()
end)

test("chat goes through AetherGuide.Out, and every shown string through L", function()
    local f = io.open("ConceptA.lua")
    local src = f:read("*a")
    f:close()
    local code = src:gsub("%-%-[^\n]*", "")
    assert(not code:find("[^%w_.:]print%("), "no print")
    assert(not code:find("E:Print%("), "no E:Print")
    assert(not code:find("SetCVar") and not code:find("LoadAddOn") and not code:find("RegisterEvent%("), "nothing that spreads taint")
    for text in code:gmatch(":SetText%((\"[^\"]*\")%)") do
        assert(text == "\"AetherGuide\"", "a literal shown without L: " .. text)
    end
end)

test("no Lua errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
