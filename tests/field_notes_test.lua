-- Field notes: XP waiting to be handed in, running low on supplies.
-- Run from the repo root: lua5.1 tests/field_notes_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Shopping.lua", "FieldNotes.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local F = Engine.FieldNotes
print("AetherGuide field notes")

test("XP adds up over finished quests only", function()
    local xp, n = F.ReadyXP({ { ready = true, xp = 500 }, { ready = false, xp = 900 }, { ready = true, xp = 250 }, { ready = true } })
    eq(xp, 750, "xp"); eq(n, 2, "two quests")
end)

test("low kinds are below a quarter of the target", function()
    local low = F.LowKinds({ food = 4, water = 10, ammo = 100 }, { food = 20, water = 20, ammo = 1000 }, { food = true, water = true, ammo = true })
    eq(#low, 2, "food and ammo"); eq(low[1], "food", "food"); eq(low[2], "ammo", "ammo")
    eq(#F.LowKinds({ ammo = 0 }, { ammo = 1000 }, { ammo = false }), 0, "no ranged weapon, no ammo warning")
end)

test("the hand-in line", function()
    F.FinishedQuests = function() return { { ready = true, xp = 1200 }, { ready = true, xp = 300 } } end
    UnitXPMax = function() return 3000 end
    local line = F:HandInLine()
    assert(line and line:find("2 finished quests", 1, true) and line:find("1.5k", 1, true) and line:find("50%", 1, true), tostring(line))
    F.FinishedQuests = function() return {} end
    eq(F:HandInLine(), nil, "nothing finished")
end)

test("the running low line", function()
    local Shop = Engine.Shopping
    Shop.AmmoKind = function() return nil end
    Shop.Have = function(_, kind) return kind == "food" and 2 or 30 end
    local line = F:LowLine()
    assert(line and line:find("food (2 left)", 1, true), tostring(line))
    Engine:SetSetting("runningLow", false)
    eq(F:LowLine(), nil, "off")
    Engine:SetSetting("runningLow", true)
end)

H.done()
