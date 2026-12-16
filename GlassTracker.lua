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
    if C:Show() then C:OpenEmbedded("@travelitinerary") end
end

-- One warning for one risk: the step's danger rating and what your own
-- characters met there become one line ("High danger • 5 deaths in 5
-- tries"); other hazards (a patrol, an elite, Hardcore advice) keep their
-- own line, each once. Returns the lines (with the plain colour codes off)
-- and the providers they came from. Pure on its inputs but for the rating.
C.DANGER_PROVIDERS = { stepDanger = true, dangerEvidence = true }
function C.TrackerWarnings(step, critical, providers)
    local out, from, seen = {}, {}, {}
    local danger
    local SD, DE = E.StepDanger, E.DangerEvidence
    local hasDanger = false
    for j, line in ipairs(critical or {}) do
        if C.DANGER_PROVIDERS[providers and providers[j] or ""] then hasDanger = true end
    end
    if hasDanger and step and SD and SD.Rate then
        local rating, _, why = C.U.Safe(SD.Rate, SD, step)
        local word = rating == "high" and L["High danger"] or rating == "medium" and L["Some danger"] or nil
        local rec = DE and DE.StepRecord and C.U.Safe(DE.StepRecord, DE, step)
        local tries = rec and DE.Tries and DE.Tries(rec) or 0
        local evidence
        if rec and tries > 0 then
            if (rec.deaths or 0) > 1 then evidence = (L["%d deaths in %d tries"]):format(rec.deaths, tries)
            elseif rec.deaths == 1 then evidence = (L["1 death in %d tries"]):format(tries)
            elseif (rec.close or 0) > 1 then evidence = (L["%d close calls in %d tries"]):format(rec.close, tries)
            elseif rec.close == 1 then evidence = (L["1 close call in %d tries"]):format(tries) end
        end
        if word or evidence then
            local reason = evidence or (type(why) == "table" and type(why[1]) == "string" and why[1]) or nil
            danger = word and reason and (L["%s • %s"]):format(word, reason) or word or reason
        end
    end
    if danger then out[1], from[1], seen[danger] = danger, "danger", true end
    for j, line in ipairs(critical or {}) do
        local id = providers and providers[j]
        if not (danger and C.DANGER_PROVIDERS[id or ""]) then
            local plain = tostring(line):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if plain ~= "" and not seen[plain] then
                seen[plain] = true
                out[#out + 1], from[#out + 1] = plain, id
            end
        end
    end
    return out, from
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
    local record = { buttons = C.glassTrackerButtons, warnings = {}, next = {} }
    C.glassTrackerLayout = record
    -- The zone you're heading for (the step's map), else the guide.
    local location
    if step and step.zoneMapId and C_Map and C_Map.GetMapInfo then
        local info = C.U.Safe(C_Map.GetMapInfo, step.zoneMapId)
        location = info and C.U.Str(C.U.Plain(info.name))
        if location == "" then location = nil end
    end
    local header = location or (guide and guide.title) or L["Select a Guide..."]
    headerText:SetText(header)
    record.header = header
    -- The objective in the strongest type, then who it's with, then one note.
    local title = step and C.Describe(step) or guide and L["Route complete"] or L["No active guide selected."]
    y = G.Line(body, title, 0, y, width, 19)
    record.title = title
    local npc = step and C.StepNpc and C.StepNpc(step, false)
    if npc then y = G.Line(body, npc, 0, y - 2, width, 14) end
    record.npc = npc
    local instructions = snap and snap.primary
    if not instructions or instructions == "" then
        instructions = step and (E.GetStepNote and E:GetStepNote(step, guide, index) or step.note)
    end
    if instructions and instructions ~= "" and instructions ~= title then
        y = G.Line(body, instructions, 0, y, width, 12, "muted")
        record.note = instructions
    end
    -- Warnings: one line for each risk, in a tinted box.
    if snap then
        local lines = C.TrackerWarnings(step, snap.critical, snap.criticalProviders)
        for _, warning in ipairs(lines) do
            local top = y + 2
            local box = G.Take(body, "warnbox")
            local after = G.Line(body, warning, 10, top + 7, width - 20, 12, "warning")
            G.Place(box, body, 0, top, width, after - top + 1)
            y = after + 6
            record.warnings[#record.warnings + 1] = warning
        end
    end
    local objectives = C.ObjectiveRows(step)
    for _, row in ipairs(objectives or {}) do
        local count = row.have and row.need and ("%d / %d"):format(row.have, row.need)
        local countWidth = count and 61 or 0
        if count then G.Line(body, count, width - countWidth, y, countWidth, 12) end
        y = G.Line(body, row.label, 0, y, width - countWidth, 12)
        if row.progress then y = G.Progress(body, row.progress, 0, y, width) end
    end
    if step then
        local arrival, direction = C:TravelContext(step)
        if arrival then
            y = G.Rule(body, 0, y + 3, width)
            local actionY = y + 2
            y = G.Line(body, direction or L["Travel"], 0, y, width - 116, 13)
            y = G.Line(body, arrival, 0, y, width - 116, 12, "muted")
            y = math.max(y, G.Action(body, L["Travel details"], Travel, width - 109, actionY, 109))
        end
    end
    -- UP NEXT: one step.
    local steps = step and C:Steps(guide, index + 1, C.TRACKER_NEXT) or {}
    if #steps > 0 then
        y = G.Rule(body, 0, y + 3, width)
        y = G.Line(body, L["Up next"], 0, y, width, 11, "accent")
        for i = 1, #steps do
            local text = C.Describe(steps[i].step)
            y = G.Line(body, text, 0, y - 2, width, 12)
            record.next[#record.next + 1] = text
        end
    end
    body:SetSize(width, math.max(y, 1))
    local screenRoom = math.max(160, math.min(560, (tracker:GetTop() or UIParent:GetHeight()) - 12))
    tracker:SetHeight(math.min(y + 87, screenRoom))
    record.height = y + 87
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll() or 0, scroll:GetVerticalScrollRange() or 0))
end
C.TRACKER_NEXT = 1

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
    -- Settings, as a word: the tracker's own section of the settings.
    local settings = G.Button(tracker)
    settings:SetSize(76, 24)
    settings:SetPoint("TOPRIGHT", -12, -8)
    settings.label:SetJustifyH("CENTER")
    G.Label(settings, L["Settings"], function() E:ShowSettingsSection("display") end, false)
    G.FitLabel(settings)
    tracker.settings = settings
    headerText = G.Text(tracker, 12, "muted")
    headerText:SetPoint("TOPLEFT", 14, -14)
    headerText:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", -96, -14)
    headerText:SetWordWrap(false)
    local divider = G.Fill(tracker, "ARTWORK", { .78, .89, .95, .19 })
    divider:ClearAllPoints()
    divider:SetPoint("TOPLEFT", 14, -35)
    divider:SetPoint("TOPRIGHT", -14, -35)
    divider:SetHeight(1)

    scroll, body = G.Scroll(tracker)
    scroll:SetPoint("TOPLEFT", 14, -43)
    scroll:SetPoint("BOTTOMRIGHT", -14, 44)
    local actions = {
        { L["Back"], "prevButton" },
        { L["Skip"], "skipButton" },
        { L["Undo Skip"], "undoSkipButton" },
        { L["Next"], "nextButton" },
    }
    -- Back, Skip, Undo Skip and Next: their full words, Next the one blue button.
    local gap = 6
    local widths = { 58, 58, 96, 0 }
    widths[4] = tracker:GetWidth() - 28 - gap * 3 - widths[1] - widths[2] - widths[3]
    local x = 14
    C.glassTrackerButtons = {}
    for i, action in ipairs(actions) do
        local button = G.Button(tracker)
        button:SetSize(widths[i], 26)
        button:SetPoint("BOTTOMLEFT", x, 10)
        x = x + widths[i] + gap
        button.label:SetJustifyH("CENTER")
        G.Label(button, action[1], function() Click(action[2]) end, i == #actions)
        G.FitLabel(button)
        C.glassTrackerButtons[i] = { label = action[1], primary = i == #actions, button = button }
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
