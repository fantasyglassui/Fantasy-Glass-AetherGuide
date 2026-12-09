-- Reputation progress bar under steps with repGoal.
-- Run from the repo root: lua5.1 tests/rep_progress_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RepProgress.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RP = Engine.RepProgress
print("AetherGuide reputation progress")

GetFactionInfoByID = function(id)
    if id == 72 then return "Stormwind", "", 6, 9000, 21000, 12400 end
    if id == 69 then return "Darnassus", "", 8, 42000, 43000, 42999 end
end

test("standing from the game and what's left", function()
    local r = RP.Read(72)
    eq(r.standing, 6, "Honored"); eq(r.current, 3400, "3400 in"); eq(r.maximum, 12000, "of 12000")
    eq(RP.Left(r, 8), 8600 + 21000, "the rest of Honored and all of Revered")
    eq(RP.Bar(3400, 12000), "[###-------]", "bar")
    eq(RP.Read(1), nil, "unknown faction")
end)

test("the note line", function()
    local line = Engine:GetNoteLines({ action = "TURNIN", repGoal = { factionId = 72, standing = 8 } }, {}, 1)[1]
    eq(line, "Stormwind: Honored 3400/12000 [###-------], 29600 to Exalted", "line")
    line = Engine:GetNoteLines({ action = "TURNIN", repGoal = { factionId = 69, standing = 8 } }, {}, 1)[1]
    eq(line, "Darnassus: Exalted, done", "done")
    eq(#Engine:GetNoteLines({ action = "TURNIN", repGoal = { factionId = 1 } }, {}, 1), 0, "nothing without data")
end)

H.done()
