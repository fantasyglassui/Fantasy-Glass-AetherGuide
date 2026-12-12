-- AetherGuide/Regions.lua
-- 7.0 regional completion dashboard (7022): how far you are across the
-- continents and the level regions of the world. Builds on zone mastery
-- (Atlas.lua: quests done, areas explored and rares killed per zone), the
-- story chains (Lore.lua) and your passport stamps (Passport.lua). Each
-- continent gets one share and its parts; the zones in it are ranked.
-- Nothing is recorded here: it's counted from the game and the data.
--   /ag regions             every continent, and the one closest to done
--   /ag regions levels      the same by level band (1-20, 20-30 ...)
--   /ag regions <name>      one continent's zones (or the continent of a zone)
-- The dashboard home's World row shows the overall share (WorldHome.lua).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RG = {}
E.Regions = RG

RG.KEEP = 60 -- seconds the counted rows are kept
RG.BANDS = { { 1, 19 }, { 20, 29 }, { 30, 39 }, { 40, 49 }, { 50, 60 } }
RG.PARTS = { "quests", "explore", "rares", "stories" }

local function WI() return E.World end
local function Pct(a, b) return (b or 0) > 0 and math.floor(a / b * 100 + 0.5) or 0 end
RG.Pct = Pct

-- One row per zone: { map, cont, low, high, parts = { quests = {done,total}, ... }, share }.
function RG:Rows(fresh)
    local now = (GetTime and GetTime()) or 0
    if not fresh and self.cache and now - self.cache.at < RG.KEEP then return self.cache.rows end
    local MA, P = E.Mastery, E.Places
    if P then P:EnsureData() end
    local maps = {}
    for map in pairs(MA and MA:ZoneQuests() or {}) do maps[map] = true end
    for map in pairs(P and P.areas or {}) do maps[map] = true end
    local chains = {}
    local LO = E.Lore
    for _, c in ipairs(LO and LO.Chains and LO:Chains() or {}) do
        if c.map and #c.quests > 0 then
            local t = chains[c.map] or { done = 0, total = 0 }
            chains[c.map] = t
            t.total = t.total + 1
            if c.done >= #c.quests then t.done = t.done + 1 end
            maps[c.map] = true
        end
    end
    local ZL = E.ZoneLevels
    local rows = {}
    local ids = {}
    for map in pairs(maps) do ids[#ids + 1] = map end
    table.sort(ids)
    for _, map in ipairs(ids) do
        local parts = MA and MA:Parts(map) or {}
        if chains[map] then parts.stories = chains[map] end
        local low, high
        if ZL and ZL.Range then low, high = ZL:Range(map) end
        local share = RG.Share(parts)
        if share then
            rows[#rows + 1] = { map = map, cont = WI().Continent(map), low = low, high = high, parts = parts, share = share }
        end
    end
    self.cache = { at = now, rows = rows }
    return rows
end

function RG:Forget() self.cache = nil end

-- A zone's share: each part counts the same. Pure.
function RG.Share(parts)
    local sum, n = 0, 0
    for _, key in ipairs(RG.PARTS) do
        local p = parts and parts[key]
        if p and p.total > 0 then sum = sum + math.min(1, p.done / p.total); n = n + 1 end
    end
    if n == 0 then return nil end
    return sum / n
end

-- Groups of rows by `keyOf(row)`: { [key] = { zones, mastered, started,
-- share (mean of the zone shares), parts = { [part] = { done, total } } } }. Pure.
function RG.Rollup(rows, keyOf)
    local out = {}
    for _, r in ipairs(rows or {}) do
        local key = keyOf(r)
        if key ~= nil then
            local g = out[key] or { zones = 0, mastered = 0, started = 0, sum = 0, parts = {}, rows = {} }
            out[key] = g
            g.zones = g.zones + 1
            g.sum = g.sum + r.share
            if r.share >= 1 - 1e-9 then g.mastered = g.mastered + 1 end
            if r.share > 0 then g.started = g.started + 1 end
            for key2, p in pairs(r.parts) do
                local t = g.parts[key2] or { done = 0, total = 0 }
                g.parts[key2] = t
                t.done, t.total = t.done + p.done, t.total + p.total
            end
            g.rows[#g.rows + 1] = r
        end
    end
    for _, g in pairs(out) do g.share = g.zones > 0 and g.sum / g.zones or 0 end
    return out
end

-- The level band of a zone (by its lowest quest level): 1..#RG.BANDS. Pure.
function RG.Band(low)
    if not low then return nil end
    for i, b in ipairs(RG.BANDS) do if low >= b[1] and low <= b[2] then return i end end
    return low > 60 and #RG.BANDS or 1
end

RG.PART_LABEL = { quests = L["quests"], explore = L["areas"], rares = L["rares"], stories = L["story chains"] }

function RG.PartsText(parts)
    local bits = {}
    for _, key in ipairs(RG.PARTS) do
        local p = parts[key]
        if p and p.total > 0 then bits[#bits + 1] = ("%s %d/%d"):format(RG.PART_LABEL[key], p.done, p.total) end
    end
    return table.concat(bits, ", ")
end

function RG.GroupLine(name, g)
    return (L["%s: %d%% - %s; %d of %d zones mastered"]):format(name, Pct(g.share, 1), RG.PartsText(g.parts), g.mastered, g.zones)
end

-- A bar of ten for a share. Pure.
function RG.Bar(share)
    local n = math.floor((share or 0) * 10 + 0.5)
    return "[" .. ("#"):rep(n) .. ("-"):rep(10 - n) .. "]"
end

-- The overall: { share, zones, mastered } over every zone with data.
function RG:Overall()
    local rows = self:Rows()
    local all = RG.Rollup(rows, function() return 1 end)[1]
    return all
end

local function ContName(cont) return cont == 0 and L["Elsewhere"] or WI().ZoneName(cont) end

function RG:ShowContinents()
    local rows = self:Rows(true)
    if #rows == 0 then E:Print(L["No zone data yet: zone mastery needs the Explorer pack or the NPC data."]); return end
    local by = RG.Rollup(rows, function(r) return r.cont end)
    local conts = {}
    for c in pairs(by) do conts[#conts + 1] = c end
    table.sort(conts, function(a, b) return by[a].share > by[b].share end)
    local all = RG.Rollup(rows, function() return 1 end)[1]
    E:Print((L["The world: %d%% %s, %d of %d zones mastered."]):format(Pct(all.share, 1), RG.Bar(all.share), all.mastered, all.zones))
    for _, c in ipairs(conts) do AetherGuide.Out("  " .. RG.GroupLine(ContName(c), by[c])) end
    -- The region closest to done: the continent with the highest share that isn't finished.
    for _, c in ipairs(conts) do
        if by[c].share < 1 then
            local best
            for _, r in ipairs(by[c].rows) do
                if r.share < 1 and (not best or r.share > best.share) then best = r end
            end
            if best then
                AetherGuide.Out("  " .. (L["Closest to done in %s: %s at %d%%. /ag mastery %s says what's left."]):format(ContName(c),
                    WI().ZoneName(best.map), Pct(best.share, 1), WI().ZoneName(best.map)))
            end
            break
        end
    end
    AetherGuide.Out("  " .. L["/ag regions <continent> lists its zones; /ag regions levels by level band."])
end

function RG:ShowBands()
    local rows = self:Rows(true)
    local by = RG.Rollup(rows, function(r) return RG.Band(r.low) end)
    if not next(by) then E:Print(L["No zone levels known: they come with the guidance data."]); return end
    E:Print(L["By level band:"])
    for i, b in ipairs(RG.BANDS) do
        if by[i] then AetherGuide.Out("  " .. RG.GroupLine((L["Levels %d-%d"]):format(b[1], b[2]), by[i])) end
    end
end

function RG:ShowGroup(cont, title)
    local rows = self:Rows(true)
    local list = {}
    for _, r in ipairs(rows) do if r.cont == cont then list[#list + 1] = r end end
    if #list == 0 then E:Print(L["No zones known there."]); return end
    table.sort(list, function(a, b) if a.share ~= b.share then return a.share > b.share end; return a.map < b.map end)
    local g = RG.Rollup(list, function() return 1 end)[1]
    E:Print(RG.GroupLine(title or ContName(cont), g) .. ".")
    for i = 1, math.min(20, #list) do
        local r = list[i]
        AetherGuide.Out(("  %s %3d%% %s - %s"):format(RG.Bar(r.share), Pct(r.share, 1), WI().ZoneName(r.map), RG.PartsText(r.parts)))
    end
    if #list > 20 then AetherGuide.Out("  " .. (L["%d more"]):format(#list - 20)) end
end

E:RegisterSlash("regions", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(%S*)")
    if word == "" then return RG:ShowContinents() end
    if word == "levels" or word == "bands" then return RG:ShowBands() end
    -- A continent by name, else the continent of a zone by name.
    local rows = RG:Rows()
    local seen, best, bs = {}, nil, nil
    for _, r in ipairs(rows) do
        if r.cont ~= 0 and not seen[r.cont] then
            seen[r.cont] = true
            local s = WI().Match(WI().ZoneName(r.cont), rest)
            if s and (not bs or s > bs) then best, bs = r.cont, s end
        end
    end
    if not best then
        local map = E.Discovery and E.Discovery:FindZone(rest)
        if map then best = WI().Continent(map) end
    end
    if not best then E:Print(L["No continent or zone by that name."]); return end
    RG:ShowGroup(best)
end, L["the regional completion dashboard: how far you are on each continent and level band"])

E:RegisterCallback("DISCOVERY_ADDED", function() RG:Forget() end)
E:OnGameEvent("QUEST_TURNED_IN", "Regions", function() RG:Forget() end)
