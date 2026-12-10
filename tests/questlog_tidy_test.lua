-- Quest log tidy-up tests. Run from the repo root: lua5.1 tests/questlog_tidy_test.lua
local H = dofile("tests/harness.lua")({ "QuestLogTidy.lua" })
-- Off by default (on by itself for Hardcore characters for the safety ones); these tests turn it on.
AetherGuideDB = AetherGuideDB or {}; AetherGuideDB.greyQuestNote = true
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Tidy = Engine.QuestLogTidy
print("Quest log tidy-up tests")

local log = {}
C_QuestLog.GetNumQuestLogEntries = function() return #log end
C_QuestLog.GetInfo = function(i) return log[i] end
C_QuestLog.GetMaxNumQuestsCanAccept = function() return 4 end
function GetQuestGreenRange() return 5 end

local abandoned, popup, selected = 0, nil, nil
C_QuestLog.SetSelectedQuest = function(q) selected = q end
C_QuestLog.SetAbandonQuest = function() end
C_QuestLog.AbandonQuest = function() abandoned = abandoned + 1 end
function StaticPopup_Show(which, text) popup = { which = which, text = text } end

local printed = {}
local realPrint = print
print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
    printed[#printed + 1] = table.concat(t, " ")
    realPrint(...)
end

local function Q(id, title, level, extra)
    local q = { questID = id, title = title, level = level }
    for k, v in pairs(extra or {}) do q[k] = v end
    return q
end

H.player.level = 20
local guide = H.newGuide({
    H.at("ACCEPT", { questId = 10 }),
    H.at("TURNIN", { questId = 10 }),
    H.at("TURNIN", { questId = 11 }),
})
local other = H.newGuide({ H.at("TURNIN", { questId = 12 }) })
Engine:SelectGuide(guide.id, 1)

test("grey: more than the green range below you", function()
    eq(Tidy:IsGrey(14, 20), true, "14 at 20")
    eq(Tidy:IsGrey(15, 20), false, "15 at 20")
    eq(Tidy:IsGrey(20, 20), false, "same level")
end)

test("lists quests not on the route and grey ones, keeps route quests", function()
    log = {
        { title = "Zone", isHeader = true },
        Q(10, "Route quest", 20),
        Q(11, "Grey route quest", 10),
        Q(12, "Next guide's quest", 20),
        Q(20, "Off-route quest", 19),
        Q(21, "Grey off-route", 8),
        Q(22, "Done off-route", 19, { isComplete = true }),
    }
    local list = Tidy:Candidates()
    eq(#list, 2, "two to drop")
    eq(list[1].questID, 21, "grey first")
    eq(list[1].why, "grey, and not on your route", "why grey")
    eq(list[2].questID, 20, "off-route")
    eq(list[2].why, "not on your route", "why")
end)

test("without a guide only grey quests are listed", function()
    local cdb = AetherGuideCharDB.activeGuideId
    AetherGuideCharDB.activeGuideId = nil
    local list = Tidy:Candidates()
    eq(#list, 2, "two grey ones")
    eq(list[1].why, "grey: gives little experience now", "why")
    AetherGuideCharDB.activeGuideId = cdb
end)

test("drop opens the game's own confirm box and never abandons by itself", function()
    local q = Tidy:Candidates()[1]
    eq(Tidy:AskToDrop(q), true, "asked")
    eq(selected, 21, "selected")
    eq(popup.which, "ABANDON_QUEST", "game's popup")
    eq(popup.text, "Grey off-route", "title")
    eq(abandoned, 0, "not abandoned")
end)

test("tip when the log is full, once", function()
    log = { Q(10, "a", 20), Q(20, "b", 20), Q(21, "c", 8), Q(23, "d", 20) }
    printed = {}
    fire("QUEST_ACCEPTED", 23)
    fire("QUEST_ACCEPTED", 23)
    local n = 0
    for _, l in ipairs(printed) do if l:find("quest log is full") then n = n + 1 end end
    eq(n, 1, "once")
    eq(abandoned, 0, "still nothing abandoned")
end)

test("/ag tidy list prints the list", function()
    printed = {}
    Engine.slashCommands.tidy.fn("list", "tidy list")
    local found
    for _, l in ipairs(printed) do if l:find("c %(grey, and not on your route%)") then found = true end end
    eq(found, true, "printed")
end)

test("level up names quests that just turned grey and aren't on the route", function()
    log = { Q(10, "Route", 14), Q(30, "Just grey", 14), Q(31, "Long grey", 8), Q(32, "Fine", 19) }
    H.player.level = 20
    printed = {}
    fire("PLAYER_LEVEL_UP", 20)
    local line
    for _, l in ipairs(printed) do if l:find("just turned grey") then line = l end end
    assert(line and line:find("Just grey"), tostring(line))
    eq(line:find("Long grey"), nil, "already grey before")
    eq(line:find("Route"), nil, "the route still uses it")
    Engine:SetSetting("greyQuestNote", false)
    eq(Tidy:LevelUp(20), nil, "setting off")
    Engine:SetSetting("greyQuestNote", true)
    eq(Tidy:LevelUp(25), nil, "nothing turned grey at 25")
end)

print = realPrint
H.done()
