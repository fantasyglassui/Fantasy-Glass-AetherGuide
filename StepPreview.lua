-- AetherGuide/StepPreview.lua
-- "Coming up": a small list of the next few steps under the tracker, so you
-- can see what's after the current one. Only steps that apply to this
-- character and haven't been skipped are listed. It sits in its own panel
-- below the tracker (or below the step list when that's open, or above the
-- tracker when there's no room below), so it fits compact and full mode
-- without changing the tracker's own layout.
--
-- On/off in the settings; /ag upcoming toggles it, /ag upcoming 3
-- sets how many steps to show (1-8).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local StepPreview = {}
Engine.StepPreview = StepPreview

StepPreview.DEFAULT_COUNT, StepPreview.MAX_COUNT = 5, 8
local ROW_H, PAD, HEADER_H = 16, 5, 14

local ACTION_COLOR = Engine.Palette.actions

Engine:RegisterSetting({
    key = "stepPreview", section = "display",
    label = "Coming up: next steps under the tracker",
    tooltip = "Lists the next few steps under the tracker so you can see what's coming up. Click one to jump to it.",
    default = false,
    onChange = function() StepPreview:Refresh() end,
})

function StepPreview:Enabled()
    return Engine:GetSetting("stepPreview") == true
end

function StepPreview:Count()
    local n = tonumber(AetherGuideDB and AetherGuideDB.stepPreviewCount) or self.DEFAULT_COUNT
    return math.max(1, math.min(self.MAX_COUNT, math.floor(n)))
end

---------------------------------------------------------------------------
-- What to list (no drawing; tested on its own)
---------------------------------------------------------------------------
local function Describe(step)
    if Engine.DescribeStep then
        local ok, text = pcall(Engine.DescribeStep, Engine, step)
        if ok and text then return text end
    end
    return step.note or Engine:QuestTitle(step.questId) or (step.action or L["Step"])
end

-- The rows for the steps after the current one: { idx, text }.
function StepPreview:Rows(guide, activeIdx, count)
    local rows = {}
    if not guide or not activeIdx then return rows end
    for _, idx in ipairs(Engine:GetUpcomingSteps(guide, activeIdx + 1, count or self:Count())) do
        local step = guide.steps[idx]
        local color = ACTION_COLOR[step.action] or "a0b4c8"
        -- Colour the "Accept:" part so the kind of step stands out.
        local text, n = Describe(step):gsub("^([^:|]+:)", "|cff" .. color .. "%1|r", 1)
        if n == 0 then text = "|cff" .. color .. text .. "|r" end
        rows[#rows + 1] = { idx = idx, text = text }
    end
    return rows
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local panel, header
local rowFrames = {}

local function Tracker() return _G and _G.AetherGuideTrackerFrame end
local function Drawer() return _G and _G.AetherGuideStepDrawer end

local function MakeRow(i)
    local row = CreateFrame("Button", nil, panel)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", PAD + 2, -(PAD + HEADER_H + (i - 1) * ROW_H))
    row:SetPoint("TOPRIGHT", -(PAD + 2), -(PAD + HEADER_H + (i - 1) * ROW_H))
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Engine:Tint(hl, "SetColorTexture", "highlight", 0.18)
    row.txt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.txt:SetPoint("LEFT", 2, 0)
    row.txt:SetPoint("RIGHT", -2, 0)
    row.txt:SetJustifyH("LEFT")
    row.txt:SetWordWrap(false)
    row:SetScript("OnClick", function(self)
        if not self.stepIdx then return end
        -- Shift-click pins the step (StepPin.lua) instead of jumping to it.
        if IsShiftKeyDown and IsShiftKeyDown() and Engine.StepPin then
            Engine.StepPin:Pin(Engine:GetActiveGuide(), self.stepIdx)
            return
        end
        Engine:JumpToStep(self.stepIdx)
    end)
    row:SetScript("OnEnter", function(self)
        local guide = Engine:GetActiveGuide()
        local step = guide and self.stepIdx and guide.steps[self.stepIdx]
        if not step then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(Describe(step), 0.4, 0.85, 1.0, true)
        if step.note then GameTooltip:AddLine(step.note, 0.92, 0.95, 1.0, true) end
        GameTooltip:AddLine(L["Click to jump to this step"], 0.6, 0.9, 0.7)
        if Engine.StepPin then GameTooltip:AddLine(L["Shift-click to pin it on screen"], 0.6, 0.9, 0.7) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rowFrames[i] = row
    return row
end

local function Ensure()
    if panel then return panel end
    local tracker = Tracker()
    if not tracker or not CreateFrame then return nil end
    panel = CreateFrame("Frame", "AetherGuideStepPreview", tracker, "BackdropTemplate")
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(panel, 0.72) end
    header = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header:SetPoint("TOPLEFT", PAD + 2, -PAD)
    header:SetText(AetherGuide:ThemeText(L["|cff66d9ffComing up|r"]))
    panel:Hide()

    -- Follow the tracker and its step list around.
    local function again() StepPreview:Anchor() end
    tracker:HookScript("OnSizeChanged", again)
    tracker:HookScript("OnDragStop", again)
    local drawer = Drawer()
    if drawer then
        drawer:HookScript("OnShow", again)
        drawer:HookScript("OnHide", again)
    end
    return panel
end

-- Below the step list when it's open, else below the tracker; above the
-- tracker when there isn't room underneath.
function StepPreview:Anchor()
    if not panel then return end
    local tracker = Tracker()
    local drawer = Drawer()
    local below = (drawer and drawer:IsShown()) and drawer or tracker
    local height = panel:GetHeight() or 0
    local bottom = below.GetBottom and below:GetBottom()
    panel:ClearAllPoints()
    if bottom and bottom - height - 3 < 0 then
        panel:SetPoint("BOTTOMLEFT", tracker, "TOPLEFT", 0, 3)
        panel:SetPoint("BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 3)
    else
        panel:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -3)
        panel:SetPoint("TOPRIGHT", below, "BOTTOMRIGHT", 0, -3)
    end
end

function StepPreview:Refresh()
    if not self:Enabled() then
        if panel then panel:Hide() end
        return
    end
    if not Ensure() then return end
    local _, activeIdx, guide = Engine:GetActiveStep()
    local rows = self:Rows(guide, activeIdx)
    if #rows == 0 then
        panel:Hide()
        return
    end
    for i, data in ipairs(rows) do
        local row = rowFrames[i] or MakeRow(i)
        row.stepIdx = data.idx
        row.txt:SetText(data.text)
        row:Show()
    end
    for i = #rows + 1, #rowFrames do rowFrames[i]:Hide() end
    panel:SetHeight(PAD * 2 + HEADER_H + #rows * ROW_H)
    self:Anchor()
    panel:Show()
end

Engine:RegisterCallback("ENGINE_READY", function() StepPreview:Refresh() end)
Engine:RegisterCallback("STEP_CHANGED", function() StepPreview:Refresh() end)
Engine:RegisterCallback("GUIDE_COMPLETED", function() StepPreview:Refresh() end)

Engine:RegisterSlash("upcoming", function(rest)
    local n = tonumber((rest or ""):match("^%s*(%d+)"))
    if n then
        if AetherGuideDB then AetherGuideDB.stepPreviewCount = math.max(1, math.min(StepPreview.MAX_COUNT, n)) end
        if not StepPreview:Enabled() then Engine:SetSetting("stepPreview", true) else StepPreview:Refresh() end
        AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r showing the next %d steps."])):format(StepPreview:Count()))
    else
        Engine:SetSetting("stepPreview", not StepPreview:Enabled())
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["next steps list "] .. (StepPreview:Enabled() and "on." or "off."))
    end
end, "show or hide the next steps; add a number (1-8) to choose how many")
