-- Gathering detours (Gathering.lua).
-- Run from the repo root: lua5.1 tests/gathering_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "Gathering.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local GA = Engine.Gathering
print("Gathering detours")

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function pack(pts)
    local s = {}
    for _, p in ipairs(pts) do
        local a, b = math.floor(p[1] * 4096), math.floor(p[2] * 4096)
        local function c(v) return B64:sub(v + 1, v + 1) end
        s[#s + 1] = c(math.floor(a / 64)) .. c(a % 64) .. c(math.floor(b / 64)) .. c(b % 64)
    end
    return table.concat(s)
end
Engine.GuidanceData = { zoneLevels = {}, gather = { [1429] = {
    Peacebloom = { "herb", pack({ { 0.5, 0.42 }, { 0.9, 0.9 } }) },
    ["Copper Vein"] = { "ore", pack({ { 0.51, 0.35 } }) },
} } }
local known = {}
IsSpellKnown = function(id) return known[id] == true end

test("points unpack", function()
    local p = GA.Unpack(pack({ { 0.25, 0.75 } }))
    assert(math.abs(p[1][1] - 0.25) < 0.001 and math.abs(p[1][2] - 0.75) < 0.001, "round trip")
end)

test("distance to the way", function()
    eq(GA.ToSegment({ 0.5, 0.1 }, { 0, 0 }, { 1, 0 }, 1000, 1000), 100, "100 yards off a straight way")
    eq(GA.ToSegment({ 1.2, 0 }, { 0, 0 }, { 1, 0 }, 1000, 1000), 200, "past the end")
end)

test("nothing without the profession", function()
    eq(GA:Kinds(), nil, "no profession")
    local g = H.newGuide({ H.at("COMPLETE", { x = 50, y = 30 }) })
    Engine:SelectGuide(g.id, 1)
    eq(GA:Current(), nil, "nothing")
end)

test("herbalists see herbs close to the way, not ore or far ones", function()
    known[GA.FIND_HERBS] = true
    player.map, player.x, player.y = 1429, 0.5, 0.5
    local list = GA:Current()
    eq(#list, 1, "one herb near the way north")
    eq(list[1].name, "Peacebloom", "herb")
    local found
    for _, l in ipairs(Engine:GetNoteLines(Engine:GetActiveStep(), nil, 1)) do if l:find("Gathering on your way") then found = l end end
    assert(found and found:find("Peacebloom"), tostring(found))
    known[GA.FIND_MINERALS] = true
    player.y = 0.499
    eq(#GA:Current(), 2, "miners see the vein too")
end)

H.done()
