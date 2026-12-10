-- Class advice (ClassAdvice.lua) and walkthrough boss order and wings
-- (Walkthrough.lua): pure parts, with the pack's data shapes.
-- Run from the repo root: lua5.1 tests/class_advice_walk_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Walkthrough.lua", "ClassAdvice.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local WT, CA = Engine.Walkthrough, Engine.ClassAdvice
print("AetherGuide class advice and walkthrough wings")

local advice = {
    all = { { kind = "play", text = "Conjure your own food and water." },
        { kind = "skip", text = "Alone, skip quests with several casters." },
        { kind = "group", text = "In groups, Polymorph the marked target." } },
    frost = { { kind = "play", text = "Frost is the safest way to level." },
        { kind = "odd", text = "Ice Barrier before every pull." }, { kind = "play", text = "  " } },
}

test("advice: the build's lines first, then the class's, labelled by kind", function()
    local lines = CA.Lines(advice, "frost")
    eq(#lines, 5, "two of the build's (the blank one left out) and three for all")
    eq(lines[1].text, "Frost is the safest way to level.", "build first")
    eq(lines[2].kind, "play", "an unknown kind reads as a tip")
    eq(lines[4].kind, "skip", "then all")
    eq(#CA.Lines(advice, "frost", 3), 3, "at most max")
    eq(#CA.Lines(advice, "fire"), 3, "a build without lines: the class's")
    eq(#CA.Lines(nil, "frost"), 0, "no advice")
    eq(CA.Format(lines[4], true), "Skip: Alone, skip quests with several casters.", "skip label")
    eq(CA.Format(lines[5], true), "Group for: In groups, Polymorph the marked target.", "group label")
    eq(CA.Format(lines[1], true), "Tip: Frost is the safest way to level.", "tip label")
end)

-- Scarlet Monastery as the pack has it: four wings, Fairbanks optional.
local sm = {
    id = "pack_dc_dungeon_sm_test", kind = "walkthrough", instanceId = 189, mapIds = { 302 },
    bosses = { { name = "Vishas" }, { name = "Thalnos" }, { name = "Loksey" }, { name = "Doan" },
        { name = "Herod" }, { name = "Fairbanks" }, { name = "Mograine" }, { name = "Whitemane" } },
    steps = {
        { action = "TRAVEL", optional = true, note = "entrance" },
        { action = "BOSS", bossIndex = 1, stepId = "boss:1", wing = "Graveyard" },
        { action = "TRAVEL", optional = true, wing = "Graveyard" },
        { action = "BOSS", bossIndex = 2, stepId = "boss:2", wing = "Graveyard" },
        { action = "BOSS", bossIndex = 3, stepId = "boss:3", wing = "Library" },
        { action = "BOSS", bossIndex = 4, stepId = "boss:4", wing = "Library" },
        { action = "BOSS", bossIndex = 5, stepId = "boss:5", wing = "Armory" },
        { action = "BOSS", bossIndex = 6, optional = true, wing = "Cathedral" },
        { action = "BOSS", bossIndex = 7, wing = "Cathedral" },
        { action = "BOSS", bossIndex = 8, wing = "Cathedral" },
    },
}
local floors = {
    { name = "Scarlet Monastery: Graveyard", floors = { { id = 302, name = "Graveyard" } } },
    { name = "Scarlet Monastery: Library", floors = { { id = 303, name = "Library" } } },
    { name = "Scarlet Monastery: Armory", floors = { { id = 304, name = "Armory" } } },
    { name = "Scarlet Monastery: Cathedral", floors = { { id = 305, name = "Cathedral" }, { id = 302, name = "Shared" } } },
}

test("a boss step is done when its boss or a later one of the same wing is down", function()
    eq(WT.BossStepDone(sm, sm.steps[2], {}), false, "nothing down")
    eq(WT.BossStepDone(sm, sm.steps[2], { [1] = true }), true, "its own boss")
    eq(WT.BossStepDone(sm, sm.steps[2], { [2] = true }), true, "a later boss in the Graveyard")
    eq(WT.BossStepDone(sm, sm.steps[2], { [4] = true }), false, "a Library boss doesn't pass the Graveyard")
    eq(WT.BossStepDone(sm, sm.steps[8], { [8] = true }), true, "Whitemane down: optional Fairbanks passes")
    local plain = { bosses = { {}, {}, {} }, steps = { { action = "BOSS", bossIndex = 1 }, { action = "BOSS", bossIndex = 3 } } }
    eq(WT.BossStepDone(plain, plain.steps[1], { [3] = true }), true, "no wings: any later boss")
end)

test("an optional walk is passed once a boss after it is down", function()
    eq(WT.TravelPassed(sm, sm.steps[3], 3, { [1] = true }), false, "the boss before it doesn't count")
    eq(WT.TravelPassed(sm, sm.steps[3], 3, { [2] = true }), true, "Thalnos down")
    eq(WT.TravelPassed(sm, sm.steps[3], 3, { [3] = true }), false, "another wing's boss doesn't")
    eq(WT.TravelPassed(sm, sm.steps[1], 1, { [3] = true }), true, "the entrance has no wing: any later boss")
    eq(WT.TravelPassed(sm, { action = "TRAVEL" }, 1, { [3] = true }), false, "only optional walks")
end)

test("the wing comes from the map, then the area, then the kills", function()
    local places = WT.WingPlaces(sm, floors)
    eq(places.byMap[303], "Library", "a Library map")
    eq(places.byMap[302], nil, "a map two wings share is no use")
    eq(places.byArea["armory"], "Armory", "by area name")
    eq(WT.PickWing(sm, places, 303, nil, {}), "Library", "from the map")
    eq(WT.PickWing(sm, places, 999, "Cathedral", {}), "Cathedral", "from the area")
    eq(WT.PickWing(sm, places, 302, nil, { [1] = true }), "Graveyard", "from the kills")
    eq(WT.PickWing(sm, places, 302, nil, { [1] = true, [3] = true }, 3), "Library", "the last kill")
    eq(WT.PickWing(sm, places, 302, nil, { [1] = true, [3] = true }), nil, "two wings, no last kill: unknown")
    eq(WT.PickWing(sm, places, 302, nil, {}), nil, "nothing to go on: unknown")
    local own = WT.WingPlaces({ steps = sm.steps, bosses = sm.bosses, wings = { Library = { mapIds = { 777 }, subzones = { "Huntsman's Cloister" } } } }, nil)
    eq(own.byMap[777], "Library", "the guide's own wing maps")
    eq(own.byArea["huntsman's cloister"], "Library", "and areas")
end)

test("inside, steps for another wing are passed; unknown passes nothing", function()
    local g = {}
    for k, v in pairs(sm) do g[k] = v end
    g.title, g.faction, g.dungeon, g.pack = "SM", "Both", "Scarlet Monastery", "dungeons_classes"
    assert(Engine:RegisterGuide(g))
    Engine.DungeonFloors = { [189] = floors }
    IsInInstance = function() return true, "party" end
    GetInstanceInfo = function() return "SM", "party", 1, "Normal", 5, 0, false, 189 end
    Engine:SelectGuide(g.id)
    local guide = Engine:GetActiveGuide()
    player.map = 303
    eq(WT:CurrentWing(guide), "Library", "in the Library")
    eq(Engine:IsStepApplicable(guide.steps[2]), false, "a Graveyard boss is passed")
    eq(Engine:IsStepApplicable(guide.steps[5]), true, "a Library boss stays")
    eq(Engine:IsStepApplicable(guide.steps[1]), true, "steps without a wing stay")
    player.map = 999
    eq(WT:CurrentWing(guide), nil, "unknown map, no kills")
    eq(Engine:IsStepApplicable(guide.steps[2]), true, "unknown: nothing passed")
    IsInInstance = function() return false, "none" end
end)

H.done()
