-- AetherGuide/SpecPicker.lua
-- (4.5) Pick your spec in one click: a small glass window listing your
-- class's specs (from the Dungeons and classes pack's class guides), each
-- with its one-line description and role when the pack gives them, yours
-- marked. A click picks it. When you have already spent points the old
-- build's way it asks first, and says what changes: the talent window marks
-- from the new build. Your talents stay as they are (add-ons can't change
-- them).
--
-- Opens from the dashboard (the Your build card, and the Settings view's
-- Your spec row), from /ag spec, and from a "Pick your spec" button under the
-- tracker while you're on a class guide's first step. The pick is
-- TalentOrder's (AetherGuideCharDB.talentSpec); nothing else is saved.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = {}
Engine.SpecPicker = SP

SP.PACK = "AetherGuide_DungeonsAndClasses"
SP.WIDTH, SP.ROW_H = 400, 60

local function TO() return Engine.TalentOrder end

local function Say(msg)
    AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg)
end

-- The specs to show: { id, name, desc, role, yours, build }. Pure but for
-- TalentOrder. nil without builds (no pack).
function SP:Rows(noLoad)
    local to = TO()
    local builds = to and to.Builds and to.Chosen and to:Builds(noLoad)
    if not builds then return nil end
    local chosen = to:Chosen(true)
    local out = {}
    for _, b in ipairs(builds) do
        out[#out + 1] = { id = b.id, name = b.name or b.id, desc = b.desc, role = to.RoleText(b),
            yours = chosen and chosen.id == b.id or false, build = b }
    end
    return out
end

-- Pick a spec. Returns true when it's picked, "confirm" when it waits for
-- the player to say yes (points already spent the old build's way), false
-- when there's no such build.
function SP:Choose(id, force)
    local to = TO()
    if not to then return false end
    -- Only a spec you picked counts as the old build (the first pick is one click).
    local old = to:Chosen(true)
    if not force and old and old.id ~= id and to:Followed(old) > 0 then
        self.pending = id
        self:Refresh()
        return "confirm"
    end
    self.pending = nil
    if not to:SetSpec(id) then return false end
    if self.frame then self.frame:Hide() end
    return true
end

function SP:Confirm()
    local id = self.pending
    if not id then return false end
    return self:Choose(id, true)
end

function SP:Cancel()
    self.pending = nil
    self:Refresh()
end

-- What the confirm line says.
function SP:ConfirmText()
    local to = TO()
    if not (to and self.pending) then return nil end
    local old = to:Chosen(true)
    local new
    for _, b in ipairs(to:Builds(true) or {}) do if b.id == self.pending then new = b end end
    if not (old and new) then return nil end
    return (L["You've spent %d points the %s way. From now on your talent window marks the next talent for %s. Your talents stay as they are: add-ons can't change them."])
        :format(to:Followed(old), old.name or old.id, new.name or new.id)
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function Gold()
    if Engine.HexRGB and Engine.EdgeHex then return Engine:HexRGB(Engine:EdgeHex()) end
    return 1, 0.85, 0.42
end

local function Font(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    return fs
end

local function Row(f, i)
    if f.rows[i] then return f.rows[i] end
    local r = CreateFrame("Button", nil, f, "BackdropTemplate")
    r:SetHeight(SP.ROW_H - 6)
    r:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -54 - (i - 1) * SP.ROW_H)
    r:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(r, 0.6) end
    if Engine.RoundGlass then Engine.RoundGlass(r, 10) end
    r.name = Font(r, "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 10, -8)
    r.tag = Font(r, "GameFontHighlightSmall")
    r.tag:SetPoint("TOPRIGHT", r, "TOPRIGHT", -10, -9)
    r.tag:SetJustifyH("RIGHT")
    r.role = Font(r, "GameFontDisableSmall")
    r.role:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
    r.desc = Font(r, "GameFontHighlightSmall")
    r.desc:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -4)
    r.desc:SetPoint("RIGHT", r, "RIGHT", -10, 0)
    r.desc:SetWordWrap(true)
    r:SetScript("OnClick", function(self) if self.id then SP:Choose(self.id) end end)
    r:SetScript("OnEnter", function(self)
        if self.SetBackdropBorderColor then local a, b, c = Gold(); self:SetBackdropBorderColor(a, b, c, 1) end
        SP:ShowAdvice(self.id)
    end)
    r:SetScript("OnLeave", function(self) SP:Paint(self); SP:ShowAdvice(nil) end)
    f.rows[i] = r
    return r
end

function SP:Paint(r)
    if not (r and r.SetBackdropBorderColor) then return end
    local a, b, c = Gold()
    if r.yours then r:SetBackdropBorderColor(a, b, c, 1) else r:SetBackdropBorderColor(a, b, c, 0.35) end
end

function SP:Window()
    if self.frame then return self.frame end
    if not (CreateFrame and UIParent and Engine.CreateGlassButton) then return nil end
    local f = CreateFrame("Frame", "AetherGuideSpecPicker", UIParent, "BackdropTemplate")
    f:SetSize(SP.WIDTH, 200)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(f, 0.95) end
    if Engine.RoundGlass then Engine.RoundGlass(f, 12) end
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideSpecPicker") end
    f:SetScript("OnHide", function() SP.pending = nil; SP.hover = nil end)
    f.title = Font(f, "GameFontNormal")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    f.title:SetText(L["Pick your spec"])
    f.hint = Font(f, "GameFontDisableSmall")
    f.hint:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -30)
    f.hint:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    f.hint:SetText(L["Your talent window marks the next talent for the spec you pick. It never spends points for you."])
    f.rows = {}
    -- The class guide's advice for one spec (the one under the mouse, or yours).
    f.adviceHead = Font(f, "GameFontNormalSmall")
    f.advice = Font(f, "GameFontHighlightSmall")
    f.advice:SetWordWrap(true)
    f.advice:SetJustifyV("TOP")
    -- Asked before switching away from a build you've followed.
    f.ask = Font(f, "GameFontHighlightSmall")
    f.ask:SetWordWrap(true)
    f.ask:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    f.yes = Engine.CreateGlassButton(f, 96, 22, L["Switch"])
    if Engine.StylePrimary then Engine.StylePrimary(f.yes) end
    f.yes:SetScript("OnClick", function() SP:Confirm() end)
    f.no = Engine.CreateGlassButton(f, 96, 22, L["Cancel"])
    f.no:SetScript("OnClick", function() SP:Cancel() end)
    f.close = Engine.CreateGlassButton(f, 80, 22, L["Close"])
    f.close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 10)
    f.close:SetScript("OnClick", function() f:Hide() end)
    self.frame = f
    return f
end

function SP:Refresh()
    local f = self.frame
    if not f then return end
    local rows = self:Rows(true) or {}
    local r1, g1, b1 = Gold()
    for i, s in ipairs(rows) do
        local r = Row(f, i)
        r.id, r.yours = s.id, s.yours
        r.name:SetText(s.name)
        r.name:SetTextColor(r1, g1, b1)
        r.role:SetText(s.role or "")
        r.tag:SetText(s.yours and L["Yours"] or "")
        r.tag:SetTextColor(r1, g1, b1)
        r.desc:SetText(s.desc or "")
        self:Paint(r)
        r:Show()
    end
    for i = #rows + 1, #f.rows do f.rows[i].id = nil; f.rows[i]:Hide() end
    local bottom = 54 + #rows * SP.ROW_H
    bottom = bottom + self:LayoutAdvice(rows, bottom)
    local ask = self:ConfirmText()
    if ask then
        f.ask:ClearAllPoints()
        f.ask:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -bottom - 2)
        f.ask:SetPoint("RIGHT", f, "RIGHT", -14, 0)
        f.ask:SetText(ask)
        f.ask:Show()
        f.yes:ClearAllPoints()
        f.yes:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -bottom - 48)
        f.no:ClearAllPoints()
        f.no:SetPoint("LEFT", f.yes, "RIGHT", 8, 0)
        f.yes:Show(); f.no:Show()
        bottom = bottom + 78
    else
        f.ask:SetText("")
        f.ask:Hide(); f.yes:Hide(); f.no:Hide()
    end
    f:SetHeight(bottom + 42)
end

-- The advice lines for a spec (its own, then the class's), or nil.
function SP:AdviceText(id)
    local CA = Engine.ClassAdvice
    return CA and id and CA:Text(id, CA.PICKER_LINES) or nil
end

-- Which spec's advice shows: the one under the mouse, else yours, else the
-- first with advice. Pure but for the rows.
function SP.AdviceSpec(rows, hover)
    if hover then return hover end
    for _, r in ipairs(rows or {}) do if r.yours then return r.id end end
    return rows and rows[1] and rows[1].id or nil
end

-- Places the advice block under the rows; the room it takes. The room is
-- the tallest spec's, so the window doesn't jump as the mouse moves.
function SP:LayoutAdvice(rows, top)
    local f = self.frame
    if not (f and f.advice) then return 0 end
    local tallest = 0
    for _, r in ipairs(rows) do
        local text = self:AdviceText(r.id)
        if text then
            f.advice:SetWidth(SP.WIDTH - 28)
            f.advice:SetText(text)
            local _, n = text:gsub("\n", "")
            tallest = math.max(tallest, (n + 1) * 13, tonumber((f.advice:GetStringHeight())) or 0)
        end
    end
    self.adviceRows = rows
    if tallest == 0 then
        f.advice:SetText(""); f.advice:Hide(); f.adviceHead:Hide()
        return 0
    end
    f.adviceHead:ClearAllPoints()
    f.adviceHead:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -top - 2)
    f.advice:ClearAllPoints()
    f.advice:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -top - 18)
    f.advice:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    self:ShowAdvice(self.hover)
    return 18 + tallest + 8
end

function SP:ShowAdvice(id)
    local f = self.frame
    if not (f and f.advice) then return end
    self.hover = id
    local spec = SP.AdviceSpec(self.adviceRows, id)
    local text = self:AdviceText(spec)
    if not text then
        -- Nothing for that spec: keep yours showing.
        spec = SP.AdviceSpec(self.adviceRows, nil)
        text = self:AdviceText(spec)
    end
    local name
    for _, r in ipairs(self.adviceRows or {}) do if r.id == spec then name = r.name end end
    f.adviceHead:SetText(name and (L["Tips for %s:"]):format(name) or L["Class tips:"])
    f.advice:SetText(text or "")
    f.adviceHead:SetShown(text ~= nil); f.advice:SetShown(text ~= nil)
end

-- Open the picker (near `anchor` when given). Without the pack's builds it
-- says where they come from. Returns the window, or nil.
function SP:Open(anchor)
    local rows = self:Rows()
    if not rows or #rows == 0 then
        Say(L["the talent builds for your class come with the Dungeons and classes pack."])
        return nil
    end
    local f = self:Window()
    if not f then return nil end
    self.pending = nil
    f:ClearAllPoints()
    if anchor and anchor.GetObjectType then
        f:SetPoint("TOP", anchor, "BOTTOM", 0, -6)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    end
    self:Refresh()
    f:Show()
    return f
end

function SP:IsShown() return self.frame ~= nil and self.frame:IsShown() end

Engine:RegisterCallback("TALENT_SPEC_CHANGED", function() if SP:IsShown() then SP:Refresh() end end)

---------------------------------------------------------------------------
-- The class guide's first step: a "Pick your spec" button under the tracker
---------------------------------------------------------------------------
-- Is this step the class guide's spec step? Its first step, or the one
-- that names /ag spec. Pure.
function SP.IsSpecStep(guide, step, idx)
    if not (guide and step) or guide.kind ~= "class" or type(guide.talentBuilds) ~= "table" then return false end
    if #guide.talentBuilds == 0 then return false end
    if idx == 1 then return true end
    return type(step.note) == "string" and step.note:find("/ag spec", 1, true) ~= nil
end

-- The button's label: "Pick your spec", or "Spec: Frost (change)".
function SP:ButtonText()
    local to = TO()
    local chosen = to and to:Chosen(true)
    if chosen then return (L["Spec: %s (change)"]):format(chosen.name or chosen.id) end
    return L["Pick your spec"]
end

function SP:StepButton()
    if self.stepButton then return self.stepButton end
    local tracker = _G.AetherGuideTrackerFrame
    if not (tracker and CreateFrame and Engine.CreateGlassButton) then return nil end
    local b = Engine.CreateGlassButton(tracker, 160, 22, self:ButtonText())
    if Engine.RoundGlass then Engine.RoundGlass(b, "pill") end
    if Engine.StylePrimary then Engine.StylePrimary(b) end
    b:SetPoint("TOPRIGHT", tracker, "BOTTOMRIGHT", 0, -4)
    b:SetScript("OnClick", function(self) SP:Open(self) end)
    b:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Pick your spec"], 1, 0.85, 0.4, 1, true)
        GameTooltip:AddLine(L["Your talent window marks the next talent for the spec you pick. It never spends points for you."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:Hide()
    self.stepButton = b
    return b
end

function SP:UpdateStepButton()
    local step, idx, guide = Engine:GetActiveStep()
    local want = SP.IsSpecStep(guide, step, idx)
    if not want then
        if self.stepButton then self.stepButton:Hide() end
        return false
    end
    local b = self:StepButton()
    if not b then return false end
    b:SetText(self:ButtonText())
    local w = b.label and b.label.GetStringWidth and tonumber((b.label:GetStringWidth()))
    b:SetWidth(math.max(140, (w or 0) + 28))
    b:Show()
    return true
end

local function Update() SP:UpdateStepButton() end
Engine:RegisterCallback("STEP_CHANGED", Engine:Guard("spec picker", Update))
Engine:RegisterCallback("TALENT_SPEC_CHANGED", Engine:Guard("spec picker", Update))
Engine:RegisterCallback("ENGINE_READY", Engine:Guard("spec picker", Update))
