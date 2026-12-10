-- A group quest coming up (GroupFinder.lua, 4.5).
-- Run from the repo root: lua5.1 tests/group_ahead_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "GroupFinder.lua" })
-- Off by default (on by itself for Hardcore characters for the safety ones); these tests turn it on.
AetherGuideDB = AetherGuideDB or {}; AetherGuideDB.groupQuestAhead = true
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local GF = Engine.GroupFinder
print("Group quest coming up")

local printed = {}
local realPrint = print
print = function(s) printed[#printed + 1] = tostring(s) end
GetNumGroupMembers = function() return 0 end
GetRealZoneText = function() return "Elwynn Forest" end

local g = H.newGuide({
    at("ACCEPT", { questId = 1 }),
    at("ACCEPT", { questId = 2 }),
    at("COMPLETE", { questId = 3, group = 3, questTitle = "Hogger" }),
    at("TURNIN", { questId = 3 }),
})

test("the next group step is found, done ones and far ones aren't", function()
    H.onQuest[3] = true
    local s, i = GF:Upcoming(g, 1)
    eq(i, 3, "found")
    eq(GF:Upcoming(g, 3), nil, "none after it")
    local old = GF.AHEAD
    GF.AHEAD = 1
    eq(GF:Upcoming(g, 1), nil, "too far ahead")
    GF.AHEAD = old
end)

test("one line in chat per group step, with the message to paste", function()
    printed = {}
    Engine:SelectGuide(g.id, 1)
    eq(#printed >= 1, true, "told")
    local line = printed[#printed]
    assert(line:find("group quest is coming up") and line:find("LFM Hogger %(Elwynn Forest%), need 2, level 10"), line)
    local n = #printed
    Engine:FireEvent("STEP_CHANGED", g, g.steps[1], 1)
    eq(#printed, n, "only once")
end)

test("/ag lfg uses the coming group step; setting off says nothing", function()
    local opened
    ChatFrame_OpenChat = function(t) opened = t end
    Engine.slashCommands.lfg.fn("")
    eq(opened, "LFM Hogger (Elwynn Forest), need 2, level 10", "chat box")
    GF.told = {}
    Engine:SetSetting("groupQuestAhead", false)
    eq(GF:TellAhead(), nil, "off")
    Engine:SetSetting("groupQuestAhead", true)
end)

print = realPrint
H.done()
