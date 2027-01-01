-- 11.0.2 objective announcements (ObjectiveChat.lua): when an unfinished
-- objective in your quest log becomes complete, one line goes to /say (or
-- /yell). What is already complete when first seen (login, reload) is
-- silent, partial progress is silent, Off and streamer mode send nothing, a
-- blocked send is never retried, and accented text arrives intact.
-- Run from the repo root: lua5.1 tests/objective_chat_test.lua
local log = {} -- { questID, title, objectives = { { text, type, finished, numFulfilled, numRequired } } }
local said, refuse = {}, false
local realPrint = print
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "QuietChat.lua", "QuestLogTidy.lua",
    "QuestObjectives.lua", "ObjectiveChat.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local fake = {
    GetNumQuestLogEntries = function() return #log end,
    GetInfo = function(i) local q = log[i]; return q and { questID = q.id, title = q.title, level = 10 } end,
    GetQuestObjectives = function(id)
        for _, q in ipairs(log) do if q.id == id then return q.objectives end end
        return {}
    end,
}
for k, v in pairs(fake) do C_QuestLog[k] = v end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.SendChatMessage = function(text, channel)
    if refuse then return false end
    said[#said + 1] = { text = text, channel = channel }
end
realPrint("AetherGuide objective announcements")

local printed = {}
local function quiet(fn)
    print = function(s) printed[#printed + 1] = tostring(s) end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
end
local function obj(text, have, need)
    return { text = text, type = "monster", finished = have >= need, numFulfilled = have, numRequired = need }
end
local function update() quiet(function() fire("QUEST_LOG_UPDATE") end) end

test("the default is /say", function()
    eq(Engine:GetSetting("objectiveChatChannel"), "SAY")
end)

test("already complete at first sight is silent; partial progress is silent", function()
    log = { { id = 1, title = "The Fargodeep Mine", objectives = { obj("Kobold Miner slain: 3/3", 3, 3), obj("Gold Dust: 2/10", 2, 10) } } }
    quiet(function() fire("PLAYER_ENTERING_WORLD") end)
    update()
    log[1].objectives[2] = obj("Gold Dust: 5/10", 5, 10)
    update()
    eq(#said, 0, "nothing said")
end)

test("finishing an objective says it once, in /say, with the prefix", function()
    log[1].objectives[2] = obj("Gold Dust: 10/10", 10, 10)
    update(); update()
    eq(#said, 1, "one line")
    eq(said[1].channel, "SAY")
    assert(said[1].text:find("^%[AetherGuide%] Objective complete %- The Fargodeep Mine: Gold Dust: 10/10"), said[1].text)
    assert(#said[1].text <= 255, "fits a chat line")
end)

test("accented and non-Latin text arrives intact", function()
    said = {}
    log[2] = { id = 2, title = "Die Höhle", objectives = { obj("Écailles de murloc", 0, 4) } }
    update()
    log[2].objectives[1] = obj("Écailles de murloc", 4, 4)
    update()
    eq(#said, 1)
    assert(said[1].text:find("Die Höhle: Écailles de murloc (4/4)", 1, true), said[1].text)
end)

test("/ag announce off sends nothing; yell uses /yell", function()
    said = {}
    quiet(function() Engine.slashCommands.announce.fn("off") end)
    log[3] = { id = 3, title = "Wolves", objectives = { obj("Wolf slain", 0, 1) } }
    update()
    log[3].objectives[1] = obj("Wolf slain", 1, 1)
    update()
    eq(#said, 0, "off: silent")
    quiet(function() Engine.slashCommands.announce.fn("yell") end)
    log[4] = { id = 4, title = "Bears", objectives = { obj("Bear slain", 0, 1) } }
    update()
    log[4].objectives[1] = obj("Bear slain", 1, 1)
    update()
    eq(#said, 1); eq(said[1].channel, "YELL")
end)

test("chat helpers off pauses it", function()
    said = {}
    quiet(function() Engine:SetSetting("objectiveChatChannel", "SAY"); Engine:SetSetting("chatHelpers", false) end)
    log[5] = { id = 5, title = "Boars", objectives = { obj("Boar slain", 0, 1) } }
    update()
    log[5].objectives[1] = obj("Boar slain", 1, 1)
    update()
    eq(#said, 0, "paused")
    quiet(function() Engine:SetSetting("chatHelpers", true) end)
end)

test("a refused send is never retried, and /ag announce post offers it", function()
    said, printed, refuse = {}, {}, true
    log[6] = { id = 6, title = "Spiders", objectives = { obj("Spider slain", 0, 1), obj("Silk", 0, 1) } }
    update()
    log[6].objectives[1] = obj("Spider slain", 1, 1)
    update()
    refuse = false
    log[6].objectives[2] = obj("Silk", 1, 1)
    update()
    eq(#said, 0, "nothing sent after a refusal")
    assert(table.concat(printed, "\n"):find("/ag announce post", 1, true), "tells you how to post it")
    local opened
    ChatFrame_OpenChat = function(text) opened = text end
    quiet(function() Engine.slashCommands.announce.fn("post") end)
    assert(opened and opened:find("^/say %[AetherGuide%]"), tostring(opened))
end)

H.done()
