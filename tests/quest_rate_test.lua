-- Quest XP per minute (QuestRate.lua).
-- Run from the repo root: lua5.1 tests/quest_rate_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestRate.lua" })
local test, eq, fire, Engine, at = H.test, H.eq, H.fire, H.Engine, H.at
local QR = Engine.QuestRate
print("Quest XP per minute")

local now = 1000
QR.clock = function() return now end

local g = H.newGuide({
    at("ACCEPT", { questId = 50 }),
    at("COMPLETE", { questId = 50 }),
    at("TURNIN", { questId = 50 }),
    at("ACCEPT", { questId = 51 }),
})
Engine:SelectGuide(g.id, 1)

test("pure helpers", function()
    eq(QR.PerMinute(600, 120), 300, "600 in 2 min")
    eq(QR.PerMinute(0, 120), nil, "no xp")
    eq(QR.Usual({ { xp = 60, sec = 60 } }), nil, "too few for usual")
    local d = {}
    for i = 1, 5 do d[i] = { xp = i * 60, sec = 60 } end
    eq(QR.Usual(d), 180, "middle rate")
end)

test("time on the quest's steps and the game's XP make a record", function()
    QR:Begin(g.steps[1]); now = now + 30
    QR:Begin(g.steps[2]); now = now + 200
    QR:Begin(g.steps[3]); now = now + 10
    fire("QUEST_TURNED_IN", 50, 840, 0)
    local rec = AetherGuideDB.questRate[50]
    eq(rec.xp, 840, "xp from the game")
    eq(rec.sec, 240, "all three steps counted")
end)

test("time away and instant hand-ins aren't counted", function()
    QR:Begin(g.steps[4]); now = now + QR.AFK_SECONDS + 5
    QR:Begin(nil)
    eq(QR:TurnedIn(51, 500), nil, "too quick to time")
    eq(AetherGuideDB.questRate[51], nil, "nothing kept")
end)

test("the step line, and slow ones stand out", function()
    local line = QR:Line(g.steps[2])
    assert(line and line:find("840 XP in 4 min %(210 XP a minute%)"), tostring(line))
    assert(not line:find("Slow"), "not slow without a usual rate")
    for i = 1, 5 do AetherGuideDB.questRate[900 + i] = { xp = 3000, sec = 300 } end
    now = now + 60 -- past the usual-rate cache
    line = QR:Line(g.steps[2])
    assert(line:find("Slow: your usual is 600 a minute"), line)
    eq(QR:Line(g.steps[4]), nil, "no record, no line")
    Engine:SetSetting("questXpRate", false)
    eq(QR:Line(g.steps[2]), nil, "setting off")
    Engine:SetSetting("questXpRate", true)
end)

test("slowest first", function()
    local list = QR:Slowest(3)
    eq(list[1].id, 50, "slowest")
    eq(#list, 3, "capped")
end)

H.done()
