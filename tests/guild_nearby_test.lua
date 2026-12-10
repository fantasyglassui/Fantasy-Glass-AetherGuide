-- Who's nearby on the route (GuildNearby.lua).
-- Run from the repo root: lua5.1 tests/guild_nearby_test.lua
local now = 1000
function GetTime() return now end
function time() return 5000000 end
function IsInGuild() return true end
function GetGuildInfo() return "Sky Riders" end
function GetRealmName() return "Forever" end
function GetRealZoneText() return "Elwynn Forest" end
function Ambiguate(name) return (name:gsub("%-Forever$", "")) end
local roster = {
    { "Me-Forever", "Officer", 1, 10, "Warrior", "Elwynn Forest", "", "", true, 0, "WARRIOR" },
    { "Anna-Forever", "Member", 2, 11, "Mage", "Elwynn Forest", "", "", true, 0, "MAGE" },
    { "Bo-Forever", "Member", 3, 12, "Rogue", "Westfall", "", "", true, 0, "ROGUE" },
    { "Cy-Forever", "Member", 3, 12, "Rogue", "Elwynn Forest", "", "", false, 0, "ROGUE" },
}
function GetNumGuildMembers() return #roster end
function GetGuildRosterInfo(i) return unpack(roster[i]) end
function UnitName() return "Me" end
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() end }

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Social.lua", "GuildBoard.lua", "GuildNearby.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local GN, Board = Engine.GuildNearby, Engine.GuildBoard
print("AetherGuide guildmates on your route")
local function from(sender, text) fire("CHAT_MSG_ADDON", "AetherGuide", text, "GUILD", sender .. "-Forever") end

test("counting: online, same guide, not me, not too old", function()
    local roster = { Anna = { online = true, zone = "Z" }, Bo = { online = true, zone = "Y" }, Cy = { online = false, zone = "Z" },
        Me = { online = true, zone = "Z" }, Di = { online = true, zone = "Z" } }
    local cards = { Anna = { guide = "G", at = 100 }, Bo = { guide = "G", at = 100 }, Cy = { guide = "G", at = 100 },
        Me = { guide = "G", at = 100 }, Di = { guide = "Other", at = 100 }, Ed = { guide = "G", at = 100 } }
    local on, here = GN.Count(roster, cards, "G", "Z", "Me", 200)
    eq(table.concat(on, ","), "Anna,Bo", "online on the route")
    eq(table.concat(here, ","), "Anna", "in my zone")
    on = GN.Count(roster, cards, "G", "Z", "Me", 100 + GN.MAX_AGE + 1)
    eq(#on, 0, "old cards don't count")
end)

test("the line", function()
    eq(GN.Line({}, {}), nil, "nobody")
    assert(GN.Line({ "Anna" }, {}):find("1 guildmate online on this route", 1, true), "one")
    local line = GN.Line({ "A", "B", "C", "D", "E" }, { "A", "B", "C", "D" })
    assert(line:find("5 guildmates online on this route, in your zone: A, B, C, ...", 1, true), line)
end)

test("a note line from the guild board's cards", function()
    local guide = H.newGuide({ H.at("ACCEPT", { questId = 1 }) })
    Engine:SelectGuide(guide.id, 1)
    local card = Board.Encode({ level = 11, class = "MAGE", guide = guide.title })
    from("Anna", "GB:" .. card)
    from("Bo", "GB:" .. card)
    from("Cy", "GB:" .. card)
    local line = GN:Current()
    assert(line and line:find("2 guildmates online on this route, in your zone: Anna", 1, true), tostring(line))
    local found
    for _, l in ipairs(Engine:GetNoteLines(guide.steps[1], guide, 1)) do if l == line then found = true end end
    assert(found, "under the step")
    Engine:SetSetting("guildNearby", false)
    eq(GN:Current(), nil, "off")
    Engine:SetSetting("guildNearby", true)
end)

H.done()
