-- Shared guild routes (GuildRoutes.lua).
-- Run from the repo root: lua5.1 tests/guild_routes_test.lua
local now = 1000
function GetTime() return now end
function IsInGuild() return true end
function GetGuildInfo() return "Sky Riders" end
function GetRealmName() return "Forever" end
function Ambiguate(name) return (name:gsub("%-Forever$", "")) end
local myRank = 1
function GetNumGuildMembers() return 3 end
function GetGuildRosterInfo(i)
    return unpack(({ { "Me-Forever", "", myRank, 60 }, { "Anna-Forever", "", 0, 60 }, { "Bo-Forever", "", 4, 60 } })[i])
end
function UnitName() return "Me" end
local sent = {}
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { text = text, channel = channel } end }

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Social.lua", "StepNotes.lua", "GuildRoutes.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local GR, Social, Comms = Engine.GuildRoutes, Engine.Social, Engine.Comms
print("AetherGuide shared guild routes")
local function from(sender, text) fire("CHAT_MSG_ADDON", "AetherGuide", text, "GUILD", sender .. "-Forever") end

local guide = H.newGuide({ H.at("ACCEPT", { questId = 10 }), H.at("COMPLETE", { questId = 10 }), H.at("TURNIN", { questId = 10 }), H.at("ACCEPT", { questId = 11 }) })
Engine:SelectGuide(guide.id, 1)

test("an officer's step push is found by quest, then taken", function()
    from("Anna", "GW:1^" .. guide.id .. "^TURNIN:10^9^Test^Hand it in")
    assert(GR.offer, "offered"); eq(GR.offer.sender, "Anna", "from")
    Engine.slashCommands.gpush.fn("yes")
    eq(H.activeIdx(), 3, "went to the hand-in, not step 9")
    eq(GR.offer, nil, "offer used")
end)

test("pushes from members, other channels or unknown guides aren't offered", function()
    Engine:SelectGuide(guide.id, 1)
    from("Bo", "GW:1^" .. guide.id .. "^TURNIN:10^3^Test^x")
    eq(GR.offer, nil, "member")
    fire("CHAT_MSG_ADDON", "AetherGuide", "GW:1^" .. guide.id .. "^TURNIN:10^3^Test^x", "PARTY", "Anna-Forever")
    eq(GR.offer, nil, "not the guild channel")
    from("Anna", "GW:1^no_such_guide^#2^2^Paid guide^x")
    eq(GR.offer, nil, "we don't have it")
    AetherGuideDB.guildPushes = false
    from("Anna", "GW:1^" .. guide.id .. "^TURNIN:10^3^Test^x")
    eq(GR.offer, nil, "turned off")
    AetherGuideDB.guildPushes = true
end)

test("officers push the step they're on", function()
    Engine:SelectGuide(guide.id, 2)
    sent = {}; Comms:Reset()
    Engine.slashCommands.gpush.fn("step")
    assert(sent[1] and sent[1].text:find("^GW:1%^" .. guide.id .. "%^COMPLETE:10%^2%^"), sent[1] and sent[1].text)
    eq(sent[1].channel, "GUILD", "to the guild")
    myRank = 4; Social:ForgetRoster(); sent = {}
    Engine.slashCommands.gpush.fn("step")
    eq(#sent, 0, "members can't")
    myRank = 1; Social:ForgetRoster()
    sent = {}; Comms:Reset()
    Engine.slashCommands.gpush.fn("route")
    assert(sent[1] and sent[1].text:find("^GW:"), "not our own route: pushes the step")
end)

H.done()
