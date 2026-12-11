-- Newer game builds hide some values from add-ons ("secret" values): using
-- one in a comparison or as a table is an error. Values AetherGuide reads from
-- the player go through AetherGuide.Plain, so a secret one is skipped.
-- Run from the repo root: lua5.1 tests/secret_values_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: secret values")

local function boom() error("attempt to compare a secret number value") end
local secret = setmetatable({}, { __lt = boom, __le = boom, __index = boom, __arith = boom, __unm = boom })
_G.issecretvalue = function(v) return v == secret end

test("a secret mount speed is ignored (Travel.lua:347)", function()
    local was = { GetUnitSpeed, IsMounted }
    GetUnitSpeed, IsMounted = function() return secret end, function() return true end
    Engine.Travel:NoteSpeed()
    GetUnitSpeed, IsMounted = was[1], was[2]
end)

test("a secret speed while going the wrong way (Wayfinding.lua:59)", function()
    local was = GetUnitSpeed
    GetUnitSpeed = function() return secret end
    local W = Engine.Wayfinding
    assert(W and W.Moving, "Wayfinding loaded")
    assert(W.Moving() == false, "a secret speed counts as not known")
    assert(Engine.Performance == nil or Engine.Performance.Moving == nil or pcall(Engine.Performance.Moving, Engine.Performance), "performance check")
    GetUnitSpeed = was
end)

test("a secret position means 'can't tell where you are'", function()
    local was = C_Map.GetWorldPosFromMapPos
    C_Map.GetWorldPosFromMapPos = function() return 1, { x = secret, y = secret } end
    local cont = Engine:GetPlayerWorldPos()
    C_Map.GetWorldPosFromMapPos = was
    assert(cont == nil, "no position")
end)

test("a secret GUID in the world boss watcher is skipped (Walkthrough.lua:384)", function()
    local WB = Engine.WorldBosses
    assert(WB and WB.frame, "WorldBosses loaded")
    local was = { UnitGUID, WB.Watched }
    UnitGUID = function() return secret end
    WB.Watched = function() return { [6109] = "Azuregos" } end
    WB:SeeUnit("target")
    UnitGUID, WB.Watched = was[1], was[2]
end)

_G.issecretvalue = nil
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
