-- Reputation planner: turn-in math for the Endgame pack's reputation guides.
-- Run from the repo root: lua5.1 tests/rep_math_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestLearn.lua", "RepProgress.lua",
    "EndgameProgress.lua", "RepMath.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local RM = Engine.RepMath
print("AetherGuide reputation planner")

local honored = { standing = 6, current = 3000, maximum = 12000, name = "Argent Dawn" }

test("points to a goal", function()
    eq(RM.Left(honored, 8), 9000 + 21000, "rest of Honored and Revered")
    eq(RM.Left(honored, 6), 0, "already there")
    eq(RM.Left({ standing = 5 }, 8), nil, "no numbers, no answer")
end)

test("hand-ins and items to the goal", function()
    local p = RM.Plan(honored, 8, { questId = 5402, rep = 25, items = { { 12840, 20 } } }, 25)
    eq(p.state, "ok", "ok"); eq(p.handins, 1200, "30000 / 25"); eq(p.items[1].need, 24000, "20 each")
    p = RM.Plan(honored, 8, { rep = 25, upTo = 7 }, 25)
    eq(p.handins, 360, "only to Revered (9000 / 25)"); eq(p.stopsAt, 7, "stops at Revered")
    eq(RM.Plan({ standing = 7, current = 0, maximum = 21000 }, 8, { upTo = 7 }, 25).state, "capped", "no longer counts")
    eq(RM.Plan(honored, 8, { from = 7 }, 500).state, "locked", "needs Revered first")
    eq(RM.Plan(honored, 8, { questId = 96246 }, nil).state, "unknown", "no amount yet")
    eq(RM.Plan({ standing = 8, current = 0, maximum = 1000 }, 8, {}, 25).state, "done", "at the goal")
    eq(RM.Plan(honored, 8, { rep = 7 }, 7).handins, 4286, "rounds up")
end)

test("one-time quests left", function()
    local sum, n = RM.QuestsLeft({ { 1, 250 }, { 2, 75 }, { 3, 500 } }, function(q) return q == 2 end)
    eq(sum, 750, "the two not done"); eq(n, 2, "two quests")
end)

test("the amount per hand-in: learned first, then the data (Humans +10%)", function()
    AetherGuideDB = AetherGuideDB or {}
    AetherGuideDB.questLearn = { [5402] = { rep = { ["Argent Dawn"] = 31 } } }
    local n, learned = RM.Gain({ questId = 5402, rep = 25 }, "Argent Dawn")
    eq(n, 31, "learned"); eq(learned, true, "flagged")
    n, learned = RM.Gain({ questId = 5403, rep = 25 }, "Argent Dawn")
    eq(n, 27, "Human: 25 * 1.1, rounded down"); eq(learned, false, "from the data")
    eq(RM.Gain({ questId = 96246 }, "Timbermaw Hold"), nil, "no amount anywhere")
end)

test("session pace", function()
    RM.session = {}
    eq(RM:Gained("Your Hydraxian Waterlords reputation has increased by 20.", 100), true, "parsed")
    RM:Gained("Your Hydraxian Waterlords reputation has increased by 100.", 400)
    local rec = RM.session["Hydraxian Waterlords"]
    eq(rec.total, 120, "summed")
    eq(RM.Pace(rec, 200), nil, "too early")
    eq(math.floor(RM.Pace(rec, 100 + 3600)), 120, "120 an hour")
end)

test("note line on a hand-in stop", function()
    GetFactionInfoByID = function(id) if id == 529 then return "Argent Dawn", "", 6, 9000, 21000, 12000 end end
    AetherGuideDB.questLearn = {}
    local line = Engine:GetNoteLines({ action = "CHECKLIST", repTurnins = {
        { questId = 5402, factionId = 529, rep = 25, items = { { 12840, 20 } } },
        { questId = 9999, factionId = 529, rep = 50, from = 8 } } }, {}, 1)
    local text = table.concat(line, "\n")
    assert(text:find("hand-ins at +27", 1, true), text)
    assert(text:find("counts from Exalted", 1, true), text)
end)

H.done()
