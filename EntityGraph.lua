-- AetherGuide/EntityGraph.lua
-- 8.2 phase 14 (8133): the knowledge graph. A picture of how one quest, NPC,
-- item, object, recipe or zone links to the rest of the game: who gives the
-- quest and takes it back, the items it needs and rewards, what an NPC drops
-- or sells, which recipe makes an item. It's drawn from the shared links
-- (E:EntityLinks, the add-on's own data); nothing is guessed. The thing you
-- asked about sits in the middle, what links to it around it, and what links
-- to those further out.
--   /ag know graph                   the quest of the step you're on
--   /ag know graph target            your target (or what's under the mouse)
--   /ag know graph <kind> <id>       quest 783, npc 197, item 1180, zone 1429 ...
-- In the window: click something to put it in the middle, right-click for
-- everything known about it, Back for the one before.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local KG = {}
E.EntityGraph = KG

KG.DEPTH = 2        -- rings around the middle
KG.MAX_NODES = 30   -- things one picture holds
KG.MAX_CHILDREN = 8 -- links shown for each thing
KG.HISTORY = 10     -- Back remembers this many
KG.NODE_W, KG.NODE_H = 118, 18
KG.KINDS = { quest = true, npc = true, item = true, object = true, recipe = true, spell = true, zone = true, place = true }
KG.COLORS = {
    quest = { 1, 0.82, 0.2 }, npc = { 0.45, 0.8, 1 }, item = { 0.65, 0.9, 0.45 }, object = { 0.85, 0.65, 0.4 },
    recipe = { 0.85, 0.55, 0.95 }, spell = { 0.85, 0.55, 0.95 }, zone = { 0.6, 0.65, 0.75 }, place = { 0.6, 0.65, 0.75 },
}

local function Key(kind, id) return tostring(kind) .. ":" .. tostring(id) end
local function Say(text) E:Print(text) end

---------------------------------------------------------------------------
-- Building the graph (pure: links(kind, id) gives the links)
---------------------------------------------------------------------------
-- Returns { center = key, nodes = { { key, kind, id, depth, parent, rel } },
-- byKey, edges = { { from, to, rel } }, cut = true when something was left
-- out }.
function KG.Build(kind, id, links, depth, maxNodes, maxChildren)
    links = links or function(k, i) return E:EntityLinks(k, i) end
    depth, maxNodes, maxChildren = depth or KG.DEPTH, maxNodes or KG.MAX_NODES, maxChildren or KG.MAX_CHILDREN
    local g = { nodes = {}, byKey = {}, edges = {}, cut = false }
    local function Add(k, i, d, parent, rel)
        local key = Key(k, i)
        if g.byKey[key] then return g.byKey[key], false end
        if #g.nodes >= maxNodes then g.cut = true; return nil end
        local n = { key = key, kind = k, id = i, depth = d, parent = parent, rel = rel }
        g.nodes[#g.nodes + 1] = n
        g.byKey[key] = n
        return n, true
    end
    local root = Add(kind, id, 0)
    g.center = root.key
    local queue, head, seenEdge = { root }, 1, {}
    while queue[head] do
        local n = queue[head]
        head = head + 1
        if n.depth < depth then
            local ok, list = pcall(links, n.kind, n.id)
            local shown = 0
            for _, l in ipairs(ok and type(list) == "table" and list or {}) do
                if type(l) == "table" and l.kind and l.id ~= nil then
                    if shown >= maxChildren then g.cut = true; break end
                    local child, new = Add(l.kind, l.id, n.depth + 1, n.key, l.rel)
                    if child then
                        local ek = n.key < child.key and (n.key .. "|" .. child.key) or (child.key .. "|" .. n.key)
                        if not seenEdge[ek] and child ~= n then
                            seenEdge[ek] = true
                            g.edges[#g.edges + 1] = { from = n.key, to = child.key, rel = l.rel }
                            shown = shown + 1
                        end
                        if new then queue[#queue + 1] = child end
                    end
                end
            end
        end
    end
    return g
end

-- Where each thing goes in a w x h picture: the middle one in the centre,
-- the first ring evenly round it, each further one near the thing it hangs
-- from. Sets n.x, n.y (centre of the node, from the top left). Pure.
function KG.Layout(g, w, h, nodeW, nodeH)
    nodeW, nodeH = nodeW or KG.NODE_W, nodeH or KG.NODE_H
    local cx, cy = w / 2, h / 2
    local maxDepth = 0
    for _, n in ipairs(g.nodes) do if n.depth > maxDepth then maxDepth = n.depth end end
    local rx, ry = math.max(0, w / 2 - nodeW / 2 - 6), math.max(0, h / 2 - nodeH / 2 - 6)
    local byParent, ring1 = {}, {}
    for _, n in ipairs(g.nodes) do
        if n.depth == 1 then ring1[#ring1 + 1] = n end
        if n.depth >= 2 and n.parent then
            byParent[n.parent] = byParent[n.parent] or {}
            table.insert(byParent[n.parent], n)
        end
    end
    local root = g.byKey[g.center]
    root.x, root.y, root.angle = cx, cy, -math.pi / 2
    local function Place(n, angle, d)
        local f = maxDepth > 0 and d / maxDepth or 0
        n.angle = angle
        n.x = cx + math.cos(angle) * rx * f
        n.y = cy + math.sin(angle) * ry * f
    end
    local count = #ring1
    for i, n in ipairs(ring1) do Place(n, -math.pi / 2 + (i - 1) * 2 * math.pi / math.max(1, count), 1) end
    local spread = 2 * math.pi / math.max(1, count) * 0.8
    -- Further rings, in order, each around the thing it hangs from.
    for d = 2, maxDepth do
        for _, p in ipairs(g.nodes) do
            local kids = p.depth == d - 1 and byParent[p.key]
            if kids then
                local m = #kids
                for j, n in ipairs(kids) do
                    local a = p.angle + (m > 1 and (-spread / 2 + spread * (j - 1) / (m - 1)) or 0)
                    Place(n, a, d)
                end
            end
        end
    end
    return g
end

-- The relation's word ("Quest giver", "Drops").
function KG.RelWord(rel)
    local DV = E.DataIntelView
    local w = DV and DV.REL and DV.REL[rel]
    return w and L[w] or (rel and tostring(rel) or "")
end

function KG.KindWord(kind)
    local DV = E.DataIntelView
    return DV and DV.KindWord and DV.KindWord(kind) or tostring(kind)
end

-- The graph as chat lines, grouped by ring.
function KG.Lines(g)
    local out = {}
    local root = g.byKey[g.center]
    out[1] = (L["%s %s and what links to it:"]):format(KG.KindWord(root.kind), E:EntityName(root.kind, root.id))
    for _, n in ipairs(g.nodes) do
        if n.depth > 0 then
            local parent = g.byKey[n.parent]
            out[#out + 1] = string.rep("  ", n.depth) .. KG.RelWord(n.rel) .. ": " .. KG.KindWord(n.kind) .. " " .. E:EntityName(n.kind, n.id) ..
                (n.depth > 1 and parent and ("  (" .. E:EntityName(parent.kind, parent.id) .. ")") or "")
        end
    end
    if #g.nodes <= 1 then out[#out + 1] = "  " .. L["Nothing linked to it in the data."] end
    if g.cut then out[#out + 1] = "  " .. L["There's more further out than one picture holds."] end
    return out
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
KG.history = {}

local function Window()
    if KG.win then return KG.win end
    local P = E.Panels
    if not (P and P.Create and CreateFrame and UIParent) then return nil end
    local f = P:Create({ name = "AetherGuideEntityGraph", key = "entityGraph", title = L["Knowledge graph"], width = 600, height = 440 })
    f.canvas = CreateFrame("Frame", nil, f)
    f.canvas:SetPoint("TOPLEFT", 8, -30)
    f.canvas:SetPoint("BOTTOMRIGHT", -8, 30)
    f.nodes, f.lines = {}, {}
    f.foot = P:Text(f)
    f.foot:SetPoint("BOTTOMLEFT", 10, 10)
    f.foot:SetPoint("RIGHT", -150, 0)
    f.foot:SetWordWrap(false)
    if E.CreateGlassButton then
        f.back = E.CreateGlassButton(f, 60, 20, L["Back"])
        f.back:SetPoint("BOTTOMRIGHT", -76, 6)
        f.back:SetScript("OnClick", function() KG:Back() end)
        f.target = E.CreateGlassButton(f, 60, 20, L["Target"])
        f.target:SetPoint("BOTTOMRIGHT", -10, 6)
        f.target:SetScript("OnClick", function() KG:Command("target") end)
    end
    KG.win = f
    return f
end

local function NodeButton(f, i)
    if f.nodes[i] then return f.nodes[i] end
    local b = CreateFrame("Button", nil, f.canvas)
    b:SetSize(KG.NODE_W, KG.NODE_H)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetFrameLevel(f.canvas:GetFrameLevel() + 2)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.text = E.Panels:Text(b)
    b.text:SetPoint("LEFT", 4, 0)
    b.text:SetPoint("RIGHT", -3, 0)
    b.text:SetWordWrap(false)
    b:SetScript("OnClick", function(self, button)
        local n = self.node
        if not n then return end
        if button == "RightButton" then KG:Tell(n.kind, n.id) else KG:Show(n.kind, n.id) end
    end)
    b:SetScript("OnEnter", function(self)
        local n = self.node
        if not (n and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(E:EntityName(n.kind, n.id), 1, 1, 1, 1, true)
        GameTooltip:AddLine(KG.KindWord(n.kind) .. " " .. tostring(n.id), 0.8, 0.85, 0.9)
        if n.rel then GameTooltip:AddLine(KG.RelWord(n.rel), 0.8, 0.85, 0.9) end
        local r = E:Entity(n.kind, n.id)
        if r and r.confidence then GameTooltip:AddLine((L["How sure: %s"]):format(E:ConfidenceLabel(r.confidence)), 0.8, 0.85, 0.9) end
        GameTooltip:AddLine(L["Click: put it in the middle. Right-click: everything known about it."], 0.6, 0.9, 0.7, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.nodes[i] = b
    return b
end

function KG.Draw(f, g)
    local w = (f.canvas.GetWidth and f.canvas:GetWidth()) or 584
    local h = (f.canvas.GetHeight and f.canvas:GetHeight()) or 380
    if not w or w <= 0 then w = 584 end
    if not h or h <= 0 then h = 380 end
    KG.Layout(g, w, h)
    local at = {}
    for i, n in ipairs(g.nodes) do
        local b = NodeButton(f, i)
        b.node = n
        b:ClearAllPoints()
        b:SetPoint("CENTER", f.canvas, "TOPLEFT", n.x, -n.y)
        local c = KG.COLORS[n.kind] or KG.COLORS.zone
        b.bg:SetColorTexture(c[1], c[2], c[3], n.depth == 0 and 0.5 or (n.depth == 1 and 0.28 or 0.16))
        local name = E:EntityName(n.kind, n.id)
        b.text:SetText(n.depth == 0 and ("> " .. name) or name)
        b:Show()
        at[n.key] = b
    end
    for i = #g.nodes + 1, #f.nodes do f.nodes[i]:Hide(); f.nodes[i].node = nil end
    local nl = 0
    if f.canvas.CreateLine then
        for _, e in ipairs(g.edges) do
            local a, b = at[e.from], at[e.to]
            if a and b then
                nl = nl + 1
                local ln = f.lines[nl]
                if not ln then ln = f.canvas:CreateLine(nil, "ARTWORK"); ln:SetThickness(1.5); f.lines[nl] = ln end
                local c = KG.COLORS[g.byKey[e.to].kind] or KG.COLORS.zone
                ln:SetColorTexture(c[1], c[2], c[3], 0.55)
                ln:SetStartPoint("CENTER", a, 0, 0)
                ln:SetEndPoint("CENTER", b, 0, 0)
                ln:Show()
            end
        end
    end
    for i = nl + 1, #f.lines do f.lines[i]:Hide() end
    local root = g.byKey[g.center]
    f.title:SetText(E:ColorText("accent", (L["Knowledge graph: %s"]):format(E:EntityName(root.kind, root.id))))
    local foot = (L["%d things linked"]):format(#g.nodes - 1)
    if g.cut then foot = foot .. " " .. L["(more further out)"] end
    f.foot:SetText(foot)
    if f.back then f.back:SetEnabled(#KG.history > 1) end
    f:Show()
end

-- Everything known about one thing, in chat (the reference data screen's
-- links, with how sure).
function KG:Tell(kind, id)
    local DV = E.DataIntelView
    local lines = DV and DV.LinkLines and DV.LinkLines(kind, id) or KG.Lines(KG.Build(kind, id, nil, 1))
    for i, l in ipairs(lines) do if i == 1 then Say(l) else AetherGuide.Out("  " .. l) end end
end

-- Shows the graph of one thing (in the window, or in chat). Returns it.
function KG:Show(kind, id, noHistory)
    kind = tostring(kind or ""):lower()
    if not KG.KINDS[kind] or id == nil then return nil end
    id = tonumber(id) or id
    local g = KG.Build(kind, id)
    if not noHistory then
        local top = KG.history[#KG.history]
        if not (top and top.kind == kind and top.id == id) then
            KG.history[#KG.history + 1] = { kind = kind, id = id }
            while #KG.history > KG.HISTORY do table.remove(KG.history, 1) end
        end
    end
    local f = Window()
    if f then KG.Draw(f, g)
    else for i, l in ipairs(KG.Lines(g)) do if i == 1 then Say(l) else AetherGuide.Out(l) end end end
    return g
end

function KG:Back()
    if #KG.history < 2 then return nil end
    table.remove(KG.history)
    local top = KG.history[#KG.history]
    return self:Show(top.kind, top.id, true)
end

---------------------------------------------------------------------------
-- What to show: the step's quest, your target, or what you typed
---------------------------------------------------------------------------
-- The NPC id of a unit (target, mouseover), or nil.
function KG.UnitNpc(unit)
    if not UnitGUID then return nil end
    local G = E.Guidance
    local guid = E.Plain(UnitGUID(unit))
    if G and G.NpcId then return G.NpcId(guid) end
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    return (kind == "Creature" or kind == "Vehicle") and tonumber(id) or nil
end

function KG.StepThing()
    local step = E.GetActiveStep and E:GetActiveStep()
    if not step then return nil end
    if tonumber(step.questId) and tonumber(step.questId) > 0 then return "quest", tonumber(step.questId) end
    if tonumber(step.npc) then return "npc", tonumber(step.npc) end
    if tonumber(step.item) then return "item", tonumber(step.item) end
    if tonumber(step.zoneMapId) then return "zone", tonumber(step.zoneMapId) end
end

function KG:Command(rest)
    local raw = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local low = raw:lower()
    if low == "" then
        local kind, id = KG.StepThing()
        if not kind then Say(L["Pick a guide first, or type /ag know graph quest <id>."]); return end
        return self:Show(kind, id)
    end
    if low == "target" or low == "mouse" or low == "it" then
        local id = KG.UnitNpc("mouseover") or KG.UnitNpc("target")
        if not id then Say(L["Target an NPC, or point at one, then try again."]); return end
        return self:Show("npc", id)
    end
    local DV = E.DataIntelView
    local kind, id = nil, nil
    if DV and DV.ParseEntity then kind, id = DV.ParseEntity(raw) end
    if not kind then
        local lk, lid = raw:match("|H(%a+):(%d+)")
        if lk == "quest" or lk == "item" then kind, id = lk, tonumber(lid) end
    end
    if not kind then
        -- A name: the first quest, NPC or item the Knowledge Center knows by it.
        for _, r in ipairs(E:KnowledgeSearch(raw, 10, { quest = true, npc = true, item = true })) do
            if KG.KINDS[r.kind] and tonumber(r.id) then kind, id = r.kind, tonumber(r.id); break end
        end
    end
    if not kind then Say(L["Type /ag know graph quest 783, npc 197, item 1180 or zone 1429, or a quest's name."]); return end
    return self:Show(kind, id)
end

-- /ag know graph ...
do
    local KC = E.KnowledgeCenter
    if KC and KC.Command and not KC.graphWrapped then
        KC.graphWrapped = true
        local cmd0 = KC.Command
        function KC:Command(rest)
            local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
            if (word or ""):lower() == "graph" then return KG:Command(more) end
            return cmd0(self, rest)
        end
    end
    if KC and KC.TOOLS then
        table.insert(KC.TOOLS, math.max(1, #KC.TOOLS), { id = "graph", title = "Knowledge graph",
            detail = "A picture of how a quest, NPC or item links to the rest of the game.",
            command = "/ag know graph", words = "links relations map entity web" })
    end
end
