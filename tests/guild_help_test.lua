-- Guild help request (GuildHelp.lua).
-- Run from the repo root: lua5.1 tests/guild_help_test.lua
local now = 1000
function GetTime() return now end
local inGuild, members = true, 1
function IsInGuild() return inGuild end
function IsInGroup() return members > 1 end
function GetNumGroupMembers() return members end
function GetRealZoneText() return "Elwynn Forest" end
local chat, opened = {}, nil
function SendChatMessage(msg, channel) chat[#chat + 1] = { msg = msg, channel = channel } end
function ChatFrame_OpenChat(text) opened = text end

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "GroupFinder.lua", "GroupSize.lua", "GroupBar.lua", "GuildHelp.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local GH, GB = Engine.GuildHelp, Engine.GroupBar
print("AetherGuide guild help")

C_QuestLog.GetTitleForQuestID = function(q) return q == 20 and "Hogger" or nil end
local guide = H.newGuide({
    H.at("ACCEPT", { questId = 10 }),
    H.at("ACCEPT", { questId = 20 }),
    H.at("COMPLETE", { questId = 20, groupSize = 3 }),
})

test("the message", function()
    eq(GH.Message("Hogger", "Elwynn Forest", 11, 2), "Anyone up for Hogger in Elwynn Forest? I'm level 11 and need 2 more.", "with zone")
    eq(GH.Message("Hogger", nil, 11, 1), "Anyone up for Hogger? I'm level 11 and need 1 more.", "no zone")
    eq(GH.Message("Hogger", nil, 11, 0), nil, "group is full")
end)

test("the button shows on group steps in a guild, and posts only when clicked", function()
    Engine:SelectGuide(guide.id, 1)
    eq(GH:CanPost(), false, "solo step")
    Engine:SelectGuide(guide.id, 2)
    eq(GH:CanPost(), true, "the accept step of a group quest")
    eq(#chat, 0, "nothing posted yet")
    local ids = {}
    for _, d in ipairs(GB:Visible()) do ids[#ids + 1] = d.id end
    eq(table.concat(ids, ","), "guildHelp", "on the bar")
    GB:Visible()[1].click()
    eq(#chat, 1, "posted on click")
    eq(chat[1].channel, "GUILD", "guild chat")
    eq(chat[1].msg, "Anyone up for Hogger in Elwynn Forest? I'm level 10 and need 2 more.", "text")
    eq(GH:CanPost(), false, "rests after posting")
    now = now + GH.REST + 1
    eq(GH:CanPost(), true, "back after a while")
end)

test("not in a guild, a full group or turned off: no button", function()
    Engine:SelectGuide(guide.id, 3)
    inGuild = false
    eq(GH:CanPost(), false, "no guild")
    inGuild = true
    members = 3
    eq(GH:CanPost(), false, "group big enough")
    members = 2
    eq(GH:CanPost(), true, "one short")
    Engine:SetSetting("guildHelp", false)
    eq(GH:CanPost(), false, "off")
    Engine:SetSetting("guildHelp", true)
end)

test("/ag ghelp puts the message in the chat box", function()
    Engine:SelectGuide(guide.id, 3)
    members = 1
    local n = #chat
    Engine.slashCommands.ghelp.fn("")
    eq(opened, "/g Anyone up for Hogger in Elwynn Forest? I'm level 10 and need 2 more.", "chat box")
    eq(#chat, n, "not sent for you")
end)

H.done()
