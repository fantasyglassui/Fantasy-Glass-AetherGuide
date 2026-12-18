-- AetherGuide/BugButton.lua
-- Tell us what broke: a small "!" button on the tracker, beside Export,
-- opens the bug report (the same one as /ag bug), ready to copy, with the
-- step in focus written out the way the tracker shows it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Bug = {}
Engine.BugButton = Bug

-- The step in focus, as the player sees it, for the top of the report.
function Bug:StepLines()
    local step, idx, guide = Engine:GetActiveStep()
    if not step then return {} end
    local lines = {}
    local said = Engine.DescribeStep and Engine:DescribeStep(step)
    if said then lines[#lines + 1] = (L["Step shown: #%d %s"]):format(idx or 0, said) end
    if Engine.GetNoteLines then
        for _, l in ipairs(Engine:GetNoteLines(step, guide, idx)) do
            -- Colour codes don't help in a pasted report.
            local plain = Engine.PlainText and Engine.PlainText(l) or l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            lines[#lines + 1] = "  " .. plain:gsub("\n", " / ")
        end
    end
    return lines
end

function Bug:Open()
    if Engine.OpenBugReport then Engine.OpenBugReport() end
end

function Bug:Create()
    if self.button then return self.button end
    local anchor = Engine.trackerExportButton
    if not anchor or not Engine.CreateGlassButton then return nil end
    -- A child of the Export button, so compact mode hides it too.
    local btn = Engine.CreateGlassButton(anchor, 18, 20, "!")
    btn:SetPoint("LEFT", anchor, "RIGHT", 3, 0)
    btn:SetScript("OnClick", function() Bug:Open() end)
    btn:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:SetText(L["Something wrong?"])
        GameTooltip:AddLine(L["Opens a report about this step to copy and send us."], 0.9, 0.9, 0.9, true)
        if Engine.Feedback then GameTooltip:AddLine(L["Right-click: note how this step was."], 0.9, 0.9, 0.9, true) end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.button = btn
    return btn
end

Bug:Create()
-- The classic tracker is made the first time it is used (UI.lua, 10.0).
if Engine.RegisterCallback then Engine:RegisterCallback("CLASSIC_TRACKER_BUILT", function() Bug:Create() end) end
