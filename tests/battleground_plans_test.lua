-- Battleground plans by role.
-- Run from the repo root: lua5.1 tests/battleground_plans_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "BattlegroundPlans.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local BP = Engine.BattlegroundPlans
print("AetherGuide battleground plans")

local loadedAddOn
C_AddOns = C_AddOns or {}
C_AddOns.GetNumAddOns = function() return 1 end
C_AddOns.GetAddOnMetadata = function(i, key) return key == "X-AetherGuide-BattlegroundPlans" and "1" or nil end
C_AddOns.GetAddOnInfo = function() return "AetherGuide_Battlegrounds" end
C_AddOns.IsAddOnLoaded = function() return false end
C_AddOns.LoadAddOn = function(name)
    loadedAddOn = name
    Engine:RegisterBattlegroundPlan({ name = "Warsong Gulch", instanceId = 489, roles = {
        { role = "Everyone", text = "Win three captures." }, { role = "Healer", text = "Stay with your flag carrier." } } })
end

test("entering a battleground loads the plans and gives the first line", function()
    IsInInstance = function() return true, "pvp" end
    GetInstanceInfo = function() return "Warsong Gulch", "pvp", 0, "", 10, 0, false, 489 end
    BP:Announce()
    eq(loadedAddOn, "AetherGuide_Battlegrounds", "pack loaded")
    eq(BP:Find(nil, 489).name, "Warsong Gulch", "by instance id")
    eq(BP:Find("warsong").name, "Warsong Gulch", "by part of the name")
end)

test("roles", function()
    local plan = BP:Find("Warsong Gulch")
    eq(#BP:Lines(plan, ""), 2, "every role"); eq(BP:Lines(plan, "heal")[1], "Healer: Stay with your flag carrier.", "one role")
    assert(pcall(Engine.slashCommands.plan.fn, "healer"), "role")
    assert(pcall(Engine.slashCommands.plan.fn, "warsong"), "by name")
    IsInInstance = function() return false end
    assert(pcall(Engine.slashCommands.plan.fn, ""), "outside")
end)

H.done()
