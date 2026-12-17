-- Modern Glass (DEV14): the primary dashboard and tracker. C.PRIMARY makes
-- them the defaults; the settings (and /ag glass on/off) still bring back
-- the classic dashboard and tracker, and there is only ever one tracker.
-- The terrain evidence the campaign checks read is a load-on-demand module.
-- Run from the repo root: lua5.1 tests/modern_glass_test.lua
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
print("AetherGuide: Modern Glass")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()

local C, D, N = E.ConceptA, E.Dashboard, E.TerrainNavigation
local host = E.trackerParts.frame
local parents = {}
local setParent = host.SetParent
host.SetParent = function(self, p) parents[#parents + 1] = p; self.parent = p; if setParent then setParent(self, p) end end

test("loads and logs in without an error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(E.GlassFrame and C.GlassTrackerActive, "the Glass files")
end)

test("Modern Glass is the primary look: one switch, two settings that default to it", function()
    eq(C.PRIMARY, true, "primary")
    for _, def in ipairs(E.settingDefs) do
        if def.key == "conceptADashboard" or def.key == "conceptATracker" then
            eq(def.default, C.PRIMARY, def.key)
            assert(def.label and def.tooltip, def.key .. " has a label and a tip")
        end
    end
    eq(C.Enabled(), true, "dashboard")
    eq(C.TrackerEnabled(), true, "tracker")
    eq(C:GlassTrackerActive(), true, "the Glass tracker is the one shown")
end)

test("the gear and /ag dashboard open Modern Glass; the classic dashboard stays shut", function()
    C:Hide(); D:Hide()
    E.OnGearClick()
    eq(C:IsShown(), true, "gear: Modern Glass")
    eq(D:IsShown(), false, "never both")
    C:Hide()
    D:Show() -- an old link to the classic dashboard
    eq(C:IsShown(), true, "old links open Modern Glass")
    eq(D:IsShown(), false, "and not the classic one")
    C:Hide()
end)

test("/ag glass off: the classic dashboard and tracker are back; on: Modern Glass again", function()
    SlashCmdList["AETHERGUIDE"]("glass off")
    UI.runTimers(2)
    eq(E:GetSetting("conceptADashboard"), false, "dashboard setting")
    eq(E:GetSetting("conceptATracker"), false, "tracker setting")
    eq(C:GlassTrackerActive(), false, "Glass tracker off")
    eq(parents[#parents], UIParent, "the classic tracker is back under UIParent")
    E.OnGearClick()
    eq(D:IsShown(), true, "gear: the classic dashboard")
    eq(C:IsShown(), false, "not Modern Glass")
    D:Hide()
    SlashCmdList["AETHERGUIDE"]("glass on")
    UI.runTimers(2)
    eq(C:GlassTrackerActive(), true, "Glass tracker on")
    assert(parents[#parents] ~= UIParent, "the classic frame waits under a hidden parent")
    eq(D:IsShown(), false, "classic dashboard shut")
    C:Hide()
end)

test("in a fight the tracker switch waits for the end of the fight", function()
    local combat = InCombatLockdown
    InCombatLockdown = function() return true end
    local before = #parents
    E:SetSetting("conceptATracker", false)
    eq(#parents, before, "nothing reparented in a fight")
    eq(C:GlassTrackerActive(), true, "still Glass")
    InCombatLockdown = combat
    UI.fire("PLAYER_REGEN_ENABLED")
    UI.runTimers(1)
    eq(C:GlassTrackerActive(), false, "switched after the fight")
    E:SetSetting("conceptATracker", true)
    UI.runTimers(1)
    eq(C:GlassTrackerActive(), true, "and back")
end)

test("terrain evidence: not loaded at login, loaded on the first real lookup, never by the travel planner", function()
    eq(N:EvidenceLoaded(), false, "not at login")
    eq(N:DirectedCampaignCost(1413, 0.352, 0.278, 0.353, 0.279, true), nil, "a peek doesn't load it")
    eq(N:EvidenceLoaded(), false, "still not loaded")
    local combat = InCombatLockdown
    InCombatLockdown = function() return true end
    eq(N:DirectedCampaignCost(1413, 0.352, 0.278, 0.353, 0.279), nil, "in a fight: unknown, nothing loaded")
    InCombatLockdown = combat
    eq(N:EvidenceLoaded(), false, "not loaded in a fight")
    eq(N:DirectedCampaignCost(1413, 0.352, 0.278, 0.353, 0.279), 17, "loaded on demand: the measured cost")
    eq(N:EvidenceLoaded(), true, "loaded now")
    local ev = N:BasePointEvidence({ action = "ACCEPT", zoneMapId = 1411, x = 52.0, y = 43.7 })
    eq(ev and ev.base, "ground", "point evidence")
end)

---------------------------------------------------------------------------
-- The pages, against the design targets (docs: the Modern Glass reference)
---------------------------------------------------------------------------
local steps = {}
for n = 1, 48 do
    local action = n % 3 == 1 and "ACCEPT" or n % 3 == 2 and "COMPLETE" or "TURNIN"
    steps[n] = { action = action, questId = 9200 + math.floor((n - 1) / 3), zoneMapId = 1429, x = 34.5, y = 84.2,
        note = "Step " .. n .. " note." }
end
local guide = { id = "glass_test", title = "Elwynn Forest (1-12)", faction = "Alliance", category = "Complete Campaign (12-60)",
    minLevel = 1, maxLevel = 12, steps = steps }
E:RegisterGuide(guide)
-- The turn-in NPC of the quest the current step hands in (the NPC data's own record).
E.ReferenceWorld.npcs = { [7001] = { name = "Auntie Bernice Stonefield", questEnds = { 9208 }, questStarts = {} } }
if E.DataSources then E.DataSources.reverse = nil end

UIParent.w, UIParent.h = 1920, 1080
local function Layout() return C.glassLayout end
local function Cards(style)
    local out = {}
    for _, c in ipairs(Layout().cards) do if not style or c.style == style then out[#out + 1] = c end end
    return out
end
local function Primary(layout)
    local n = 0
    for _, c in ipairs(layout.cards) do for _, a in ipairs(c.actions) do if a.primary then n = n + 1 end end end
    return n
end
local function Card(key)
    for _, c in ipairs(Layout().cards) do if c.key == key then return c end end
end

test("Today: header tabs, the guide banner, sections, the objective as the largest card, route, two next steps", function()
    E:SelectGuide(guide.id, 27) -- quest 9208's turn-in, in the third section
    C:Show(); C:SetTab("home")
    local L = Layout()
    eq(L.tab, "home", "Today")
    eq(L.header.tabs[1], "Today", "tabs"); eq(L.header.tabs[2], "Guides", "tabs"); eq(L.header.tabs[3], "Tools", "tabs")
    assert(L.header.search and L.header.close, "search and close in the header")
    local cards = C:GlassToday(guide, 27, guide.steps[27])
    assert(cards[1].lines[1]:find("of %d+ steps") and cards[1].lines[1]:find("%%"), "banner: " .. tostring(cards[1].lines[1]))
    local hero, sections, focus, route, nextCard = Cards("hero")[1], Cards("sections")[1], Cards("focus")[1], Cards("route")[1], Cards("next")[1]
    assert(hero and sections and focus and route and nextCard, "all five parts")
    assert(focus.width > sections.width and focus.width > route.width, "the objective is the widest")
    -- Sections: completed, current, upcoming.
    local states = {}
    for _, row in ipairs(cards[2].lines) do states[#states + 1] = row.sectionState end
    eq(states[1], 2, "first section completed"); eq(states[3], 1, "third current"); eq(states[4], 0, "fourth upcoming")
    assert(cards[2].lines[1].subtitle:find("Completed", 1, true), cards[2].lines[1].subtitle)
    assert(cards[2].lines[3].subtitle:find("Current", 1, true), cards[2].lines[3].subtitle)
    -- The objective: action, NPC, zone and coordinates together; one blue button.
    eq(cards[3].kicker, "Current objective", "kicker")
    eq(cards[3].lines[1].label, "Auntie Bernice Stonefield", "the NPC")
    eq(cards[3].lines[2].label, "Elwynn Forest • 34.5, 84.2", "zone and coordinates")
    eq(focus.actions[1].label, "Continue guide", "its button"); eq(focus.actions[1].primary, true, "blue")
    -- Route preview: the destination (and you), a quiet Travel itinerary.
    assert(cards[4].map and cards[4].map.focused, "the map shows the destination only")
    eq(#cards[4].map.points, 1, "one destination")
    eq(route.actions[1].label, "Travel itinerary", "travel itinerary"); eq(route.actions[1].primary, false, "not blue")
    -- Up next: two steps.
    eq(#cards[5].lines, 2, "two next steps")
    eq(Primary(L), 1, "one blue action on Today")
    eq(Card("attention"), nil, "no blocker: no attention card")
end)

test("Today: a blocker gets its own card only when there is one", function()
    local cc = E.CampaignContinuity
    local real = cc.StepRecovery
    cc.StepRecovery = function() return { text = "Reach level 9 before accepting this quest." } end
    C:Render()
    local card = Card("attention")
    assert(card, "the attention card")
    eq(card.actions[1].primary, false, "its action is quiet")
    eq(Primary(Layout()), 1, "still one blue action")
    cc.StepRecovery = real
    C:Render()
    eq(Card("attention"), nil, "gone again")
end)

test("Today without a guide: honest empty state, one way on", function()
    local cards = C:GlassToday(nil, 1, nil)
    eq(#cards, 2, "banner and objective only")
    eq(cards[2].actions[1].label, "Find a guide", "pick a guide"); eq(cards[2].actions[1].primary, true, "blue")
end)

test("Guides: library banner, five tabs, the main campaign by level, a preview with one primary action", function()
    C:SetTab("guides")
    local L = Layout()
    local banner = Cards("guide-banner")[1]
    eq(banner.title, "Guide library", "banner")
    local tabs = {}
    for _, a in ipairs(banner.actions) do tabs[#tabs + 1] = a.label; eq(a.primary, false, a.label .. " is a tab, not the action") end
    eq(table.concat(tabs, "|"), "Leveling|In progress|Favorites|All guides|Other routes", "tabs")
    local list = Cards("guide-list")[1]
    eq(list.title, "Main leveling campaign", "the Leveling tab lists the main campaign")
    local cards = C:Cards()
    local last = 0
    local matches = C:CurrentGuideResults()
    for _, m in ipairs(matches) do
        local lo = m.entry.minLevel or 0
        assert(lo >= last, "ordered by level: " .. m.entry.title)
        last = lo
    end
    local subtitles = {}
    for _, row in ipairs(cards[2].lines) do if type(row) == "table" and row.subtitle then subtitles[row.subtitle] = true end end
    assert(subtitles.Current or subtitles.Next or subtitles.Upcoming, "Current, Next or Upcoming under the titles")
    local detail = Cards("guide-detail")[1]
    assert(detail, "the preview")
    assert(cards[3].lines[1]:find(" • ", 1, true), "status under the title: " .. tostring(cards[3].lines[1]))
    eq(Primary(L), 1, "one prominent action")
    eq(detail.actions[#detail.actions].primary, true, "it sits at the bottom of the preview")
end)

test("Guides: Other routes lists the other leveling routes", function()
    local banner = C:Cards()[1]
    banner.actions[5].run()
    eq(Cards("guide-list")[1].title, "Other leveling routes", "other routes")
    C:Cards()[1].actions[1].run()
    eq(Cards("guide-list")[1].title, "Main leveling campaign", "and back")
end)

test("Tools: the pinned row and three groups of three: Play, Plan, Review", function()
    C:SetTab("tools")
    local banner = Cards("tools-banner")[1]
    local pinned = {}
    for _, a in ipairs(banner.actions) do pinned[#pinned + 1] = a.label end
    eq(table.concat(pinned, "|"), "Travel itinerary|Recipe planner|Quest lookup", "pinned")
    local groups = Cards("group")
    eq(#groups, 3, "three groups")
    local cards = C:Cards()
    local want = { { "Play", "Routes|Dungeons|Quests" }, { "Plan", "Professions|Gold|Collections" }, { "Review", "Analytics|Guide Studio|Settings" } }
    for i, w in ipairs(want) do
        eq(groups[i].title, w[1], "group " .. i)
        local labels = {}
        for _, row in ipairs(cards[i + 1].lines) do labels[#labels + 1] = row.label end
        eq(table.concat(labels, "|"), w[2], w[1])
    end
    assert(groups[1].width == groups[2].width, "three equal columns")
    assert(Primary(Layout()) <= 1, "at most one blue action")
end)

test("tracker: zone and Settings, the objective, NPC, one note, one warning per risk, one next step, four buttons", function()
    C:Hide()
    E:SelectGuide(guide.id, 27)
    local snap = C.TrackerSnapshot
    C.TrackerSnapshot = function()
        return { primary = "Follow the route around the cliffs.", criticalProviders = { "stepDanger", "dangerEvidence", "patrolWarning", "dangerEvidence" },
            critical = { "|cffff6666Danger: high (5 deaths in 5 tries).|r", "|cffff6666Deadly: 5 of your characters died here (5 tries).|r",
                "Patrol: a wandering elite crosses this road.", "|cffff6666Deadly: 5 of your characters died here (5 tries).|r" } }
    end
    local DE, SD = E.DangerEvidence, E.StepDanger
    local rec, rate = DE.StepRecord, SD.Rate
    DE.StepRecord = function() return { deaths = 5, close = 0, attempts = 5 } end
    SD.Rate = function() return "high", 9, { "5 deaths in 5 tries" } end
    UI.runTimers(2)
    C:ReflowTracker(); UI.runTimers(1)
    local T = C.glassTrackerLayout
    eq(T.header, "Elwynn Forest", "zone title")
    assert(T.title:find("Turn in", 1, true), "the objective: " .. tostring(T.title))
    eq(T.npc, "Auntie Bernice Stonefield", "the NPC")
    eq(T.note, "Follow the route around the cliffs.", "one note")
    eq(#T.warnings, 2, "one danger line and the distinct hazard: " .. table.concat(T.warnings, " / "))
    eq(T.warnings[1], "High danger • 5 deaths in 5 tries", "the risk once")
    eq(T.warnings[2], "Patrol: a wandering elite crosses this road.", "the other hazard kept")
    eq(#T.next, 1, "one next step")
    local labels, blue = {}, 0
    for _, b in ipairs(T.buttons) do labels[#labels + 1] = b.label; if b.primary then blue = blue + 1 end end
    eq(table.concat(labels, "|"), "Back|Skip|Undo Skip|Next", "footer")
    eq(blue, 1, "one blue button"); eq(T.buttons[4].primary, true, "Next")
    C.TrackerSnapshot, DE.StepRecord, SD.Rate = snap, rec, rate
end)

-- A label fits its button when its letters at the smallest size the fit
-- allows (8) fit inside it (GlassFrame's FitLabel shrinks it that far).
local function Fits(label, width) return #label * 4 <= width - 8 end
for _, size in ipairs({ { 1280, 720 }, { 1920, 1080 } }) do
    test(("fits at %dx%d: the window inside the screen, Today without scrolling, labels inside buttons"):format(size[1], size[2]), function()
        UIParent.w, UIParent.h = size[1], size[2]
        C:Show(); C:Fit(); C:SetTab("home")
        local f = C.frame
        local scale = C.ScaleFor(size[1], size[2], E:GetSetting("conceptAScale"))
        assert(f:GetWidth() * scale <= size[1] and f:GetHeight() * scale <= size[2], "window inside the screen")
        local L = Layout()
        assert(L.contentHeight <= L.viewHeight, ("Today fits: %d of %d"):format(L.contentHeight, L.viewHeight))
        for _, tab in ipairs({ "home", "guides", "tools" }) do
            C:SetTab(tab)
            for _, c in ipairs(Layout().cards) do
                for _, a in ipairs(c.actions) do assert(a.fits, tab .. ": " .. a.label) end
            end
        end
        for _, b in ipairs(C.glassTrackerButtons) do assert(Fits(b.label, b.button:GetWidth()), "tracker: " .. b.label) end
        C:Hide()
    end)
end

test("the longest translations of the tracker buttons fit their buttons", function()
    for _, code in ipairs({ "deDE", "frFR", "esES", "esMX", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }) do
        local t = E.locales and E.locales[code] or {}
        for _, b in ipairs(C.glassTrackerButtons) do
            local text = t[b.label]
            if type(text) == "string" then
                -- Letters, not bytes: count UTF-8 lead bytes.
                local n = select(2, text:gsub("[^\128-\191]", ""))
                assert(n * 4 <= b.button:GetWidth() - 8, code .. ": " .. text)
            end
        end
    end
end)

test("redrawing reuses its frames", function()
    C:Show(); C:SetTab("home")
    local made = 0
    local create = CreateFrame
    CreateFrame = function(...) made = made + 1; return create(...) end
    for _ = 1, 5 do C:Render(); C:ReflowTracker(); UI.runTimers(1) end
    for _, tab in ipairs({ "guides", "tools", "home" }) do C:SetTab(tab) end
    for _, tab in ipairs({ "guides", "tools", "home" }) do C:SetTab(tab) end
    CreateFrame = create
    eq(made, 0, "no new frames once each page was drawn")
    C:Hide()
end)

---------------------------------------------------------------------------
-- The design targets' look (the owner's Modern Glass reference)
---------------------------------------------------------------------------
local G = E.GlassFrame

test("Today: a guide in one zone names its sections by their steps, the state under them", function()
    local cards = C:GlassToday(guide, 27, guide.steps[27])
    for _, row in ipairs(cards[2].lines) do
        assert(row.label:find("^Steps %d+"), "label: " .. tostring(row.label))
        assert(row.subtitle == "Completed" or row.subtitle == "Current" or row.subtitle == "Upcoming", "state: " .. tostring(row.subtitle))
    end
    eq(cards[2].lines[3].selected, false, "the current section is not boxed: the dot says it")
end)

test("lettering: Inter where the client reads its letters, the game's font otherwise or when the file won't load", function()
    eq(G.FontPath(), "Interface\\AddOns\\AetherGuide\\Art\\Fonts\\Inter-Regular.otf", "regular")
    eq(G.FontPath("bold"), "Interface\\AddOns\\AetherGuide\\Art\\Fonts\\Inter-SemiBold.otf", "bold")
    for _, name in ipairs({ "Art/Fonts/Inter-Regular.otf", "Art/Fonts/Inter-SemiBold.otf", "Art/Fonts/Inter-OFL.txt" }) do
        local f = io.open(name, "rb"); assert(f, name); f:close()
    end
    local fh = assert(io.open("Art/Fonts/Inter-OFL.txt", "r"))
    local text = fh:read("*a"); fh:close()
    assert(text:find("The Inter Project Authors", 1, true) and text:find("SIL OPEN FONT LICENSE Version 1.1", 1, true), "licence")
    local reads = E.Fonts.ClientReadsLatin
    E.Fonts.ClientReadsLatin = function() return false end
    eq(G.FontPath(), "Fonts\\FRIZQT__.TTF", "a Korean or Chinese client keeps the game's font")
    E.Fonts.ClientReadsLatin = reads
    local fs = UI.newRegion("FontString")
    local set = {}
    fs.SetFont = function(_, path) set[#set + 1] = path; return path:find("Inter", 1, true) == nil end
    G.SetFont(fs, 13)
    eq(set[#set], "Fonts\\FRIZQT__.TTF", "a file that won't load: the game's font")
    eq(G.FontPath(), "Fonts\\FRIZQT__.TTF", "and from then on")
    G.fontFailed = false
end)

test("the art atlas: sixteen 64 px cells in a 128 x 512 texture", function()
    local fh = assert(io.open("Art/GlassSurfaces.tga", "rb"))
    local head = fh:read(18); fh:close()
    eq(head:byte(13) + head:byte(14) * 256, 128, "width"); eq(head:byte(15) + head:byte(16) * 256, 512, "height")
    local l, r, t, b = G.SliceCoords(9, 1)
    eq(l, 64 / 128, "state 9: second column"); eq(t, 64 / 512, "second row")
    l, r, t, b = G.SliceCoords(3, 9)
    eq(r, 48 / 128, "the corner piece"); eq(b, (3 * 64 + 48) / 512, "of the blue state")
end)

test("tracker: its note leaves out a line that only names the quest and its NPC again", function()
    local step = { action = "TURNIN", questId = 87 }
    local title = E.QuestTitle
    E.QuestTitle = function() return "Goldtooth" end
    eq(C.TrackerNote("|cffffd966Follow the arrow around cliffs and water.|r\nTurn in Goldtooth to \"Auntie\" Bernice Stonefield.", step,
        "\"Auntie\" Bernice Stonefield"), "Follow the arrow around cliffs and water.", "the route hint")
    eq(C.TrackerNote("Turn in Goldtooth to \"Auntie\" Bernice Stonefield.\nShe is in the farmhouse.", step, "\"Auntie\" Bernice Stonefield"),
        "She is in the farmhouse.", "the next line that says something")
    eq(C.TrackerNote("Turn in Goldtooth to Bernice.", step, nil), "Turn in Goldtooth to Bernice.", "no NPC line: the note stays")
    E.QuestTitle = title
end)

test("tracker: the Tracker scale setting sizes it, and the opacity setting its glass", function()
    E:SetSetting("conceptATrackerScale", 1.2)
    C:ReflowTracker(); UI.runTimers(1)
    eq(C.glassTrackerLayout.scale, 1.2, "tracker scale")
    E:SetSetting("conceptATrackerScale", 0)
    C:ReflowTracker(); UI.runTimers(1)
    eq(C.glassTrackerLayout.scale, C.GlassTrackerScale(), "the look's own scale")
    assert(C.glassTrackerLayout.scale >= .65 and C.glassTrackerLayout.scale <= 1.35, "in range")
end)

test("Guides: on a starting zone, the other starting zones are other routes", function()
    local entries = {
        { id = "starter_alliance_elwynn_1_12", title = "Elwynn Forest (1-12)", kind = "leveling", minLevel = 1, maxLevel = 12 },
        { id = "starter_alliance_dunmorogh_1_12", title = "Dun Morogh (1-12)", kind = "leveling", minLevel = 1, maxLevel = 12 },
        { id = "campaign_alliance_westfall_12_20", title = "Westfall", kind = "leveling", minLevel = 12, maxLevel = 20,
            category = "Complete Campaign (12-60)" },
    }
    local function ids(group, active)
        local out = {}
        for _, m in ipairs(C.GuideResults(entries, { mode = "all", kind = "leveling" }, { active = active, routeGroup = group, byLevel = true })) do
            out[#out + 1] = m.entry.id
        end
        return table.concat(out, "|")
    end
    eq(ids("campaign", "starter_alliance_elwynn_1_12"), "starter_alliance_elwynn_1_12|campaign_alliance_westfall_12_20", "your zone, then the campaign")
    eq(ids("other", "starter_alliance_elwynn_1_12"), "starter_alliance_dunmorogh_1_12", "the other starting zone")
    eq(ids("campaign", nil), "starter_alliance_dunmorogh_1_12|starter_alliance_elwynn_1_12|campaign_alliance_westfall_12_20", "no guide yet: all of them")
end)

test("Guides: the list turns its pages with two arrows beside its title", function()
    C:Show(); C:SetTab("guides")
    local list = C:Cards()[2]
    if list.titleActions then
        eq(#list.titleActions, 2, "two arrows")
        assert(list.titleActions[1].tip:find("Previous page", 1, true) and list.titleActions[2].tip:find("Next page", 1, true), "their tips")
    end
    for _, a in ipairs(list.actions or {}) do assert(a.label ~= "Previous page" and a.label ~= "Next page", "no page buttons under the list") end
    C:Hide()
end)

test("no Lua errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
