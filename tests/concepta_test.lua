-- Concept A (ConceptA*.lua): the opt-in dashboard and tracker look. Off by
-- default; on, it takes the gear and /ag dashboard, paints the tracker and
-- can show the next guide points and a progress line under the step list.
-- Every view draws from what other modules know, reuses its frames, and
-- fits the screen; off, the usual dashboard and tracker are unchanged.
-- Development overlay 2 adds pages inside the window (the activity
-- center's rows through a bridge, 24 a page, at most 2,000), the guide
-- picker, recipes and materials, quest details, the home card order and
-- folds, the game's map art with a plain fallback, and keys.
-- DEV14 (Modern Glass): the Concept A window, its guided mode and its
-- tracker look were replaced by GlassDashboard.lua and GlassTracker.lua.
-- The tests of that retired window and tracker are gone; what stays here
-- is what the Glass pages still use (pages, rows, the bridge, settings,
-- the art). tests/modern_glass_test.lua tests the Glass UI itself.
-- Run from the repo root: lua5.1 tests/concepta_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
-- 10.0 (10-701): the classic tracker is made the first time it is used; these tests use it.
E.BuildClassicTracker(); E.MakeTrackerDialogs()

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

test("the tracker's progress bar and Next button are shared", function()
    local p = E.trackerParts
    assert(p.progressFill and p.progressBg and p.nextButton, "progressFill, progressBg, nextButton")
    assert(p.prevButton and p.skipButton and p.stepsButton, "the older parts are still there")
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

-- DEV14: the Modern Glass window draws the pages (GlassDashboard.lua).
E:SelectGuide(guide.id, 1)
C:Show()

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


---------------------------------------------------------------------------
-- Development overlay 6
---------------------------------------------------------------------------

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

---------------------------------------------------------------------------
-- Development overlay 12
---------------------------------------------------------------------------



test("no Lua errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
