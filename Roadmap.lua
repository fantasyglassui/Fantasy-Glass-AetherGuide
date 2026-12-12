-- AetherGuide/Roadmap.lua
-- 8.2 phase 14 (8139): your road ahead. One picture that joins what you're
-- doing now to what comes later: the step you're on, the guide you're in and
-- the guides your route goes on to, and beside them each of your goals
-- (/ag goals) with its milestones. A level milestone is joined to the guide
-- you'll be in when you reach it, so you can see which part of the route
-- carries you there.
--   /ag goals roadmap        the picture (chat when there's no window)
--   /ag goals roadmap chat   the same in chat
-- Everything comes from your guides, your goals and their milestones
-- (AdventurePlanning.lua); nothing is guessed.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RM = {}
E.Roadmap = RM

RM.MAX_GUIDES = 6   -- guides along the route lane
RM.MAX_GOALS = 4    -- goal lanes
RM.MAX_NODES = 6    -- stops on one lane
RM.LABEL_W = 110
RM.LANE_H = 46
RM.NODE_H = 30
RM.COLORS = { done = { 0.45, 0.85, 0.45 }, now = { 1, 0.82, 0.2 }, next = { 0.4, 0.8, 1 }, later = { 0.55, 0.58, 0.66 },
    goal = { 0.85, 0.55, 0.95 } }

local function Say(text) E:Print(text) end

---------------------------------------------------------------------------
-- Building it (pure)
---------------------------------------------------------------------------
-- f = { level, step = { text }, guide = { title, left (steps) }, chain = {
-- { title, minLevel, maxLevel } } (the guides after this one), goals = { {
-- name, kind, share, milestones = { { at, text } }, now } } }.
-- Returns { lanes = { { id, label, nodes = { { text, state, at, lo, hi } } } },
-- links = { { fromLane, fromNode, toLane, toNode } } }.
function RM.Build(f)
    f = f or {}
    local lanes, links = {}, {}
    local route = { id = "route", label = L["Your route"], nodes = {} }
    if f.step and f.step.text then route.nodes[#route.nodes + 1] = { text = (L["Now: %s"]):format(f.step.text), state = "now" } end
    if f.guide and f.guide.title then
        route.nodes[#route.nodes + 1] = { text = f.guide.left and (L["%s (%d steps left)"]):format(f.guide.title, f.guide.left) or f.guide.title,
            state = "now", lo = tonumber(f.guide.minLevel), hi = tonumber(f.guide.maxLevel) }
    end
    for i, g in ipairs(f.chain or {}) do
        if i > RM.MAX_GUIDES then break end
        local lo, hi = tonumber(g.minLevel), tonumber(g.maxLevel)
        local range = lo and hi and (" " .. (L["(levels %d-%d)"]):format(lo, hi)) or ""
        route.nodes[#route.nodes + 1] = { text = tostring(g.title) .. range, state = i == 1 and "next" or "later", lo = lo, hi = hi }
    end
    if #route.nodes > 0 then lanes[#lanes + 1] = route end
    for gi, goal in ipairs(f.goals or {}) do
        if gi > RM.MAX_GOALS then break end
        local lane = { id = "goal" .. gi, label = tostring(goal.name), nodes = {} }
        if (tonumber(goal.share) or 0) >= 1 then
            lane.nodes[1] = { text = L["Reached"], state = "done" }
        else
            local first = true
            for _, m in ipairs(goal.milestones or {}) do
                lane.nodes[#lane.nodes + 1] = { text = tostring(m.text), at = tonumber(m.at), state = first and "next" or "later" }
                first = false
            end
            if #lane.nodes == 0 then lane.nodes[1] = { text = tostring(goal.next or goal.name), state = "next" } end
            lane.nodes[#lane.nodes].state = #lane.nodes == 1 and "next" or "goal"
            -- Too many stops: keep the first ones and the goal.
            while #lane.nodes > RM.MAX_NODES do table.remove(lane.nodes, RM.MAX_NODES) end
        end
        lanes[#lanes + 1] = lane
        -- Level milestones join the guide whose levels hold them.
        if goal.kind == "level" and #route.nodes > 0 then
            for ni, n in ipairs(lane.nodes) do
                if n.at then
                    for ri, r in ipairs(route.nodes) do
                        if r.lo and r.hi and n.at >= r.lo and n.at <= r.hi then
                            links[#links + 1] = { fromLane = 1, fromNode = ri, toLane = #lanes, toNode = ni }
                            break
                        end
                    end
                end
            end
        end
    end
    return { lanes = lanes, links = links }
end

-- The map as chat lines. Pure.
function RM.Lines(map)
    local out = {}
    for li, lane in ipairs(map.lanes) do
        local texts = {}
        for _, n in ipairs(lane.nodes) do texts[#texts + 1] = n.text end
        out[#out + 1] = lane.label .. ": " .. table.concat(texts, " -> ")
        for _, ln in ipairs(map.links) do
            if ln.toLane == li then
                out[#out + 1] = "    " .. (L["%s happens during %s"]):format(lane.nodes[ln.toNode].text, map.lanes[ln.fromLane].nodes[ln.fromNode].text)
            end
        end
    end
    if #out == 0 then out[1] = L["Nothing on the road yet: pick a guide, or set a goal with /ag goals level 40."] end
    return out
end

---------------------------------------------------------------------------
-- The facts from the game
---------------------------------------------------------------------------
local function StepsLeft(guide, idx)
    if not (guide and guide.steps and idx) then return nil end
    return math.max(0, #guide.steps - idx)
end

function RM:Facts()
    local f = { level = UnitLevel and tonumber(E.Plain(UnitLevel("player"))) or 1, chain = {}, goals = {} }
    local step, idx, guide = E:GetActiveStep()
    if step then f.step = { text = E.DescribeStep and E:DescribeStep(step) or tostring(step.action) } end
    guide = guide or (E.GetActiveGuide and E:GetActiveGuide())
    if guide then
        f.guide = { title = guide.title or guide.id, left = StepsLeft(guide, idx), minLevel = guide.minLevel, maxLevel = guide.maxLevel }
        local seen, g = { [guide.id] = true }, guide.nextGuideId and E:GetGuide(guide.nextGuideId)
        while g and not seen[g.id] and #f.chain < RM.MAX_GUIDES do
            seen[g.id] = true
            f.chain[#f.chain + 1] = { title = g.title or g.id, minLevel = g.minLevel, maxLevel = g.maxLevel }
            g = g.nextGuideId and E:GetGuide(g.nextGuideId)
        end
    end
    local G, AP = E.Goals, E.AdventurePlanning
    if G and G.Plan then
        local mf = AP and AP.MilestoneFacts and AP:MilestoneFacts(f.level)
        for _, r in ipairs(G:Plan()) do
            local goal = r.goal
            local ms = {}
            if AP and AP.GoalMilestones and mf and (goal.kind == "level" or goal.kind == "skill" or goal.kind == "gold") then
                local ok, list = pcall(AP.GoalMilestones, AP, goal, mf)
                if ok and type(list) == "table" then ms = list end
            end
            f.goals[#f.goals + 1] = { name = G.Name and G.Name(goal) or tostring(goal.kind), kind = goal.kind, share = r.share,
                next = r.next, milestones = ms }
        end
    end
    return f
end

function RM:Map() return RM.Build(self:Facts()) end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function Window()
    if RM.win then return RM.win end
    local P = E.Panels
    if not (P and P.Create and CreateFrame and UIParent) then return nil end
    local f = P:Create({ name = "AetherGuideRoadmap", key = "roadmap", title = L["Your road ahead"], width = 700, height = 120 })
    f.canvas = CreateFrame("Frame", nil, f)
    f.canvas:SetPoint("TOPLEFT", 8, -30)
    f.canvas:SetPoint("BOTTOMRIGHT", -8, 24)
    f.labels, f.nodes, f.lines = {}, {}, {}
    f.foot = P:Text(f)
    f.foot:SetPoint("BOTTOMLEFT", 10, 8)
    f.foot:SetText(E:ColorText("muted", L["Gold: now. Blue: next. Purple: your goal. Lines: where the route carries you to a milestone."]))
    RM.win = f
    return f
end
RM.Window = Window

local function Node(f, i)
    if f.nodes[i] then return f.nodes[i] end
    local b = CreateFrame("Button", nil, f.canvas)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.text = E.Panels:Text(b)
    b.text:SetPoint("TOPLEFT", 3, -2)
    b.text:SetPoint("BOTTOMRIGHT", -3, 2)
    if b.text.SetWordWrap then b.text:SetWordWrap(true) end
    b:SetScript("OnEnter", function(self)
        if not (self.full and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.full, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.nodes[i] = b
    return b
end

local function Line(f, i)
    local ln = f.lines[i]
    if not ln then ln = f.canvas:CreateLine(nil, "ARTWORK"); ln:SetThickness(1.5); f.lines[i] = ln end
    return ln
end

function RM.Draw(f, map)
    local width = 700 - 16
    f:SetHeight(30 + 24 + math.max(1, #map.lanes) * RM.LANE_H + 8)
    local per = 1
    for _, lane in ipairs(map.lanes) do per = math.max(per, #lane.nodes) end
    local nodeW = math.floor((width - RM.LABEL_W - 4) / per) - 12
    local used, at, nl = 0, {}, 0
    for li, lane in ipairs(map.lanes) do
        local lab = f.labels[li]
        if not lab then lab = E.Panels:Text(f.canvas); f.labels[li] = lab end
        lab:ClearAllPoints()
        lab:SetPoint("TOPLEFT", f.canvas, "TOPLEFT", 0, -((li - 1) * RM.LANE_H + 8))
        lab:SetWidth(RM.LABEL_W - 6)
        if lab.SetWordWrap then lab:SetWordWrap(false) end
        lab:SetText(E:ColorText("accent", lane.label))
        lab:Show()
        at[li] = {}
        for ni, n in ipairs(lane.nodes) do
            used = used + 1
            local b = Node(f, used)
            b:SetSize(nodeW, RM.NODE_H)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", f.canvas, "TOPLEFT", RM.LABEL_W + (ni - 1) * (nodeW + 12), -((li - 1) * RM.LANE_H))
            local c = RM.COLORS[n.state] or RM.COLORS.later
            b.bg:SetColorTexture(c[1], c[2], c[3], n.state == "now" and 0.4 or 0.22)
            b.text:SetText(n.text)
            b.full = n.text
            b:Show()
            at[li][ni] = b
            if ni > 1 and f.canvas.CreateLine then
                nl = nl + 1
                local ln = Line(f, nl)
                ln:SetColorTexture(c[1], c[2], c[3], 0.7)
                ln:SetStartPoint("RIGHT", at[li][ni - 1], 0, 0)
                ln:SetEndPoint("LEFT", b, 0, 0)
                ln:Show()
            end
        end
    end
    if f.canvas.CreateLine then
        for _, k in ipairs(map.links) do
            local a, b = at[k.fromLane] and at[k.fromLane][k.fromNode], at[k.toLane] and at[k.toLane][k.toNode]
            if a and b then
                nl = nl + 1
                local ln = Line(f, nl)
                ln:SetColorTexture(0.85, 0.55, 0.95, 0.45)
                ln:SetStartPoint("BOTTOM", a, 0, 0)
                ln:SetEndPoint("TOP", b, 0, 0)
                ln:Show()
            end
        end
    end
    for i = used + 1, #f.nodes do f.nodes[i]:Hide() end
    for i = #map.lanes + 1, #f.labels do f.labels[i]:Hide() end
    for i = nl + 1, #f.lines do f.lines[i]:Hide() end
    f:Show()
end

function RM:Show(chat)
    local map = self:Map()
    local f = not chat and #map.lanes > 0 and Window() or nil
    if f then RM.Draw(f, map)
    else
        local lines = RM.Lines(map)
        for i, l in ipairs(lines) do if i == 1 then Say(l) else AetherGuide.Out("  " .. l) end end
    end
    return map
end

-- /ag goals roadmap [chat]
do
    local G = E.Goals
    if G and G.subcommands then
        G.subcommands.roadmap = function(rest) RM:Show(tostring(rest or ""):lower():find("chat", 1, true) ~= nil) end
        G.subcommands.road = G.subcommands.roadmap
    end
    local KC = E.KnowledgeCenter
    if KC and KC.TOOLS then
        table.insert(KC.TOOLS, math.max(1, #KC.TOOLS), { id = "roadmap", title = "Your road ahead",
            detail = "Where you are now, the guides ahead and your goals' milestones, joined up.",
            command = "/ag goals roadmap", words = "roadmap progression plan future objectives milestones" })
    end
end
