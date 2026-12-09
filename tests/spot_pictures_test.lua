-- Tricky-spot pictures (#166): the keys a step matches, pack pictures and
-- hints, the line and the window.
-- Run from the repo root: lua5.1 tests/spot_pictures_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Panels.lua", "RouteData.lua", "SpotPictures.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local UI = dofile("tests/uistub.lua")
UI.install()
local SP = Engine.SpotPictures
print("AetherGuide tricky-spot pictures")

test("keys a step matches", function()
    local k = SP.Keys(at("COMPLETE", { questId = 7, objectiveType = "object", objectiveSlot = 2, dungeon = "Wailing Caverns", picture = "own" }))
    eq(table.concat(k, ","), "own,quest_7_2,dungeon_wailing_caverns", "keys")
    eq(table.concat(SP.Keys(at("ACCEPT", { questId = 1, object = 4567 })), ","), "object_4567", "object")
    eq(#SP.Keys(at("ACCEPT", { questId = 1 })), 0, "none")
end)

Engine:RegisterRouteData({ pictures = { addon = "AetherGuide_Campaign", folder = "Art\\Spots",
    have = { dungeon_wailing_caverns = "dungeon_wailing_caverns" },
    hints = { dungeon_wailing_caverns = "the cave mouth is in the oasis's west cliff", object_9 = "inside the barn" } } })

test("a picture from the pack's art folder", function()
    local path, hint = SP:For(at("COMPLETE", { questId = 1, dungeon = "Wailing Caverns" }))
    eq(path, "Interface\\AddOns\\AetherGuide_Campaign\\Art\\Spots\\dungeon_wailing_caverns", "path")
    assert(hint:find("oasis"), "hint")
    path, hint = SP:For(at("ACCEPT", { questId = 1, object = 9 }))
    eq(path, nil, "no art"); eq(hint, "inside the barn", "hint alone")
end)

test("the line and the window", function()
    local s = at("COMPLETE", { questId = 1, dungeon = "Wailing Caverns" })
    assert(SP:Line(s):find("/ag picture", 1, true), "line names the window")
    assert(SP:Line(at("ACCEPT", { object = 9 })):find("inside the barn", 1, true), "hint line")
    eq(SP:Line(at("ACCEPT", { questId = 1 })), nil, "nothing")
    eq(SP:Show(s), true, "shown"); eq(SP:IsShown(), true, "open")
    eq(SP:Show(at("ACCEPT", { questId = 1 })), false, "no picture"); eq(SP:IsShown(), false, "closed")
end)

test("/ag picture runs", function()
    assert(pcall(Engine.slashCommands.picture.fn, ""), "toggle")
    assert(pcall(Engine.slashCommands.picture.fn, "key"), "keys")
end)

H.done()
