-- 9.0 (9260) multiplayer sandbox: real group messages from this add-on,
-- replayed offline as if from group members and strangers, with damaged,
-- delayed and repeated copies (tests/group_sandbox.lua), many seeds.
-- Nothing may raise an error, nothing may be added to your objectives
-- without your acceptance, a repeat may not make a second offer, and only
-- group members on the group channel are heard.
-- Run from the repo root: lua5.1 tests/multiplayer_sandbox_test.lua
local now = 1000
function GetTime() return now end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
function IsInGroup(cat) if cat == 2 then return false end return true end
local party = { "Anna", "Bo" }
local combat = false
function InCombatLockdown() return combat end
function GetNumSubgroupMembers() return #party end
function UnitExists() return true end
function UnitName(unit)
    if unit == "player" then return "Arthasina" end
    local i = tonumber((unit or ""):match("^party(%d)$"))
    return i and party[i] or nil
end
function GetRealmName() return "Shadowmoon" end
function GetGuildInfo() return "Knights of Ash" end
function GetRealZoneText() return "Elwynn Forest" end
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel, target) sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = target } end,
}
AetherGuideDB = { importedGuides = {}, recordedGuides = {}, myPins = {} }
AetherGuideCharDB = {}
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "Party.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua",
    "GuideQuality.lua", "EngineeringAudit.lua", "Ascension.lua", "StudioPro.lua", "StudioPublish.lua", "DataLayer.lua",
    "MyPins.lua", "DungeonSync.lua", "GroupAdventure.lua", "GroupPlans.lua", "GroupExchange.lua" })
local test, eq, fire, E = H.test, H.eq, H.fire, H.Engine
E.Dashboard = nil
assert(loadfile("Resilience.lua"))("AetherGuide", {})
assert(loadfile("GroupShare.lua"))("AetherGuide", {})
local GA, GP, GX, GSH, Comms = E.GroupAdventure, E.GroupPlans, E.GroupExchange, E.GroupShare, E.Comms
function UnitLevel(unit) if unit == "player" then return 20 end return 18 end
E.QuestTitle = function(_, q) return ({ [10] = "Wolves", [11] = "More wolves" })[q] end
realPrint("AetherGuide 9.0 multiplayer sandbox")

local out = {}
print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    local line = table.concat(t, " ")
    if line:match("^  ok ") or line:match("^  FAIL ") or line:match("^       ") or line:match("passed, ") then realPrint(line) end
    out[#out + 1] = line
end
E.Print = function(_, text) out[#out + 1] = tostring(text) end
local function heard(word)
    for _, t in ipairs(out) do if t:find(word, 1, true) then return true end end
    return false
end
local function slash(text) E.slashCommands.groupsync.fn(text) end
local function flush()
    for _ = 1, 400 do
        now = now + 1
        local waiting = GA:SendPending()
        if Comms:Pump() == 0 and waiting == 0 then break end
    end
end
local function sentKind(prefix)
    local list = {}
    for _, m in ipairs(sent) do if m.text:sub(1, #prefix) == prefix then list[#list + 1] = m end end
    return list
end
local function reset() sent = {}; out = {}; Comms:Reset(); GA:ResetSent(); now = now + 100 end
local function allOn()
    E:SetSetting("groupAdventureShare", true)
    for _, f in ipairs(GA.FEATURES) do if f.key ~= "prep" then E:SetSetting(f.setting, true) end end
end
local function fresh()
    allOn(); reset()
    GA.members, GA.diag, GA.seen = {}, {}, {}
    GSH.offers, GSH.mine, GSH.previewed = {}, { acks = {} }, nil
    GX.offers = {}
    GP.Store().quests = {}
    GP.Store().fields = {}
end
local nextId = 0
local function msg(kind, body, id) nextId = nextId + 1; return ("2^%s^%s^%s"):format(kind, id or ("t" .. nextId), body) end

local Sandbox = dofile("tests/group_sandbox.lua")

-- Real traffic: everything the 9.0 and 8.3 group tools send, captured.
local function capture()
    fresh()
    AetherGuideDB.myPins = { { mapId = 1429, x = 0.1, y = 0.1, note = "camp" } }
    GP.Store().quests = { 10 }
    GP.Store().fields = { level = true, zone = true, quests = true }
    GA:Hello(true)
    slash("snapshot"); slash("snapshot send")
    slash("offer 10"); slash("available 45 quests dungeons"); slash("role tank"); slash("done 11")
    slash("pins send all Camp")
    GP:SendQuests(true)
    flush()
    local texts = {}
    for _, m in ipairs(sent) do texts[#texts + 1] = m.text end
    GP.Store().quests = {}
    return texts
end

local function deliver(sender, text, channel) Comms:Receive("AetherGuide", text, channel, sender) end

local function scenario(seed, texts)
    fresh()
    local sb = Sandbox.new({ seed = seed, deliver = deliver, setTime = function(t) now = t end, start = now })
    local t = 0
    for _, text in ipairs(texts) do
        for _, who in ipairs({ "Anna", "Bo" }) do t = t + 3; sb:add(t, who, text, "PARTY") end
        t = t + 1; sb:add(t, "Zed", text, "PARTY")          -- not in the group
        t = t + 1; sb:add(t, "Anna", text, "WHISPER")       -- not the group channel
    end
    sb:duplicate(#texts * 2)
    sb:delay(#texts, 300)
    sb:malform(#texts * 6)
    return sb:run()
end

test("9260 the sandbox is repeatable from its seed", function()
    local function stream(seed)
        local sb = Sandbox.new({ seed = seed, deliver = function() end })
        for i = 1, 5 do sb:add(i, "Anna", "GA:2^X^id" .. i .. "^10") end
        sb:duplicate(3); sb:delay(2, 50); sb:malform(6)
        sb:run()
        local parts = {}
        for _, m in ipairs(sb.list) do parts[#parts + 1] = m.at .. "=" .. m.text end
        return table.concat(parts, "|")
    end
    eq(stream(42), stream(42), "same seed, same run")
    assert(stream(42) ~= stream(43), "another seed, another run")
end)

test("9260 damaged, delayed and repeated messages: no errors, nothing imported, nothing doubled", function()
    local texts = capture()
    assert(#texts >= 8, "captured traffic: " .. #texts)
    local replays, malformed, delayed = 0, 0, 0
    for seed = 1, 40 do
        local r = scenario(seed, texts)
        eq(#r.errors, 0, "seed " .. seed .. ": " .. tostring(r.errors[1]))
        malformed, delayed = malformed + r.malformed, delayed + r.delayed
        eq(#GP.Store().quests, 0, "seed " .. seed .. ": nothing added without accepting")
        local per = {}
        for _, o in ipairs(GSH.offers) do
            local k = o.sender .. ":" .. o.q
            assert(not per[k], "seed " .. seed .. ": a doubled offer " .. k)
            per[k] = true
            assert(o.sender == "Anna" or o.sender == "Bo", "seed " .. seed .. ": offer from " .. o.sender)
        end
        local kinds = {}
        for _, o in ipairs(GX.offers) do
            local k = o.sender .. ":" .. o.kind
            assert(not kinds[k], "seed " .. seed .. ": a doubled places offer")
            kinds[k] = true
        end
        eq(GA.members.Zed, nil, "seed " .. seed .. ": a stranger isn't heard")
        local n = 0
        for _ in pairs(GA.members) do n = n + 1 end
        assert(n <= GA.MAX_MEMBERS, "members bounded")
        for _, d in pairs(GA.diag) do replays = replays + (d.refused.replay or 0) end
        for _, m in pairs(GA.members) do
            for k, v in pairs((m.snapshot or {}).fields or {}) do
                assert(not tostring(v):find("[%c|]"), "seed " .. seed .. ": codes kept in " .. k)
            end
        end
    end
    assert(replays > 0, "repeats were refused as replays")
    assert(malformed > 100 and delayed > 50, "the runs held damage and delays")
end)

test("9260 accepting during a replay storm adds the objective once", function()
    local texts = capture()
    local r = scenario(7, texts)
    eq(#r.errors, 0)
    local found
    for i, o in ipairs(GSH.offers) do if o.q == 10 then found = i end end
    assert(found, "the offer is waiting")
    slash("offer accept " .. found)
    eq(#GP.Store().quests, 1, "added")
    -- The same traffic again, repeated, after accepting.
    local sb = Sandbox.new({ seed = 9, deliver = deliver, setTime = function(t) now = t end, start = now })
    for i, text in ipairs(texts) do sb:add(i * 3, "Anna", text, "PARTY") end
    sb:duplicate(20)
    eq(#sb:run().errors, 0)
    eq(#GP.Store().quests, 1, "still once")
    for _, o in ipairs(GSH.offers) do assert(o.q ~= 10, "no offer of a quest you already share") end
end)

test("9260 a forget request in the middle of the storm leaves nothing of that player", function()
    local texts = capture()
    fresh()
    local sb = Sandbox.new({ seed = 11, deliver = deliver, setTime = function(t) now = t end, start = now })
    for i, text in ipairs(texts) do sb:add(i * 3, "Anna", text, "PARTY") end
    sb:add(#texts * 3 + 400, "Anna", "GA:2^U^fz1^", "PARTY")
    sb:duplicate(10); sb:malform(30)
    eq(#sb:run().errors, 0)
    local m = GA.members.Anna
    if m then eq(m.snapshot, nil); eq(m.avail, nil); eq(m.roles, nil); eq(m.shared, nil) end
    for _, o in ipairs(GSH.offers) do assert(o.sender ~= "Anna", "her offer is gone") end
end)

H.done()
