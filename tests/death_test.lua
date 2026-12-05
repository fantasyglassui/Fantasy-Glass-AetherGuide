-- Death helper: sickness by level, run-or-healer advice, and the line.
-- Run from the repo root: lua5.1 tests/death_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Pace.lua", "Death.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Death = Engine.Death
print("AetherGuide death helper")

test("resurrection sickness by level", function()
    eq(Death.SicknessSeconds(5), 0, "level 5")
    eq(Death.SicknessSeconds(10), 0, "level 10")
    eq(Death.SicknessSeconds(11), 60, "level 11")
    eq(Death.SicknessSeconds(19), 540, "level 19")
    eq(Death.SicknessSeconds(20), 600, "level 20")
    eq(Death.SicknessSeconds(60), 600, "level 60")
end)

test("run back when it's quicker than the sickness", function()
    eq((Death.Advice(700, 40)), "run", "100 s run against 10 min sickness")
    eq((Death.Advice(7 * 700, 40)), "healer", "700 s run against 10 min sickness")
    eq((Death.Advice(7 * 30, 15)), "run", "30 s run against 5 min")
end)

test("at low level the healer is free apart from durability", function()
    eq((Death.Advice(7 * 120, 8)), "healer", "a long run with no sickness")
    eq((Death.Advice(7 * 20, 8)), "run", "a short run")
end)

local dead, ghost = false, false
UnitIsDeadOrGhost = function() return dead end
UnitIsGhost = function() return ghost end

test("nothing shows while you're alive", function()
    dead, ghost = false, false
    eq(Death:NoteLine(), nil, "alive")
end)

test("dead, not released yet", function()
    dead, ghost = true, false
    local line = Death:NoteLine()
    assert(line and line:find("Release your spirit", 1, true), tostring(line))
    assert(line:find("durability", 1, true), line)
end)

test("a ghost with a known body gets the distance and advice", function()
    dead, ghost = true, true
    local saved = Death.CorpseYards
    Death.CorpseYards = function() return 140 end
    H.player.level = 30
    local line = Death:NoteLine()
    assert(line:find("140 yards", 1, true), line)
    assert(line:find("Running back is the better deal.", 1, true), line)
    Death.CorpseYards = saved
    H.player.level = 10
    dead, ghost = false, false
end)

test("the setting turns it off", function()
    dead = true
    Engine:SetSetting("deathHelper", false)
    eq(Death:NoteLine(), nil, "off")
    Engine:SetSetting("deathHelper", true)
    dead = false
end)

H.done()
