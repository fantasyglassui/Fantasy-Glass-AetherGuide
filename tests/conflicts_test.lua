-- Conflict checker (Conflicts.lua). Run from the repo root: lua5.1 tests/conflicts_test.lua
local H = dofile("tests/harness.lua")({ "Conflicts.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local CF = Engine.Conflicts
print("Conflict checker tests")

local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = tostring(s) end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end
local loaded = {}
C_AddOns = { IsAddOnLoaded = function(n) return loaded[n] == true end }

test("nothing loaded: nothing found, says how to look further", function()
    eq(#CF:Find(), 0, "none")
    Quiet(function() Engine.slashCommands.conflicts.fn("") end)
    assert(said[1]:find("/ag safemode", 1, true), said[1])
end)

test("another guide and an auto-quest add-on are named, with what to do", function()
    loaded = { RXPGuides = true, AutoTurnIn = true, Questie = true }
    local found = CF:Find()
    eq(#found, 2, "two"); eq(found[1].name, "RestedXP Guides", "guide"); eq(found[2].kind, "auto", "auto")
    Quiet(function() CF:Report() end)
    assert(said[2]:find("two arrows", 1, true), said[2])
    assert(said[3]:find("rewards", 1, true), said[3])
end)

test("Leatrix Plus only when its quest automation is on", function()
    loaded = { Leatrix_Plus = true }
    LeaPlusDB = { AutomateQuests = "Off" }
    eq(#CF:Find(), 0, "option off")
    LeaPlusDB.AutomateQuests = "On"
    eq(#CF:Find(), 1, "option on")
end)

test("at login: told once per new list, and not with the setting off", function()
    AetherGuideDB.conflictsSeen = nil
    local told
    Quiet(function() told = CF:LoginCheck() end)
    eq(told, true, "first time")
    Quiet(function() told = CF:LoginCheck() end)
    eq(told, false, "same list: quiet")
    loaded.Guidelime = true
    Engine:SetSetting("conflictCheck", false)
    Quiet(function() told = CF:LoginCheck() end)
    eq(told, false, "setting off")
    Engine:SetSetting("conflictCheck", true)
end)

test("AetherGuide's automatic quests step aside while another quest add-on runs", function()
    local CF = Engine.Conflicts
    local old = CF.Find
    CF.Find = function() return { { name = "AutoTurnIn", kind = CF.AUTO } } end
    CF:ResetYield()
    assert(CF:Yield(1000) == "AutoTurnIn", "steps aside")
    Engine:SetSetting("conflictYield", false)
    assert(CF:Yield(2000) == nil, "setting off: doesn't")
    Engine:SetSetting("conflictYield", true)
    CF.Find = function() return { { name = "Zygor", kind = CF.GUIDE } } end
    CF:ResetYield()
    assert(CF:Yield(3000) == nil, "another guide's arrow doesn't stop automatic quests")
    CF.Find = old
end)

H.done()
