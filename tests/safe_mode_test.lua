-- Safe mode (SafeMode.lua, with Lite.lua). Run from the repo root: lua5.1 tests/safe_mode_test.lua
local H = dofile("tests/harness.lua")({ "Lite.lua", "SafeMode.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SM = Engine.SafeMode
print("Safe mode tests")

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = tostring(s) end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end

local list = { "AetherGuide", "AetherGuide_Campaign", "Questie", "Details", "Blizzard_DebugTools", "NotLoaded" }
local enabled = { Questie = true, Details = true }
local calls = {}
C_AddOns = {
    GetNumAddOns = function() return #list end,
    GetAddOnInfo = function(i) return list[i] end,
    IsAddOnLoaded = function(n) return n ~= "NotLoaded" end,
    DisableAddOn = function(n, who) calls[#calls + 1] = "off " .. n .. " " .. tostring(who); enabled[n] = false end,
    EnableAddOn = function(n, who) calls[#calls + 1] = "on " .. n .. " " .. tostring(who); enabled[n] = true end,
}
UnitName = function() return "Tester" end
local reloads = 0
ReloadUI = function() reloads = reloads + 1 end
Engine:RegisterSetting({ key = "helperA", section = "quests", label = "A", default = true })

test("only other loaded add-ons count", function()
    local o = SM:Others()
    eq(table.concat(o, ","), "Details,Questie", "AetherGuide, the game's own and unloaded ones left out")
end)

test("asking first says what it would do", function()
    Quiet(function() Engine.slashCommands.safemode.fn("") end)
    assert(said[1]:find("2 other add-ons", 1, true), said[1])
    eq(#calls, 0, "nothing changed"); eq(reloads, 0, "no reload")
end)

test("on: others off for this character, lite mode on, reload", function()
    Quiet(function() Engine.slashCommands.safemode.fn("on") end)
    eq(calls[1], "off Details Tester", "per character"); eq(enabled.Questie, false, "questie off")
    eq(Engine:GetSetting("liteMode"), true, "lite on")
    eq(Engine:GetSetting("helperA"), false, "helpers off")
    eq(reloads, 1, "reloaded")
    eq(SM:On(), true, "remembered")
    Quiet(function() Engine.slashCommands.safemode.fn("on") end)
    eq(reloads, 1, "not twice")
end)

test("a login while on says so", function()
    Quiet(function() Engine:FireEvent("ENGINE_READY") end)
    local found = false
    for _, s in ipairs(said) do if s:find("safe mode is on", 1, true) then found = true end end
    eq(found, true, "told")
end)

test("off: the same add-ons back, lite mode as it was", function()
    calls = {}
    Quiet(function() Engine.slashCommands.safemode.fn("off") end)
    eq(#calls, 2, "two back on"); eq(enabled.Details, true, "details"); eq(enabled.Questie, true, "questie")
    eq(Engine:GetSetting("liteMode"), false, "lite off again")
    eq(Engine:GetSetting("helperA"), true, "helpers back")
    eq(SM:On(), false, "ended"); eq(reloads, 2, "reloaded")
end)

test("lite mode already on stays on afterwards", function()
    Quiet(function() Engine:SetSetting("liteMode", true) end)
    Quiet(function() SM:TurnOn() end)
    Quiet(function() SM:TurnOff() end)
    eq(Engine:GetSetting("liteMode"), true, "kept")
    Quiet(function() Engine:SetSetting("liteMode", false) end)
end)

H.done()
