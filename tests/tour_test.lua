-- First-run tour (Tour.lua, after Welcome.lua). Run from the repo root: lua5.1 tests/tour_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon({ "Locales.lua", "Locales/enUS.lua", "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "ArrowWindow.lua", "Rewards.lua",
    "Travel.lua", "Importer.lua", "Recorder.lua", "MapPins.lua", "UIWidgets.lua", "UI.lua", "Windows.lua", "Welcome.lua", "Tour.lua" })
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("First-run tour")
local Tour, W = Engine.Tour, Engine.Welcome

test("four stops, each with words in the English base", function()
    assert(#Tour.STOPS == 4, "four")
    for _, s in ipairs(Tour.STOPS) do
        assert(Engine.locales.enUS[s.title] and Engine.locales.enUS[s.text], s.title)
    end
end)

test("closing the welcome the first time starts the tour, once", function()
    AetherGuideDB.tourSeen = nil
    local f = W:ShowWelcome()
    f:Hide()
    assert(Tour.at == 1 and Tour.card:IsShown(), "tour on")
    assert(AetherGuideDB.tourSeen == true, "remembered")
    Tour:Stop()
    f = W:ShowWelcome()
    f:Hide()
    assert(Tour.at == nil, "not again by itself")
end)

test("Next walks through and Done ends it", function()
    Engine.slashCommands.tour.fn("")
    assert(Tour.at == 1, "start")
    Tour:Next(); Tour:Next(); Tour:Next()
    assert(Tour.at == 4, "last stop")
    Tour:Next()
    assert(Tour.at == nil and not Tour.card:IsShown(), "done")
end)

test("the tour says what the tracker's gear really opens", function()
    local text = Tour.STOPS[1].text .. " " .. Tour.STOPS[3].text
    local gearDashboard = Engine:GetSetting("gearOpensSettings") ~= true
    assert(gearDashboard, "the gear opens the dashboard at first")
    assert(text:find("gear opens the dashboard", 1, true), text)
    assert(Tour.STOPS[4].text:find("/ag help", 1, true), "names /ag help")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
