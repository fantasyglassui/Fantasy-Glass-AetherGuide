-- AetherGuide/GatheringSupply.lua
-- 8.2 World Progression, phase 08 (Gathering Intelligence 2.0), second
-- part: gathering for your crafting plans. Built on the crafting projects
-- (CraftProjects.lua), materials across your characters
-- (MaterialPlanner.lua), every way to get a material (Workshop.lua), bag
-- space ahead (Logistics) and your gathering notes (GatheringIntel.lua).
--
--   * Scarce materials (8078): /ag resources scarce: what your projects,
--     reservations and crafting orders are still short of once your other
--     characters have mailed their spare, and how many ways you have to get
--     each: none you can use yet, only one, or several. The worst show on the
--     home screen too ("Gathering", order 90).
--   * Bag room for gathering (8079): /ag resources space [node] [count]: how
--     many more nodes fit in your bags, from what each node gave you, the
--     stack sizes and what you already hold.
--   * Supply chain (8080): /ag resources supply (or /ag workshop supply for
--     the window): each crafting project, the raw materials it still needs,
--     the node each comes from, the zones with most of it, and about how
--     many nodes and how long that is at your own rate.
-- Estimates come only from your own gathering; nothing is guessed.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local GI = E.GatheringIntel
if not GI then return end

local GS = {}
E.GatheringSupply = GS

GS.SHOW = 10
GS.HOME = 4             -- scarce materials on the home screen
GS.MAX_GATHERS = 500    -- nodes looked ahead for bag room
GS.FALLBACK_STACK = 20  -- an estimate when the game hasn't said an item's stack

local function Say(text) E:Print(text) end
local function Plain(v) return E.Plain(v) end
local function Zone(map)
    local W = E.World
    return W and W.ZoneName and W.ZoneName(map) or tostring(map)
end
local function Name(id)
    local WS = E.Workshop
    if WS and WS.Name then return WS.Name(id) end
    local PD = E.ProfData
    return PD and PD.ItemName and PD:ItemName(id) or ("#" .. tostring(id))
end

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------
-- Ways a material can come that you don't already hold: a set of kinds.
GS.SOURCE_KINDS = { auction = true, vendor = true, make = true, drop = true, object = true, gather = true }

-- shorts = { { id, short, mailed } }; kindsOf(id) -> { [kind] = true }.
-- Returns { { id, short, left, kinds, n, status } } for what's still short
-- after mail, worst first. status: "none" (no way you can use), "thin"
-- (one way), "ok" (several). Pure.
function GS.Scarcity(shorts, kindsOf)
    local out = {}
    for _, s in ipairs(shorts or {}) do
        local left = (tonumber(s.short) or 0) - (tonumber(s.mailed) or 0)
        if left > 0 then
            local kinds = kindsOf and kindsOf(s.id) or {}
            local n = 0
            for k in pairs(kinds) do if GS.SOURCE_KINDS[k] then n = n + 1 end end
            out[#out + 1] = { id = s.id, short = s.short, left = left, kinds = kinds, n = n,
                status = n == 0 and "none" or (n == 1 and "thin" or "ok") }
        end
    end
    local rank = { none = 1, thin = 2, ok = 3 }
    table.sort(out, function(a, b)
        if a.status ~= b.status then return rank[a.status] < rank[b.status] end
        if a.left ~= b.left then return a.left > b.left end
        return a.id < b.id
    end)
    return out
end

GS.STATUS_TEXT = {
    none = L["no way you can use yet"],
    thin = L["only one way to get it"],
    ok = L["several ways to get it"],
}
GS.KIND_TEXT = {
    auction = L["auction house"], vendor = L["merchant"], make = L["craft"], drop = L["monster drops"],
    object = L["objects"], gather = L["gathering"],
}

-- Slots n more items take (Logistics' rule; a copy for when it isn't loaded). Pure.
function GS.SlotsFor(have, slots, n, stack)
    local LG = E.Logistics
    if LG and LG.SlotsFor then return LG.SlotsFor(have, slots, n, stack) end
    have, slots, n = tonumber(have) or 0, tonumber(slots) or 0, tonumber(n) or 0
    if n <= 0 then return 0, true end
    stack = tonumber(stack)
    if not stack or stack < 1 then return (have > 0 and 0 or 1), false end
    local used = math.max(slots, math.ceil(have / stack))
    return math.max(0, math.ceil((have + n) / stack) - used), true
end

-- How many more gathers fit in `free` slots. items = { { id, per, have,
-- slots, stack } } (per: items of it a gather gives). Returns the count (at
-- most `max`), and whether every stack size was known. Pure.
function GS.Capacity(free, items, max)
    free, max = tonumber(free) or 0, max or GS.MAX_GATHERS
    local sure = true
    for _, it in ipairs(items or {}) do if not tonumber(it.stack) then sure = false end end
    if #(items or {}) == 0 then return nil, false end
    local function Need(n)
        local total = 0
        for _, it in ipairs(items) do
            local stack = tonumber(it.stack) or GS.FALLBACK_STACK
            total = total + GS.SlotsFor(it.have, it.slots, math.ceil(n * (tonumber(it.per) or 0) - 1e-9), stack)
        end
        return total
    end
    local fit = 0
    for n = 1, max do
        if Need(n) > free then break end
        fit = n
    end
    return fit, sure, Need
end

-- Items a gather gives, from notes: { { id, per } }, most first. recs = a
-- list of node notes. Pure.
function GS.LootMix(recs)
    local got, looted = {}, 0
    for _, rec in ipairs(recs or {}) do
        if type(rec) == "table" and (rec.looted or 0) > 0 then
            looted = looted + rec.looted
            for id, n in pairs(rec.loot or {}) do got[id] = (got[id] or 0) + n end
        end
    end
    local out = {}
    if looted == 0 then return out, 0 end
    for id, n in pairs(got) do out[#out + 1] = { id = id, per = n / looted } end
    table.sort(out, function(a, b) if a.per ~= b.per then return a.per > b.per end return a.id < b.id end)
    return out, looted
end

-- The nodes an item comes from: the pack's sources (objects that are
-- nodes), its name ("Copper Ore" from "Copper Vein") and your own loot. Pure.
function GS.NodesFor(id, source, name, nodes, store)
    local set, out = {}, {}
    for _, n in ipairs(nodes or {}) do set[n] = true end
    local function Add(n) if n and not out[n] then out[n] = true; out[#out + 1] = n end end
    for _, o in ipairs(type(source) == "table" and source.objects or {}) do if set[o] then Add(o) end end
    local WS = E.Workshop
    if WS and WS.NodeFor then Add(WS.NodeFor(name, nodes)) end
    for _, m in pairs(store or {}) do
        for node, rec in pairs(type(m) == "table" and m.nodes or {}) do
            if type(rec) == "table" and rec.loot and rec.loot[id] then Add(node) end
        end
    end
    local list = {}
    for _, n in ipairs(out) do list[#list + 1] = n end
    table.sort(list)
    return list
end

-- Nodes and time to gather `left` of an item from `node`: gathers, hours
-- (or nil), confidence. per = items a gather, rate = gathers an hour. Pure.
function GS.Effort(left, per, rate)
    per = tonumber(per)
    if not per or per <= 0 then return nil end
    local gathers = math.ceil(left / per)
    return gathers, rate and rate > 0 and gathers / rate or nil
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function NodeNames()
    local PD = E.ProfData
    local out, seen = {}, {}
    local function Add(n) if not seen[n] then seen[n] = true; out[#out + 1] = n end end
    for _, n in ipairs(PD and PD.data and PD.data.nodes or {}) do Add(n) end
    for n in pairs(PD and PD.data and PD.data.nodeSkill or {}) do Add(n) end
    local RS = E.Resources
    for n in pairs(RS and RS.NodeNames and RS:NodeNames() or {}) do Add(n) end
    return out
end
GS.NodeNames = NodeNames

function GS.Nodes(id)
    local PD = E.ProfData
    local src = PD and PD.data and PD.data.sources and PD.data.sources[id]
    return GS.NodesFor(id, src, Name(id), NodeNames(), GI.Store())
end

-- The ways to get an item: a set of kinds (Workshop's list), with
-- gathering added when you can gather one of its nodes.
function GS.KindsOf(id)
    local out = {}
    local WS = E.Workshop
    if WS and WS.Ways then
        local ok, list = pcall(WS.Ways, id)
        for _, w in ipairs(ok and list or {}) do out[w.kind] = true end
    end
    out.gather = nil
    local mine, skills, kinds = GI.MySkills(), GI.NodeSkills(), (E.Resources and E.Resources:NodeNames()) or {}
    for _, node in ipairs(GS.Nodes(id)) do
        if GI.CanGather(node, mine, skills, kinds) then out.gather = true end
    end
    return out
end

-- What you're short of, after mail from your other characters: { { id, short, mailed } }.
function GS:Shorts()
    local MP, PA, WS = E.MaterialPlanner, E.ProfAlts, E.Workshop
    if not (MP and PA and WS) then return {} end
    pcall(MP.Publish, MP)
    local _, me = PA:Me()
    local chars = type(AetherGuideDB) == "table" and type(AetherGuideDB.profChars) == "table" and AetherGuideDB.profChars or {}
    if not me or not chars[me] then return {} end
    local plan = MP.Coordinate(chars, me, function(key, id) if key == me then return WS.Have(id) end end)
    for _, row in ipairs(plan.chars) do
        if row.key == me then return row.short end
    end
    return {}
end

function GS:Scarce()
    return GS.Scarcity(self:Shorts(), GS.KindsOf)
end

-- Nodes for what your plans are short of (expeditions use them).
function GS:ShortNodes()
    local out, seen = {}, {}
    for _, s in ipairs(self:Shorts()) do
        if (s.short or 0) - (s.mailed or 0) > 0 then
            for _, n in ipairs(GS.Nodes(s.id)) do if not seen[n] then seen[n] = true; out[#out + 1] = n end end
        end
    end
    return out
end

local function KindsText(kinds)
    local parts = {}
    for k in pairs(kinds or {}) do if GS.KIND_TEXT[k] then parts[#parts + 1] = GS.KIND_TEXT[k] end end
    table.sort(parts)
    return table.concat(parts, ", ")
end

function GS.ScarceLine(r)
    local text = ("%s: %s %d, %s"):format(Name(r.id), L["short"], r.left, GS.STATUS_TEXT[r.status])
    if r.n > 0 then text = text .. " (" .. KindsText(r.kinds) .. ")" end
    return text
end

function GS:ShowScarce()
    local list = self:Scarce()
    Say(L["Materials your plans are short of, scarcest first:"])
    if #list == 0 then
        AetherGuide.Out("  " .. L["Nothing short: your projects, reservations and orders are covered (or there are none yet)."])
        return
    end
    for i = 1, math.min(GS.SHOW, #list) do AetherGuide.Out("  " .. GS.ScarceLine(list[i])) end
    AetherGuide.Out("  " .. L["After what your other characters can mail. /ag resources supply shows where to gather them."])
end

-- Best place for a node: the zone where you gathered it fastest, else the
-- zone with most spots near your level. { map, n, per, rate, c, mine }.
function GS.BestPlace(node, id)
    local store = GI.Store()
    local best
    for map, m in pairs(store) do
        local rec = type(m) == "table" and m.nodes and m.nodes[node]
        if rec and (rec.looted or 0) > 0 then
            local per = (rec.loot or {})[id] and rec.loot[id] / rec.looted or nil
            local rate = GI.Rate(m)
            local score = (per or 0) * (rate or 0)
            if per and (not best or score > best.score) then
                best = { map = map, per = per, rate = rate, score = score, mine = true,
                    c = GI.Confidence(rec.looted, GI.AgeDays(rec.last)) }
            end
        end
    end
    local RS = E.Resources
    local W = E.World
    local ranked = RS and RS.Rank and RS.Rank(RS:Rows(), node, W and W.Level and W.Level()) or {}
    if #ranked == 0 and RS and RS.Rank then ranked = RS.Rank(RS:Rows(), node, nil) end
    local zones = {}
    for i = 1, math.min(2, #ranked) do zones[i] = { map = ranked[i].map, n = ranked[i].n } end
    if not best then
        local per = GI.PerGatherOf(store, node, id)
        if per then best = { per = per } end
    end
    return best, zones
end

-- The chain for every open project: { { name, share, mats = { { id, count,
-- nodes = { { node, best, zones } }, way } } } }.
function GS:Chain()
    local CPJ, WS = E.CraftProjects, E.Workshop
    if not (CPJ and CPJ.PlanAll and WS) then return {} end
    local store = CPJ.Store()
    local ok, all = pcall(CPJ.PlanAll, store, WS.Have)
    if not ok then return {} end
    local out = {}
    for _, p in ipairs(store.list or {}) do
        local x = all[p]
        if x then
            local proj = { name = p.name, share = CPJ.Share and CPJ.Share(x.prog) or 0, mats = {} }
            for _, b in ipairs(x.sum.buy or {}) do
                local mat = { id = b.id, count = b.count, nodes = {} }
                for _, node in ipairs(GS.Nodes(b.id)) do
                    local best, zones = GS.BestPlace(node, b.id)
                    mat.nodes[#mat.nodes + 1] = { node = node, best = best, zones = zones }
                end
                if #mat.nodes == 0 then
                    local okW, ways = pcall(WS.Ways, b.id)
                    for _, w in ipairs(okW and ways or {}) do
                        if GS.SOURCE_KINDS[w.kind] then mat.way = w.text; break end
                    end
                end
                proj.mats[#proj.mats + 1] = mat
            end
            out[#out + 1] = proj
        end
    end
    return out
end

local function Minutes(h) return math.max(1, math.floor(h * 60 + 0.5)) end

-- One material's lines: { text, click }.
function GS.MatLines(mat)
    local out = {}
    local head = ("%s ×%d"):format(Name(mat.id), mat.count)
    if #mat.nodes == 0 then
        out[1] = { text = head .. ": " .. (mat.way or L["not gathered; no other way known yet"]) }
        return out
    end
    out[1] = { text = head }
    for _, n in ipairs(mat.nodes) do
        local parts = {}
        for _, z in ipairs(n.zones or {}) do parts[#parts + 1] = (L["%s (%d spots)"]):format(Zone(z.map), z.n) end
        local text = "    " .. (L["from %s"]):format(n.node)
        if #parts > 0 then text = text .. ": " .. table.concat(parts, ", ") end
        local b = n.best
        if b and b.per then
            local gathers, hours = GS.Effort(mat.count, b.per, b.rate)
            if gathers then
                local t = (L["about %d nodes"]):format(gathers)
                if hours then t = t .. ", " .. (L["about %d min"]):format(Minutes(hours)) end
                local word = E:ConfidenceLabel(b.c or GI.Confidence(1, nil))
                text = text .. " · " .. t .. " (" .. word .. ")"
            end
        end
        local map = (n.zones and n.zones[1] and n.zones[1].map) or (b and b.map)
        out[#out + 1] = { text = text, node = n.node, map = map }
    end
    return out
end

function GS:ShowSupply()
    local chain = self:Chain()
    Say(L["Supply chain: your crafting projects, their raw materials and where to gather them:"])
    if #chain == 0 then AetherGuide.Out("  " .. L["No crafting project yet: /ag project new <name>"]); return end
    for _, p in ipairs(chain) do
        AetherGuide.Out(("  %s (%d%%)"):format(p.name, p.share))
        if #p.mats == 0 then AetherGuide.Out("    " .. L["Nothing left to get."]) end
        for _, mat in ipairs(p.mats) do
            for _, line in ipairs(GS.MatLines(mat)) do AetherGuide.Out("    " .. line.text) end
        end
    end
    AetherGuide.Out("  " .. L["Times are from your own gathering (Estimated or Unverified); spots are where nodes can grow."])
end

-- 8079
function GS:ShowSpace(arg)
    local count = tonumber(arg:match("(%d+)%s*$"))
    local nodeText = arg:gsub("%s*%d+%s*$", "")
    local store = GI.Store()
    local recs, title = {}, nil
    local node = nodeText ~= "" and GI.FindNode(nodeText)
    if node then
        for _, m in pairs(store) do
            local rec = type(m) == "table" and m.nodes and m.nodes[node]
            if rec then recs[#recs + 1] = rec end
        end
        title = node
    else
        local map = GI.FindZone("")
        local m = map and store[map]
        for _, rec in pairs(type(m) == "table" and m.nodes or {}) do recs[#recs + 1] = rec end
        title = map and Zone(map) or nil
    end
    local mix = GS.LootMix(recs)
    if #mix == 0 then
        Say(L["No loot noted for that yet: gather a few nodes with \"Learn from my gathering\" on, then ask again."])
        return
    end
    local LG = E.Logistics
    local f = LG and LG.FactsSoon and LG:FactsSoon() or {}
    local free = tonumber(f.free)
    if not free then Say(L["Couldn't read your free bag slots."]); return end
    local items = {}
    for _, it in ipairs(mix) do
        local info = LG and LG.Item and LG.Item(f, it.id) or {}
        local stack = tonumber(info.stack)
        if not stack and GetItemInfo then stack = tonumber(Plain(select(8, GetItemInfo(it.id)))) end
        items[#items + 1] = { id = it.id, per = it.per, have = (f.bags or {})[it.id], slots = (f.bagSlots or {})[it.id], stack = stack }
    end
    local fit, sure, Need = GS.Capacity(free, items)
    Say((L["Bag room for gathering (%s):"]):format(title or L["your gathering"]))
    local word = E:ConfidenceLabel(sure and 0.6 or 0.3)
    AetherGuide.Out("  " .. (L["%d free slots: about %d more nodes before your bags are full (%s)."]):format(free, fit or 0, word))
    if count and Need then
        local need = Need(count)
        AetherGuide.Out("  " .. (L["%d nodes take about %d slots"]):format(count, need) .. (need > free and (", " .. (L["%d more than you have free"]):format(need - free)) or "") .. ".")
    end
    for i = 1, math.min(4, #items) do
        AetherGuide.Out(("  %s: %.1f a node"):format(Name(items[i].id), items[i].per))
    end
    if fit and fit < 20 then AetherGuide.Out("  " .. L["Make room first: /ag inventory spare says what can go."]) end
end

GI:AddWord("scarce", function() GS:ShowScarce() end)
GI:AddWord("scarcity", function() GS:ShowScarce() end)
GI:AddWord("supply", function() GS:ShowSupply() end)
GI:AddWord("space", function(a) GS:ShowSpace(a) end)

---------------------------------------------------------------------------
-- The workshop window and the home screen
---------------------------------------------------------------------------
local WS = E.Workshop
if WS and WS.AddPage and WS.Row then
    local Row = WS.Row
    WS:AddPage("supply", function(_, rows, open)
        Row(rows, L["‹ Profession workshop"], function() open("workshop") end)
        Row(rows, L["Supply chain"])
        local chain = GS:Chain()
        if #chain == 0 then Row(rows, L["No crafting project yet: /ag project new <name>"]) end
        for _, p in ipairs(chain) do
            Row(rows, ("%s (%d%%)"):format(p.name, p.share))
            for _, mat in ipairs(p.mats) do
                for _, line in ipairs(GS.MatLines(mat)) do
                    local click
                    if line.node and line.map then
                        local node, map = line.node, line.map
                        click = function()
                            local route = GI:Make(map, { node })
                            if route then GI:PrintRoute(route, 1) end
                        end
                    end
                    Row(rows, "  " .. line.text, click, click and L["Click: make a gathering route for it there."] or nil)
                end
            end
        end
        Row(rows, L["Scarce materials"])
        for i, r in ipairs(GS:Scarce()) do
            if i > GS.SHOW then break end
            Row(rows, "  " .. GS.ScarceLine(r))
        end
    end)
    if WS.AddCommand then
        WS:AddCommand("supply", function() if not WS:Open("supply") then GS:ShowSupply() end end,
            L["your crafting projects, their raw materials and where to gather them"])
    end
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "gathering", order = 90, head = L["Gathering"], items = function()
        local out = {}
        for _, r in ipairs(GS:Scarce()) do
            if #out >= GS.HOME or r.status == "ok" then break end
            local id = r.id
            local icon = GetItemIcon and Plain(GetItemIcon(id)) or nil
            out[#out + 1] = { text = ("%s %d"):format(Name(id), r.left), icon = icon,
                tip = function() return Name(id), { GS.ScarceLine(r), L["Click: where to gather it."] } end,
                click = function() if not (WS and WS.Open and WS:Open("supply")) then GS:ShowSupply() end end }
        end
        return out
    end })
end
