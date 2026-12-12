-- AetherGuide/ConceptATracker.lua
-- Concept A: the tracker's look (ConceptA.lua has the overview). The usual
-- tracker keeps its steps, objectives, arrow, warnings, compact mode,
-- dragging, locking and sizing. With the Concept A look on, it is painted
-- after the theme (never with high contrast), can take its own size and
-- see-through, and can show two things under the open step list: the next
-- guide points (/ag concepta route) and a progress line (/ag concepta
-- context). Turning the look off draws the theme again, which puts the
-- theme's colours, size and see-through back.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Str, Finite, Clamp, Setting = U.Safe, U.Str, U.Finite, U.Clamp, U.Setting
local P = C.Palette

C.PREVIEW_HEIGHT = 120
C.CONTEXT_HEIGHT = 54

local function HideExtras()
    if C.trackerRoute then C.trackerRoute:Hide() end
    if C.trackerContext then C.trackerContext:Hide() end
end

function C:StyleTracker()
    local p = E.trackerParts
    if not p then return end
    if not self.TrackerEnabled() then
        HideExtras()
        if self.trackerArt then self.trackerArt:Hide() end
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
        self.trackerArt:SetShown(not self:Contrast())
    end
    if not self:Contrast() then
        self:Paint(p.frame, "root", false, alpha)
        if pill then self:Paint(pill, "panel", false, alpha) end
        self:Paint(p.drawer, "panel", false, alpha)
        if p.menu then self:Paint(p.menu, "panel", false, alpha) end
        if p.progressFill then p.progressFill:SetColorTexture(P.glow[1], P.glow[2], P.glow[3], 0.95) end
        for _, b in ipairs({ p.prevButton, p.skipButton, p.stepsButton }) do
            if b then self:Paint(b, "button", false, alpha) end
        end
        if p.nextButton then
            self:Paint(p.nextButton, "button", true)
            if p.nextButton.label then p.nextButton.label:SetTextColor(P.text[1], P.text[2], P.text[3]) end
        end
    end
    self:TrackerPreview()
end

-- Room under the step list, down to the bottom of the screen.
local function RoomBelow(p)
    if not (p.drawer and p.drawer.GetBottom) then return math.huge end
    local bottom = Finite(Safe(p.drawer.GetBottom, p.drawer))
    local floor = UIParent and UIParent.GetBottom and Finite(Safe(UIParent.GetBottom, UIParent)) or 0
    if not bottom then return math.huge end
    return bottom - (floor or 0)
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
    if not (Open(p) and self.ContextEnabled() and room >= C.CONTEXT_HEIGHT + 4) then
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
    local room = RoomBelow(p)
    if not (Open(p) and self.RouteEnabled() and room >= C.PREVIEW_HEIGHT + 4) then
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
    if E.ApplyLiveGlassTheme then Safe(E.ApplyLiveGlassTheme) else self:StyleTracker() end
end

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
