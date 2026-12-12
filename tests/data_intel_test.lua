-- 8.0 phase 24, Aether Data Intelligence: entity sources and links (8231),
-- conflicts (8232), data profiles (8233), the missing queue (8234), step
-- confidence on the tracker (8235), comparing spots (8236), history (8237),
-- corrections (8238), affected guides (8239) and coverage (8240).
-- Run from the repo root: lua5.1 tests/data_intel_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function has(text, part, what) if not tostring(text):find(part, 1, true) then error((what or "text") .. ": no '" .. part .. "' in " .. tostring(text), 2) end end
print("AetherGuide: data intelligence")

function UnitName(u) if u == "player" then return "Thalwyn", "Silvermoon" end if u == "npc" then return "Ender Bob" end end
UI.login()
-- The game knows nothing of these made-up quests.
do
    local title = C_QuestLog.GetTitleForQuestID
    C_QuestLog.GetTitleForQuestID = function(q) if q >= 990000 then return nil end return title(q) end
end

local DS, DI, DV, Leg = E.DataSources, E.DataIntel, E.DataIntelView, E.DataLayer

local function Capture(fn)
    local out = {}
    local oldPrint, oldSay = print, E.Print
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end; out[#out + 1] = table.concat(t, " ") end
    E.Print = function(_, text) out[#out + 1] = tostring(text) end
    local ok, err = pcall(fn)
    print, E.Print = oldPrint, oldSay
    if not ok then error(err, 2) end
    return table.concat(out, "\n")
end

-- Test data: two guides that place one quest differently, NPC data that
-- disagrees on the hand-in, a quest with no spot anywhere.
E.questNames[990001] = "Test Quest"
E.questLevels[990001] = { 12, 10 }
E.ReferenceWorld.npcs = {
    [55501] = { name = "Giver Ann", minLevel = 10, questStarts = { 990001 }, questEnds = {}, spawns = "1436,50.2,50.1" },
    [55502] = { name = "Ender Bob", minLevel = 12, questStarts = {}, questEnds = { 990001 }, spawns = "1436,30,30" },
    [55503] = { name = "Wolf", minLevel = 5, questStarts = {}, questEnds = {}, spawns = "1436,10,10;1436,20,20;1436,30,30;1436,40,40;1436,50,50" },
}
local gA = { id = "zz_data_a", title = "Data A", faction = "Alliance", category = "Test", steps = {
    { action = "ACCEPT", questId = 990001, zoneMapId = 1436, x = 50, y = 50, note = "a" },
    { action = "COMPLETE", questId = 990001, zoneMapId = 1436, x = 45, y = 45, object = 777, objectName = "Crate", note = "b" },
    { action = "COMPLETE", questId = 990001, zoneMapId = 1436, x = 46, y = 46, item = 888, itemName = "Box", note = "c" },
    { action = "TURNIN", questId = 990001, zoneMapId = 1436, x = 60, y = 60, note = "d" },
    { action = "FLY", zoneMapId = 1436, x = 40, y = 40, note = "e" },
} }
local gB = { id = "zz_data_b", title = "Data B", faction = "Alliance", category = "Test", steps = {
    { action = "ACCEPT", questId = 990001, zoneMapId = 1436, x = 70, y = 70, note = "a" },
    { action = "ACCEPT", questId = 990002, zoneMapId = 1436, note = "f" },
    { action = "TURNIN", questId = 990002, zoneMapId = 1436, note = "g" },
    { action = "FLY", zoneMapId = 1436, x = 40.5, y = 40.2, note = "h" },
} }
assert(E:RegisterGuide(gA)); assert(E:RegisterGuide(gB))

test("loads without errors, and every source is registered", function()
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
    local set = {}
    for _, s in ipairs(E:EntitySources()) do set[s] = true end
    for _, s in ipairs({ "routes", "questnames", "npcdata", "pointref", "rewards", "dungeons", "professions", "verification", "game", "seen" }) do
        assert(set[s], "source " .. s)
    end
end)

test("8233 the client's interface picks the data profile; another profile can be chosen and undone", function()
    eq(E:DataProfile().id, "forever", "interface 16001")
    eq(Leg.profile, "forever")
    E:RegisterDataProfile({ id = "other", label = "Other" }); assert(E:SetDataProfile("other")); eq(Leg.profile, "other")
    eq(E:SetDataProfile("nonsense"), false, "unknown profile")
    assert(E:SetDataProfile(nil)); eq(Leg.profile, "forever", "back to the client's own")
    assert(E:RegisterDataProfile({ id = "ptr", label = "Test realm", min = 20000, max = 20999 }))
    eq(E:DataProfile().id, "forever", "still this client")
end)

test("8231 the index and one merged quest: guides, quest list and NPC data", function()
    local ix = DS:Index(true)
    assert(ix.quests[990001] and ix.quests[990002], "both quests indexed")
    eq(ix.quests[990001].uses, 5)
    local r = E:Entity("quest", 990001)
    eq(r.name, "Test Quest"); eq(r.level, 12); eq(r.minLevel, 10)
    eq(r.map, 1436); eq(r.x, 50, "the first guide's spot (a tie goes to the first seen)")
    eq(r.giver, 55501); eq(r.turnIn, 55502)
    eq(r.conflicts.endX, true, "NPC data puts the hand-in elsewhere")
    eq(E:Entity("npc", 55501).name, "Giver Ann"); eq(E:Entity("npc", 55501).x, 50.2)
    eq(E:Entity("npc", 55503).x, nil, "a roaming NPC has no single spot")
    eq(E:Entity("npc", 55503).spawnCount, 5)
    eq(E:Entity("object", 777).name, "Crate"); eq(E:Entity("item", 888).name, "Box")
end)

test("8231 relationships both ways", function()
    local rel = {}
    for _, l in ipairs(E:EntityLinks("quest", 990001)) do rel[l.rel .. ":" .. tostring(l.id)] = true end
    assert(rel["giver:55501"] and rel["turnIn:55502"] and rel["object:777"] and rel["item:888"] and rel["zone:1436"], "quest links")
    local n = E:EntityLinks("npc", 55502)
    eq(n[1].rel, "takes"); eq(n[1].id, 990001)
    local i = E:EntityLinks("item", 888)
    eq(i[1].rel, "usedBy"); eq(i[1].id, 990001)
    eq(#E:EntityLinks("quest", 424242), 0, "unknown quest: nothing")
    local zl = E:EntityLinks("zone", 1436)
    assert(#zl >= 2, "a zone lists its quests")
end)

test("8232 conflicts: guides that disagree and sources that disagree", function()
    local list, total = E:EntityConflicts({ kind = "quest" })
    local c
    for _, x in ipairs(list) do if x.id == 990001 then c = x end end
    assert(c, "quest 990001 listed (" .. total .. ")")
    local f = {}
    for _, x in ipairs(c.fields) do f[x.field] = x end
    assert(f.place and f.place.guides, "the two guides' pickup spots")
    assert(f.endPlace, "hand-in: guides vs NPC data")
    local words = {}
    for _, v in ipairs(f.endPlace.values) do words[#words + 1] = v.source .. "=" .. v.value end
    has(table.concat(words, ","), "npcdata=1436 30.0, 30.0")
    local _, n0 = E:EntityConflicts({ limit = 0 })
    assert(n0 >= 1, "the total counts past the limit")
end)

test("8234 the missing queue: no name, no hand-in spot", function()
    local list = E:MissingEntities({ kind = "quest" })
    local m
    for _, x in ipairs(list) do if x.id == 990002 then m = x end end
    assert(m, "quest 990002 needs work")
    local why = table.concat(m.why, ",")
    has(why, "noName"); has(why, "noPickup"); has(why, "noHandIn")
    for _, x in ipairs(list) do assert(x.id ~= 990001 or not table.concat(x.why, ","):find("noName"), "990001 has a name") end
end)

test("8236 comparing spots: groups, the best one and a flag", function()
    local res = E:ComparePositions("quest", 990001)
    eq(res.best.x, 50, "guides + NPC data beat one guide")
    eq(res.flagged, true, "the other guide disagrees")
    eq(#res.groups, 2)
    local e = E:ComparePositions("quest", 990001, "end")
    eq(e.best.x, 60, "the guide is trusted over NPC data"); eq(e.flagged, true)
    assert(e.best.confidence < 0.8, "a close second makes it less sure")
    local wolf = E:ComparePositions("npc", 55503)
    eq(wolf.flagged, false, "spawns of a roaming NPC don't disagree")
    local none = E:ComparePositions("quest", 990002)
    eq(none.best, nil, "nothing to compare")
end)

test("8239 the guides and steps that use something", function()
    local used, total = E:GuidesUsing("quest", 990001)
    eq(total, 5); eq(used[1].guide, "zz_data_a"); eq(#used[1].steps, 4)
    local giver = E:GuidesUsing("npc", 55501)
    eq(#giver, 2, "both guides take the quest from her")
    eq(giver[1].steps[1], 1)
    local ender = E:GuidesUsing("npc", 55502)
    eq(ender[1].guide, "zz_data_a"); eq(ender[1].steps[1], 4)
    local placeId
    for id in pairs(DS.PlaceById(DS.index)) do if id:match("^FLY:1436:A:40") then placeId = id end end
    assert(placeId, "the flight master is one place")
    local fly = E:GuidesUsing("place", placeId)
    eq(#fly, 2, "both guides' flight steps")
    local aff = E:AffectedGuides({ { kind = "quest", id = 990001 }, { kind = "quest", id = 990002 } })
    eq(aff[1].guide, "zz_data_a"); eq(aff[2].guide, "zz_data_b"); eq(#aff[2].because, 2)
    eq(#E:GuidesUsing("weird", 1), 0)
end)

test("8240 coverage by kind, zone and profession", function()
    local cov = E:EntityCoverage()
    local q
    for _, k in ipairs(cov.kinds) do if k.kind == "quest" then q = k end end
    assert(q.total >= 2 and q.named >= 1 and q.placed >= 1)
    local zone
    for _, z in ipairs(cov.zones) do if z.map == 1436 then zone = z end end
    assert(zone and zone.quests >= 2, "Westfall's quests")
    local text = table.concat(DV.CoverageLines(cov), "\n")
    has(text, "WHITE8X8", "bars")
end)

test("8235 a hand-in the sources disagree on gets ~ and a line; a sure pickup doesn't", function()
    local turnin, accept = gA.steps[4], gA.steps[1]
    eq(DV.StepLevel(turnin), "estimated")
    local realActive = E.GetActiveStep
    E.GetActiveStep = function() return turnin, 4, gA end
    local key, text = E:DistanceMark(120, "120 yds")
    eq(text, "~120 yds"); eq(key, "120~")
    local k2, t2 = E:DistanceMark("Westfall", "Westfall")
    eq(t2, "Westfall", "a zone name isn't marked")
    has(DV.NoteLine(turnin), "Estimated")
    E:SetSetting("stepConfidence", true)
    eq(DV.NoteLine(turnin), nil, "the step confidence line already says it")
    E:SetSetting("stepConfidence", false)
    E.GetActiveStep = function() return gB.steps[2], 2, gB end
    eq(select(2, E:DistanceMark(80, "80 yds")), "80 yds", "no spot to judge: no mark")
    E:SetSetting("dataConfidenceHints", false)
    E.GetActiveStep = function() return turnin, 4, gA end
    eq(select(2, E:DistanceMark(120, "120 yds")), "120 yds", "hints off")
    eq(DV.NoteLine(turnin), nil)
    E:SetSetting("dataConfidenceHints", true)
    E.GetActiveStep = realActive
    eq(DV.NoteLine(gA.steps[5]), nil, "not a quest step")
end)

test("what you saw: off by default, kept when on, capped, and used as a source", function()
    eq(E:GetSetting("learnNpcPlaces"), false, "off by default")
    local realGUID, realQ = UnitGUID, GetQuestID
    UnitGUID = function(u) if u == "npc" then return "Creature-0-1-2-3-55502-0000AAAA" end return "Player-1-1" end
    GetQuestID = function() return 990001 end
    DV.Saw("QUEST_COMPLETE")
    eq(AetherGuideDB.dataSightings, nil, "nothing kept while off")
    E:SetSetting("learnNpcPlaces", true)
    DV.Saw("QUEST_COMPLETE")
    local t = AetherGuideDB.dataSightings
    assert(t["npc:55502"] and t["qe:990001"], "the NPC and the hand-in")
    eq(t["npc:55502"].name, "Ender Bob"); eq(t["npc:55502"].m, 1429)
    DV.Saw("QUEST_COMPLETE")
    eq(t["npc:55502"].n, 2, "the same spot counts up")
    local r = E:Entity("quest", 990001)
    eq(r.sources.endX[#r.sources.endX].source, "seen")
    -- Another profile's sighting is left out.
    t["npc:55501"] = { m = 1436, x = 1, y = 1, n = 1, at = 1, b = "other" }
    E:ForgetEntities()
    for _, v in ipairs(E:Entity("npc", 55501).sources.x) do assert(v.source ~= "seen", "another build's sighting used") end
    for i = 1, DS.SEEN_CAP + 5 do DS:AddSighting("npc:" .. (700000 + i), { m = 1, x = i % 90, y = 1 }) end
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    eq(n, DS.SEEN_CAP, "capped")
    UnitGUID = function(u) if u == "npc" then return "Player-1-00000002" end return "Player-1-1" end
    local before = n
    DV.Saw("GOSSIP_SHOW")
    n = 0; for _ in pairs(t) do n = n + 1 end
    eq(n, before, "players are never kept")
    UnitGUID, GetQuestID = realGUID, realQ
    E:SetSetting("learnNpcPlaces", false)
    AetherGuideDB.dataSightings = nil
end)

test("8238 corrections: sightings that disagree, wrong-place reports and notes, without your name", function()
    AetherGuideDB.dataSightings = { ["qe:990001"] = { m = 1436, x = 30.2, y = 30.1, n = 3, at = 1, b = "forever", npc = 55502, name = "Ender Bob" },
                                    ["npc:55501"] = { m = 1436, x = 50.1, y = 50.1, n = 1, at = 1, b = "forever", name = "Giver Ann" } }
    AetherGuideDB.reports = { { reason = "place", guide = "zz_data_a", step = 1, questId = 990001, action = "ACCEPT",
                                map = 1436, x = 51, y = 50, note = "Thalwyn says |cffff0000look|r here", level = 12, race = "Human", class = "Mage" } }
    assert(DI:AddCorrection("quest", 990001, "Thalwyn of SILVERMOON: the giver |Hitem:1|h[link]|h stands by the well"))
    eq(DI:AddCorrection("quest", 990001, "   "), nil, "an empty note")
    E:ForgetEntities()
    local text, n = E:CorrectionText()
    eq(n, 3, text)
    has(text, "AGFIX 1 | quest 990001 | handin | data 1436 60.0, 60.0 (routes) | seen 1436 30.2, 30.1 x3 | profile forever | agrees npcdata")
    has(text, "AGFIX 1 | step zz_data_a #1 | place | step 1436 50.0, 50.0 | stood 1436 51.0, 50.0")
    has(text, "(name) of (name): the giver [link] stands by the well")
    assert(not text:find("Thalwyn") and not text:lower():find("silvermoon"), "no character or realm name")
    assert(not text:find("Human") and not text:find("Mage"), "no race or class")
    assert(not text:find("|c", 1, true), "no colour codes")
    assert(not text:find("Giver Ann", 1, true), "a sighting that agrees isn't listed")
    for i = 1, DI.CORRECTIONS_CAP + 3 do DI:AddCorrection("npc", i, "note " .. i) end
    eq(#AetherGuideDB.dataCorrections, DI.CORRECTIONS_CAP, "capped")
    AetherGuideDB.dataSightings, AetherGuideDB.reports, AetherGuideDB.dataCorrections = nil, nil, nil
end)

test("8237 history: one entry per version, changes between versions, bounded", function()
    AetherGuideDB.dataHistory = nil
    local first, ch = DI:RecordHistory(false)
    assert(first and first.count > 0); eq(#ch, 0, "nothing to compare with yet")
    eq(DI:RecordHistory(false), nil, "same version: nothing new")
    -- A new version moves the pickup.
    local realVersion = E.PRODUCT_VERSION
    E.PRODUCT_VERSION = "9.9.9"
    E:UnregisterGuide("zz_data_b")
    gB.steps[1].x = 72
    assert(E:RegisterGuide(gB))
    E:UnregisterGuide("zz_data_a")
    gA.steps[1].x = 52
    assert(E:RegisterGuide(gA))
    local second, changes = DI:RecordHistory(false)
    assert(second, "a new version")
    local c
    for _, x in ipairs(changes) do if x.id == 990001 then c = x end end
    assert(c, "the moved quest is a change")
    eq(c.what, "place"); has(c.now, "1436 52.0, 50.0")
    local h = E:DataHistory()
    eq(#h.versions, 2)
    local aff = E:AffectedGuides({ { kind = c.kind, id = c.id } })
    eq(#aff, 2, "both guides are affected")
    for _ = 1, DI.HISTORY_VERSIONS + 4 do E.PRODUCT_VERSION = E.PRODUCT_VERSION .. "x"; DI:RecordHistory(false) end
    eq(#E:DataHistory().versions, DI.HISTORY_VERSIONS, "versions capped")
    for i = 1, DI.HISTORY_CHANGES + 10 do table.insert(AetherGuideDB.dataHistory.changes, { at = 1, kind = "quest", id = i }) end
    E.PRODUCT_VERSION = "10"
    DI:RecordHistory(false)
    assert(#AetherGuideDB.dataHistory.changes <= DI.HISTORY_CHANGES, "changes capped")
    E.PRODUCT_VERSION = realVersion
    local sigs = DI.ParseSigs(DI.EncodeSigs({ [1] = "a.b", ["FLY:1:A:1,2"] = "0.c" }))
    eq(sigs[1], "a.b"); eq(sigs["FLY:1:A:1,2"], "0.c")
end)

test("/ag studio data: every screen opens, and /ag studio keeps its other tools", function()
    local studio = E.slashCommands.studio.fn
    for _, cmd in ipairs({ "data", "data conflicts", "data missing quest", "data coverage", "data compare quest 990001",
                           "data compare quest 990001 end", "data used npc 55501", "data links quest 990001", "data history",
                           "data export", "data profile", "data profile classic", "data profile auto", "data compare",
                           "data note quest 990001 by the well", "data nonsense" }) do
        local ok, err = pcall(Capture, function() studio(cmd) end)
        assert(ok, cmd .. ": " .. tostring(err))
    end
    eq(Leg.profile, "forever")
    has(Capture(function() studio("data nonsense") end), "/ag studio data")
    has(Capture(function() studio("") end), "/ag studio data", "the studio's help lists it")
    has(Capture(function() studio("data compare") end), "quest 123")
    Capture(function() studio("data clear") end)
    eq(AetherGuideDB.dataCorrections, nil); eq(AetherGuideDB.dataHistory, nil)
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
end)

test("a broken or missing piece of data doesn't break anything", function()
    E.ReferenceWorld.npcs[55504] = { name = "Odd", spawns = "garbage" }
    eq(E:Entity("npc", 55504).x, nil)
    eq(#DS.ParseSpawns(nil), 0)
    eq(DS.SpawnCount(""), 0)
    eq(E:ComparePositions("npc", 99999999).best, nil)
    eq(#E:EntityLinks("object", 99999999), 0)
    local saved = E.ReferenceWorld.npcs
    E.ReferenceWorld.npcs = nil
    local realData = E.ReferenceWorld.Data
    E.ReferenceWorld.Data = nil
    E:ForgetEntities(); DS.reverse = nil
    eq(E:Entity("quest", 990001).giver, nil, "no NPC data: no giver")
    E.ReferenceWorld.npcs, E.ReferenceWorld.Data = saved, realData
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
