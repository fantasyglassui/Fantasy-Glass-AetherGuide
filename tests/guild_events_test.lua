-- Guild leveling events (GuildEvents.lua).
-- Run from the repo root: lua5.1 tests/guild_events_test.lua
local now, server = 1000, 1700000000
function GetTime() return now end
function GetServerTime() return server end
function time() return server end
function IsInGuild() return true end
function GetGuildInfo() return "Sky Riders" end
function GetRealmName() return "Forever" end
function Ambiguate(name) return (name:gsub("%-Forever$", "")) end
local myRank = 1
local function roster() return {
    { "Me-Forever", "", myRank, 10, "", "", "", "", true, 0, "WARRIOR" },
    { "Anna-Forever", "", 0, 12, "", "", "", "", true, 0, "MAGE" },
    { "Bo-Forever", "", 4, 11, "", "", "", "", true, 0, "ROGUE" },
} end
function GetNumGuildMembers() return 3 end
function GetGuildRosterInfo(i) return unpack(roster()[i]) end
function UnitName() return "Me" end
local sent = {}
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { text = text, channel = channel } end }

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Social.lua", "GuildEvents.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Ev, Social, Comms = Engine.GuildEvents, Engine.Social, Engine.Comms
print("AetherGuide guild leveling events")
local function from(sender, text) fire("CHAT_MSG_ADDON", "AetherGuide", text, "GUILD", sender .. "-Forever") end
local function last(kind) for i = #sent, 1, -1 do if sent[i].text:find("^" .. kind .. ":") then return sent[i].text end end end

test("checkpoints", function()
    local c = Ev.ParseCheckpoints("25, 10,15 15 70 1", 20)
    eq(table.concat(c, ","), "10,15", "sorted, in range, below the target")
    eq(table.concat(Ev.DefaultCheckpoints(20), ","), "5,10,15,20", "every five")
    eq(table.concat(Ev.DefaultCheckpoints(7), ","), "5,7", "short race")
end)

test("events survive the trip", function()
    local e = { id = "abc", name = "Friday dash", from = 10, to = 20, target = 20, checkpoints = { 10, 20 }, rules = "No dungeons", by = "Anna" }
    local back = Ev.Decode(Social.Split(Ev.Encode(e)))
    eq(back.name, "Friday dash", "name"); eq(back.rules, "No dungeons", "rules"); eq(back.checkpoints[2], 20, "checkpoints")
    e.to = 5
    eq(Ev.Decode(Social.Split(Ev.Encode(e))), nil, "ends before it starts")
end)

test("scoreboard: furthest checkpoint, then first there", function()
    local e = { checkpoints = { 5, 10 }, target = 10 }
    local rows = Ev.Score(e, { A = { level = 9, at = { [5] = 50 } }, B = { level = 7, at = { [5] = 40 } }, C = { level = 10, at = { [5] = 60, [10] = 90 } }, D = { level = 3, at = {} } })
    eq(rows[1].name, "C", "finished"); eq(rows[1].done, true, "done"); eq(rows[2].name, "B", "first to 5"); eq(rows[4].name, "D", "nothing yet")
end)

test("only officers can start an event, and guildmates hear it", function()
    myRank = 4; Social:ForgetRoster()
    Engine.slashCommands.gevent.fn("start 20 3 Friday dash")
    eq(Ev:Current(), nil, "not an officer")
    from("Bo", "GE:" .. Ev.Encode({ id = "x1", name = "Fake", from = server, to = server + 60, target = 20, checkpoints = { 20 } }))
    eq(Ev:Current(), nil, "a member's event is ignored")
    from("Anna", "GE:" .. Ev.Encode({ id = "x2", name = "Friday dash", from = server, to = server + 3600, target = 14, checkpoints = { 12, 14 }, by = "Anna" }))
    eq(Ev:Current().name, "Friday dash", "the officer's event")
end)

test("joining, levelling and the scoreboard", function()
    UnitLevel = function() return 10 end
    sent = {}; Comms:Reset()
    Engine.slashCommands.gevent.fn("join")
    assert(last("GEC"), "joined and told the guild")
    server = server + 600
    fire("PLAYER_LEVEL_UP", 12)
    assert(last("GEC"):find("12:" .. server, 1, true), last("GEC"))
    from("Bo", "GEC:1^x2^14^12:" .. (server - 100) .. ";14:" .. (server - 50))
    local items = Ev:Items()
    local all = {}
    for _, it in ipairs(items) do all[#all + 1] = it.text end
    local text = table.concat(all, "\n")
    assert(text:find("1. Bo, level 14", 1, true), text)
    assert(text:find("2. Me, level 12", 1, true), text)
end)

test("a level you had before joining doesn't count", function()
    local _, d = Ev:Current()
    eq(d.players.Me.at[12], server, "12 gained during the event")
    myRank = 1; Social:ForgetRoster()
    Engine.slashCommands.gevent.fn("start 20 2 Second race")
    eq(Ev:Current().target, 20, "new event"); eq(next(select(2, Ev:Current()).players), nil, "fresh scoreboard")
    UnitLevel = function() return 15 end
    Engine.slashCommands.gevent.fn("join")
    fire("PLAYER_LEVEL_UP", 16)
    local me = select(2, Ev:Current()).players.Me
    eq(me.at[5], nil, "5 was before"); eq(me.at[15], nil, "15 was before")
    Engine.slashCommands.gevent.fn("rules No dungeons, no boosts")
    eq(Ev:Current().rules, "No dungeons, no boosts", "rules set")
    Engine.slashCommands.gevent.fn("checkpoints 18")
    eq(table.concat(Ev:Current().checkpoints, ","), "18,20", "checkpoints and the finish")
    Engine.slashCommands.gevent.fn("stop")
    eq(Ev:Live(), false, "stopped")
    assert(pcall(Engine.slashCommands.gevent.fn, ""), "board")
end)

test("many requests in a minute get one answer", function()
    local Social = Engine.Social
    local runs = 0
    eq(Social.Answer("t:ge", function() runs = runs + 1 end, 60, 100), true, "first")
    eq(Social.Answer("t:ge", function() runs = runs + 1 end, 60, 130), false, "within a minute")
    eq(Social.Answer("t:ge", function() runs = runs + 1 end, 60, 161), true, "after a minute")
    eq(runs, 2, "answered twice")
    now = now + 1000; Engine.Comms:Reset()
    local before = #sent
    from("Zed", "GEQ:1")
    local one = #sent - before
    from("Yan", "GEQ:1"); from("Xi", "GEQ:1")
    eq(#sent - before, one, "three requests, one round of answers")
end)

H.done()
