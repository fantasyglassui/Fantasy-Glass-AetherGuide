-- Shared guild parts (Social.lua) and the guild progress board (GuildBoard.lua).
-- Run from the repo root: lua5.1 tests/guild_board_test.lua
local now = 1000
function GetTime() return now end
function time() return 5000000 end
function IsInGuild() return true end
function GetGuildInfo() return "Sky Riders" end
function GetRealmName() return "Forever" end
function Ambiguate(name) return (name:gsub("%-Forever$", "")) end
local roster = {
    { "Me-Forever", "Officer", 1, 20, "Warrior", "Elwynn", "", "", true, 0, "WARRIOR" },
    { "Anna-Forever", "Guild Master", 0, 42, "Mage", "Duskwood", "", "", true, 0, "MAGE" },
    { "Bo-Forever", "Member", 3, 60, "Rogue", "", "", "", false, 0, "ROGUE" },
}
function GetNumGuildMembers() return #roster end
function GetGuildRosterInfo(i) return unpack(roster[i]) end
function UnitName() return "Me" end
local sent = {}
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { text = text, channel = channel } end }

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Social.lua", "GuildBoard.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Social, Board, Comms = Engine.Social, Engine.GuildBoard, Engine.Comms
print("AetherGuide guild board")
local function from(sender, text, channel) fire("CHAT_MSG_ADDON", "AetherGuide", text, channel or "GUILD", sender .. "-Forever") end

test("cleaning what players type", function()
    eq(Social.Clean("  hi |cffff0000red|r ^ there\nnow  ", 100), "hi cffff0000red r there now", "no codes, separators or breaks")
    eq(Social.Clean("abcdef", 3), "abc", "cut")
    local f = Social.Split(Social.Join({ "a^b", 2, nil, "c" }))
    eq(#f, 4, "four fields"); eq(f[1], "a b", "separator removed"); eq(f[3], "", "empty")
    eq(Social.Duration(3900), "1h 05m", "hours"); eq(Social.Duration(125), "2m", "minutes")
end)

test("officers are the top two ranks unless the guild says otherwise", function()
    eq(Social:IsOfficer("Anna"), true, "guild master"); eq(Social:IsOfficer(), true, "me, rank 1")
    eq(Social:IsOfficer("Bo"), false, "member"); eq(Social:IsOfficer("Stranger"), false, "not in the guild")
    AetherGuideDB.guildOfficerRanks = 4
    eq(Social:IsOfficer("Bo"), true, "four ranks count")
    AetherGuideDB.guildOfficerRanks = nil
end)

test("cards survive the trip and fit in one message", function()
    local c = { level = 42, class = "MAGE", guide = "Duskwood 30-35", pct = 40,
        professions = { { name = "Tailoring", rank = 225 }, { name = "First Aid", rank = 150 } },
        attunements = { ["Molten Core attunement"] = true, ["Onyxia's Lair attunement"] = false } }
    local back = Board.Decode(Board.Encode(c))
    eq(back.level, 42, "level"); eq(back.guide, "Duskwood 30-35", "guide"); eq(back.pct, 40, "pct")
    eq(back.professions[1].name, "Tailoring", "profession"); eq(back.professions[2].rank, 150, "rank")
    eq(back.attunements["Molten Core"], true, "done attunement"); eq(back.attunements["Onyxia's Lair"], nil, "only finished ones")
    local big = { level = 60, class = "MAGE", guide = string.rep("x", 80), professions = {}, attunements = {} }
    for i = 1, 12 do big.professions[i] = { name = "Profession" .. i, rank = 300 } end
    for i = 1, 12 do big.attunements["Some very long raid name " .. i] = true end
    assert(#Board.Encode(big) <= Board.MAX, "fits")
    eq(Board.Decode("2^x"), nil, "newer format ignored")
end)

test("the board lists the whole roster, guildmates with cards in full", function()
    from("Anna", "GB:" .. Board.Encode({ level = 43, class = "MAGE", guide = "Duskwood", pct = 50, professions = { { name = "Tailoring", rank = 225 } } }))
    eq(Social:Store("board").Anna ~= nil, true, "stored")
    from("Bo", "GB:" .. Board.Encode({ level = 60 }), "WHISPER")
    eq(Social:Store("board").Bo, nil, "whispers ignored")
    local items = Board:Items()
    eq(#items, 3, "three members")
    assert(items[1].text:find("Bo  60", 1, true) and items[1].text:find("no AetherGuide", 1, true), items[1].text)
    assert(items[2].text:find("Anna  43", 1, true) and items[2].text:find("Tailoring 225", 1, true), items[2].text)
    assert(items[3].text:find("^Me"), "me last")
end)

test("asking the guild sends a request and our card, not too often", function()
    sent = {}; Comms:Reset(); now = now + 100
    eq(Board:Ask(), true, "asked")
    eq(sent[1].text, "GBQ:1", "request"); assert(sent[2].text:find("^GB:1%^"), "our card"); eq(sent[2].channel, "GUILD", "to the guild")
    eq(Board:Ask(), false, "not again so soon")
    now = now + 100
    sent = {}; from("Anna", "GBQ:1")
    assert(sent[1] and sent[1].text:find("^GB:"), "we answer a request")
end)

test("/ag gboard runs, and ranks can be set", function()
    assert(pcall(Engine.slashCommands.gboard.fn, ""), "board")
    Engine.slashCommands.gboard.fn("ranks 3"); eq(AetherGuideDB.guildOfficerRanks, 3, "ranks")
    AetherGuideDB.guildOfficerRanks = nil
    AetherGuideDB.guildBoard = false
    sent = {}; Comms:Reset(); now = now + 100
    eq(Board:SendCard(true), false, "off: nothing sent"); eq(#sent, 0, "nothing")
    AetherGuideDB.guildBoard = true
end)

H.done()
