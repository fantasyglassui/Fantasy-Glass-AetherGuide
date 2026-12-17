-- 9.0 work order 28 (9261-9270): interface workflow and accessibility, with
-- the whole add-on loaded and the stand-in game API. Each test is named by
-- its roadmap id and fails without that item's change.
-- Run from the repo root: lua5.1 tests/interface_workflow_test.lua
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
print("AetherGuide: interface workflow and accessibility")

function UnitLevel() return 24 end
function UnitClass() return "Mage", "MAGE" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Ilsa" end end
AetherGuideDB = nil
UI.login()
UI.classicLook() -- the classic dashboard and tracker, still a choice
local D, S, SP = E.Dashboard, E.DashboardSettings, E.SidePanel
local said = {}
local Out0, Print0 = E.Out, E.Print
local function Capture() said = {}; E.Out = function(t) said[#said + 1] = tostring(t) end; E.Print = function(_, t) said[#said + 1] = tostring(t) end end
local function Release() E.Out, E.Print = Out0, Print0 end
local function Said() return table.concat(said, "\n") end

---------------------------------------------------------------------------
test("9263 pin commands: first in Commands, in the side panel and on the home, with hints", function()
    AetherGuideDB.pinnedCommands = nil
    assert(S.SetPinned("bags", true))
    assert(S.SetPinned("/ag party", true), "a typed /ag is fine")
    local ok, why = S.SetPinned("nosuchword", true)
    eq(ok, false); eq(why, "unknown")
    eq(table.concat(S.Pins(), ","), "bags,party")
    -- The Commands section: the pinned ones first, still one row a command.
    local rows = S.Rows("commands")
    eq(rows[1].label, "/ag bags"); eq(rows[2].label, "/ag party")
    eq(rows[1].pinned, true)
    local n = 0
    for _, r in ipairs(rows) do if r.id == "cmd:party" then n = n + 1 end end
    eq(n, 1, "no second row")
    -- Hints: party needs a group; in one it doesn't say so.
    function IsInGroup() return false end
    eq(S.Availability("party", S.PinContext()), "Only does something in a group.")
    assert(rows[2].tip:find("Only does something in a group.", 1, true), rows[2].tip)
    function IsInGroup() return true end
    eq(S.Availability("party", S.PinContext()), nil)
    eq(S.Availability("keys", { combat = true }), "Waits until the fight is over.")
    eq(S.Availability("bosscard", { instance = false }), "Only does something in a dungeon or raid.")
    -- A part of AetherGuide turned off says how to turn it back on.
    local PS = E.ProductSystems
    local sys = PS:ForWord("wealth")
    if sys then
        PS:Set(sys, false)
        assert(S.Availability("wealth", {}):find("/ag setup on", 1, true), "turned off")
        PS:Set(sys, true)
    end
    -- The row's pin button toggles it.
    eq(rows[1].pin.get(), true)
    rows[1].pin.toggle()
    eq(S.IsPinned("bags"), false)
    S.SetPinned("bags", true)
    -- Running is the same as typing it.
    local got
    local was = SlashCmdList.AETHERGUIDE
    SlashCmdList.AETHERGUIDE = function(t) got = t end
    for _, r in ipairs(S.Rows("commands")) do if r.id == "cmd:party" then r.run() end end
    SlashCmdList.AETHERGUIDE = was
    eq(got, "party")
    -- The side panel: a Pinned heading, a button each, a line under one with a hint.
    function IsInGroup() return false end
    local sp = SP.PinnedRows({})
    local words, hints = {}, 0
    for _, r in ipairs(sp) do if r.word then words[#words + 1] = r.word end; if r.text and r.text:find("group", 1, true) then hints = hints + 1 end end
    eq(table.concat(words, ","), "party,bags")
    eq(hints, 1, "the hint under party")
    -- The home: a Pinned commands row with a chip each.
    local found
    for _, sec in ipairs(D.HomeSections({})) do if sec.def.id == "pinnedCommands" then found = sec end end
    assert(found and #found.items == 2, "home row")
    -- At most PIN_MAX.
    local words8 = { "next", "find", "now", "alt", "pace", "atlas", "gps", "wealth", "rares" }
    for _, w in ipairs(words8) do S.SetPinned(w, true) end
    eq(#S.Pins(), S.PIN_MAX)
    ok, why = S.SetPinned("bug", true)
    eq(ok, false); eq(why, "full")
    -- /ag panel pins and unpin.
    Capture()
    E.slashCommands.panel.fn("pins")
    E.slashCommands.panel.fn("unpin party")
    Release()
    assert(Said():find("/ag party", 1, true), Said())
    eq(S.IsPinned("party"), false)
    AetherGuideDB.pinnedCommands = nil
end)

---------------------------------------------------------------------------
test("9264 layout check: overlapping windows found, reset to defaults and undone", function()
    local WL = E.WindowLayout
    -- Pure: two that overlap a lot, one that only touches.
    local o = WL.Overlaps({ { l = 0, b = 0, w = 100, h = 100 }, { l = 50, b = 50, w = 100, h = 100 }, { l = 150, b = 0, w = 50, h = 50 } })
    eq(#o, 1); eq(o[1].a, 1); eq(o[1].b, 2); eq(o[1].share, 0.25)
    eq(#WL.Overlaps({ { l = 0, b = 0, w = 100, h = 100 }, { l = 95, b = 0, w = 100, h = 100 } }), 0, "a sliver isn't an overlap")
    -- Real windows: the dashboard right over the tracker.
    local function Place(f, l, b, w, h)
        f.GetLeft = function() return l end; f.GetBottom = function() return b end
        f.GetWidth = function() return w end; f.GetHeight = function() return h end
    end
    D:Show()
    local tracker, dash = _G.AetherGuideTrackerFrame, _G.AetherGuideDashboard
    tracker:Show()
    Place(tracker, 100, 400, 392, 200)
    Place(dash, 200, 300, 1000, 640)
    local found = WL:Check()
    assert(#found >= 1, "found")
    local hit = false
    for _, c in ipairs(found) do if (c.ids[1] == "tracker" and c.ids[2] == "dashboard") or (c.ids[2] == "tracker" and c.ids[1] == "dashboard") then hit = true end end
    assert(hit, "tracker and dashboard")
    Capture(); E.ResetPart("check"); Release()
    assert(Said():find("cover each other", 1, true), Said())
    -- Moved apart: none.
    Place(dash, 700, 0, 600, 300)
    for _, c in ipairs(WL:Check()) do assert(not (c.ids[1] == "tracker" and c.ids[2] == "dashboard"), "apart now") end
    -- Reset keeps the old places; undo puts them back.
    AetherGuideDB.point = { "TOPLEFT", "UIParent", "TOPLEFT", 900, -500 }
    AetherGuideDB.size = { w = 500, h = 300 }
    AetherGuideDB.arrowPoint = { "CENTER", "UIParent", "CENTER", 10, 20 }
    AetherGuideDB.panels = { dashboard = { "LEFT", "LEFT", 5, 6 }, pace = { "TOP", "TOP", 1, 2 } }
    eq(WL:CanUndo(), false)
    Capture(); E.ResetPart("layout"); Release()
    eq(AetherGuideDB.point[4], 40, "tracker back"); eq(AetherGuideDB.size, nil)
    eq(AetherGuideDB.arrowPoint, nil, "arrow back"); eq(AetherGuideDB.panels, nil, "windows back")
    eq(WL:CanUndo(), true)
    Capture(); E.ResetPart("undo"); Release()
    eq(AetherGuideDB.point[4], 900, "tracker place again"); eq(AetherGuideDB.size.w, 500)
    eq(AetherGuideDB.arrowPoint[4], 10); eq(AetherGuideDB.panels.pace[3], 1); eq(AetherGuideDB.panels.dashboard[1], "LEFT")
    eq(dash.points[#dash.points][1], "LEFT", "the open dashboard moved too")
    eq(WL:CanUndo(), false, "once")
    Capture(); E.ResetPart("undo"); Release()
    assert(Said():find("no layout reset", 1, true), Said())
    -- The settings rows: check and put back always, undo only when there is one.
    local ids = {}
    for _, r in ipairs(S.Rows("look")) do ids[r.id] = true end
    assert(ids["action:layoutCheck"] and ids["action:layoutReset"] and not ids["action:layoutUndo"], "rows")
    D:Hide()
end)

---------------------------------------------------------------------------
test("9265 compact or full per panel, kept for each workspace on its own", function()
    local DP, W = E.DashboardPanels, E.Workspaces
    AetherGuideCharDB.dashDensity, AetherGuideCharDB.dashWorkspaces = nil, nil
    -- A home row with six short items.
    D:AddHomeSection({ id = "testRow", order = 1, head = "Test row", items = function()
        local out = {}
        for i = 1, 6 do out[i] = { text = "T" .. i } end
        return out
    end })
    local function Chips()
        D:RefreshHome()
        for _, r in ipairs(D.homeRows) do if r.id == "testRow" then return #r.chips end end
        return 0
    end
    D:Show()
    local full = Chips()
    assert(full >= 4, "more than compact shows: " .. full)
    eq(DP:Density("testRow"), "expanded")
    -- No workspace: compact here.
    DP:ToggleDensity("testRow")
    eq(DP:Density("testRow"), "compact")
    eq(Chips(), DP.COMPACT.section)
    eq(DP:Limit("picks", "picks", 5), 5, "other panels as they were")
    -- Two workspaces, each its own.
    assert(W:Save("Questing")); assert(W:Save("Crafting"))
    W:Use("Questing", true)
    eq(DP:Density("testRow"), "expanded", "a new workspace starts full")
    DP:SetDensity("picks", "compact")
    eq(DP:Limit("picks", "picks", 5), DP.COMPACT.picks)
    W:Use("Crafting", true)
    eq(DP:Limit("picks", "picks", 5), 5, "Crafting keeps its own")
    DP:SetDensity("testRow", "compact")
    eq(Chips(), DP.COMPACT.section)
    W:Use("Questing", true)
    eq(Chips(), full, "Questing shows it full")
    eq(DP:Density("picks"), "compact", "and its picks compact")
    eq(DP:Density("testRow", ""), "compact", "no workspace: still its own")
    -- The settings row: Full or Compact, and the click toggles.
    local row
    for _, r in ipairs(DP:Rows()) do if r.panel == "testRow" then row = r end end
    eq(row.density.text(), "Full")
    row.density.toggle()
    eq(DP:Density("testRow"), "compact")
    D:OpenSettingsSection(D.PANELS_SECTION)
    -- A deleted workspace takes its own with it.
    W:Delete("Crafting")
    eq(DP:Density("testRow", "Crafting"), "expanded")
    eq(AetherGuideCharDB.dashDensity.Crafting, nil, "gone from the saved table")
    for i, sec in ipairs(D.homeSections) do if sec.id == "testRow" then table.remove(D.homeSections, i) break end end
    D:Hide()
end)

---------------------------------------------------------------------------
test("9266 charts as tables: the same numbers in text, for every chart", function()
    local A = E.Access
    local lines = A.TableLines({ { label = "Kind" }, { label = "Total", right = true } }, { { "Quests", "1200" }, { "Items", "7" } })
    eq(lines[1], "Kind   | Total")
    eq(lines[2], "-------+------")
    eq(lines[3], "Quests |  1200")
    eq(lines[4], "Items  |     7", "numbers line up on the right")
    local ids = {}
    for _, c in ipairs(A:ChartList()) do ids[c.id] = true end
    assert(ids.coverage and ids.gathering and ids.incidents, "every chart has a table")
    -- The gathering heat map's table: the busiest squares, in order.
    local map = 1429
    E.MyPins = E.MyPins or {}
    local here0 = E.MyPins.Here
    E.MyPins.Here = function() return map end
    AetherGuideDB.gatherHeat = { [map] = { ["10:20"] = { n = 6, k = { Peacebloom = 6 } }, ["3:4"] = { n = 1, k = { Silverleaf = 1 } } } }
    local g = A:ChartLines("gathering")
    eq(g[1], "Gathering heat map")
    assert(g[4]:find("21, 41", 1, true) and g[4]:find("Peacebloom", 1, true) and g[4]:find("6 | Peacebloom", 1, true), g[4])
    assert(g[5]:find("Silverleaf", 1, true), "second")
    Capture(); E.slashCommands.see.fn("chart gathering"); E.slashCommands.see.fn("charts"); Release()
    assert(Said():find("Peacebloom", 1, true) and Said():find("incidents", 1, true), Said())
    AetherGuideDB.gatherHeat = nil
    E.MyPins.Here = here0
    -- Coverage: bars by default, a table with the setting on.
    local DV = E.DataIntelView
    if DV and DV.CoverageLines then
        local cov = { kinds = { { kind = "quest", total = 10, named = 10, placed = 5, verified = 2 } }, zones = {}, professions = {} }
        local bars = table.concat(DV.CoverageLines(cov), "\n")
        assert(bars:find("|T", 1, true), "bars")
        E:SetSetting("accessChartText", true)
        local t = table.concat(DV.CoverageLines(cov), "\n")
        E:SetSetting("accessChartText", false)
        assert(not t:find("|T", 1, true) and t:find("50%", 1, true) and t:find("20%", 1, true) and t:find(" | ", 1, true), t)
    end
    eq(A:ChartLines("nope"), nil)
end)

---------------------------------------------------------------------------
test("9269 warning previews: each one shown on request, marked, with whether it's on", function()
    local A = E.Access
    local banner, errline, sounds = {}, {}, {}
    RaidWarningFrame = UI.newRegion("Frame"); ChatTypeInfo = { RAID_WARNING = {} }
    function RaidNotice_AddMessage(_, text) banner[#banner + 1] = text end
    UIErrorsFrame = UI.newRegion("Frame"); function UIErrorsFrame:AddMessage(text) errline[#errline + 1] = text end
    local PlaySound0 = PlaySound
    function PlaySound(id) sounds[#sounds + 1] = id end
    -- Nothing shows by itself.
    UI.fire("PLAYER_ENTERING_WORLD", false, true); UI.runTimers(3)
    for _, t in ipairs(banner) do assert(not t:find("Preview", 1, true), "no preview by itself") end
    eq(#errline, 0)
    -- Every kind has a preview and a row under Safety.
    local rows = {}
    for _, r in ipairs(S.Rows("safety")) do rows[r.id] = r end
    for _, a in ipairs(A.ALERTS) do assert(rows["action:preview_" .. a.id], "row for " .. a.id) end
    -- Each one, clearly marked.
    Capture()
    E.slashCommands.see.fn("alert banner")
    E.slashCommands.see.fn("alert errorline")
    E.slashCommands.see.fn("alert chat")
    rows["action:preview_sound"].run()
    Release()
    assert(banner[#banner]:find("^Preview: ") and banner[#banner]:find("(a test, nothing is wrong)", 1, true), banner[#banner])
    assert(errline[1]:find("^Preview: "), "error line")
    assert(Said():find("Preview: Elite enemies", 1, true), "chat")
    eq(#sounds, 1, "the sound played once")
    assert(Said():find("Previewed: Warning sound", 1, true), Said())
    -- The test part: on or off, and what turns it on.
    E:SetSetting("dangerSound", false)
    local state, off = A:AlertStatus("sound")
    eq(state, "off"); eq(off[1], "dangerSound")
    assert(A:AlertStatusText("sound"):find("turned on by", 1, true))
    E:SetSetting("dangerSound", true)
    eq(A:AlertStatus("sound"), "on")
    -- Not offered by the game: says so instead of failing.
    local saved = UIErrorsFrame
    UIErrorsFrame = nil
    local ok, why = A:PreviewAlert("errorline")
    eq(ok, false); eq(why, "unavailable"); eq(A:AlertStatus("errorline"), "unavailable")
    UIErrorsFrame = saved
    -- The arrow: the line says Preview and holds while the arrow task runs.
    local AH = E.ArrowHints
    if AH and AH.Ensure and AH.Ensure() then
        assert(A:PreviewAlert("arrow"))
        assert(AH.floorText:GetText():find("^Preview: "), "above the arrow")
        AH:Update(true)
        assert(AH.floorText:GetText():find("^Preview: "), "held")
        AH.previewUntil = 0
        AH:Update(true)
        assert(not AH.floorText:IsShown() or not (AH.floorText:GetText() or ""):find("Preview", 1, true), "back after")
    end
    Capture(); E.slashCommands.see.fn("alerts"); Release()
    assert(Said():find("banner", 1, true) and Said():find("arrow", 1, true), "the list")
    PlaySound = PlaySound0
end)

---------------------------------------------------------------------------
test("9268 undo the first-run setup: settings back, progress kept", function()
    local PX, PS = E.ProductExperience, E.ProductSystems
    AetherGuideDB.onboardingUndo = nil
    eq(PX:CanUndoSetup(), false)
    local mode0, compact0 = E:GetSetting("stepReadingLevel"), AetherGuideDB.compact == true
    local sound0 = E:GetSetting("dangerSound")
    local onBefore = #PS:OnList()
    -- Progress that must stay.
    AetherGuideCharDB.stepIndex = 17
    AetherGuideCharDB.guideProgress = { someGuide = 12 }
    E.Onboarding:Data().done.basics = true
    -- The wizard starts: things are kept.
    local rows = {}
    E.ActivityPages.psetup("psetup:1", rows, function() end)
    eq(PX:CanUndoSetup(), true)
    -- The setup changes things.
    PX:ToggleActivity(PS.ACTIVITIES[1].id)
    PX:SetMode(mode0 == "expert" and "beginner" or "expert")
    E:SetSetting("dangerSound", not sound0)
    PS:SetOnly({})
    AetherGuideDB.compact = not compact0
    E.ActivityPages.psetup("psetup:1", {}, function() end) -- back to page 1: still the first things kept
    E.ActivityPages.psetup("psetup:5", rows, function() end)
    eq(PX:SetupDone(), true)
    local found = false
    for _, r in ipairs(rows) do if type(r.text) == "string" and r.text:find("Undo: put my settings back", 1, true) then found = true end end
    assert(found, "the last page offers undo")
    local changes, other = PX:UndoChanges()
    assert(#changes >= 2 and other.parts and other.look, "what it would change")
    -- Undo.
    Capture(); E.slashCommands.setup.fn("undo"); Release()
    assert(Said():find("put back", 1, true), Said())
    eq(E:GetSetting("stepReadingLevel"), mode0, "experience back")
    eq(E:GetSetting("dangerSound"), sound0, "a setting back")
    eq(AetherGuideDB.compact == true, compact0, "the look back")
    eq(#PS:OnList(), onBefore, "parts back on")
    eq(next(PX:Activities()), nil, "activities back")
    -- Progress untouched.
    eq(AetherGuideCharDB.stepIndex, 17); eq(AetherGuideCharDB.guideProgress.someGuide, 12)
    eq(E.Onboarding:Data().done.basics, true); eq(PX:SetupDone(), true, "the setup stays done")
    eq(PX:CanUndoSetup(), false, "once")
    Capture(); E.slashCommands.setup.fn("undo"); Release()
    assert(Said():find("Nothing to undo", 1, true), Said())
    -- A suggested setting applied by itself keeps things first, too.
    PX:ApplyRec("nonexistent")
    eq(PX:CanUndoSetup(), true)
    AetherGuideDB.onboardingUndo = nil
end)

---------------------------------------------------------------------------
test("9270 context help: a panel opens its own help entry, and the entry leads back", function()
    local PH = E.ProductHelp
    -- Which entry each place opens.
    eq(D.HelpEntry("settings", "travel"), "travel")
    eq(D.HelpEntry("settings", "map"), "arrow")
    eq(D.HelpEntry("dungeons"), "dungeons")
    eq(D.HelpEntry("foryou"), "dashboard")
    local _, label = D.HelpEntry("settings", "travel")
    eq(label, "Settings: Travel")
    for _, sec in ipairs(E.SETTING_SECTIONS) do assert(PH:Exists((D.HelpEntry("settings", sec.id))), "an entry for " .. sec.id) end
    for _, k in ipairs(D.KINDS) do assert(PH:Exists((D.HelpEntry(k.id))), "an entry for " .. k.id) end
    -- The ? on the pill, from Settings: Travel.
    D:Show()
    D:OpenSettingsSection("travel")
    local opened
    local KC = E.KnowledgeCenter
    local open0 = KC.OpenPage
    KC.OpenPage = function(_, page) opened = page; return true end
    D.Parts().helpButton.scripts.OnClick(D.Parts().helpButton)
    KC.OpenPage = open0
    eq(opened, "phelp:travel", "straight to the entry")
    eq(D:IsShown(), false, "the dashboard steps aside")
    -- The entry's first row goes back where you were.
    local rows, pages = {}, {}
    E.ActivityPages.phelp("phelp:travel", rows, function(p) pages[#pages + 1] = p end)
    assert(rows[1].text:find("Back to Settings: Travel", 1, true), rows[1].text)
    assert(rows[2].text:find("Help center", 1, true), "and the help center after")
    rows[1].onClick()
    eq(D:IsShown(), true, "open again")
    eq(D:View(), "settings"); eq(D.settingsSection, "travel", "on the same section")
    eq(PH.returnTo, nil, "used once")
    -- One of the basics has its own entry now (the arrow, from Map and arrow).
    rows = {}
    E.ActivityPages.phelp("phelp:arrow", rows, function() end)
    local text = {}
    for _, r in ipairs(rows) do text[#text + 1] = tostring(r.text) end
    assert(table.concat(text, "\n"):find("The arrow", 1, true), table.concat(text, "\n"))
    -- Opened another way, the help has no way back.
    PH:Open("travel")
    rows = {}
    E.ActivityPages.phelp("phelp:travel", rows, function() end)
    assert(not rows[1].text:find("Back to", 1, true), "no back row")
    D:Hide()
end)

---------------------------------------------------------------------------
test("9261 keyboard: Tab order, a visible focus, Enter uses it, Shift-Tab goes back", function()
    local shift = false
    function IsShiftKeyDown() return shift end
    D:Show()
    D:ApplyLayout(D.WIDTH)
    local parts = D.Parts()
    local list = D:FocusList()
    assert(#list > 10, "controls: " .. #list)
    eq(list[1].region, parts.search, "the search box first")
    eq(list[2].region, parts.helpButton, "then the pill's buttons")
    -- The order: pill, rail, the view, Right now.
    local at = {}
    for i, it in ipairs(list) do at[it.region] = i end
    assert(at[parts.close] < at[parts.rail.kinds[1]], "pill before rail")
    assert(at[parts.rail.more] < at[parts.home.customize], "rail before the home's controls")
    assert(at[parts.home.customize] and at[parts.right.quick[1].switch], ("customize %s, switch %s, narrow %s, right %s"):format(tostring(at[parts.home.customize]), tostring(at[parts.right.quick[1].switch]), tostring(D.narrow), tostring(parts.right:IsShown())))
    assert(at[parts.home.customize] < at[parts.right.quick[1].switch], "Right now last")
    -- Tab: the box, and the frame is drawn round it.
    eq(D:Key("TAB"), true, "Tab is used")
    eq(D.focusRegion, parts.search)
    local ring = parts.focusRing
    eq(ring:IsShown(), true, "visible focus")
    eq(ring.points[1][2], parts.search, "round the focused control")
    -- Tab in the box moves on as well.
    parts.search.scripts.OnTabPressed(parts.search)
    eq(D.focusRegion, parts.helpButton)
    eq(ring.points[1][2], parts.helpButton)
    -- Shift-Tab goes back.
    shift = true; D:Key("TAB"); shift = false
    eq(D.focusRegion, parts.search, "back")
    -- To the Settings button and Enter: the settings open.
    while D.focusRegion ~= parts.settingsButton do D:Key("TAB") end
    eq(D:Key("ENTER"), true)
    eq(D:View(), "settings", "Enter used it")
    -- The settings' rows are in the order too; Enter on a section opens it.
    list = D:FocusList()
    local sectionRow
    for _, it in ipairs(list) do if it.region.def and it.region.def.section == "display" then sectionRow = it.region end end
    assert(sectionRow, "a section row")
    while D.focusRegion ~= sectionRow do D:Key("TAB") end
    D:Key("SPACE")
    eq(D.settingsSection, "display", "Space opened it")
    -- A switch row: Enter flips the setting.
    local toggleRow
    for _, it in ipairs(D:FocusList()) do
        local sp = it.region.spec
        if sp and sp.kind == "toggle" and sp.key then toggleRow = it.region; break end
    end
    assert(toggleRow, "a switch row")
    local before = toggleRow.spec.get()
    D.focusRegion = toggleRow
    D:Key("ENTER")
    eq(toggleRow.spec.get(), not before, "flipped")
    D:Key("ENTER")
    eq(toggleRow.spec.get(), before, "and back")
    -- Wraps round from the last to the first.
    list = D:FocusList()
    D.focusRegion = list[#list].region
    D:Key("TAB")
    eq(D.focusRegion, list[1].region, "wraps")
    -- Enter with nothing in focus goes on to the game; in combat every key does.
    D.focusRegion = nil
    eq(D:Key("ENTER"), false)
    local combat0 = InCombatLockdown
    function InCombatLockdown() return true end
    eq(D:Key("TAB"), false, "combat: the game gets it")
    InCombatLockdown = combat0
    D:Hide()
    eq(ring:IsShown(), false, "the frame goes with the window")
    eq(D.focusRegion, nil)
    Capture(); E.slashCommands.keys.fn(""); Release()
    assert(Said():find("Tab and Shift-Tab", 1, true), "/ag keys says how")
end)

print(("%d passed, %d failed"):format(passed, failed))
if #UI.errors > 0 then print("errors:\n" .. table.concat(UI.errors, "\n")) end
if failed > 0 then os.exit(1) end
