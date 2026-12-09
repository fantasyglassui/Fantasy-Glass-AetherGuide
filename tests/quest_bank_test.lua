-- Quest banking (#118): what finished quests carried to a later hand-in are
-- worth, and the lines on a level-up stop and before a gated pickup.
-- Run from the repo root: lua5.1 tests/quest_bank_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteAhead.lua", "Pace.lua", "QuestBank.lua" })
local test, eq, Engine, at, player = H.test, H.eq, H.Engine, H.at, H.player
local QB = Engine.QuestBank
print("AetherGuide quest banking")

local log, xpOf = {}, {}
C_QuestLog.GetNumQuestLogEntries = function() return #log end
C_QuestLog.GetInfo = function(i) return { questID = log[i], isHeader = false } end
GetQuestLogRewardXP = function(id) return xpOf[id] end
local myXP, myMax = 0, 1000
UnitXP = function() return myXP end
UnitXPMax = function() return myMax end

test("level after a gain rolls over levels", function()
    local lvl, left = QB.LevelAfter(10, 900, 1000, 300)
    eq(lvl, 11, "one level"); eq(left, 200, "200 into 11")
    lvl = QB.LevelAfter(10, 0, 1000, 999)
    eq(lvl, 10, "not quite")
    lvl = QB.LevelAfter(59, 0, 1000, 99999)
    eq(lvl, 60, "capped")
end)

local g = H.newGuide({
    at("ACCEPT", { questId = 501 }), at("COMPLETE", { questId = 501 }),
    at("GRIND", { level = 12 }),
    at("ACCEPT", { questId = 502, minLevel = 12 }),
    at("TURNIN", { questId = 501 }), at("TURNIN", { questId = 503 }),
})
Engine:SelectGuide(g.id, 3)

local function has(idx, text)
    for _, l in ipairs(Engine:GetNoteLines(g.steps[idx], g, idx)) do if l:find(text, 1, true) then return l end end
end

test("banked: finished quests with a hand-in still ahead", function()
    player.level = 11; myXP, myMax = 500, 1000
    log = { 501, 503, 777 }
    H.onQuest[501], H.onQuest[503], H.onQuest[777] = true, true, true
    H.readyQuests[501], H.readyQuests[503], H.readyQuests[777] = true, true, true
    xpOf[501], xpOf[503], xpOf[777] = 400, 300, 5000
    local bank = QB:Banked()
    eq(#bank, 2, "777 isn't on the route")
    eq(QB.Total(bank), 700, "XP")
end)

test("a level-up stop the bank covers says so", function()
    local l = has(3, "skip this stop")
    assert(l and l:find("level 12", 1, true), tostring(l))
    xpOf[501] = 10
    eq(has(3, "skip this stop"), nil, "not enough any more")
    xpOf[501] = 400
end)

test("a gated pickup: hand in first", function()
    Engine:SelectGuide(g.id, 4)
    local l = has(4, "Hand in your 2 finished quests first")
    assert(l and l:find("level 12", 1, true), tostring(l))
    Engine:SetSetting("questBank", false)
    eq(has(4, "Hand in"), nil, "setting off")
    Engine:SetSetting("questBank", true)
end)

test("/ag bank runs", function()
    assert(pcall(Engine.slashCommands.bank.fn, ""), "bank")
    log = {}
    assert(pcall(Engine.slashCommands.bank.fn, ""), "empty")
end)

H.done()
