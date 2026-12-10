-- Quest log space warning (QuestLogSpace.lua).
-- Run from the repo root: lua5.1 tests/questlog_space_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuestLogTidy.lua", "QuestLogSpace.lua" })
local test, eq, fire, Engine, at = H.test, H.eq, H.fire, H.Engine, H.at
local LS = Engine.QuestLogSpace
print("Quest log space warning")

local log = {}
C_QuestLog.GetNumQuestLogEntries = function() return #log end
C_QuestLog.GetInfo = function(i) return log[i] end
C_QuestLog.GetMaxNumQuestsCanAccept = function() return 4 end
local titles = { [3] = "Third", [4] = "Fourth" }
C_QuestLog.GetTitleForQuestID = function(q) return titles[q] end
local function Have(ids)
    log = {}
    for k in pairs(H.onQuest) do H.onQuest[k] = nil end
    for _, id in ipairs(ids) do log[#log + 1] = { questID = id, title = "q" .. id, level = 10 }; H.onQuest[id] = true end
    LS:Invalidate()
end

local g = H.newGuide({
    at("ACCEPT", { questId = 1 }),
    at("ACCEPT", { questId = 2 }),
    at("TURNIN", { questId = 90 }),
    at("ACCEPT", { questId = 3 }),
    at("ACCEPT", { questId = 4 }),
    at("ACCEPT", { questId = 5, class = "MAGE" }),
    at("TURNIN", { questId = 1 }),
})
Engine:SelectGuide(g.id, 1)

test("fits: nothing to say", function()
    Have({ 90 })
    eq(LS.Forecast(g, 1, { [90] = true }, 1, 4), nil, "1 + 4 pickups - 1 hand-in fits")
    eq(LS:Line(g.steps[1], g, 1), nil, "no line")
end)

test("names the pickup that won't fit and how many still do", function()
    Have({ 90, 70 })
    local f = LS.Forecast(g, 1, { [90] = true, [70] = true }, 2, 4)
    eq(f.idx, 5, "the fourth pickup"); eq(f.questId, 4, "quest"); eq(f.free, 3, "three still fit (a hand-in between)")
    local line = LS:Line(g.steps[1], g, 1)
    assert(line and line:find("fills up in 3 pickups: Fourth won't fit"), tostring(line))
end)

test("full now, one left, steps for other classes and done quests", function()
    Have({ 90, 70, 71, 72 })
    H.completedQuests[1] = true
    local line = LS:Line(g.steps[1], g, 1)
    H.completedQuests[1] = nil
    assert(line and line:find("is full: #2 won't fit"), tostring(line))
    Have({ 71, 72, 73 })
    line = LS:Line(g.steps[2], g, 2)
    assert(line and line:find("room for one more pickup: Third won't fit"), tostring(line))
    Engine:SetSetting("logSpaceWarning", false)
    LS:Invalidate()
    eq(LS:Line(g.steps[2], g, 2), nil, "setting off")
    Engine:SetSetting("logSpaceWarning", true)
end)

H.done()
