-- AetherGuide/StepPin.lua
-- Pin a step (4.5): keep one step on screen while the route moves on, for
-- a kill quest you finish on the way or a step you want to come back to.
-- /ag pinstep pins the current step (or /ag pinstep <number> any step of the
-- guide), shift-click a row in "Coming up" to pin that one. The pinned step
-- shows in a small panel under the tracker, with its objectives counting up
-- live. Click the panel to go to the step, X (or /ag pinstep off) to unpin.
-- One pin per character, kept between sessions.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = {}
Engine.StepPin = SP

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function SP:Get()
    local p = AetherGuideCharDB and AetherGuideCharDB.pinnedStep
    if type(p) ~= "table" or not p.guide or not tonumber(p.idx) then return nil end
    return p
end

-- Where the pinned step is in the guide now. A step with a stepId is found
-- by it, so a route update that adds or removes steps keeps the pin on the
-- same step (nil when that step is gone); others go by their number. Pure.
function SP.Find(guide, p)
    local steps = guide and guide.steps
    if type(steps) ~= "table" or type(p) ~= "table" then return nil end
    local idx = tonumber(p.idx)
    if type(p.stepId) == "string" and p.stepId ~= "" then
        if idx and steps[idx] and steps[idx].stepId == p.stepId then return idx end
        for i, s in ipairs(steps) do if s.stepId == p.stepId then return i end end
        return nil
    end
    return (idx and steps[idx]) and idx or nil
end

-- The pinned step and its guide, or nil.
function SP:Step()
    local p = self:Get()
    local guide = p and Engine:GetGuide(p.guide)
    local idx = SP.Find(guide, p)
    if not idx then return nil end
    p.idx = idx
    return guide.steps[idx], guide, idx
end

function SP:Pin(guide, idx)
    if not (AetherGuideCharDB and guide and guide.id and guide.steps and guide.steps[idx]) then return false end
    local id = guide.steps[idx].stepId
    AetherGuideCharDB.pinnedStep = { guide = guide.id, idx = idx, stepId = (type(id) == "string" and id ~= "") and id or nil }
    self:Refresh()
    return true
end

function SP:Unpin()
    if AetherGuideCharDB then AetherGuideCharDB.pinnedStep = nil end
    self:Refresh()
end

-- Is the pinned step done? Its quest is turned in, or (for a "do the quest"
-- step) ready to turn in.
function SP.Done(step)
    local q = step and step.questId
    if not q then return false end
    if Engine.IsQuestDone and Engine:IsQuestDone(q) then return true end
    if step.action == "COMPLETE" and C_QuestLog and C_QuestLog.IsComplete and C_QuestLog.IsComplete(q) then return true end
    return false
end

-- An objective's name without the count the game puts in its text. Pure.
function SP.Name(text)
    return (tostring(text or "")
        :gsub("^%s*%d+%s*/%s*%d+%s+", "")
        :gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
        :gsub("%s+[Ss]lain$", ""):gsub("%s+[Kk]illed$", "")
        :gsub("^%s+", ""):gsub("%s+$", ""))
end

-- The panel's lines: title, then one line per objective. Pure given the quest log.
function SP.Lines(step)
    local lines = { (Engine.DescribeStep and Engine:DescribeStep(step)) or step.note or L["Step"] }
    if step.questId and C_QuestLog and C_QuestLog.GetQuestObjectives and step.action == "COMPLETE" then
        local ok, list = pcall(C_QuestLog.GetQuestObjectives, step.questId)
        for _, obj in ipairs(ok and type(list) == "table" and list or {}) do
            local need, have = tonumber(obj.numRequired) or 0, tonumber(obj.numFulfilled) or 0
            local name = SP.Name(obj.text)
            if name == "" then name = L["Objective"] end
            local icon = Engine.StepIcons and Engine.StepIcons:Prefix(obj) or ""
            local color = (obj.finished or (need > 0 and have >= need)) and "|cff66ff99" or "|cffffd966"
            local count = need > 0 and (" %d/%d"):format(have, need) or ""
            lines[#lines + 1] = AetherGuide:ThemeText(color) .. icon .. name .. count .. "|r"
        end
    end
    if SP.Done(step) then lines[#lines + 1] = AetherGuide:ThemeText("|cff66ff99") .. L["Done. X to unpin it."] .. "|r" end
    return lines
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local panel
local function Tracker() return _G and _G.AetherGuideTrackerFrame end

local function Ensure()
    if panel then return panel end
    if not (CreateFrame and UIParent) then return nil end
    panel = CreateFrame("Button", "AetherGuidePinnedStep", UIParent, "BackdropTemplate")
    panel:SetSize(240, 40)
    panel:SetFrameStrata("MEDIUM")
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(panel, 0.8) end
    if Engine.RoundGlass then Engine.RoundGlass(panel, 10) end
    panel.head = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    panel.head:SetPoint("TOPLEFT", 10, -6)
    panel.head:SetText(AetherGuide:ThemeText("|cff66d9ff") .. L["Pinned step"] .. "|r")
    panel.body = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.body:SetPoint("TOPLEFT", panel.head, "BOTTOMLEFT", 0, -3)
    panel.body:SetPoint("RIGHT", panel, "RIGHT", -10, 0)
    panel.body:SetJustifyH("LEFT")
    panel.body:SetWordWrap(true)
    local close = CreateFrame("Button", nil, panel)
    close:SetSize(16, 16)
    close:SetPoint("TOPRIGHT", -5, -4)
    close.txt = close:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    close.txt:SetPoint("CENTER", 0, 0)
    close.txt:SetText("x")
    close:SetScript("OnClick", function() SP:Unpin() end)
    close:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Unpin this step"], 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.close = close
    panel:SetScript("OnClick", function()
        local _, guide, idx = SP:Step()
        local active = Engine:GetActiveGuide()
        if guide and active and guide.id == active.id and idx then Engine:JumpToStep(idx) end
    end)
    panel:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Pinned step"], 1, 1, 1, 1, true)
        GameTooltip:AddLine(L["Click to go to this step. X unpins it."], 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    panel:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel:Hide()
    return panel
end

-- Under the tracker (and anything already under it), else where the tracker would be.
local function Place(p)
    p:ClearAllPoints()
    local tracker = Tracker()
    local below = tracker
    for _, name in ipairs({ "AetherGuideStepPreview", "AetherGuideStepDrawer" }) do
        local f = _G[name]
        if f and f:IsShown() then below = f; break end
    end
    if below and tracker and tracker:IsShown() then
        p:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -3)
        p:SetPoint("TOPRIGHT", below, "BOTTOMRIGHT", 0, -3)
    else
        p:SetPoint("TOP", UIParent, "TOP", 0, -180)
        p:SetWidth(240)
    end
end

function SP:Refresh()
    local step, guide = self:Step()
    if not step then
        if panel then panel:Hide() end
        return
    end
    local p = Ensure()
    if not p then return end
    local lines = SP.Lines(step)
    local active = Engine:GetActiveGuide()
    if active and guide.id ~= active.id then lines[1] = lines[1] .. " (" .. tostring(guide.title or guide.id) .. ")" end
    p.body:SetText(table.concat(lines, "\n"))
    p:SetHeight(26 + 13 * #lines)
    Place(p)
    p:Show()
    self.lines = lines
end

---------------------------------------------------------------------------
-- Commands and events
---------------------------------------------------------------------------
Engine:RegisterSlash("pinstep", function(rest)
    local word = (rest or ""):lower():match("^%s*(%S*)")
    if word == "off" then
        SP:Unpin()
        return Say(L["step unpinned."])
    end
    local step, idx, guide = Engine:GetActiveStep()
    local n = tonumber(word)
    if n then idx = n end
    if not guide then return Say(L["pick a guide first."]) end
    if not SP:Pin(guide, idx) then return Say(L["there's no step with that number."]) end
    Say((L["step %d pinned. /ag pinstep off unpins it."]):format(idx))
end, L["keep a step on screen (/ag pinstep, /ag pinstep <number>, /ag pinstep off)"])

if CreateFrame then
    local ev = AetherGuide:EventFrame("StepPin")
    AetherGuide.SafeRegister(ev, "QUEST_LOG_UPDATE")
    ev:SetScript("OnEvent", Engine:Guard("stepPin", function() if SP:Get() then SP:Refresh() end end))
end
Engine:RegisterCallback("ENGINE_READY", function() SP:Refresh() end)
Engine:RegisterCallback("STEP_CHANGED", function() if SP:Get() then SP:Refresh() end end)
