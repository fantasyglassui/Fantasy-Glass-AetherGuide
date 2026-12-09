-- Guild race board (GuildRace.lua).
-- Run from the repo root: lua5.1 tests/guild_race_test.lua
local now = 1000
function GetTime() return now end
function time() return 5000000 end
function IsInGuild() return true end
function GetGuildInfo() return "Sky Riders" end
function GetRealmName() return "Forever" end
function Ambiguate(name) return (name:gsub("%-Forever$", "")) end
function GetNumGuildMembers() return 0 end
function UnitName() return "Me" end
local sent = {}
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { text = text, channel = channel } end }

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Splits.lua", "Social.lua", "GuildRace.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Race, Social, Comms = Engine.GuildRace, Engine.Social, Engine.Comms
print("AetherGuide guild race board")
local function from(sender, text, channel) fire("CHAT_MSG_ADDON", "AetherGuide", text, channel or "GUILD", sender .. "-Forever") end

test("split marks are the time to reach each tenth level", function()
    local levels = {}
    for lv = 1, 24 do levels[lv] = 100 end
    local r = Race.Times(levels, 24)
    eq(r.marks[10], 900, "levels 1-9"); eq(r.marks[20], 1900, "levels 1-19"); eq(r.marks[30], nil, "not there yet")
    eq(r.total, 2400, "total")
end)

test("times survive the trip", function()
    local back = Race.Decode(Race.Encode({ level = 24, total = 2400, partial = true, marks = { [10] = 900, [20] = 1900 } }))
    eq(back.level, 24, "level"); eq(back.total, 2400, "total"); eq(back.partial, true, "partial"); eq(back.marks[20], 1900, "mark")
    eq(Race.Decode("9^1"), nil, "newer format")
end)

test("fastest at the same level comes first, with the gap to you", function()
    local list = Race.Sort({ { name = "A", level = 20, total = 500, marks = {} }, { name = "B", level = 20, total = 300, marks = {} },
        { name = "C", level = 30, total = 900, marks = {} } })
    eq(list[1].name, "C", "highest level"); eq(list[2].name, "B", "then quickest")
    local mine = { name = "Me", level = 20, total = 0, marks = { [10] = 600 } }
    local line = Race.Line({ name = "Anna", level = 20, total = 3000, marks = { [10] = 900 } }, mine)
    assert(line:find("10 15m (+5m)", 1, true), line)
end)

test("guildmates' times from the guild only, and the board shows them", function()
    UnitLevel = function() return 24 end
    from("Anna", "GT:" .. Race.Encode({ level = 30, total = 9000, marks = { [10] = 1200, [20] = 4000, [30] = 9000 } }))
    from("Bo", "GT:" .. Race.Encode({ level = 60, total = 1, marks = {} }), "PARTY")
    local items = Race:Items()
    assert(items[1].text:find("Anna, level 30", 1, true), items[1].text)
    assert(items[2].text:find("Me, level 24", 1, true), items[2].text)
    eq(#items, 2, "no Bo: not from the guild")
end)

test("level up and the board send our times", function()
    sent = {}; Comms:Reset(); now = now + 100
    fire("PLAYER_LEVEL_UP", 25)
    assert(sent[1] and sent[1].text:find("^GT:1%^"), "sent on level up")
    sent = {}; Comms:Reset(); now = now + 100
    assert(pcall(Engine.slashCommands.grace.fn, ""), "/ag grace")
    eq(sent[1].text, "GTQ:1", "asks the guild")
end)

H.done()
