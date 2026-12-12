-- AetherGuide/QuestChains.lua
-- Quest chain maps (roadmap #122): a picture of a long quest chain, from its
-- first quest to its last, showing what you've done, where you are and
-- what's left, and where on your route each part comes.
--
-- Chains come from guide packs (AetherGuide:RegisterRouteData, the campaign
-- builds them from its quest data). Without pack data the chain is followed
-- through the route's own links (a pickup's `pre` quests).
--
-- Under a step for a quest in a chain of three or more: "Chain: quest 4 of 7
-- (3 done)" (4.5: which quest of the chain this step is).
-- /ag chain opens the map for the current step's quest (or /ag chain <id>).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local QC = {}
Engine.QuestChains = QC

QC.MIN_LINE = 3   -- chains this long get the line under the step
QC.MAX_NODES = 14 -- nodes the window draws

Engine:RegisterSetting({
    key = "chainLine", section = "quests", default = true,
    label = "Quest chain progress",
    tooltip = "Under a step for a long quest chain, how far along the chain you are. /ag chain shows the whole chain.",
})

---------------------------------------------------------------------------
-- Finding a chain
---------------------------------------------------------------------------
-- From the route alone: walk back through `pre` and forward to the pickups
-- that need this quest. Returns { name, quests = { ids in order } } or nil.
function QC.FromGuide(guide, questId)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return nil end
    local preOf, nextOf = {}, {}
    for _, s in ipairs(guide.steps) do
        if s.action == "ACCEPT" and s.questId and type(s.pre) == "table" then
            preOf[s.questId] = preOf[s.questId] or s.pre[1]
            for _, p in ipairs(s.pre) do
                nextOf[p] = nextOf[p] or s.questId
            end
        end
    end
    local first, seen = questId, { [questId] = true }
    while preOf[first] and not seen[preOf[first]] do first = preOf[first]; seen[first] = true end
    local list, q = {}, first
    seen = {}
    while q and not seen[q] and #list < 50 do
        list[#list + 1] = q; seen[q] = true; q = nextOf[q]
    end
    if #list < 2 then return nil end
    return { quests = list }
end

function QC:ChainFor(questId, guide)
    questId = tonumber(questId)
    if not questId then return nil end
    local c = Engine.RouteData and Engine.RouteData:ChainFor(questId)
    if c then return c end
    c = QC.FromGuide(guide or Engine:GetActiveGuide(), questId)
    if c then return c end
    -- 6.0: the quest reference's own links (QuestIntel.lua).
    local QI = Engine.QuestIntel
    c = QI and QI.ReferenceChain and QI:ReferenceChain(questId) or nil
    if c then return c end
    -- 8.1 (8037): the chain links the quest data documents (QuestJourney.lua).
    local QM = Engine.QuestMastery
    return QM and QM.DataChain and QM:DataChain(questId) or nil
end

---------------------------------------------------------------------------
-- Where you are in it (pure, tested)
---------------------------------------------------------------------------
-- state per quest: "done", "active" (in your log), "route" (on your route,
-- with its step), "off" (not on this route). look = { done(id), onQuest(id),
-- routeStep(id) -> idx }.
function QC.Nodes(chain, look)
    local nodes, done, current = {}, 0, nil
    for _, q in ipairs(chain.quests) do
        local n = { id = q }
        if look.done(q) then n.state = "done"; done = done + 1
        elseif look.onQuest(q) then n.state = "active"
        else
            n.idx = look.routeStep(q)
            n.state = n.idx and "route" or "off"
        end
        if not current and n.state ~= "done" then current = #nodes + 1 end
        nodes[#nodes + 1] = n
    end
    return nodes, done, current
end

local function Done(q)
    if Engine.completedQuests and Engine.completedQuests[q] then return true end
    return C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(q) or false
end
local function OnQuest(q) return C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) or false end
local function RouteStep(q)
    local _, idx = Engine:GetRouteQuestStep(q, "ACCEPT")
    if not idx then _, idx = Engine:GetRouteQuestStep(q, "TURNIN") end
    return idx
end
QC.look = { done = Done, onQuest = OnQuest, routeStep = RouteStep }

function QC:Line(step, guide)
    if not Engine:GetSetting("chainLine") or not step or not step.questId then return nil end
    local chain = self:ChainFor(step.questId, guide)
    if not chain or #chain.quests < QC.MIN_LINE then return nil end
    local _, done = QC.Nodes(chain, QC.look)
    if done >= #chain.quests then return nil end
    local name = chain.name or Engine:QuestTitle(chain.quests[1]) or L["this chain"]
    -- Where this step's quest sits in the chain ("quest 3 of 5").
    local part
    for i, q in ipairs(chain.quests) do if q == tonumber(step.questId) then part = i; break end end
    if part then
        return AetherGuide:ThemeText("|cff99aabb") .. (L["Chain: quest %d of %d (%d done, %s). /ag chain shows it."])
            :format(part, #chain.quests, done, name) .. "|r"
    end
    return AetherGuide:ThemeText("|cff99aabb") .. (L["Chain: %d of %d done (%s). /ag chain shows it."])
        :format(done, #chain.quests, name) .. "|r"
end
Engine:RegisterNoteLine("questChain", function(step, guide) return QC:Line(step, guide) end, 70)

---------------------------------------------------------------------------
-- The chain map window
---------------------------------------------------------------------------
local panel
local COLORS = {
    done = { 0.45, 0.85, 0.45 }, active = { 1, 0.82, 0.2 }, route = { 0.75, 0.78, 0.85 }, off = { 0.45, 0.45, 0.5 },
}
local STATE_TEXT = {
    done = L["done"], active = L["in your quest log"], off = L["not on your route"],
}

local function EnsurePanel()
    if panel or not (Engine.Panels and Engine.ApplyGlassStyle) then return panel end
    local P = Engine.Panels
    panel = P:Create({ name = "AetherGuideChainPanel", key = "chain", title = L["Quest chain"], width = 320,
        height = 60 + QC.MAX_NODES * 24, point = { "CENTER", UIParent, "CENTER", 260, 40 } })
    panel.nodes = {}
    for i = 1, QC.MAX_NODES do
        local y = -34 - (i - 1) * 24
        local n = {}
        if i > 1 then
            n.link = panel:CreateTexture(nil, "ARTWORK")
            n.link:SetSize(2, 14)
            n.link:SetPoint("TOPLEFT", 18, y + 17)
        end
        n.dot = panel:CreateTexture(nil, "OVERLAY")
        n.dot:SetSize(12, 12)
        n.dot:SetPoint("TOPLEFT", 13, y)
        n.text = P:Text(panel)
        n.text:SetPoint("TOPLEFT", 32, y + 1)
        n.text:SetPoint("RIGHT", -10, 0)
        n.text:SetWordWrap(false)
        panel.nodes[i] = n
    end
    panel.foot = P:Text(panel)
    panel.foot:SetPoint("BOTTOMLEFT", 10, 10)
    panel.foot:SetPoint("RIGHT", -76, 0)
    -- 7.0 (7011): the same window shows the quest map with every branch
    -- (QuestGraph.lua); this button swaps between the two.
    if Engine.CreateGlassButton then
        panel.toggle = Engine.CreateGlassButton(panel, 60, 18, L["Graph"])
        panel.toggle:SetPoint("BOTTOMRIGHT", -8, 7)
        panel.toggle:SetScript("OnClick", function()
            local QG = Engine.QuestGraph
            if panel.mode == "graph" then
                if not QC:Show(panel.quest) then Engine:Print(L["that quest isn't part of a chain we know."]) end
            elseif QG and panel.quest then
                QG:Show(panel.quest)
            end
        end)
    end
    return panel
end
QC.EnsurePanel = EnsurePanel

function QC:Show(questId)
    local chain = self:ChainFor(questId)
    if not chain then return false end
    local nodes, done, current = QC.Nodes(chain, QC.look)
    if not EnsurePanel() then return true, nodes, done end
    if Engine.QuestGraph and Engine.QuestGraph.HideIn then Engine.QuestGraph.HideIn(panel) end
    panel:SetSize(320, 60 + QC.MAX_NODES * 24)
    panel.mode, panel.quest = "chain", tonumber(questId)
    if panel.toggle then panel.toggle:SetText(L["Graph"]) end
    panel.title:SetText(Engine:ColorText("accent", chain.name or Engine:QuestTitle(chain.quests[1]) or L["Quest chain"]))
    local guide = Engine:GetActiveGuide()
    local first = 1
    if #nodes > QC.MAX_NODES and current then first = math.max(1, math.min(current - 3, #nodes - QC.MAX_NODES + 1)) end
    for i, n in ipairs(panel.nodes) do
        local node = nodes[first + i - 1]
        if node then
            local c = COLORS[node.state]
            n.dot:SetColorTexture(c[1], c[2], c[3], 1)
            if n.link then n.link:SetColorTexture(c[1], c[2], c[3], 0.6); n.link:Show() end
            local where = STATE_TEXT[node.state]
            if node.state == "route" and guide then
                local w = Engine:GetStepWhere(guide.steps[node.idx])
                where = (L["step %d"]):format(node.idx) .. (w and w.zone and (", " .. w.zone) or "")
            end
            local name = Engine:QuestTitle(node.id) or ("#" .. node.id)
            if first + i - 1 == current then name = "> " .. name end
            n.text:SetText(("%s  |cff8899aa%s|r"):format(name, where or ""))
            n.dot:Show(); n.text:Show()
        else
            n.dot:Hide(); n.text:Hide()
            if n.link then n.link:Hide() end
        end
    end
    panel.foot:SetText((L["%d of %d done"]):format(done, #nodes) .. (#nodes > QC.MAX_NODES and
        (L[" (showing %d-%d)"]):format(first, math.min(#nodes, first + QC.MAX_NODES - 1)) or ""))
    panel:Show()
    return true, nodes, done
end

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSlash("chain", function(rest)
    -- 7.0 (7011): /ag chain graph [quest] maps every branch (QuestGraph.lua).
    local graphRest = (rest or ""):match("^%s*graph%s*(.*)$") or (rest or ""):match("^%s*map%s*(.*)$")
    if graphRest and Engine.QuestGraph then return Engine.QuestGraph:Slash(graphRest) end
    local q = tonumber((rest or ""):match("%d+"))
    if not q then
        local step = Engine:GetActiveStep()
        q = step and step.questId
    end
    if not q then return Say(L["this step isn't part of a quest chain. Try /ag chain <quest id>."]) end
    if not QC:Show(q) then Say(L["that quest isn't part of a chain we know."]) end
end, L["a map of the current step's quest chain: what's done and what's left"])
