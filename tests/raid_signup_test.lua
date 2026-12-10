-- Raid sign-up helper (RaidSignup.lua).
-- Run from the repo root: lua5.1 tests/raid_signup_test.lua
local now, server = 1000, 1700000000
function GetTime() return now end
function GetServerTime() return server end
function time() return server end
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

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Social.lua", "RaidSignup.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local SU, Social, Comms = Engine.RaidSignup, Engine.Social, Engine.Comms
print("AetherGuide raid sign-ups")
local function from(sender, text) fire("CHAT_MSG_ADDON", "AetherGuide", text, "GUILD", sender .. "-Forever") end
local function last(kind) for i = #sent, 1, -1 do if sent[i].text:find("^" .. kind .. ":") then return sent[i].text end end end
local function board() local t = {}; for _, it in ipairs(SU:Items()) do t[#t + 1] = it.text end; return table.concat(t, "\n") end

test("answers and roles in any order", function()
    local a, r, n = SU.ParseAnswer("Healer YES 2")
    eq(a, "yes", "answer"); eq(r, "healer", "role"); eq(n, 2, "raid")
    eq((SU.ParseAnswer("hello")), nil, "not an answer")
    local c = SU.Count({ A = { answer = "yes", role = "tank" }, B = { answer = "yes", role = "dps" }, C = { answer = "maybe", role = "healer" } })
    eq(c.tank, 1, "tank"); eq(c.healer, 0, "maybes don't count for roles"); eq(c.maybe, 1, "maybe")
end)

test("only officers' raids are taken", function()
    from("Bo", "GU:1^r1^Fake raid^Bo^" .. server .. "^0")
    eq(#SU:Raids(), 0, "member ignored")
    from("Anna", "GU:1^r2^Molten Core, Friday 8pm^Anna^" .. server .. "^0")
    eq(#SU:Raids(), 1, "officer's raid"); eq(SU:Raids()[1].title, "Molten Core, Friday 8pm", "title")
end)

test("signing up counts roles, and the role is remembered", function()
    sent = {}; Comms:Reset()
    Engine.slashCommands.signup.fn("yes tank")
    assert(last("GUR"):find("^GUR:1%^r2%^yes%^tank"), last("GUR"))
    eq(AetherGuideCharDB.raidRole, "tank", "remembered")
    from("Bo", "GUR:1^r2^yes^healer^PRIEST")
    from("Anna", "GUR:1^r2^maybe^dps^MAGE")
    local text = board()
    assert(text:find("1 tanks, 1 healers, 0 dps (2 yes, 1 maybe, 0 no)", 1, true), text)
    assert(text:find("Bo (healer)", 1, true), text)
    Engine.slashCommands.signup.fn("no")
    eq(SU:Raids()[1].signups.Me.role, "tank", "role kept")
end)

test("officers post and close raids", function()
    myRank = 4; Social:ForgetRoster()
    Engine.slashCommands.signup.fn("new Onyxia, Sunday")
    eq(#SU:Raids(), 1, "not an officer")
    myRank = 1; Social:ForgetRoster(); server = server + 10
    sent = {}; Comms:Reset()
    Engine.slashCommands.signup.fn("new Onyxia, Sunday")
    eq(#SU:Raids(), 2, "posted"); assert(last("GU"):find("Onyxia, Sunday", 1, true), "sent")
    Engine.slashCommands.signup.fn("close 2")
    eq(SU:Raids()[2].closed, true, "closed")
    from("Bo", "GUR:1^" .. SU:Raids()[2].id .. "^yes^dps^ROGUE")
    eq(SU:Raids()[2].signups.Bo, nil, "closed raids take no answers")
    assert(pcall(Engine.slashCommands.signup.fn, ""), "board")
end)

test("many requests in a minute get one answer", function()
    local Social = Engine.Social
    local runs = 0
    eq(Social.Answer("t:gu", function() runs = runs + 1 end, 60, 100), true, "first")
    eq(Social.Answer("t:gu", function() runs = runs + 1 end, 60, 130), false, "within a minute")
    eq(Social.Answer("t:gu", function() runs = runs + 1 end, 60, 161), true, "after a minute")
    eq(runs, 2, "answered twice")
    now = now + 1000; Engine.Comms:Reset()
    local before = #sent
    from("Zed", "GUQ:1")
    local one = #sent - before
    from("Yan", "GUQ:1"); from("Xi", "GUQ:1")
    eq(#sent - before, one, "three requests, one round of answers")
end)

H.done()
