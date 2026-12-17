-- 9.0 cooperative tools and privacy (9251-9259): GroupShare.lua, with the
-- proto 2 envelope, the compatibility matrix and replay rejection in
-- GroupAdventure.lua and the route conflict preview in GroupExchange.lua.
-- Run from the repo root: lua5.1 tests/group_share_test.lua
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
realPrint("AetherGuide 9.0 cooperative tools and privacy")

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

---------------------------------------------------------------------------
-- 9251 Party sharing field selector
---------------------------------------------------------------------------
test("9251 nothing is picked by default and nothing goes out", function()
    fresh()
    slash("snapshot")
    assert(heard("Nothing is picked"), "told nothing is picked")
    for _, f in ipairs(GSH.FIELDS) do assert(heard("[ ] "), f.key .. " not picked") end
    slash("snapshot send")
    flush()
    eq(#sentKind("GA:2^P^"), 0, "nothing sent")
end)

test("9251 each picked field is previewed, and only the previewed snapshot goes out", function()
    fresh()
    H.newGuide({ H.at("TRAVEL", { note = "Go" }) })
    local g = H.newGuide({ H.at("TRAVEL", { note = "a" }), H.at("TRAVEL", { note = "b" }) })
    g.title = "Arthasina run on Shadowmoon"
    E:SelectGuide(g.id, 2)
    slash("snapshot pick level")
    slash("snapshot pick route")
    out = {}
    slash("snapshot")
    assert(heard("[x] Your level (level): 20"), "level shown with its value")
    assert(heard("[ ] Your class (class): not shared"), "class not picked")
    assert(heard("[x] The route and step you're on (route): <you> run on <realm> (step 2 of 2)"), "route redacted in the preview")
    assert(heard("Chat is never included"), "said")
    fire("CHAT_MSG_PARTY", "my secret plan", "Anna")
    slash("snapshot send")
    flush()
    local p = sentKind("GA:2^P^")
    eq(#p, 1, "sent once")
    local body = p[1].text:match("^GA:2%^P%^%w+%^(.*)$")
    eq(body, "level:20~route:<you> run on <realm> (step 2 of 2)", "exactly what was previewed")
    assert(not p[1].text:find("Arthasina", 1, true) and not p[1].text:find("Shadowmoon", 1, true), "no name or realm")
    assert(not p[1].text:find("secret", 1, true), "no chat")
    assert(not p[1].text:find("Warrior", 1, true), "unpicked field left out")
end)

test("9251 a snapshot that changed since its preview is shown again before sending", function()
    fresh()
    slash("snapshot pick level")
    UnitLevel = function(unit) if unit == "player" then return 21 end return 18 end
    reset()
    slash("snapshot send")
    flush()
    eq(#sentKind("GA:2^P^"), 0, "not sent: the preview showed 20")
    assert(heard("[x] Your level (level): 21"), "shown again")
    assert(heard("send again"), "asked to send again")
    slash("snapshot send")
    flush()
    eq(#sentKind("GA:2^P^"), 1, "sent after the new preview")
    UnitLevel = function(unit) if unit == "player" then return 20 end return 18 end
end)

test("9251 a snapshot that arrives is checked field by field", function()
    fresh()
    eq(GA:Receive(msg("P", "level:18~zone:Elwynn Forest"), "Anna", "PARTY"), true, "taken in")
    eq(GA.members.Anna.snapshot.fields.zone, "Elwynn Forest", "kept")
    eq(GA:Receive(msg("P", "level:18~chat:hello"), "Bo", "PARTY"), false, "an unknown field is refused")
    eq(GA:Receive(msg("P", "zone:|TInterface:0|t"), "Bo", "PARTY"), false, "codes refused")
    eq(GA:Receive(msg("P", "level:nan"), "Bo", "PARTY"), false, "a level that isn't a number")
    eq(GA.members.Bo and GA.members.Bo.snapshot, nil, "nothing kept from Bo")
end)

---------------------------------------------------------------------------
-- 9252 Expiring shared objective offers
---------------------------------------------------------------------------
test("9252 an offer waits for acceptance and is never added by itself", function()
    fresh()
    eq(GA:Receive(msg("X", "10"), "Anna", "PARTY"), true, "taken in")
    eq(#GSH.offers, 1, "one waiting")
    eq(#GP.Store().quests, 0, "not added")
    assert(heard("Anna offers Wolves as a shared objective"), "told")
    slash("offer accept")
    eq(GP.Store().quests[1], 10, "added on accept")
    eq(#GSH.offers, 0, "offer gone")
end)

test("9252 an offer expires and can't be accepted afterwards", function()
    fresh()
    GA:Receive(msg("X", "11"), "Anna", "PARTY")
    now = now + GSH.OFFER_TTL + 1
    out = {}
    slash("offer accept")
    eq(#GP.Store().quests, 0, "an expired offer adds nothing")
    assert(heard("no waiting offer"), "told it's gone")
    eq(#GSH.offers, 0, "dropped")
end)

test("9252 with quest sharing off an offer isn't kept; decline drops one", function()
    fresh()
    E:SetSetting("groupShareQuests", false)
    GA:Receive(msg("X", "10"), "Anna", "PARTY")
    eq(#GSH.offers, 0, "not kept")
    E:SetSetting("groupShareQuests", true)
    GA:Receive(msg("X", "10"), "Anna", "PARTY")
    slash("offer decline")
    eq(#GSH.offers, 0, "declined"); eq(#GP.Store().quests, 0, "not added")
    eq(GA:Receive(msg("X", "abc"), "Anna", "PARTY"), false, "a bad quest refused")
    reset()
    slash("offer 10")
    flush()
    local x = sentKind("GA:2^X^")
    eq(#x, 1, "offer sent"); assert(x[1].text:match("%^10$"), x[1].text)
end)

---------------------------------------------------------------------------
-- 9253 Group protocol compatibility matrix
---------------------------------------------------------------------------
test("9253 the hello says the newest format; an 8.3 hello means format 1", function()
    eq(GA.EncodeHello("9.0.0", 3, 2), "9.0.0,3,2", "encoded")
    local v, mask, proto = GA.DecodeHello("8.3.0,1")
    eq(v, "8.3.0"); eq(mask, 1); eq(proto, 1, "8.3 reads format 1")
    eq(select(3, GA.DecodeHello("9.0.0,1,2,more")), 2, "format 2")
end)

test("9253 the matrix shows per kind who can read it", function()
    fresh()
    GA:Receive("1^H^8.3.0,1", "Anna", "PARTY")
    GA:Receive("1^H^9.0.0,1,2", "Bo", "PARTY")
    local rows = GA.Matrix(GA.members, { "Anna", "Bo", "Cy" })
    local byKind = {}
    for _, r in ipairs(rows) do byKind[r.kind] = r end
    eq(byKind.O.people[1].ok, true, "Anna reads chosen quests")
    eq(byKind.X.people[1].ok, false, "Anna can't read objective offers")
    eq(byKind.X.people[2].ok, true, "Bo can")
    eq(byKind.X.people[3].ok, nil, "Cy not known")
    out = {}
    slash("versions")
    assert(heard("reads sharing formats 1 to 2"), "our formats")
    assert(heard("objective offers (format 2): read by Bo; not by Anna (they need an update)"), "matrix line")
end)

test("9253 incompatible payloads are refused safely", function()
    fresh()
    eq(GA:Receive("1^X^10", "Anna", "PARTY"), false, "a 9.0 kind in format 1")
    eq(GA.diag.Anna.refused.incompatible, 1, "counted")
    eq(#GSH.offers, 0, "no offer")
    eq(GA:Receive("0^O^10:1:0", "Anna", "PARTY"), false, "format 0")
    eq(GA:Receive("2^X^10", "Anna", "PARTY"), false, "format 2 without an id")
    eq(GA.diag.Anna.refused.unreadable, 2, "both unreadable")
    eq(GA:Receive("2^O^m1^10:1:0", "Anna", "PARTY"), true, "an 8.3 kind in format 2 is fine")
    eq(GA:Receive("1^O^10:1:0", "Anna", "PARTY"), true, "and in format 1")
    reset()
    slash("share quests on")
    flush()
    assert(#sentKind("GA:1^H^") >= 1, "the hello still goes out in format 1, for 8.3")
end)

---------------------------------------------------------------------------
-- 9254 Group message replay rejection
---------------------------------------------------------------------------
test("9254 a repeated message id is refused and nothing is imported twice", function()
    fresh()
    local m = msg("X", "10", "dup1")
    eq(GA:Receive(m, "Anna", "PARTY"), true, "first")
    eq(GA:Receive(m, "Anna", "PARTY"), false, "replay refused")
    eq(GA.diag.Anna.refused.replay, 1, "counted")
    eq(#GSH.offers, 1, "one offer")
    slash("offer accept")
    eq(GA:Receive(m, "Anna", "PARTY"), false, "replay after accepting refused")
    eq(#GSH.offers, 0, "no new offer")
    eq(#GP.Store().quests, 1, "added once")
    -- The same quest offered again with a new id while already shared: nothing waits.
    GA:Receive(msg("X", "10"), "Anna", "PARTY")
    eq(#GSH.offers, 0, "already yours")
    -- Two offers of one quest from one player: one waits.
    GA:Receive(msg("X", "11"), "Bo", "PARTY")
    GA:Receive(msg("X", "11"), "Bo", "PARTY")
    eq(#GSH.offers, 1, "one waiting")
end)

test("9254 the same id from another player is not a replay; ids are bounded", function()
    fresh()
    eq(GA:Receive(msg("X", "10", "same"), "Anna", "PARTY"), true)
    eq(GA:Receive(msg("X", "10", "same"), "Bo", "PARTY"), true, "another player")
    for i = 1, GA.SEEN_MAX + 20 do GA:SeenId("Anna", "k" .. i) end
    local n = 0
    for _ in pairs(GA.seen.Anna.ids) do n = n + 1 end
    assert(n <= GA.SEEN_MAX and #GA.seen.Anna.order <= GA.SEEN_MAX, "bounded: " .. n)
end)

test("9254 a long message that came in whole is refused when repeated", function()
    fresh()
    local text = "GL:" .. "r1z1^1^1^" .. "1^W^Camp~1429,3000,3000,cave"
    fire("CHAT_MSG_ADDON", "AetherGuide", text, "PARTY", "Anna")
    eq(#GX.offers, 1, "offered")
    GX.offers = {}
    fire("CHAT_MSG_ADDON", "AetherGuide", text, "PARTY", "Anna")
    eq(#GX.offers, 0, "the repeat is refused")
    eq(GA.diag.Anna.refused.replay, 1, "counted as a replay")
end)

---------------------------------------------------------------------------
-- 9255 Shared route conflict preview
---------------------------------------------------------------------------
local function route(id)
    return { id = id, title = "Route " .. id, steps = { { action = "TRAVEL", zoneMapId = 1429, x = 10, y = 10, note = "Go" },
        { action = "TRAVEL", zoneMapId = 1429, x = 20, y = 20, note = "Go on" } } }
end
local function offerUpdate(id)
    assert(E:ImportGuideString(E:ExportGuideToString(route(id)), true))
    local edited = E:CopyRouteData(E:GetGuide(id))
    edited.steps[2].note = "Go further"
    edited.steps[3] = { action = "TRAVEL", zoneMapId = 1429, x = 30, y = 30, note = "Last" }
    edited.publish = { revision = 4, format = 1 }
    eq(GA:Receive("1^G^" .. E:ExportGuideToString(edited), "Anna", "PARTY", true), true, "taken in")
    return GX:Offer("draft")
end

test("9255 preview compares the draft with your copy before anything changes", function()
    fresh()
    local o = offerUpdate("conflict_a")
    out = {}
    slash("draft preview")
    assert(heard("Your copy: 2 steps. Theirs: 3 steps."), "sizes")
    assert(heard("1 changed") or heard("changed, "), "the diff's counts")
    assert(heard("Your copy stays"), "says the original stays")
    eq(o.previewed, true, "previewed")
    eq(E:GetGuide("conflict_a").steps[2].note, "Go on", "nothing changed")
end)

test("9255 accepting an update shows the comparison first", function()
    fresh()
    offerUpdate("conflict_b")
    out = {}
    slash("draft accept")
    assert(heard("would replace your copy"), "warned")
    eq(E:GetGuide("conflict_b").steps[2].note, "Go on", "not replaced yet")
    slash("draft accept")
    eq(E:GetGuide("conflict_b").steps[2].note, "Go further", "replaced on the second accept")
end)

test("9255 your original is kept even when the versions can't hold it", function()
    fresh()
    local GS = E.GuideStudio
    local snap = GS.Snapshot
    GS.Snapshot = function() return false end
    offerUpdate("conflict_c")
    slash("draft preview")
    out = {}
    slash("draft accept")
    GS.Snapshot = snap
    eq(E:GetGuide("conflict_c").steps[2].note, "Go further", "updated")
    local kept
    for id, _ in pairs(AetherGuideDB.importedGuides) do
        local g = E:GetGuide(id)
        if g and id ~= "conflict_c" and g.title:find("(your copy)", 1, true) then kept = g end
    end
    assert(kept, "the original is its own route")
    eq(kept.steps[2].note, "Go on", "with the original steps")
    assert(heard("Your copy is kept as its own route"), "told")
end)

---------------------------------------------------------------------------
-- 9256 Group availability checklist
---------------------------------------------------------------------------
test("9256 the checklist shows only what each player said", function()
    fresh()
    E.Party.members.Anna = { guideId = "x", idx = 1, total = 5, level = 18, time = now }
    local rows = GSH.Checklist(nil, { "Anna", "Bo" }, GA.members, now)
    eq(rows[1], "You: hasn't said"); eq(rows[2], "Anna: hasn't said", "nothing guessed from her step")
    eq(GA:Receive(msg("V", "45~quests dungeons"), "Anna", "PARTY"), true, "taken in")
    rows = GSH.Checklist(nil, { "Anna", "Bo" }, GA.members, now)
    eq(rows[2], "Anna: about 45 minutes left; quests, dungeons")
    rows = GSH.Checklist(nil, { "Anna" }, GA.members, now + 50 * 60)
    eq(rows[2], "Anna: said 45 minutes, that time has passed")
    eq(GA:Receive(msg("V", "45~raiding"), "Bo", "PARTY"), false, "an unknown activity refused")
    eq(GA:Receive(msg("V", "9999~quests"), "Bo", "PARTY"), false, "too long refused")
    E.Party.members = {}
end)

test("9256 yours goes out only when you type it", function()
    fresh()
    GA:Hello(true)
    flush()
    eq(#sentKind("GA:2^V^"), 0, "nothing on hello")
    eq(GSH.ParseAvail("abc"), nil, "minutes needed")
    eq(GSH.ParseAvail("45 raiding"), nil, "known activities only")
    reset()
    slash("available 45 quests, dungeons")
    flush()
    local v = sentKind("GA:2^V^")
    eq(#v, 1, "sent"); assert(v[1].text:match("%^45~quests dungeons$"), v[1].text)
    reset()
    slash("available clear")
    flush()
    assert(sentKind("GA:2^V^")[1].text:match("%^0~$"), "cleared")
    eq(GSH.mine.avail, nil, "mine gone")
end)

---------------------------------------------------------------------------
-- 9257 Group role preference cards
---------------------------------------------------------------------------
test("9257 roles are only what each player picked, never guessed", function()
    fresh()
    GA:Receive("1^H^9.0.0,1,2", "Anna", "PARTY")
    E.Party.members.Anna = { guideId = "x", idx = 1, total = 5, level = 18, time = now }
    local rows = GSH.RoleCards(nil, { "Anna" }, GA.members)
    eq(rows[1], "You: hasn't picked a role", "even as a Warrior")
    eq(rows[2], "Anna: hasn't picked a role", "nothing guessed")
    eq(GA:Receive(msg("Y", "healer"), "Anna", "PARTY"), true)
    eq(GSH.RoleCards(nil, { "Anna" }, GA.members)[2], "Anna: healer")
    eq(GA:Receive(msg("Y", "wizard"), "Bo", "PARTY"), false, "unknown role refused")
    eq(GA:Receive(msg("Y", "tank tank"), "Bo", "PARTY"), false, "repeated role refused")
    reset()
    slash("role tank healer")
    flush()
    local y = sentKind("GA:2^Y^")
    eq(#y, 1); assert(y[1].text:match("%^tank healer$"), y[1].text)
    E.Party.members = {}
end)

---------------------------------------------------------------------------
-- 9258 Party objective completion acknowledgments
---------------------------------------------------------------------------
test("9258 confirmations are kept apart from shared progress", function()
    fresh()
    eq(GA:Receive("1^O^10:3:0", "Anna", "PARTY"), true, "progress: done")
    local p = GSH.Progress(GA.members.Anna, 10)
    eq(p.seen, "has done it"); eq(p.confirmed, false, "progress is not a confirmation")
    eq(GA:Receive(msg("K", "11"), "Anna", "PARTY"), true, "a confirmation")
    p = GSH.Progress(GA.members.Anna, 11)
    eq(p.seen, nil, "no progress invented"); eq(p.confirmed, true)
    eq(GA.members.Anna.shared[11], nil, "shared progress untouched")
    eq(GA.members.Anna.shared[10].s, 3, "still as shared")
    eq(GA:Receive(msg("K", "x"), "Anna", "PARTY"), false, "bad quest refused")
    out = {}
    slash("done")
    assert(heard("Anna: progress shows has done it; not confirmed"), "apart")
    assert(heard("Anna: progress shows nothing shared; confirmed done"), "apart")
    reset()
    slash("done 10")
    flush()
    eq(#sentKind("GA:2^K^"), 1, "sent")
end)

---------------------------------------------------------------------------
-- 9259 Shared data revoke controls
---------------------------------------------------------------------------
test("9259 revoke stops sharing, takes back what's waiting and clears what you hold", function()
    fresh()
    E:SetSetting("partyLootShare", true)
    GP.Store().fields = { level = true }
    GA:Receive(msg("P", "level:18"), "Anna", "PARTY")
    GA:Receive(msg("X", "10"), "Anna", "PARTY")
    fire("CHAT_MSG_ADDON", "AetherGuide", "GL:" .. "v1z1^1^1^" .. "1^W^Camp~1429,3000,3000,cave", "PARTY", "Bo")
    eq(#GX.offers, 1, "a places offer waits")
    reset()
    combat = true
    GA:Send("O", "10:1:0", true)
    eq(Comms:QueueLength(), 1, "held in combat")
    out = {}
    slash("revoke")
    for _, k in ipairs(GSH.SHARE_SETTINGS) do eq(E:GetSetting(k) == true, false, k .. " off") end
    eq(next(GP.Store().fields), nil, "snapshot fields cleared")
    eq(next(GA.members), nil, "received data cleared")
    eq(#GSH.offers, 0, "offers cleared"); eq(#GX.offers, 0, "places cleared")
    assert(heard("1 messages still waiting"), "told what was taken back")
    assert(heard("can't be taken back from their screens"), "limitations explained")
    combat = false
    flush()
    eq(#sentKind("GA:1^O^"), 0, "the waiting message never went")
    eq(#sentKind("GA:2^U^"), 1, "the group was asked to forget")
    reset()
    slash("snapshot send")
    flush()
    eq(#sent, 0, "nothing goes out afterwards")
end)

test("9259 a forget request clears what that player sent", function()
    fresh()
    GA:Receive(msg("P", "level:18"), "Anna", "PARTY")
    GA:Receive(msg("V", "30~quests"), "Anna", "PARTY")
    GA:Receive(msg("Y", "tank"), "Anna", "PARTY")
    GA:Receive(msg("X", "10"), "Anna", "PARTY")
    GA:Receive(msg("X", "11"), "Bo", "PARTY")
    eq(GA:Receive(msg("U", ""), "Anna", "PARTY"), true, "taken in")
    local m = GA.members.Anna
    eq(m.snapshot, nil); eq(m.avail, nil); eq(m.roles, nil)
    eq(#GSH.offers, 1, "only Bo's offer stays"); eq(GSH.offers[1].sender, "Bo")
    assert(heard("Anna stopped sharing"), "told")
end)

H.done()
