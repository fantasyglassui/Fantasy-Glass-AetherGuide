-- AetherGuide/Feedback.lua
-- Feedback button (roadmap 4.0): a quick "this step was great" or "this step
-- was bad" note. It's kept on this computer with your other AetherGuide data
-- and printed in your bug report (/ag bug), so you can paste it to us when
-- you send one. Nothing is ever sent by itself.
--   * Right-click the tracker's "!" button, or type /ag rate, for the
--     little window; /ag rate great <note> or /ag rate bad <note> saves straight away.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local FB = {}
Engine.Feedback = FB
FB.KEEP = 20       -- notes kept, newest last
FB.MAX_NOTE = 140

local function List()
    if not AetherGuideDB then return {} end
    if type(AetherGuideDB.stepFeedback) ~= "table" then AetherGuideDB.stepFeedback = {} end
    return AetherGuideDB.stepFeedback
end
FB.List = List

local function Now() return time and time() or os.time() end

-- Save a note about the step in focus. kind: "great" or "bad".
-- Returns the entry, or nil and why.
function FB:Rate(kind, note)
    if kind ~= "great" and kind ~= "bad" then return nil, "kind" end
    local step, idx, guide = Engine:GetActiveStep()
    if not (step and guide) then return nil, "nostep" end
    note = tostring(note or ""):gsub("[\r\n|]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if #note > self.MAX_NOTE then note = note:sub(1, self.MAX_NOTE) end
    local said = Engine.DescribeStep and Engine:DescribeStep(step) or tostring(step.action)
    local entry = { kind = kind, note = note ~= "" and note or nil, guide = guide.id, step = idx,
        what = Engine.PlainText and Engine.PlainText(said) or said, at = Now() }
    local list = List()
    list[#list + 1] = entry
    while #list > self.KEEP do table.remove(list, 1) end
    return entry
end

-- Lines for the bug report. Pure apart from the saved list.
function FB:ReportLines()
    local list = List()
    if #list == 0 then return {} end
    local lines = { "Your step notes (saved on your computer, newest last):" }
    for _, e in ipairs(list) do
        local when = Engine.Dates and Engine.Dates:Date(e.at) or ""
        lines[#lines + 1] = ("  [%s] %s step %s (%s)%s %s"):format(e.kind == "great" and "great" or "bad",
            tostring(e.guide), tostring(e.step), tostring(e.what or ""), e.note and (": " .. e.note) or "", when)
    end
    return lines
end

function FB:Clear()
    if AetherGuideDB then AetherGuideDB.stepFeedback = nil end
end

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function FB:Saved(entry, why)
    if not entry then
        Say(why == "nostep" and L["there's no step to rate. Pick a guide first."]
            or L["say great or bad: /ag rate great <note> or /ag rate bad <note>."])
        return
    end
    Say(L["noted. It's saved on this computer and shows in /ag bug, so you can send it with a report. Nothing is sent by itself."])
end

---------------------------------------------------------------------------
-- The little window
---------------------------------------------------------------------------
function FB:Window()
    if self.frame then return self.frame end
    if not (CreateFrame and UIParent and Engine.CreateGlassButton) then return nil end
    local f = CreateFrame("Frame", "AetherGuideFeedback", UIParent, "BackdropTemplate")
    f:SetSize(300, 116)
    f:SetPoint("CENTER", 0, 120)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(f, 0.95) end
    if Engine.RoundGlass then Engine.RoundGlass(f, 10) end
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideFeedback") end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText(L["How was this step?"])
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 12, -28)
    hint:SetPoint("RIGHT", -12, 0)
    hint:SetJustifyH("LEFT")
    hint:SetText(L["Saved with your bug report. Nothing is sent."])

    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(270, 20)
    box:SetPoint("TOPLEFT", 16, -48)
    box:SetAutoFocus(false)
    box:SetMaxLetters(self.MAX_NOTE)
    box:SetScript("OnEscapePressed", function(b) b:ClearFocus(); f:Hide() end)
    f.box = box

    local function Save(kind)
        local entry, why = FB:Rate(kind, box:GetText())
        FB:Saved(entry, why)
        box:SetText("")
        f:Hide()
    end
    local great = Engine.CreateGlassButton(f, 80, 22, L["Great"])
    great:SetPoint("BOTTOMLEFT", 12, 10)
    great:SetScript("OnClick", function() Save("great") end)
    local bad = Engine.CreateGlassButton(f, 80, 22, L["Bad"])
    bad:SetPoint("LEFT", great, "RIGHT", 6, 0)
    bad:SetScript("OnClick", function() Save("bad") end)
    local report = Engine.CreateGlassButton(f, 100, 22, L["Bug report"])
    report:SetPoint("BOTTOMRIGHT", -12, 10)
    report:SetScript("OnClick", function()
        f:Hide()
        if Engine.OpenBugReport then Engine.OpenBugReport() end
    end)
    f.great, f.bad, f.report = great, bad, report
    self.frame = f
    return f
end

function FB:Open()
    local f = self:Window()
    if f then f:Show() end
    return f
end

-- Right-click on the tracker's "!" opens the window (left-click still opens the report).
function FB:HookBugButton()
    local btn = Engine.BugButton and Engine.BugButton.button
    if not btn or btn.agFeedback then return end
    btn.agFeedback = true
    if btn.RegisterForClicks then btn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    local old = btn.GetScript and btn:GetScript("OnClick") or (btn.scripts and btn.scripts.OnClick)
    btn:SetScript("OnClick", function(b, button, ...)
        if button == "RightButton" then return FB:Open() end
        if old then return old(b, button, ...) end
    end)
end

Engine:RegisterSlash("rate", function(rest)
    local kind, note = (rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    kind = (kind or ""):lower()
    if kind == "" then FB:Open(); return end
    if kind == "good" then kind = "great" end
    FB:Saved(FB:Rate(kind, note))
end, L["note that this step was great or bad (saved with /ag bug, never sent)"])

FB:HookBugButton()
