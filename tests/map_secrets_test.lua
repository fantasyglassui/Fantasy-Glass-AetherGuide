-- World map secrets (MapSecrets.lua).
-- Run from the repo root: lua5.1 tests/map_secrets_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Places.lua", "MapSecrets.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local MS = Engine.MapSecrets
print("AetherGuide map secrets")

AetherGuide:RegisterMapSecrets({
    [1417] = {
        { x = 62.2, y = 54.3, name = "Arathi grave", note = "A grave." },
        { x = 57.3, y = 71.8, name = "Path up to Skonk" },
        { x = 120, y = 5, name = "off the map" },
        { x = 10, y = 10 },
        "junk",
    },
    [1418] = {},
    bad = { { x = 1, y = 1, name = "no map" } },
})

test("bad rows are skipped", function()
    eq(#MS:For(1417), 2, "two good spots")
    eq(MS:For(1417)[1].note, "A grave.", "note kept")
    eq(MS:For(1417)[2].note, nil, "no note")
    eq(#MS:For(1418), 0, "empty zone")
    eq(MS.spots.bad, nil, "non-number map")
    eq(MS:ZoneCount(), 1, "one zone")
end)

test("lines for a zone", function()
    local lines = MS:Lines(1417)
    eq(#lines, 2, "two lines")
    eq(lines[1]:find("Arathi grave (62.2, 54.3): A grave.", 1, true) ~= nil, true, lines[1])
    eq(#MS:Lines(9999), 0, "nothing elsewhere")
end)

test("the current zone walks up from a cave map", function()
    C_Map.GetBestMapForUnit = function() return 5000 end
    C_Map.GetMapInfo = function(id) return ({ [5000] = { parentMapID = 1417 } })[id] end
    eq(MS:CurrentZone(), 1417, "parent zone")
end)

test("/ag secrets prints the zone's spots", function()
    local out = {}
    local realPrint = print
    print = function(s) out[#out + 1] = s end
    Engine.slashCommands.secrets.fn("")
    print = realPrint
    eq(#out, 3, "header and two spots")
    eq(out[2]:find("Arathi grave", 1, true) ~= nil, true, "first spot")
end)

test("no map open: no pins, no error", function()
    eq(MS:RefreshMap(), 0, "nothing drawn")
    Engine:SetSetting("mapSecrets", false)
    eq(MS:RefreshMap(), 0, "setting off")
    Engine:SetSetting("mapSecrets", true)
end)

H.done()
