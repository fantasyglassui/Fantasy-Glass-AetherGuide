-- 9.0 (9028): representative paths on foot for checking in the game.
-- Takes pairs of steps from the free starter routes (AetherGuide_Starter)
-- that are in the same map and 150-1,500 yards apart, at most three per
-- map, and measures each on the terrain data with the route analysis
-- (RouteAnalysis.lua): checked, no dry way, uncertain or not covered. The
-- rows are the list to walk in the game; the last column stays "not yet"
-- until someone has walked the path and written down what they found.
--
-- Usage, from the engine repo root:
--   lua5.1 tools/terrain_paths.lua > docs/9.0-TERRAIN-PATHS.md
local realPrint = print
print = function() end
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DataLayer.lua", "ReferenceManifest.lua", "ReferenceWorld.lua",
    "Helpers.lua", "TerrainNavigation.lua", "Guidance.lua", "Pace.lua", "Landmarks.lua", "ZoneLevels.lua", "Water.lua",
    "RouteAnalysis.lua" })
local E = H.Engine
local RA, R = E.RouteAnalysis, E.ReferenceWorld
E.Print = function() end

local function Exists(path) local f = io.open(path, "r"); if f then f:close(); return true end; return false end
local function TerrainFile(map)
    for i = 1, 9 do
        local p = ("AetherGuide_Terrain%02d/Map%d.lua"):format(i, map)
        if Exists(p) then return p end
    end
end

local guides = {}
E.RegisterGuide = function(_, g) guides[#guides + 1] = g; return true end
for _, f in ipairs({ "Alliance_Elwynn", "Alliance_DunMorogh", "Alliance_Teldrassil", "Horde_Durotar", "Horde_Mulgore", "Horde_Tirisfal" }) do
    local chunk = assert(loadfile("AetherGuide_Starter/" .. f .. ".lua"))
    pcall(chunk, "AetherGuide_Starter", {})
end

local loaded, rows, perMap = {}, {}, {}
for _, g in ipairs(guides) do
    local prev
    for i, s in ipairs(g.steps or {}) do
        if s.zoneMapId and s.x and s.y then
            local map = s.zoneMapId
            if not loaded[map] then
                local path = TerrainFile(map)
                if path then dofile(path) end
                loaded[map] = path or false
            end
            if prev and prev.s.zoneMapId == map and (perMap[map] or 0) < 3 then
                local z = R:Zone(map)
                local yards
                if z then
                    yards = E.TerrainNavigation:Distance(z, prev.s.x / 100, prev.s.y / 100, s.x / 100, s.y / 100)
                end
                if not z or (yards >= 150 and yards <= 1500) then
                    local got
                    RA:Terrain(map, prev.s.x / 100, prev.s.y / 100, s.x / 100, s.y / 100, function(r) got = r end)
                    for _ = 1, 5000 do if got then break end; E:RunJobsOnce(0.016) end
                    perMap[map] = (perMap[map] or 0) + 1
                    rows[#rows + 1] = { guide = g.id, from = prev.i, to = i, map = map, a = prev.s, b = s, r = got,
                        support = got and RA.TerrainSupport(got) or "not measured" }
                end
            end
            prev = { s = s, i = i }
        end
    end
end
print = realPrint

local counts = {}
for _, r in ipairs(rows) do counts[r.support] = (counts[r.support] or 0) + 1 end
print("# 9.0 representative paths on foot (9028)")
print("")
print("Written by `lua5.1 tools/terrain_paths.lua` from the free starter routes and the terrain data")
print("(AetherGuide_Terrain01-08). The terrain data has no heights, so a \"checked\" path can still climb or")
print("drop; \"uncertain\" means the data can't place an end (indoors, a cave, a ledge) or the search stopped;")
print("\"noway\" means both ends are on the data but no dry way joins them; \"unsupported\" means the map has no")
print("terrain data. Walk each path in the game and fill in the last column.")
print("")
local summary = {}
for _, k in ipairs({ "checked", "noway", "uncertain", "unsupported" }) do summary[#summary + 1] = ("%s %d"):format(k, counts[k] or 0) end
print(("%d paths: %s."):format(#rows, table.concat(summary, ", ")))
print("")
print("| Guide | Steps | Map | From | To | Straight yd | Around yd | Terrain data | Walked in game |")
print("| --- | --- | ---: | --- | --- | ---: | ---: | --- | --- |")
for _, r in ipairs(rows) do
    local x = r.r or {}
    print(("| %s | %d > %d | %d | %.1f, %.1f | %.1f, %.1f | %s | %s | %s | not yet |"):format(r.guide, r.from, r.to, r.map,
        r.a.x, r.a.y, r.b.x, r.b.y, x.straight and ("%d"):format(x.straight + 0.5) or "-", x.around and ("%d"):format(x.around + 0.5) or "-", r.support))
end
