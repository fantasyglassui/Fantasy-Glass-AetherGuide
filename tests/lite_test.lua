-- Lite mode (Lite.lua). Run from the repo root: lua5.1 tests/lite_test.lua
local H = dofile("tests/harness.lua")({ "Extras.lua", "Lite.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Lite = Engine.Lite
print("Lite mode tests")

local oldPrint = print
local function Quiet(fn) print = function() end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end

Engine:RegisterSetting({ key = "helperA", section = "quests", label = "A", default = true })
Engine:RegisterSetting({ key = "helperB", section = "map", label = "B", default = true })
Engine:RegisterSetting({ key = "helperOff", section = "gear", label = "C", default = false })
Engine:RegisterSetting({ key = "arrowShown", section = "map", label = "Arrow", default = true })
Engine:RegisterSetting({ key = "trackerChips", section = "display", label = "Chips", default = true })
Engine:RegisterSetting({ key = "lookThing", section = "display", label = "Look", default = true })
Engine:RegisterSetting({ key = "choice", section = "other", label = "Pick", default = 1, choices = { { value = 1, label = "x" } } })

test("which settings are helpers", function()
    local function def(k) for _, d in ipairs(Engine.settingDefs) do if d.key == k then return d end end end
    eq(Lite.IsHelper(def("helperA")), true, "quests")
    eq(Lite.IsHelper(def("helperB")), true, "map")
    eq(Lite.IsHelper(def("arrowShown")), false, "the arrow stays")
    eq(Lite.IsHelper(def("trackerChips")), true, "a tracker extra")
    eq(Lite.IsHelper(def("lookThing")), false, "display settings stay")
    eq(Lite.IsHelper(def("choice")), false, "choices stay")
    eq(Lite.IsHelper(def("liteMode")), false, "itself")
end)

test("on: helpers off, tracker and arrow kept; off: exactly those back", function()
    Engine:SetSetting("helperB", false) -- the player's own choice
    Quiet(function() Engine:SetSetting("liteMode", true) end)
    eq(Engine:GetSetting("helperA"), false, "helper off")
    eq(Engine:GetSetting("trackerChips"), false, "chips off")
    eq(Engine:GetSetting("arrowShown"), true, "arrow kept")
    eq(Engine:GetSetting("lookThing"), true, "look kept")
    eq(AetherGuideDB.liteOff.helperA, true, "remembered")
    Quiet(function() Engine:SetSetting("liteMode", false) end)
    eq(Engine:GetSetting("helperA"), true, "back on")
    eq(Engine:GetSetting("trackerChips"), true, "chips back")
    eq(Engine:GetSetting("helperB"), false, "the player's own off stays off")
    eq(Engine:GetSetting("helperOff"), false, "never on, stays off")
    eq(AetherGuideDB.liteOff, nil, "nothing left to remember")
end)

test("/ag undo puts back lite mode as one change", function()
    Engine.Extras.undo = {}
    Quiet(function() Engine.slashCommands.lite.fn("") end)
    eq(Lite:On(), true, "on")
    eq(#Engine.Extras.undo, 1, "one undo entry")
    Quiet(function() Engine.slashCommands.lite.fn("") end)
    eq(Lite:On(), false, "off")
    eq(Engine:GetSetting("helperA"), true, "helpers back")
end)

H.done()
