-- AetherGuide/QuestGraph.lua
-- Quest dependency graph (7.0, 7011): a map of how quests link, with every
-- branch. Where /ag chain follows one line of quests, this follows all of
-- them: the quests a quest needs first (and theirs, a few steps back), the
-- quests it opens (and theirs, a few steps on), which ones need all of
-- their prerequisites or any one, and which rule each other out.
--
-- The links come from the add-on's own data: the quest reference (quests
-- needed first), the loaded guides' pickups (pre, preNeed and excl, the same
-- data the route uses) and your route's links. Nothing is guessed.
--   /ag chain graph [quest]   the map in the chain window (or in chat)
-- In the chain window: click a quest to centre the map on it, right-click
-- for everything about it (the quest knowledge center, /ag quest).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QG = {}
E.QuestGraph = QG

QG.BACK = 3        -- steps back through prerequisites
QG.FORWARD = 3     -- steps on through the quests it opens
QG.MAX_NODES = 48  -- quests one map holds
QG.ROWS = 9        -- quests one column of the window shows
QG.COL_W = 118
QG.ROW_H = 22

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) and true or false end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end

---------------------------------------------------------------------------
-- Building the graph (pure)
---------------------------------------------------------------------------

local function AddUnique(list, seen, v)
    v = tonumber(v)
    if v and not seen[v] then seen[v] = true; list[#list + 1] = v end
end

-- look = { pre(q) -> { ids }, opens(q) -> { ids }, any(q) -> how many of
-- pre are needed when fewer than all (or nil), excl(q) -> { ids } }.
-- Returns { center, nodes = { { id, depth, needs, anyOf, opens, excl } },
-- byId, edges = { { from, to } }, cut = true when MAX_NODES was reached }.
-- depth: < 0 needed first, 0 the quest, > 0 opened by it. Pure.
function QG.Build(q, look, back, forward, maxNodes)
    q = tonumber(q)
    if not q then return nil end
    back, forward, maxNodes = back or QG.BACK, forward or QG.FORWARD, maxNodes or QG.MAX_NODES
    local byId, order, cut = {}, {}, false
    local function Add(id, depth)
        if byId[id] then return false end
        if #order >= maxNodes then cut = true; return false end
        local n = { id = id, depth = depth }
        byId[id], order[#order + 1] = n, n
        return true
    end
    Add(q, 0)
    local frontier = { q }
    for d = 1, back do
        local nextList = {}
        for _, f in ipairs(frontier) do
            for _, p in ipairs(look.pre(f) or {}) do
                p = tonumber(p)
                if p and Add(p, -d) then nextList[#nextList + 1] = p end
            end
        end
        frontier = nextList
        if #frontier == 0 then break end
    end
    frontier = { q }
    for d = 1, forward do
        local nextList = {}
        for _, f in ipairs(frontier) do
            for _, o in ipairs(look.opens(f) or {}) do
                o = tonumber(o)
                if o and Add(o, d) then nextList[#nextList + 1] = o end
            end
        end
        frontier = nextList
        if #frontier == 0 then break end
    end
    -- Every link between quests on the map, once.
    local edges, seenEdge = {}, {}
    for _, n in ipairs(order) do
        local pre = look.pre(n.id) or {}
        n.needs = #pre
        n.anyOf = look.any and look.any(n.id) or nil
        n.opens = #(look.opens(n.id) or {})
        n.excl = {}
        for _, x in ipairs(look.excl and look.excl(n.id) or {}) do
            x = tonumber(x)
            if x then n.excl[#n.excl + 1] = x end
        end
        for _, p in ipairs(pre) do
            p = tonumber(p)
            local key = tostring(p) .. ">" .. n.id
            if p and byId[p] and not seenEdge[key] then
                seenEdge[key] = true
                edges[#edges + 1] = { from = p, to = n.id }
            end
        end
    end
    table.sort(order, function(a, b)
        if a.depth ~= b.depth then return a.depth < b.depth end
        return a.id < b.id
    end)
    return { center = q, nodes = order, byId = byId, edges = edges, cut = cut }
end

-- The graph in columns, one per depth: { { depth, ids, more } }, at most
-- rows quests a column (the rest counted in more). Pure.
function QG.Columns(graph, rows)
    rows = rows or QG.ROWS
    local cols, byDepth = {}, {}
    for _, n in ipairs(graph and graph.nodes or {}) do
        local c = byDepth[n.depth]
        if not c then
            c = { depth = n.depth, ids = {}, more = 0 }
            byDepth[n.depth] = c
            cols[#cols + 1] = c
        end
        if #c.ids < rows then c.ids[#c.ids + 1] = n.id else c.more = c.more + 1 end
    end
    table.sort(cols, function(a, b) return a.depth < b.depth end)
    return cols
end

-- How a quest's prerequisites work, as words, or nil. Pure.
function QG.NeedText(n)
    if not n or (n.needs or 0) == 0 then return nil end
    if n.anyOf and n.anyOf < n.needs then
        return (L["needs any %d of %d quests first"]):format(n.anyOf, n.needs)
    end
    if n.needs == 1 then return L["needs 1 quest first"] end
    return (L["needs all %d quests first"]):format(n.needs)
end

---------------------------------------------------------------------------
-- The links in the game: the reference, the guides' pickups and the route
---------------------------------------------------------------------------
local pickIndex, pickFrom
-- { pre = { [q] = ids }, any = { [q] = n }, opens = { [q] = ids }, excl =
-- { [q] = ids } } from the loaded guides' pickups. Pure on pickups.
function QG.PickupLinks(pickups)
    local out = { pre = {}, any = {}, opens = {}, excl = {} }
    local seenPre, seenOpen, seenExcl = {}, {}, {}
    for q, steps in pairs(pickups or {}) do
        for _, s in ipairs(steps) do
            if type(s.pre) == "table" then
                out.pre[q] = out.pre[q] or {}
                seenPre[q] = seenPre[q] or {}
                for _, p in ipairs(s.pre) do
                    AddUnique(out.pre[q], seenPre[q], p)
                    p = tonumber(p)
                    if p then
                        out.opens[p] = out.opens[p] or {}
                        seenOpen[p] = seenOpen[p] or {}
                        AddUnique(out.opens[p], seenOpen[p], q)
                    end
                end
                local need = tonumber(s.preNeed)
                if need and need < #s.pre then out.any[q] = need end
            end
            if type(s.excl) == "table" then
                for _, x in ipairs(s.excl) do
                    x = tonumber(x)
                    if x then
                        -- Ruling out goes both ways: taking either closes the other.
                        out.excl[q] = out.excl[q] or {}; seenExcl[q] = seenExcl[q] or {}
                        AddUnique(out.excl[q], seenExcl[q], x)
                        out.excl[x] = out.excl[x] or {}; seenExcl[x] = seenExcl[x] or {}
                        AddUnique(out.excl[x], seenExcl[x], q)
                    end
                end
            end
        end
    end
    for _, t in pairs(out.opens) do table.sort(t) end
    return out
end

function QG:Links()
    local QI = E.QuestIntel
    local pickups = QI and QI.Pickups and QI:Pickups() or {}
    if not pickIndex or pickFrom ~= pickups then pickIndex, pickFrom = QG.PickupLinks(pickups), pickups end
    return pickIndex
end

local function Merge(...)
    local out, seen = {}, {}
    for i = 1, select("#", ...) do
        for _, v in ipairs(select(i, ...) or {}) do AddUnique(out, seen, v) end
    end
    return out
end

-- The look the graph uses in the game.
function QG:Look(guide)
    local QI = E.QuestIntel
    local links = self:Links()
    guide = guide or (E.GetActiveGuide and E:GetActiveGuide())
    return {
        pre = function(q)
            local ref = QI and QI.Ref(q)
            local rNeeds = QI and QI.RouteLinks and select(1, QI.RouteLinks(guide, q)) or {}
            return Merge(ref and ref.pre, links.pre[q], rNeeds)
        end,
        opens = function(q)
            local rOpens = QI and QI.RouteLinks and select(2, QI.RouteLinks(guide, q)) or {}
            return Merge(QI and QI.Opens and QI:Opens(q), links.opens[q], rOpens)
        end,
        any = function(q) return links.any[q] end,
        excl = function(q) return links.excl[q] or {} end,
    }
end

function QG:For(q)
    return QG.Build(q, self:Look())
end

-- 10.1.2: the links if they're built for the guides loaded now, or nil.
-- Building them after a guide loads took long enough, on top of a step
-- change, to stall it ("script ran too long"); the step line asks with this,
-- and a missing index is built in the background, then the tracker redraws.
function QG:LinksIfReady()
    local QI = E.QuestIntel
    local fresh = QI and QI.PickupsIfFresh and QI:PickupsIfFresh()
    if fresh and pickIndex and pickFrom == fresh then return pickIndex end
    if not (E.AddJob and QI and QI.Pickups) then return self:Links() end
    if E.loginQuiet then return nil end
    local stage = 0
    E:AddJob("questLinks", function()
        stage = stage + 1
        if stage == 1 then QI:Pickups(); return false end
        self:Links()
        return true
    end, { owner = "QuestGraph", done = function()
        if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
        if E.RedrawTracker then E.RedrawTracker() end
    end })
    return nil
end

-- Every quest a quest rules out (both ways), for the conflict detector.
function QG:RulesOut(q, onlyIfReady)
    local links = onlyIfReady and self:LinksIfReady() or (not onlyIfReady and self:Links())
    if not links then return nil end
    local own = links.excl[tonumber(q) or 0] or {}
    -- 8.1 (8038): and the ones the quest data documents (QuestJourney.lua).
    local QM = E.QuestMastery
    local doc = QM and QM.Exclusive and QM.Exclusive(q) or {}
    if #doc == 0 then return own end
    return Merge(own, doc)
end

local function State(q)
    if Done(q) then return "done" end
    if OnQuest(q) then return "active" end
    local _, idx = E:GetRouteQuestStep(q, "ACCEPT")
    if idx then return "route", idx end
    return "off"
end
QG.State = State

local STATE_WORD = { done = L["done"], active = L["in your quest log"], off = L["not on your route"] }
local function StateText(q)
    local s, idx = State(q)
    if s == "route" then return (L["step %d"]):format(idx) end
    return STATE_WORD[s]
end

---------------------------------------------------------------------------
-- In chat
---------------------------------------------------------------------------
local function Names(ids, max)
    local out = {}
    for i, q in ipairs(ids) do
        if i > max then out[#out + 1] = (L["%d more"]):format(#ids - max); break end
        out[#out + 1] = Title(q) .. " (" .. StateText(q) .. ")"
    end
    return table.concat(out, ", ")
end

function QG:ChatLines(graph)
    local lines = {}
    local center = graph.byId[graph.center]
    lines[#lines + 1] = (L["Quest map for %s (%s):"]):format(Title(graph.center), StateText(graph.center))
    for _, col in ipairs(QG.Columns(graph, 8)) do
        local label
        if col.depth < 0 then label = (L["%d back"]):format(-col.depth)
        elseif col.depth > 0 then label = (L["%d on"]):format(col.depth) end
        if label then
            local text = Names(col.ids, 8)
            if col.more > 0 then text = text .. ", " .. (L["%d more"]):format(col.more) end
            lines[#lines + 1] = "  " .. label .. ": " .. text
        end
    end
    local need = QG.NeedText(center)
    if need then lines[#lines + 1] = "  " .. (L["%s %s."]):format(Title(graph.center), need) end
    if center and center.opens > 1 then
        lines[#lines + 1] = "  " .. (L["It branches: it opens %d quests."]):format(center.opens)
    end
    if center and #center.excl > 0 then
        lines[#lines + 1] = "  " .. (L["It rules out: %s."]):format(Names(center.excl, 4))
    end
    if #graph.nodes <= 1 then lines[#lines + 1] = "  " .. L["No quest it needs or opens that we know of."] end
    if graph.cut then lines[#lines + 1] = "  " .. L["The map is cut short: there are more quests further out."] end
    return lines
end

---------------------------------------------------------------------------
-- In the chain window (QuestChains.lua's panel)
---------------------------------------------------------------------------
local COLORS = {
    done = { 0.45, 0.85, 0.45 }, active = { 1, 0.82, 0.2 }, route = { 0.75, 0.78, 0.85 }, off = { 0.5, 0.5, 0.56 },
}

local function Holder(panel)
    if panel.graph then return panel.graph end
    local g = CreateFrame("Frame", nil, panel)
    g:SetPoint("TOPLEFT", 8, -30)
    g:SetPoint("BOTTOMRIGHT", -8, 30)
    g.buttons, g.lines = {}, {}
    panel.graph = g
    return g
end

local function NodeButton(g, i)
    local b = g.buttons[i]
    if b then return b end
    b = CreateFrame("Button", nil, g)
    b:SetSize(QG.COL_W - 8, QG.ROW_H - 4)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.text = E.Panels:Text(b)
    b.text:SetPoint("LEFT", 4, 0)
    b.text:SetPoint("RIGHT", -2, 0)
    b.text:SetWordWrap(false)
    b:SetScript("OnClick", function(self, button)
        if not self.quest then return end
        if button == "RightButton" then
            local K = E.QuestKnowledge
            if K and K.Say then K:Say(self.quest) end
        else
            QG:Show(self.quest)
        end
    end)
    b:SetScript("OnEnter", function(self)
        if not (self.quest and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(Title(self.quest))
        GameTooltip:AddLine(StateText(self.quest), 0.8, 0.85, 0.9)
        local lvl = E:QuestLevel(self.quest)
        if lvl then GameTooltip:AddLine((L["level %d"]):format(lvl), 0.8, 0.85, 0.9) end
        local need = QG.NeedText(self.node)
        if need then GameTooltip:AddLine(need, 0.9, 0.9, 0.9) end
        if self.node and self.node.opens > 0 then GameTooltip:AddLine((L["opens %d quests"]):format(self.node.opens), 0.9, 0.9, 0.9) end
        if self.node and #self.node.excl > 0 then GameTooltip:AddLine((L["rules out %d quests"]):format(#self.node.excl), 1, 0.6, 0.4) end
        GameTooltip:AddLine(L["Click: centre the map on it. Right-click: everything about it in chat."], 0.6, 0.9, 0.7, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    g.buttons[i] = b
    return b
end

local function HideChain(panel)
    for _, n in ipairs(panel.nodes or {}) do
        n.dot:Hide(); n.text:Hide()
        if n.link then n.link:Hide() end
    end
end

-- Hides the graph (the chain map is back).
function QG.HideIn(panel)
    local g = panel and panel.graph
    if not g then return end
    for _, b in ipairs(g.buttons) do b:Hide() end
    for _, ln in ipairs(g.lines) do ln:Hide() end
    g:Hide()
end

function QG.Draw(panel, graph)
    HideChain(panel)
    local g = Holder(panel)
    g:Show()
    local cols = QG.Columns(graph)
    local maxRows = 1
    for _, c in ipairs(cols) do maxRows = math.max(maxRows, #c.ids) end
    panel:SetSize(math.max(320, 16 + #cols * QG.COL_W), 70 + maxRows * QG.ROW_H)
    local used, at = 0, {}
    for ci, c in ipairs(cols) do
        for ri, id in ipairs(c.ids) do
            used = used + 1
            local b = NodeButton(g, used)
            b.quest, b.node = id, graph.byId[id]
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", (ci - 1) * QG.COL_W, -(ri - 1) * QG.ROW_H)
            local col = COLORS[State(id)] or COLORS.off
            b.bg:SetColorTexture(col[1], col[2], col[3], id == graph.center and 0.45 or 0.18)
            local name = Title(id)
            if id == graph.center then name = "> " .. name end
            b.text:SetText(name)
            b:Show()
            at[id] = b
        end
    end
    for i = used + 1, #g.buttons do g.buttons[i]:Hide(); g.buttons[i].quest = nil end
    -- Lines between linked quests, where the client can draw them.
    local nl = 0
    if g.CreateLine then
        for _, e in ipairs(graph.edges) do
            local a, b = at[e.from], at[e.to]
            if a and b and nl < 96 then
                nl = nl + 1
                local ln = g.lines[nl]
                if not ln then ln = g:CreateLine(nil, "ARTWORK"); ln:SetThickness(1.5); g.lines[nl] = ln end
                local col = COLORS[State(e.from)] or COLORS.off
                ln:SetColorTexture(col[1], col[2], col[3], 0.7)
                ln:SetStartPoint("RIGHT", a, 0, 0)
                ln:SetEndPoint("LEFT", b, 0, 0)
                ln:Show()
            end
        end
    end
    for i = nl + 1, #g.lines do g.lines[i]:Hide() end
    panel.title:SetText(E:ColorText("accent", (L["Quest map: %s"]):format(Title(graph.center))))
    local foot = (L["%d quests linked"]):format(#graph.nodes)
    if graph.cut then foot = foot .. " " .. L["(more further out)"] end
    panel.foot:SetText(foot)
    panel.mode, panel.quest = "graph", graph.center
    if panel.toggle then panel.toggle:SetText(L["Chain"]) end
    panel:Show()
end

-- Shows the map of a quest: in the chain window when there is one, else in
-- chat. Returns the graph.
function QG:Show(q)
    local graph = self:For(q)
    if not graph then return nil end
    local QC = E.QuestChains
    local panel = QC and QC.EnsurePanel and QC.EnsurePanel()
    if panel and E.Panels then
        QG.Draw(panel, graph)
    else
        for i, line in ipairs(self:ChatLines(graph)) do if i == 1 then Say(line) else AetherGuide.Out(line) end end
    end
    return graph
end

-- /ag chain graph [quest] (QuestChains.lua hands this over).
function QG:Slash(rest)
    rest = tostring(rest or "")
    local chat = rest:match("^%s*chat%s*") ~= nil
    if chat then rest = rest:gsub("^%s*chat%s*", "") end
    local QI = E.QuestIntel
    local q = QI and QI.FindQuest(rest) or (QI and QI.StepQuest())
    if not q then return Say(L["Name a quest: /ag chain graph <quest name or id>."]) end
    local graph = self:For(q)
    if chat or not (E.QuestChains and E.QuestChains.EnsurePanel and E.QuestChains.EnsurePanel()) then
        for i, line in ipairs(self:ChatLines(graph)) do if i == 1 then Say(line) else AetherGuide.Out(line) end end
        return
    end
    self:Show(q)
end
