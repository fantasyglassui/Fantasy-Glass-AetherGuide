-- Faster guide menu (GuideMenuSearch.lua with UI.lua's menu): word search,
-- level numbers, the faction button and waiting for a pause in typing.
-- Run from the repo root: lua5.1 tests/guide_menu_search_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()
UI.runTimers(3)
-- 10.0 (10-701): the classic tracker is made the first time it is used; these tests use it.
Engine.BuildClassicTracker()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what)
    if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end
end
local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
print("Faster guide menu")

local GM = Engine.GuideMenu
local function steps() return { { action = "TRAVEL", zoneMapId = 1429, x = 5, y = 5 }, { action = "TRAVEL", zoneMapId = 1429, x = 6, y = 6 } } end
Engine:RegisterGuide({ id = "t_elwynn", title = "Zz Elwynn Woods", category = "Test zones", faction = "Alliance", minLevel = 5, maxLevel = 10, steps = steps() })
Engine:RegisterGuide({ id = "t_barrens", title = "Zz Barrens Trek", category = "Test zones", faction = "Horde", minLevel = 15, maxLevel = 25, steps = steps() })

local parts = Engine.trackerParts
local function rows()
    local out = {}
    for _, row in ipairs(parts.menuRows or {}) do
        if row.shown then out[#out + 1] = plain(row.label:GetText()) end
    end
    return table.concat(out, " | ")
end
local box
for _, c in ipairs(parts.menu.children) do if c.kind == "EditBox" then box = c end end

test("every word, any order, any case", function()
    local g = { title = "Elwynn Forest", category = "Starter zones", faction = "Alliance", minLevel = 1, maxLevel = 10 }
    eq(GM.Matches(g, "forest ELWYNN"), true, "both words")
    eq(GM.Matches(g, "forest durotar"), false, "one word missing")
    eq(GM.Matches(g, "starter alliance"), true, "category and faction")
end)

test("a number finds guides for that level", function()
    local g = { title = "Westfall", minLevel = 10, maxLevel = 20 }
    eq(GM.Matches(g, "15"), true, "inside")
    eq(GM.Matches(g, "35"), false, "outside")
    eq(GM.Matches({ title = "Route 66" }, "66"), true, "or a number in the name")
end)

test("typing rebuilds the menu once, after a pause", function()
    parts.selector.scripts.OnClick(parts.selector)
    assert(parts.menu:IsShown(), "open")
    box:SetText("zz"); box.scripts.OnTextChanged(box)
    box:SetText("zz woods"); box.scripts.OnTextChanged(box)
    UI.runTimers(1)
    local r = rows()
    assert(r:find("Zz Elwynn Woods", 1, true), r)
    assert(not r:find("Barrens", 1, true), "other faction hidden: " .. r)
end)

test("the faction button shows every faction, marked, and is remembered", function()
    box:SetText("zz"); box.scripts.OnTextChanged(box); UI.runTimers(1)
    assert(not rows():find("Barrens", 1, true), "yours only at first")
    eq(plain(GM.button.label and GM.button.label:GetText() or GM.button:GetText()), "Faction: yours", "label")
    GM.button.scripts.OnClick(GM.button)
    local r = rows()
    assert(r:find("Zz Barrens Trek [15-25] (Horde)", 1, true), r)
    eq(AetherGuideDB.guideMenuAllFactions, true, "saved")
    GM.button.scripts.OnClick(GM.button)
    assert(not rows():find("Barrens", 1, true), "back to yours")
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
