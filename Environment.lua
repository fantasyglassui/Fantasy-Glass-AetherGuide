-- AetherGuide/Environment.lua
-- 7.0 environmental intelligence (7025): the caves, water, dangerous ground
-- and hidden ways of a zone, from what the add-on already knows:
--   * caves and buildings: the ways in learned when you do a step inside
--     (CaveEntrance.lua), shared with /ag caves import or shipped by packs
--     (IndoorData.lua), and the Explorer pack's named areas whose name says
--     cave, mine, den, grotto and the like;
--   * water: the share of the zone the terrain data marks as water
--     (Water.lua), and the steps of your guides whose spot is in water;
--   * dangerous ground: the hazards you've met or marked (HazardMap.lua:
--     deaths, close calls, patrols), the elite spawn spots of the NPC data,
--     and how the zone's levels sit against yours;
--   * hidden ways: world secrets (MapSecrets.lua) whose name or note speaks
--     of a path, an entrance, a passage or a door.
-- The terrain data marks water, not its depth, and a name is only a name:
-- each line says where it comes from.
--   /ag terrain           the zone you're in
--   /ag terrain <zone>    another zone
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local EN = {}
E.Environment = EN

EN.GRID = 24        -- water samples per side
EN.ELITE_CELL = 5   -- elite spawn spots are grouped in squares of this % of the map
EN.CAVE_WORDS = { "cave", "caves", "cavern", "caverns", "mine", "mines", "grotto", "den", "burrow", "burrows",
    "tunnel", "tunnels", "hollow", "lair", "crypt", "catacombs", "barrow", "barrows", "warren", "pit", "cellar" }
EN.HIDDEN_WORDS = { "entrance", "path", "passage", "tunnel", "door", "hidden", "secret", "ledge", "stairs", "way in", "back way" }

local function WI() return E.World end

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------
-- Does a name have one of the words as a whole word? Pure.
function EN.HasWord(text, words)
    text = " " .. tostring(text or ""):lower():gsub("[^%w']", " ") .. " "
    for _, w in ipairs(words) do
        if text:find(" " .. w .. " ", 1, true) then return w end
    end
    return nil
end

-- Share of known samples that are water: share, samples known. inWater(x, y)
-- returns true, false or nil. Pure.
function EN.WaterShare(inWater, n)
    n = n or EN.GRID
    local wet, known = 0, 0
    for i = 0, n - 1 do
        for j = 0, n - 1 do
            local v = inWater((i + 0.5) / n, (j + 0.5) / n)
            if v ~= nil then known = known + 1; if v then wet = wet + 1 end end
        end
    end
    if known == 0 then return nil, 0 end
    return wet / known, known
end

-- Elite spawn spots of one map grouped in squares: { { x, y, n, low, high, names } }. Pure on records.
function EN.EliteSpots(npcs, map)
    local cells = {}
    local c = EN.ELITE_CELL
    for _, n in pairs(npcs or {}) do
        if type(n) == "table" and n.elite and not n.rare then
            for m, x, y in (n.spawns or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
                if tonumber(m) == map then
                    local key = math.floor(tonumber(x) / c) .. ":" .. math.floor(tonumber(y) / c)
                    local cell = cells[key]
                    if not cell then
                        cell = { x = (math.floor(tonumber(x) / c) + 0.5) * c, y = (math.floor(tonumber(y) / c) + 0.5) * c, n = 0, names = {} }
                        cells[key] = cell
                    end
                    cell.n = cell.n + 1
                    if not cell.low or (n.minLevel or 0) < cell.low then cell.low = n.minLevel or 0 end
                    if not cell.high or (n.maxLevel or 0) > cell.high then cell.high = n.maxLevel or 0 end
                    cell.names[n.name or "?"] = true
                end
            end
        end
    end
    local out = {}
    for _, cell in pairs(cells) do out[#out + 1] = cell end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end; if a.x ~= b.x then return a.x < b.x end; return a.y < b.y end)
    return out
end

---------------------------------------------------------------------------
-- From the data
---------------------------------------------------------------------------
-- Ways in whose outside spot is on `map`: { { x, y (0-100), from } }.
function EN:WaysIn(map)
    local out, seen = {}, {}
    local function Add(e, from)
        if type(e) ~= "table" then return end
        local m, x, y = tonumber(e.map or e.m), tonumber(e.x), tonumber(e.y)
        if not (m and x and y) then return end
        if x <= 1 and y <= 1 and e.map then x, y = x * 100, y * 100 end
        local zone = E.Discovery and E.Discovery.ZoneOf(m) or m
        if m ~= map and zone ~= map then return end
        local key = ("%.0f:%.0f"):format(x, y)
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = { x = x, y = y, from = from }
    end
    local G = E.Guidance
    for _, e in pairs(G and G.Learned and G:Learned("entrances") or {}) do Add(e, "learned") end
    local imp = type(AetherGuideDB) == "table" and AetherGuideDB.caveImports
    for _, e in pairs(type(imp) == "table" and type(imp.entrances) == "table" and imp.entrances or {}) do Add(e, "shared") end
    local ID = E.IndoorData
    for _, e in pairs(ID and ID.shipped and ID.shipped.entrances or {}) do Add(e, "pack") end
    return out
end

-- Named areas that read as caves or mines: { { name, x, y } }.
function EN:CaveAreas(map)
    local out = {}
    local P = E.Places
    if P then P:EnsureData() end
    for _, a in ipairs(P and P.areas[map] or {}) do
        if a.name and EN.HasWord(a.name, EN.CAVE_WORDS) then out[#out + 1] = { name = a.name, x = a.x, y = a.y } end
    end
    return out
end

-- World secrets that speak of a hidden way: { secret }.
function EN:HiddenWays(map)
    local out = {}
    local MS = E.MapSecrets
    if MS then MS:EnsureData() end
    for _, s in ipairs(MS and MS:For(map) or {}) do
        if EN.HasWord(s.name, EN.HIDDEN_WORDS) or EN.HasWord(s.note, EN.HIDDEN_WORDS) then out[#out + 1] = s end
    end
    return out
end

-- The water of a zone: share (0-1) or nil, and how many guide steps are in water.
function EN:Water(map, countSteps)
    local W = E.Water
    local z = W and W.Zone and W.Zone(map)
    if not z then return nil, 0 end
    local share = EN.WaterShare(function(x, y) return W.InWater(z, x, y) end)
    local wet = 0
    if countSteps then
        for _, g in pairs(E:GetAllGuides() or {}) do
            for _, s in ipairs(type(g.steps) == "table" and g.steps or {}) do
                if s.zoneMapId == map and tonumber(s.x) and tonumber(s.y) and W.InWater(z, s.x / 100, s.y / 100) then wet = wet + 1 end
            end
        end
    end
    return share, wet
end

-- Hazards you've met here, by kind: { death, close, patrol, marked }.
function EN:Hazards(map)
    local out = { death = 0, close = 0, patrol = 0, marked = 0 }
    local HM = E.HazardMap
    if not (HM and HM.OnMap) then return out end
    local ok, list = pcall(HM.OnMap, HM, map)
    for _, h in ipairs(ok and list or {}) do out[h.kind] = (out[h.kind] or 0) + 1 end
    return out
end

-- One line for the encyclopedia's zone card (never loads the NPC data).
function EN:ZoneLine(map)
    local bits = {}
    local ways = self:WaysIn(map)
    if #ways > 0 then bits[#bits + 1] = (L["%d known ways into caves or buildings"]):format(#ways) end
    local caves = self:CaveAreas(map)
    if #caves > 0 then bits[#bits + 1] = (L["%d caves or mines by name"]):format(#caves) end
    local share = self:Water(map, false)
    if share and share >= 0.01 then bits[#bits + 1] = (L["about %d%% water"]):format(math.floor(share * 100 + 0.5)) end
    local hidden = self:HiddenWays(map)
    if #hidden > 0 then bits[#bits + 1] = (L["%d hidden ways"]):format(#hidden) end
    if #bits == 0 then return nil end
    return (L["Terrain: %s (/ag terrain)."]):format(table.concat(bits, ", "))
end

function EN:Show(map)
    local name = WI().ZoneName(map)
    E:Print((L["The lie of the land in %s:"]):format(name))
    local any = false
    local function Line(text) any = true; AetherGuide.Out("  " .. text) end
    -- Caves and buildings.
    local ways, caves = self:WaysIn(map), self:CaveAreas(map)
    if #ways > 0 then
        local spots = {}
        for i = 1, math.min(5, #ways) do spots[i] = ("%.0f, %.0f"):format(ways[i].x, ways[i].y) end
        Line((L["Ways into caves and buildings (learned, shared or from packs): %s."]):format(table.concat(spots, "; ")))
    end
    if #caves > 0 then
        local names = {}
        for i = 1, math.min(6, #caves) do names[i] = ("%s (%.0f, %.0f)"):format(caves[i].name, caves[i].x, caves[i].y) end
        Line((L["Named like caves or mines: %s."]):format(table.concat(names, ", ")))
    end
    -- Water.
    local share, wet = self:Water(map, true)
    if share then
        local text = share < 0.01 and L["Hardly any water in the terrain data."]
            or (L["About %d%% of the zone is water in the terrain data."]):format(math.floor(share * 100 + 0.5))
        if wet > 0 then text = text .. " " .. (L["%d steps of your guides are in water."]):format(wet) end
        local W = E.Water
        local breath = W and W.BreathSeconds and W.BreathSeconds()
        if breath and wet > 0 then text = text .. " " .. (L["Your breath lasts %d seconds."]):format(breath) end
        Line(text)
    end
    -- Dangerous ground.
    local hz = self:Hazards(map)
    local hbits = {}
    if hz.death > 0 then hbits[#hbits + 1] = (L["%d death spots"]):format(hz.death) end
    if hz.close > 0 then hbits[#hbits + 1] = (L["%d close calls"]):format(hz.close) end
    if hz.patrol > 0 then hbits[#hbits + 1] = (L["%d patrol points"]):format(hz.patrol) end
    if hz.marked > 0 then hbits[#hbits + 1] = (L["%d marked hazards"]):format(hz.marked) end
    if #hbits > 0 then Line((L["Danger you've met or marked: %s (/ag hazards)."]):format(table.concat(hbits, ", "))) end
    local npcs = WI().NpcData(true)
    if npcs then
        local spots = EN.EliteSpots(npcs, map)
        if #spots > 0 then
            local low, high = 99, 0
            for _, s in ipairs(spots) do low, high = math.min(low, s.low or 99), math.max(high, s.high or 0) end
            local where = {}
            for i = 1, math.min(4, #spots) do where[i] = ("%.0f, %.0f"):format(spots[i].x, spots[i].y) end
            Line((L["Elite spawn areas: %d (levels %d-%d), the busiest at %s."]):format(#spots, low, high, table.concat(where, "; ")))
        end
    end
    local ZL = E.ZoneLevels
    local low, high
    if ZL and ZL.Range then low, high = ZL:Range(map) end
    if low and low > WI().Level() + 2 then
        Line((L["Its quests start at level %d: above yours, so most of it is dangerous for you."]):format(low))
    end
    -- Hidden ways.
    local hidden = self:HiddenWays(map)
    if #hidden > 0 then
        local names = {}
        for i = 1, math.min(5, #hidden) do names[i] = ("%s (%.0f, %.0f)"):format(hidden[i].name, hidden[i].x, hidden[i].y) end
        Line((L["Hidden ways (world secrets): %s."]):format(table.concat(names, ", ")))
    end
    if not any then Line(L["Nothing known about caves, water or dangers here yet. Doing steps inside caves teaches the ways in."]) end
end

E:RegisterSlash("terrain", function(rest)
    rest = tostring(rest or "")
    local D = E.Discovery
    local map = rest:match("%S") and D and D:FindZone(rest) or (D and D:CurrentZone())
    if not map then E:Print(L["No zone by that name."]); return end
    EN:Show(map)
end, L["environmental intelligence: a zone's caves, water, dangerous ground and hidden ways"])
