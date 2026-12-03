-- Modules (Modules.lua): the folders that became parts of AetherGuide.
-- Run from the repo root: lua5.1 tests/modules_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
print("Modules")

test("the data folders are modules of AetherGuide, not loaded yet", function()
    for _, name in ipairs({ "AetherGuide_Terrain01", "AetherGuide_NPC", "AetherGuide_Transport", "AetherGuide_Experimental" }) do
        local m = Engine:GetModule(name)
        assert(m, name .. " isn't a module")
        eq(m.loadOnDemand, true, name)
        eq(Engine.AddOns.IsAddOnLoaded(name), false, name .. " loaded at login")
        assert(#m.chunks > 0, name .. " has no files")
    end
    eq(Engine.AddOns.IsAddOnLoaded("AetherGuide_Starter"), true, "starter routes load at login")
    assert(Engine:GetGuide("starter_alliance_elwynn") or next(Engine:GetAllGuides()), "starter guides registered")
end)

test("terrain loads the first time it's needed, and lets go of the text", function()
    local R = Engine.ReferenceWorld
    local zone = R:Zone(1411)
    assert(zone and zone.grid, "no terrain for Durotar")
    local m = Engine:GetModule(Engine.ReferenceMapPacks[1411])
    eq(m.loaded, true, "loaded")
    eq(#m.chunks, 0, "text released")
end)

test("C_AddOns-style calls see modules and pass other names to the game", function()
    local A = Engine.AddOns
    local name, _, _, loadable, reason = A.GetAddOnInfo("AetherGuide_Risk")
    eq(name, "AetherGuide_Risk"); eq(loadable, false); eq(reason, "DEMAND_LOADED")
    eq(A.GetAddOnMetadata("AetherGuide_Risk", "X-AetherGuide-Data"), "1")
    eq(A.IsAddOnLoadOnDemand("AetherGuide_Risk"), true)
    eq(A.LoadAddOn("AetherGuide_Risk"), true)
    eq(A.IsAddOnLoaded("AetherGuide_Risk"), true)
    assert(A.GetNumAddOns() >= #Engine.moduleOrder)
    local ok, why = A.LoadAddOn("NotAnAddOn")
    eq(ok, false)
end)

test("a module's dependencies load first, and a broken chunk is reported", function()
    Engine:RegisterModule({ name = "Test_Base", loadOnDemand = true })
    Engine:AddModuleChunk("Test_Base", "a.lua", "TEST_ORDER = { 'base' }")
    Engine:RegisterModule({ name = "Test_Child", loadOnDemand = true, deps = { "Test_Base" } })
    Engine:AddModuleChunk("Test_Child", "b.lua", "local name = ...; table.insert(TEST_ORDER, name)")
    eq(Engine:LoadModule("Test_Child"), true)
    eq(table.concat(TEST_ORDER, ","), "base,Test_Child")
    Engine:RegisterModule({ name = "Test_Broken", loadOnDemand = true })
    Engine:AddModuleChunk("Test_Broken", "c.lua", "error('boom')")
    local ok, why = Engine:LoadModule("Test_Broken")
    eq(ok, false); assert(tostring(why):find("boom"), why)
end)

test("old folders are named once, so players can delete them", function()
    local real = C_AddOns
    C_AddOns = { GetNumAddOns = function() return 3 end,
        GetAddOnInfo = function(i)
            local list = { "AetherGuide", "AetherGuide_Terrain03", "AetherGuide_ShortSessions" }
            if type(i) == "string" then for _, n in ipairs(list) do if n == i then return n end end return nil end
            return list[i] end }
    local said = {}
    local p = print; print = function(s) said[#said + 1] = s end
    local list = Engine:OldFolderNotice()
    print = p; C_AddOns = real
    eq(#list, 2, "two old folders")
    assert(said[1]:find("AetherGuide_Terrain03", 1, true) and said[1]:find("AetherGuide_ShortSessions", 1, true), said[1])
end)

test("logging in doesn't load the data modules", function()
    UI.login()
    eq(Engine.AddOns.IsAddOnLoaded("AetherGuide_Terrain05"), false, "terrain 05")
    eq(Engine.AddOns.IsAddOnLoaded("AetherGuide_NPC"), false, "NPC")
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
