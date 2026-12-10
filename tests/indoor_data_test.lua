-- 5.0 #47 (IndoorData.lua): shared and shipped cave entrances and floors.
-- Run from the repo root: lua5.1 tests/indoor_data_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "MyPins.lua",
    "Guidance.lua", "Floors.lua", "CaveEntrance.lua", "IndoorData.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local ID = Engine.IndoorData
print("AetherGuide indoor data")

test("export lines read back the same, and each line stands alone", function()
    local ent = { ["1429:50.0:50.0"] = { map = 1429, x = 0.45, y = 0.5 }, ["1429:10.0:10.0"] = { map = 1429, x = 0.1, y = 0.2 } }
    local fl = { ["1429:50.0:50.0"] = 1430, bad = 5 }
    local lines = ID.Encode(ent, fl)
    eq(#lines, 1, "one line"); eq(lines[1]:sub(1, 5), "AGC1 ", "prefix")
    local back = ID.Decode(lines[1])
    eq(back.entrances["1429:50.0:50.0"].x, 0.45, "entrance x"); eq(back.floors["1429:50.0:50.0"], 1430, "floor")
    eq(back.floors.bad, nil, "bad keys don't travel")
    local narrow = ID.Encode(ent, fl, 40)
    eq(#narrow, 3, "split into short lines")
    for _, l in ipairs(narrow) do assert(ID.Decode(l), l) end
    eq(ID.Decode("hello"), nil, "not a line"); eq(ID.Decode("AGC1 e1:2:3=x"), nil, "nothing valid")
end)

test("packs ship entrances through RegisterRouteData and the hints use them first time", function()
    local step = H.at("COMPLETE", { questId = 1, x = 50, y = 50 })
    eq(Engine.CaveEntrance:Saved(step), nil, "nothing known")
    Engine:RegisterRouteData({ entrances = { ["1429:50.0:50.0"] = { m = 1429, x = 45, y = 50 } },
        indoorCodes = { "AGC1 f1429:50.0:50.0=1430" } })
    local e = Engine.CaveEntrance:Saved(step)
    assert(e and math.abs(e.x - 0.45) < 1e-9, "shipped way in")
    eq(Engine.Floors:Saved(step), 1430, "shipped floor")
    Engine.Guidance:Learned("floors")["1429:50.0:50.0"] = 1431
    eq(Engine.Floors:Saved(step), 1431, "what you learned comes first")
end)

H.done()
