-- Falling behind or ahead (#61): the level line under the step note.
-- Run from the repo root: lua5.1 tests/level_check_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local player = H.player
print("AetherGuide level check tests")

local nextG = { id = "lc_next", title = "Duskwood (20-30)", faction = "Both", minLevel = 20, maxLevel = 30,
    steps = { at("ACCEPT", { questId = 900 }) } }
Engine:RegisterGuide(nextG)
local steps = {}
for k = 1, 20 do
    steps[#steps + 1] = at("ACCEPT", { questId = 800 + k, minLevel = 12 + math.floor(k / 3) })
    steps[#steps + 1] = at("TURNIN", { questId = 800 + k })
end
local g = { id = "lc_guide", title = "Westfall (12-20)", faction = "Both", minLevel = 12, maxLevel = 20,
    nextGuideId = "lc_next", steps = steps }
Engine:RegisterGuide(g)

local function line(idx)
    local lines = Engine:GetNoteLines(g.steps[idx], g, idx)
    return lines[1]
end

test("on level: no line", function()
    player.level = 14
    eq(line(7), nil, "nothing to say")
end)

test("under-leveled for the next quests: falling behind", function()
    player.level = 13
    local l = line(17) -- next pickups need 15-16
    assert(l and l:find("Falling behind", 1, true), tostring(l))
    assert(l:find("level 16", 1, true), l)
end)

test("well over this part's level: ahead, with the next part named", function()
    player.level = 23
    local l = line(5)
    assert(l and l:find("Ahead of the route", 1, true), tostring(l))
    assert(l:find("Duskwood (20-30)", 1, true), l)
    eq(line(39), nil, "not right at the end of the guide")
end)

test("the setting turns it off", function()
    player.level = 13
    Engine:SetSetting("levelHeadsUp", false)
    eq(line(17), nil, "off")
    Engine:SetSetting("levelHeadsUp", true)
    assert(line(17), "on again")
end)

test("no line on a moved-up level stop (it says it already)", function()
    eq(Engine.LevelCheck:Line({ action = "GRIND", virtual = true }, g, 17), nil, "virtual stop")
end)

H.done()
