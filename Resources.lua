-- AetherGuide/Resources.lua
-- 7.0 regional resource intelligence (7027): compare the zones for
-- gathering. Builds on the gathering data the detours use (Gathering.lua:
-- the herb and ore spots of each zone from the guidance data, places a node
-- can grow, not nodes that are up now), the gathering routes of the
-- Professions pack, and your own gathering heat map (GatheringHeat.lua:
-- the nodes you've gathered, account-wide).
--   /ag resources             the best zones near your level for what you
--                             gather (herbs, ore or both)
--   /ag resources herb||ore   the same for one kind
--   /ag resources <node>      the zones with a node (Peacebloom, Iron Deposit...)
--   /ag resources <zone>      a zone's nodes, with your own gathers there
-- Node names can be looked up in universal search (knowledge kind "gathering").
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RS = {}
E.Resources = RS

RS.TOO_HIGH = 5   -- zones whose lowest quest level is this far over yours are left out of the best list
RS.TOO_LOW = 15   -- and zones whose top is this far under yours
RS.SHOW = 8

local function WI() return E.World end

---------------------------------------------------------------------------
-- The data
---------------------------------------------------------------------------
-- { [map] = { [node] = { kind, n } } }, from the guidance data, built once.
function RS:Index()
    if self.index then return self.index end
    local G = E.Guidance
    local d = G and G.Data and G:Data()
    if not (d and d.gather) then return {} end
    local out = {}
    for map, nodes in pairs(d.gather) do
        local t = {}
        for name, rec in pairs(nodes) do
            if type(rec) == "table" and type(rec[2]) == "string" then
                t[name] = { kind = rec[1], n = math.floor(#rec[2] / 4) }
            end
        end
        out[map] = t
    end
    self.index = out
    return out
end

-- Your own gathers per zone: n (GatheringHeat's saved squares).
function RS.MyGathers(map)
    local heat = type(AetherGuideDB) == "table" and AetherGuideDB.gatherHeat
    local n = 0
    for _, cell in pairs(type(heat) == "table" and heat[map] or {}) do n = n + (tonumber(cell.n) or 0) end
    return n
end

-- The gathering routes of the Professions pack in a zone: titles.
function RS.Routes(map)
    local name = WI().ZoneName(map):lower()
    local out = {}
    local function Look(g)
        if g and g.category == "Gathering routes" and type(g.title) == "string" and g.title:lower():sub(1, #name) == name then
            out[#out + 1] = g.title
        end
    end
    for _, g in pairs(E.AdaptiveCatalog or {}) do Look(g) end
    for _, g in pairs(E:GetAllGuides() or {}) do if not (E.AdaptiveCatalog or {})[g.id] then Look(g) end end
    table.sort(out)
    return out
end

-- Rank zones for `want` (a kind "herb"/"ore", a node name, or a set of kinds).
-- rows = { { map, nodes = { [name] = { kind, n } }, low, high } }. Returns
-- { { map, n, top = name, low, high } }, most spots first, zones far from
-- your level left out when `level` is given. Pure.
function RS.Rank(rows, want, level)
    local out = {}
    for _, r in ipairs(rows or {}) do
        local n, top, topN = 0, nil, 0
        for name, rec in pairs(r.nodes or {}) do
            local fits
            if type(want) == "table" then fits = want[rec.kind]
            elseif want == "herb" or want == "ore" or want == "fish" then fits = rec.kind == want
            else fits = name:lower() == tostring(want):lower() end
            if fits then
                n = n + rec.n
                if rec.n > topN or (rec.n == topN and name < (top or name)) then top, topN = name, rec.n end
            end
        end
        local ok = n > 0
        if ok and level and r.low then
            if r.low > level + RS.TOO_HIGH or (r.high or r.low) < level - RS.TOO_LOW then ok = false end
        end
        if ok then out[#out + 1] = { map = r.map, n = n, top = top, low = r.low, high = r.high } end
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end; return a.map < b.map end)
    return out
end

function RS:Rows()
    local ZL = E.ZoneLevels
    local rows = {}
    for map, nodes in pairs(self:Index()) do
        local low, high
        if ZL and ZL.Range then low, high = ZL:Range(map) end
        rows[#rows + 1] = { map = map, nodes = nodes, low = low, high = high }
    end
    return rows
end

-- Every node name: { [name] = kind }.
function RS:NodeNames()
    local out = {}
    for _, nodes in pairs(self:Index()) do
        for name, rec in pairs(nodes) do out[name] = rec.kind end
    end
    return out
end

RS.KIND_LABEL = { herb = L["herb"], ore = L["ore"], fish = L["fishing"] }

-- A line for the encyclopedia's zone card.
function RS:ZoneLine(map)
    local nodes = self:Index()[map]
    if not nodes then return nil end
    local by = {}
    for _, rec in pairs(nodes) do by[rec.kind] = (by[rec.kind] or 0) + rec.n end
    local bits = {}
    for _, k in ipairs({ "herb", "ore" }) do
        if by[k] then bits[#bits + 1] = (L["%d %s spots"]):format(by[k], RS.KIND_LABEL[k]) end
    end
    if #bits == 0 then return nil end
    return (L["Gathering: %s (/ag resources %s)."]):format(table.concat(bits, ", "), WI().ZoneName(map))
end

local function LevelText(r)
    local ZL = E.ZoneLevels
    return r.low and (" (" .. (L["levels %s"]):format(ZL.Text(r.low, r.high)) .. ")") or ""
end

function RS:ShowRanked(want, title, level)
    local list = RS.Rank(self:Rows(), want, level)
    if #list == 0 then E:Print(L["No gathering spots known for that near your level."]); return end
    E:Print(title)
    for i = 1, math.min(RS.SHOW, #list) do
        local r = list[i]
        local extra = {}
        local mine = RS.MyGathers(r.map)
        if mine > 0 then extra[#extra + 1] = (L["you've gathered %d here"]):format(mine) end
        local routes = RS.Routes(r.map)
        if #routes > 0 then extra[#extra + 1] = (L["route: %s"]):format(routes[1]) end
        AetherGuide.Out("  " .. (L["%d. %s%s: %d spots, most %s%s"]):format(i, WI().ZoneName(r.map), LevelText(r), r.n, r.top or "?",
            #extra > 0 and ("; " .. table.concat(extra, "; ")) or ""))
    end
    AetherGuide.Out("  " .. L["Spots are where nodes can grow, from the guidance data, not nodes that are up now."])
end

function RS:ShowZone(map)
    local nodes = self:Index()[map]
    if not nodes then E:Print((L["No gathering spots known in %s."]):format(WI().ZoneName(map))); return end
    local list = {}
    for name, rec in pairs(nodes) do list[#list + 1] = { name = name, kind = rec.kind, n = rec.n } end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end; return a.name < b.name end)
    E:Print((L["Gathering in %s:"]):format(WI().ZoneName(map)))
    for i = 1, math.min(10, #list) do
        AetherGuide.Out(("  %s (%s): %d"):format(list[i].name, RS.KIND_LABEL[list[i].kind] or list[i].kind, list[i].n))
    end
    local mine = RS.MyGathers(map)
    if mine > 0 then AetherGuide.Out("  " .. (L["You've gathered %d nodes here (/ag nodes shows where)."]):format(mine)) end
    for _, t in ipairs(RS.Routes(map)) do AetherGuide.Out("  " .. (L["Gathering route: %s."]):format(t)) end
end

E:RegisterSlash("resources", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(.-)%s*$")
    local level = WI().Level()
    if word == "" then
        local GA = E.Gathering
        local kinds = GA and GA.Kinds and GA:Kinds()
        if not kinds then
            kinds = { herb = true, ore = true }
            E:Print(L["You don't gather yet: herbs and ore both count."])
        end
        return RS:ShowRanked(kinds, L["The best zones near your level to gather in:"], level)
    end
    if word == "herb" or word == "herbs" then return RS:ShowRanked("herb", L["The best zones near your level for herbs:"], level) end
    if word == "ore" or word == "mining" then return RS:ShowRanked("ore", L["The best zones near your level for ore:"], level) end
    local names = RS:NodeNames()
    local best, bs
    for name in pairs(names) do
        local s = WI().Match(name, word)
        if s and (not bs or s > bs or (s == bs and name < best)) then best, bs = name, s end
    end
    if best and bs >= 0.7 then return RS:ShowRanked(best, (L["Where %s grows, most spots first:"]):format(best), nil) end
    local map = E.Discovery and E.Discovery:FindZone(rest)
    if map then return RS:ShowZone(map) end
    if best then return RS:ShowRanked(best, (L["Where %s grows, most spots first:"]):format(best), nil) end
    E:Print(L["No node or zone by that name. Try herb, ore, a node such as Peacebloom, or a zone."])
end, L["regional resource intelligence: compare zones for herbs and ore, by node or by zone"])

E:RegisterKnowledgeProvider("gathering", {
    search = function(query, limit)
        local out = {}
        for name, kind in pairs(RS:NodeNames()) do
            local s = WI().Match(name, query)
            if s then out[#out + 1] = { kind = "gathering", id = name, title = name, score = s,
                detail = RS.KIND_LABEL[kind] or kind, command = "/ag resources " .. name } end
        end
        return out
    end,
    inspect = function(id)
        local list = RS.Rank(RS:Rows(), id, nil)
        local lines = { (L["%s: in %d zones."]):format(id, #list) }
        for i = 1, math.min(5, #list) do lines[#lines + 1] = (L["%s: %d spots"]):format(WI().ZoneName(list[i].map), list[i].n) end
        return lines
    end,
})
