-- Up and down hints (Floors.lua).
-- Run from the repo root: lua5.1 tests/floors_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "ReferenceWorld.lua", "Guidance.lua", "Floors.lua" })
local test, eq, Engine, player = H.test, H.eq, H.Engine, H.player
local FL = Engine.Floors
print("Up and down hints")

-- A tower with three floors (2001-2003) in zone 1429, and a cave (2010) in it.
local maps = {
    [1429] = { name = "Elwynn Forest", parentMapID = 13 },
    [2001] = { name = "Tower", parentMapID = 1429 }, [2002] = { name = "Tower 2", parentMapID = 1429 },
    [2003] = { name = "Tower 3", parentMapID = 1429 }, [2010] = { name = "Fargodeep Mine", parentMapID = 1429 },
}
C_Map.GetMapInfo = function(id) return maps[id] end
C_Map.GetMapGroupID = function(id) return (id >= 2001 and id <= 2003) and 7 or nil end
C_Map.GetMapGroupMembersInfo = function()
    return { { mapID = 2001, relativeHeightIndex = 1 }, { mapID = 2002, relativeHeightIndex = 2 }, { mapID = 2003, relativeHeightIndex = 3 } }
end

test("floors in a group: up and down", function()
    eq(FL.Hint(2003, 2001), "The step is 2 floors up.", "two up")
    eq(FL.Hint(2001, 2002), "The step is one floor down.", "one down")
    eq(FL.Hint(2002, 2002), nil, "same floor")
end)

test("inside and outside", function()
    eq(FL.Hint(2010, 1429), "The step is inside: Fargodeep Mine.", "inside")
    eq(FL.Hint(1429, 2010), "The step is outside. Head back out.", "outside")
end)

test("where a floor is, as a kind and a count (for the arrow)", function()
    local kind, n = FL.Where(2003, 2001)
    eq(kind, "up", "up"); eq(n, 2, "two")
    kind, n = FL.Where(2010, 1429)
    eq(kind, "inside", "inside"); eq(n, "Fargodeep Mine", "its name")
    eq((FL.Where(1429, 2010)), "outside", "outside")
    eq(FL.Where(2002, 2002), nil, "same floor")
end)

test("a step finished on a floor is saved, and hinted next time", function()
    local g = H.newGuide({ H.at("TURNIN", { questId = 1, x = 50, y = 50 }), H.at("ACCEPT", { questId = 2, x = 60, y = 60 }) })
    player.map, player.x, player.y = 1429, 0.5, 0.5
    Engine:SelectGuide(g.id, 1)
    C_Map.GetBestMapForUnit = function() return 2003 end
    Engine:JumpToStep(2)
    eq(FL:Saved(g.steps[1]), 2003, "saved the top floor")
    C_Map.GetBestMapForUnit = function() return 2001 end
    local found
    for _, l in ipairs(Engine:GetNoteLines(g.steps[1], g, 1)) do if l:find("floors up") then found = l end end
    eq(found, "The step is 2 floors up.", "hint")
    C_Map.GetBestMapForUnit = function() return player.map end
end)

H.done()
