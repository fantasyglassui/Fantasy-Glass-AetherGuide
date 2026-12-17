-- AetherGuide/Gathering.lua
-- Gathering detours (4.0). With Herbalism or Mining, herb and ore spots
-- close to the way to your next steps are listed under the step and marked
-- on the world map. Spots come from QuestieDB (AetherGuide_Guidance): they're
-- places a node can grow, not nodes that are up right now.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local GA = {}
Engine.Gathering = GA

GA.DETOUR = 50     -- yards off the way that still count
GA.AHEAD = 3       -- steps ahead to look along
GA.FIND_HERBS, GA.FIND_MINERALS = 2383, 2580 -- spells: you have the profession

-- 9.0 (N088): how many extra yards you'll walk for optional stops on the way.
GA.BUDGETS = {
    { value = 0, label = L["none"] }, { value = 100, label = "100" }, { value = 200, label = "200" },
    { value = 400, label = "400" }, { value = 800, label = "800" },
}
Engine:RegisterSetting({
    key = "gatheringDetourBudget", section = "professions", default = 0, min = 0, max = 800, choices = GA.BUDGETS,
    label = L["Extra yards for gathering stops"],
    tooltip = L["How far out of your way you'll go, in all, for herb and ore spots on the way to your next steps. 0 keeps spots right beside the way only. Spots your crafting plans are short of come first."],
    onChange = function() G:RefreshMap() end,
})

Engine:RegisterSetting({
    key = "gatheringDetours", section = "professions", default = true,
    label = "Herbs and ore on your way",
    tooltip = "With Herbalism or Mining, list herb and ore spots close to the way to your next steps, and mark them on the world map. They're places nodes grow, not nodes that are up now.",
    onChange = function() G:RefreshMap() end,
})

local function Knows(spell)
    if IsPlayerSpell and IsPlayerSpell(spell) then return true end
    return IsSpellKnown and IsSpellKnown(spell) or false
end

-- Which kinds you gather: { herb = true, ore = true } or nil.
function GA:Kinds()
    local k = {}
    if Knows(self.FIND_HERBS) then k.herb = true end
    if Knows(self.FIND_MINERALS) then k.ore = true end
    if next(k) then return k end
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local V = {}
for i = 1, #B64 do V[B64:byte(i)] = i - 1 end
-- Packed points (4 characters each) to { {x, y}, ... } in 0-1. Pure.
function GA.Unpack(s)
    local out = {}
    for i = 1, #s - 3, 4 do
        local a = V[s:byte(i)] * 64 + V[s:byte(i + 1)]
        local b = V[s:byte(i + 2)] * 64 + V[s:byte(i + 3)]
        out[#out + 1] = { (a + 0.5) / 4096, (b + 0.5) / 4096 }
    end
    return out
end

local nodes = {} -- map -> { {x, y, name, kind}, ... }
function GA:Nodes(map)
    if nodes[map] then return nodes[map] end
    local d = G:Data()
    if not d then return {} end
    local list = {}
    for name, rec in pairs(d.gather and d.gather[map] or {}) do
        for _, p in ipairs(GA.Unpack(rec[2])) do list[#list + 1] = { p[1], p[2], name, rec[1] } end
    end
    nodes[map] = list
    return list
end

-- Yards from point p to the segment a-b, all in 0-1 on a map w by h yards. Pure.
function GA.ToSegment(p, a, b, w, h)
    local px, py, ax, ay, bx, by = p[1] * w, p[2] * h, a[1] * w, a[2] * h, b[1] * w, b[2] * h
    local dx, dy = bx - ax, by - ay
    local len = dx * dx + dy * dy
    local t = len > 0 and math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / len)) or 0
    local cx, cy = ax + t * dx, ay + t * dy
    return math.sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
end

-- The way ahead on your map: { {x, y}, ... } from you through the next steps.
function GA:Way(map, px, py)
    local way = { { px, py } }
    local step, idx, guide = Engine:GetActiveStep()
    if not guide then return way end
    local i, n = idx or 1, 0
    while guide.steps[i] and n < self.AHEAD do
        local s = (i == idx) and step or guide.steps[i]
        if Engine:IsStepApplicable(s) and not Engine:IsStepSkipped(guide.id, i) then
            local m, x, y = Engine:GetStepPoint(s)
            if m ~= map then break end
            way[#way + 1] = { x, y }
            n = n + 1
        end
        i = i + 1
    end
    return way
end

-- 9.0 (N088): optional stops within an extra-travel budget. nodes = { {x,
-- y, name, kind} } (0-1), way = { {x, y} }, w, h: the map in yards; budget:
-- extra yards in all; wanted = { [name] = true } for nodes your plans want
-- (they come first). A stop's cost is the walk to it and back onto the
-- way: going a-p-b instead of a-b, on the best leg. Stops are taken
-- cheapest first (wanted ones before the rest) until the budget is spent.
-- Returns { { x, y, name, kind, extra, wanted } } and how many were left out. Pure.
function GA.Budget(nodes, way, w, h, budget, wanted)
    budget = tonumber(budget) or 0
    if budget <= 0 or #(way or {}) < 2 then return {}, 0 end
    local function D(a, b) return math.sqrt(((a[1] - b[1]) * w) ^ 2 + ((a[2] - b[2]) * h) ^ 2) end
    local cands = {}
    for _, n in ipairs(nodes or {}) do
        local best
        for i = 2, #way do
            local a, b = way[i - 1], way[i]
            local extra = D(a, n) + D(n, b) - D(a, b)
            if not best or extra < best then best = extra end
        end
        if best <= budget then
            cands[#cands + 1] = { x = n[1], y = n[2], name = n[3], kind = n[4], extra = best, wanted = wanted and wanted[n[3]] or nil }
        end
    end
    table.sort(cands, function(a, b)
        if (a.wanted == true) ~= (b.wanted == true) then return a.wanted == true end
        if a.extra ~= b.extra then return a.extra < b.extra end
        if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
        return a.x < b.x
    end)
    local out, spent, left = {}, 0, 0
    for _, c in ipairs(cands) do
        if spent + c.extra <= budget then out[#out + 1] = c; spent = spent + c.extra else left = left + 1 end
    end
    return out, left, spent
end

local function Wanted()
    local S = Engine.GatheringSupply
    if not (S and S.ShortNodes) then return nil end
    local ok, list = pcall(S.ShortNodes, S)
    if not ok or type(list) ~= "table" then return nil end
    local out = {}
    for _, n in ipairs(list) do out[n] = true end
    return out
end

-- Spots close to the way. Returns a list of { x, y, name, kind, yards }, nearest to you first.
function GA:Along(map, way, kinds)
    local w, h = G.MapYards(map)
    if not w or #way < 2 then return {} end
    local budget = tonumber(Engine:GetSetting("gatheringDetourBudget")) or 0
    if budget > 0 then
        local mine = {}
        for _, n in ipairs(self:Nodes(map)) do if kinds[n[4]] then mine[#mine + 1] = n end end
        local list = GA.Budget(mine, way, w, h, budget, Wanted())
        for _, n in ipairs(list) do n.yards = math.sqrt(((n.x - way[1][1]) * w) ^ 2 + ((n.y - way[1][2]) * h) ^ 2) end
        table.sort(list, function(a, b) return a.yards < b.yards end)
        return list
    end
    local out = {}
    for _, n in ipairs(self:Nodes(map)) do
        if kinds[n[4]] then
            local best
            for i = 2, #way do
                local d = GA.ToSegment(n, way[i - 1], way[i], w, h)
                if not best or d < best then best = d end
            end
            if best <= self.DETOUR then
                local fromMe = math.sqrt(((n[1] - way[1][1]) * w) ^ 2 + ((n[2] - way[1][2]) * h) ^ 2)
                out[#out + 1] = { x = n[1], y = n[2], name = n[3], kind = n[4], yards = fromMe }
            end
        end
    end
    table.sort(out, function(a, b) return a.yards < b.yards end)
    return out
end

local cache = {}
function GA:Current()
    if not Engine:GetSetting("gatheringDetours") then return nil end
    local kinds = self:Kinds()
    if not kinds then return nil end
    local map, px, py = G.MyMapPoint()
    if not map then return nil end
    local step = Engine:GetActiveStep()
    local key = ("%s:%d:%d:%d:%s"):format(tostring(step), map, math.floor(px * 200), math.floor(py * 200),
        tostring(Engine:GetSetting("gatheringDetourBudget")))
    if cache.key == key then return cache.list, map end
    local list = self:Along(map, self:Way(map, px, py), kinds)
    cache.key, cache.list = key, list
    return list, map
end

Engine:RegisterNoteLine("gatheringDetours", function()
    local list = GA:Current()
    if not list or #list == 0 then return nil end
    local counts, order = {}, {}
    for _, n in ipairs(list) do
        if not counts[n.name] then order[#order + 1] = n.name; counts[n.name] = 0 end
        counts[n.name] = counts[n.name] + 1
    end
    local parts = {}
    for i, name in ipairs(order) do
        if i > 4 then break end
        parts[#parts + 1] = counts[name] > 1 and ("%s ×%d"):format(name, counts[name]) or name
    end
    local first = list[1]
    return L["Gathering on your way: %s. Closest: %s at %.1f, %.1f."]:format(table.concat(parts, ", "), first.name, first.x * 100, first.y * 100)
end, 40)

G:RegisterMapLayer("gathering", function(mapId)
    local list, map = GA:Current()
    if not list or map ~= mapId then return nil end
    local out = {}
    for i, n in ipairs(list) do
        if i > 60 then break end
        local herb = n.kind == "herb"
        out[#out + 1] = { x = n.x, y = n.y, size = 7, r = herb and 0.3 or 0.95, g = herb and 0.95 or 0.75, b = herb and 0.35 or 0.2,
                          tip = n.name .. "\n" .. L["A spot where it can grow, not one that's up now."] }
    end
    return out
end)
