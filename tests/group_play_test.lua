-- Group play (GroupPlay.lua, 10-601..10-605): the shared objective count,
-- the catch-up line, the group shopping list, one message family that still
-- reads and sends the older messages for older versions, and /ag duo debug.
-- Run from the repo root: lua5.1 tests/group_play_test.lua
local now = 1000
function GetTime() return now end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
local grouped = true
function IsInGroup(cat) if cat == 2 then return false end return grouped end
local party = { "Anna", "Tengenn" }
function GetNumSubgroupMembers() return grouped and #party or 0 end
function UnitExists() return true end
function UnitName(unit)
    if unit == "player" then return "Me" end
    local i = tonumber((unit or ""):match("^party(%d)$"))
    return i and party[i] or nil
end
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end
local fighting = false
function InCombatLockdown() return fighting end
function UnitAffectingCombat() return fighting end
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel, target)
        sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = target }
    end,
}
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Party.lua", "DuoSync.lua",
    "BuyList.lua", "QuestState.lua", "GroupPlay.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Comms, DS, GP, Party = Engine.Comms, Engine.DuoSync, Engine.GroupPlay, Engine.Party
realPrint("AetherGuide group play")
local out = {}
Engine.Out = function(text) out[#out + 1] = tostring(text) end
local waypoint
Engine.SetWaypoint = function(_, step, force) waypoint = { step = step, force = force } end

local duo = H.newGuide({
    H.at("ACCEPT", { questId = 10, x = 40, y = 40 }),      -- 1
    H.at("TURNIN", { questId = 9, x = 41, y = 40 }),       -- 2 hub with 1 and 3
    H.at("ACCEPT", { questId = 11, x = 41, y = 41 }),      -- 3
    H.at("TRAVEL", { x = 70, y = 70 }),                    -- 4
    H.at("COMPLETE", { questId = 10 }),                    -- 5
    H.at("COMPLETE", { questId = 11 }),                    -- 6
    H.at("TURNIN", { questId = 10, x = 10, y = 10 }),      -- 7
    H.at("TURNIN", { questId = 11, x = 90, y = 90 }),      -- 8
})
duo.category = "Hardcore duo route (12-60)"

local function kind(k)
    local list = {}
    for _, m in ipairs(sent) do if m.text:match("^" .. k .. ":") then list[#list + 1] = m end end
    return list
end
local function reset()
    fighting, grouped, party = false, true, { "Anna", "Tengenn" }
    Engine:SetSetting("duoSyncShare", "auto")
    Engine:SetSetting("partySteps", true)
    Engine:SetSetting("duoSyncShop", false)
    sent, out, waypoint = {}, {}, nil
    Comms:Reset()
    DS:Clear()
    Party:Clear()
    Party.members = {}
    GP:Reset()
    now = now + 100
end
local function from(sender, text, channel)
    fire("CHAT_MSG_ADDON", "AetherGuide", text, channel or "PARTY", sender .. "-Realm")
end
local function dyBody(idx, objs, flag)
    return table.concat({ "1", flag or "s", duo.id, tostring(idx), tostring(#duo.steps), "", "0", objs or "", "" }, "^")
end
local function dg(idx, objs, opts)
    opts = opts or {}
    local body = DS.Encode({ flag = opts.flag or "s", guideId = duo.id, idx = idx, count = #duo.steps, family = "",
        questId = opts.questId or 0, objectives = objs or {}, title = duo.title })
    return "DG:" .. GP.Encode({ duo = opts.duo ~= false, party = opts.party ~= false, level = opts.level or 12,
        action = duo.steps[idx].action, headline = opts.headline or "Kobolds" }, body)
end

Engine:SelectGuide(duo.id, 5)

test("10-604: the DG message round trip; bad ones refused, newer fields ignored", function()
    local body = DS.Encode({ flag = "s", guideId = duo.id, idx = 5, count = 8, family = "group", questId = 10,
        objectives = { { 2, 4 } }, title = "Duo" })
    local p = assert(GP.Encode({ duo = true, party = false, level = 23, action = "COMPLETE", headline = "Kill|r ~ kobolds^x" }, body))
    local ex, dy = GP.Decode(p)
    assert(ex, "decoded")
    eq(ex.duo, true, "duo"); eq(ex.party, false, "party"); eq(ex.level, 23, "level"); eq(ex.action, "COMPLETE", "action")
    assert(not ex.headline:find("[|~%^]"), ex.headline)
    eq(dy, body, "the DY body passes through unchanged")
    for _, bad in ipairs({ "", "1^1^1^1^X~", "x^1^1^1^X^h~" .. body, "1^2^1^1^X^h~" .. body, "1^1^1^1^x^h~" .. body,
        "1^1^1^1234^X^h~" .. body, "1^1^1^1^X^h", "1^1^1^1^X^a|Hx~" .. body, "1^1^1^1^X^h~a~b" }) do
        eq(GP.Decode(bad), nil, "refused: " .. bad:sub(1, 30))
    end
    local later = assert(GP.Decode("2^1^1^5^COMPLETE^h^new^fields~" .. body), "a later version with more fields")
    eq(later.level, 5, "its known fields read")
    eq(select(2, GP.Decode("2^1~" .. body)), "version", "too short a later version")
    eq(GP.Encode({ duo = true }, ("x"):rep(260)), nil, "too long: not sent")
end)

test("10-604: before anyone answers both go; with newer members only DG", function()
    reset()
    eq(GP:Mode(), "unknown", "no one heard")
    Party:SendStatus()
    DS:Schedule("s", true)
    eq(#kind("DG"), 1, "DG sent")
    eq(#kind("S"), 1, "S still sent")
    eq(#kind("DY"), 1, "DY still sent")
    from("Anna", dg(3))
    from("Tengenn", dg(4))
    eq(GP:Mode(), "new", "both newer")
    sent = {}
    Engine:SelectGuide(duo.id, 6)
    now = now + 10
    Party:SendStatus(); DS:Schedule("s")
    eq(#kind("S"), 0, "no S"); eq(#kind("DY"), 0, "no DY")
    eq(#kind("DG"), 1, "one DG for the step change")
    assert(kind("DG")[1].text:find("~1%^s%^" .. duo.id .. "%^6%^8%^"), kind("DG")[1].text)
    Engine:SelectGuide(duo.id, 5)
end)

test("10-604: an older member is still read and gets the older messages", function()
    reset()
    from("Anna", dg(3))
    from("Tengenn", "S:1^" .. duo.id .. "^2^8^TURNIN^9^11^Old headline")
    eq(GP:Mode(), "old", "Tengenn needs the older messages")
    eq(Party.members.Tengenn.idx, 2, "S read")
    eq(#kind("S"), 1, "answered with S at once")
    eq(#kind("DY"), 1, "and with DY")
    from("Tengenn", "DY:" .. dyBody(2))
    eq(DS.partners.Tengenn.idx, 2, "DY read")
    sent = {}
    now = now + 10
    Party:SendStatus(); DS:Schedule("s", true)
    eq(#kind("DG"), 0, "no DG while someone needs the older ones")
    eq(#kind("S"), 1, "S"); eq(#kind("DY"), 1, "DY")
    -- Tengenn leaves: back to DG only.
    party = { "Anna" }
    fire("GROUP_ROSTER_UPDATE")
    eq(GP:Mode(), "new", "only newer left")
    eq(GP.older.Tengenn, nil, "forgotten")
end)

test("10-604: DG fills both the duo lines and Level together; its switches are kept", function()
    reset()
    from("Anna", dg(3, {}, { level = 14, headline = "The Fargodeep Mine" }))
    eq(DS.partners.Anna.idx, 3, "duo partner")
    eq(Party.members.Anna.idx, 3, "Level together member")
    eq(Party.members.Anna.level, 14, "level")
    eq(Party.members.Anna.headline, "The Fargodeep Mine", "headline")
    eq(Party.members.Anna.action, "ACCEPT", "action")
    from("Tengenn", dg(4, {}, { party = false }))
    eq(Party.members.Tengenn, nil, "Level together off for them: not a member line")
    eq(DS.partners.Tengenn.idx, 4, "but duo sync on")
    Engine:SetSetting("partySteps", false)
    from("Anna", dg(4))
    eq(Party.members.Anna, nil, "Level together off here: not taken in")
    eq(DS.partners.Anna.idx, 4, "duo sync still is")
    from("Stranger", dg(4))
    eq(DS.partners.Stranger, nil, "not a member: ignored")
    from("Anna", dg(6), "GUILD")
    eq(DS.partners.Anna.idx, 4, "not the party channel: ignored")
end)

test("10-604: held in combat, sent when it ends", function()
    reset()
    from("Anna", dg(3)); from("Tengenn", dg(3))
    sent = {}
    fighting = true
    now = now + 10
    DS:Schedule("s", true)
    eq(#kind("DG"), 0, "held")
    eq(Comms:QueueLength(), 0, "not queued in combat")
    fighting = false
    fire("PLAYER_REGEN_ENABLED")
    eq(#kind("DG"), 1, "sent after the fight")
end)

test("10-604: the three settings sit together", function()
    local keys = {}
    for i, def in ipairs(Engine.settingDefs) do keys[def.key] = i end
    eq(keys.duoSyncShare, keys.partySteps + 1, "step sharing after Level together")
    eq(keys.duoSyncShop, keys.partySteps + 2, "shopping after it")
    eq(Engine.settingKeysRegisteredTwice.partySteps, nil, "not registered twice")
end)

test("10-601: group count on the same kill step, notes only from the quest data", function()
    reset()
    H.onQuest[10] = true
    H.objectives[10] = { { text = "Kobold slain: 2/4", type = "monster", numFulfilled = 2, numRequired = 4, finished = false } }
    from("Anna", dg(5, { { 4, 4 } }, { questId = 10 }))
    local lines, notes = GP:ProgressLines()
    -- v11: separate counts, your own first (a position in DY is not proof
    -- of the same goal, so nothing is added up)
    eq(lines[1], "You 2/4  /  Anna 4/4", "each count on its own")
    local prog = GP.GroupProgress(10, { { 2, 4 } }, DS.partners)
    eq(prog.rows[1].have, 2, "your own count stays yours"); eq(prog.rows[1].need, 4, "your own need")
    eq(prog.rows[1].others[1].name, "Anna"); eq(prog.rows[1].others[1].have, 4); eq(prog.rows[1].others[1].need, 4)
    eq(#notes, 0, "no quest data: no claim about credit")
    Engine.QuestMastery = { Facts = function(q) return q == 10 and { k = { 6 } } or nil end }
    lines, notes = GP:ProgressLines()
    eq(notes[1], GP.KIND_NOTE.kill, "kill note from the data")
    H.objectives[10] = { { text = "Gold Dust: 2/4", type = "item", numFulfilled = 2, numRequired = 4, finished = false } }
    Engine.QuestMastery = { Facts = function(q) return q == 10 and { i = { 773 } } or nil end }
    lines, notes = GP:ProgressLines()
    eq(notes[1], GP.KIND_NOTE.item, "item note from the data")
    -- Their count can't push over: 9 of 4 counts as 4.
    from("Anna", dg(5, { { 9, 4 } }, { questId = 10 }))
    eq((GP:ProgressLines())[1], "You 2/4  /  Anna 4/4", "capped at need")
    -- A different need on the same position: shown, but marked as unsure.
    from("Anna", dg(5, { { 3, 5 } }, { questId = 10 }))
    eq((GP:ProgressLines())[1], "You 2/4  /  Anna #1 3/5 ?", "a different goal is qualified")
    -- More than two partners: the first two by name, then how many more.
    party = { "Anna", "Bob", "Tengenn" }
    from("Anna", dg(5, { { 4, 4 } }, { questId = 10 }))
    from("Bob", dg(5, { { 1, 4 } }, { questId = 10 }))
    from("Tengenn", dg(5, { { 3, 4 } }, { questId = 10 }))
    eq((GP:ProgressLines())[1], "You 2/4  /  Anna 4/4  /  Bob 1/4  +1", "two names, then +1")
    DS:Clear()
    party = { "Anna", "Tengenn" }
    -- A partner elsewhere doesn't count.
    from("Anna", dg(3))
    eq(GP:ProgressLines(), nil, "not on the step")
    -- Two objectives: labelled.
    H.objectives[10] = { { text = "Kobold slain: 1/4", type = "monster", numFulfilled = 1, numRequired = 4 },
        { text = "Candle: 0/2", type = "item", numFulfilled = 0, numRequired = 2 } }
    from("Anna", dg(5, { { 3, 4 }, { 2, 2 } }, { questId = 10 }))
    lines = GP:ProgressLines()
    eq(lines[1], "You 1/4 (Kobold slain)  /  Anna #1 3/4 ?", "first, theirs by position and qualified")
    eq(lines[2], "You 0/2 (Candle)  /  Anna #2 2/2 ?", "second")
    Engine:SetSetting("duoSyncShare", "off")
    eq(GP:ProgressLines(), nil, "opted out")
    Engine.QuestMastery = nil
    H.objectives[10], H.onQuest[10] = nil, nil
end)

test("10-602: catch up counts the quick steps and points at their step on a click", function()
    reset()
    local c = GP.CatchUp(duo.steps, 1, 5)
    eq(c.total, 4, "four steps"); eq(c.quick, 3, "the hub's three"); eq(c.travel, 1, "travel"); eq(c.todo, 0, "nothing to do")
    c = GP.CatchUp(duo.steps, 5, 9)
    eq(c.todo, 4, "kills and far hand-ins aren't quick")
    Engine:SelectGuide(duo.id, 1)
    from("Anna", dg(2))
    eq(GP:CatchUpTip(), nil, "one step ahead: no line")
    from("Tengenn", dg(5))
    local tip = assert(GP:CatchUpTip(), "a line")
    eq(tip.text, "Catch up with Tengenn: 4 steps, 4 quick", "text")
    assert(tip.tip:find("Your step doesn't move", 1, true), tip.tip)
    eq(GP:WaypointTo("Tengenn"), true, "clicked")
    eq(waypoint.step, duo.steps[5], "waypoint on their step")
    eq(select(2, Engine:GetActiveStep()), 1, "our step stayed")
    from("Anna", dg(4))
    eq(GP:CatchUpTip().name, "Anna", "the nearest one ahead")
    waypoint, out = nil, {}
    GP.Slash("catchup")
    eq(waypoint.step, duo.steps[4], "/ag duo catchup: waypoint on Anna's step")
    Engine:SelectGuide(duo.id, 5)
end)

test("10-603: the shopping list goes only when opted in, to newer members, never in combat", function()
    reset()
    Engine.ZoneShop = { card = { zone = 1429, list = { vendor = { { item = 2589, need = 4, missing = 4 }, { item = 159, need = 0, unknown = true } },
        auction = { { item = 2592, need = 2, missing = 1 } } } }, ZoneName = function() return "Elwynn Forest" end }
    eq(GP.EncodeShop(GP.MyShop()), "1^1429^2589:4,159:0,2592:1", "compact")
    from("Anna", dg(5))
    sent = {}
    eq(GP:ScheduleShop(true), false, "off until turned on")
    Engine:SetSetting("duoSyncShop", true)
    eq(#kind("DB"), 1, "sent on turning it on")
    party = { "Tengenn" }
    GP:Prune()
    sent = {}
    eq(GP:ScheduleShop(true), false, "no newer member: not sent")
    party = { "Anna", "Tengenn" }
    from("Anna", dg(5))
    fighting = true
    eq(GP:ScheduleShop(true), false, "held in combat")
    eq(#kind("DB"), 0, "nothing queued")
    fighting = false
    fire("PLAYER_REGEN_ENABLED")
    eq(#kind("DB"), 1, "sent after the fight")
end)

test("10-603: who needs what merges one zone's lists", function()
    reset()
    Engine:SetSetting("duoSyncShop", true)
    Engine.ZoneShop = { card = { zone = 1429, list = { vendor = { { item = 2589, need = 4, missing = 4 } }, auction = {} } },
        ZoneName = function() return "Elwynn Forest" end }
    eq(GP:ShopView(), nil, "only mine: ZoneShop's own card is enough")
    from("Anna", "DB:1^1429^2589:2,159:0")
    from("Tengenn", "DB:1^1411^2589:9")
    from("Stranger", "DB:1^1429^2589:9")
    for _, bad in ipairs({ "1^1429^x:1", "1^1429^2589:1000", "2^1429^1:1", "1^1429^1:1,2:1,3:1,4:1,5:1,6:1,7:1,8:1,9:1,10:1,11:1" }) do
        eq(GP.DecodeShop(bad), nil, "refused " .. bad)
    end
    local view = assert(GP:ShopView(), "a card")
    eq(view.title, "Who needs what: Elwynn Forest", "title")
    eq(#view.lines, 2, "two items")
    eq(view.lines[1].value, "You 4, Anna 2", "both of us first")
    eq(view.lines[2].value, "Anna (some)", "count unknown")
    eq(GP.shop.Stranger, nil, "not a member: not kept")
    now = now + GP.SHOP_EXPIRE + 1
    eq(GP:ShopView(), nil, "an old list is forgotten")
    from("Anna", "DB:1^1429^2589:2,159:0")
    assert(GP:ShopView(), "a new one shows again")
    from("Anna", dg(3, {}, { duo = false }))
    eq(GP.shop.Anna, nil, "not sharing the step: the list goes too")
    from("Anna", "DB:1^1429^2589:2,159:0")
    Engine:SetSetting("duoSyncShop", false)
    eq(GP:ShopView(), nil, "off: no card")
    from("Anna", "DB:1^1429^2589:2")
    eq(GP.shop.Anna, nil, "off: not taken in")
    Engine.ZoneShop = nil
end)

test("10-605: /ag duo debug shows the last messages, a few of each", function()
    reset()
    for i = 1, GP.LOG_MAX + 4 do from("Anna", dg(1 + i % 7)) end
    eq(#GP.log.heard, GP.LOG_MAX, "bounded")
    out = {}
    GP.Slash("debug")
    assert(out[1]:find("Group sync", 1, true), out[1])
    local heard = 0
    for _, l in ipairs(out) do if l:find("^Heard DG from Anna") then heard = heard + 1 end end
    eq(heard, GP.LOG_MAX, "each heard message")
    for _, l in ipairs(out) do assert(not l:find("|", 1, true), "no escape codes: " .. l) end
end)

test("nothing about other players is saved", function()
    reset()
    Engine:SetSetting("duoSyncShop", true)
    from("Anna", dg(3)); from("Anna", "DB:1^1429^2589:2")
    local function walk(t, depth)
        if depth > 6 then return end
        for k, v in pairs(t) do
            assert(k ~= "Anna" and v ~= "Anna", "saved: " .. tostring(k))
            if type(v) == "table" then walk(v, depth + 1) end
        end
    end
    walk(AetherGuideDB or {}, 0); walk(AetherGuideCharDB or {}, 0)
    grouped = false
    fire("GROUP_ROSTER_UPDATE")
    eq(next(GP.shop), nil, "forgotten out of the group")
    eq(next(GP.newer), nil, "forgotten")
end)

H.done()
