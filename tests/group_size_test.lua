-- Group quest size (GroupSize.lua).
-- Run from the repo root: lua5.1 tests/group_size_test.lua
local H = dofile("tests/harness.lua")({ "GroupSize.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local G = Engine.GroupSize
print("Group size tests")

local members = 0
IsInGroup = function() return members > 0 end
GetNumGroupMembers = function() return members end

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 1001, groupSize = 3 }),
    H.at("COMPLETE", { questId = 1001 }),
    H.at("TURNIN", { questId = 1001 }),
    H.at("ACCEPT", { questId = 1002 }),
    H.at("ACCEPT", { questId = 1003, groupSize = 1 }),
})

test("a step's own groupSize, and its quest's on the other steps", function()
    eq(G:For(guide.steps[1], guide), 3, "pickup")
    eq(G:For(guide.steps[2], guide), 3, "objective of the same quest")
    eq(G:For(guide.steps[3], guide), 3, "turn-in of the same quest")
    eq(G:For(guide.steps[4], guide), nil, "solo quest")
    eq(G:For(guide.steps[5], guide), nil, "groupSize 1 isn't a group quest")
    eq(G:For(guide.steps[2], nil), nil, "no guide: only the step's own field")
end)

test("the line says how many and whether you're short", function()
    members = 0
    local line = G:Line(guide.steps[1], guide)
    eq(line:find("meant for 3 players.", 1, true) ~= nil, true, line)
    eq(line:find("on your own", 1, true) ~= nil, true, "solo")
    members = 2
    eq(G:Line(guide.steps[1], guide):find("Your group has 2.", 1, true) ~= nil, true, "a few short")
    members = 3
    eq(G:Line(guide.steps[1], guide), "|cffffd966Group quest:|r meant for 3 players.", "enough")
    members = 0
end)

test("shown through the note lines, and can be turned off", function()
    local lines = Engine:GetNoteLines(guide.steps[2], guide, 2)
    eq(#lines, 1, "one line")
    Engine:SetSetting("groupSizeLine", false)
    eq(#Engine:GetNoteLines(guide.steps[2], guide, 2), 0, "off")
    Engine:SetSetting("groupSizeLine", true)
    eq(#Engine:GetNoteLines(guide.steps[4], guide, 4), 0, "none for solo quests")
end)

H.done()
