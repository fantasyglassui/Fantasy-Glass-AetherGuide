-- 9.0 (9028): how far the terrain data vouches for a leg on foot. A leg is
-- checked (a dry way found), noway (both ends placed, no dry way), uncertain
-- (an end the data can't place, or a search that gave up) or unsupported (no
-- terrain data). Uncertain legs used to be told "no way on foot (a cliff or a
-- cave?)", which isn't what the data says.
-- Run from the repo root: lua5.1 tests/terrain_support_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DataLayer.lua", "ReferenceManifest.lua", "ReferenceWorld.lua",
    "Helpers.lua", "TerrainNavigation.lua", "Guidance.lua", "Pace.lua", "Landmarks.lua", "ZoneLevels.lua", "Water.lua",
    "RouteAnalysis.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local RA, N = E.RouteAnalysis, E.TerrainNavigation
print("Terrain support (9028)")
local function has(text, part) assert(tostring(text):find(part, 1, true), ("%q not in:\n%s"):format(part, tostring(text))) end

-- A 4x4 map whose third column (x 0.5-0.75) is a lake (as in tests/water_test.lua).
local FULL, ALL_WAYS = "P//", "FVV"
local function cell(wet) return FULL .. ALL_WAYS .. (wet and "1" or "0") .. "A" .. ("A"):rep(16) end
local cells = {}
for j = 0, 3 do for i = 0, 3 do cells[#cells + 1] = cell(i == 2) end end
E.ReferenceWorld:RegisterTerrain(1429, 4, { 0, 0, 1000, 1000 }, table.concat(cells))

local function Measure(map, x, y, gx, gy)
    local got
    RA:Terrain(map, x, y, gx, gy, function(r) got = r end)
    for _ = 1, 500 do if got then break end; E:RunJobsOnce(0.016) end
    return got
end

test("a dry way is checked", function()
    local r = Measure(1429, 0.1, 0.1, 0.1, 0.9)
    eq(RA.TerrainSupport(r), "checked", "checked")
end)

test("both ends on dry land with only water between: no dry way", function()
    local r = Measure(1429, 0.1, 0.2, 0.9, 0.2)
    eq(RA.TerrainSupport(r), "noway", "no dry way")
    has(RA.TerrainWords(r), "swim")
end)

test("an end the data can't place is uncertain, not a cliff", function()
    local r = Measure(1429, 0.1, 0.3, 0.6, 0.3) -- the goal is in the lake
    eq(r.unplaced, true, "unplaced")
    eq(RA.TerrainSupport(r), "uncertain", "uncertain")
    local w = RA.TerrainWords(r)
    has(w, "can't place one end"); assert(not w:find("cliff", 1, true), w)
end)

test("a search that gives up is uncertain and says so", function()
    local real = N.Search
    N.Search = function() return nil, "search limit" end
    local r = Measure(1429, 0.1, 0.4, 0.1, 0.8)
    N.Search = real
    eq(r.why, "search limit", "the reason is kept")
    eq(RA.TerrainSupport(r), "uncertain", "uncertain")
    has(RA.TerrainWords(r), "gave up")
end)

test("a map without terrain data is unsupported", function()
    local r = Measure(4242, 0.1, 0.1, 0.5, 0.5)
    eq(RA.TerrainSupport(r), "unsupported", "unsupported")
    eq(RA.SUPPORT_WORDS.unsupported, "not covered by the terrain data", "its words")
end)

test("the representative paths list matches its counts and leaves the walk open", function()
    local f = assert(io.open("docs/9.0-TERRAIN-PATHS.md", "r"))
    local text = f:read("*a"); f:close()
    local total, rest = text:match("\n(%d+) paths: ([^\n]+)%.\n")
    assert(total, "summary line")
    local rows, by = 0, {}
    for support, walked in text:gmatch("| (%a+) | ([%a ]+) |\n") do
        if support ~= "data" then rows = rows + 1; by[support] = (by[support] or 0) + 1; eq(walked, "not yet", "walk not claimed") end
    end
    eq(rows, tonumber(total), "a row per path")
    for word, n in rest:gmatch("(%a+) (%d+)") do eq(by[word] or 0, tonumber(n), word) end
    assert((by.checked or 0) > 0 and (by.uncertain or 0) > 0, "both kinds present")
end)

H.done()
