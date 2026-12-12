-- AetherGuide/FieldTools.lua
-- 9.0 work order 21 (gathering and fishing field tools), the shared part.
-- Built on your gathering notes (GatheringIntel.lua), the heat map
-- (GatheringHeat.lua), your fishing sessions (FishingIntel.lua) and the
-- Professions pack's data.
--
--   * Time-dependent resources (N081): a node or fish the data documents as
--     only there at certain times (night, day, an event, a season) is tagged
--     on gathering routes; everything else is an ordinary observation. Packs
--     add RegisterProfessionData{ timedResources = { [name] = { when, from,
--     to, text } } } (from and to: game hours).
--   * Duplicate spots (N086): your heat-map squares close to a documented
--     spot of the same node are the same place and merge into it; two
--     documented spots are never merged. /ag resources dupes [zone].
--   * Field export (N090): /ag resources export [gathering|fishing] [zone]:
--     your gathering notes and fishing sessions as plain lines with map IDs,
--     dates and the client and add-on builds, with no names, realm or chat.
-- Nothing is guessed: no data, no tag.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local FT = {}
E.FieldTools = FT

FT.MERGE = 0.02          -- of the map: an observation this close to a spot is the same spot
FT.EXPORT_MAX = 400      -- lines in one export

local PD = E.ProfData
if PD and PD.data then PD.data.timedResources = PD.data.timedResources or {} end

local function Say(text) E:Print(text) end
local function Plain(v) return E.Plain(v) end

---------------------------------------------------------------------------
-- N081 Time-dependent resources. Pure.
---------------------------------------------------------------------------
FT.WHEN_TEXT = {
    night = L["only at night"], day = L["only by day"], event = L["only during an event"], season = L["only in its season"],
}

-- Is hour h (0-23) in from..to (wrapping past midnight)? Pure.
function FT.InHours(h, from, to)
    h, from, to = tonumber(h), tonumber(from), tonumber(to)
    if not (h and from and to) then return nil end
    if from <= to then return h >= from and h < to end
    return h >= from or h < to
end

-- A resource's time tag: nil for an ordinary one, else { when, text, now }
-- (now: true / false when the data gives hours and the game hour is known).
function FT.TimeTag(name, timed, hour)
    local d = type(timed) == "table" and timed[name]
    if type(d) ~= "table" then return nil end
    local text = type(d.text) == "string" and d.text or FT.WHEN_TEXT[d.when] or L["at certain times only"]
    return { when = d.when, text = text, now = FT.InHours(hour, d.from, d.to) }
end

-- Route nodes split: { tagged = { { name, tag } }, ordinary = { names } }. Pure.
function FT.RouteTags(names, timed, hour)
    local out = { tagged = {}, ordinary = {} }
    for _, n in ipairs(names or {}) do
        local tag = FT.TimeTag(n, timed, hour)
        if tag then out.tagged[#out.tagged + 1] = { name = n, tag = tag } else out.ordinary[#out.ordinary + 1] = n end
    end
    return out
end

function FT.TagText(name, tag)
    local text = (L["%s: documented, %s"]):format(name, tag.text)
    if tag.now == true then text = text .. " " .. L["(it's that time now)"]
    elseif tag.now == false then text = text .. " " .. L["(not now)"] end
    return text
end

local function GameHour()
    if not GetGameTime then return nil end
    local ok, h = pcall(GetGameTime)
    return ok and tonumber(Plain(h)) or nil
end

local function Timed() return PD and PD.data and PD.data.timedResources or {} end
FT.Timed = Timed

---------------------------------------------------------------------------
-- N086 Duplicate spots. Pure.
---------------------------------------------------------------------------
-- points = { { x, y (0-1), name, w, doc } }: doc marks a documented spot.
-- An observation within `radius` of a documented spot of the same node
-- merges into it (its weight added); else into an observation already kept
-- close by (weighted middle); else it stays. Documented spots are never
-- merged with each other. Returns the points and { documented, intoDoc,
-- intoObs, kept }.
function FT.Dedupe(points, radius)
    radius = tonumber(radius) or FT.MERGE
    local r2 = radius * radius
    local out, docs, obs = {}, {}, {}
    local stats = { documented = 0, intoDoc = 0, intoObs = 0, kept = 0 }
    local function Copy(p)
        local c = {}
        for k, v in pairs(p) do c[k] = v end
        c.x, c.y, c.w = tonumber(p.x or p[1]), tonumber(p.y or p[2]), tonumber(p.w) or 1
        c.name = p.name or p[3]
        return c
    end
    local list = {}
    for _, p in ipairs(points or {}) do
        local c = Copy(p)
        if c.x and c.y then
            if c.doc then
                out[#out + 1] = c
                docs[#docs + 1] = c
                stats.documented = stats.documented + 1
            else
                list[#list + 1] = c
            end
        end
    end
    table.sort(list, function(a, b)
        if a.w ~= b.w then return a.w > b.w end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    local function Nearest(set, p)
        local best, bd
        for _, q in ipairs(set) do
            if q.name == p.name then
                local dx, dy = q.x - p.x, q.y - p.y
                local d = dx * dx + dy * dy
                if d <= r2 and (not bd or d < bd) then best, bd = q, d end
            end
        end
        return best
    end
    for _, p in ipairs(list) do
        local d = Nearest(docs, p)
        if d then
            d.w = d.w + p.w
            d.seen = (d.seen or 0) + p.w
            stats.intoDoc = stats.intoDoc + 1
        else
            local o = Nearest(obs, p)
            if o then
                local w = o.w + p.w
                o.x, o.y, o.w = (o.x * o.w + p.x * p.w) / w, (o.y * o.w + p.y * p.w) / w, w
                stats.intoObs = stats.intoObs + 1
            else
                out[#out + 1] = p
                obs[#obs + 1] = p
                stats.kept = stats.kept + 1
            end
        end
    end
    return out, stats
end

-- The audit for a map: every node you gathered there, against the data's
-- spots. Returns { { name, documented, intoDoc, intoObs, kept } }.
function FT:Audit(map)
    local GA, GH = E.Gathering, E.GatheringHeat
    local byName = {}
    local okN, nodes = pcall(function() return GA and GA:Nodes(map) or {} end)
    for _, p in ipairs(okN and nodes or {}) do
        byName[p[3]] = byName[p[3]] or {}
        table.insert(byName[p[3]], { x = p[1], y = p[2], name = p[3], w = 1, doc = true })
    end
    local heat = type(AetherGuideDB) == "table" and type(AetherGuideDB.gatherHeat) == "table" and AetherGuideDB.gatherHeat[map]
    local mineNames = {}
    for key, v in pairs(type(heat) == "table" and heat or {}) do
        local cx, cy = tostring(key):match("^(%d+):(%d+)$")
        for name, c in pairs(type(v) == "table" and v.k or {}) do
            if cx then
                local cell = GH and GH.CELL or 2
                byName[name] = byName[name] or {}
                table.insert(byName[name], { x = (tonumber(cx) + 0.5) * cell / 100, y = (tonumber(cy) + 0.5) * cell / 100, name = name, w = c })
                mineNames[name] = true
            end
        end
    end
    local out = {}
    for name in pairs(mineNames) do
        local _, st = FT.Dedupe(byName[name])
        st.name = name
        out[#out + 1] = st
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

---------------------------------------------------------------------------
-- N090 Field export. Pure.
---------------------------------------------------------------------------
-- Values safe in one line: letters, digits and - _ . : / stay; the rest is %XX.
function FT.Enc(v)
    return (tostring(v):gsub("[^%w%-_%.:/]", function(c) return ("%%%02X"):format(c:byte()) end))
end

local function Stamp(t)
    t = tonumber(t)
    if not t or t <= 0 then return nil end
    return (date or os.date)("!%Y-%m-%dT%H:%MZ", t)
end
FT.Stamp = Stamp

-- opts = { gather = gatherObs, fish = fishing sessions, kinds = { gather,
-- fish } (nil: both), map = only this map, zone = only this zone name,
-- client, addon, sanitize(text) }. Lines: a header, then one "AGF1 ..." line
-- per node note and per session. No names, realm, guild or chat: only map
-- IDs, node and item IDs, counts, times and builds.
function FT.ExportLines(opts)
    opts = opts or {}
    local kinds = opts.kinds or { gather = true, fish = true }
    local clean = opts.sanitize or function(s) return s end
    local out = { ("AetherGuide field observations v1 · AetherGuide %s · client %s"):format(tostring(opts.addon or "?"), tostring(opts.client or "?")) }
    local function Line(parts)
        if #out > FT.EXPORT_MAX then return end
        local t = { "AGF1" }
        for _, kv in ipairs(parts) do
            if kv[2] ~= nil and kv[2] ~= "" then t[#t + 1] = kv[1] .. "=" .. FT.Enc(kv[2]) end
        end
        out[#out + 1] = table.concat(t, " ")
    end
    if kinds.gather then
        local maps = {}
        for map in pairs(opts.gather or {}) do if type(map) == "number" and (not opts.map or map == opts.map) then maps[#maps + 1] = map end end
        table.sort(maps)
        for _, map in ipairs(maps) do
            local m = opts.gather[map]
            local names = {}
            for node in pairs(type(m) == "table" and m.nodes or {}) do names[#names + 1] = node end
            table.sort(names)
            for _, node in ipairs(names) do
                local rec = m.nodes[node]
                if type(rec) == "table" then
                    local loot = {}
                    local ids = {}
                    for id in pairs(rec.loot or {}) do ids[#ids + 1] = id end
                    table.sort(ids)
                    for _, id in ipairs(ids) do loot[#loot + 1] = id .. ":" .. rec.loot[id] end
                    Line({ { "kind", "gather" }, { "map", map }, { "node", clean(node) }, { "n", rec.n }, { "att", rec.att },
                        { "looted", rec.looted }, { "items", rec.items }, { "lo", rec.lo }, { "hi", rec.hi }, { "t", rec.t }, { "tg", rec.tg },
                        { "skill", rec.skill }, { "first", Stamp(rec.first) }, { "last", Stamp(rec.last) }, { "loot", table.concat(loot, ",") } })
                end
            end
        end
    end
    if kinds.fish then
        for _, s in ipairs(opts.fish or {}) do
            if type(s) == "table" and (not opts.map or s.map == opts.map) and (not opts.zone or s.zone == opts.zone) then
                local items, ids = {}, {}
                for id in pairs(s.items or {}) do ids[#ids + 1] = id end
                table.sort(ids)
                for _, id in ipairs(ids) do items[#items + 1] = id .. ":" .. s.items[id] end
                Line({ { "kind", "fish" }, { "map", s.map }, { "zone", clean(s.zone) }, { "catches", s.catches }, { "from", Stamp(s.at) },
                    { "to", Stamp(s.last) }, { "skill0", s.skill0 }, { "skill1", s.skill1 }, { "items", table.concat(items, ",") } })
            end
        end
    end
    if #out > FT.EXPORT_MAX then out[#out + 1] = (L["and more: export one zone at a time"]) end
    return out
end

function FT:ExportText(arg)
    arg = tostring(arg or ""):lower()
    local kinds
    local word, rest = arg:match("^(%S*)%s*(.-)$")
    if word == "gathering" or word == "gather" then kinds, arg = { gather = true }, rest
    elseif word == "fishing" or word == "fish" then kinds, arg = { fish = true }, rest end
    local map, zone
    if arg ~= "" then
        local GI = E.GatheringIntel
        map = GI and GI.FindZone and GI.FindZone(arg) or nil
        local W = E.World
        zone = map and W and W.ZoneName and W.ZoneName(map) or nil
        if not map then return nil, L["No zone by that name."] end
    end
    local GI, FI, GR = E.GatheringIntel, E.FishingIntel, E.GuideReliability
    local fish = {}
    if FI and FI.State then
        local st = FI.State()
        if st.cur then fish[#fish + 1] = st.cur end
        for _, s in ipairs(st.list or {}) do fish[#fish + 1] = s end
    end
    local lines = FT.ExportLines({ gather = GI and GI.Store and GI.Store() or {}, fish = fish, kinds = kinds, map = map,
        zone = zone, client = GR and GR.ClientBuild and GR.ClientBuild() or nil,
        addon = E.BuildId and E:BuildId() or E.PRODUCT_VERSION,
        sanitize = GR and GR.Sanitize and function(s) return GR.Sanitize(s, {}) end or nil })
    return table.concat(lines, "\n"), #lines - 1
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local GI = E.GatheringIntel
if GI then
    -- Route lines get the time tags (our own table's function).
    if GI.PrintRoute then
        local base = GI.PrintRoute
        function GI:PrintRoute(route, i)
            base(self, route, i)
            local tags = FT.RouteTags(route and route.nodes, Timed(), GameHour())
            for _, t in ipairs(tags.tagged) do AetherGuide.Out("  " .. FT.TagText(t.name, t.tag)) end
            if #tags.tagged > 0 and #tags.ordinary > 0 then
                AetherGuide.Out("  " .. (L["Ordinary spots, no documented time: %s."]):format(table.concat(tags.ordinary, ", ")))
            end
        end
    end
    if GI.AddWord then
        GI:AddWord("dupes", function(arg)
            local map = GI.FindZone(arg)
            if not map then Say(L["No zone by that name."]); return end
            local W = E.World
            local zone = W and W.ZoneName and W.ZoneName(map) or tostring(map)
            local list = FT:Audit(map)
            Say((L["Your gathering spots in %s against the data:"]):format(zone))
            if #list == 0 then AetherGuide.Out("  " .. L["Nothing noted yet."]); return end
            for _, r in ipairs(list) do
                AetherGuide.Out("  " .. (L["%s: %d of your spots are documented ones, %d merged together, %d new; %d documented spots kept apart"]):format(
                    r.name, r.intoDoc, r.intoObs, r.kept, r.documented))
            end
        end)
        GI:AddWord("export", function(arg)
            local text, n = FT:ExportText(arg)
            if not text then Say(n); return end
            if n == 0 then Say(L["Nothing to export yet."]); return end
            if E.OpenCopyText then E.OpenCopyText(L["Field observations"], text)
            else for line in text:gmatch("[^\n]+") do AetherGuide.Out(line) end end
            Say((L["%d observations ready to copy. No names, realm or chat are in them."]):format(n))
        end)
    end
end
