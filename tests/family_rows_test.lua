-- "Load route family" rows: with "Load the campaign only when needed" on, the
-- guide menu (UI.lua) lists a row for each campaign route family that isn't
-- loaded yet, under the campaign's category, and /ag packs shows each
-- family's state with a load action. Whole add-on against stand-in frames.
-- Run from the repo root: lua5.1 tests/family_rows_test.lua
dofile("tests/harness.lua")                       -- the WoW API stand-ins only
local UI = dofile("tests/uistub.lua")
UI.installFull()

---------------------------------------------------------------------------
-- Stand-in campaign: a catalog add-on and two family add-ons
---------------------------------------------------------------------------
local addons, order, broken = {}, {}, {}
local function addon(def) def.loaded = false; addons[def.name] = def; order[#order + 1] = def.name end
local function guide(id, category)
    return { id = id, title = id, category = category, faction = "Both", minLevel = 12, maxLevel = 20,
        steps = { { action = "TRAVEL", zoneMapId = 1429, x = 5, y = 5 }, { action = "TRAVEL", zoneMapId = 1429, x = 6, y = 6 } } }
end
addon({ name = "AetherGuide_Campaign", meta = { ["X-Part-Of"] = "AetherGuide", Version = "2.0.0" }, load = function()
    local E = AetherGuide
    local families = { campaign = { "campaign_one" }, speed = { "speed_one" } }
    local ids, byId, names = {}, {}, {}
    for family, list in pairs(families) do
        names[family] = "AetherGuide_Campaign_" .. family:sub(1, 1):upper() .. family:sub(2)
        for _, id in ipairs(list) do ids[#ids + 1] = id; byId[id] = family end
    end
    table.sort(ids)
    E.CampaignCatalog = { families = families, byId = byId, addons = names, order = { "campaign", "speed" } }
    E:RegisterPack({ id = "campaign", addon = "AetherGuide_Campaign", title = "Complete Campaign (12-60)",
        kind = "campaign", version = "2.0.0", guides = ids, families = families })
end })
addon({ name = "AetherGuide_Campaign_Campaign", meta = { ["X-Part-Of"] = "AetherGuide", ["X-AetherGuide-Family"] = "campaign" },
    load = function() AetherGuide:RegisterGuide(guide("campaign_one", "Complete Campaign (12-60)")) end })
addon({ name = "AetherGuide_Campaign_Speed", meta = { ["X-Part-Of"] = "AetherGuide", ["X-AetherGuide-Family"] = "speed" },
    load = function() AetherGuide:RegisterGuide(guide("speed_one", "Speed route (12-60)")) end })
local function LoadAddOn(name)
    local a = addons[name]
    if not a then return false, "MISSING" end
    if broken[name] then return false, "DISABLED" end
    if a.loaded then return true end
    a.loaded = true
    a.load()
    return true
end
C_AddOns = {
    GetNumAddOns = function() return #order end,
    GetAddOnInfo = function(i) local a = addons[order[i]]; return a.name, a.name, "", a.loaded, (not a.loaded) and "DEMAND_LOADED" or nil end,
    GetAddOnMetadata = function(name, field) return addons[name] and addons[name].meta[field] or (name == "AetherGuide" and "2.0.0" or nil) end,
    IsAddOnLoadOnDemand = function(name) return addons[name] ~= nil end,
    IsAddOnLoaded = function(name) return addons[name] and addons[name].loaded or false end,
    LoadAddOn = LoadAddOn,
}

local Engine = UI.loadAddon(UI.tocFiles())
UI.fire("ADDON_LOADED", "AetherGuide")
AetherGuideDB.deferCampaign = true                -- load the campaign only when needed
UI.fire("PLAYER_LOGIN")
UI.fire("PLAYER_ENTERING_WORLD", true, false)
UI.runTimers(5)
-- 10.0 (10-701): the classic tracker is made the first time it is used; these tests use it.
Engine.BuildClassicTracker()
assert(#UI.errors == 0, table.concat(UI.errors, "\n"))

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
print("AetherGuide route family rows")

local parts = Engine.trackerParts
-- The guide menu's shown rows, in order, as { text, row }.
local function menuRows()
    local out = {}
    for _, row in ipairs(parts.menuRows or {}) do
        if row.shown then
            local p = row.points[#row.points] or {}
            out[#out + 1] = { text = plain(row.label:GetText()), row = row, y = tonumber(p[3]) or 0 }
        end
    end
    table.sort(out, function(a, b) return a.y > b.y end)
    return out
end
local function findRow(rows, pattern)
    for i, r in ipairs(rows) do if r.text:find(pattern) then return r, i end end
end
local function openMenu()
    parts.menu:Hide()
    parts.selector.scripts.OnClick(parts.selector)
    assert(parts.menu:IsShown(), "menu open")
    return menuRows()
end

test("the setting is there, in Other, with a tooltip that says what it does", function()
    local def
    for _, d in ipairs(Engine.settingDefs) do if d.key == "deferCampaign" then def = d end end
    assert(def, "registered")
    eq(Engine:GetSettingSection(def), "other", "section")
    assert(def.tooltip and def.tooltip:find("guide menu", 1, true), "tooltip mentions the guide menu: " .. tostring(def.tooltip))
    eq(Engine.L[def.tooltip] ~= nil and def.tooltip ~= "", true, "tooltip is an English string")
end)

test("with only the catalog loaded, the menu offers each family under the campaign", function()
    eq(Engine:GetGuide("speed_one"), nil, "speed not loaded")
    local rows = openMenu()
    local header, hi = findRow(rows, "^Complete Campaign %(12%-60%)$")
    assert(header, "campaign header: " .. table.concat((function() local t = {} for _, r in ipairs(rows) do t[#t + 1] = r.text end return t end)(), " | "))
    local camp, ci = findRow(rows, "Campaign routes: not loaded, click to load")
    local speed, si = findRow(rows, "Speed routes: not loaded, click to load")
    assert(camp and speed, "a row per family")
    assert(hi < ci and ci < si, "under the campaign's header, in catalog order")
end)

test("clicking a family row loads it and refreshes the menu", function()
    local rows = openMenu()
    local speed = findRow(rows, "Speed routes: not loaded")
    speed.row.scripts.OnClick(speed.row)
    assert(Engine:GetGuide("speed_one"), "speed family loaded")
    assert(parts.menu:IsShown(), "menu stays open")
    rows = menuRows()
    eq(findRow(rows, "Speed routes: not loaded"), nil, "its row is gone")
    assert(findRow(rows, "speed_one"), "its guide is listed")
    assert(findRow(rows, "Campaign routes: not loaded"), "the other family is still offered")
end)

test("a family that can't load stays offered and says why", function()
    broken.AetherGuide_Campaign_Campaign = true
    local said = {}
    local realPrint = print
    print = function(s) said[#said + 1] = tostring(s) end
    local ok, err = pcall(function()
        local camp = findRow(openMenu(), "Campaign routes: not loaded")
        camp.row.scripts.OnClick(camp.row)
    end)
    print = realPrint
    assert(ok, err)
    eq(Engine:GetGuide("campaign_one"), nil, "not loaded")
    -- Recovery.lua: the game's code (DISABLED) in plain words, with the fix.
    assert(table.concat(said, "\n"):find("turned off", 1, true), "says why: " .. table.concat(said, "\n"))
    assert(findRow(menuRows(), "Campaign routes: not loaded"), "still offered")
    broken.AetherGuide_Campaign_Campaign = nil
end)

test("/ag packs shows each family's state, and clicking one loads it", function()
    Engine.slashCommands.packs.fn("", "packs")
    local panel = _G.AetherGuidePacksPanel
    assert(panel and panel:IsShown(), "packs window open")
    local campItem, speedItem
    for _, item in ipairs(panel.list.items) do
        local t = plain(item.text)
        if t:find("Campaign routes:", 1, true) then campItem = item end
        if t:find("Speed routes:", 1, true) then speedItem = item end
    end
    assert(campItem and speedItem, "a line per family")
    assert(plain(speedItem.text):find("Speed routes: loaded", 1, true), "speed loaded: " .. plain(speedItem.text))
    eq(speedItem.onClick, nil, "nothing to do for a loaded family")
    assert(plain(campItem.text):find("not loaded, click to load", 1, true), "campaign not loaded")
    campItem.onClick(campItem)
    assert(Engine:GetGuide("campaign_one"), "loaded from the packs window")
    for _, item in ipairs(panel.list.items) do
        if plain(item.text):find("Campaign routes:", 1, true) then campItem = item end
    end
    assert(plain(campItem.text):find("Campaign routes: loaded", 1, true), "list refreshed: " .. plain(campItem.text))
end)

test("with every family loaded, the menu has no family rows", function()
    local rows = openMenu()
    eq(findRow(rows, "not loaded"), nil, "no rows")
    assert(findRow(rows, "campaign_one") and findRow(rows, "speed_one"), "guides listed")
end)

test("every new string is in English", function()
    for _, key in ipairs({ "%s: not loaded, click to load", "%s: loaded", "Campaign routes", "Speed routes",
        "Alt routes", "Hardcore-safe routes", "Dungeon quest routes", "%s: not loaded", "%s routes" }) do
        eq(Engine.L[key], key, key)
    end
end)

test("/ag packs without its window lists each family's state in chat", function()
    local P = Engine.Packs
    local realToggle, realPrint = P.Toggle, print
    local said = {}
    P.Toggle = function() return false end
    print = function(s) said[#said + 1] = plain(s) end
    local ok, err = pcall(Engine.slashCommands.packs.fn, "", "packs")
    print, P.Toggle = realPrint, realToggle
    assert(ok, err)
    local text = table.concat(said, "\n")
    assert(text:find("Campaign routes: loaded", 1, true) and text:find("Speed routes: loaded", 1, true), text)
    assert(text:find("/ag campaign <family>", 1, true), "says how to load one")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
