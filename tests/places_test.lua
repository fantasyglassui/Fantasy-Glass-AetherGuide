-- Unexplored areas and history notes (Places.lua).
-- Run from the repo root: lua5.1 tests/places_test.lua
local H = dofile("tests/harness.lua")({ "Speech.lua", "Places.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local P = Engine.Places
print("Places tests")

local explored = {}
C_MapExplorationInfo = { GetExploredAreaIDsAtPosition = function(mapId, pos)
    local ids = {}
    for area, p in pairs(explored) do
        if math.abs(p[1] - pos.x) < 0.001 and math.abs(p[2] - pos.y) < 0.001 then ids[#ids + 1] = area end
    end
    return #ids > 0 and ids or nil
end }
C_Map.GetMapInfo = function(id) return ({ [1429] = { name = "Elwynn Forest", parentMapID = 1415 } })[id] end

AetherGuide:RegisterExplorationAreas(1429, {
    { area = 87, x = 42.0, y = 65.0, name = "Goldshire" },
    { area = 9, x = 48.0, y = 41.0, name = "Northshire Valley" },
    { area = "bad" },
})
AetherGuide:RegisterPlaceNotes({ [1429] = "A short note.", bad = 3 })

test("bad rows are skipped", function()
    eq(#P.areas[1429], 2, "two areas")
    eq(P.notes.bad, nil, "bad note")
end)

test("unexplored areas come from the game", function()
    local left, total = P:Unexplored(1429)
    eq(#left, 2, "none explored")
    eq(total, 2, "total")
    explored[87] = { 0.42, 0.65 }
    left = P:Unexplored(1429)
    eq(#left, 1, "one left")
    eq(left[1].name, "Northshire Valley", "which")
    eq(P:Unexplored(9999), nil, "no data")
end)

test("no exploration API: can't tell", function()
    local api = C_MapExplorationInfo
    C_MapExplorationInfo = nil
    eq(P:Unexplored(1429), nil, "nil")
    C_MapExplorationInfo = api
end)

test("a zone's note shows once per character", function()
    AetherGuideCharDB = AetherGuideCharDB or {}
    AetherGuideCharDB.placeNotesSeen = nil
    local out = {}
    local realPrint = print
    print = function(s) out[#out + 1] = s end
    fire("ZONE_CHANGED_NEW_AREA")
    fire("ZONE_CHANGED_NEW_AREA")
    print = realPrint
    eq(#out, 1, "shown once")
    eq(out[1]:find("A short note.", 1, true) ~= nil, true, "the note")
    eq(out[1]:find("Elwynn Forest", 1, true) ~= nil, true, "the zone name")
end)

test("read aloud only with the setting on", function()
    local said = {}
    C_VoiceChat = { SpeakText = function(_, text) said[#said + 1] = text end }
    P:ShowNote(1429, Engine:GetSetting("narratePlaceNotes"))
    eq(#said, 0, "off by default")
    Engine:SetSetting("narratePlaceNotes", true)
    local realPrint = print
    print = function() end
    P:ShowNote(1429, Engine:GetSetting("narratePlaceNotes"))
    print = realPrint
    eq(said[1], "A short note.", "spoken")
    Engine:SetSetting("narratePlaceNotes", false)
end)

test("placeNotes off: nothing shows", function()
    AetherGuideCharDB.placeNotesSeen = nil
    Engine:SetSetting("placeNotes", false)
    local n = 0
    local realPrint = print
    print = function() n = n + 1 end
    fire("ZONE_CHANGED_NEW_AREA")
    print = realPrint
    eq(n, 0, "quiet")
    Engine:SetSetting("placeNotes", true)
end)

test("packs with places load once, when needed", function()
    local loaded = {}
    C_AddOns = { GetNumAddOns = function() return 2 end,
        GetAddOnInfo = function(i) return ({ "AetherGuide_Explorer", "Other" })[i] end,
        GetAddOnMetadata = function(name, key) return name == "AetherGuide_Explorer" and key == "X-AetherGuide-Places" and "1" or nil end,
        IsAddOnLoaded = function() return false end,
        LoadAddOn = function(name) loaded[#loaded + 1] = name end }
    P.loadTried = nil
    P:EnsureData()
    P:EnsureData()
    eq(#loaded, 1, "loaded once")
    eq(loaded[1], "AetherGuide_Explorer", "the pack")
    C_AddOns = nil
end)

H.done()
