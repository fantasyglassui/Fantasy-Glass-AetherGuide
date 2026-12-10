-- Patrol warning: known patrolling elites near the step.
-- Run from the repo root: lua5.1 tests/patrol_warning_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Danger.lua", "StepDanger.lua", "PatrolWarning.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local PW, SD = Engine.PatrolWarning, Engine.StepDanger
print("AetherGuide patrol warning")

test("guards of your own faction don't count", function()
    eq(PW.Hostile("A", "Alliance"), false, "an Alliance guard, to the Alliance")
    eq(PW.Hostile("A", "Horde"), true, "an Alliance guard, to the Horde")
    eq(PW.Hostile("", "Horde"), true, "a monster")
    eq(PW.Hostile("AH", "Horde"), false, "friendly to both")
end)

test("a path on one map", function()
    local pts = PW.PathOn("1431,16.6,37.0;1431,15.5,37.6;1429,1.0,2.0", 1431)
    eq(#pts, 2, "two points on Duskwood"); eq(pts[2][1], 15.5, "x")
end)

test("patrols near the step, named in the danger score", function()
    -- 1 map unit = 1000 yards in the harness: 10% = 100 yards.
    Engine.ReferenceWorld = { patrols = {
        [522] = { name = "Mor'Ladim", minLevel = 35, maxLevel = 35, rank = 1, friendly = "", path = "1429,50.0,60.0;1429,80.0,80.0" },
        [68] = { name = "Stormwind City Guard", minLevel = 55, maxLevel = 55, rank = 1, friendly = "A", path = "1429,50.0,50.0" },
        [99] = { name = "Far Ogre", minLevel = 30, maxLevel = 30, rank = 2, friendly = "", path = "1429,90.0,10.0" },
    } }
    local step = H.at("COMPLETE", { questId = 1 })
    local list = PW:Near(step)
    eq(#list, 1, "Mor'Ladim only"); eq(list[1].name, "Mor'Ladim", "name")
    local line = SD:Line(step)
    assert(line and line:find("Mor'Ladim (elite, level 35)", 1, true), tostring(line))
    eq(PW:Line(step), nil, "the danger score says it")
    Engine:SetSetting("stepDanger", false)
    assert(PW:Line(step):find("Patrols near here", 1, true), "its own line")
    Engine:SetSetting("patrolWarning", false)
    eq(PW:Line(step), nil, "off")
end)

test("the shipped data loads and lists patrols", function()
    Engine.ReferenceWorld = {}
    AetherGuide = Engine
    assert(loadfile("AetherGuide_Risk/Patrols.lua"))()
    local n = 0
    for _, p in pairs(Engine.ReferenceWorld.patrols) do
        n = n + 1
        assert(p.name and p.maxLevel and p.path:match("^%d+,[%d.]+,[%d.]+"), "a good record")
    end
    assert(n > 50, "patrols: " .. n)
end)

H.done()
