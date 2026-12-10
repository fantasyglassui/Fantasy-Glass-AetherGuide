-- Update check with friends and guild (VersionFriends.lua, Extras.lua).
-- Run from the repo root: lua5.1 tests/version_friends_test.lua
local H = dofile("tests/harness.lua")({ "Comms.lua", "Extras.lua", "VersionFriends.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local VF, Comms = Engine.VersionFriends, Engine.Comms
print("Version check with friends tests")

local sent = {}
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.SendAddonMessage = function(prefix, text, channel, target) sent[#sent + 1] = { text = text, channel = channel, target = target } end
local friends = { { name = "Ann", connected = true }, { name = "Bob", connected = false }, { name = "Cid", connected = true } }
C_FriendList = { GetNumFriends = function() return #friends end, GetFriendInfoByIndex = function(i) return friends[i] end }
local guild = true
IsInGuild = function() return guild end

test("online friends only", function()
    eq(table.concat(VF.OnlineFriends(), ","), "Ann,Cid", "online")
end)

test("version goes to the guild once and each online friend once", function()
    sent = {}
    Comms:Reset()
    eq(VF:Share(), 3, "guild and two friends")
    eq(sent[1].channel, "GUILD", "guild"); eq(sent[1].text, "V:" .. Engine.PRODUCT_VERSION, "only the version")
    eq(sent[2].channel, "WHISPER", "whisper"); eq(sent[2].target, "Ann", "friend")
    friends[2].connected = true
    eq(VF:Share(), 1, "only Bob, newly online")
end)

test("setting off: nothing sent", function()
    Engine:SetSetting("friendVersions", false)
    friends[#friends + 1] = { name = "Dee", connected = true }
    eq(VF:Share(), 0, "off")
    Engine:SetSetting("friendVersions", true)
end)

test("a friend's newer version is told once (Extras.lua)", function()
    local said = {}
    local oldPrint = print
    print = function(s) said[#said + 1] = tostring(s) end
    Comms:Receive(Comms.PREFIX, "V:99.0", "WHISPER", "Ann-Realm")
    Comms:Receive(Comms.PREFIX, "V:99.0", "GUILD", "Eve-Realm")
    print = oldPrint
    eq(#said, 1, "once"); assert(said[1]:find("Ann", 1, true), said[1])
end)

test("versions only from the group, guild or friends, and only a version number is shown", function()
    local said = {}
    local oldPrint = print
    print = function(s) said[#said + 1] = tostring(s) end
    Engine.Extras.toldAbout = nil
    Comms:Receive(Comms.PREFIX, "V:999.0", "WHISPER", "Stranger-Realm")
    local stranger = #said
    Comms:Receive(Comms.PREFIX, "V:999.0|TInterface\\x:900|t", "GUILD", "Eve-Realm")
    local junk = #said - stranger
    Comms:Receive(Comms.PREFIX, "V:999.0", "PARTY", "Fay-Realm")
    print = oldPrint
    eq(stranger, 0, "a stranger's whisper is ignored")
    eq(junk, 0, "not a version number")
    eq(#said, 1, "the group's is told")
    assert(said[1]:find("Fay", 1, true), said[1])
end)

H.done()
