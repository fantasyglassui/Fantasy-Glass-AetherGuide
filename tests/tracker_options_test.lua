-- Tracker options: distances in yards or meters, and where it hides.
-- Run from the repo root: lua5.1 tests/tracker_options_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "TrackerOptions.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local T = Engine.TrackerOptions
print("AetherGuide tracker options")

test("distance in yards or meters", function()
    eq(T.FormatDistance(100, false), "100 yds", "yards")
    eq(T.FormatDistance(100, true), "91 m", "meters")
    eq(T.FormatDistance(2500, false), "2.5k yds", "far, yards")
    eq(T.FormatDistance(2500, true), "2.3 km", "far, meters")
    eq(T.FormatDistance(nil, true), nil, "no distance")
end)

test("where the tracker hides", function()
    local all = { hideInCities = true, hideInBattlegrounds = true, hideInDungeons = true }
    eq(T.ShouldHide({ city = true }, all), true, "city")
    eq(T.ShouldHide({ city = true }, {}), false, "city, setting off")
    eq(T.ShouldHide({ instanceType = "pvp" }, all), true, "battleground")
    eq(T.ShouldHide({ instanceType = "party" }, all), true, "dungeon")
    eq(T.ShouldHide({ instanceType = "party", walkthrough = true }, all), false, "a walkthrough stays")
    eq(T.ShouldHide({}, all), false, "out in the world")
end)

test("apply hides and brings back the tracker frame", function()
    local shown = true
    local f = { IsShown = function() return shown end, Hide = function() shown = false end, Show = function() shown = true end }
    _G.AetherGuideTrackerFrame = f
    local place = { city = true }
    T.Place = function() return place end
    Engine:SetSetting("hideInCities", true)
    T:Apply()
    eq(shown, false, "hidden in the city")
    place = {}
    T:Apply()
    eq(shown, true, "back outside")
    Engine:SetSetting("hideInCities", false)
end)

test("a tracker you hid yourself stays hidden", function()
    local shown = true
    local f = { IsShown = function() return shown end, Hide = function() shown = false end, Show = function() shown = true end }
    _G.AetherGuideTrackerFrame = f
    local place = { city = true }
    T.Place = function() return place end
    Engine:SetSetting("hideInCities", true)
    T:Apply()
    AetherGuideDB.hidden = true
    place = {}
    T:Apply()
    eq(shown, false, "still hidden")
    AetherGuideDB.hidden = false
    Engine:SetSetting("hideInCities", false)
end)

test("shown by hand in a city, it stays through Next and Back until you leave", function()
    local shown = true
    local f = { IsShown = function() return shown end, Hide = function() shown = false end, Show = function() shown = true end }
    _G.AetherGuideTrackerFrame = f
    local place = { city = true }
    T.Place = function() return place end
    Engine:SetSetting("hideInCities", true)
    T:Apply()
    eq(shown, false, "hidden on arrival")
    f:Show(); T:ShownByHand()
    T:Apply() -- what Next and Back set off
    eq(shown, true, "stays shown")
    place = {}
    T:Apply()
    place = { city = true }
    T:Apply()
    eq(shown, false, "the next city hides it again")
    Engine:SetSetting("hideInCities", false)
end)

H.done()
