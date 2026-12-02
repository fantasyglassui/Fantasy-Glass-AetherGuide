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
            lines[#lines + 1] = "  " .. l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " / ")
        end
    end
    return lines
end

-- Add the step lines to the report, after the "Step:" line (or at the end).
local baseReport = Engine.BuildBugReport
if baseReport then
    function Engine:BuildBugReport(...)
        local report = baseReport(self, ...)
        local ok, extra = pcall(Bug.StepLines, Bug)
        if not ok or type(extra) ~= "table" or #extra == 0 then return report end
        local out, placed = {}, false
        for line in (report .. "\n"):gmatch("(.-)\n") do
            out[#out + 1] = line
            if not placed and line:find("^Step: ") then
                for _, e in ipairs(extra) do out[#out + 1] = e end
                placed = true
            end
        end
        if not placed then for _, e in ipairs(extra) do out[#out + 1] = e end end
        return table.concat(out, "\n")
    end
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
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.button = btn
    return btn
end

Bug:Create()
