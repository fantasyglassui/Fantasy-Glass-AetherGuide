-- Share a step (ShareStep.lua) and the group buttons (GroupBar.lua).
-- Run from the repo root: lua5.1 tests/share_step_test.lua
local now = 1000
function GetTime() return now end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
local grouped = true
function IsInGroup(cat) if cat == 2 then return false end return grouped end
local party = { "Anna", "Bo" }
function GetNumSubgroupMembers() return grouped and #party or 0 end
function UnitExists() return true end
function UnitName(unit)
    if unit == "player" then return "Me" end
    local i = tonumber((unit or ""):match("^party(%d)$"))
    return i and party[i] or nil
end
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel, target)
        sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = target }
    end,
}
local printed = {}
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Party.lua", "Social.lua", "GuildRoutes.lua", "GroupBar.lua", "ShareStep.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Comms, Party, SS, GB = Engine.Comms, Engine.Party, Engine.ShareStep, Engine.GroupBar
realPrint("AetherGuide share a step")

local function reset()
    sent, printed = {}, {}
    Comms:Reset()
    Party:Clear()
    now = now + 100
end
local function from(sender, text, channel)
    fire("CHAT_MSG_ADDON", "AetherGuide", text, channel or "PARTY", sender .. "-Realm")
end
local function quiet(fn)
    print = function(s) printed[#printed + 1] = tostring(s) end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
end

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 10, note = "Take it" }),
    H.at("COMPLETE", { questId = 10, note = "Do it" }),
    H.at("TURNIN", { questId = 10, note = "Hand it in" }),
})
Engine:SelectGuide(guide.id, 2)

test("the send button shows only when a group member uses AetherGuide", function()
    reset()
    eq(SS:CanSend(), false, "nobody answered yet")
    from("Anna", "S:1^" .. guide.id .. "^1^3^ACCEPT^10^10^Take it")
    eq(SS:CanSend(), true, "Anna uses it")
    local ids = {}
    for _, d in ipairs(GB:Visible()) do ids[#ids + 1] = d.id end
    eq(table.concat(ids, ","), "sendStep", "on the bar")
    Engine:SetSetting("groupBar", false)
    eq(#GB:Visible(), 0, "bar off")
    Engine:SetSetting("groupBar", true)
    grouped = false
    eq(SS:CanSend(), false, "not grouped")
    grouped = true
end)

test("a click sends the step to the group; a name sends it to one member", function()
    reset()
    local ok, msg = SS:Send()
    assert(ok, msg)
    eq(#sent, 1, "one message")
    eq(sent[1].channel, "PARTY", "group channel")
    assert(sent[1].text:find("^SP:1%^" .. guide.id .. "%^"), sent[1].text)
    assert(sent[1].text:find("%^2%^Test", 1), sent[1].text)
    ok = SS:Send()
    eq(ok, false, "too soon")
    now = now + 10
    ok, msg = SS:Send("anna")
    assert(ok, msg)
    eq(sent[2].channel, "WHISPER", "whisper")
    eq(sent[2].target, "Anna", "to Anna")
    now = now + 10
    ok, msg = SS:Send("Zed")
    eq(ok, false, "not in the group")
end)

test("a step from a group member is offered; strangers and turned-off are ignored", function()
    reset()
    Engine:SelectGuide(guide.id, 1)
    local payload = "SP:1^" .. guide.id .. "^TURNIN:10^3^Test^Hand it in"
    quiet(function() from("Zed", payload, "WHISPER") end)
    eq(SS.offer, nil, "stranger ignored")
    Engine:SetSetting("groupStepOffers", false)
    quiet(function() from("Anna", payload) end)
    eq(SS.offer, nil, "turned off")
    Engine:SetSetting("groupStepOffers", true)
    quiet(function() from("Anna", payload) end)
    assert(SS.offer and SS.offer.sender == "Anna", "offered")
    quiet(function() SS:Accept() end)
    eq(H.activeIdx(), 3, "went there")
end)

test("a step of a guide we don't have says so", function()
    reset()
    quiet(function() from("Anna", "SP:1^nope^#4^4^Other guide^x") end)
    eq(SS.offer, nil, "no offer")
    assert(printed[1] and printed[1]:find("Other guide", 1, true), "told")
end)

test("the bar draws its buttons above the tracker", function()
    local UI = dofile("tests/uistub.lua")
    UI.install()
    CreateFrame("Frame", "AetherGuideTrackerFrame", UIParent)
    reset()
    from("Anna", "S:1^" .. guide.id .. "^1^3^ACCEPT^10^10^Take it")
    local list = GB:Refresh()
    eq(#list, 1, "one button")
    local bar = GB:Frame()
    assert(bar and bar:IsShown(), "shown")
    eq(bar.points[1][2], AetherGuideTrackerFrame, "above the tracker")
    grouped = false
    Party:Clear()
    GB:Refresh()
    eq(bar:IsShown(), false, "hidden when nothing fits")
    grouped = true
end)

test("/ag sendstep runs", function()
    quiet(function() assert(pcall(Engine.slashCommands.sendstep.fn, "")) end)
end)

test("a sent step can't carry escape codes, and one member can't flood offers", function()
    reset()
    Engine:SelectGuide(guide.id, 1)
    quiet(function() from("Anna", "SP:1^" .. guide.id .. "^TURNIN:10^3^Test^|TInterface\\Icons\\x:4000|t big") end)
    assert(SS.offer, "offered")
    local shown = SS.lastText or ""
    for _, line in ipairs(printed) do shown = shown .. line end
    eq(shown:find("|T", 1, true), nil, "no texture code shown")
    SS.offer = nil
    quiet(function() from("Anna", "SP:1^" .. guide.id .. "^TURNIN:10^3^Test^again") end)
    eq(SS.offer, nil, "a second offer within a few seconds is dropped")
    now = now + SS.GAP + 1
    quiet(function() from("Anna", "SP:1^" .. guide.id .. "^TURNIN:10^3^Test^again") end)
    assert(SS.offer, "offered again later")
end)

test("a status from the group is cleaned before it's shown", function()
    reset()
    from("Anna", "S:1^" .. guide.id .. "^1^3^ACCEPT^10^10^|Hitem:1|h[Free gold]|h")
    local m = Party.members.Anna
    assert(m, "heard")
    eq(m.headline:find("|", 1, true), nil, "no escape codes kept")
end)

test("a message with no sender, or a secret one, is dropped", function()
    reset()
    local secret = setmetatable({}, {})
    _G.issecretvalue = function(v) return v == secret end
    fire("CHAT_MSG_ADDON", "AetherGuide", "S:1^" .. guide.id .. "^1^3^ACCEPT^10^10^x", "PARTY", secret)
    fire("CHAT_MSG_ADDON", "AetherGuide", "S:1^" .. guide.id .. "^1^3^ACCEPT^10^10^x", "PARTY", nil)
    _G.issecretvalue = nil
    eq(next(Party.members), nil, "nobody heard")
end)

H.done()
