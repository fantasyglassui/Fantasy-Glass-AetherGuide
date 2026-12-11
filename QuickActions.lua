-- AetherGuide/QuickActions.lua
-- 8.2 phase 14 (8138): quick actions. Right-click the tracker for a short
-- menu of what helps with the step you're on: explain it, why it's next,
-- everything about its quest, how the quest links, its chain, the danger,
-- what's nearby, flights or shopping when the step is about those, your
-- workflows, and skipping it. Only what fits the step is listed, and only
-- tools that are there.
-- Other files add their own: E:RegisterQuickAction(id, { order = 50,
--   label = function(step, ctx) return "Text" or nil end,
--   run = function(step, ctx) end }). ctx = { guide, idx, quest }.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QA = {}
E.QuickActions = QA

QA.MAX = 12
QA.list = {}

function E:RegisterQuickAction(id, def)
    if type(id) ~= "string" or type(def) ~= "table" or type(def.label) ~= "function" or type(def.run) ~= "function" then return false end
    for i, a in ipairs(QA.list) do if a.id == id then table.remove(QA.list, i); break end end
    QA.list[#QA.list + 1] = { id = id, order = tonumber(def.order) or 50, label = def.label, run = def.run }
    table.sort(QA.list, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.id < b.id end)
    return true
end

local function Has(word) return E.slashCommands and E.slashCommands[word] ~= nil end
local function Run(cmd)
    local KC = E.KnowledgeCenter
    if KC and KC.RunCommand then return KC.RunCommand(cmd) end
end

-- The menu's items for a step: { { id, text, run } }. Pure but for the
-- labels' own look-ups.
function QA.Items(step, ctx)
    local out = {}
    for _, a in ipairs(QA.list) do
        if #out >= QA.MAX then break end
        local ok, text = pcall(a.label, step, ctx or {})
        if ok and type(text) == "string" and text ~= "" then
            local act = a
            out[#out + 1] = { id = a.id, text = text, run = function() return act.run(step, ctx or {}) end }
        end
    end
    return out
end

local function Quest(step) local q = step and tonumber(step.questId); return q and q > 0 and q or nil end

---------------------------------------------------------------------------
-- The built-in actions
---------------------------------------------------------------------------
E:RegisterQuickAction("explain", { order = 10,
    label = function(step) return step and Has("explain") and L["Explain this step"] or nil end,
    run = function() Run("/ag explain") end })
E:RegisterQuickAction("why", { order = 12,
    label = function(step, ctx) return step and E.Why and ctx.guide and ctx.idx and L["Why this step is next"] or nil end,
    run = function(_, ctx) E.Why:Print(ctx.guide, ctx.idx) end })
E:RegisterQuickAction("quest", { order = 20,
    label = function(step) return Quest(step) and Has("quest") and L["Everything about this quest"] or nil end,
    run = function(step) Run("/ag quest " .. Quest(step)) end })
E:RegisterQuickAction("graph", { order = 22,
    label = function(step) return Quest(step) and E.EntityGraph and L["How this quest links (graph)"] or nil end,
    run = function(step) E.EntityGraph:Show("quest", Quest(step)) end })
E:RegisterQuickAction("chain", { order = 24,
    label = function(step) return Quest(step) and Has("chain") and L["Its quest chain"] or nil end,
    run = function(step) Run("/ag chain graph " .. Quest(step)) end })
E:RegisterQuickAction("risk", { order = 30,
    label = function(step) return step and Has("risk") and (step.warn or step.dungeon or step.action == "COMPLETE") and L["How risky is it?"] or nil end,
    run = function() Run("/ag risk") end })
E:RegisterQuickAction("flights", { order = 32,
    label = function(step) return step and (step.action == "FLY" or step.action == "TRAVEL") and Has("flights") and L["Flight paths"] or nil end,
    run = function() Run("/ag flights") end })
E:RegisterQuickAction("shop", { order = 34,
    label = function(step) return step and step.action == "BUY" and Has("shoplist") and L["Shopping list"] or nil end,
    run = function() Run("/ag shoplist") end })
E:RegisterQuickAction("nearby", { order = 40,
    label = function(step) return step and Has("nearby") and L["What else is near"] or nil end,
    run = function() Run("/ag nearby") end })
E:RegisterQuickAction("roadmap", { order = 45,
    label = function(step) return step and E.Roadmap and L["Your road ahead"] or nil end,
    run = function() E.Roadmap:Show() end })
E:RegisterQuickAction("tools", { order = 60,
    label = function() return E.ToolFinder and L["Tools for what you're doing"] or nil end,
    run = function() E.ToolFinder:Open() end })
E:RegisterQuickAction("skip", { order = 90,
    label = function(step) return step and L["Skip this step"] or nil end,
    run = function() E:SkipStep() end })
-- Your workflows (the first three).
for i = 1, 3 do
    E:RegisterQuickAction("workflow" .. i, { order = 70 + i,
        label = function()
            local WF = E.Workflows
            local w = WF and WF:Data().list[i]
            return w and (L["Run workflow: %s"]):format(w.name) or nil
        end,
        run = function()
            local WF = E.Workflows
            local w = WF and WF:Data().list[i]
            if w then WF:Run(w.name) end
        end })
end

---------------------------------------------------------------------------
-- The menu
---------------------------------------------------------------------------
QA.ROW_H = 18

local function Menu()
    if QA.menu then return QA.menu end
    local P = E.Panels
    if not (P and P.Create and P.List and UIParent) then return nil end
    local f = P:Create({ name = "AetherGuideQuickActions", title = L["For this step"], width = 220, height = 60, strata = "DIALOG" })
    f.list = P:List(f, QA.MAX, QA.ROW_H)
    f.list:SetPoint("TOPLEFT", 6, -26)
    f.list:SetPoint("TOPRIGHT", -6, -26)
    f.list:SetHeight(QA.MAX * QA.ROW_H)
    QA.menu = f
    return f
end

function QA:Context()
    local step, idx, guide = E:GetActiveStep()
    return step, { guide = guide, idx = idx, quest = Quest(step) }
end

-- Opens the menu by the mouse. Returns the items.
function QA:Open()
    if InCombatLockdown and InCombatLockdown() then return nil end
    local step, ctx = self:Context()
    local items = QA.Items(step, ctx)
    if #items == 0 then return items end
    local f = Menu()
    if not f then return items end
    local rows = {}
    for _, it in ipairs(items) do
        local item = it
        rows[#rows + 1] = { text = it.text, onClick = function()
            f:Hide()
            local ok, err = pcall(item.run)
            if not ok then E:ReportError("quick action", err) end
        end }
    end
    f.list:SetItems(rows)
    f.list:SetHeight(#rows * QA.ROW_H)
    f:SetHeight(34 + #rows * QA.ROW_H)
    if GetCursorPosition and UIParent.GetEffectiveScale then
        local x, y = GetCursorPosition()
        local s = UIParent:GetEffectiveScale() or 1
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x or 0) / s - 10, (y or 0) / s + 10)
    end
    f:Show()
    return items
end

-- Right-click on the tracker. The step's note keeps its own left-click.
function QA:HookTracker()
    local parts = E.trackerParts
    local frame = parts and parts.frame
    if self.hooked or not (frame and frame.HookScript) then return false end
    self.hooked = true
    local dragged = false
    frame:HookScript("OnDragStart", function() dragged = true end)
    frame:HookScript("OnMouseUp", function(_, button)
        if dragged then dragged = false; return end
        if button == "RightButton" then QA:Open() end
    end)
    return true
end
QA:HookTracker()
E:RegisterCallback("ENGINE_READY", function() QA:HookTracker() end)
