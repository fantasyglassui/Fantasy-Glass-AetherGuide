-- AetherGuide/FeatGraph.lua
-- 8.2 feat tree (8108). This game has no achievements of its own, so the tree
-- connects AetherGuide's world feats (WorldFeats.lua): each feat comes after
-- the smaller one that counts the same thing, some things count toward others
-- (a zone you explore fully is areas explored too), and each chain says where
-- its progress comes from. If the game ever shows achievements, they stay in
-- the game's own window; nothing here claims to be one.
--   /ag worldfeats tree
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local WF = E.WorldFeats
if not WF then return end

-- Where each fact's progress comes from, grouped for reading.
WF.CHAINS = {
    { group = L["Exploring"], facts = {
        { fact = "areas", label = L["Areas explored"], command = "/ag atlas" },
        { fact = "zonesExplored", label = L["Zones explored fully"], command = "/ag atlas", feeds = "areas" },
        { fact = "continents", label = L["Continents explored fully"], command = "/ag atlas", feeds = "zonesExplored" },
        { fact = "mastered", label = L["Zones mastered"], command = "/ag atlas" } } },
    { group = L["Stories and discoveries"], facts = {
        { fact = "stories", label = L["Story chains"], command = "/ag lore" },
        { fact = "secrets", label = L["World secrets"], command = "/ag discover" },
        { fact = "chests", label = L["Chests"], command = "/ag discover" },
        { fact = "rares", label = L["Rares killed"], command = "/ag discover" } } },
    { group = L["Travel and events"], facts = {
        { fact = "stamps", label = L["Passport stamps"], command = "/ag passport" },
        { fact = "towns", label = L["Towns stamped"], command = "/ag passport", feeds = "stamps" },
        { fact = "events", label = L["World events"], command = "/ag events" } } },
    { group = L["Collections"], facts = {
        { fact = "mounts", label = L["Mounts"], command = "/ag collect mounts" },
        { fact = "pets", label = L["Companion pets"], command = "/ag collect pets" },
        { fact = "looks", label = L["Matching looks"], command = "/ag collect looks" } } },
}

-- The tree: { { group, chains = { { fact, label, command, feeds, feats = { p },
-- next } } } }, each chain's feats smallest first; p.after is the feat before
-- it in its chain. Facts no chain names go in a last group. Pure on progress.
function WF.Graph(progress)
    local byFact = {}
    for _, p in ipairs(progress) do
        local f = p.feat.fact
        byFact[f] = byFact[f] or {}
        table.insert(byFact[f], p)
    end
    local used, out = {}, {}
    local function Chain(def)
        local feats = byFact[def.fact]
        if not feats then return nil end
        used[def.fact] = true
        table.sort(feats, function(a, b) return a.need < b.need end)
        local c = { fact = def.fact, label = def.label, command = def.command, feeds = def.feeds, feats = feats }
        for i, p in ipairs(feats) do
            p.after = feats[i - 1] and feats[i - 1].feat or nil
            if not p.done and not c.next then c.next = p end
        end
        return c
    end
    for _, g in ipairs(WF.CHAINS) do
        local grp = { group = g.group, chains = {} }
        for _, def in ipairs(g.facts) do
            local c = Chain(def)
            if c then grp.chains[#grp.chains + 1] = c end
        end
        if #grp.chains > 0 then out[#out + 1] = grp end
    end
    local rest = { group = L["Other feats"], chains = {} }
    local facts = {}
    for f in pairs(byFact) do if not used[f] then facts[#facts + 1] = f end end
    table.sort(facts)
    for _, f in ipairs(facts) do rest.chains[#rest.chains + 1] = Chain({ fact = f, label = f }) end
    if #rest.chains > 0 then out[#out + 1] = rest end
    return out
end

-- One chain as a line: "Areas explored (/ag atlas): Wanderer done > Pathfinder 120/150 > World walker". Pure.
function WF.ChainLine(c)
    local parts = {}
    for _, p in ipairs(c.feats) do
        local state
        if p.done then state = L["done"]
        elseif p == c.next then state = ("%d/%d"):format(p.have, p.need)
        else state = (L["after %s"]):format(p.after and p.after.name or "?") end
        parts[#parts + 1] = ("%s (%s)"):format(p.feat.name, state)
    end
    local head = c.command and ("%s (%s)"):format(c.label, c.command) or c.label
    return head .. ": " .. table.concat(parts, " > ")
end

local function LabelOf(fact)
    for _, g in ipairs(WF.CHAINS) do
        for _, d in ipairs(g.facts) do if d.fact == fact then return d.label end end
    end
    return fact
end

function WF:ShowGraph()
    local graph = WF.Graph(WF.Progress(self:Facts(), self:Earned()))
    E:Print(L["How the world feats lead to each other (AetherGuide's own feats; this game has no achievements):"])
    for _, g in ipairs(graph) do
        AetherGuide.Out("  " .. g.group)
        for _, c in ipairs(g.chains) do
            AetherGuide.Out("    " .. WF.ChainLine(c))
            if c.feeds then AetherGuide.Out("      " .. (L["also counts toward %s"]):format(LabelOf(c.feeds):lower())) end
        end
    end
end
