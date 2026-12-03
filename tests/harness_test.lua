-- Checks the shared harness and the 2.0 extension points.
-- Run from the repo root: lua5.1 tests/harness_test.lua
local H = dofile("tests/harness.lua")()
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide extension point tests")

test("RegisterSetting: default, get, set, onChange", function()
    local seen
    Engine:RegisterSetting({ key = "testFeature", label = "Test", default = true, onChange = function(v) seen = v end })
    eq(Engine:GetSetting("testFeature"), true, "default")
    Engine:SetSetting("testFeature", false)
    eq(Engine:GetSetting("testFeature"), false, "set")
    eq(seen, false, "onChange")
end)

test("RegisterStepCondition filters steps", function()
    Engine:RegisterStepCondition("testOnly", function(v) return v == "yes" end)
    eq(Engine:IsStepApplicable({ action = "ACCEPT", testOnly = "yes" }), true, "yes")
    eq(Engine:IsStepApplicable({ action = "ACCEPT", testOnly = "no" }), false, "no")
    eq(Engine:IsStepApplicable({ action = "ACCEPT" }), true, "field absent")
    Engine.stepConditions.testOnly = nil
end)

test("race filter: exact names, and Forever's races by prefix", function()
    local real = H.player.race
    H.player.race = "Human"
    eq(Engine:IsStepApplicable({ action = "ACCEPT", race = { "Human", "Dwarf" } }), true, "listed")
    eq(Engine:IsStepApplicable({ action = "ACCEPT", race = "NightElf" }), false, "other race")
    eq(Engine:IsStepApplicable({ action = "ACCEPT", race = { "Skyborne" } }), false, "not Skyborne")
    for _, file in ipairs({ "Skyborne", "SkyborneAlliance", "SKYBORNE" }) do
        H.player.race = file
        eq(Engine:IsStepApplicable({ action = "ACCEPT", race = { "Skyborne" } }), true, file)
    end
    H.player.race = real
end)

test("RegisterNoteLine: lines in order, errors contained", function()
    Engine:RegisterNoteLine("b", function() return "second" end, 60)
    Engine:RegisterNoteLine("a", function() return "first" end, 10)
    Engine:RegisterNoteLine("bad", function() error("oops") end, 20)
    local real = geterrorhandler
    geterrorhandler = function() return function() end end
    local lines = Engine:GetNoteLines({}, nil, 1)
    geterrorhandler = real
    eq(lines[1], "first", "first")
    eq(lines[2], "second", "second")
    eq(#lines, 2, "bad one skipped")
end)

test("RegisterPack and RegisterSlash", function()
    Engine:RegisterPack({ id = "test_pack", title = "Test Pack", version = "1.0" })
    eq(Engine:GetPacks().test_pack.title, "Test Pack", "pack")
    Engine:RegisterSlash("Hello", function() end, "says hello")
    eq(Engine.slashCommands.hello.help, "says hello", "slash")
end)

H.done()
