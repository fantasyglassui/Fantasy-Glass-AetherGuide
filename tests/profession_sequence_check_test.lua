-- 6.0 final #23: the profession 1-300 sequence check (ProfData.CheckSequences).
-- tools/pack_data_check.lua runs the same check on the content packs.
-- Run from the repo root: lua5.1 tests/profession_sequence_check_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DungeonData.lua", "DungeonAtlas.lua", "DungeonLoot.lua", "ProfessionData.lua", "EngineeringAudit.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local DA, DL, PD = Engine.DungeonAtlas, Engine.DungeonLoot, Engine.ProfData
print("AetherGuide data check: profession 1-300 sequences")

local function has(list, text)
    for _, line in ipairs(list) do if line:find(text, 1, true) then return line end end
    return nil
end

---------------------------------------------------------------------------
-- #23 profession sequences
---------------------------------------------------------------------------

local recipes = {
    [7183] = { from = 1, to = 60, profession = "Alchemy", name = "Elixir of Minor Defense" },
    [6617] = { from = 60, to = 90, profession = "Alchemy", name = "Rage Potion" },
    [3171] = { from = 90, to = 300, profession = "Alchemy", name = "Elixir of Wisdom" },
}
local function Seq()
    return { id = "alc", title = "Alchemy (1-300)", kind = "profession", steps = {
        { action = "LEARN_PROFESSION", skillName = "Alchemy" },
        { action = "SKILL_TARGET", skillName = "Alchemy", skillTarget = 60, recipeId = 7183 },
        { action = "LEARN_RECIPE", skillName = "Alchemy", recipeId = 6617 },
        { action = "TRAIN_RANK", skillName = "Alchemy", skillCap = 150 },
        { action = "SKILL_TARGET", skillName = "Alchemy", skillTarget = 90, recipeId = 6617 },
        { action = "LEARN_RECIPE", skillName = "Alchemy", recipeId = 3171 },
        { action = "TRAIN_RANK", skillName = "Alchemy", skillCap = 300 },
        { action = "SKILL_TARGET", skillName = "Alchemy", skillTarget = 300, recipeId = 3171 },
    } }
end
local ledger = {
    [7183] = { from = 1, to = 60, usable = 1, green = 75, grey = 95 },
    [6617] = { from = 60, to = 90, usable = 60, green = 110, grey = 130 },
    [3171] = { from = 90, to = 300, usable = 90, green = 140, grey = 300 },
}

test("a complete sequence checks out; unchecked yellow cut-offs are listed, not guessed", function()
    local r = PD.CheckSequences({ Seq() }, recipes, ledger)
    eq(r.guides, 1, "one guide"); eq(r.stages, 3, "three stages")
    eq(#r.problems, 0, "problems: " .. table.concat(r.problems, "; "))
    assert(has(r.unverified, "3 stages: where orange turns yellow"), table.concat(r.unverified, "; "))
    eq(#PD.CheckSequences({ { id = "x", title = "Alchemy: endgame crafts", steps = {} } }, recipes).problems, 0, "only 1-300 guides")
end)

test("gaps, missing recipes, caps, the wrong profession and an early end are problems", function()
    local g = Seq()
    g.steps[8].skillTarget = 280
    g.steps[5].recipeId = 3171
    local r = PD.CheckSequences({ g }, recipes)
    assert(has(r.problems, "gap: Elixir of Wisdom needs skill 90, the stage starts at 60"), table.concat(r.problems, "; "))
    assert(has(r.problems, "the stages end at 280, not 300"), "end")
    g = Seq()
    g.steps[5].recipeId = 4242
    g.steps[4].skillCap = 75
    r = PD.CheckSequences({ g }, recipes)
    assert(has(r.problems, "recipe 4242 isn't in the recipe data"), table.concat(r.problems, "; "))
    assert(has(r.problems, "target 90 is past the trained cap 75"), "cap")
    g = Seq()
    table.remove(g.steps, 3)
    r = PD.CheckSequences({ g }, { [7183] = recipes[7183], [6617] = recipes[6617], [3171] = { from = 90, to = 300, profession = "Tailoring" } })
    assert(has(r.problems, "Rage Potion isn't learned in the guide before it's made"), table.concat(r.problems, "; "))
    assert(has(r.problems, "is Tailoring, not Alchemy"), "profession")
end)

test("colour cut-offs out of order, grey before the target, or a ledger that disagrees are problems", function()
    local bad = {
        [7183] = { from = 1, to = 60, usable = 1, green = 75, grey = 55 },
        [6617] = { from = 60, to = 95, usable = 70, green = 110, grey = 130 },
        [3171] = ledger[3171],
    }
    local r = PD.CheckSequences({ Seq() }, recipes, bad)
    assert(has(r.problems, "grey at 55 comes before green at 75"), table.concat(r.problems, "; "))
    assert(has(r.problems, "turns grey at 55, before the target 60"), "grey")
    assert(has(r.problems, "Rage Potion can't be made until 70, the stage starts at 60"), "orange")
    assert(has(r.problems, "is 60-90 in the data, 60-95 in the ledger"), "ledger")
end)

test("stages with no recipe are listed as unverifiable; gathering stages aren't", function()
    local fa = { id = "fa", title = "First Aid (1-300)", steps = {
        { action = "SKILL_TARGET", skillName = "First Aid", skillTarget = 75 },
        { action = "TRAIN_RANK", skillName = "First Aid", skillCap = 300 },
        { action = "SKILL_TARGET", skillName = "First Aid", skillTarget = 300 },
    } }
    local mining = { id = "mn", title = "Mining (1-300)", steps = {
        { action = "TRAIN_RANK", skillName = "Mining", skillCap = 300 },
        { action = "SKILL_TARGET", skillName = "Mining", skillTarget = 300 },
    } }
    local r = PD.CheckSequences({ fa, mining }, recipes)
    eq(#r.problems, 0, "problems: " .. table.concat(r.problems, "; "))
    assert(has(r.unverified, "fa: 2 stages name no recipe, so they can't be checked (1-75, 75-300)"), table.concat(r.unverified, "; "))
    eq(has(r.unverified, "mn:"), nil, "gathering has no recipe to check")
end)

H.done()
