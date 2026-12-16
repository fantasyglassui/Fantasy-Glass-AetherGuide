-- AetherGuide/GlassTracker.lua
-- The Modern Glass tracker (DEV14): one charcoal surface over the classic
-- tracker's place. The classic tracker frame stays the controller of
-- position and visibility (and its buttons do the work); while Modern
-- Glass is on it waits under a hidden parent so its own look never shows
-- beside this one. With the "Modern Glass tracker" setting off, the classic
-- tracker comes back as it was. Switching only happens out of combat.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local C, G = E.ConceptA, E.GlassFrame
if not (C and G) then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local tracker, host, scroll, body, headerText, parking
local active, pendingSwitch
local upcomingOpen = true
local updateQueued
local lastStep

local function Click(part)
    local button = E.trackerParts[part]
    if button and button:IsEnabled() then button:Click() end
end

local function Travel()
    C:Show()
    C:OpenEmbedded("@travelitinerary")
end

local function Draw()
    if not tracker then return end
    local visible = active and host:IsShown() and (not E.ArrowWindow or not E.ArrowWindow:ArrowOnly())
    tracker:SetShown(visible)
    if not visible then return end
    local step, index, guide = C:Active()
    if lastStep ~= step then
        scroll:SetVerticalScroll(0)
        lastStep = step
    end
    G.Opacity(tracker, C:Contrast() and 1 or .94)
    local snap = C:TrackerSnapshot()
    local width = tracker:GetWidth() - 28
    local y = 0
    G.Reset(body)
    local location
    if step and step.zoneMapId and C_Map and C_Map.GetMapInfo then
        local info = C.U.Safe(C_Map.GetMapInfo, step.zoneMapId)
        location = info and info.name
    end
    local header = location or (guide and guide.title) or L["Select a Guide..."]
    headerText:SetText(header)
    local title = step and E.TrackerPill.title:GetText() or guide and L["Route complete"] or L["No active guide selected."]
    y = G.Line(body, title, 0, y, width, 20)
    local instructions = snap and snap.primary
    if not instructions or instructions == "" then
        instructions = step and (E.GetStepNote and E:GetStepNote(step, guide, index) or step.note)
    end
    if instructions and instructions ~= "" and instructions ~= title then y = G.Line(body, instructions, 0, y, width, 13, "muted") end
    if snap then
        local providers = snap.criticalProviders or {}
        local evidence
        for index, warning in ipairs(snap.critical) do
            if providers[index] == "dangerEvidence" then evidence = warning; break end
        end
        if evidence then y = G.Line(body, evidence, 0, y, width, 12, "warning") end
        for index, warning in ipairs(snap.critical) do
            local id = providers[index]
            if evidence and id == "dangerEvidence" then
                warning = nil
            elseif evidence and id == "stepDanger" and E.StepDanger then
                warning = E.StepDanger:Line(step, true)
            end
            if warning then y = G.Line(body, warning, 0, y, width, 12, "warning") end
        end
    end
    local objectives = C.ObjectiveRows(step)
    for _, row in ipairs(objectives or {}) do
        local count = row.have and row.need and ("%d / %d"):format(row.have, row.need)
        local countWidth = count and 61 or 0
        if count then G.Line(body, count, width - countWidth, y, countWidth, 13) end
        y = G.Line(body, row.label, 0, y, width - countWidth, 13)
        if row.progress then y = G.Progress(body, row.progress, 0, y, width) end
    end
    if step then
        local arrival, direction = C:TravelContext(step)
        if arrival then
            y = G.Rule(body, 0, y + 3, width)
            local actionY = y + 2
            y = G.Line(body, direction or L["Travel"], 0, y, width - 116, 14)
            y = G.Line(body, arrival, 0, y, width - 116, 12, "muted")
            y = math.max(y, G.Action(body, L["Travel details"], Travel, width - 109, actionY, 109))
        end
    end
    local steps = C:Steps(guide, index + 1, 5)
    if step and #steps > 0 then
        y = G.Rule(body, 0, y + 3, width)
        y = G.Action(body, L["Upcoming"] .. ("   ·   %d"):format(#steps), function()
            upcomingOpen = not upcomingOpen
            Draw()
        end, 0, y, width)
        if upcomingOpen then
            for i = 1, math.min(2, #steps) do
                if i > 1 then y = G.Rule(body, 6, y, width - 12) end
                y = G.Line(body, C.Describe(steps[i].step), 9, y + 1, width - 9, 13)
            end
        end
    end
    body:SetSize(width, math.max(y, 1))
    local screenRoom = math.max(160, math.min(540, (tracker:GetTop() or UIParent:GetHeight()) - 12))
    tracker:SetHeight(math.min(y + 83, screenRoom))
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), scroll:GetVerticalScrollRange()))
end

local function Queue()
    if updateQueued then return end
    updateQueued = true
    C_Timer.After(0, function() updateQueued = false; Draw() end)
end

-- While Modern Glass draws the tracker, the Concept A styling of the
-- classic frame stands aside; with it off, that code runs as before (it
-- puts the theme's look back).
-- (Also before the Glass tracker is built at ENGINE_READY: the Concept A
-- body would otherwise be built once at login for nothing.)
local base = { StyleTracker = C.StyleTracker, LayoutTracker = C.LayoutTracker,
    ReflowTracker = C.ReflowTracker, TrackerPreview = C.TrackerPreview }
local function GlassOwns() return active or C.TrackerEnabled() == true end
C.StyleTracker = function(self, ...) if GlassOwns() then return end; if base.StyleTracker then return base.StyleTracker(self, ...) end end
C.LayoutTracker = function(self, ...) if GlassOwns() then return end; if base.LayoutTracker then return base.LayoutTracker(self, ...) end end
C.ReflowTracker = function(self, ...) if GlassOwns() then return Queue() end; if base.ReflowTracker then return base.ReflowTracker(self, ...) end end
C.TrackerPreview = function(self, ...) if GlassOwns() then return Queue() end; if base.TrackerPreview then return base.TrackerPreview(self, ...) end end

-- Is the Modern Glass tracker the one on screen?
function C:GlassTrackerActive() return active == true end

-- Follow the "Modern Glass tracker" setting. The classic frame keeps the
-- position and visibility: a hidden parent keeps its chrome and mouse
-- targets from coming back when a profile, compact mode or a skin updates
-- its children. Reparenting waits for the end of a fight.
function C:GlassTrackerSwitch()
    if not (tracker and host) then return end
    local want = C.TrackerEnabled() == true
    if want == active then pendingSwitch = nil; return end
    if C.U and C.U.Fighting and C.U.Fighting() then pendingSwitch = true; return end
    pendingSwitch = nil
    active = want
    host:SetParent(want and parking or UIParent)
    if not want then tracker:Hide() end
    if E.ArrowWindow and E.ArrowWindow.Sync then E.ArrowWindow:Sync() end
    Queue()
end

E:RegisterCallback("ENGINE_READY", function()
    if tracker or not (E.trackerParts and E.trackerParts.frame) then return end
    host = E.trackerParts.frame
    parking = CreateFrame("Frame", nil, UIParent)
    parking:Hide()
    -- Its own OnShow and OnHide scripts do not run under a hidden parent.
    -- The separate arrow still shares the tracker visibility state.
    local function VisibilityChanged()
        if E.ArrowWindow then E.ArrowWindow:Sync() end
        Queue()
    end
    tracker = G.Surface(UIParent, .89)
    tracker:SetFrameStrata("MEDIUM")
    tracker:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    tracker:SetSize(322, 150)
    tracker:SetClampedToScreen(true)
    tracker:EnableMouse(true)
    tracker:RegisterForDrag("LeftButton")
    tracker:SetScript("OnDragStart", function()
        if not InCombatLockdown() and not (AetherGuideDB and AetherGuideDB.locked) then
            tracker:SetMovable(true)
            tracker:StartMoving()
            tracker.glassMoving = true
        end
    end)
    tracker:SetScript("OnDragStop", function()
        if not tracker.glassMoving then return end
        tracker.glassMoving = nil
        tracker:StopMovingOrSizing()
        local point, _, relPoint, x, y = tracker:GetPoint()
        host:ClearAllPoints()
        host:SetPoint(point, UIParent, relPoint, x, y)
        if AetherGuideDB then AetherGuideDB.point = { point, "UIParent", relPoint, x, y } end
        tracker:ClearAllPoints()
        tracker:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
        Draw()
    end)
    local settings = G.Button(tracker)
    settings:SetSize(25, 25)
    settings:SetPoint("TOPRIGHT", -13, -7)
    G.Label(settings, "", function() E:ShowSettingsSection() end, false, L["Settings"])
    local icon = settings:CreateTexture(nil, "ARTWORK")
    icon:SetSize(19, 19)
    icon:SetPoint("CENTER")
    C:Icon(icon, "settings", "INV_Misc_Gear_01")

    headerText = G.Text(tracker, 12, "muted")
    headerText:SetPoint("TOPLEFT", 14, -14)
    headerText:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", -46, -14)
    headerText:SetWordWrap(false)
    local divider = G.Fill(tracker, "ARTWORK", { .78, .89, .95, .19 })
    divider:ClearAllPoints()
    divider:SetPoint("TOPLEFT", 14, -35)
    divider:SetPoint("TOPRIGHT", -14, -35)
    divider:SetHeight(1)

    scroll, body = G.Scroll(tracker)
    scroll:SetPoint("TOPLEFT", 14, -43)
    scroll:SetPoint("BOTTOMRIGHT", -14, 40)
    local actions = {
        { L["Back"], "prevButton" },
        { L["Skip"], "skipButton" },
        { L["Undo Skip"], "undoSkipButton" },
        { L["Next"], "nextButton" },
    }
    local gap = 6
    local width = (tracker:GetWidth() - 28 - gap * (#actions - 1) - 96) / 3
    local x = 14
    for i, action in ipairs(actions) do
        local button = G.Button(tracker)
        local buttonWidth = i == 3 and 96 or width
        button:SetSize(buttonWidth, 24)
        button:SetPoint("BOTTOMLEFT", x, 9)
        x = x + buttonWidth + gap
        button.label:SetJustifyH("CENTER")
        G.Label(button, action[1], function() Click(action[2]) end, i == #actions)
    end
    hooksecurefunc(host, "Show", VisibilityChanged)
    hooksecurefunc(host, "Hide", VisibilityChanged)
    hooksecurefunc(host, "SetShown", VisibilityChanged)
    tracker:Hide()
    C:GlassTrackerSwitch()
end)

E:OnGameEvent("PLAYER_REGEN_ENABLED", "GlassTracker", function()
    if pendingSwitch then C:GlassTrackerSwitch() end
end)

for _, event in ipairs({ "STEP_CHANGED", "GUIDE_COMPLETED", "TRACKER_NOTES",
    "TRACKER_LAYOUT_CHANGED", "NAVIGATION_CONTEXT_CHANGED", "SETTING_CHANGED" }) do
    E:RegisterCallback(event, Queue)
end
