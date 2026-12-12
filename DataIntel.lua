-- AetherGuide/DataIntel.lua
-- 8.0 phase 24, Aether Data Intelligence: questions about the reference data
-- that guides stand on, answered from the entity sources (DataSources.lua).
-- Every 8.0 feature can call these; the studio's data screens show them
-- (DataIntelView.lua).
--
--   E:EntityConflicts(opts)        8232 where sources (or guides) disagree
--   E:MissingEntities(opts)        8234 what guides use that no source knows
--                                  well enough: no name, no spot, unsure
--   E:ComparePositions(kind, id, which)  8236 every competing spot for one
--                                  entity, grouped, with the one to trust
--   E:GuidesUsing(kind, id)        8239 the guides and steps that use it
--   E:AffectedGuides(list)         8239 the same for several changed entities
--   E:EntityCoverage()             8240 completeness by kind, zone, profession
--   E:DataHistory()                8237 how the shipped data changed between
--                                  versions (snapshot per version, bounded)
--   E:CorrectionText()             8238 corrections to paste for us: no
--                                  character names, nothing personal
-- Positions are zone map percentages (0-100), as in the steps.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local DI = E.DataIntel or {}
E.DataIntel = DI
local DS = E.DataSources
local Leg = E.DataLayer
if not (DS and Leg) then return end

DI.LIMIT = 200
DI.HISTORY_VERSIONS = 12
DI.HISTORY_CHANGES = 300
DI.SIG_CAP = 8000
DI.CORRECTIONS_CAP = 50
DI.CLUSTER = 1.5   -- map units: spots this close are the same spot

local function Now() return (time and time()) or os.time() end
local function Round(v) return math.floor((tonumber(v) or 0) * 10 + 0.5) / 10 end
local SortedKeys = DS.SortedKeys

DI.PLACE = { place = { "map", "x", "y" }, endPlace = { "endMap", "endX", "endY" } }
DI.GROUP = { map = "place", x = "place", y = "place", endMap = "endPlace", endX = "endPlace", endY = "endPlace" }

function DI.SpotText(map, x, y)
    if not (map and x and y) then return "?" end
    return ("%d %.1f, %.1f"):format(map, x, y)
end

-- The entities the loaded guides use, most used first: { kind, id, uses }.
function DI.UsedEntities(ix)
    local out = {}
    if not ix then return out end
    for id, q in pairs(ix.quests) do out[#out + 1] = { kind = "quest", id = id, uses = q.uses or 0 } end
    for id, o in pairs(ix.objects) do out[#out + 1] = { kind = "object", id = id, uses = o.uses or 0 } end
    for id, it in pairs(ix.items) do out[#out + 1] = { kind = "item", id = id, uses = it.uses or 0 } end
    for id, pl in pairs(DS.PlaceById(ix)) do out[#out + 1] = { kind = "place", id = id, uses = pl.uses or 0 } end
    table.sort(out, function(a, b)
        if a.uses ~= b.uses then return a.uses > b.uses end
        if a.kind ~= b.kind then return a.kind < b.kind end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

---------------------------------------------------------------------------
-- 8232 Conflicts
---------------------------------------------------------------------------
-- What each source says for a group of fields ("place"): { source, value, trust }.
local function GroupValues(rec, group)
    local f = DI.PLACE[group]
    local bySource, order = {}, {}
    for i, field in ipairs(f) do
        for _, v in ipairs(rec.sources[field] or {}) do
            local e = bySource[v.source]
            if not e then e = { source = v.source, trust = v.trust, parts = {} }; bySource[v.source] = e; order[#order + 1] = v.source end
            e.parts[i] = v.value
        end
    end
    local out = {}
    for _, sid in ipairs(order) do
        local e = bySource[sid]
        out[#out + 1] = { source = sid, trust = e.trust, value = DI.SpotText(e.parts[1], e.parts[2], e.parts[3]) }
    end
    return out
end

-- Spots of one list more than DI.CLUSTER apart: the guides disagree.
-- Each side's guides are compared among themselves: a quest both sides
-- share may be given by a different NPC to each.
function DI.RouteSpread(spots)
    if type(spots) ~= "table" or #spots < 2 then return nil end
    local tops = {}
    for _, p in ipairs(spots) do
        local t = tops[p.side or "B"]
        if not t or p.n > t.n then tops[p.side or "B"] = p end
    end
    local out, added = nil, {}
    local function add(p)
        if added[p] then return end
        added[p] = true
        out = out or {}
        out[#out + 1] = { source = "routes: " .. tostring(p.ref and p.ref.guide), trust = DS.TRUST.routes,
                          value = DI.SpotText(p.map, p.x, p.y) }
    end
    for _, p in ipairs(spots) do
        local top = tops[p.side or "B"]
        if p ~= top and (p.map ~= top.map or math.abs(p.x - top.x) > DI.CLUSTER or math.abs(p.y - top.y) > DI.CLUSTER) then
            add(top); add(p)
        end
    end
    return out
end

-- One entity's conflicts: { kind, id, name, uses, confidence, fields = {
-- { field = "place" | "endPlace" | <field>, values = { {source, value, trust} } } } } or nil.
function DI.ConflictOf(kind, id, uses)
    local rec = E:Entity(kind, id)
    local fields, done = {}, {}
    if rec then
        for field in pairs(rec.conflicts) do
            local group = DI.GROUP[field]
            if group and not done[group] then
                done[group] = true
                fields[#fields + 1] = { field = group, values = GroupValues(rec, group) }
            elseif not group then
                local vals = {}
                for _, v in ipairs(rec.sources[field] or {}) do
                    vals[#vals + 1] = { source = v.source, trust = v.trust, value = Leg.Describe(v.value) }
                end
                fields[#fields + 1] = { field = field, values = vals }
            end
        end
    end
    local ix = DS.index
    local q = kind == "quest" and ix and ix.quests[tonumber(id)]
    local pl = kind == "place" and ix and DS.PlaceById(ix)[id]
    local spreads = q and { place = DI.RouteSpread(q.accept), endPlace = DI.RouteSpread(q.turnin) }
        or (pl and { place = DI.RouteSpread(pl.spots) }) or {}
    for group, vals in pairs(spreads) do
        if not done[group] then
            done[group] = true
            fields[#fields + 1] = { field = group, values = vals, guides = true }
        end
    end
    if #fields == 0 then return nil end
    table.sort(fields, function(a, b) return a.field < b.field end)
    return { kind = kind, id = id, name = E:EntityName(kind, id), uses = uses or 0,
             confidence = rec and rec.confidence or nil, fields = fields }
end

-- Every conflict among what the loaded guides use (and the NPCs you met),
-- most used first. opts = { limit = 200, kind = "quest" }. Returns the list
-- and how many there are in all.
function E:EntityConflicts(opts)
    opts = opts or {}
    local ix = DS:Fresh(true)
    local limit = tonumber(opts.limit) or DI.LIMIT
    local out, total = {}, 0
    local list = DI.UsedEntities(ix)
    local seen = DS.Sightings(false)
    for _, key in ipairs(SortedKeys(seen)) do
        local id = tostring(key):match("^npc:(%d+)$")
        if id then list[#list + 1] = { kind = "npc", id = tonumber(id), uses = 0 } end
    end
    for _, e in ipairs(list) do
        if not opts.kind or opts.kind == e.kind then
            local c = DI.ConflictOf(e.kind, e.id, e.uses)
            if c then
                total = total + 1
                if #out < limit then out[#out + 1] = c end
            end
        end
    end
    return out, total
end

---------------------------------------------------------------------------
-- 8234 Missing references
---------------------------------------------------------------------------
-- Why one entity isn't known well enough: a list of "noName", "noPickup",
-- "noHandIn", "unsure", or nil.
function DI.MissingOf(kind, id, ix)
    local rec = E:Entity(kind, id)
    local why = {}
    if not rec then return { "unknown" } end
    if kind ~= "place" and kind ~= "zone" and not (type(rec.name) == "string" and rec.name ~= "") then why[#why + 1] = "noName" end
    if kind == "quest" then
        local q = ix and ix.quests[tonumber(id)]
        if q and q.accept and rec.x == nil then why[#why + 1] = "noPickup" end
        if q and q.turnin and rec.endX == nil then why[#why + 1] = "noHandIn" end
    end
    if (rec.confidence or 0) < Leg.ESTIMATED then why[#why + 1] = "unsure" end
    return #why > 0 and why or nil
end

DI.WHY = {
    unknown = "No source knows it",
    noName = "No name",
    noPickup = "No pickup spot",
    noHandIn = "No hand-in spot",
    unsure = "Sources are unsure",
}

-- What needs looking into, most used first: { kind, id, name, uses, why,
-- confidence }. opts = { limit, kind }. Returns the list and the total.
function E:MissingEntities(opts)
    opts = opts or {}
    local ix = DS:Fresh(true)
    local limit = tonumber(opts.limit) or DI.LIMIT
    local out, total = {}, 0
    for _, e in ipairs(DI.UsedEntities(ix)) do
        if not opts.kind or opts.kind == e.kind then
            local why = DI.MissingOf(e.kind, e.id, ix)
            if why then
                total = total + 1
                if #out < limit then
                    out[#out + 1] = { kind = e.kind, id = e.id, name = E:EntityName(e.kind, e.id), uses = e.uses,
                                      why = why, confidence = E:EntityConfidence(e.kind, e.id) }
                end
            end
        end
    end
    return out, total
end

---------------------------------------------------------------------------
-- 8236 Comparing spots
---------------------------------------------------------------------------
-- Every spot any source gives for one entity's place (which = "start", the
-- default, or "end" for a quest's hand-in): { source, map, x, y, trust, n,
-- spawn, guide }.
function DI.Candidates(kind, id, which)
    local fields = which == "end" and DI.PLACE.endPlace or DI.PLACE.place
    local rec = E:Entity(kind, id)
    local out = {}
    local ix = DS.index
    local routeSpots
    if ix and kind == "quest" then
        local q = ix.quests[tonumber(id)]
        routeSpots = q and (which == "end" and q.turnin or q.accept)
    elseif ix and kind == "place" then
        local pl = DS.PlaceById(ix)[id]
        routeSpots = pl and pl.spots
    end
    for _, p in ipairs(routeSpots or {}) do
        out[#out + 1] = { source = "routes", map = p.map, x = p.x, y = p.y, trust = DS.TRUST.routes, n = p.n,
                          guide = p.ref and p.ref.guide }
    end
    if rec then
        local by = {}
        for i, field in ipairs(fields) do
            for _, v in ipairs(rec.sources[field] or {}) do
                if not (v.source == "routes" and routeSpots) then
                    local e = by[v.source]
                    if not e then e = { source = v.source, trust = v.trust, n = 1 }; by[v.source] = e; out[#out + 1] = e end
                    e[({ "map", "x", "y" })[i]] = v.value
                end
            end
        end
    end
    if kind == "npc" then
        local npcs = DS.NpcData(false)
        local n = npcs and npcs[tonumber(id)]
        if type(n) == "table" and not DS.NpcSpot(n) then
            for _, s in ipairs(DS.ParseSpawns(n.spawns, 10)) do
                out[#out + 1] = { source = "npcdata", map = s.map, x = s.x, y = s.y, trust = DS.TRUST.npcdata, n = 1, spawn = true }
            end
        end
    end
    local clean = {}
    for _, c in ipairs(out) do
        if tonumber(c.map) and tonumber(c.x) and tonumber(c.y) then clean[#clean + 1] = c end
    end
    return clean
end

-- Group the spots and pick one: { kind, id, which, best = { map, x, y,
-- sources = {...}, confidence, level }, groups = {...}, flagged, candidates }.
-- A group counts each source once, at its trust; the heaviest group wins.
-- flagged: another group (not just more spawns of a roaming NPC) disagrees.
function E:ComparePositions(kind, id, which)
    DS:Fresh(true)
    local cands = DI.Candidates(kind, id, which)
    table.sort(cands, function(a, b)
        if a.trust ~= b.trust then return a.trust > b.trust end
        if (a.n or 1) ~= (b.n or 1) then return (a.n or 1) > (b.n or 1) end
        return tostring(a.source) < tostring(b.source)
    end)
    local groups = {}
    for _, c in ipairs(cands) do
        local home
        for _, g in ipairs(groups) do
            if g.map == c.map and math.abs(g.x - c.x) <= DI.CLUSTER and math.abs(g.y - c.y) <= DI.CLUSTER then home = g; break end
        end
        if not home then
            home = { map = c.map, x = c.x, y = c.y, members = {}, trustBy = {}, weight = 0, top = 0, onlySpawns = true }
            groups[#groups + 1] = home
        end
        home.members[#home.members + 1] = c
        if c.spawn then home.hasSpawn = true else home.onlySpawns = false end
        if not home.trustBy[c.source] or c.trust > home.trustBy[c.source] then home.trustBy[c.source] = c.trust end
    end
    for _, g in ipairs(groups) do
        local w, top, n = 0, 0, 0
        for _, t in pairs(g.trustBy) do w = w + t; n = n + 1; if t > top then top = t end end
        g.weight, g.top, g.sourceCount = w, top, n
        g.sources = SortedKeys(g.trustBy)
    end
    table.sort(groups, function(a, b)
        if a.weight ~= b.weight then return a.weight > b.weight end
        return a.top > b.top
    end)
    local res = { kind = kind, id = id, which = which or "start", groups = groups, candidates = cands, flagged = false }
    local best = groups[1]
    if not best then return res end
    -- A roaming NPC stands in many places: only a spot at none of them is
    -- a disagreement. Anything else: more than one group is.
    local spawns = false
    for _, g in ipairs(groups) do if g.hasSpawn then spawns = true end end
    if spawns then
        for _, g in ipairs(groups) do if not g.hasSpawn then res.flagged = true end end
    else
        res.flagged = #groups > 1
    end
    local c = math.min(1, best.top + 0.1 * (best.sourceCount - 1))
    local second = groups[2]
    if second and not second.onlySpawns and second.weight >= best.weight / 2 then c = c * 0.6 end
    res.best = { map = best.map, x = best.x, y = best.y, sources = best.sources, confidence = c,
                 level = E:ConfidenceLevel(c), label = E:ConfidenceLabel(c) }
    return res
end

---------------------------------------------------------------------------
-- 8239 Guides that use something
---------------------------------------------------------------------------
-- A step matcher for one entity, or nil.
function DI.StepMatcher(kind, id)
    local num = tonumber(id)
    if kind == "quest" then
        return function(s) return tonumber(s.questId) == num end
    elseif kind == "object" then
        return function(s) return tonumber(s.object) == num end
    elseif kind == "zone" then
        return function(s) return tonumber(s.zoneMapId) == num end
    elseif kind == "item" then
        local rewardOf = {}
        for _, l in ipairs(E:EntityLinks("item", num)) do if l.rel == "rewardOf" then rewardOf[l.id] = true end end
        return function(s)
            if tonumber(s.item) == num or tonumber(s.itemId) == num then return true end
            return s.action == "TURNIN" and rewardOf[tonumber(s.questId)] == true
        end
    elseif kind == "npc" then
        local gives, takes = {}, {}
        for _, l in ipairs(E:EntityLinks("npc", num)) do
            if l.rel == "gives" then gives[l.id] = true elseif l.rel == "takes" then takes[l.id] = true end
        end
        local ref = E.GuidePointReference
        for key, v in pairs(type(ref) == "table" and ref or {}) do
            local q, action = tostring(key):match("^(%d+):(%u+)$")
            if q and type(v) == "table" and v[4] == num then
                if action == "ACCEPT" then gives[tonumber(q)] = true else takes[tonumber(q)] = true end
            end
        end
        return function(s)
            local q = tonumber(s.questId)
            if not q then return false end
            return (s.action == "ACCEPT" and gives[q]) or (s.action == "TURNIN" and takes[q]) or false
        end
    elseif kind == "place" then
        local p = DS.ParsePlace(id)
        if not p then return nil end
        local ix = DS.index
        local pl = ix and DS.PlaceById(ix)[id]
        return function(s, g)
            if s.action ~= p.action or tonumber(s.zoneMapId) ~= p.map or not (s.x and s.y) then return false end
            local gs = g.faction == "Alliance" and "A" or (g.faction == "Horde" and "H" or "B")
            if gs ~= p.side then return false end
            if p.class and (type(s.class) ~= "string" or s.class:upper() ~= p.class) then return false end
            for _, spot in ipairs(pl and pl.spots or { { x = p.x, y = p.y } }) do
                if math.abs(s.x - spot.x) <= DS.NEAR and math.abs(s.y - spot.y) <= DS.NEAR then return true end
            end
            return false
        end
    end
end

-- { { guide = id, title, steps = { idx, ... }, own = bool }, ... }, most
-- steps first, and the number of steps in all. Your own routes count too.
function E:GuidesUsing(kind, id)
    local match = DI.StepMatcher(kind, id)
    local out, total = {}, 0
    if not match then return out, 0 end
    for _, g in ipairs(DS.GuideList(true)) do
        local steps
        for i, s in ipairs(g.steps) do
            if type(s) == "table" and match(s, g) then
                steps = steps or {}
                steps[#steps + 1] = i
            end
        end
        if steps then
            total = total + #steps
            out[#out + 1] = { guide = g.id, title = g.title, steps = steps, own = DS.IsOwnRoute(g.id) }
        end
    end
    table.sort(out, function(a, b)
        if #a.steps ~= #b.steps then return #a.steps > #b.steps end
        return tostring(a.guide) < tostring(b.guide)
    end)
    return out, total
end

-- Several changed entities at once ({ {kind, id}, ... }, e.g. a version's
-- changes): { [guideId] = { guide, title, steps = {...}, because = { "quest 12", ... } } }
-- as a list, most steps first.
function E:AffectedGuides(list)
    local by, order = {}, {}
    for _, e in ipairs(list or {}) do
        local used = E:GuidesUsing(e.kind, e.id)
        for _, u in ipairs(used) do
            local a = by[u.guide]
            if not a then
                a = { guide = u.guide, title = u.title, own = u.own, steps = {}, stepSet = {}, because = {} }
                by[u.guide] = a; order[#order + 1] = a
            end
            for _, i in ipairs(u.steps) do
                if not a.stepSet[i] then a.stepSet[i] = true; a.steps[#a.steps + 1] = i end
            end
            a.because[#a.because + 1] = e.kind .. " " .. tostring(e.id)
        end
    end
    for _, a in ipairs(order) do table.sort(a.steps); a.stepSet = nil end
    table.sort(order, function(a, b)
        if #a.steps ~= #b.steps then return #a.steps > #b.steps end
        return tostring(a.guide) < tostring(b.guide)
    end)
    return order
end

---------------------------------------------------------------------------
-- 8240 Coverage
---------------------------------------------------------------------------
-- { kinds = { {kind, total, named, placed, verified} }, zones = { {map,
-- name, quests, placed, verified} }, professions = { {name, recipes,
-- withReagents, sourced} } }. "placed" for a quest: a pickup or hand-in spot.
function E:EntityCoverage()
    local ix = DS:Fresh(true)
    local kinds, byKind, zones = {}, {}, {}
    for _, k in ipairs({ "quest", "object", "item", "place" }) do
        byKind[k] = { kind = k, total = 0, named = 0, placed = 0, verified = 0 }
        kinds[#kinds + 1] = byKind[k]
    end
    for _, e in ipairs(DI.UsedEntities(ix)) do
        local c = byKind[e.kind]
        local rec = E:Entity(e.kind, e.id)
        c.total = c.total + 1
        if rec and type(rec.name) == "string" and rec.name ~= "" then c.named = c.named + 1 end
        local placed = rec and (rec.x ~= nil or rec.endX ~= nil or (e.kind == "object" and rec.map ~= nil))
        if placed then c.placed = c.placed + 1 end
        if rec and rec.verified then c.verified = c.verified + 1 end
        if e.kind == "quest" then
            local q = ix.quests[e.id]
            local map = q and q.zone
            if map then
                local z = zones[map]
                if not z then z = { map = map, quests = 0, placed = 0, verified = 0 }; zones[map] = z end
                z.quests = z.quests + 1
                if placed then z.placed = z.placed + 1 end
                if rec and rec.verified then z.verified = z.verified + 1 end
            end
        end
    end
    local zoneList = {}
    for map, z in pairs(zones) do
        z.name = E:EntityName("zone", map)
        zoneList[#zoneList + 1] = z
    end
    table.sort(zoneList, function(a, b)
        if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
        return a.map < b.map
    end)
    local profs = {}
    local d = E.ProfData and E.ProfData.data
    if d then
        local by = {}
        for _, sid in ipairs(SortedKeys(d.recipes)) do
            local r = d.recipes[sid]
            local name = type(r) == "table" and r.profession
            if name then
                local p = by[name]
                if not p then p = { name = name, recipes = 0, withReagents = 0, sourced = 0 }; by[name] = p; profs[#profs + 1] = p end
                p.recipes = p.recipes + 1
                if type(r.reagents) == "table" and #r.reagents > 0 then
                    p.withReagents = p.withReagents + 1
                    local all = true
                    for _, rg in ipairs(r.reagents) do
                        local item = type(rg) == "table" and rg[1] or rg
                        if not (d.sources[item] or DI.MadeBy(d, item)) then all = false; break end
                    end
                    if all then p.sourced = p.sourced + 1 end
                end
            end
        end
        table.sort(profs, function(a, b) return a.name < b.name end)
    end
    return { kinds = kinds, zones = zoneList, professions = profs }
end

function DI.MadeBy(d, item)
    d.madeBy = d.madeBy or {}
    if d.madeByFor ~= d.recipes then
        d.madeBy, d.madeByFor = {}, d.recipes
        for _, r in pairs(d.recipes) do if type(r) == "table" and r.makes then d.madeBy[r.makes] = true end end
    end
    return d.madeBy[item] == true
end

---------------------------------------------------------------------------
-- 8237 History: what the shipped data says, kept once per version.
-- AetherGuideDB.dataHistory = { versions = { {id, label, at, profile, count,
-- changed} } (newest last, DI.HISTORY_VERSIONS), changes = { {at, from, to,
-- kind, id, what, now} } (newest last, DI.HISTORY_CHANGES), sigs = { quest =
-- "id=name.place;...", place = "..." } } (at most DI.SIG_CAP entities).
-- Only the shipped data counts (the guides and the quest names), not what's
-- loaded or what you saw, so a version is compared with a version.
---------------------------------------------------------------------------
local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
function DI.Hash(text)
    local h = 5381
    text = tostring(text)
    for i = 1, #text do h = (h * 33 + text:byte(i)) % 16777216 end
    local out = ""
    repeat
        local d = h % 36
        out = B36:sub(d + 1, d + 1) .. out
        h = math.floor(h / 36)
    until h == 0
    return out
end

local function Num(v) return v and ("%.1f"):format(v) or "" end

-- name-hash.place-hash for one entity, from the shipped data only, and the
-- words for what it says now.
function DI.Signature(kind, id, ix)
    if kind == "quest" then
        local q = ix.quests[id]
        if not q then return nil end
        local a, t = DS.TopSpot(q.accept), DS.TopSpot(q.turnin)
        local name = E.questNames and E.questNames[id] or ""
        local lv = E.questLevels and E.questLevels[id]
        local nameSig = name .. "|" .. (type(lv) == "table" and (tostring(lv[1]) .. "/" .. tostring(lv[2])) or "")
        local placeSig = (a and (a.map .. " " .. Num(a.x) .. " " .. Num(a.y)) or "") .. "|" ..
            (t and (t.map .. " " .. Num(t.x) .. " " .. Num(t.y)) or "")
        return DI.Hash(nameSig) .. "." .. DI.Hash(placeSig), (a and DI.SpotText(a.map, a.x, a.y) or "-") .. " / " ..
            (t and DI.SpotText(t.map, t.x, t.y) or "-")
    elseif kind == "place" then
        local pl = DS.PlaceById(ix)[id]
        local top = pl and DS.TopSpot(pl.spots)
        if not top then return nil end
        return "0." .. DI.Hash(top.map .. " " .. Num(top.x) .. " " .. Num(top.y)), DI.SpotText(top.map, top.x, top.y)
    end
end

function DI.ParseSigs(text)
    local out = {}
    if type(text) ~= "string" then return out end
    for id, sig in text:gmatch("([^;=]+)=([^;]+)") do out[tonumber(id) or id] = sig end
    return out
end

function DI.EncodeSigs(t)
    local parts = {}
    for _, id in ipairs(SortedKeys(t)) do parts[#parts + 1] = tostring(id) .. "=" .. t[id] end
    return table.concat(parts, ";")
end

-- This version: the add-on's and every pack's.
function DI.VersionId()
    local parts = { tostring(E.PRODUCT_VERSION or "?") }
    local packs = {}
    for _, p in ipairs(E.GetPacks and E:GetPacks() or {}) do
        if type(p) == "table" and p.id then packs[#packs + 1] = tostring(p.id) .. "@" .. tostring(p.version or "?") end
    end
    table.sort(packs)
    for _, p in ipairs(packs) do parts[#parts + 1] = p end
    local text = table.concat(parts, ";")
    return DI.Hash(text), tostring(E.PRODUCT_VERSION or "?") .. (#packs > 0 and (" + " .. #packs .. " packs") or "")
end

function DI.HistoryStore(create)
    if type(AetherGuideDB) ~= "table" then return nil end
    local h = AetherGuideDB.dataHistory
    if type(h) ~= "table" then
        if not create then return nil end
        h = {}
        AetherGuideDB.dataHistory = h
    end
    if type(h.versions) ~= "table" then h.versions = {} end
    if type(h.changes) ~= "table" then h.changes = {} end
    if type(h.sigs) ~= "table" then h.sigs = {} end
    return h
end

-- Compare the shipped data with the last version kept. force: even when the
-- version is the same. Returns the new version entry and its changes, or nil
-- when nothing was recorded.
-- pause (optional): called every DI.HISTORY_STEP entities, so the work can
-- be spread over frames (ScheduleHistory runs it in a coroutine).
DI.HISTORY_STEP = 150
function DI:RecordHistory(force, ix, pause)
    ix = ix or DS:Index(true)
    local done = 0
    local function tick() done = done + 1; if pause and done % DI.HISTORY_STEP == 0 then pause() end end
    local h = DI.HistoryStore(true)
    if not (h and ix) then return nil end
    local vid, label = DI.VersionId()
    local last = h.versions[#h.versions]
    if last and last.id == vid and not force then return nil end
    local changes, count = {}, 0
    local now = Now()
    local merged = {}
    for _, kind in ipairs({ "quest", "place" }) do
        local old = DI.ParseSigs(h.sigs[kind])
        local new = {}
        local ids = kind == "quest" and SortedKeys(ix.quests) or SortedKeys(DS.PlaceById(ix))
        if pause then pause() end
        for _, id in ipairs(ids) do
            tick()
            local sig, words = DI.Signature(kind, id, ix)
            if sig then
                count = count + 1
                new[id] = sig
                local was = old[id]
                if was and was ~= sig then
                    local on, op = was:match("^([^.]*)%.(.*)$")
                    local nn, np = sig:match("^([^.]*)%.(.*)$")
                    local what = (on ~= nn and op ~= np) and "both" or (on ~= nn and "name" or "place")
                    changes[#changes + 1] = { at = now, from = last and last.label or "?", to = label, kind = kind, id = id,
                                              what = what, now = words }
                end
            end
        end
        for id, sig in pairs(old) do if new[id] == nil then new[id] = sig end end
        merged[kind] = new
    end
    -- Past the cap, entities the guides don't use now go first.
    local total = 0
    for _, t in pairs(merged) do for _ in pairs(t) do total = total + 1 end end
    if total > DI.SIG_CAP then
        for _, kind in ipairs({ "place", "quest" }) do
            local live = kind == "quest" and ix.quests or DS.PlaceById(ix)
            for _, id in ipairs(SortedKeys(merged[kind])) do
                if total <= DI.SIG_CAP then break end
                if not live[id] then merged[kind][id] = nil; total = total - 1 end
            end
        end
    end
    for kind, t in pairs(merged) do
        if pause then pause() end
        h.sigs[kind] = DI.EncodeSigs(t)
    end
    local entry = { id = vid, label = label, at = now, profile = E:DataProfile().id, count = count, changed = #changes }
    if last and last.id == vid then h.versions[#h.versions] = entry else h.versions[#h.versions + 1] = entry end
    while #h.versions > DI.HISTORY_VERSIONS do table.remove(h.versions, 1) end
    for _, c in ipairs(changes) do h.changes[#h.changes + 1] = c end
    while #h.changes > DI.HISTORY_CHANGES do table.remove(h.changes, 1) end
    return entry, changes
end

-- { versions = {...}, changes = {...} } (newest last), or empty lists.
function E:DataHistory()
    local h = DI.HistoryStore(false)
    return { versions = h and h.versions or {}, changes = h and h.changes or {} }
end

-- Once a session, after the guides are indexed: a new version is compared
-- with the last one. In the background, never in combat, and a piece a step
-- (9042: it was one step of about 8 ms): DI.HISTORY_STEP entities, then the
-- next frame goes on. The saved history changes only in the last step.
function DI:ScheduleHistory()
    if self.historyQueued or not E.AddJob then return end
    self.historyQueued = true
    local waited, co = 0, nil
    E:AddJob("dataHistory", function()
        if not co then
            local ix = DS:Index(false)
            if not ix then
                waited = waited + 1
                return waited > 600
            end
            local vid = DI.VersionId()
            local h = DI.HistoryStore(false)
            local last = h and h.versions[#h.versions]
            if last and last.id == vid then return true end     -- this version is kept already
            co = coroutine.create(function() DI:RecordHistory(false, ix, coroutine.yield) end)
        end
        local ok, err = coroutine.resume(co)
        if not ok then error(err, 0) end
        return coroutine.status(co) == "dead"
    end, { owner = "DataIntel", noCombat = true })
end

---------------------------------------------------------------------------
-- 9011 Checking the quest facts reference data (AetherGuide_QuestFacts, the
-- 8,824 records 8.0 added) against the other Forever data the add-on ships:
-- recount each table and compare with the counts it shipped with, and log
-- every record that points at something the Forever data doesn't have: a
-- quest not in the Forever quest list, an NPC not in the Forever NPC data, an
-- objective object or item the facts don't describe, a map that isn't a
-- Forever map, a spot off the map (outside 0-100), a standing outside 1-8 or
-- a record of the wrong shape.
---------------------------------------------------------------------------
DI.REFERENCE_TABLES = { "questFacts", "questItems", "questObjects", "escortPaths", "escortFoes", "questRep" }
-- What 8.0 shipped (tools/quest_facts.py, 8,824 records in all).
DI.REFERENCE_COUNTS = { questFacts = 3871, questItems = 1962, questObjects = 572, escortPaths = 3, escortFoes = 40,
                        questRep = 2376 }
DI.AUDIT_LOG_CAP = 400

local function IsList(t) return type(t) == "table" end
local function Coord(v) return type(v) == "number" and v == v and v >= 0 and v <= 100 end

-- look = { quest = fn(id) -> bool, npc = fn(id) -> bool, map = fn(id) -> bool }
-- (a missing function: that kind isn't checked). Returns { counts = { table
-- = n }, total, expected, countsOK, unsupported = { { table, id, why, ref } }
-- (the first DI.AUDIT_LOG_CAP), unsupportedCount, byWhy = { why = n },
-- records = n records with at least one problem }. Pure.
function DI.AuditReference(data, look)
    look = look or {}
    local res = { counts = {}, total = 0, expected = DI.REFERENCE_COUNTS, countsOK = true, unsupported = {},
                  unsupportedCount = 0, byWhy = {}, records = 0 }
    if type(data) ~= "table" then res.countsOK = false; return res end
    local bad = {}
    local function log(tbl, id, why, ref)
        res.unsupportedCount = res.unsupportedCount + 1
        res.byWhy[why] = (res.byWhy[why] or 0) + 1
        local key = tbl .. ":" .. tostring(id)
        if not bad[key] then bad[key] = true; res.records = res.records + 1 end
        if #res.unsupported < DI.AUDIT_LOG_CAP then
            res.unsupported[#res.unsupported + 1] = { table = tbl, id = id, why = why, ref = ref }
        end
    end
    local function quest(tbl, id, q, why)
        if look.quest and (type(q) ~= "number" or not look.quest(q)) then log(tbl, id, why or "unknownQuest", q) end
    end
    local function npc(tbl, id, n)
        if look.npc and (type(n) ~= "number" or not look.npc(n)) then log(tbl, id, "unknownNpc", n) end
    end
    local function map(tbl, id, m)
        if look.map and (type(m) ~= "number" or not look.map(m)) then log(tbl, id, "unknownMap", m) end
    end
    local function spot(tbl, id, x, y)
        if not (Coord(x) and Coord(y)) then log(tbl, id, "badSpot", tostring(x) .. "," .. tostring(y)) end
    end
    local items = type(data.questItems) == "table" and data.questItems or {}
    local objects = type(data.questObjects) == "table" and data.questObjects or {}
    for _, tbl in ipairs(DI.REFERENCE_TABLES) do
        local t = data[tbl]
        local n = 0
        for id, r in pairs(type(t) == "table" and t or {}) do
            n = n + 1
            if type(id) ~= "number" or type(r) ~= "table" then
                log(tbl, id, "badShape")
            elseif tbl == "questFacts" then
                quest(tbl, id, id)
                for _, f in ipairs({ "k", "c", "e" }) do
                    if r[f] ~= nil and not IsList(r[f]) then log(tbl, id, "badShape", f) end
                    for _, v in ipairs(IsList(r[f]) and r[f] or {}) do npc(tbl, id, v) end
                end
                for _, f in ipairs({ "i", "n" }) do
                    for _, v in ipairs(IsList(r[f]) and r[f] or {}) do
                        if not items[v] then log(tbl, id, "unknownItem", v) end
                    end
                end
                for _, v in ipairs(IsList(r.o) and r.o or {}) do
                    if not objects[v] then log(tbl, id, "unknownObject", v) end
                end
                for _, v in ipairs(IsList(r.x) and r.x or {}) do quest(tbl, id, v, "unknownLinkedQuest") end
                if r.nx ~= nil then quest(tbl, id, r.nx, "unknownLinkedQuest") end
                if r.bc ~= nil then quest(tbl, id, r.bc, "unknownLinkedQuest") end
                if r.t ~= nil then
                    if not IsList(r.t) then log(tbl, id, "badShape", "t")
                    else map(tbl, id, r.t[2]); spot(tbl, id, r.t[3], r.t[4]) end
                end
            elseif tbl == "questItems" then
                if type(r[1]) ~= "string" or r[1] == "" then log(tbl, id, "noName") end
                for _, v in ipairs(IsList(r[2]) and r[2] or {}) do npc(tbl, id, v) end
                for _, v in ipairs(IsList(r[4]) and r[4] or {}) do npc(tbl, id, v) end
            elseif tbl == "questObjects" then
                if type(r[1]) ~= "string" or r[1] == "" then log(tbl, id, "noName") end
                if r[2] ~= nil then map(tbl, id, r[2]); spot(tbl, id, r[3], r[4]) end
            elseif tbl == "escortPaths" then
                quest(tbl, id, id)
                npc(tbl, id, r[1])
                map(tbl, id, r[2])
                local path = IsList(r[3]) and r[3] or {}
                if #path < 2 or #path % 2 ~= 0 then log(tbl, id, "badShape", "path") end
                for i = 1, #path - 1, 2 do
                    if not (Coord(path[i]) and Coord(path[i + 1])) then log(tbl, id, "badSpot", i); break end
                end
            elseif tbl == "escortFoes" then
                quest(tbl, id, id)
                for _, v in ipairs(r) do npc(tbl, id, v) end
            elseif tbl == "questRep" then
                quest(tbl, id, id)
                for _, f in ipairs({ "mn", "mx" }) do
                    local v = r[f]
                    if v ~= nil and not (IsList(v) and type(v[2]) == "number" and v[2] >= 1 and v[2] <= 8) then
                        log(tbl, id, "badStanding", f)
                    end
                end
                if r.r ~= nil and not (IsList(r.r) and #r.r % 2 == 0) then log(tbl, id, "badShape", "r") end
                if r.g ~= nil then
                    if not IsList(r.g) then log(tbl, id, "badShape", "g")
                    else map(tbl, id, r.g[1]); spot(tbl, id, r.g[2], r.g[3]) end
                end
            end
        end
        res.counts[tbl] = n
        res.total = res.total + n
        if DI.REFERENCE_COUNTS[tbl] and DI.REFERENCE_COUNTS[tbl] ~= n then res.countsOK = false end
    end
    table.sort(res.unsupported, function(a, b)
        if a.table ~= b.table then return a.table < b.table end
        if a.id ~= b.id then return tostring(a.id) < tostring(b.id) end
        return a.why < b.why
    end)
    return res
end

-- The Forever data to check against: the quest list, the NPC data and the
-- maps (the zones the add-on has terrain for and every map an NPC stands on).
-- load: load the reference modules (out of combat) when they're not yet.
function DI.ReferenceLook(load)
    local R = E.ReferenceWorld
    local npcs = DS.NpcData(load)
    if load and E.QuestLevel then pcall(E.QuestLevel, E, 1) end      -- loads the quest names
    local maps = {}
    for m in pairs(E.ReferenceMapPacks or {}) do maps[m] = true end
    for _, n in pairs(type(npcs) == "table" and npcs or {}) do
        local sp = type(n) == "table" and n.spawns
        if type(sp) == "string" then for m in sp:gmatch("(%d+),[%d%.]+,[%d%.]+") do maps[tonumber(m)] = true end end
    end
    -- Forever quests: the quest list, and every quest an NPC of the Forever
    -- NPC data gives or takes.
    local names, levels, byNpc = E.questNames or {}, E.questLevels or {}, {}
    for _, n in pairs(type(npcs) == "table" and npcs or {}) do
        if type(n) == "table" then
            for _, q in ipairs(type(n.questStarts) == "table" and n.questStarts or {}) do byNpc[q] = true end
            for _, q in ipairs(type(n.questEnds) == "table" and n.questEnds or {}) do byNpc[q] = true end
        end
    end
    return {
        quest = (next(names) or next(levels) or next(byNpc)) and function(q) return names[q] ~= nil or levels[q] ~= nil or byNpc[q] == true end or nil,
        npc = type(npcs) == "table" and function(n) return type(npcs[n]) == "table" end or nil,
        map = next(maps) and function(m) return maps[m] == true end or nil,
    }, R
end

-- Load the quest facts and check them (the studio's "data verify").
function E:VerifyReferenceData()
    if not E.QuestFactsData and not (InCombatLockdown and InCombatLockdown()) then
        local A = E.AddOns or C_AddOns
        if A and A.LoadAddOn then pcall(A.LoadAddOn, "AetherGuide_QuestFacts") end
    end
    local look = DI.ReferenceLook(true)
    local res = DI.AuditReference(E.QuestFactsData, look)
    res.checked = { quest = look.quest ~= nil, npc = look.npc ~= nil, map = look.map ~= nil }
    res.loaded = E.QuestFactsData ~= nil
    return res
end

-- The log as text (one line per problem), for /ag studio data verify.
function DI.AuditText(res)
    local lines = { ("AetherGuide reference check, %s: %d records (%s), %d problems in %d records"):format(
        tostring(E.PRODUCT_VERSION or "?"), res.total, res.countsOK and "counts as shipped" or "counts differ", res.unsupportedCount, res.records) }
    for _, tbl in ipairs(DI.REFERENCE_TABLES) do
        lines[#lines + 1] = ("%s %d (shipped %s)"):format(tbl, res.counts[tbl] or 0, tostring(DI.REFERENCE_COUNTS[tbl]))
    end
    for _, u in ipairs(res.unsupported) do
        lines[#lines + 1] = ("%s %s %s%s"):format(u.table, tostring(u.id), u.why, u.ref ~= nil and (" " .. tostring(u.ref)) or "")
    end
    return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- 8238 Corrections to send us. One line each, starting "AGFIX 1", fields
-- split by " | ". Nothing about you: no character, realm or guild names, no
-- level, race or class; notes are cut short and stripped of links.
---------------------------------------------------------------------------
DI.MAX_NOTE = 140

function DI.Clean(text, max)
    text = tostring(text or "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
    text = text:gsub("[\r\n\t]", " "):gsub("|", "/")
    local names = {}
    if UnitName then
        local ok, n, realm = pcall(UnitName, "player")
        if ok then names[#names + 1] = E.Plain(n); names[#names + 1] = E.Plain(realm) end
    end
    if GetRealmName then
        local ok, r = pcall(GetRealmName)
        if ok then names[#names + 1] = E.Plain(r) end
    end
    if GetGuildInfo then
        local ok, g = pcall(GetGuildInfo, "player")
        if ok then names[#names + 1] = E.Plain(g) end
    end
    for _, n in ipairs(names) do
        if type(n) == "string" and #n >= 2 then
            local want, pos = n:lower(), 1
            while true do
                local s = text:lower():find(want, pos, true)
                if not s then break end
                text = text:sub(1, s - 1) .. "(name)" .. text:sub(s + #n)
                pos = s + 6
            end
        end
    end
    text = text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    max = max or DI.MAX_NOTE
    if #text > max then text = text:sub(1, max) end
    return text
end

function DI.CorrectionStore(create)
    if type(AetherGuideDB) ~= "table" then return nil end
    if type(AetherGuideDB.dataCorrections) ~= "table" then
        if not create then return nil end
        AetherGuideDB.dataCorrections = {}
    end
    return AetherGuideDB.dataCorrections
end

-- A note of your own about one entity ("this NPC stands by the well").
function DI:AddCorrection(kind, id, text)
    if type(kind) ~= "string" or id == nil then return nil end
    text = DI.Clean(text)
    if text == "" then return nil end
    local list = DI.CorrectionStore(true)
    if not list then return nil end
    list[#list + 1] = { at = Now(), kind = kind, id = tonumber(id) or tostring(id), text = text }
    while #list > DI.CORRECTIONS_CAP do table.remove(list, 1) end
    return list[#list]
end

-- Your sightings that disagree with the data, or fill a gap in it.
function DI.SightingLines()
    local out = {}
    local t = DS.Sightings(false)
    for _, key in ipairs(SortedKeys(t)) do
        local s = t[key]
        local kind, which, id
        local n = tostring(key):match("^npc:(%d+)$")
        if n then kind, id = "npc", tonumber(n) end
        local qs = tostring(key):match("^qs:(%d+)$")
        if qs then kind, which, id = "quest", "start", tonumber(qs) end
        local qe = tostring(key):match("^qe:(%d+)$")
        if qe then kind, which, id = "quest", "end", tonumber(qe) end
        if kind and type(s) == "table" and s.m and s.x and s.y then
            -- The spot the guide goes by (the most trusted source but you),
            -- and the other sources that agree with what you saw.
            local ref, agree = nil, {}
            local near = function(c) return c.map == s.m and math.abs(c.x - s.x) <= DI.CLUSTER and math.abs(c.y - s.y) <= DI.CLUSTER end
            for _, c in ipairs(DI.Candidates(kind, id, which)) do
                if c.source ~= "seen" then
                    if not ref or c.trust > ref.trust then ref = c end
                    if near(c) and not agree[c.source] then agree[c.source] = true; agree[#agree + 1] = c.source end
                end
            end
            if not (ref and near(ref)) then
                local field = which == "end" and "handin" or (which == "start" and "pickup" or "place")
                local parts = { "AGFIX 1", kind .. " " .. tostring(id), field,
                    "data " .. (ref and (DI.SpotText(ref.map, ref.x, ref.y) .. " (" .. ref.source .. ")") or "none"),
                    "seen " .. DI.SpotText(s.m, s.x, s.y) .. " x" .. tostring(s.n or 1),
                    "profile " .. tostring(s.b or "?") }
                if #agree > 0 then parts[#parts + 1] = "agrees " .. table.concat(agree, ",") end
                if s.npc and kind == "quest" then parts[#parts + 1] = "npc " .. tostring(s.npc) end
                if type(s.name) == "string" then parts[#parts + 1] = DI.Clean(s.name, 60) end
                out[#out + 1] = table.concat(parts, " | ")
            end
        end
    end
    return out
end

-- "Wrong place" step reports (/ag report): the step and where you stood.
function DI.ReportLines()
    local out = {}
    local list = type(AetherGuideDB) == "table" and AetherGuideDB.reports
    for _, e in ipairs(type(list) == "table" and list or {}) do
        if type(e) == "table" and e.reason == "place" then
            local g = e.guide and E:GetGuide(e.guide)
            local s = g and g.steps[tonumber(e.step) or 0]
            local parts = { "AGFIX 1", "step " .. tostring(e.guide) .. " #" .. tostring(e.step), "place",
                "step " .. (s and DI.SpotText(s.zoneMapId, s.x, s.y) or "?"),
                "stood " .. DI.SpotText(e.map, e.x, e.y) }
            if e.questId then parts[#parts + 1] = "quest " .. tostring(e.questId) .. " " .. tostring(e.action or "") end
            if e.note then parts[#parts + 1] = "note " .. DI.Clean(e.note) end
            out[#out + 1] = table.concat(parts, " | ")
        end
    end
    return out
end

function E:CorrectionText()
    local prof = E:DataProfile()
    local lines = { ("AetherGuide data corrections, format 1, version %s, profile %s, interface %s"):format(
        tostring(E.PRODUCT_VERSION or "?"), tostring(prof.id), tostring(prof.interface or "?")) }
    local body = {}
    for _, l in ipairs(DI.SightingLines()) do body[#body + 1] = l end
    for _, l in ipairs(DI.ReportLines()) do body[#body + 1] = l end
    for _, c in ipairs(DI.CorrectionStore(false) or {}) do
        if type(c) == "table" then
            body[#body + 1] = table.concat({ "AGFIX 1", tostring(c.kind) .. " " .. tostring(c.id), "note", "note " .. DI.Clean(c.text) }, " | ")
        end
    end
    for _, l in ipairs(body) do lines[#lines + 1] = l end
    return table.concat(lines, "\n"), #body
end
