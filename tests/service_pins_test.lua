-- Vendors and trainers on the world map (ServicePins.lua, 9.0): small round
-- marks by kind, grouped when they'd overlap, zone maps only, off / only when
-- I search / always, and never a Blizzard window opened.
-- Run from the repo root: lua5.1 tests/service_pins_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()

-- Blizzard windows must never be opened from here.
local opened = {}
for _, n in ipairs({ "ToggleWorldMap", "OpenWorldMap", "ShowUIPanel", "ToggleFrame" }) do
    _G[n] = function() opened[#opened + 1] = n end
end
local scale, zoom = 1, 0
WorldMapFrame.ScrollContainer.GetCanvasScale = function() return scale end
WorldMapFrame.ScrollContainer.GetCanvasZoomPercent = function() return zoom end
local mapTypes = { [1429] = 3, [1453] = 3, [1415] = 2, [947] = 1 }
local function MapInfo(id) return { mapID = id, name = id == 1453 and "Stormwind City" or "Elwynn Forest", mapType = mapTypes[id] or 3 } end

-- An old saved file: the yes/no setting was on.
AetherGuideDB = { referenceServicePins = true }
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua",
    "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua", "Travel.lua", "Importer.lua", "Recorder.lua", "ReferenceWorld.lua",
    "MapPins.lua", "RouteLines.lua", "UIWidgets.lua", "UI.lua", "Search.lua", "SlashHelp.lua", "ServicePins.lua" })
UI.login()
C_Map.GetMapInfo = MapInfo

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, msg) if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
print("AetherGuide vendors and trainers on the map")

local SP = Engine.ServicePins
local R = Engine.ReferenceWorld
-- A busy town: a row of shops 0.2 apart (2 px on a 1000 px map), a few
-- spread out, two kinds of trainer, a flight master and an innkeeper who
-- is also listed as a vendor.
local town = {}
for i = 1, 8 do town[#town + 1] = { 100 + i, "Shopkeeper " .. i, "vendor", "Alliance", 40 + i * 0.2, 60, "General Supplies" } end
town[#town + 1] = { 201, "Brock Stoneseeker", "trainer", "Alliance", 70, 20, "Mining Trainer" }
town[#town + 1] = { 202, "Khelden Bremen", "trainer", "Alliance", 20, 80, "Mage Trainer" }
town[#town + 1] = { 203, "Thor", "flight", "Alliance", 56, 52, "Gryphon Master" }
town[#town + 1] = { 204, "Innkeeper Farley", "vendor", "Alliance", 10, 10, "Innkeeper" }
town[#town + 1] = { 204, "Innkeeper Farley", "inn", "Alliance", 10, 10, "Innkeeper" }
town[#town + 1] = { 205, "Gruk", "vendor", "Horde", 90, 90, "Orc Supplies" }
R.services = { [1429] = town, [1415] = town }

local chat = {}
local out0 = Engine.Out
Engine.Out = function(...) chat[#chat + 1] = table.concat({ ... }, " "); return out0(...) end
local print0 = Engine.Print
function Engine:Print(text, ...) chat[#chat + 1] = tostring(text); return print0(self, text, ...) end
local function lastChat() return chat[#chat] or "" end

local function shownPins()
    local out = {}
    for _, p in ipairs(SP.pool) do if p.shown then out[#out + 1] = p end end
    return out
end
local function openMap(id)
    WorldMapFrame.mapId = id or 1429
    WorldMapFrame:Show()
    Engine:RefreshWorldMapPins()
end

test("an old 'on' becomes Always, an old 'off' becomes Off, and the old key goes", function()
    eq(Engine:GetSetting("servicePins"), "always", "migrated at login")
    eq(AetherGuideDB.referenceServicePins, nil, "old key gone")
    local db, cdb = { referenceServicePins = false }, { ownSettings = { referenceServicePins = true } }
    Engine:MigrateMergedSettings(db, cdb)
    eq(db.servicePins, "off"); eq(cdb.ownSettings.servicePins, "always")
    eq(db.referenceServicePins, nil); eq(cdb.ownSettings.referenceServicePins, nil)
end)

test("the setting is a choice, Off by default, with a toggle for each kind", function()
    local def = Engine:GetSettingDef("servicePins")
    eq(def.default, "off")
    eq(#def.choices, 3)
    eq(def.choices[1].value, "off"); eq(def.choices[2].value, "search"); eq(def.choices[3].value, "always")
    for _, k in ipairs({ "servicePinVendors", "servicePinTrainers", "servicePinFlights", "servicePinInns" }) do
        eq(Engine:GetSettingDef(k).default, true, k)
    end
    eq(Engine:GetSettingSection(def), "map")
end)

test("Always: small round marks, colour by kind, no letters, the nearby row of shops grouped", function()
    Engine:SetSetting("servicePins", "always")
    openMap(1429)
    local pins = shownPins()
    -- 8 shops in one group, 2 trainers, flight, inn (once, not also as a vendor), no Horde vendor.
    eq(#pins, 5, "marks")
    local kinds, cluster = {}, nil
    for _, p in ipairs(pins) do
        kinds[p.kind] = (kinds[p.kind] or 0) + 1
        eq(p.ring.texture or SP.ART, SP.ART)
        local txt = p.count:GetText() or ""
        assert(not txt:find("%a"), "no letters on a mark: " .. txt)
        if #p.group.items > 1 then cluster = p end
        if #p.group.items == 1 then eq(p.w, SP.SIZE, "single mark size"); assert(p.w <= 9, "small") end
    end
    eq(kinds.vendor, 1); eq(kinds.trainer, 2); eq(kinds.flight, 1); eq(kinds.inn, 1)
    assert(cluster, "a group")
    eq(#cluster.group.items, 8); eq(cluster.count:GetText(), "8"); eq(cluster.w, SP.CLUSTER_SIZE)
end)

test("the colours stand out on light and dark map art", function()
    local function lum(c)
        local function ch(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
        return 0.2126 * ch(c[1]) + 0.7152 * ch(c[2]) + 0.0722 * ch(c[3])
    end
    local function contrast(a, b) local x, y = lum(a), lum(b); if x < y then x, y = y, x end; return (x + 0.05) / (y + 0.05) end
    local parchment, darkForest = { 0.85, 0.78, 0.62 }, { 0.16, 0.18, 0.11 }
    assert(contrast(SP.OUTLINE, parchment) >= 3, "the dark ring on light art")
    local seen = {}
    for _, k in ipairs(SP.KINDS) do
        local c = SP.COLORS[k]
        assert(contrast(c, darkForest) >= 3, k .. " on dark art")
        assert(contrast(c, SP.OUTLINE) >= 4.5, k .. " inside its ring")
        local key = table.concat({ c[1], c[2], c[3] }, ",")
        assert(not seen[key], "each kind its own colour"); seen[key] = true
    end
end)

test("the tooltip: name, kind and what they sell, coordinates, the reference warning; a group lists them", function()
    local lines = {}
    local add0, dbl0 = GameTooltip.AddLine, GameTooltip.AddDoubleLine
    GameTooltip.AddLine = function(_, t) lines[#lines + 1] = tostring(t) end
    GameTooltip.AddDoubleLine = function(_, a, b) lines[#lines + 1] = tostring(a) .. " = " .. tostring(b) end
    for _, p in ipairs(shownPins()) do
        if p.group.items[1][2] == "Brock Stoneseeker" then p.scripts.OnEnter(p) end
    end
    local all = table.concat(lines, "\n")
    assert(all:find("Brock Stoneseeker", 1, true) and all:find("Trainer: Mining Trainer", 1, true), all)
    assert(all:find("70.0, 20.0", 1, true), all)
    assert(all:find("Reference location; verify service and access.", 1, true), all)
    lines = {}
    for _, p in ipairs(shownPins()) do if #p.group.items > 1 then p.scripts.OnEnter(p) end end
    all = table.concat(lines, "\n")
    assert(all:find("8 services here", 1, true), all)
    assert(all:find("Shopkeeper 1 = Vendor: General Supplies", 1, true), all)
    GameTooltip.AddLine, GameTooltip.AddDoubleLine = add0, dbl0
end)

test("a group of more than 10 says how many more", function()
    local list = {}
    for i = 1, 14 do list[i] = { i, "N" .. i, "vendor", "Both", 50, 50, "" } end
    local g = SP.Cluster(list, 1000, 700, 1)
    eq(#g, 1)
    local lines = {}
    local add0 = GameTooltip.AddLine
    GameTooltip.AddLine = function(_, t) lines[#lines + 1] = tostring(t) end
    local pin = SP.pool[1]
    local keep = pin.group
    pin.group = g[1]
    pin.scripts.OnEnter(pin)
    pin.group = keep
    GameTooltip.AddLine = add0
    assert(table.concat(lines, "\n"):find("and 4 more", 1, true), table.concat(lines, "\n"))
end)

test("zooming in splits the group, and the marks keep their size on screen", function()
    scale, zoom = 7, 1
    Engine:RefreshWorldMapPins()
    local pins = shownPins()
    eq(#pins, 12, "every shop its own mark at 7x")
    for _, p in ipairs(pins) do
        local onScreen = p.w * p.markScale * scale
        assert(onScreen >= 9 and onScreen <= 13, "size on screen " .. onScreen)
    end
    scale, zoom = 1, 0
    Engine:RefreshWorldMapPins()
    eq(#shownPins(), 5, "grouped again")
end)

test("no marks on a continent or the world map", function()
    openMap(1415)
    eq(#shownPins(), 0, "continent")
    openMap(1429)
    assert(#shownPins() > 0)
end)

test("at most 60 marks on a map zoomed in, fewer at the widest view", function()
    local many = {}
    for i = 1, 150 do many[i] = { 1000 + i, "N" .. i, "vendor", "Both", (i % 15) * 6 + 2, math.floor(i / 15) * 9 + 2, "" } end
    local keep = R.services[1453]
    R.services[1453] = many
    scale, zoom = 1, 1
    openMap(1453)
    eq(#shownPins(), 60)
    scale, zoom = 1, 0
    Engine:RefreshWorldMapPins()
    eq(#shownPins(), 1, "the widest view: the nearest vendor (they all sell the same)")
    R.services[1453] = keep
    openMap(1429)
end)

test("10-502: what a trainer teaches, whatever its rank", function()
    local function cat(t) return (SP.Category({ 1, "x", "trainer", "Both", 0, 0, t })) end
    eq(cat("Expert Alchemist"), "trainer:alchemist"); eq(cat("Journeyman Alchemist"), "trainer:alchemist")
    eq(cat("Master Shadoweave Tailor"), "trainer:tailor"); eq(cat("Artisan Tailor"), "trainer:tailor")
    eq(cat("Herbalism Trainer"), "trainer:herbalism"); eq(cat("First Aid Trainer"), "trainer:aid")
    eq(cat("Master Mage"), "trainer:mage"); eq(cat("Portal Trainer"), "trainer:mage")
    eq(cat("Weapon Master"), "trainer:weapon master")
    local _, cls = SP.Category({ 1, "x", "trainer", "Both", 0, 0, "Priest Trainer" })
    eq(cls, "priest")
    eq((SP.Category({ 1, "x", "vendor", "Both", 0, 0, "Baker" })), "vendor:food")
    eq((SP.Category({ 1, "x", "vendor", "Both", 0, 0, "Armorer" })), "vendor:repair")
    eq((SP.Category({ 1, "x", "vendor", "Both", 0, 0, "Trade Supplies" })), "vendor:supplies")
    eq((SP.Category({ 1, "x", "vendor", "Both", 0, 0, "Merlot Connoisseur" })), "vendor")
end)

test("10-502: more services than fit: the nearest of each kind and profession first, the rest as you zoom", function()
    local list = {}
    for i = 1, 30 do list[#list + 1] = { i, "V" .. i, "vendor", "Both", i, 10, "General Supplies" } end
    list[#list + 1] = { 100, "Far alchemist", "trainer", "Both", 90, 90, "Expert Alchemist" }
    list[#list + 1] = { 101, "Farther alchemist", "trainer", "Both", 95, 95, "Journeyman Alchemist" }
    list[#list + 1] = { 102, "Priest", "trainer", "Both", 80, 80, "Priest Trainer" }
    list[#list + 1] = { 103, "Mage", "trainer", "Both", 81, 80, "Mage Trainer" }
    list[#list + 1] = { 104, "Gryphon", "flight", "Both", 99, 99, "Gryphon Master" }
    local shown, waiting = SP.Pick(list, 0, "MAGE")
    local names = {}
    for _, s in ipairs(shown) do names[s[2]] = true end
    eq(#shown, 4, "the widest view: one of each"); eq(waiting, #list - 4)
    assert(names.V1 and names["Far alchemist"] and names.Mage and names.Gryphon, "the nearest of each")
    assert(not names["Farther alchemist"], "the second alchemist waits")
    assert(not names.Priest, "another class's trainer waits")
    local half = SP.Pick(list, 0.5, "MAGE")
    assert(#half > 4 and #half < #list, "half way in: more")
    local seenV2 = false
    for _, s in ipairs(half) do if s[2] == "V2" then seenV2 = true end; assert(s[2] ~= "Priest", "other classes last") end
    eq(seenV2, true, "then the rest in order")
    local all = SP.Pick(list, 1, "MAGE")
    eq(#all, #list, "zoomed all the way in: all")
    local few = { list[1], list[2], list[31] }
    eq(#SP.Pick(few, 0, "MAGE"), 3, "a map whose services fit shows them all")
end)

local function Stormwind()
    local keep = R.services
    local dataR = { services = nil }
    local env = setmetatable({ AetherGuide = { ReferenceWorld = dataR } }, { __index = _G })
    local chunk = assert(loadfile("AetherGuide_Services/Data.lua"))
    setfenv(chunk, env)()
    assert(dataR.services and dataR.services[1453] and #dataR.services[1453] > 60, "the real Stormwind data")
    R.services = dataR.services
    Engine:SetSetting("servicePins", "always")
    UnitClass = function() return "Mage", "MAGE" end
    scale, zoom = 1, 0
    openMap(1453)
    local pins = shownPins()
    assert(#pins > 0 and #pins <= SP.FIT, "marks at the widest view: " .. #pins)
    -- No two marks overlap, and together they cover a small part of the map.
    local area = 0
    for i, a in ipairs(pins) do
        local ra = a.w * a.markScale * scale / 2
        area = area + 3.1416 * ra * ra
        for j = i + 1, #pins do
            local b = pins[j]
            local dx, dy = (a.group.x - b.group.x) * 10 * scale, (a.group.y - b.group.y) * 7 * scale
            local need = (a.w * a.markScale + b.w * b.markScale) * scale / 2
            assert(dx * dx + dy * dy >= need * need - 0.01, "marks overlap: " .. a.group.items[1][2] .. " / " .. b.group.items[1][2])
        end
    end
    assert(area / (1000 * 700) < 0.01, "covers " .. area / 7000 .. "% of the map")
    -- Every kind and every profession's trainer is there; other classes' aren't.
    local cats = {}
    for _, p in ipairs(pins) do for _, s in ipairs(p.group.items) do cats[(SP.Category(s))] = true end end
    for _, k in ipairs({ "vendor", "flight", "inn", "trainer:alchemist", "trainer:tailor", "trainer:mining", "trainer:mage" }) do
        if not cats[k] then local t = {}; for c in pairs(cats) do t[#t + 1] = c end; error("shown: " .. k .. " / " .. table.concat(t, ",") .. " #" .. #pins) end
    end
    assert(not cats["trainer:priest"], "another class's trainer waits")
    assert(SP.waiting > 0, "the rest wait for a zoom")
    local wide = #pins
    zoom = 1; scale = 3
    Engine:RefreshWorldMapPins()
    assert(#shownPins() > wide, "zoomed in: more")
    eq(SP.waiting, #shownPins() > 0 and SP.waiting or 0)
end
test("10-502: Stormwind stays readable at map scale 1 (the real service data)", function()
    local keep, class0 = R.services, UnitClass
    local ok, err = pcall(Stormwind)
    scale, zoom = 1, 0
    R.services, UnitClass = keep, class0
    openMap(1429)
    if not ok then error(err, 0) end
end)

test("the kinds toggles pick what Always shows", function()
    Engine:SetSetting("servicePinVendors", false)
    Engine:SetSetting("servicePinInns", false)
    Engine:RefreshWorldMapPins()
    for _, p in ipairs(shownPins()) do assert(p.kind == "trainer" or p.kind == "flight", p.kind) end
    eq(#shownPins(), 3)
    Engine:SetSetting("servicePinVendors", true)
    Engine:SetSetting("servicePinInns", true)
end)

test("the marks sit under the route's pins and lines", function()
    local canvas = WorldMapFrame.ScrollContainer.Child
    local layer = SP.layer
    assert(layer and layer.parent == canvas)
    local over = _G.AetherGuideWorldMapOverlay
    assert(over, "route pin overlay")
    assert(layer:GetFrameLevel() < over:GetFrameLevel(), "under the route pins")
    assert(layer:GetFrameLevel() < canvas:GetFrameLevel() + 9, "under the route lines")
end)

test("Off: nothing", function()
    Engine:SetSetting("servicePins", "off")
    Engine:RefreshWorldMapPins()
    eq(#shownPins(), 0)
    eq(SP:FromSearch("mining trainer"), 0, "a search does nothing when off")
end)

test("Only when I search: nothing until you search, then only the matches", function()
    Engine:SetSetting("servicePins", "search")
    Engine:RefreshWorldMapPins()
    eq(#shownPins(), 0, "no search yet")
    WorldMapFrame:Hide()
    SlashCmdList["AETHERGUIDE"]("find mining trainer")
    assert(lastChat():find("Shown on your map: 1", 1, true) or table.concat(chat, "\n"):find("Shown on your map: 1", 1, true), table.concat(chat, "\n"))
    eq(WorldMapFrame.shown, false, "the map isn't opened for you")
    openMap(1429)
    local pins = shownPins()
    eq(#pins, 1); eq(pins[1].group.items[1][2], "Brock Stoneseeker")
    assert(SP.chip and SP.chip.shown, "the clear button on the map")
end)

test("a search finds by kind, name and what they sell", function()
    eq(SP:FromSearch("flight master"), 1)
    eq(SP:FromSearch("trainers"), 2)
    eq(SP:FromSearch("innkeeper"), 1)
    eq(SP:FromSearch("Khelden"), 1)
    eq(SP:FromSearch("general supplies"), 8)
    eq(SP:FromSearch("food"), 1, "an innkeeper sells food")
    Engine:RefreshWorldMapPins()
    eq(#shownPins(), 1)
    eq(shownPins()[1].kind, "inn")
end)

test("a service search with no match says so; another search leaves the map alone", function()
    local n = #chat
    eq(SP:FromSearch("hunter trainer"), 0)
    assert(lastChat():find("No hunter trainer on the map of Elwynn Forest.", 1, true), lastChat())
    eq(SP.search, nil, "cleared")
    eq(SP:FromSearch("food"), 1)
    n = #chat
    eq(SP:FromSearch("kobold candles"), 0)
    eq(#chat, n, "not a service search: quiet")
    assert(SP.search and SP.search.text == "food", "kept")
end)

test("closing the map ends the search; /ag map clear does too", function()
    openMap(1429)
    eq(#shownPins(), 1)
    WorldMapFrame:Hide()
    eq(SP.search, nil, "closed: cleared")
    openMap(1429)
    eq(#shownPins(), 0)
    SlashCmdList["AETHERGUIDE"]("map mining trainer")
    Engine:RefreshWorldMapPins()
    eq(#shownPins(), 1, "/ag map shows it at once on the open map")
    SlashCmdList["AETHERGUIDE"]("map clear")
    eq(#shownPins(), 0, "cleared")
    assert(lastChat():find("cleared", 1, true), lastChat())
    SP:FromSearch("mining trainer")
    SP.chip.scripts.OnClick(SP.chip)
    eq(#shownPins(), 0, "the map's Clear")
end)

test("no Blizzard window was opened", function()
    eq(#opened, 0, table.concat(opened, ","))
end)

test("/ag map is in the help", function()
    local found = false
    for _, t in ipairs(Engine.SlashHelp.TOPICS) do for _, w in ipairs(t.words) do if w == "map" then found = true end end end
    assert(found)
    assert(Engine.slashCommands.map)
end)

test("nothing went wrong", function()
    eq(#UI.errors, 0, table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
