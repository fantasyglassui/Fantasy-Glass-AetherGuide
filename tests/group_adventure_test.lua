-- 8.3 phase 12, group and social adventure tools (GroupAdventure.lua,
-- GroupPlans.lua, GroupExchange.lua): opt-in sharing over one versioned,
-- size-limited, throttled channel that checks everything it takes in.
-- Run from the repo root: lua5.1 tests/group_adventure_test.lua
local now = 1000
function GetTime() return now end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
function IsInGroup(cat) if cat == 2 then return false end return true end
local party = { "Anna", "Bo" }
local levels = { player = 20, party1 = 18, party2 = 30 }
function GetNumSubgroupMembers() return #party end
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
    SendAddonMessage = function(prefix, text, channel, target) sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = target } end,
}
AetherGuideDB = { importedGuides = {}, recordedGuides = {}, myPins = {} }
AetherGuideCharDB = {}
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "Importer.lua", "RouteCodec.lua",
    "Recorder.lua", "Comms.lua", "Party.lua", "Mentor.lua", "RouteEditor.lua", "RouteCompare.lua", "GuideStudio.lua",
    "GuideQuality.lua", "EngineeringAudit.lua", "Ascension.lua", "StudioPro.lua", "StudioPublish.lua", "DataLayer.lua",
    "MyPins.lua", "DungeonSync.lua", "GroupAdventure.lua", "GroupPlans.lua", "GroupExchange.lua" })
local test, eq, fire, E = H.test, H.eq, H.fire, H.Engine
local GA, GP, GX, Comms = E.GroupAdventure, E.GroupPlans, E.GroupExchange, E.Comms
function UnitLevel(unit) return levels[unit] or 1 end
C_Map.GetMapInfo = function(m) if m == 1429 then return { name = "Elwynn Forest" } end end
realPrint("AetherGuide 8.3 group and social adventure tools")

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
local function from(sender, text, channel) fire("CHAT_MSG_ADDON", "AetherGuide", text, channel or "PARTY", sender) end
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

-- Quest facts for the requirement checks: 10 (level 5, Alliance), 11 (level 6, needs 10), 12 (Horde), 13 (level 40).
E.QuestIntel = { Ref = function(q)
    local t = { [10] = { level = 5, side = "A", pre = {} }, [11] = { level = 6, side = "A", pre = { 10 } },
        [12] = { level = 5, side = "H", pre = {} }, [13] = { level = 40, pre = {} } }
    return t[q]
end }
E.QuestLevel = function(_, q) local t = { [10] = { 6, 5 }, [11] = { 8, 6 }, [13] = { 42, 40 } }; local v = t[q]; if v then return v[1], v[2] end end
E.QuestTitle = function(_, q) return ({ [10] = "Wolves", [11] = "More wolves", [12] = "Orc things", [13] = "Dragons" })[q] end

---------------------------------------------------------------------------
test("off by default: nothing goes out and nothing is taken in", function()
    reset()
    eq(E:GetSetting("groupAdventureShare"), false, "master switch")
    for _, f in ipairs(GA.FEATURES) do eq(E:GetSetting(f.setting) == true, false, f.key .. " off") end
    fire("GROUP_ROSTER_UPDATE")
    eq(GA:Hello(true), false, "no hello")
    eq(select(1, GA:Send("H", "1,0", true)), false, "send refused")
    flush()
    eq(#sentKind("GA:"), 0, "nothing sent")
    from("Anna", "GA:1^H^8.3.0,1")
    eq(GA.members.Anna, nil, "nothing taken in")
end)

test("turning it on says hello with the version and what we take in", function()
    reset()
    slash("share on")
    assert(heard("is on"), "told")
    flush()
    local hello = sentKind("GA:1^H^")
    eq(#hello, 1, "one hello")
    eq(hello[1].channel, "PARTY", "group channel")
    eq(hello[1].text, "GA:1^H^" .. GA.EncodeHello(E.PRODUCT_VERSION, 0), "nothing taken in yet")
    reset()
    slash("share quests on")
    flush()
    local h = sentKind("GA:1^H^")
    assert(#h >= 1 and h[#h].text:match(",1,%d+$"), "quests bit: " .. tostring(h[#h] and h[#h].text))
    slash("share quests off")
end)

test("what arrives is checked: group, channel, size, format, rate", function()
    allOn()
    reset()
    GA.diag, GA.members = {}, {}
    eq(GA:Receive("1^H^8.3.0,1", "Zed", "PARTY"), false, "not in our group")
    eq(GA.diag.Zed.refused.outside, 1, "counted")
    eq(GA:Receive("1^H^8.3.0,1", "Anna", "WHISPER"), false, "whispers refused")
    eq(GA:Receive("1^H^8.3.0,1", "Anna", "PARTY"), true, "a good hello")
    eq(GA.members.Anna.version, "8.3.0", "version kept")
    eq(GA:Receive("1^Z^x", "Anna", "PARTY"), false, "unknown kind")
    eq(GA:Receive("1^Q^" .. string.rep("1,", 60), "Anna", "PARTY"), false, "too long for its kind")
    eq(GA.diag.Anna.refused.long, 1, "long counted")
    eq(GA:Receive("x^H^1", "Anna", "PARTY"), false, "unreadable")
    eq(GA:Receive("1^O^10:9:0", "Anna", "PARTY"), false, "bad state refused")
    eq(GA.diag.Anna.refused.invalid, 1, "invalid counted")
    eq(GA:Receive("1^W^t~1429,1,1,", "Anna", "PARTY"), false, "a long kind must come in pieces")
    -- A newer format: the hello is read, the rest is noted and skipped.
    eq(GA:Receive("3^H^9.9.0,3,3,extra", "Bo", "PARTY"), true, "newer hello read")
    eq(GA.members.Bo.newer, true, "noted as newer")
    eq(GA:Receive("3^O^10:1:0", "Bo", "PARTY"), false, "newer body skipped")
    eq(GA.diag.Bo.refused.newer, 1, "counted as newer")
    -- Flood: at most RATE_MAX in the window.
    local ok = 0
    for _ = 1, GA.RATE_MAX + 6 do if GA:Receive("1^H^8.3.0,1", "Anna", "PARTY") then ok = ok + 1 end end
    assert(ok < GA.RATE_MAX, "throttled after " .. ok)
    assert((GA.diag.Anna.refused.flood or 0) >= 6, "flood counted")
    now = now + GA.RATE_WINDOW + 1
    eq(GA:Receive("1^H^8.3.0,1", "Anna", "PARTY"), true, "fine again later")
end)

test("sending is throttled per kind and size-limited", function()
    allOn()
    reset()
    eq(GA:Send("Q", "10", false), true, "first")
    eq(select(1, GA:Send("Q", "11", false)), false, "too soon")
    now = now + GA.MIN_GAP
    eq(GA:Send("Q", "11", true), true, "asked: shorter wait")
    -- What you share waits for its turn, and only the newest goes.
    eq(GA:Send("M", "1:1", false), true, "first")
    eq(GA:Send("M", "1:2", false), true, "queued")
    eq(GA:Send("M", "1:3", false), true, "replaces the queued one")
    eq(GA.pending.M.body, "1:3", "newest waits")
    flush()
    local m = sentKind("GA:1^M^")
    eq(#m, 2, "two went out")
    eq(m[2].text, "GA:1^M^1:3", "the newest")
    eq(select(1, GA:Send("M", string.rep("9", 300), true)), false, "too big")
end)

---------------------------------------------------------------------------
test("8111 shared objectives: picked quests go out as numbers only", function()
    allOn()
    reset()
    H.onQuest[10] = true
    H.objectives[10] = { { text = "Wolf pelt: 3/8", type = "item", finished = false, numFulfilled = 3, numRequired = 8 } }
    slash("objectives add 10")
    assert(heard("shared with your group"), "told")
    eq(GP.Store().quests[1], 10, "kept")
    flush()
    local o = sentKind("GA:1^O^")
    eq(#o, 1, "sent")
    eq(o[1].text, "GA:1^O^10:1:0:3/8", "state and counts, no text")
    -- The receiving side.
    eq(GA:Receive("1^O^10:1:0:3/8,11:0:1", "Anna", "PARTY"), true, "taken in")
    eq(GA.members.Anna.shared[10].objs[1].h, 3, "counts")
    out = {}
    slash("objectives")
    assert(heard("Anna shares:"), "listed")
    assert(heard("in their log (3/8)"), "their progress")
    slash("objectives remove 10")
    eq(#GP.Store().quests, 0, "removed")
    H.onQuest[10] = nil
end)

test("8111 quest records: encode and decode, and refuse malformed ones", function()
    local recs = { { q = 10, s = 1, e = 0, objs = { { h = 1, n = 2 }, { h = 0, n = 1 } } }, { q = 11, s = 0, e = 3 } }
    local body = GP.EncodeQuests(recs, 230)
    eq(body, "10:1:0:1/2;0/1,11:0:3", "encoded")
    local back = GP.DecodeQuests(body)
    eq(back[11].e, 3, "decoded")
    eq(#back[10].objs, 2, "objectives")
    eq(GP.DecodeQuests("10:1:0,10:1:0"), nil, "duplicate")
    eq(GP.DecodeQuests("0:1:0"), nil, "quest 0")
    eq(GP.DecodeQuests("10:1:9"), nil, "bad eligibility")
    eq(GP.DecodeQuests("10:1:0:99999/1"), nil, "count too big")
    eq(GP.DecodeQuests("10:1:0:1/1;1/1;1/1;1/1;1/1;1/1;1/1"), nil, "too many objectives")
    eq(GP.DecodeQuests("1:0:0,2:0:0,3:0:0", 2), nil, "too many quests")
    eq(GP.DecodeQuests("10:1:0;"), nil, "junk")
    -- Too many to fit: cut, never over the limit.
    local many = {}
    for i = 1, 40 do many[i] = { q = 100000 + i, s = 1, e = 0, objs = { { h = 1, n = 9 } } } end
    assert(#GP.EncodeQuests(many, 230) <= 230, "fits")
end)

test("8112 compatibility: requirements worked out on each side", function()
    local ctx = { level = 5, side = "A", done = function(q) return q == 99 end, onQuest = function() return false end,
        ready = function() return false end, objectives = function() return {} end,
        questLevel = function(q) return E:QuestLevel(q) end }
    eq(GP.Eligible(10, ctx), 1, "can take")
    eq(GP.Eligible(11, ctx), 2, "too low")
    ctx.level = 10
    eq(GP.Eligible(11, ctx), 3, "needs 10 first")
    eq(GP.Eligible(12, ctx), 4, "other faction")
    eq(GP.Eligible(5555, ctx), 0, "not known")
    eq(GP.Record(99, ctx).s, 3, "done")
    local rows = GP.Compare({ [10] = { q = 10, s = 1, e = 0 } }, {
        { name = "Anna", m = { shared = { [10] = { q = 10, s = 0, e = 1 } } } },
        { name = "Bo", m = { answers = { [10] = { q = 10, s = 2, e = 0 } } } },
    }, { 10 })
    eq(#rows, 1, "one quest")
    eq(rows[1].together, true, "everyone can do it")
    rows = GP.Compare({}, { { name = "Anna", m = { shared = { [11] = { q = 11, s = 0, e = 2 } } } } }, {})
    eq(rows[1].can, 0, "nobody known can")
    eq(rows[1].together, false, "not together")
    local lines = GP.CompareLines(rows[1])
    assert(lines[3]:find("needs a higher level", 1, true), lines[3])
end)

test("8112 asking the group: answers only from those who share quests", function()
    allOn()
    reset()
    slash("quests 10")
    flush()
    eq(#sentKind("GA:1^Q^10"), 1, "asked")
    -- Someone asks us: we answer with what our add-on works out.
    reset()
    eq(GA:Receive("1^Q^10,13", "Anna", "PARTY"), true, "question understood")
    flush()
    local r = sentKind("GA:1^R^")
    eq(#r, 1, "answered")
    eq(r[1].text, "GA:1^R^10:0:1,13:0:2", "can take 10, too low for 13")
    reset()
    E:SetSetting("groupShareQuests", false)
    eq(GA:Receive("1^Q^10", "Anna", "PARTY"), true, "still understood")
    flush()
    eq(#sentKind("GA:1^R^"), 0, "but not answered while quest sharing is off")
    E:SetSetting("groupShareQuests", true)
    eq(GA:Receive("1^R^10:0:2", "Bo", "PARTY"), true, "answer taken in")
    eq(GA.members.Bo.answers[10].e, 2, "kept")
    eq(GA:Receive("1^Q^abc", "Anna", "PARTY"), false, "bad question refused")
end)

---------------------------------------------------------------------------
test("8113 planner: what suits everyone", function()
    local ideas = GP.Plan({
        levels = { You = 20, Anna = 18, Bo = 21 },
        rows = { { q = 10, can = 3, people = { {}, {}, {} }, together = true }, { q = 11, can = 2, people = { {}, {}, {} } } },
        dungeons = { { name = "The Deadmines", min = 16, max = 24 }, { name = "Wailing Caverns", min = 19, max = 25 }, { name = "Scholomance", min = 55, max = 60 } },
        expedition = { { e = { name = "Swift horse" }, who = { "You", "Anna" } } },
        mats = { { name = "Anna", id = 2840, need = 10, have = 4 }, { name = "Bo", id = 2841, need = 1, have = 0 } },
        sameRoute = { "Anna" }, routeTitle = "Elwynn",
        prep = { { name = "Bo", left = 2 } },
    })
    local text = {}
    for _, i in ipairs(ideas) do text[#text + 1] = i.text end
    local all = table.concat(text, "\n")
    assert(text[1]:find("Bo has 2 things", 1, true), text[1])
    assert(text[2]:find("Do Wolves together", 1, true), text[2])
    assert(all:find("The Deadmines (levels 16-24)", 1, true), "fits all")
    assert(not all:find("Wailing Caverns", 1, true), "18 is below 19")
    assert(not all:find("Scholomance", 1, true), "far too high")
    assert(all:find("same route as Anna", 1, true), "same route")
    assert(all:find("Swift horse", 1, true), "collection")
    assert(all:find("which Anna needs 10 of", 1, true), "materials you hold")
    assert(not all:find("Bo needs", 1, true), "none held, no idea")
    assert(not all:find("far apart", 1, true), "close levels")
    ideas = GP.Plan({ levels = { You = 40, Anna = 12 } })
    assert(ideas[1] and ideas[1].text:find("far apart", 1, true), "spread noticed")
    eq(#GP.Plan({ levels = { You = 10 } }), 0, "alone: nothing")
end)

test("8113 planner from the game: /ag groupsync plan", function()
    allOn()
    reset()
    slash("plan")
    assert(heard("Ideas for your group") or heard("Nothing to suggest"), "answered")
end)

test("8114 preparation: who still has things to sort out", function()
    local gaps = GP.PrepGaps({ Anna = { met = 5, total = 5 }, Bo = { met = 3, total = 6 } })
    eq(#gaps, 1, "only Bo")
    eq(gaps[1].left, 3, "three left")
    reset()
    slash("ready")
    assert(heard("Preparation sharing"), "explains it's off or unavailable")
end)

---------------------------------------------------------------------------
test("8115 places: encode, check and decode", function()
    local body = GX.EncodePins("Herbs", { { mapId = 1429, x = 0.5, y = 0.25, note = "Peacebloom; by the | lake" }, { mapId = 0, x = 0.1, y = 0.1 } })
    eq(body, "Herbs~1429,5000,2500,Peacebloom by the lake", "bad place left out, note cleaned")
    local title, pins = GX.DecodePins(body)
    eq(title, "Herbs", "title")
    eq(#pins, 1, "one")
    eq(pins[1].y, 0.25, "y")
    eq(GX.DecodePins("T~1429,10001,1,"), nil, "off the map")
    eq(GX.DecodePins("T~0,1,1,"), nil, "map 0")
    eq(GX.DecodePins("T~1429,1,1,|Htexture"), nil, "codes in a note")
    eq(GX.DecodePins("T~1429,1,1"), nil, "missing field")
    eq(GX.DecodePins("no list"), nil, "no list")
    local many = {}
    for i = 1, GX.MAX_PINS + 1 do many[i] = "1429,1,1," end
    eq(GX.DecodePins("T~" .. table.concat(many, ";")), nil, "too many")
end)

test("8115 places: sent on request, kept only when accepted, never pushing yours out", function()
    allOn()
    reset()
    AetherGuideDB.myPins = { { mapId = 1429, x = 0.1, y = 0.1, note = "mine" }, { mapId = 1429, x = 0.2, y = 0.2, note = "two" } }
    slash("pins send 2 Camp")
    flush()
    local pieces = sentKind("GL:")
    eq(#pieces, 1, "one piece")
    assert(pieces[1].text:find("1^W^Camp~1429,2000,2000,two", 1, true), pieces[1].text)
    -- Receiving: feed the same pieces back from Anna.
    E:SetSetting("groupShareOffers", false)
    from("Anna", pieces[1].text)
    eq(GX:Offer("pins"), nil, "offers off: not kept")
    E:SetSetting("groupShareOffers", true)
    out = {}
    from("Anna", "GL:" .. "a1z1^1^1^" .. "1^W^Camp~1429,3000,3000,cave;1429,1000,1000,dup")
    assert(GX:Offer("pins"), "offer waiting")
    assert(heard("Anna sent you 2 places"), "told")
    eq(#AetherGuideDB.myPins, 2, "nothing added yet")
    E.MyPins.MAX = 3
    out = {}
    slash("pins accept")
    eq(#AetherGuideDB.myPins, 3, "added the new one")
    eq(AetherGuideDB.myPins[3].note, "cave", "with its note")
    assert(heard("1 you had already"), "duplicate skipped")
    E.MyPins.MAX = 40
    eq(GX:Offer("pins"), nil, "offer used")
    local added, full = GX.AddPins({ {}, {} }, { { mapId = 1429, x = 0.9, y = 0.9 } }, 2)
    eq(added, 0, "no room")
    eq(full, 1, "said so")
end)

---------------------------------------------------------------------------
local function route(id, extra)
    local g = { id = id, title = "Route " .. id, steps = { { action = "TRAVEL", zoneMapId = 1429, x = 10, y = 10, note = "Go" },
        { action = "TRAVEL", zoneMapId = 1429, x = 20, y = 20, note = "Go on" } } }
    for k, v in pairs(extra or {}) do g[k] = v end
    return g
end

test("8116 drafts: protected and pack routes are never sent", function()
    eq(GX.Shareable(route("a", { protected = true }), true), false, "protected")
    eq(GX.Shareable(route("a", { pack = "campaign" }), true), false, "pack")
    eq(GX.Shareable(route("a"), false), false, "not ours")
    eq(GX.Shareable(route("a", { generated = { kind = "draft" } }), false), true, "a generated draft")
    eq(GX.Shareable(route("a"), true), true, "ours")
    allOn()
    reset()
    local g = route("camp", { protected = true })
    assert(E:RegisterGuide(g))
    E:SelectGuide("camp", 1)
    out = {}
    slash("draft send")
    flush()
    eq(#sentKind("GL:"), 0, "nothing sent")
    assert(heard("protected"), "told why")
end)

test("8116 drafts: a revision of your own route goes out and updates the other copy", function()
    allOn()
    reset()
    local g = route("mine_route")
    local text = E:ExportGuideToString(g)
    assert(E:ImportGuideString(text, true))
    E:SelectGuide("mine_route", 1)
    slash("draft send")
    flush()
    local pieces = sentKind("GL:")
    assert(#pieces >= 1, "sent in pieces")
    -- Pretend Anna edited it and sends it back as the next revision.
    local edited = E:CopyRouteData(E:GetGuide("mine_route"))
    edited.steps[2].note = "Go further"
    edited.publish = { revision = 9, format = 1 }
    local body = "1^G^" .. E:ExportGuideToString(edited)
    reset()
    eq(GA:Receive(body, "Anna", "PARTY", true), true, "taken in")
    local o = GX:Offer("draft")
    assert(o, "offered")
    eq(o.rel.kind, "update", "an update of our copy")
    eq(E:GetGuide("mine_route").steps[2].note, "Go on", "not changed before accepting")
    slash("draft accept")
    -- 9.0 (9255): the first accept shows what changes; the second keeps it.
    eq(E:GetGuide("mine_route").steps[2].note, "Go on", "shown first, not replaced")
    slash("draft accept")
    eq(E:GetGuide("mine_route").steps[2].note, "Go further", "updated")
    local versions = AetherGuideDB.guideVersions and AetherGuideDB.guideVersions.mine_route
    assert(versions and #versions >= 1, "old copy kept as a version")
end)

test("8116 drafts: protected or pack routes that arrive are refused; same id as a pack route gets a new id", function()
    allOn()
    reset()
    local p = route("x1", { protected = true })
    eq(GA:Receive("1^G^" .. E:ExportGuideToString(p), "Anna", "PARTY", true), false, "protected refused")
    local q = route("x2", { pack = "campaign" })
    eq(GA:Receive("1^G^" .. E:ExportGuideToString(q), "Anna", "PARTY", true), false, "pack refused")
    eq(GA:Receive("1^G^AG2:nonsense", "Anna", "PARTY", true), false, "damaged refused")
    -- "camp" is a route we didn't make.
    local same = route("camp")
    eq(GA:Receive("1^G^" .. E:ExportGuideToString(same), "Bo", "PARTY", true), true, "taken in")
    eq(GX:Offer("draft", "Bo").rel.kind, "other", "not ours")
    slash("draft accept bo")
    eq(E:GetGuide("camp").protected, true, "the original stays")
    assert(E:GetGuide("camp_2"), "kept under a new id")
end)

---------------------------------------------------------------------------
test("8117 collection expeditions: goals two or more of you share", function()
    local data = { ["mount:item:1"] = { name = "Horse" }, ["pet:item:2"] = { name = "Cat" }, ["mount:item:3"] = { name = "Wolf" } }
    local rows = GP.Expedition({ "mount:item:1", "pet:item:2" }, {
        { name = "Anna", m = { goals = { "mount:item:1", "mount:item:3" } } },
        { name = "Bo", m = { goals = { "mount:item:1", "mount:item:3", "mount:item:404" } } },
    }, function(k) return data[k] end)
    eq(#rows, 2, "horse and wolf")
    eq(rows[1].key, "mount:item:1", "three of you first")
    eq(#rows[1].who, 3, "you, Anna, Bo")
    eq(rows[2].key, "mount:item:3", "wolf")
    eq(GP.DecodeGoals(GP.EncodeGoals({ "mount:rep:72:Human,Dwarf", "pet:item:2" })) [1], "mount:rep:72:Human,Dwarf", "round trip")
    eq(GP.DecodeGoals("ok;bad key"), nil, "a space is refused")
    eq(GP.DecodeGoals("a;a"), nil, "duplicates refused")
    allOn()
    reset()
    eq(GA:Receive("1^C^mount:item:1;mount:item:3", "Anna", "PARTY"), true, "taken in")
    eq(#GA.members.Anna.goals, 2, "kept")
end)

test("8118 materials: what you pick, and what of it the group holds", function()
    eq(GP.EncodeMats({ { id = 2840, n = 10 }, { id = 2589, n = 5 } }), "2840:10,2589:5", "encoded")
    local list = GP.DecodeMats("2840:10,2589:5")
    eq(list[2].n, 5, "decoded")
    eq(GP.DecodeMats("2840:0"), nil, "zero refused")
    eq(GP.DecodeMats("2840:10,2840:3"), nil, "duplicate refused")
    eq(GP.DecodeMats("x:1"), nil, "junk refused")
    local rows = GP.MaterialMatches({ { name = "Anna", m = { mats = list } } }, function(id) return id == 2589 and 7 or 0 end)
    eq(rows[1].id, 2589, "what you hold comes first")
    eq(rows[1].have, 7, "counted on our side")
    allOn()
    reset()
    slash("materials add 2840 12")
    eq(GP.Store().mats[1].n, 12, "kept")
    flush()
    eq(#sentKind("GA:1^M^2840:12"), 1, "sent")
    eq(GA:Receive("1^M^2589:5", "Anna", "PARTY"), true, "taken in")
    H.items[2589] = 9
    out = {}
    slash("materials")
    assert(heard("Anna needs 5"), "their need")
    assert(heard("you hold 9"), "what we hold")
    slash("materials clear")
    eq(#GP.Store().mats, 0, "cleared")
end)

test("8119 mentor tips: how to help a newer player", function()
    local lines = GP.MentorTips({ myLevel = 30, name = "Anna", level = 12, questId = 10, idx = 4, total = 50, title = "Elwynn",
        groupStep = true, mine = { q = 10, s = 3, e = 0 }, shared = { [10] = { q = 10, s = 1, e = 0, objs = { { h = 2, n = 5 } } } }, inGroup = false })
    local all = table.concat(lines, "\n")
    assert(all:find("step 4 of 50 of Elwynn", 1, true), "where they are")
    assert(all:find("You've done Wolves", 1, true), "you did it")
    assert(all:find("2/5", 1, true), "their progress")
    assert(all:find("meant for a group", 1, true), "group step")
    assert(all:find("18 levels above", 1, true), "level gap")
    assert(all:find("Invite them", 1, true), "not grouped")
    lines = GP.MentorTips({ myLevel = 12, name = "Bo", level = 11, questId = 10, mine = { q = 10, s = 1, e = 0 }, inGroup = true })
    eq(#lines, 1, "just the shared quest")
    assert(lines[1]:find("do it together", 1, true), lines[1])
    out = {}
    E.slashCommands.mentor.fn("tips")
    assert(#out > 0, "answered")
end)

---------------------------------------------------------------------------
test("8120 compatibility check: versions, switches and refused messages", function()
    eq(GA.CompareVersions("8.3.0", "8.2.9"), 1, "newer")
    eq(GA.CompareVersions("8.3", "8.3.0"), 0, "same")
    eq(GA.CompareVersions("8.10.0", "8.9.0"), 1, "numbers, not text")
    local lines = GA.Diagnose({
        on = true, channel = "PARTY", available = true, queue = 30, mine = { version = "8.3.0", mask = 1 + 2 },
        group = { "Anna", "Bo", "Cy", "Di" },
        members = { Anna = { version = "8.2.0", mask = 1, proto = 1 }, Bo = { version = "9.0.0", mask = 3, proto = 2, newer = true },
            Di = { version = "8.3.0", mask = 1 + 2 + 4 } },
        diag = { Anna = { refused = { flood = 3 } } },
        other = { dungeonSync = false },
    })
    local all = {}
    for _, l in ipairs(lines) do all[#all + 1] = l.text end
    all = table.concat(all, "\n")
    assert(all:find("30 messages are waiting", 1, true), "queue")
    assert(all:find("Anna has an older AetherGuide (8.2.0", 1, true), "older")
    assert(all:find("Anna doesn't take in: materials", 1, true), "switch mismatch")
    assert(all:find("Messages from Anna refused: 3 too many at once", 1, true), "refused")
    assert(all:find("Bo uses a newer sharing format", 1, true), "newer format")
    assert(all:find("Cy hasn't answered", 1, true), "no answer")
    assert(all:find("Di: same version", 1, true), "same")
    assert(all:find("Di shares collections, which you don't take in", 1, true), "their switch")
    assert(all:find("Dungeon sync is off", 1, true), "dungeon sync")
    lines = GA.Diagnose({ on = false, available = false })
    eq(#lines, 3, "off, unavailable, not grouped")
    reset()
    out = {}
    slash("check")
    assert(heard("Group sharing check"), "answers")
    flush()
    eq(#sentKind("GA:1^A^"), 1, "asks the group again")
end)

test("a question from the group is answered once, a moment later", function()
    allOn()
    reset()
    eq(GA:Receive("1^A^", "Anna", "PARTY"), true, "understood")
    flush()
    eq(#sentKind("GA:1^H^"), 1, "hello answered")
    eq(GA:Receive("1^A^x", "Anna", "PARTY"), false, "a question has no body")
end)

test("turning sharing off forgets what was shared and stops everything", function()
    allOn()
    reset()
    GA:Receive("1^H^8.3.0,1", "Anna", "PARTY")
    assert(GA.members.Anna, "known")
    slash("share off")
    eq(next(GA.members), nil, "forgotten")
    from("Anna", "GA:1^H^8.3.0,1")
    eq(next(GA.members), nil, "not taken in")
    reset()
    slash("objectives add 10")
    flush()
    eq(#sentKind("GA:"), 0, "nothing sent")
end)

test("old dungeon sync words still work", function()
    out = {}
    slash("")
    assert(heard("Group sync is"), "status")
end)

print = realPrint
H.done()
