-- 9.0 (9119): staged guide pack activation. A module's guides are checked
-- before they count; a module with a broken guide is undone as a whole, and
-- the pack that was there before stays active as it was.
-- Run from the repo root: lua5.1 tests/staged_activation_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteCodec.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide staged pack activation")
local reported = {}
Engine.ReportError = function(_, where, err) reported[#reported + 1] = tostring(where) .. ": " .. tostring(err) end

local function pack(version, guideId, choice)
    return ([[
local E = AetherGuide
E:RegisterPack({ id = "t_pack", title = "Test pack", version = %q, guides = { %q } })
E:RegisterGuide({ id = %q, title = "Test route", category = "Test", steps = {
    { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 40, y = 40 },
    { action = "TURNIN", questId = 1, zoneMapId = 1429, x = 45, y = 40, choice = %s },
} })
]]):format(version, guideId, guideId, choice and ("%q"):format(choice) or "nil")
end

test("a pack whose guides check out becomes active", function()
    Engine:RegisterModule({ name = "T_Pack_v1", loadOnDemand = true })
    Engine:AddModuleChunk("T_Pack_v1", "Pack.lua", pack("1.0.0", "t_route_1"))
    eq(Engine:LoadModule("T_Pack_v1"), true, "loaded")
    eq(Engine:GetPacks().t_pack.version, "1.0.0", "active")
    assert(Engine:GetGuide("t_route_1"), "its guide")
end)

test("a new copy with a broken guide is undone; the prior pack stays", function()
    local revision = Engine.registryRevision
    Engine:RegisterModule({ name = "T_Pack_v2", loadOnDemand = true })
    -- A step for a route choice the guide doesn't offer: the guide fails its check.
    Engine:AddModuleChunk("T_Pack_v2", "Pack.lua", pack("2.0.0", "t_route_2", "nowhere"))
    local ok, why = Engine:LoadModule("T_Pack_v2")
    eq(ok, false, "not activated")
    assert(tostring(why):find("^VALIDATION: t_route_2: ") and tostring(why):find("Step 2: invalid choice", 1, true), tostring(why))
    eq(Engine:GetModule("T_Pack_v2").state, "failed", "failed, and says why")
    eq(Engine:GetPacks().t_pack.version, "1.0.0", "the prior pack is still the one active")
    eq(Engine:GetGuide("t_route_2"), nil, "the broken guide never counted")
    assert(Engine:GetGuide("t_route_1"), "the prior guide is still there")
    assert(Engine.registryRevision > revision, "the guide lists know to look again")
    assert(reported[#reported]:find("module T_Pack_v2", 1, true), "reported for /ag bug")
end)

test("a guide registered outside a module is untouched by the check", function()
    eq(Engine:ValidateStagedGuides(nil), nil, "no transaction, nothing to check")
end)

H.done()
