-- Leveling together (Party.lua) and the add-on message queue (Comms.lua).
-- Run from the repo root: lua5.1 tests/party_test.lua

-- A group of three: us ("Me"), Anna (uses AetherGuide) and Bo (doesn't).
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
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel, target)
        sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = target }
    end,
}

local H = dofile("tests/harness.lua")({ "Comms.lua", "Party.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Comms, Party = Engine.Comms, Engine.Party
print("AetherGuide leveling together tests")

local function reset()
    sent = {}
    Comms:Reset()
    Party:Clear()
    now = now + 100
end
local function from(sender, text, channel)
    fire("CHAT_MSG_ADDON", "AetherGuide", text, channel or "PARTY", sender .. "-Realm")
end
-- Pretend the senders are on our realm (Ambiguate strips the realm).
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end

local guide = H.newGuide({
    H.at("ACCEPT", { questId = 10, note = "Take the first quest" }),
    H.at("COMPLETE", { questId = 10, note = "Do it" }),
    H.at("TURNIN", { questId = 10, note = "Hand it in" }),
    H.at("ACCEPT", { questId = 11, note = "Next one" }),
})
Engine:SelectGuide(guide.id, 1)

test("our step goes to the group", function()
    reset()
    assert(Party:SendStatus(), "sent")
    eq(#sent, 1, "one message")
    eq(sent[1].prefix, "AetherGuide", "prefix")
    eq(sent[1].channel, "PARTY", "channel")
    local f = {}
    for field in (sent[1].text:match("^S:(.*)$") .. "^"):gmatch("([^%^]*)%^") do f[#f + 1] = field end
    eq(f[1], "1", "version")
    eq(f[2], guide.id, "guide")
    eq(f[3], "1", "step")
    eq(f[4], "4", "count")
    eq(f[5], "ACCEPT", "action")
    eq(f[6], "10", "quest")
end)

test("nothing is sent when not in a group or when turned off", function()
    reset()
    grouped = false
    assert(not Party:SendStatus(), "not grouped")
    grouped = true
    Engine:SetSetting("partySteps", false)
    assert(not Party:SendStatus(), "off")
    eq(#sent, 0, "nothing sent")
    Engine:SetSetting("partySteps", true)
end)

test("a group member's step shows under ours", function()
    reset()
    from("Anna", "S:1^" .. guide.id .. "^3^4^TURNIN^10^12^Hand it in")
    local lines = Party:NoteLines()
    assert(lines and lines:find("Anna", 1, true), "Anna listed")
    assert(lines:find("2 steps ahead", 1, true), "relation: " .. tostring(lines))
    eq(select(1, Engine:GetNoteLines(guide.steps[1], guide, 1))[1], lines, "as a tracker note line")
end)

test("a member on another route shows their headline and step number", function()
    reset()
    from("Anna", "S:1^other_route^7^50^COMPLETE^99^14^The Defias")
    local lines = Party:NoteLines()
    assert(lines:find("Do: The Defias", 1, true), lines)
    assert(lines:find("step 7 of 50", 1, true), lines)
end)

test("our own messages, unknown formats and empty routes are handled", function()
    reset()
    from("Me", "S:1^" .. guide.id .. "^1^4^ACCEPT^10^10^x")
    eq(Party:NoteLines(), nil, "own message ignored")
    from("Anna", "S:2^whatever")
    eq(Party:NoteLines(), nil, "newer format ignored")
    from("Anna", "S:1^" .. guide.id .. "^1^4^ACCEPT^10^10^x")
    assert(Party:NoteLines(), "listed")
    from("Anna", "S:1^^0^0^^0^0^")
    eq(Party:NoteLines(), nil, "no route: removed")
end)

test("members who leave are forgotten", function()
    reset()
    from("Anna", "S:1^" .. guide.id .. "^1^4^ACCEPT^10^10^x")
    party = { "Bo" }
    eq(Party:NoteLines(), nil, "Anna left")
    party = { "Anna", "Bo" }
end)

test("a hello gets our step back", function()
    reset()
    from("Anna", "H:")
    eq(#sent, 1, "answered")
    assert(sent[1].text:match("^S:1%^"), "with our status")
end)

test("asked about a quest, we answer", function()
    reset()
    H.onQuest[10] = true
    from("Anna", "Q:10")
    eq(sent[1].text, "A:10^1", "in our log")
    H.onQuest[10] = nil
    H.completedQuests[12] = true
    from("Anna", "Q:12")
    eq(sent[2].text, "A:12^2", "done")
    from("Anna", "Q:13")
    eq(sent[3].text, "A:13^0", "don't have it")
    H.completedQuests[12] = nil
end)

test("offer to share our quest with a member who doesn't have it", function()
    reset()
    Engine:SelectGuide(guide.id, 2) -- COMPLETE quest 10
    H.onQuest[10] = true
    from("Anna", "S:1^" .. guide.id .. "^1^4^ACCEPT^10^10^x")
    local qid, missing = Party:ShareCandidate()
    eq(qid, nil, "waits for Anna's answer")
    local asked = 0
    for _, m in ipairs(sent) do if m.text == "Q:10" then asked = asked + 1 end end
    eq(asked, 1, "asked the group once")
    from("Anna", "A:10^0")
    qid, missing = Party:ShareCandidate()
    eq(qid, 10, "quest")
    eq(#missing, 1, "one missing")
    eq(missing[1], "Anna", "Anna")
    eq(Party:NudgeText(qid, missing), "Anna doesn't have Quest #10 yet.", "text")
    from("Anna", "A:10^1")
    eq(Party:ShareCandidate(), nil, "Anna took it")
end)

test("members without AetherGuide are checked with the game when it can", function()
    reset()
    Engine:SelectGuide(guide.id, 2)
    H.onQuest[10] = true
    C_QuestLog.IsUnitOnQuest = function(unit, q) return unit == "party1" end
    local qid, missing = Party:ShareCandidate()
    eq(qid, 10, "quest")
    eq(missing[1], "Bo", "Bo doesn't have it")
    eq(#missing, 1, "Anna does")
    C_QuestLog.IsUnitOnQuest = function() return false end
    qid, missing = Party:ShareCandidate()
    eq(Party:NudgeText(qid, missing), "Anna and Bo don't have Quest #10 yet.", "two names")
    C_QuestLog.IsUnitOnQuest = nil
end)

test("no offer for quests that can't be shared, after Not now, or for accept steps", function()
    reset()
    Engine:SelectGuide(guide.id, 2)
    H.onQuest[10] = true
    C_QuestLog.IsUnitOnQuest = function() return false end
    C_QuestLog.IsPushableQuest = function() return false end
    eq(Party:ShareCandidate(), nil, "not shareable")
    C_QuestLog.IsPushableQuest = function() return true end
    assert(Party:ShareCandidate(), "shareable")
    Engine:SetSetting("partyQuestShare", false)
    eq(Party:ShareCandidate(), nil, "setting off")
    Engine:SetSetting("partyQuestShare", true)
    Engine:SelectGuide(guide.id, 1)
    eq(Party:ShareCandidate(), nil, "accept step")
    Engine:SelectGuide(guide.id, 2)
    Party:Dismiss(10)
    eq(Party:ShareCandidate(), nil, "dismissed")
    C_QuestLog.IsUnitOnQuest, C_QuestLog.IsPushableQuest = nil, nil
end)

test("sharing selects the quest and pushes it (only when clicked)", function()
    reset()
    local selected, pushed
    C_QuestLog.SetSelectedQuest = function(q) selected = q end
    C_QuestLog.GetLogIndexForQuestID = function() return 4 end
    QuestLogPushQuest = function() pushed = true end
    assert(Party:ShareQuest(11), "shared")
    eq(selected, 11, "selected")
    eq(pushed, true, "pushed")
    QuestLogPushQuest, C_QuestLog.SetSelectedQuest, C_QuestLog.GetLogIndexForQuestID = nil, nil, nil
end)

test("the send queue keeps under the limit and catches up", function()
    reset()
    for i = 1, 10 do Comms:Send("T", tostring(i), "PARTY") end
    eq(#sent, Comms.BURST, "burst")
    eq(Comms:QueueLength(), 10 - Comms.BURST, "waiting")
    now = now + 2
    Comms:Pump()
    eq(#sent, Comms.BURST + 2, "two more after two seconds")
    now = now + 10
    Comms:Pump()
    eq(#sent, 10, "all sent")
    eq(Comms:Send("T", string.rep("x", 300), "PARTY"), false, "too long refused")
end)

test("a waiting message with the same key is replaced, not repeated", function()
    reset()
    for i = 1, Comms.BURST do Comms:Send("T", "fill" .. i, "PARTY") end
    Comms:Send("S", "old", "PARTY", nil, "status")
    Comms:Send("S", "new", "PARTY", nil, "status")
    eq(Comms:QueueLength(), 1, "one waiting")
    now = now + 5
    Comms:Pump()
    eq(sent[#sent].text, "S:new", "latest wins")
end)

test("long messages are cut up and put back together", function()
    reset()
    local data = {}
    for i = 1, 700 do data[#data + 1] = string.char(65 + i % 26) end
    data = table.concat(data)
    local ok, pieces = Comms:SendLong("Z", data, "PARTY")
    assert(ok, "sent")
    assert(pieces >= 3, "several pieces")
    now = now + 60
    Comms:Pump()
    eq(#sent, pieces, "all pieces out")
    local whole
    -- Out of order, with a piece from someone else in between.
    for i = #sent, 1, -1 do
        local payload = sent[i].text:match("^Z:(.*)$")
        whole = Comms:Collect("Anna", payload) or whole
        if i == 2 then eq(Comms:Collect("Bo", payload), nil, "Bo's piece alone") end
    end
    eq(whole, data, "same text")
    eq(Comms:Collect("Anna", "junk"), nil, "junk ignored")
end)

test("a piece numbered 0 is ignored, not counted (no Lua error putting it together)", function()
    reset()
    eq(Comms:Collect("Cy", "ab1^0^2^zero"), nil, "piece 0")
    eq(Comms:Collect("Cy", "ab1^1^2^one"), nil, "piece 1 of 2")
    local ok, whole = pcall(Comms.Collect, Comms, "Cy", "ab1^2^2^two")
    assert(ok, "no error: " .. tostring(whole))
    eq(whole, "onetwo", "the two real pieces")
end)

test("a long transfer that keeps arriving isn't dropped after two minutes", function()
    reset()
    -- 200 pieces at one a second (the send limit) take over three minutes.
    local whole
    for n = 1, 200 do
        now = now + 1
        whole = Comms:Collect("Di", ("lng^%d^200^%s"):format(n, n == 200 and "end" or "."))
    end
    assert(whole and whole:sub(-3) == "end", "put together")
end)

test("a transfer that stopped arriving is forgotten after two minutes", function()
    reset()
    eq(Comms:Collect("Ed", "old^1^2^a"), nil, "first piece")
    now = now + 121
    eq(Comms:Collect("Fi", "x^1^2^b"), nil, "someone else's piece clears old ones")
    eq(Comms:Collect("Ed", "old^2^2^c"), nil, "the stale transfer is gone")
end)

test("a member's level shows when it isn't ours (4.5)", function()
    eq(Party.NameWithLevel("Anna", 12, 10), "Anna (12)", "different level")
    eq(Party.NameWithLevel("Anna", 10, 10), "Anna", "same level")
    eq(Party.NameWithLevel("Anna", 0, 10), "Anna", "unknown level")
    reset()
    from("Anna", "S:1^" .. guide.id .. "^3^4^TURNIN^10^14^Hand it in")
    assert(Party:NoteLines():find("Anna (14)", 1, true), Party:NoteLines())
end)

H.done()
