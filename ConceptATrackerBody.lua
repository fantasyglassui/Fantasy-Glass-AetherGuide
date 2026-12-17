-- AetherGuide/ConceptATrackerBody.lua
-- Concept A: the tracker's body in sections (development overlay 8). With
-- the Concept A tracker on (not compact), the space between the step pill
-- and the tracker's buttons scrolls and holds, top to bottom:
--
--   the step's own instructions (and the objectives),
--   the warnings (the danger lines), also in a bar under the pill that
--     stays put however far you scroll, in a fight and in minimal mode too,
--   the next steps as rows (they take the place of the small step buttons
--     above the tracker's buttons while this body shows; the buttons come
--     back when it goes),
--   "More information": the other note lines, in folding groups by which
--     feature wrote them (route, quests, bags, professions, reputation, pace,
--     the rest), with the route map in the route group.
--
-- The lines come from TRACKER_NOTES (UI.lua): the note's main text and the
-- feature lines with their ids (.providers) and danger marks (.critical),
-- before the layout trims them, and in minimal mode the whole list (.all).
-- Lines are sorted by the id of the feature that wrote them, never by
-- reading their (translated) words. The tracker's own note and objectives
-- stay where they are, see-through, and come back as they were when the
-- body goes (Concept A off, compact, or nothing to show).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Str, Finite, Clamp, Setting = U.Safe, U.Str, U.Finite, U.Clamp, U.Setting
local Fighting = U.Fighting
local P = C.Palette

---------------------------------------------------------------------------
-- Which feature line goes where (by the id it was registered with)
---------------------------------------------------------------------------
C.TRACKER_GROUPS = {
    { "route", L["Route preview"] }, { "quests", L["Quests"] }, { "prep", L["Bags and supplies"] },
    { "profession", L["Profession side task"] }, { "reputation", L["Reputation"] }, { "analytics", L["Pace and progress"] },
    { "other", L["More tips"] },
}

-- Warnings: the engine's danger lines (CRITICAL_NOTE_LINES) and these
-- safety lines besides. Always shown.
C.SAFETY_LINES = {}
for _, id in ipairs({ "danger", "stepDanger", "patrolWarning", "hardcoreProfile", "safeWayOut", "dangerAhead",
    "dangerEvidence", "saferChoice", "referenceRisk", "riskReward", "death", "deathSkip", "hardcoreTravel",
    "escapePrep", "guardianChains", "guardianPrep", "recoveryRoute", "safeLevel", "safeSpot", "breath",
    "combatElite", "escortReady", "readinessCheck", "groupSize", "stepMistakes", "wrongWay", "dataConfidence",
    "stepConfidence" }) do
    C.SAFETY_LINES[id] = true
end

-- The other lines by group; an id not listed here goes to "other".
C.NOTE_GROUP = {}
for group, ids in pairs({
    route = { "travelHandoff", "campaignRecovery", "backOnRoute", "boatTimes", "caveEntrances", "flightNearby", "flightTime", "floorHints", "gpsTurn",
        "hearthWait", "returnToRoute", "routeAdvice", "routeRecording", "smartDetours", "stuck", "swimShortcut",
        "timeToStep", "walkOrFly", "wanderingNpcs", "waterTips", "zoneCrowds" },
    quests = { "catchUp", "escortHelper", "handInPreview", "hiddenQuest", "itemStart", "killSpot", "levelCheck",
        "logSpaceWarning", "missedQuest", "questBank", "questChain", "questCombos", "questConflicts", "questFailed",
        "questBuy", "questLearn", "questStory", "questSummary", "questTimers", "rewardForecast", "timedQuest", "turnInBatch",
        "stepTips", "stepContextHelp", "stepGlossary" },
    prep = { "bags", "bindAdvice", "departure", "durabilityForecast", "gearCheck", "logisticsVendor", "repair",
        "runningLow", "shopping", "suppliesAmmo", "suppliesFood", "vendorStock", "weaponSkills", "raidChecklist",
        "dungeonBriefing" },
    profession = { "craftProject", "craftQueue", "farmOpportunity", "gatheringDetours", "makeOrBuy", "profAlts",
        "profCost", "profMaterials", "profStock", "professionPlan", "recipeSources", "skill", "trainingForecast" },
    reputation = { "questRep", "repGoal", "repMath", "repNextReward" },
    analytics = { "adventurePace", "classTime", "pace", "questXpRate", "rested", "restedPlan", "routeProfit" },
}) do
    for _, id in ipairs(ids) do C.NOTE_GROUP[id] = group end
end

function C.IsSafetyLine(id)
    if type(id) ~= "string" then return false end
    return C.SAFETY_LINES[id] == true or (type(E.CRITICAL_NOTE_LINES) == "table" and E.CRITICAL_NOTE_LINES[id] == true)
end

-- The note in sections: { primary, critical = { lines }, groups = { id =
-- { lines } }, count }. lines: as TRACKER_NOTES gives it (its .all first
-- when there is one). minimal: the warnings only. Pure.
function C.SplitTrackerNotes(primary, lines, minimal)
    local out = { primary = type(primary) == "string" and primary or "", critical = {}, criticalProviders = {}, groups = {}, count = 0 }
    for _, g in ipairs(C.TRACKER_GROUPS) do out.groups[g[1]] = {} end
    if type(lines) ~= "table" then return out end
    if type(lines.all) == "table" then lines = lines.all end
    local ids = type(lines.providers) == "table" and lines.providers or {}
    local crit = type(lines.critical) == "table" and lines.critical or {}
    local said = {}
    for j, line in ipairs(lines) do
        if type(line) == "string" and line ~= "" then
            local id = ids[j]
            if crit[j] or C.IsSafetyLine(id) then
                -- The same warning from two features shows once.
                if not said[line] then
                    said[line] = true
                    out.critical[#out.critical + 1] = line
                    out.criticalProviders[#out.critical] = id
                end
            elseif not minimal then
                local list = out.groups[C.NOTE_GROUP[id] or "other"]
                list[#list + 1] = line
                out.count = out.count + 1
            end
        end
    end
    return out
end

-- Minimal: the engine's minimal mode or the minimal tracker density.
function C:TrackerMinimal()
    return Setting("minimalMode") == true or C.Density() == "minimal"
end

-- The last TRACKER_NOTES: kept as it came (cheap); sorted when drawn.
function C:CaptureTrackerNotes(step, primary, lines)
    local old = self.trackerNotes
    if type(step) ~= "table" then
        self.trackerNotes = nil
        if old and self.trackerBodyActive then self:ReflowTracker() end
        return
    end
    self.trackerNotes = { step = step, primary = primary, lines = lines }
    if self.stackActive then self:ReflowTracker() end
end
E:RegisterCallback("TRACKER_NOTES", function(step, primary, lines) C:CaptureTrackerNotes(step, primary, lines) end)

-- The sections for the current step, or nil when the notes are for another one.
function C:TrackerSnapshot()
    local n = self.trackerNotes
    local step, i, g = self:Active()
    if not (n and step and n.step == step) then return nil end
    local snap = C.SplitTrackerNotes(n.primary, n.lines, self:TrackerMinimal())
    snap.step, snap.index, snap.guide = step, i, g
    return snap
end

function C:UsesStructuredTracker()
    return self.trackerBodyActive == true and self.TrackerEnabled() and not (AetherGuideDB and AetherGuideDB.compact)
end

-- The engine's slot (UI.lua): the next-step buttons stay hidden while the
-- body shows the next steps as rows.
E.TrackerChipsReplaced = function() return C:UsesStructuredTracker() end

---------------------------------------------------------------------------
-- Building (once) and drawing the body
---------------------------------------------------------------------------
C.BODY_UPCOMING = 5
C.BODY_MIN_HEIGHT, C.BODY_MAX_HEIGHT, C.BODY_SMALLEST = 225, 520, 185
-- Above the body: the header and pill; the chapter card adds a measured
-- 50px offset. The scroll area ends above the 22px button row.
C.BODY_TOP, C.BODY_BOTTOM, C.WARNING_BAR = 84, 42, 38
C.CHAPTER_HEIGHT, C.CHAPTER_ROOM = 62, 392
C.CHAPTER_PILL_OFFSET = 50
-- The full-width chapter progress strip keeps its label above the bar;
-- on narrow trackers the artwork yields to the guide title and counts.
function C.ChapterLayout(frameWidth, wantsArt)
    local w = math.max(100, Finite(frameWidth) or 392)
    local art = wantsArt == true and w >= 340
    local left = art and 82 or 10
    return { art = art, left = left, barWidth = math.max(12, w - 16 - left - 10) }
end

-- The tracker's height for content this tall, at most what the screen has
-- room for (between 185 and 520). Pure.
function C.BodyHeightFor(content, warned, screenRoom, chapter)
    local cap = math.max(C.BODY_SMALLEST, math.min(C.BODY_MAX_HEIGHT, math.floor(Finite(screenRoom) or C.BODY_MAX_HEIGHT)))
    local need = C.BODY_TOP + (chapter and C.CHAPTER_PILL_OFFSET or 0) + (warned and C.WARNING_BAR + 11 or 6) + (Finite(content) or 0) + C.BODY_BOTTOM
    return math.min(cap, math.max(C.BODY_MIN_HEIGHT, math.ceil(need)))
end

-- How tall a text is at this width (the game measures it; else a guess
-- from the letters, for clients and tests without measuring).
function C.TextHeight(fs, value, width, size)
    value = type(value) == "string" and value or ""
    width = math.max(40, Finite(width) or 40)
    size = math.max(8, math.min(32, Finite(size) or 13))
    if fs:GetText() ~= value then fs:SetText(value) end
    fs:SetWidth(width)
    fs:SetWordWrap(true)
    if value == "" then return 0 end
    local h = Finite(Safe(fs.GetStringHeight, fs))
    if h and h > 0 then return math.ceil(h) + 3 end
    local lines = 0
    for line in (value .. "\n"):gmatch("(.-)\n") do
        lines = lines + math.max(1, math.ceil(#line / math.max(8, math.floor(width / (size * 0.53)))))
    end
    return math.ceil(lines * size * 1.15) + 3
end

local function Section(parent, heading, color)
    local f = U.Panel(parent, "panel")
    f.head = U.Text(f, 13, color or "gold")
    f.head:SetPoint("TOPLEFT", 10, -8)
    f.head:SetPoint("TOPRIGHT", -10, -8)
    f.head:SetText(heading)
    f.detail = U.Text(f, 13, "text")
    f.detail:SetPoint("TOPLEFT", 10, -28)
    f.detail:SetWordWrap(true)
    return f
end

local function LeftLabel(b, inset)
    if not b.label then return end
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", inset or 10, 0)
    b.label:SetPoint("RIGHT", -(inset or 10), 0)
    b.label:SetJustifyH("LEFT")
    b.label:SetWordWrap(false)
end

function C:BuildTrackerBody(p)
    if self.trackerBody then return self.trackerBody end
    local b = { groups = {}, upcoming = {} }
    self.trackerBody = b
    -- The chapter header: the guide's picture, its name (the tracker's own
    -- guide button, moved in here) and its progress.
    local title = U.Panel(p.frame, "panel")
    b.title = title
    title:SetPoint("TOPLEFT", 8, -5)
    title:SetPoint("TOPRIGHT", -8, -5)
    title:SetHeight(24)
    title.mark = title:CreateTexture(nil, "ARTWORK")
    title.mark:SetSize(19, 19)
    title.mark:SetPoint("LEFT", 5, 0)
    title.mark:SetTexture(C.ART_CREST)
    title.label = U.Text(title, 13, "gold")
    title.label:SetPoint("LEFT", 28, 0)
    title.label:SetText(L["AetherGuide tracker"])
    title:Hide()
    local head = U.Panel(p.frame, "panel")
    b.chapter = head
    head:SetPoint("TOPLEFT", 8, -31)
    head:SetPoint("TOPRIGHT", -8, -31)
    head:SetHeight(C.CHAPTER_HEIGHT)
    head.art = head:CreateTexture(nil, "BACKGROUND", nil, 0)
    head.art:SetPoint("TOPLEFT", 5, -5)
    head.art:SetSize(70, 52)
    head.art:SetTexture(C.ART_GUIDE)
    head.art:SetTexCoord(0.06, 0.94, 0.02, 0.98)
    head.kicker = U.Text(head, 10, "gold")
    head.kicker:SetText(L["Current chapter"])
    head.caption = U.Text(head, 11, "text")
    head.caption:SetJustifyH("LEFT")
    head.caption:SetWordWrap(false)
    if head.caption.SetMaxLines then head.caption:SetMaxLines(1) end
    head.track = head:CreateTexture(nil, "ARTWORK")
    head.track:SetColorTexture(0.03, 0.05, 0.10, 1)
    head.track:SetHeight(5)
    head.fill = head:CreateTexture(nil, "OVERLAY")
    head.fill:SetHeight(5)
    head.fill:SetPoint("LEFT", head.track, "LEFT")
    head:Hide()
    local scroll = CreateFrame("ScrollFrame", nil, p.frame, "UIPanelScrollFrameTemplate")
    b.scroll = scroll
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(w, delta)
        local range = Finite(Safe(w.GetVerticalScrollRange, w)) or 0
        w:SetVerticalScroll(Clamp((Finite(Safe(w.GetVerticalScroll, w)) or 0) - delta * 38, 0, range))
    end)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(280, 100)
    scroll:SetScrollChild(child)
    b.child = child
    b.primary = Section(child, L["Current objective"])
    b.primary.badge = U.Panel(b.primary, "panel")
    b.primary.badge:SetPoint("TOPRIGHT", -8, -5)
    b.primary.badge:SetSize(90, 20)
    b.primary.badge.label = U.Text(b.primary.badge, 10, "gold")
    b.primary.badge.label:SetPoint("LEFT", 4, 0)
    b.primary.badge.label:SetPoint("RIGHT", -4, 0)
    b.primary.badge.label:SetJustifyH("CENTER")
    b.primary.badge.label:SetWordWrap(false)
    b.primary.badge:Hide()
    b.primary.recover = U.Button(b.primary, L["Recover this step"], function()
        if Fighting() then return end
        C:OpenEmbedded(b.primary.recover.page, b.primary.recover.pageTitle)
        if not C:IsShown() then C:Show() end
    end)
    b.primary.travel = U.Text(b.primary, 12, "muted")
    b.primary.travel:SetWordWrap(true)
    b.primary.travel:Hide()
    b.primary.recover:SetHeight(23)
    b.primary.recover:Hide()
    b.primary.objectives = U.Text(b.primary, 12, "muted")
    b.primary.objectives:SetWordWrap(true)
    -- Guided mode: one row per quest objective with its count (made once).
    b.objectiveRows = {}
    for j = 1, C.MAX_OBJECTIVES do
        local r = CreateFrame("Frame", nil, b.primary)
        r.label = U.Text(r, 12, "text")
        r.label:SetPoint("TOPLEFT", 8, -4)
        r.label:SetWordWrap(true)
        r.count = U.Text(r, 12, "gold")
        r.count:SetPoint("TOPRIGHT", -8, -4)
        r.count:SetWidth(78)
        r.count:SetJustifyH("RIGHT")
        r.track = r:CreateTexture(nil, "ARTWORK")
        r.track:SetPoint("BOTTOMLEFT", 8, 3)
        r.track:SetPoint("BOTTOMRIGHT", -8, 3)
        r.track:SetHeight(4)
        r.track:SetColorTexture(0.20, 0.22, 0.36, 1)
        r.fill = r:CreateTexture(nil, "OVERLAY")
        r.fill:SetPoint("LEFT", r.track, "LEFT")
        r.fill:SetHeight(4)
        r:Hide()
        b.objectiveRows[j] = r
    end
    b.warning = Section(child, L["Danger / Risk"], "danger")
    -- The bar under the pill: the first warning, always in view; a click
    -- scrolls to all of them.
    -- A click folds or unfolds all of them (and scrolls to them).
    b.warningBar = U.Button(p.frame, "", function() C:ToggleWarnings() end, function() return b.warningFull end)
    b.warningBar:SetHeight(C.WARNING_BAR)
    if b.warningBar.label then
        b.warningBar.label:ClearAllPoints()
        b.warningBar.label:SetPoint("TOPLEFT", 10, -5)
        b.warningBar.label:SetPoint("BOTTOMRIGHT", -10, 5)
        b.warningBar.label:SetJustifyH("LEFT")
        b.warningBar.label:SetWordWrap(true)
        if b.warningBar.label.SetMaxLines then b.warningBar.label:SetMaxLines(2) end
    end
    b.up = Section(child, L["Step checklist"])
    b.up.head:ClearAllPoints()
    b.up.head:SetPoint("TOPLEFT", 10, -8)
    b.up.head:SetPoint("TOPRIGHT", -42, -8)
    b.up.detail:Hide()
    b.up.stepCount = U.Text(b.up, 11, "muted")
    b.up.stepCount:SetPoint("TOPRIGHT", -42, -8)
    b.up.stepCount:Hide()
    b.upToggle = U.Button(b.up, "-", function() C:ToggleUpcoming() end)
    b.upToggle:SetSize(26, 22)
    b.upToggle:SetPoint("TOPRIGHT", -5, -4)
    for j = 1, C.BODY_UPCOMING do
        local item = U.Button(b.up, "", nil, function(self) return self.target and C.Describe(self.target.step) or nil end)
        item:SetHeight(19)
        LeftLabel(item)
        item:SetScript("OnClick", function(self) C:JumpToUpcoming(self.target) end)
        b.upcoming[j] = item
    end
    b.master = U.Button(child, "", function()
        if Fighting() then return end
        C.trackerMasterOpen = not C:TrackerMasterOpen()
        C:ReflowTracker()
    end)
    LeftLabel(b.master)
    for _, g in ipairs(C.TRACKER_GROUPS) do
        local id = g[1]
        local f = U.Panel(child, "panel")
        f.header = U.Button(f, "", function()
            if Fighting() then return end
            C.trackerExpanded = C.trackerExpanded or {}
            local opened = C.trackerExpanded[id]
            if opened == nil then opened = id == "route" and not C.modernGlass end
            C.trackerExpanded[id] = not opened
            C:ReflowTracker()
        end)
        LeftLabel(f.header, 9)
        f.header:SetPoint("TOPLEFT", 3, -3)
        f.header:SetPoint("TOPRIGHT", -3, -3)
        f.header:SetHeight(25)
        f.detail = U.Text(f, 12, "text")
        f.detail:SetPoint("TOPLEFT", 10, -35)
        f.detail:SetWordWrap(true)
        f.label = g[2]
        b.groups[id] = f
    end
    b.progress = Section(child, L["Progress"])
    b.progress.stats = {}
    for i = 1, 3 do
        local stat = U.Text(b.progress, 11, i == 3 and "glow" or "text")
        stat:SetJustifyH("CENTER")
        stat:SetWordWrap(false)
        stat:Hide()
        b.progress.stats[i] = stat
    end
    b.progress.track = b.progress:CreateTexture(nil, "ARTWORK")
    b.progress.track:SetPoint("BOTTOMLEFT", 10, 8)
    b.progress.track:SetPoint("BOTTOMRIGHT", -10, 8)
    b.progress.track:SetHeight(5)
    b.progress.track:SetColorTexture(0.20, 0.22, 0.36, 1)
    b.progress.fill = b.progress:CreateTexture(nil, "OVERLAY")
    b.progress.fill:SetPoint("LEFT", b.progress.track, "LEFT")
    b.progress.fill:SetHeight(5)
    b.route = self:NewMap(b.groups.route)
    b.route:Hide()
    scroll:Hide()
    b.warningBar:Hide()
    return b
end

-- Go to a step from the next-step rows: only if it's still that guide's
-- step, and not in a fight.
function C:JumpToUpcoming(t)
    if not t or Fighting() then return false end
    local _, _, g = self:Active()
    if g ~= t.guide or type(g.steps) ~= "table" or g.steps[t.index] ~= t.step then return false end
    return Safe(E.JumpToStep, E, t.index) == true
end

function C:TrackerMasterOpen()
    if self.trackerMasterOpen ~= nil then return self.trackerMasterOpen == true end
    return C.Density() == "detailed" or (not self.modernGlass and self.ContextEnabled())
end

local function Tint(region, rgb)
    if region and region.SetTextColor then region:SetTextColor(rgb[1], rgb[2], rgb[3]) end
end

local function WarningText(critical, open)
    return (L["Danger ahead (%d)"]):format(#critical) .. "  ·  " .. critical[1] .. "  " .. (open and "-" or "+")
end

-- The warnings' card under the bar: open by itself when a step has more
-- than one warning (the bar shows the first); a click on the bar toggles it.
function C:ToggleWarnings()
    local b = self.trackerBody
    if Fighting() or not (b and b.warningFull) then return false end
    self.warningsOpen = not self.warningsOpen
    self:ReflowTracker()
    if self.warningsOpen and b.warningY then
        b.scroll:SetVerticalScroll(math.min(b.warningY, Finite(Safe(b.scroll.GetVerticalScrollRange, b.scroll)) or b.warningY))
    end
    return true
end

-- How many next-step rows: one in minimal density, else the tracker's
-- own setting (1 to 5); none when you turned the next steps off.
function C:UpcomingCount()
    if Setting("trackerChips") == false then return 0 end
    if C.Density() == "minimal" then return 1 end
    if self.modernGlass and C.Density() == "standard" then return 2 end
    -- Guided mode with Standard detail: its own number (two at first).
    if C.Guided() and C.Density() == "standard" then
        return math.floor(Clamp(Setting("conceptAUXUpcoming") or 2, 1, C.BODY_UPCOMING))
    end
    return math.floor(Clamp(Setting("trackerUpcoming") or (C.Density() == "detailed" and 5 or 3), 1, C.BODY_UPCOMING))
end

-- The upcoming list is secondary to the current objective and warnings.
-- Folding it is presentation-only and never changes the guide position.
function C:ToggleUpcoming()
    if Fighting() then return false end
    local folded = self.trackerUpcomingCollapsed
    if folded == nil then folded = self.modernGlass == true end
    self.trackerUpcomingCollapsed = not folded
    self:ReflowTracker()
    return true
end

-- The room the screen has for the tracker, in its own units.
local function ScreenRoom(f)
    local screen = UIParent and Finite(Safe(UIParent.GetHeight, UIParent)) or Finite(Safe(GetScreenHeight)) or 720
    local scale = Finite(Safe(f.GetEffectiveScale, f)) or 1
    local rs = UIParent and Finite(Safe(UIParent.GetEffectiveScale, UIParent)) or scale
    if scale <= 0 then scale = 1 end
    if rs <= 0 then rs = scale end
    return screen * rs / scale - 48
end

function C:RenderTrackerBody(p, snap)
    local b = self:BuildTrackerBody(p)
    local f, pill = p.frame, E.TrackerPill
    local width = math.max(100, (Finite(Safe(f.GetWidth, f)) or 392) - 44)
    local chapter = self:TrackerHeader(not self.singleTracker)
    b.child:SetWidth(width)
    local y = 0
    local function Place(w, h)
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", b.child, "TOPLEFT", 0, -y)
        w:SetSize(width, h)
        w:Show()
        y = y + h + 6
    end
    local contrast = self:Contrast()
    local white = { 1, 1, 1 }
    local color = contrast and white or P.text
    -- The step's own instructions and the objectives.
    local primary = snap.primary ~= "" and snap.primary or C.Describe(snap.step)
    self:Paint(b.primary, "panel")
    if not contrast then b.primary:SetBackdropBorderColor(P.glow[1], P.glow[2], P.glow[3], 0.85) end
    local index = Finite(snap.index)
    b.primary.head:SetText(index and index >= 1 and (L["Current objective"] .. "  ·  #" .. math.floor(index)) or L["Current objective"])
    if self.modernGlass and snap.step and snap.step.questId then
        local title = Str(Safe(E.QuestTitle, E, snap.step.questId))
        if title ~= "" then b.primary.head:SetText(title) end
    end
    if self.modernGlass then
        b.primary.head:SetWordWrap(false)
        if b.primary.head.SetMaxLines then b.primary.head:SetMaxLines(1) end
    end
    Tint(b.primary.head, contrast and white or P.gold)
    local badge = b.primary.badge
    local showBadge = width >= 244 and type(snap.step) == "table" and snap.step.questId ~= nil
    b.primary.head:ClearAllPoints()
    b.primary.head:SetPoint("TOPLEFT", 10, -8)
    b.primary.head:SetPoint("TOPRIGHT", showBadge and -106 or -10, -8)
    if showBadge then
        local objectives = C.ObjectiveRows(snap.step)
        local done = objectives and #objectives > 0
        for _, row in ipairs(objectives or {}) do done = done and row.done end
        self:Paint(badge, "panel")
        badge.label:SetText(done and L["Complete"] or L["In progress"])
        Tint(badge.label, contrast and white or (done and P.good or P.gold))
    end
    badge:SetShown(showBadge)
    Tint(b.primary.detail, color)
    local nh = C.TextHeight(b.primary.detail, primary, width - 20, 13)
    local objective = p.objectiveText and p.objectiveText:IsShown() and Str(Safe(p.objectiveText.GetText, p.objectiveText)) or ""
    local oh = 0
    b.primary.objectives:ClearAllPoints()
    b.primary.objectives:SetPoint("TOPLEFT", 10, -28 - nh - 5)
    Tint(b.primary.objectives, contrast and white or P.muted)
    local rowsShown, rowsH = self:DrawObjectiveRows(b, snap.step, width, 28 + nh + 5)
    if rowsShown then
        oh = rowsH + 5
        b.primary.objectives:Hide()
    elseif objective ~= "" then
        oh = C.TextHeight(b.primary.objectives, objective, width - 20, 12) + 5
        b.primary.objectives:Show()
    else
        b.primary.objectives:SetText("")
        b.primary.objectives:Hide()
    end
    local recovery = E.CampaignContinuity
    local showRecovery = recovery and recovery.StepRecovery and recovery:StepRecovery(snap.step, snap.guide) ~= nil
    local travel = E.Travel
    local arrival, direction
    if self.modernGlass and self.TravelContext then arrival, direction = self:TravelContext(snap.step)
    elseif travel and travel.HandoffLine then arrival = travel:HandoffLine(snap.step) end
    local showTravel = arrival ~= nil
    local inlineTravel = self.modernGlass and showTravel and not showRecovery and width >= 292
    local travelTop = 28 + nh + oh + 5
    if self.modernGlass and arrival and not showRecovery then
        if direction and primary:find(direction, 1, true) then direction = nil end
        local line = direction and (direction .. "\n" .. arrival) or arrival
        b.primary.travel:ClearAllPoints()
        b.primary.travel:SetPoint("TOPLEFT", 10, -(28 + nh + oh + 5))
        local travelHeight = C.TextHeight(b.primary.travel, line, width - (inlineTravel and 138 or 20), 12)
        oh = oh + math.max(travelHeight, inlineTravel and 23 or 0) + 5
        b.primary.travel:Show()
    else
        b.primary.travel:Hide()
    end
    local showAction = showRecovery or showTravel
    if showAction then
        local button = b.primary.recover
        button.page = showRecovery and "@steprecovery" or "@travelitinerary"
        button.pageTitle = showRecovery and L["Recover this step"] or (inlineTravel and L["Travel details"] or L["Show travel details"])
        button:SetText(button.pageTitle)
        button:ClearAllPoints()
        if inlineTravel then
            button:SetPoint("TOPLEFT", b.primary, "TOPRIGHT", -118, -travelTop)
            button:SetPoint("TOPRIGHT", -10, -travelTop)
        else
            button:SetPoint("TOPLEFT", 10, -(28 + nh + oh + 5))
            button:SetPoint("TOPRIGHT", -10, -(28 + nh + oh + 5))
        end
        self:Paint(button, "button", false)
    end
    b.primary.recover:SetShown(showAction and true or false)
    local primaryH = math.max(56, 28 + nh + oh + (showAction and not inlineTravel and 36 or 9))
    local reserved = C.BODY_TOP + (chapter and C.CHAPTER_PILL_OFFSET or 0) + C.BODY_BOTTOM
        + (#snap.critical > 0 and C.WARNING_BAR + 11 or 6)
    -- Leave room for secondary scrolling. Very long instructions or tiny
    -- screens retain the original scrollable layout rather than clipping.
    local pinned = primaryH + 48 <= math.min(C.BODY_MAX_HEIGHT, ScreenRoom(f)) - reserved
    b.primary:SetParent(pinned and f or b.child)
    if not pinned then Place(b.primary, primaryH) end
    -- The warnings.
    local warned = #snap.critical > 0
    b.warningSpace = warned
    b.warningY, b.warningFull = nil, nil
    -- New warnings (or a new step): folded to the bar, which stays.
    local sig = table.concat(snap.critical, "\n")
    if b.warnStep ~= snap.step or b.warnGuide ~= snap.guide or b.warnSig ~= sig then
        b.warnStep, b.warnGuide, b.warnSig = snap.step, snap.guide, sig
        -- Folded: the bar says the first and how many; a click shows all.
        -- Guided mode on a Hardcore character: open.
        self.warningsOpen = C.Guided() and self:Hardcore() or false
    end
    if warned then
        local all = table.concat(snap.critical, "\n")
        b.warningY, b.warningFull = y, all
        self:Paint(b.warning, "panel")
        if not contrast then b.warning:SetBackdropBorderColor(0.82, 0.32, 0.26, 0.85) end
        Tint(b.warning.head, contrast and white or P.danger)
        Tint(b.warning.detail, color)
        local h = C.TextHeight(b.warning.detail, all, width - 20, 13)
        if self.warningsOpen then Place(b.warning, math.max(55, 28 + h + 9)) else b.warning:Hide() end
        b.warningBar:ClearAllPoints()
        b.warningBar:SetPoint("TOPLEFT", pill, "BOTTOMLEFT", 4, -5)
        b.warningBar:SetPoint("TOPRIGHT", pill, "BOTTOMRIGHT", -4, -5)
        b.warningBar:SetText(WarningText(snap.critical, self.warningsOpen))
        self:Paint(b.warningBar, "button", false)
        if not contrast then b.warningBar:SetBackdropBorderColor(0.94, 0.40, 0.32, 0.95) end
        Tint(b.warningBar.label, contrast and white or P.danger)
        b.warningBar:Show()
    else
        b.warning:Hide()
        b.warningBar:Hide()
    end
    -- The next steps.
    local upcoming = self:Steps(snap.guide, (snap.index or 1) + 1, self:UpcomingCount())
    if #upcoming > 0 then
        self:Paint(b.up, "panel")
        Tint(b.up.head, contrast and white or P.gold)
        local folded = self.trackerUpcomingCollapsed == true or (self.modernGlass and self.trackerUpcomingCollapsed == nil)
        if self.modernGlass then
            b.up.head:SetText(L["Upcoming"])
            b.up.stepCount:SetText((L["%d steps"]):format(#upcoming))
            b.up.stepCount:Show()
        else
            b.up.head:SetText(L["Step checklist"] .. "  (" .. #upcoming .. ")")
            b.up.stepCount:Hide()
        end
        b.upToggle:SetText(folded and "+" or "-")
        self:Paint(b.upToggle, "button", false)
        for j, item in ipairs(b.upcoming) do
            local r = not folded and upcoming[j] or nil
            item.target = nil
            if r then
                item.target = { guide = snap.guide, index = r.index, step = r.step }
                item:ClearAllPoints()
                item:SetPoint("TOPLEFT", 7, -29 - (j - 1) * 21)
                item:SetSize(width - 14, 19)
                item:SetText(self.modernGlass and C.Describe(r.step) or ("□  " .. r.index .. "  " .. C.Describe(r.step)))
                self:Paint(item, "button", false)
                Tint(item.label, color)
                item:Show()
            else
                item:Hide()
            end
        end
        Place(b.up, folded and 33 or (33 + #upcoming * 21))
    else
        b.up:Hide()
        for _, item in ipairs(b.upcoming) do item.target = nil; item:Hide() end
    end
    -- More information: the groups, folded unless opened.
    local minimal = self:TrackerMinimal()
    local routeOn = not self.singleTracker and not minimal and self:ShowsRoute()
    local eta = ""
    -- The time left, when the chapter header took it out of the tracker's header.
    if not minimal and chapter and p.timeText then eta = Str(Safe(p.timeText.GetText, p.timeText)) end
    local hasMore = eta ~= "" or (self.modernGlass and not minimal and (routeOn or #(snap.groups.profession or {}) > 0))
    for _, group in ipairs(C.TRACKER_GROUPS) do
        local id = group[1]
        if id ~= "route" and id ~= "profession" and #(snap.groups[id] or {}) > 0 then hasMore = true end
    end
    local open = not self.singleTracker and self:TrackerMasterOpen()
    self.trackerExpanded = self.trackerExpanded or {}
    b.master:Hide()
    b.route:Hide()
    local function RenderGroup(id, show)
        local w = b.groups[id]
        local list = snap.groups[id] or {}
        if id == "analytics" and eta ~= "" then
            local copy = { eta }
            for _, v in ipairs(list) do copy[#copy + 1] = v end
            list = copy
        end
        local present = #list > 0 or (id == "route" and routeOn)
        if show and present then
            local opened = self.trackerExpanded[id] == true
            if self.trackerExpanded[id] == nil then opened = id == "route" and not self.modernGlass end
            self:Paint(w, "panel")
            w.header:SetText((opened and "−  " or "+  ") .. w.label)
            self:Paint(w.header, "button", false)
            local h = 31
            if opened then
                local detail = table.concat(list, "\n")
                Tint(w.detail, color)
                local dh = C.TextHeight(w.detail, detail, width - 20, 12)
                w.detail:SetShown(detail ~= "")
                h = h + dh + 7
                if id == "route" and routeOn then
                    b.route:ClearAllPoints()
                    b.route:SetPoint("TOPLEFT", 8, -h)
                    b.route:SetSize(width - 16, 94)
                    self:Paint(b.route, "panel")
                    self:DrawRoute(b.route, self:RoutePoints(snap.guide, snap.index), width - 36, 72)
                    b.route:Show()
                    h = h + 100
                end
            else
                w.detail:Hide()
            end
            Place(w, h)
        else
            w:Hide()
            w.detail:Hide()
        end
    end
    if hasMore and self.modernGlass and not self.singleTracker then
        b.master:SetText((open and "−  " or "+  ") .. L["More information"])
        self:Paint(b.master, "button", false)
        Place(b.master, 25)
    end
    RenderGroup("route", not minimal and (not self.modernGlass or open))
    RenderGroup("profession", not minimal and (not self.modernGlass or open))
    local share, counts = self:Progress(snap.guide)
    share = Finite(share)
    if share and not self.singleTracker and (not self.modernGlass or not chapter or open) then
        share = Clamp(share, 0, 1)
        self:Paint(b.progress, "panel")
        local level = Finite(Safe(UnitLevel, "player"))
        local stats = (level and level > 0 and (L["Level %d"]):format(level) .. "  ·  " or "")
            .. (type(counts) == "string" and counts ~= "" and counts .. "  ·  " or "")
            .. math.floor(share * 100 + 0.5) .. "%"
        local columns = width >= 244 and level and level > 0 and type(counts) == "string" and counts ~= ""
        local height = C.TextHeight(b.progress.detail, stats, width - 20, 12)
        b.progress.detail:SetShown(not columns)
        for i, stat in ipairs(b.progress.stats) do
            stat:SetShown(columns and true or false)
            if columns then
                local cell = (width - 20) / 3
                stat:ClearAllPoints()
                stat:SetPoint("TOPLEFT", 10 + (i - 1) * cell, -28)
                stat:SetWidth(cell)
                stat:SetText(i == 1 and (L["Level %d"]):format(level)
                    or i == 2 and (L["Steps %s"]):format(counts)
                    or ("%d%%"):format(math.floor(share * 100 + 0.5)))
                Tint(stat, contrast and white or (i == 3 and P.glow or P.text))
            end
        end
        if columns then height = 15 end
        b.progress.fill:SetWidth(math.max(1, (width - 20) * share))
        if contrast then b.progress.fill:SetColorTexture(1, 1, 1, 1) elseif self.modernGlass then b.progress.fill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 1) else b.progress.fill:SetTexture(C.ART_PROGRESS) end
        b.progress.fill:SetShown(share > 0)
        Place(b.progress, math.max(49, 40 + height))
    else
        b.progress:Hide()
    end
    if hasMore and not self.modernGlass then
        b.master:SetText((open and "−  " or "+  ") .. L["More information"])
        self:Paint(b.master, "button", false)
        Place(b.master, 25)
    end
    for _, group in ipairs(C.TRACKER_GROUPS) do
        local id = group[1]
        if id ~= "route" and id ~= "profession" then RenderGroup(id, open) end
    end
    b.child:SetHeight(math.max(1, y))
    b.scroll:ClearAllPoints()
    local top = warned and (C.WARNING_BAR + 11) or 6
    if pinned then
        b.primary:ClearAllPoints()
        b.primary:SetPoint("TOPLEFT", pill, "BOTTOMLEFT", 4, -top)
        b.primary:SetSize(width, primaryH)
        b.primary:Show()
        top = top + primaryH + 6
    end
    b.scroll:SetPoint("TOPLEFT", pill, "BOTTOMLEFT", 4, -top)
    b.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -26, C.BODY_BOTTOM)
    -- The tracker's height: what the sections need, never below your own size.
    local need = C.BodyHeightFor(y + (pinned and primaryH + 6 or 0), warned, ScreenRoom(f), chapter)
    local o = self.stackOriginal or {}
    local now = Finite(f:GetHeight()) or need
    if self.stackAutoHeight and math.abs(now - self.stackAutoHeight) > 0.5 then o.height = now end
    local target = math.max(o.height or 0, need)
    if math.abs(now - target) > 0.5 then f:SetHeight(target) end
    self.stackAutoHeight = target
    b.scroll:Show()
    if b.scroll.UpdateScrollChildRect then b.scroll:UpdateScrollChildRect() end
    -- A new step starts at the top; the same step keeps your place.
    if b.guide ~= snap.guide or b.index ~= snap.index or b.step ~= snap.step then
        b.scroll:SetVerticalScroll(0)
        b.guide, b.index, b.step = snap.guide, snap.index, snap.step
    else
        b.scroll:SetVerticalScroll(Clamp(Finite(Safe(b.scroll.GetVerticalScroll, b.scroll)) or 0, 0,
            Finite(Safe(b.scroll.GetVerticalScrollRange, b.scroll)) or 0))
    end
    local starting = not self.trackerBodyActive
    if starting then
        self.nativeNoteAlpha = Finite(Safe(p.noteText.GetAlpha, p.noteText)) or 1
        self.nativeObjectiveAlpha = p.objectiveText and Finite(Safe(p.objectiveText.GetAlpha, p.objectiveText)) or 1
    end
    self.trackerBodyActive = true
    p.noteText:SetAlpha(0)
    if p.objectiveText then p.objectiveText:SetAlpha(0) end
    if starting then Safe(E.RefreshTrackerChips) end
end

-- A quest step's objectives, one each, from the quest log
-- (C_QuestLog.GetQuestObjectives): its words and how far you are; nil
-- when the game doesn't give them in a form that can be read.
C.MAX_OBJECTIVES = 12
function C.ObjectiveRows(step)
    if type(step) ~= "table" or step.action ~= "COMPLETE" or not Finite(step.questId) then return nil end
    local api = C_QuestLog
    local raw = api and api.GetQuestObjectives and Safe(api.GetQuestObjectives, step.questId)
    if type(raw) ~= "table" or #raw == 0 or #raw > C.MAX_OBJECTIVES then return nil end
    local out = {}
    for _, o in ipairs(raw) do
        if type(o) ~= "table" or type(U.Plain(o.text)) ~= "string" then return nil end
        local have, need = Finite(U.Plain(o.numFulfilled)), Finite(U.Plain(o.numRequired))
        if (have and have < 0) or (need and need < 0) then return nil end
        local done = U.Plain(o.finished) == true or (have ~= nil and need ~= nil and need > 0 and have >= need)
        -- The words without the count the game puts in front or behind.
        local label = Str(o.text):gsub("^%s*%d+%s*/%s*%d+%s+", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
        label = label:gsub("^%s+", ""):gsub("%s+$", "")
        if label == "" then label = L["Objective"] end
        out[#out + 1] = { label = label, done = done, have = have, need = need,
            progress = have and need and need > 0 and Clamp(have / need, 0, 1) or nil }
    end
    return out
end

-- Draws them under the instructions (guided mode); true and their height when shown.
function C:DrawObjectiveRows(b, step, width, y)
    local rows = (self.modernGlass or C.Guided()) and C.ObjectiveRows(step) or nil
    local total, contrast = 0, self:Contrast()
    for j, f in ipairs(b.objectiveRows or {}) do
        local r = rows and rows[j]
        if r then
            local w = math.max(80, width - 20)
            local count = r.need and r.need > 0 and ((r.have and tostring(r.have) or "?") .. " / " .. r.need)
                or (r.done and L["Done"] or "")
            -- Stack the counter beneath the label when the tracker is narrow.
            local narrow = w < 190
            local countWidth = math.min(78, w - 16)
            local lh = C.TextHeight(f.label, (r.done and "✓  " or "□  ") .. r.label,
                narrow and (w - 16) or (w - countWidth - 24), 12)
            f.count:ClearAllPoints()
            f.count:SetWidth(countWidth)
            if narrow then
                f.count:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -4 - lh)
            else
                f.count:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -4)
            end
            local h = math.max(26, lh + 12 + (narrow and count ~= "" and 16 or 0))
            f.count:SetText(count)
            local c = contrast and { 1, 1, 1 } or (r.done and P.good or P.text)
            f.label:SetTextColor(c[1], c[2], c[3])
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", b.primary, "TOPLEFT", 10, -(y + total))
            f:SetSize(w, h)
            f.track:SetShown(r.progress ~= nil)
            f.fill:SetShown(r.progress ~= nil and r.progress > 0)
            if r.progress then
                f.fill:SetWidth(math.max(1, (w - 16) * r.progress))
                if contrast then f.fill:SetColorTexture(1, 1, 1, 1) elseif self.modernGlass then f.fill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 1) else f.fill:SetTexture(C.ART_PROGRESS) end
            end
            f.progress = r.progress
            f:Show()
            total = total + h + 4
        else
            f:Hide()
        end
    end
    -- If the pool cannot represent all objectives, retain the original text.
    if rows and #rows > #(b.objectiveRows or {}) then
        for _, f in ipairs(b.objectiveRows or {}) do f:Hide() end
        return false, 0
    end
    return rows ~= nil, total
end

-- In a fight only the words change (the instructions and the warnings, in
-- the body and in the bar); the rest waits for the end of the fight.
function C:TrackerBodyFightText()
    local b = self.trackerBody
    if not (self.trackerBodyActive and b) then return end
    local snap = self:TrackerSnapshot()
    local step,index,guide = self:Active()
    if not snap or step~=b.step or index~=b.index or guide~=b.guide then
        -- The full layout waits for combat to end. Remove old objectives,
        -- clickable destinations and the previous step's map immediately.
        self.trackerDeferred=true
        b.primary.head:SetText(L["What to do now"])
        b.primary.objectives:SetText("")
        if b.primary.recover then b.primary.recover:Hide() end
        if b.primary.travel then b.primary.travel:Hide() end
        if b.primary.badge then b.primary.badge:Hide() end
        for _,row in ipairs(b.objectiveRows or {}) do row:Hide() end
        for _,row in ipairs(b.upcoming or {}) do row.target=nil; row:Hide() end
        b.route:Hide()
        b.chapter:Hide()
        if not snap then
            b.primary.detail:SetText(step and C.Describe(step) or "")
            b.warningFull=nil
            b.warning.detail:SetText("")
            b.warningBar:Hide()
            return
        end
    end
    local primary = snap.primary ~= "" and snap.primary or C.Describe(snap.step)
    b.primary.detail:SetText(primary)
    if #snap.critical > 0 then
        b.warningFull = table.concat(snap.critical, "\n")
        b.warning.detail:SetText(b.warningFull)
        b.warningBar:SetText(WarningText(snap.critical, self.warningsOpen))
        if b.warningSpace then
            b.warningBar:Show()
        else
            -- No bar was laid out before combat. Put the warning first in the
            -- existing instruction field instead of showing an unanchored bar.
            b.warningBar:Hide()
            b.primary.detail:SetText("|cffff8066" .. snap.critical[1] .. "|r\n" .. primary)
            self.trackerDeferred=true
        end
    else
        -- A new step without warnings: the last step's don't stay up.
        b.warningFull = nil
        b.warning.detail:SetText("")
        b.warningBar:Hide()
    end
end

-- The body away and the tracker's own note, objectives, header and
-- next-step buttons back as they were.
function C:DeactivateTrackerBody()
    local b = self.trackerBody
    if b then
        b.scroll:Hide()
        b.primary:Hide()
        b.warningBar:Hide()
        b.route:Hide()
        b.chapter:Hide()
        b.title:Hide()
    end
    if not self.trackerBodyActive then return end
    self.trackerBodyActive = false
    local p = E.trackerParts
    if p then
        if p.noteText then p.noteText:SetAlpha(self.nativeNoteAlpha or 1) end
        if p.objectiveText then p.objectiveText:SetAlpha(self.nativeObjectiveAlpha or 1) end
    end
    self.nativeNoteAlpha, self.nativeObjectiveAlpha = nil, nil
    self:TrackerHeader(false)
    Safe(E.RefreshTrackerChips)
end

-- Draw the body if it can be (Concept A tracker on, not compact, notes for
-- this step); true when drawn. Else it goes away.
function C:TrackerBodyReflow(p)
    local snap = self.stackActive and self.TrackerEnabled() and not (AetherGuideDB and AetherGuideDB.compact)
        and E.TrackerPill and p.noteText and self:TrackerSnapshot()
    if not snap then
        self:DeactivateTrackerBody()
        return false
    end
    local ok, err = pcall(self.RenderTrackerBody, self, p, snap)
    if not ok then
        self:DeactivateTrackerBody()
        if self.trackerBodyError ~= tostring(err) then
            self.trackerBodyError = tostring(err)
            U.Report("tracker body", err)
        end
        return false
    end
    self.trackerBodyError = nil
    return true
end

---------------------------------------------------------------------------
-- The chapter header while the body shows (development overlay 10): the
-- tracker's own guide button moves into it; its count, time left and
-- progress bar step aside (see-through) for the header's own progress from
-- the same numbers. Only with room on the screen (392 high) and in the
-- tracker (240 wide); else the tracker keeps its own header. Every anchor
-- and see-through is put back after.
---------------------------------------------------------------------------
local function SavePoints(r)
    local out = {}
    if not (r and r.GetNumPoints and r.GetPoint) then return out end
    for i = 1, math.min(8, Finite(r:GetNumPoints()) or 0) do out[#out + 1] = { r:GetPoint(i) } end
    return out
end

local function RestorePoints(r, points)
    if not (r and points and #points > 0) then return end
    r:ClearAllPoints()
    for _, pt in ipairs(points) do r:SetPoint(unpack(pt)) end
end

local function Alpha(r) return r and (Finite(Safe(r.GetAlpha, r)) or 1) end

-- Room for the chapter header? Pure but for the frames' sizes.
function C:ChapterFits(f)
    local screen = UIParent and Finite(Safe(UIParent.GetHeight, UIParent)) or 720
    local scale = Finite(Safe(f.GetEffectiveScale, f)) or 1
    local rs = UIParent and Finite(Safe(UIParent.GetEffectiveScale, UIParent)) or scale
    local width = (Finite(Safe(f.GetWidth, f)) or 392) - 44
    return screen * math.max(0.1, rs) / math.max(0.1, scale) >= C.CHAPTER_ROOM and width >= 240
end

-- on: the chapter header (true when shown); off: all back.
function C:TrackerHeader(on)
    local p = E.trackerParts
    local b = self.trackerBody
    local pill = E.TrackerPill
    if not (p and p.frame and p.selector and p.progressBg and p.countText and p.timeText and pill) then return false end
    if on and b and b.chapter and self:ChapterFits(p.frame) then
        if not self.headerSaved then
            self.headerSaved = { selector = SavePoints(p.selector), count = Alpha(p.countText), eta = Alpha(p.timeText),
                bar = Alpha(p.progressBg), fill = p.progressFill and Alpha(p.progressFill) }
        end
        local head = b.chapter
        local layout = C.ChapterLayout(Safe(p.frame.GetWidth, p.frame), C:ArtOn())
        local left = layout.left
        self:Paint(b.title, "panel")
        b.title.mark:SetShown(C:ArtOn())
        Tint(b.title.label, self:Contrast() and {1,1,1} or P.gold)
        b.title:Show()
        self:Paint(head, "panel")
        head.art:SetShown(layout.art)
        head.kicker:ClearAllPoints()
        head.kicker:SetPoint("TOPLEFT", left, -7)
        p.selector:ClearAllPoints()
        p.selector:SetPoint("TOPLEFT", head, "TOPLEFT", left, -18)
        p.selector:SetPoint("TOPRIGHT", head, "TOPRIGHT", -8, -23)
        p.countText:SetAlpha(0)
        p.timeText:SetAlpha(0)
        p.progressBg:SetAlpha(0)
        if p.progressFill then p.progressFill:SetAlpha(0) end
        -- The guide's own progress (Engine:GetApplicableProgress), or says it isn't known.
        local _, _, g = self:Active()
        local share, counts = self:Progress(g)
        share = Finite(share)
        if share then share = Clamp(share, 0, 1) end
        head.caption:SetText(share and ((type(counts) == "string" and counts ~= "" and counts .. "  ·  " or "") .. math.floor(share * 100 + 0.5) .. "%") or L["Progress isn't known yet."])
        Tint(head.caption, self:Contrast() and {1, 1, 1} or P.gold)
        head.caption:ClearAllPoints()
        head.caption:SetPoint("BOTTOMLEFT", left, 14)
        head.caption:SetPoint("BOTTOMRIGHT", -10, 14)
        head.track:ClearAllPoints()
        head.track:SetPoint("BOTTOMLEFT", left, 7)
        head.track:SetPoint("BOTTOMRIGHT", -10, 7)
        head.fill:SetWidth(math.max(1, layout.barWidth * (share or 0)))
        if C:Contrast() then head.fill:SetColorTexture(1, 1, 1, 1) elseif self.modernGlass then head.fill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 1) else head.fill:SetTexture(C.ART_PROGRESS) end
        head.fill:SetShown(share ~= nil and share > 0)
        head.progress = share
        head:Show()
        pill:ClearAllPoints()
        pill:SetPoint("TOPLEFT", p.frame, "TOPLEFT", 8, -44 - C.CHAPTER_PILL_OFFSET)
        pill:SetPoint("TOPRIGHT", p.frame, "TOPRIGHT", -8, -44 - C.CHAPTER_PILL_OFFSET)
        return true
    end
    if b and b.chapter then b.chapter:Hide(); b.title:Hide() end
    if self.headerSaved then
        local s = self.headerSaved
        self.headerSaved = nil
        RestorePoints(p.selector, s.selector)
        p.countText:SetAlpha(s.count)
        p.timeText:SetAlpha(s.eta)
        p.progressBg:SetAlpha(s.bar)
        if s.fill and p.progressFill then p.progressFill:SetAlpha(s.fill) end
        -- The pill back under the tracker's own header.
        if self.stackActive and not (AetherGuideDB and AetherGuideDB.compact) then
            pill:ClearAllPoints()
            pill:SetPoint("TOPLEFT", p.frame, "TOPLEFT", 8, -44)
            pill:SetPoint("TOPRIGHT", p.frame, "TOPRIGHT", -8, -44)
        end
    end
    return false
end

E:RegisterCallback("STEP_CHANGED", function() if C.stackActive then C:ReflowTracker() end end)
E:RegisterCallback("SETTING_CHANGED", function(key)
    if key == "minimalMode" or key == "trackerChips" or key == "trackerUpcoming" then C:ReflowTracker() end
end)

-- The active route is a live view. Coalesce rapid step advances and defer
-- rendering during combat. Other dashboard pages retain their refresh policy.
local function LiveRouteOpen(self)
    return self.IsShown and self:IsShown()
        and (self.embedded == "@travelitinerary" or (self.tab == "routes" and not self.embedded))
end

function C:QueueRouteRefresh()
    if self.embedded == "@travelitinerary" then self.embedRows = nil end
    if not LiveRouteOpen(self) then return end
    if Fighting() then self.routeDeferred=true; return end
    if self.routeRefreshPending then return end
    self.routeRefreshPending=true
    local function refresh()
        self.routeRefreshPending=nil
        if not LiveRouteOpen(self) then return end
        if Fighting() then self.routeDeferred=true; return end
        self.cardCache=nil
        self:Render()
    end
    if C_Timer and C_Timer.After then C_Timer.After(.15,refresh) else refresh() end
end
E:RegisterCallback("STEP_CHANGED",function() C:QueueRouteRefresh() end)
E:RegisterCallback("NAVIGATION_CONTEXT_CHANGED",function() C:QueueRouteRefresh() end)
E:OnGameEvent("PLAYER_REGEN_ENABLED","ConceptARouteRefresh",function()
    if C.routeDeferred then C.routeDeferred=nil; C:QueueRouteRefresh() end
end)

-- Terminal chapters do not emit STEP_CHANGED. Drop the previous route preview.
E:RegisterCallback("GUIDE_COMPLETED", function()
    C.cardCache = nil
    if C.TrackerPreview then C:TrackerPreview() end
    if C.stackActive then C:ReflowTracker() end
    if C.QueueHomeRefresh then C:QueueHomeRefresh() end
    C:QueueRouteRefresh()
end)
