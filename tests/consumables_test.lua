-- Consumables planner: what to bring to a raid for your role, and what's missing.
-- Run from the repo root: lua5.1 tests/consumables_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "PackData.lua", "EndgameProgress.lua", "Consumables.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local CP = Engine.Consumables
print("AetherGuide consumables planner")

local rows = {
    { id = 1, n = 5, why = "for emergencies" },
    { id = 2, n = 5, roles = { "caster", "healer" }, why = "mana" },
    { id = 3, n = 3, roles = { "melee" }, why = "agility" },
}

test("rows for your roles, what's missing and its materials", function()
    local have = { [1] = 2, [2] = 9 }
    local plan, mats = CP.Plan(rows, { healer = true }, function(id) return have[id] or 0 end,
        function(id) if id == 1 then return { { id = 50, count = 2 }, { id = 51, count = 1 } } end end)
    eq(#plan, 2, "the melee row left out")
    eq(plan[1].missing, 3, "three potions short"); eq(plan[2].missing, 0, "enough mana potions")
    eq(mats[50], 6, "2 per craft x 3"); eq(mats[51], 3, "1 per craft x 3")
end)

test("finding a raid and the class's roles", function()
    local data = { endgame_raid_molten_core = { raid = "Molten Core" }, endgame_raid_naxxramas = { raid = "Naxxramas" } }
    eq(CP.Find(data, "molten"), "endgame_raid_molten_core", "by name")
    eq(CP.Find(data, "naxx"), "endgame_raid_naxxramas", "by part of the name")
    eq(CP.Find(data, ""), nil, "nothing asked")
    AetherGuideCharDB = AetherGuideCharDB or {}
    AetherGuideCharDB.endgame = {}
    local r = CP:Roles()
    eq(r.tank and r.melee and not r.caster, true, "a warrior tanks or hits")
    AetherGuideCharDB.endgame = { role = "caster" }
    eq(CP:Roles().caster, true, "the set role")
end)

test("the list for a raid", function()
    Engine:RegisterPackData("consumables", { endgame_raid_molten_core = { raid = "Molten Core", items = rows } })
    GetItemCount = function(id) return id == 2 and 5 or 0 end
    local items = CP:Items("endgame_raid_molten_core", Engine:PackData("consumables"))
    local text = {}
    for _, it in ipairs(items) do text[#text + 1] = it.text end
    text = table.concat(text, "\n")
    assert(text:find("Molten Core", 1, true), text)
    assert(text:find("0/5", 1, true), text)
    assert(not text:find("agility", 1, true), text)
end)

H.done()
