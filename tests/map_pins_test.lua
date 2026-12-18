-- The guide's steps on the world map (MapPins.lua, 10.0): small round marks
-- that keep their size on screen as the map zooms, only the next few
-- steps, marks that would overlap merged into one with a count, and step
-- numbers only in the tooltip unless asked for.
-- Run from the repo root: lua5.1 tests/map_pins_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()

local scale, zoom = 1, 0
WorldMapFrame.ScrollContainer.GetCanvasScale = function() return scale end
WorldMapFrame.ScrollContainer.GetCanvasZoomPercent = function() return zoom end

local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua",
    "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua", "Travel.lua", "Importer.lua", "Recorder.lua",
    "MapPins.lua", "UIWidgets.lua", "UI.lua", "Accessibility.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, msg) if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
print("AetherGuide step marks on the world map")

local MP = Engine.MapPins
-- 30 steps in Elwynn: steps 1-3 a tight bunch (0.1 apart), the rest spread out.
local steps = {}
for i = 1, 30 do
    local x = i <= 3 and (50 + i * 0.1) or (10 + (i % 8) * 10)
    local y = i <= 3 and 50 or (10 + math.floor(i / 8) * 20)
    steps[i] = { action = i % 2 == 0 and "ACCEPT" or "COMPLETE", questId = 900 + i, zoneMapId = 1429, x = x, y = y, note = "Step note " .. i }
end
local g = { id = "pins_test", title = "Pins", category = "Complete Campaign (12-60)", steps = steps }
assert(Engine:RegisterGuide(g))
Engine:SelectGuide(g.id, 1)

local function shown()
    local out = {}
    for _, p in ipairs(MP.pool) do if p.shown then out[#out + 1] = p end end
    return out
end
local function openMap()
    WorldMapFrame.mapId = 1429
    WorldMapFrame:Show()
    Engine:RefreshWorldMapPins()
end
local function stepsMarked()
    local n = 0
    for _, p in ipairs(shown()) do n = n + #p.group.items end
    return n
end

test("only the next 15 steps by default, and the setting changes it", function()
    openMap()
    eq(stepsMarked(), 15, "15 steps")
    Engine:SetSetting("mapPinsAhead", "5")
    eq(stepsMarked(), 5, "5 steps")
    Engine:SetSetting("mapPinsAhead", "all")
    eq(stepsMarked(), 30, "all of them")
    Engine:SetSetting("mapPinsAhead", "15")
end)

test("small marks: the current step a little larger, the rest dots", function()
    openMap()
    local first = shown()[1]
    assert(first.group.active, "the first mark holds the current step")
    eq(first.w, MP.ACTIVE_SIZE, "current step")
    for _, p in ipairs(shown()) do
        assert(p.w <= MP.ACTIVE_SIZE and p.h <= MP.ACTIVE_SIZE, "no mark bigger than the current step's")
    end
    local dot
    for _, p in ipairs(shown()) do if not p.group.active and #p.group.items == 1 then dot = p; break end end
    eq(dot.w, MP.SIZE, "a later step")
end)

test("marks on top of each other become one with a count; zooming in splits them", function()
    openMap()
    local first = shown()[1]
    eq(#first.group.items, 3, "steps 1-3 in one mark")
    eq(first.count.text, "3", "count")
    eq(first.stepIdx, 1, "click goes to the first")
    scale, zoom = 20, 1
    WorldMapFrame:OnCanvasScaleChanged()
    eq(#shown()[1].group.items, 1, "split when zoomed in")
    scale, zoom = 1, 0
    WorldMapFrame:OnCanvasScaleChanged()
end)

test("the same size on screen at any zoom", function()
    openMap()
    eq(shown()[1].markScale, 1, "unzoomed")
    scale, zoom = 4, 0.5
    WorldMapFrame:OnCanvasScaleChanged()
    local p = shown()[1]
    local onScreen = p.w * p.markScale * scale
    assert(math.abs(onScreen - MP.ACTIVE_SIZE * (1 + 0.5 / 3)) < 0.01, "screen size " .. onScreen)
    scale, zoom = 1, 0
    WorldMapFrame:OnCanvasScaleChanged()
end)

test("step numbers only in the tooltip, unless switched on", function()
    openMap()
    for _, p in ipairs(shown()) do eq(p.num.shown, false, "no number on the map") end
    Engine:SetSetting("mapPinNumbers", true)
    local first = shown()[1]
    eq(first.num.shown, true, "number shown")
    eq(first.num.text, "1+", "a merged mark says where it starts")
    Engine:SetSetting("mapPinNumbers", false)
end)

test("a merged mark's tooltip lists its steps", function()
    openMap()
    local first = shown()[1]
    local lines = {}
    local add0 = GameTooltip.AddLine
    GameTooltip.AddLine = function(self, text, ...) lines[#lines + 1] = tostring(text); return add0 and add0(self, text, ...) end
    first.scripts.OnEnter(first)
    GameTooltip.AddLine = add0
    local all = table.concat(lines, "\n")
    assert(all:find("3 steps here", 1, true), all)
    assert(all:find("2. Accept: Step note 2", 1, true), all)
end)

test("shapes for colour blindness stay small", function()
    Engine:SetSetting("accessShapes", true)
    openMap()
    for _, p in ipairs(shown()) do
        assert(p.w <= MP.ACTIVE_SIZE + 2, "small with shapes: " .. tostring(p.w))
        eq(p.w, p.h, "even sides")
    end
    Engine:SetSetting("accessShapes", false)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
