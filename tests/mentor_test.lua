-- Mentor mode (Mentor.lua).
-- Run from the repo root: lua5.1 tests/mentor_test.lua
local now = 1000
function GetTime() return now end
function IsInGroup() return false end
function GetNumSubgroupMembers() return 0 end
function UnitName(unit) if unit == "player" then return "Me" end end
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end
local friends = { Anna = true }
C_FriendList = { GetFriendInfo = function(n) return friends[n] and { name = n } or nil end }
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel, target) sent[#sent + 1] = { text = text, channel = channel, target = target } end,
}
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Party.lua", "Mentor.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local M, Comms = Engine.Mentor, Engine.Comms
realPrint("AetherGuide mentor mode")
local function from(sender, text, channel) fire("CHAT_MSG_ADDON", "AetherGuide", text, channel or "WHISPER", sender .. "-Realm") end
local function quiet(fn) print = function() end; local ok, e = pcall(fn); print = realPrint; assert(ok, e) end

local guide = H.newGuide({ H.at("ACCEPT", { questId = 1, note = "Take it" }), H.at("COMPLETE", { questId = 1, note = "Do it" }) })
Engine:SelectGuide(guide.id, 1)

test("nothing is sent until you pick a mentor; then only to them", function()
    Comms:Reset(); sent = {}
    Engine:FireEvent("STEP_CHANGED", guide, guide.steps[1], 1)
    eq(#sent, 0, "nobody picked")
    quiet(function() Engine.slashCommands.mentor.fn("bo") end)
    eq(#sent, 1, "one message")
    eq(sent[1].channel, "WHISPER", "whisper")
    eq(sent[1].target, "Bo", "to Bo only")
    assert(sent[1].text:find("^MS:1%^" .. guide.id), sent[1].text)
    quiet(function() Engine.slashCommands.mentor.fn("off") end)
    eq(M.target, nil, "stopped")
    assert(sent[2].text:find("^MS:1%^%^"), "told them it stopped")
    sent = {}
    Engine:FireEvent("STEP_CHANGED", guide, guide.steps[2], 2)
    eq(#sent, 0, "nothing after stopping")
end)

test("a friend's step shows under ours; strangers' don't", function()
    from("Anna", "MS:1^" .. guide.id .. "^2^2^COMPLETE^1^14^Do it")
    from("Zed", "MS:1^" .. guide.id .. "^2^2^COMPLETE^1^14^Do it")
    from("Anna", "MS:1^x^1^1^ACCEPT^1^14^y", "PARTY")
    local lines = M:Lines()
    assert(lines and lines:find("Anna (14)", 1, true), tostring(lines))
    assert(not lines:find("Zed", 1, true), "stranger ignored")
    assert(lines:find("step 2 of 2", 1, true), lines)
    Engine:SetSetting("mentorSteps", false)
    eq(M:Lines(), nil, "off")
    Engine:SetSetting("mentorSteps", true)
    from("Anna", "MS:1^^0^0^^0^0^")
    eq(M:Lines(), nil, "they stopped sharing")
end)

test("only our mentor can ask for our step", function()
    Comms:Reset(); sent = {}
    quiet(function() M:Start("Bo") end)
    sent = {}
    from("Zed", "MQ:")
    eq(#sent, 0, "ignored")
    from("Bo", "MQ:")
    eq(#sent, 1, "answered")
    M:Stop()
end)

H.done()
