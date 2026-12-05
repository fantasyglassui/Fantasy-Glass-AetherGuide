-- Automatic checks on the free starter routes (4.0): positions on the map,
-- notes short enough to read at a glance, and quests picked up before
-- they're handed in.
-- Run from the repo root: lua5.1 tests/route_quality_test.lua
local H = dofile("tests/harness.lua")()
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide route quality")

local NOTE_MAX = 400 -- characters: longer than this is hard to read on the tracker

local guides = {}
local register = Engine.RegisterGuide
Engine.RegisterGuide = function(self, g) guides[#guides + 1] = g; return register(self, g) end
for line in io.lines("AetherGuide_Starter/AetherGuide_Starter.toc") do
    line = line:gsub("\r", "")
    if line:match("%.lua$") then assert(loadfile("AetherGuide_Starter/" .. line))("AetherGuide_Starter", {}) end
end
Engine.RegisterGuide = register

test("the starter routes loaded", function()
    assert(#guides >= 6, "only " .. #guides .. " guides")
end)

test("every position is on the map (0-100)", function()
    for _, g in ipairs(guides) do
        for i, s in ipairs(g.steps) do
            for _, k in ipairs({ "x", "y" }) do
                local v = s[k]
                if v ~= nil then assert(type(v) == "number" and v >= 0 and v <= 100, ("%s step %d: %s = %s"):format(g.id, i, k, tostring(v))) end
            end
            if s.x or s.y then assert(s.zoneMapId, ("%s step %d: a position with no map"):format(g.id, i)) end
        end
    end
end)

test("notes are short enough to read on the tracker", function()
    for _, g in ipairs(guides) do
        for i, s in ipairs(g.steps) do
            if type(s.note) == "string" then
                assert(#s.note <= NOTE_MAX, ("%s step %d: note is %d characters"):format(g.id, i, #s.note))
            end
        end
    end
end)

test("quest steps carry a quest", function()
    for _, g in ipairs(guides) do
        for i, s in ipairs(g.steps) do
            if s.action == "ACCEPT" or s.action == "COMPLETE" or s.action == "TURNIN" then
                assert(tonumber(s.questId), ("%s step %d: %s without a questId"):format(g.id, i, s.action))
            end
        end
    end
end)

test("no hand-in comes before its pickup on the same path", function()
    for _, g in ipairs(guides) do
        local firstAccept = {}
        for i, s in ipairs(g.steps) do
            if s.action == "ACCEPT" and s.questId and not firstAccept[s.questId] then firstAccept[s.questId] = i end
        end
        for i, s in ipairs(g.steps) do
            if s.action == "TURNIN" and s.questId and firstAccept[s.questId] then
                assert(firstAccept[s.questId] < i, ("%s step %d: quest %d handed in before step %d picks it up"):format(g.id, i, s.questId, firstAccept[s.questId]))
            end
        end
    end
end)

H.done()
