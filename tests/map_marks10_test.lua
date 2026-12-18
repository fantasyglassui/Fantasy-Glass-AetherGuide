-- 10.0: every mark on the world map stays small and keeps its size on
-- screen at any zoom: the shared guidance marks (gathering nodes, the best
-- kill spot, wanderers), the gathering heat and the zoom redraw.
-- Run from the repo root: lua5.1 tests/map_marks10_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()

local scale, zoom = 1, 0
WorldMapFrame.ScrollContainer.GetCanvasScale = function() return scale end
WorldMapFrame.ScrollContainer.GetCanvasZoomPercent = function() return zoom end

local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua",
    "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua", "Travel.lua", "Importer.lua", "Recorder.lua",
    "MapPins.lua", "UIWidgets.lua", "UI.lua", "Accessibility.lua", "Guidance.lua", "ProfessionData.lua", "GatheringHeat.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, msg) if a ~= b then error((msg or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
print("AetherGuide map marks stay small (10.0)")

local G, GH = Engine.Guidance, Engine.GatheringHeat
WorldMapFrame.mapId = 1429
WorldMapFrame:Show()

local function shownGuidance()
    local out = {}
    for _, m in ipairs(G.marks) do if m.shown then out[#out + 1] = m end end
    return out
end

test("guidance marks are small round dots, whatever size a layer asks for", function()
    G:RegisterMapLayer("t_big", function(map)
        if map ~= 1429 then return {} end
        return { { x = 0.5, y = 0.5, size = 14, r = 1, g = 0.3, b = 0.25 }, { x = 0.3, y = 0.3, size = 7, r = 0.3, g = 0.95, b = 0.35 } }
    end)
    G:RefreshMap()
    local m = shownGuidance()
    eq(#m, 2, "two marks")
    for _, x in ipairs(m) do
        assert(x.w <= G.MAX_SIZE and x.w == x.h, "small and round-sized: " .. tostring(x.w))
        assert(x.edge and x.edge.shown ~= false, "round dot with an outline")
    end
end)

test("guidance marks keep their size on screen when the map zooms", function()
    scale, zoom = 4, 0.5
    WorldMapFrame:OnCanvasScaleChanged()
    local m = shownGuidance()[1]
    local onScreen = m.w * m.markScale * scale
    assert(math.abs(onScreen - G.MarkSize(14) * (1 + 0.5 / 3)) < 0.01, "on screen " .. onScreen)
    scale, zoom = 1, 0
    WorldMapFrame:OnCanvasScaleChanged()
end)

test("gathering heat is small dots, not squares", function()
    AetherGuideDB.gatherHeat = {}
    Engine:SetSetting("gatherHeatMap", true)
    for i = 1, 6 do GH.Add(AetherGuideDB.gatherHeat, 1429, 0.4, 0.4, "Peacebloom") end
    GH.Add(AetherGuideDB.gatherHeat, 1429, 0.7, 0.7, "Copper Vein")
    GH:Draw()
    local n = 0
    for _, d in ipairs(GH.dots) do
        if d.shown then
            n = n + 1
            assert(d.dotSize >= 4 and d.dotSize <= 8, "dot size " .. tostring(d.dotSize))
            eq(d.w, d.dotSize, "a dot's size on screen")
        end
    end
    eq(n, 2, "two dots")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
