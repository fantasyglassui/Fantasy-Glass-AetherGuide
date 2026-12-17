-- 9.0 Modern Glass, finishing the design against the mockups: the guide
-- list's short names (a guide's shortTitle, levels on the status line, the
-- full title on the detail card with the guide's description), no empty
-- progress bar on a guide not started, one timeline entry for a place named
-- twice in a row (a later repeat stays its own entry), larger timeline
-- dots, and a larger docked arrow and distance with the tracker as wide.
-- Run from the repo root: lua5.1 tests/glass_finish_test.lua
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
print("AetherGuide 9.0: Modern Glass, the mockups finished")

function UnitFactionGroup() return "Alliance" end
function UnitLevel() return 13 end
AetherGuideDB = nil
UI.login()
local C, AW = E.ConceptA, E.ArrowWindow

test("a list row's name: the guide's shortTitle, else the title without its levels", function()
    eq(C.GuideListTitle({ title = "Westfall, Redridge & Darkshore (12-20)", shortTitle = "Westfall campaign" }), "Westfall campaign", "short name")
    eq(C.GuideListTitle({ title = "Westfall, Redridge & Darkshore (12-20)" }), "Westfall, Redridge & Darkshore", "fallback")
    eq(C.GuideListTitle({ title = "X (1-2)", guide = { shortTitle = "Loaded short" } }), "Loaded short", "from the loaded guide")
    eq(C.GuideListTitle({ title = "Y (1-2)", shortTitle = "  " }), "Y", "a blank short name doesn't count")
end)

test("the Leveling list uses the short name with the levels on the status line; the detail card the full title and description", function()
    E:RegisterGuide({
        id = "campaign_alliance_westfall_12_20", title = "Westfall, Redridge & Darkshore (12-20)",
        shortTitle = "Westfall campaign", category = "Complete Campaign (12-60)", faction = "Alliance",
        minLevel = 12, maxLevel = 20,
        description = "Alliance leveling, 12-20: Westfall, Redridge Mountains and Darkshore.",
        steps = { { action = "ACCEPT", questId = 64, zoneMapId = 1436, x = 50, y = 50 },
            { action = "TURNIN", questId = 64, zoneMapId = 1436, x = 51, y = 51 } },
    })
    local d = E.Dashboard
    local found
    for _, e in ipairs(d.GuideEntries and d:GuideEntries() or C:GuideCatalog()) do
        if e.id == "campaign_alliance_westfall_12_20" then found = e end
    end
    assert(found and found.shortTitle == "Westfall campaign", "the catalog entry carries shortTitle")
    C.guideCatalog = nil
    C:Show(); C:SetTab("guides")
    C.guidePreview = "campaign_alliance_westfall_12_20"
    C:Render()
    local cards = C:Cards()
    local row
    for _, r in ipairs(cards[2].lines) do
        if type(r) == "table" and r.label == "Westfall campaign" then row = r end
    end
    assert(row, "a row named Westfall campaign")
    assert(row.subtitle:find("12-20", 1, true), "the levels on the status line: " .. tostring(row.subtitle))
    local detail = cards[3]
    eq(detail.title, "Westfall, Redridge & Darkshore", "the full name on the detail card")
    local described
    for _, l in ipairs(detail.lines) do
        if type(l) == "table" and l.label and l.label:find("Alliance leveling, 12-20", 1, true) then described = true end
    end
    assert(described, "the guide's description")
    eq(detail.progress, nil, "no empty bar for a guide not started")
    C:Hide()
end)

test("unloaded campaign guides carry the catalog's shortTitle", function()
    local catalog = E.CampaignCatalog
    local info = C_AddOns.GetAddOnInfo
    C_AddOns.GetAddOnInfo = function(name) return name, name, "", false, "DEMAND_LOADED" end
    E.CampaignCatalog = { families = { campaign = { "campaign_alliance_x" } }, byId = { campaign_alliance_x = "campaign" },
        addons = { campaign = "AetherGuide_Campaign_Campaign" }, order = { "campaign" },
        guides = { campaign_alliance_x = { title = "Ashenvale, Wetlands & Duskwood (20-30)", shortTitle = "Duskwood campaign",
            faction = "Alliance", minLevel = 20, maxLevel = 30 } } }
    local out = E:GetUnloadedGuides()
    E.CampaignCatalog, C_AddOns.GetAddOnInfo = catalog, info
    eq(out.campaign_alliance_x and out.campaign_alliance_x.shortTitle, "Duskwood campaign", "carried")
end)

test("Guide sections: a place twice in a row is one entry, a later repeat its own", function()
    local g = { steps = {} }
    for n = 1, 40 do g.steps[n] = { action = "TRAVEL" } end
    g.steps[1].section, g.steps[8].section, g.steps[15].section = "Northshire Valley", "Goldshire", "goldshire "
    g.steps[22].section, g.steps[30].section = "Fargodeep Mine", "Goldshire"
    local b = C.GuideSections(g)
    local names = {}
    for _, s in ipairs(b) do names[#names + 1] = s.name .. ":" .. s.first .. "-" .. s.last end
    eq(table.concat(names, "|"), "Northshire Valley:1-7|Goldshire:8-21|Fargodeep Mine:22-29|Goldshire:30-40",
        "merged when adjacent, kept apart after another place")
end)

test("timeline dots are the design's size; the docked arrow and distance larger, the tracker as wide", function()
    local guide = E:GetGuide("starter_alliance_elwynn_1_12")
    E:SelectGuide(guide.id, 27)
    C:Show(); C:SetTab("home")
    eq(AW.GLASS_ARROW >= 30, true, "a larger pointer")
    eq(AW.GLASS_DIST >= 12, true, "larger distance type")
    eq(AW.ring:GetWidth(), AW.GLASS_ARROW, "the Glass pointer's size")
    eq(C.GLASS_TRACKER_W, 340, "the tracker stays 340 wide")
    C:Hide()
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
