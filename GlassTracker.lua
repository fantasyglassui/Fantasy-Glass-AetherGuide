-- AetherGuide/GlassTracker.lua
-- The Modern Glass tracker (DEV14): one charcoal surface over the classic
-- tracker's place. The classic tracker frame stays the controller of
-- position and visibility (and its buttons do the work); while Modern
-- Glass is on it waits under a hidden parent so its own look never shows
-- beside this one. With the "Modern Glass tracker" setting off, the classic
-- tracker comes back as it was. Switching only happens out of combat.
-- The card follows the design target: the zone and a Settings button, the
-- objective in the strongest type, the NPC, one note line, one tinted box
-- per risk, "Up next" and one step, then Back / Skip / Undo Skip / Next
-- (Next the one blue button). Its size follows the Tracker scale setting
-- (else the glass look's scale) and its text the tracker font settings.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local C, G = E.ConceptA, E.GlassFrame
if not (C and G) then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local tracker, host, scroll, body, headerText, parking, shopCard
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

-- The tracker's one note line: the first line of the step's notes that
-- says something the objective and the NPC line don't (a turn-in note that
-- only names the quest and its NPC again is left out). Colour codes off.
-- Pure but for the quest's name.
function C.TrackerNote(text, step, npc)
    if type(text) ~= "string" or text == "" then return nil end
    local quest = step and step.questId and E.QuestTitle and C.U.Safe(E.QuestTitle, E, step.questId)
    quest = type(quest) == "string" and quest ~= "" and quest or nil
    for line in (text .. "\n"):gmatch("(.-)\n") do
        local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "")
        -- The NPC's name as shown (no quotes) against the note's, quotes or not.
        local bare = C.PlainNpcName and C.PlainNpcName(plain) or plain
        local who = npc and C.PlainNpcName and C.PlainNpcName(npc) or npc
        local repeats = who and quest and bare:find(who, 1, true) and bare:find(quest, 1, true)
        if plain ~= "" and not repeats then return plain end
    end
    return nil
end

-- The tracker's size: your tracker scale (Tracker scale, else the glass
-- look's scale), its see-through (Tracker opacity).
function C.GlassTrackerScale()
    local wanted = tonumber(C.U.Setting and C.U.Setting("conceptATrackerScale"))
    if wanted and wanted > 0 then return math.max(.65, math.min(1.3, wanted)) end
    local cfg = E.GetGlassConfig and E.GetGlassConfig() or {}
    local scale = tonumber(cfg.scale)
    return scale and scale > 0 and math.max(.65, math.min(1.35, scale)) or 1
end
local function TrackerOpacity()
    if C:Contrast() then return 1 end
    local a = tonumber(C.U.Setting and C.U.Setting("conceptATrackerAlpha"))
    if a and a > 0 then return math.max(.65, math.min(1, a)) end
    return .96
end

C.GLASS_TRACKER_W = 340
-- The footer's widths: Back, Skip, Undo Skip (Next takes the rest).
C.GLASS_TRACKER_FOOTER = { 56, 56, 86 }
C.GLASS_TRACKER_TOP, C.GLASS_TRACKER_FOOT = 40, 48
C.GLASS_TRACKER_PAD = 12

-- The arrow just above the tracker (the "Arrow above the tracker" setting,
-- on by default): while the Glass tracker shows, else the arrow's own window.
function C:ArrowAboveTracker()
    return active == true and tracker ~= nil and tracker:IsShown() and E:GetSetting("glassArrowAbove") ~= false
        and not (E.ArrowWindow and E.ArrowWindow:ArrowOnly())
end
function C:DockArrow()
    local AW = E.ArrowWindow
    if not (AW and AW.Dock) then return end
    AW:Dock(self:ArrowAboveTracker() and tracker or nil)
end

-- 9.0: the zone's shopping list (ZoneShop.lua), a small card under the
-- objective: "Shopping for <zone>", the vendor items (each vendor's place
-- once) then the Auction House ones, how many each, a count of the items
-- that can't be bought, "and N more", Full list and Dismiss. Returns the y
-- under it. Never drawn in combat (the caller asks ZoneShop, which says no).
C.GLASS_SHOP_PAD = 10
local function ShopText(value, x, y, w, size, tone, weight, justify)
    local text = G.Take(shopCard, "text")
    G.SetFont(text, size, weight, true)
    text:SetTextColor(unpack(G.TONES[tone] or G.TONES.white))
    text:SetJustifyH(justify or "LEFT")
    text:SetHeight(0)
    text:SetWordWrap(true)
    text:SetText(value or "")
    G.Place(text, shopCard, x, y, w)
    local shown = text.glassSize or size
    return y + math.max(shown, G.TextHeight(text, value, w, shown))
end
local function ShopButton(label, run, x, y, w)
    local button = G.Take(shopCard, "button")
    G.Style(button, label, run, "button")
    G.SetFont(button.label, 11, "bold")
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", 8, 0)
    button.label:SetPoint("RIGHT", -6, 0)
    G.Place(button, shopCard, x, y, w, 22)
    G.FitLabel(button)
    return button
end
local function DrawShop(view, width, top, record)
    local ZS = E.ZoneShop
    local pad = C.GLASS_SHOP_PAD
    local inner = width - pad * 2
    local countW = 92
    G.Reset(shopCard)
    local y = ShopText(view.title, pad, pad, inner, 12, "white", "bold") + 6
    local shown = { title = view.title, rows = {}, places = {}, notes = {}, more = view.more }
    for _, group in ipairs(view.groups) do
        y = ShopText(G.Caps(group.label), pad, y, inner, 10, "label", "bold") + 3
        for _, row in ipairs(group.rows) do
            if row.place and group.kind == "vendor" then
                y = ShopText(row.place, pad, y, inner, 11, "muted") + 2
                shown.places[#shown.places + 1] = row.place
            end
            ShopText(row.quantity, pad + inner - countW, y, countW, 11, "accent", "bold", "RIGHT")
            y = ShopText(row.name, pad, y, inner - countW - 4, 12, "white") + 2
            shown.rows[#shown.rows + 1] = { name = row.name, quantity = row.quantity, kind = group.kind }
            if row.place and group.kind ~= "vendor" then
                y = ShopText(row.place, pad, y, inner, 11, "muted") + 2
                shown.places[#shown.places + 1] = row.place
            end
        end
        y = y + 4
    end
    for _, note in ipairs(view.notes) do
        y = ShopText(note, pad, y, inner, 11, "quiet") + 4
        shown.notes[#shown.notes + 1] = note
    end
    -- The footer: "and N more" on the left, Full list and Dismiss on the right.
    local dismissW, fullW = 64, 66
    y = y + 2
    if view.more > 0 then
        shown.moreText = (L["and %d more"]):format(view.more)
        ShopText(shown.moreText, pad, y + 4, inner - dismissW - fullW - 12, 11, "muted")
    end
    local full = ShopButton(L["Full list"], function() ZS:OpenFull() end, pad + inner - dismissW - fullW - 6, y, fullW)
    local dismiss = ShopButton(L["Dismiss"], function() ZS:Dismiss() end, pad + inner - dismissW, y, dismissW)
    shown.buttons = { { label = L["Full list"], button = full }, { label = L["Dismiss"], button = dismiss } }
    y = y + 22 + pad
    G.Place(shopCard, body, 0, top, width, y)
    shown.height = y
    record.shop = shown
    return top + y
end

local function Draw()
    if not tracker then return end
    local visible = active and host:IsShown() and (not E.ArrowWindow or not E.ArrowWindow:ArrowOnly())
    tracker:SetShown(visible)
    if not visible then C:DockArrow(); return end
    local step, index, guide = C:Active()
    if lastStep ~= step then
        scroll:SetVerticalScroll(0)
        lastStep = step
    end
    local scale = C.GlassTrackerScale()
    if tracker:GetScale() ~= scale then tracker:SetScale(scale) end
    G.Opacity(tracker, TrackerOpacity())
    local snap = C:TrackerSnapshot()
    local width = tracker:GetWidth() - 36
    local y = 0
    G.Reset(body)
    local record = { buttons = C.glassTrackerButtons, warnings = {}, next = {}, scale = scale }
    C.glassTrackerLayout = record
    -- The zone you're heading for (the step's map), else the guide.
    local location
    if step and step.zoneMapId and C_Map and C_Map.GetMapInfo then
        local info = C.U.Safe(C_Map.GetMapInfo, step.zoneMapId)
        location = info and C.U.Str(C.U.Plain(info.name))
        if location == "" then location = nil end
    end
    local header = location or (guide and guide.title) or L["Select a Guide..."]
    G.SetFont(headerText, 12, "bold", true)
    headerText:SetText(header)
    record.header = header
    -- The objective in the strongest type, then who it's with, then one note.
    local title = step and C.GlassDescribe(step) or guide and L["Route complete"] or L["No active guide selected."]
    y = G.Line(body, title, 0, y, width, 18, "white", "bold", true, 6)
    record.title = title
    local npc = step and C.StepNpc and C.StepNpc(step, false)
    if npc then y = G.Line(body, npc, 0, y, width, 13, "white", nil, true, 4) end
    record.npc = npc
    local instructions = snap and snap.primary
    if not instructions or instructions == "" then
        instructions = step and (E.GetStepNote and E:GetStepNote(step, guide, index) or step.note)
    end
    local note = C.TrackerNote(instructions, step, npc)
    if note and note ~= title then
        y = G.Line(body, note, 0, y, width, 12, "muted", nil, true, 4)
        record.note = note
    end
    -- Warnings: one box for each risk.
    if snap then
        local lines = C.TrackerWarnings(step, snap.critical, snap.criticalProviders)
        for _, warning in ipairs(lines) do
            y = G.Warning(body, warning, 0, y + 6, width, 12, true) + 2
            record.warnings[#record.warnings + 1] = warning
        end
    end
    local objectives = C.ObjectiveRows(step)
    if objectives and #objectives > 0 then y = y + 2 end
    for _, row in ipairs(objectives or {}) do
        local count = row.have and row.need and ("%d / %d"):format(row.have, row.need)
        local countWidth = count and 64 or 0
        if count then G.Line(body, count, width - countWidth, y, countWidth, 12, "accent", "bold", true) end
        y = G.Line(body, row.label, 0, y, width - countWidth, 12, "white", nil, true)
        if row.progress then y = G.Progress(body, row.progress, 0, y, width) end
    end
    if step then
        local arrival, direction = C:TravelContext(step)
        if arrival then
            y = G.Rule(body, 0, y + 6, width)
            local actionY = y + 2
            y = G.Line(body, direction or L["Travel"], 0, y, width - 104, 12, "white", "bold", true)
            y = G.Line(body, arrival, 0, y, width - 104, 11, "muted", nil, true)
            y = math.max(y, G.Action(body, L["Travel details"], Travel, width - 98, actionY, 98))
        end
    end
    -- The zone's shopping list, when there is one (ZoneShop.lua).
    local ZS = E.ZoneShop
    local shop = ZS and not (C.U.Fighting and C.U.Fighting()) and C.U.Safe(ZS.Card, ZS) or nil
    if type(shop) == "table" then
        y = DrawShop(shop, width, y + 8, record) + 2
    else
        shopCard:Hide()
    end
    -- Up next: one step.
    local steps = step and C:Steps(guide, index + 1, C.TRACKER_NEXT) or {}
    if #steps > 0 then
        y = G.Line(body, G.Caps(L["Up next"]), 0, y + 8, width, 11, "label", "bold", true, 3)
        record.upNext = G.Caps(L["Up next"])
        for i = 1, #steps do
            local text = C.GlassDescribe(steps[i].step)
            y = G.Line(body, text, 0, y, width, 12, "white", nil, true, 2)
            record.next[#record.next + 1] = text
        end
    end
    body:SetSize(width, math.max(y, 1))
    local chrome = C.GLASS_TRACKER_TOP + C.GLASS_TRACKER_FOOT
    local screenRoom = math.max(170, math.min(600, ((tracker:GetTop() or UIParent:GetHeight()) - 12)))
    tracker:SetHeight(math.min(y + chrome, screenRoom))
    record.height = y + chrome
    C:DockArrow()
    record.arrowAbove = C:ArrowAboveTracker()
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
    tracker = G.Surface(UIParent, .96, nil, G.STATE.tracker)
    tracker:SetFrameStrata("MEDIUM")
    tracker:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    tracker:SetSize(C.GLASS_TRACKER_W, 200)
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
        -- The classic frame keeps the place, in its own scale.
        local point, _, relPoint, x, y = tracker:GetPoint()
        local ratio = (tracker:GetScale() or 1) / math.max(.01, host:GetScale() or 1)
        x, y = (x or 0) * ratio, (y or 0) * ratio
        host:ClearAllPoints()
        host:SetPoint(point, UIParent, relPoint, x, y)
        if AetherGuideDB then AetherGuideDB.point = { point, "UIParent", relPoint, x, y } end
        tracker:ClearAllPoints()
        tracker:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
        Draw()
    end)
    -- Settings, as a word: the tracker's own section of the settings.
    local settings = G.Button(tracker)
    settings:SetSize(70, 22)
    settings:SetPoint("TOPRIGHT", -10, -9)
    G.Style(settings, L["Settings"], function() E:ShowSettingsSection("display") end, "button")
    G.SetFont(settings.label, 11, "bold")
    G.FitLabel(settings)
    tracker.settings = settings
    headerText = G.Text(tracker, 12, "muted", "bold")
    headerText:SetPoint("LEFT", tracker, "TOPLEFT", C.GLASS_TRACKER_PAD, -20)
    headerText:SetPoint("RIGHT", tracker, "TOPRIGHT", -88, -20)
    headerText:SetJustifyV("MIDDLE")
    headerText:SetWordWrap(false)

    scroll, body = G.Scroll(tracker)
    shopCard = G.Canvas(body)
    G.Skin(shopCard, G.STATE.row, .9, 8)
    shopCard:Hide()
    scroll:SetPoint("TOPLEFT", C.GLASS_TRACKER_PAD, -C.GLASS_TRACKER_TOP)
    scroll:SetPoint("BOTTOMRIGHT", -C.GLASS_TRACKER_PAD, C.GLASS_TRACKER_FOOT)
    local actions = {
        { L["Back"], "prevButton" },
        { L["Skip"], "skipButton" },
        { L["Undo Skip"], "undoSkipButton" },
        { L["Next"], "nextButton" },
    }
    -- Back, Skip, Undo Skip and Next: their full words, Next the one blue
    -- button and the widest, Back and Skip the narrowest (the design's).
    local gap = 6
    local widths = {}
    for i, w in ipairs(C.GLASS_TRACKER_FOOTER) do widths[i] = w end
    widths[4] = C.GLASS_TRACKER_W - C.GLASS_TRACKER_PAD * 2 - gap * 3 - widths[1] - widths[2] - widths[3]
    local x = C.GLASS_TRACKER_PAD
    C.glassTrackerButtons = {}
    for i, action in ipairs(actions) do
        local button = G.Button(tracker)
        button:SetSize(widths[i], 26)
        button:SetPoint("BOTTOMLEFT", x, 11)
        x = x + widths[i] + gap
        G.Style(button, action[1], function() Click(action[2]) end, i == #actions and "primary" or "button")
        G.SetFont(button.label, 12, "bold")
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
    Queue()
end)
-- The shopping card goes when a fight starts.
E:OnGameEvent("PLAYER_REGEN_DISABLED", "GlassTracker", function() Queue() end)

for _, event in ipairs({ "STEP_CHANGED", "GUIDE_COMPLETED", "TRACKER_NOTES",
    "TRACKER_LAYOUT_CHANGED", "NAVIGATION_CONTEXT_CHANGED", "SETTING_CHANGED", "ZONE_SHOP_CHANGED" }) do
    E:RegisterCallback(event, Queue)
end
