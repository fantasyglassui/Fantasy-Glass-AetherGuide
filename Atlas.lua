-- AetherGuide/Atlas.lua
-- 6.0 exploration atlas (6018) and zone mastery (6022).
--
-- Exploration atlas: every zone's areas (the Explorer pack's exploration
-- data, the same as /ag unexplored and the world map markers), how many you
-- have explored, continent by continent, and what's left. The game says
-- what's explored, so nothing is recorded.
--   /ag atlas            your totals, the zones closest to done, and here
--   /ag atlas all        every zone
--   /ag atlas <zone>     a zone's areas left to see
--   /ag atlas next       the arrow goes round the areas left in your zone
--   /ag atlas borders    9.0 (9225): which areas have a documented border
--
-- Zone mastery: in each zone, the quests you've done (the Explorer pack's
-- every-quest lists for your faction, or else the quest givers in the NPC
-- data), the areas you've explored and the rares you've killed (the rare
-- encyclopedia, Rares.lua), as one share. Mastering a zone says so once.
--   /ag mastery          your zone, part by part
--   /ag mastery all      the zones you've started, best first
--   /ag mastery <zone>   another zone
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local AT = {}
E.Atlas = AT
local MA = {}
E.Mastery = MA

AT.CACHE = 30 -- seconds a full atlas is kept before it's asked again

local function Now() return (GetTime and GetTime()) or 0 end
local function DJ() return E.Discovery end
local function ZoneName(map) return (DJ() and DJ().ZoneName(map)) or ("#" .. tostring(map)) end

---------------------------------------------------------------------------
-- The atlas
---------------------------------------------------------------------------
-- One zone: { map, total, explored, left = { areas }, unknown = n,
-- reported = n }, or nil when there's no data for it. 9.0 (9221): areas
-- the game can't report are counted apart (unknown), never as explored or
-- left; shares are of the areas the game reports.
function AT:Zone(map)
    local P = E.Places
    if not (P and map) then return nil end
    P:EnsureData()
    local c = P:Coverage(map)
    if not c then return nil end
    return { map = map, total = c.total, explored = c.explored, left = c.left, unknown = #c.unknown,
        reported = c.total - #c.unknown }
end

-- Every area of a zone explored, as far as the game says (none it can't report).
function AT.Done(z) return (z.unknown or 0) == 0 and z.explored >= z.total end

local function Continent(map)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local parent = type(info) == "table" and Plain(info.parentMapID) or nil
    return (parent and parent ~= 0) and parent or 0
end

-- Every zone with areas: { zone rows } (with .cont), cached a little while.
function AT:Zones(fresh)
    local cache=E.Cache and E:Cache("atlasZones",1,{ttl=AT.CACHE,owner="Atlas"})
    if not fresh and cache then
        local rows=cache:Peek("zones")
        if rows then return rows end
    elseif not fresh and self.cache and Now()-self.cache.at<AT.CACHE then return self.cache.rows end
    local P = E.Places
    if P then P:EnsureData() end
    local rows = {}
    local maps = {}
    for map in pairs(P and P.areas or {}) do maps[#maps + 1] = map end
    table.sort(maps)
    for _, map in ipairs(maps) do
        local z = self:Zone(map)
        if z then
            z.cont = Continent(map)
            rows[#rows + 1] = z
        end
    end
    if cache then cache:Put("zones",rows) else self.cache={at=Now(),rows=rows} end
    return rows
end

function AT:Forget()
    self.cache=nil
    if E.ReleaseOwnerCaches then E:ReleaseOwnerCaches("Atlas") end
end

-- Totals: { zones, done, areas, explored, conts = { [cont] = same } }. Pure.
function AT.Summary(rows)
    local out = { zones = 0, done = 0, areas = 0, explored = 0, unknown = 0, reported = 0, conts = {} }
    for _, z in ipairs(rows or {}) do
        local c = out.conts[z.cont or 0] or { zones = 0, done = 0, areas = 0, explored = 0, unknown = 0, reported = 0 }
        out.conts[z.cont or 0] = c
        for _, t in ipairs({ out, c }) do
            t.zones = t.zones + 1
            t.areas = t.areas + z.total
            t.explored = t.explored + z.explored
            t.unknown = t.unknown + (z.unknown or 0)
            t.reported = t.reported + (z.reported or z.total)
            if AT.Done(z) then t.done = t.done + 1 end
        end
    end
    return out
end

-- Areas the game says are left (never the ones it can't report). Pure.
function AT.LeftCount(z)
    if z.left then return #z.left end
    return math.max(0, z.total - z.explored - (z.unknown or 0))
end

-- Zones started but not done, the fewest areas left first. Pure.
function AT.Closest(rows, n)
    local out = {}
    for _, z in ipairs(rows or {}) do
        if z.explored > 0 and AT.LeftCount(z) > 0 then out[#out + 1] = z end
    end
    table.sort(out, function(a, b)
        local la, lb = AT.LeftCount(a), AT.LeftCount(b)
        if la ~= lb then return la < lb end
        return a.map < b.map
    end)
    while #out > (n or 3) do table.remove(out) end
    return out
end

local function Pct(a, b) return b > 0 and math.floor(a / b * 100 + 0.5) or 0 end
AT.Pct = Pct

function AT.ZoneLine(z)
    local unknown = z.unknown or 0
    if unknown >= z.total then return (L["%s: the game can't report its %d areas"]):format(ZoneName(z.map), z.total) end
    if unknown > 0 then
        return (L["%s: %d of %d areas the game reports (%d more it can't report)"]):format(ZoneName(z.map), z.explored, z.total - unknown, unknown)
    end
    if z.explored >= z.total then return (L["%s: all %d areas"]):format(ZoneName(z.map), z.total) end
    return (L["%s: %d of %d areas"]):format(ZoneName(z.map), z.explored, z.total)
end

local function LeftNames(z, max)
    local names = {}
    for i, a in ipairs(z.left) do
        if i > (max or 8) then names[#names + 1] = (L["%d more"]):format(#z.left - (max or 8)); break end
        names[#names + 1] = a.name or tostring(a.area)
    end
    return table.concat(names, ", ")
end

-- The arrow round the areas left in a zone, nearest first.
function AT:Next(map)
    local z = self:Zone(map)
    if not z then return nil, L["No exploration data for this zone, or this game client can't tell what you've explored."] end
    if #z.left == 0 and (z.unknown or 0) > 0 then return nil, L["No exploration data for this zone, or this game client can't tell what you've explored."] end
    if #z.left == 0 then return nil, (L["You've explored every area of %s."]):format(ZoneName(map)) end
    local D = DJ()
    local hereMap, x, y = D.Here()
    local stops = {}
    for _, a in ipairs(z.left) do stops[#stops + 1] = { map = map, x = a.x, y = a.y, label = a.name or tostring(a.area) } end
    stops = D.Order(stops, (hereMap == map and x) and { x = x, y = y } or nil)
    while #stops > 10 do table.remove(stops) end
    local n = E.Trip:Start((L["Exploring %s"]):format(ZoneName(map)), stops, "explore")
    if n == 0 then return nil, L["Those areas can't be placed on the map here."] end
    return n
end

E:RegisterSlash("atlas", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(%S*)")
    local D = DJ()
    if word == "next" then
        local n, why = AT:Next(D:CurrentZone())
        if n then E:Print((L["The arrow goes round %d areas you haven't explored, nearest first. /ag trip stop ends it."]):format(n))
        else E:Print(why) end
        return
    end
    -- 9.0 (9225): the borders a pack documents, and the areas known only by a spot.
    if word == "borders" or word == "border" then
        local arg = rest:gsub("^%s*%S+%s*", "")
        local map = arg ~= "" and D:FindZone(arg) or D:CurrentZone()
        local lines = E.Places and map and E.Places:BoundaryLines(map) or { L["No exploration data for that zone."] }
        E:Print(lines[1])
        for i = 2, math.min(#lines, 21) do AetherGuide.Out("  " .. lines[i]) end
        return
    end
    local rows = AT:Zones(true)
    if #rows == 0 then
        E:Print(L["No exploration data, or this game client can't tell what you've explored. The data comes with the Explorer and achievements pack."])
        return
    end
    if word == "all" then
        local sorted = {}
        for _, z in ipairs(rows) do sorted[#sorted + 1] = z end
        table.sort(sorted, function(a, b)
            if a.cont ~= b.cont then return a.cont < b.cont end
            return ZoneName(a.map) < ZoneName(b.map)
        end)
        local cont
        for _, z in ipairs(sorted) do
            if z.cont ~= cont then cont = z.cont; E:Print(ZoneName(cont) .. ":") end
            AetherGuide.Out("  " .. AT.ZoneLine(z))
        end
        return
    end
    if word ~= "" then
        local map = D:FindZone(rest)
        local z = map and AT:Zone(map)
        if not z then E:Print(L["No exploration data for that zone."]); return end
        E:Print(AT.ZoneLine(z) .. ".")
        if #z.left > 0 then AetherGuide.Out("  " .. (L["Left to see: %s."]):format(LeftNames(z, 20))) end
        return
    end
    local s = AT.Summary(rows)
    if s.reported == 0 then
        E:Print(L["No exploration data, or this game client can't tell what you've explored. The data comes with the Explorer and achievements pack."])
        return
    end
    E:Print((L["You've explored %d of %d areas (%d%%), and every area of %d of %d zones."]):format(s.explored, s.reported,
        Pct(s.explored, s.reported), s.done, s.zones))
    if s.unknown > 0 then
        AetherGuide.Out("  " .. (L["The game can't report %d more areas, so they're left out of these numbers."]):format(s.unknown))
    end
    local conts = {}
    for cont in pairs(s.conts) do conts[#conts + 1] = cont end
    table.sort(conts)
    for _, cont in ipairs(conts) do
        local c = s.conts[cont]
        AetherGuide.Out(("  " .. L["%s: %d of %d areas, %d of %d zones done"]):format(ZoneName(cont), c.explored, c.reported, c.done, c.zones))
    end
    local close = AT.Closest(rows, 3)
    if #close > 0 then
        local names = {}
        for _, z in ipairs(close) do names[#names + 1] = (L["%s (%d left)"]):format(ZoneName(z.map), AT.LeftCount(z)) end
        AetherGuide.Out("  " .. (L["Closest to done: %s."]):format(table.concat(names, ", ")))
    end
    local here = AT:Zone(D:CurrentZone())
    if here then
        AetherGuide.Out("  " .. (L["Here: %s."]):format(AT.ZoneLine(here)))
        if #here.left > 0 then AetherGuide.Out("  " .. (L["Left to see: %s. /ag atlas next points the way."]):format(LeftNames(here))) end
    end
end, L["your explored areas, zone by zone, and what's left (/ag atlas next points the way)"])

---------------------------------------------------------------------------
-- Zone mastery
---------------------------------------------------------------------------
local function Faction()
    local f = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    return f == "Horde" and "Horde" or "Alliance"
end

-- The quests of each zone for your faction: { [map] = { questId, ... } }.
-- The Explorer pack's every-quest guides when they're there; the quest
-- givers in the NPC data otherwise.
function MA:ZoneQuests()
    local faction = Faction()
    local rev = (E.registryRevision or 0)
    if self.quests and self.quests.rev == rev and self.quests.faction == faction then return self.quests.byZone end
    local byZone, seen = {}, {}
    local function Add(map, q)
        if not (map and q) then return end
        byZone[map] = byZone[map] or {}
        seen[map] = seen[map] or {}
        if not seen[map][q] then seen[map][q] = true; table.insert(byZone[map], q) end
    end
    for id, g in pairs(E:GetAllGuides() or {}) do
        if g.pack == "explorer" and type(id) == "string" and id:match("^complete_") and (g.faction == "Both" or g.faction == faction) then
            local map = tonumber(id:match("_(%d+)$"))
            if not map then
                local count, best = {}, nil
                for _, s in ipairs(g.steps or {}) do
                    if s.zoneMapId then
                        count[s.zoneMapId] = (count[s.zoneMapId] or 0) + 1
                        if not best or count[s.zoneMapId] > count[best] then best = s.zoneMapId end
                    end
                end
                map = best
            end
            for _, s in ipairs(g.steps or {}) do
                if s.action == "ACCEPT" and tonumber(s.questId) then Add(map, tonumber(s.questId)) end
            end
        end
    end
    local source = next(byZone) and "pack" or nil
    if not source then
        local R = E.ReferenceWorld
        local npcs = R and R.Data and R:Data("npcs")
        local letter = faction == "Horde" and "H" or "A"
        for _, n in pairs(npcs or {}) do
            local starts = n.questStarts
            if type(starts) == "table" and #starts > 0 and tostring(n.friendlyToFaction or ""):find(letter, 1, true) then
                local m = tonumber((n.spawns or ""):match("^(%d+),"))
                for _, q in ipairs(starts) do Add(m, q) end
            end
        end
        source = next(byZone) and "npc" or nil
    end
    self.quests = { rev = rev, faction = faction, byZone = byZone, source = source }
    return byZone
end

-- { quests = { done, total }, explore = { done, total }, rares = { done, total } }
-- for a zone; a part with nothing to count is left out.
function MA:Parts(map)
    local parts = {}
    local qs = self:ZoneQuests()[map]
    if qs and #qs > 0 then
        local done = 0
        for _, q in ipairs(qs) do if E:IsQuestDone(q) then done = done + 1 end end
        parts.quests = { done = done, total = #qs }
    end
    local z = AT:Zone(map)
    if z and (z.reported or z.total) > 0 then parts.explore = { done = z.explored, total = z.reported or z.total } end
    local R = E.Rares
    local rares = R and R.InZone and R:InZone(map) or {}
    if #rares > 0 then
        local done = 0
        for _, id in ipairs(rares) do if R:Killed(id) then done = done + 1 end end
        parts.rares = { done = done, total = #rares }
    end
    return parts
end

-- One share (0-1) for the parts there are: each part counts the same. Pure.
function MA.Score(parts)
    local sum, n = 0, 0
    for _, key in ipairs({ "quests", "explore", "rares" }) do
        local p = parts and parts[key]
        if p and p.total > 0 then
            sum = sum + math.min(1, p.done / p.total)
            n = n + 1
        end
    end
    if n == 0 then return nil, 0 end
    return sum / n, n
end

MA.RANKS = {
    { at = 1, label = L["Mastered"] },
    { at = 0.75, label = L["Nearly mastered"] },
    { at = 0.5, label = L["Well known"] },
    { at = 0.25, label = L["Getting to know it"] },
    { at = 0, label = L["New here"] },
}

function MA.Rank(share)
    for _, r in ipairs(MA.RANKS) do
        if (share or 0) >= r.at - 1e-9 then return r.label end
    end
    return MA.RANKS[#MA.RANKS].label
end

function MA:Zone(map)
    if not map then return nil end
    local parts = self:Parts(map)
    local share, n = MA.Score(parts)
    if not share then return nil end
    return { map = map, parts = parts, share = share, parts_n = n, rank = MA.Rank(share) }
end

MA.PART_LABEL = { quests = L["Quests"], explore = L["Areas"], rares = L["Rares killed"] }

function MA.Line(m)
    local bits = {}
    for _, key in ipairs({ "quests", "explore", "rares" }) do
        local p = m.parts[key]
        if p then bits[#bits + 1] = ("%s %d/%d"):format(MA.PART_LABEL[key], p.done, p.total) end
    end
    return (L["%s: %d%% (%s) - %s"]):format(ZoneName(m.map), Pct(m.share, 1), m.rank, table.concat(bits, ", "))
end

-- Every zone you've started: { mastery rows }, best first.
function MA:All()
    local maps = {}
    for map in pairs(self:ZoneQuests()) do maps[map] = true end
    local P = E.Places
    for map in pairs(P and P.areas or {}) do maps[map] = true end
    local out = {}
    for map in pairs(maps) do
        local m = self:Zone(map)
        if m and m.share > 0 then out[#out + 1] = m end
    end
    table.sort(out, function(a, b) if a.share ~= b.share then return a.share > b.share end; return a.map < b.map end)
    return out
end

-- Say once when the zone you're in is mastered.
function MA:Check()
    if InCombatLockdown and InCombatLockdown() then return end
    if type(AetherGuideCharDB) ~= "table" then return end
    -- Only with the NPC data already in (the rare alerts load it): this
    -- check never loads it by itself.
    if not (E.ReferenceWorld and E.ReferenceWorld.npcs) then return end
    local map = DJ() and DJ():CurrentZone()
    local m = map and self:Zone(map)
    if not (m and m.share >= 1 and m.parts_n >= 2) then return end
    AetherGuideCharDB.masteredZones = type(AetherGuideCharDB.masteredZones) == "table" and AetherGuideCharDB.masteredZones or {}
    if AetherGuideCharDB.masteredZones[map] then return end
    AetherGuideCharDB.masteredZones[map] = (E.Now and E.Now()) or 0
    E:Print((L["You've mastered %s: every quest, area and rare there is done."]):format(ZoneName(map)))
end

E:RegisterSlash("mastery", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(%S*)")
    -- 7.0 (7018): /ag mastery route, a route through every quest left (ZoneRoute.lua).
    if word == "route" and E.ZoneRoute then return E.ZoneRoute:Slash((rest:gsub("^%s*%S+%s*", ""))) end
    if word == "all" then
        local list = MA:All()
        if #list == 0 then E:Print(L["No zone started yet, or no data for your zones."]); return end
        E:Print(L["Your zones, best first:"])
        for i = 1, math.min(15, #list) do AetherGuide.Out("  " .. MA.Line(list[i])) end
        return
    end
    local D = DJ()
    local map = word ~= "" and D:FindZone(rest) or D:CurrentZone()
    local m = map and MA:Zone(map)
    if not m then E:Print(L["No quests, areas or rares known for that zone."]); return end
    E:Print(MA.Line(m) .. ".")
    local p = m.parts
    if p.quests and p.quests.done < p.quests.total then
        AetherGuide.Out("  " .. (L["%d quests left here. /ag now shows what's close."]):format(p.quests.total - p.quests.done))
    end
    if p.explore and p.explore.done < p.explore.total then
        AetherGuide.Out("  " .. (L["%d areas left to explore. /ag atlas next points the way."]):format(p.explore.total - p.explore.done))
    end
    if p.rares and p.rares.done < p.rares.total then
        AetherGuide.Out("  " .. (L["%d rares left to kill. /ag rares zone lists them."]):format(p.rares.total - p.rares.done))
    end
end, L["how much of a zone you've done: quests, areas explored and rares killed"])

local function Check()
    local run = function() local ok, err = pcall(MA.Check, MA); if not ok then E:ReportError("zone mastery", err) end end
    if C_Timer and C_Timer.After then C_Timer.After(2, run) else run() end
end
E:OnGameEvent("QUEST_TURNED_IN", "Mastery", Check)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "Mastery", function() AT:Forget(); Check() end)
E:RegisterCallback("DISCOVERY_ADDED", function() AT:Forget(); Check() end)
E:OnGameEvent("UI_INFO_MESSAGE", "Atlas", function() AT:Forget() end)
