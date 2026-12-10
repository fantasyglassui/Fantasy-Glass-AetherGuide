-- Corpse-run arrow: as a ghost the arrow's target is your body, then the step again.
-- Run from the repo root: lua5.1 tests/corpse_arrow_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Death.lua", "MyPins.lua", "CorpseArrow.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local CA = Engine.CorpseArrow
print("AetherGuide corpse-run arrow")

local ghost = false
UnitIsGhost = function() return ghost end
UnitIsDeadOrGhost = function() return ghost end
C_DeathInfo = { GetCorpseMapPosition = function() return { x = 0.6, y = 0.4 } end }

local g = H.newGuide({ H.at("ACCEPT", { questId = 1, x = 20, y = 20 }) })
Engine:SelectGuide(g.id, 1)
local step = Engine:GetActiveStep()

test("alive: the arrow stays on the step", function()
    ghost = false
    eq(CA:Target(), nil, "no target")
    local hint = Engine:GetTravelHint(step)
    eq(hint and hint.kind, nil, "no corpse hint")
end)

test("a ghost: the arrow points to your body and the step says so", function()
    ghost = true
    local hint = Engine:GetTravelHint(step)
    eq(hint.kind, "corpse", "corpse hint")
    eq(hint.target.x, 600, "body x in world yards")
    eq(hint.target.y, 400, "body y")
    assert(hint.text:find("body", 1, true), hint.text)
end)

test("the death helper measures to the same spot", function()
    ghost = true
    local yards = Engine.Death:CorpseYards()
    assert(yards and math.abs(yards - math.sqrt(100 * 100 + 100 * 100)) < 1e-6, tostring(yards))
end)

test("no body on this map: back to the step", function()
    ghost = true
    C_DeathInfo.GetCorpseMapPosition = function() return nil end
    eq(CA:Target(), nil, "unknown")
    C_DeathInfo.GetCorpseMapPosition = function() return { x = 0.6, y = 0.4 } end
end)

test("alive again: back to the step", function()
    ghost = true
    assert(CA:Target())
    ghost = false
    eq(CA:Target(), nil, "back")
end)

test("the setting turns it off", function()
    ghost = true
    Engine:SetSetting("corpseArrow", false)
    eq(CA:Target(), nil, "off")
    Engine:SetSetting("corpseArrow", true)
    ghost = false
end)

H.done()
