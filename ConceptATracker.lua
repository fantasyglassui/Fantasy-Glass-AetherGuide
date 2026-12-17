-- AetherGuide/ConceptATracker.lua
-- Concept A: the tracker's look (ConceptA.lua has the overview). The usual
-- tracker keeps its steps, objectives, arrow, warnings, compact mode,
-- dragging, locking and sizing. With the Concept A look on, it is painted
-- after the theme (never with high contrast), can take its own size and
-- see-through, and can show two things under the open step list: the next
-- guide points (/ag concepta route) and a progress line (/ag concepta
-- context). Turning the look off draws the theme again, which puts the
-- theme's colours, size and see-through back.
--
-- Development overlay 8 adds the body in sections (ConceptATrackerBody.lua).
--
-- Development overlay 3 puts the tracker in Concept A's order: the guide and
-- its progress at the top (the tracker's own header), the step pill (what
-- to do now) under it, then the tracker's note and objectives, and its
-- buttons at the bottom. The tracker grows to fit long notes (at most
-- C.TRACKER_MAX_HEIGHT), follows compact mode and new notes through
-- TRACKER_LAYOUT_CHANGED (UI.lua), and gets every anchor and its height back
-- when the look is turned off.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Str, Finite, Clamp, Setting = U.Safe, U.Str, U.Finite, U.Clamp, U.Setting
local Fighting, Corners, HideCorners = U.Fighting, U.Corners, U.HideCorners

-- In a fight the tracker is left as it is; the change waits for the end of
-- the fight (one refresh, ConceptA.lua's PLAYER_REGEN_ENABLED). True when
-- it had to wait.
local function Defer()
    if Fighting() then C.trackerDeferred = true; return true end
    return false
end

-- Development overlay 4: how much the tracker shows under its step list.
-- Standard follows your route preview and progress line choices, Minimal
-- hides both, Detailed shows both (when there is room).
function C:ShowsRoute()
    if self.singleTracker then return false end
    local d = C.Density()
    return d == "detailed" or (d == "standard" and self.RouteEnabled())
end
function C:ShowsContext()
    if self.singleTracker then return false end
    local d = C.Density()
    return d == "detailed" or (d == "standard" and self.ContextEnabled())
end
local P = C.Palette

C.PREVIEW_HEIGHT = 120
C.CONTEXT_HEIGHT = 54
C.TRACKER_MIN_HEIGHT, C.TRACKER_MAX_HEIGHT = 250, 420
-- Room for the header, the pill and the buttons (the rest is note and objectives).
C.TRACKER_CHROME = 150

local function HideExtras()
    if C.trackerRoute then C.trackerRoute:Hide() end
    if C.trackerContext then C.trackerContext:Hide() end
end

---------------------------------------------------------------------------
-- The order of the tracker's parts
---------------------------------------------------------------------------
-- Every anchor a region has now, to put back later.
local function SavePoints(r)
    local out = {}
    if not (r and r.GetNumPoints and r.GetPoint) then return out end
    for i = 1, (Finite(r:GetNumPoints()) or 0) do out[#out + 1] = { r:GetPoint(i) } end
    return out
end

local function RestorePoints(r, points)
    if not (r and points and #points > 0) then return end
    r:ClearAllPoints()
    for _, pt in ipairs(points) do r:SetPoint(unpack(pt)) end
end

-- The height the note and objectives need, within the bounds.
function C.TrackerHeightFor(noteHeight, objectiveHeight)
    local need = math.ceil(C.TRACKER_CHROME + (Finite(noteHeight) or 0) + (Finite(objectiveHeight) or 0))
    return math.min(C.TRACKER_MAX_HEIGHT, math.max(C.TRACKER_MIN_HEIGHT, need))
end

-- Fit the tracker to its note and objectives: it grows for wrapped lines
-- and shrinks back as they get shorter, never below your own size (a size
-- you set by hand since becomes the new floor). The tracker's text,
-- warnings included, is left as it is.
function C:ReflowTracker()
    local p = E.trackerParts
    if not (self.stackActive and p and p.frame and p.noteText) then return end
    if Defer() then
        -- The body's words still change in a fight, the warnings above all.
        if self.TrackerBodyFightText then self:TrackerBodyFightText() end
        return
    end
    -- The body in sections (ConceptATrackerBody.lua) when there are notes for it.
    if self.TrackerBodyReflow and self:TrackerBodyReflow(p) then return end
    local f = p.frame
    local now = Finite(f:GetHeight()) or C.TRACKER_MIN_HEIGHT
    local note = p.noteText.GetStringHeight and Finite(Safe(p.noteText.GetStringHeight, p.noteText)) or 0
    local obj = p.objectiveText
    local oh = (obj and obj:IsShown() and obj.GetStringHeight and Finite(Safe(obj.GetStringHeight, obj))) or 0
    local need = C.TrackerHeightFor(note, oh)
    local o = self.stackOriginal or {}
    if self.stackAutoHeight and math.abs(now - self.stackAutoHeight) > 0.5 then o.height = now end
    local target = math.max(o.height or now, need)
    if math.abs(now - target) > 0.5 then f:SetHeight(target) end
    self.stackAutoHeight = target
end

function C:LayoutTracker()
    local p = E.trackerParts
    local pill = E.TrackerPill
    if not (p and p.frame and p.noteText and pill) then return end
    if Defer() then return end
    local f = p.frame
    local compact = AetherGuideDB and AetherGuideDB.compact
    local banner = _G.AetherGuideZoneBanner
    if self.TrackerEnabled() and not compact then
        if not self.stackActive then
            self.stackActive = true
            self.stackOriginal = { height = Finite(f:GetHeight()), pill = SavePoints(pill), note = SavePoints(p.noteText),
                banner = banner and SavePoints(banner) or nil }
        end
        pill:ClearAllPoints()
        pill:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -44)
        pill:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -44)
        p.noteText:ClearAllPoints()
        p.noteText:SetPoint("TOPLEFT", pill, "BOTTOMLEFT", 5, -8)
        p.noteText:SetPoint("TOPRIGHT", pill, "BOTTOMRIGHT", -5, -8)
        if banner then
            -- The pill moved inside: the zone banner sits on the tracker itself.
            banner:ClearAllPoints()
            banner:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 4)
            banner:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", 0, 4)
        end
        if not self.stackHeader and f.CreateTexture then
            local a = f:CreateTexture(nil, "BACKGROUND", nil, 1)
            a:SetPoint("TOPLEFT", 5, -3)
            a:SetPoint("TOPRIGHT", -5, -3)
            a:SetHeight(39)
            a:SetTexture(C.ART_HEADER)
            a:SetAlpha(0.6)
            self.stackHeader = a
            local o = f:CreateTexture(nil, "ARTWORK", nil, 1)
            o:SetSize(104, 13)
            o:SetPoint("TOP", f, "TOP", 0, 0)
            o:SetTexture(C.ART_ORNAMENT)
            o:SetAlpha(0.65)
            self.stackOrnament = o
            -- Development overlay 5: the title glow across the guide header.
            local glow = f:CreateTexture(nil, "BACKGROUND", nil, 2)
            glow:SetPoint("TOPLEFT", 2, -2)
            glow:SetPoint("TOPRIGHT", -2, -2)
            glow:SetHeight(30)
            glow:SetTexture(C.ART_GLOW)
            self.stackGlow = glow
        end
        if self.stackHeader then
            self.stackHeader:SetShown(not self.modernGlass and self:ArtOn())
            self.stackOrnament:SetShown(not self.modernGlass and self:ArtOn())
            self.stackGlow:SetShown(not self.modernGlass and self:ArtOn())
        end
        Corners(f)
        self:ReflowTracker()
    elseif self.stackActive then
        if self.DeactivateTrackerBody then self:DeactivateTrackerBody() end
        self.stackActive = false
        local o = self.stackOriginal or {}
        RestorePoints(pill, o.pill)
        RestorePoints(p.noteText, o.note)
        if banner then RestorePoints(banner, o.banner) end
        if self.stackHeader then self.stackHeader:Hide(); self.stackOrnament:Hide(); self.stackGlow:Hide() end
        HideCorners(f)
        -- Your own height back, unless you resized it since (compact sets its own).
        local now = Finite(f:GetHeight())
        if not compact and self.stackAutoHeight and now and math.abs(now - self.stackAutoHeight) < 0.5 and o.height then
            f:SetHeight(o.height)
        end
        self.stackAutoHeight, self.stackOriginal = nil, nil
    end
end

function C:StyleTracker()
    local p = E.trackerParts
    if not p then return end
    if Defer() then return end
    self:LayoutTracker()
    -- The soft gradients behind the tracker while the Concept A look is on.
    local soft = self.TrackerEnabled() and self.stackActive == true
    self:Gradient(p.frame, "root", false, soft)
    self:Gradient(E.TrackerPill, "panel", false, soft)
    for _, k in ipairs({ "prevButton", "skipButton", "stepsButton", "nextButton", "undoSkipButton" }) do
        if p[k] then self:Gradient(p[k], "button", k == "nextButton", soft) end
    end
    if not self.TrackerEnabled() then
        HideExtras()
        if self.trackerArt then self.trackerArt:Hide() end
        HideCorners(p.drawer)
        HideCorners(E.TrackerPill)
        return
    end
    local cfg = E.GetGlassConfig and E.GetGlassConfig() or {}
    local alpha = Finite(cfg.bgAlpha) or 0.88
    local a = Finite(Setting("conceptATrackerAlpha"))
    if a and a > 0 then alpha = Clamp(a, 0.65, 1) end
    local scale = Finite(Setting("conceptATrackerScale"))
    if scale and scale > 0 and p.frame then p.frame:SetScale(Clamp(scale, 0.65, 1.3)) end
    local pill = E.TrackerPill
    if pill and pill.CreateTexture then
        if not self.trackerArt then
            local art = pill:CreateTexture(nil, "BACKGROUND", nil, 1)
            art:SetPoint("TOPLEFT", 4, -3)
            art:SetPoint("BOTTOMRIGHT", -4, 3)
            art:SetTexture(C.ART_HEADER)
            art:SetAlpha(0.45)
            self.trackerArt = art
        end
        self.trackerArt:SetShown(not self.modernGlass and self:ArtOn())
    end
    if p.drawer then Corners(p.drawer) end
    if not self:Contrast() then
        if self.singleTracker then
            p.frame.modernTrackerSurface = true
            if pill then pill.modernTrackerSurface = true end
        end
        self:Paint(p.frame, "root", false, alpha)
        if pill then self:Paint(pill, "panel", false, alpha) end
        self:Paint(p.drawer, "panel", false, alpha)
        if p.menu then self:Paint(p.menu, "panel", false, alpha) end
        if p.progressFill then p.progressFill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 0.95) end
        for _, b in ipairs({ p.prevButton, p.skipButton, p.stepsButton, p.undoSkipButton }) do
            if b then self:Paint(b, "button", false, alpha) end
        end
        if p.nextButton then
            self:Paint(p.nextButton, "button", true)
            if p.nextButton.label then p.nextButton.label:SetTextColor(P.text[1], P.text[2], P.text[3]) end
        end
    end
    self:TrackerPreview()
end

-- Room under the step list, down to the bottom of the screen, in the step
-- list's own units (the tracker can have its own scale).
function C.RoomBelow(bottom, drawerScale, floor, rootScale)
    bottom = Finite(bottom)
    if not bottom then return math.huge end
    local ds = Finite(drawerScale) or 1
    if ds <= 0 then ds = 1 end
    local rs = Finite(rootScale) or ds
    return (bottom * ds - (Finite(floor) or 0) * rs) / ds
end

local function RoomBelow(p)
    if not (p.drawer and p.drawer.GetBottom) then return math.huge end
    local bottom = Safe(p.drawer.GetBottom, p.drawer)
    local ds = p.drawer.GetEffectiveScale and Safe(p.drawer.GetEffectiveScale, p.drawer)
    local floor = UIParent and UIParent.GetBottom and Safe(UIParent.GetBottom, UIParent)
    local rs = UIParent and UIParent.GetEffectiveScale and Safe(UIParent.GetEffectiveScale, UIParent)
    return C.RoomBelow(bottom, ds, floor, rs)
end

local function Open(p)
    return C.TrackerEnabled() and p.drawer and p.frame and p.drawer:IsShown() and p.frame:IsShown()
        and not (AetherGuideDB and AetherGuideDB.compact)
end

-- The progress line: progress, the step's profession skill, the next risk.
function C:ContextText()
    local step, i, g = self:Active()
    local share, counts = self:Progress(g)
    local head = L["Progress"]
    if share then head = head .. ("  %d%%"):format(math.floor(share * 100 + 0.5)) end
    local parts = { counts and (L["Steps: %s"]):format(counts) or L["Progress isn't known yet."] }
    if step and type(step.skillName) == "string" then
        local B = E.Branches
        local rank = B and Finite(Safe(B.GetProfessionSkill, B, step.skillName))
        if rank then parts[#parts + 1] = L[step.skillName] .. ": " .. tostring(rank) end
    end
    local risk = self:Risks(g, i, 1)[1]
    if risk then parts[#parts + 1] = (C.RISK_WORDS[risk.rating] or L["Risk"]) .. ": " .. C.Describe(risk.step) end
    return head, table.concat(parts, "  ·  ")
end

function C:TrackerContext(p, anchor, room)
    if Defer() then return end
    if not (Open(p) and self:ShowsContext() and room >= C.CONTEXT_HEIGHT + 4) then
        if self.trackerContext then self.trackerContext:Hide() end
        return
    end
    local f = self.trackerContext
    if not f then
        f = U.Panel(p.drawer, "panel")
        self.trackerContext = f
        f:SetHeight(C.CONTEXT_HEIGHT)
        f.head = U.Text(f, 12, "gold")
        f.head:SetPoint("TOPLEFT", 9, -7)
        f.detail = U.Text(f, 11, "text")
        f.detail:SetPoint("TOPLEFT", 9, -25)
        f.detail:SetPoint("TOPRIGHT", -9, -25)
        f:EnableMouse(true)
        f:SetScript("OnEnter", function() U.Tooltip(f, f.detail:GetText(), "ANCHOR_TOP") end)
        f:SetScript("OnLeave", U.HideTooltip)
    end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    f:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
    self:Paint(f, "panel")
    local head, detail = self:ContextText()
    f.head:SetText(head)
    f.detail:SetText(detail)
    f:Show()
end

-- The guide points (and under them the progress line) below the open step
-- list, while there is room on the screen.
function C:TrackerPreview()
    local p = E.trackerParts
    if not (p and p.drawer and p.frame) then return end
    if Defer() then return end
    -- The body has the route map and the progress in its own groups.
    if self:UsesStructuredTracker() then HideExtras(); return end
    local room = RoomBelow(p)
    if not (Open(p) and self:ShowsRoute() and room >= C.PREVIEW_HEIGHT + 4) then
        if self.trackerRoute then self.trackerRoute:Hide() end
        self:TrackerContext(p, p.drawer, room)
        return
    end
    if not self.trackerRoute then
        local w = self:NewMap(p.drawer)
        self.trackerRoute = w
        w:SetPoint("TOPLEFT", p.drawer, "BOTTOMLEFT", 0, -4)
        w:SetPoint("TOPRIGHT", p.drawer, "BOTTOMRIGHT", 0, -4)
        w:SetHeight(C.PREVIEW_HEIGHT)
        w:SetClampedToScreen(true)
    end
    local _, i, g = self:Active()
    self:Paint(self.trackerRoute, "panel")
    self:DrawRoute(self.trackerRoute, self:RoutePoints(g, i))
    self.trackerRoute:Show()
    self:TrackerContext(p, self.trackerRoute, room - C.PREVIEW_HEIGHT - 4)
end

-- The theme drawn again puts the usual look back; GLASS_THEME_APPLIED then
-- paints Concept A's on top when it's on.
function C:TrackerRefresh()
    if Defer() then return end
    if E.ApplyLiveGlassTheme then Safe(E.ApplyLiveGlassTheme) else self:StyleTracker() end
end

-- The tracker's note, objectives or compact mode changed (UI.lua).
E:RegisterCallback("TRACKER_LAYOUT_CHANGED", function(why)
    if why == "compact" then
        C:LayoutTracker()
        C:TrackerPreview()
    else
        C:ReflowTracker()
    end
end)

-- Once: follow the step list and the tracker (ENGINE_READY).
function C:HookTracker()
    local p = E.trackerParts
    if self.trackerHooked or not (p and p.drawer and p.frame) then return end
    self.trackerHooked = true
    p.drawer:HookScript("OnShow", function() C:TrackerPreview() end)
    p.drawer:HookScript("OnHide", HideExtras)
    p.frame:HookScript("OnShow", function() C:TrackerPreview() end)
    p.frame:HookScript("OnSizeChanged", function()
        if (C.trackerRoute and C.trackerRoute:IsShown()) or (C.trackerContext and C.trackerContext:IsShown()) then C:TrackerPreview() end
    end)
end
