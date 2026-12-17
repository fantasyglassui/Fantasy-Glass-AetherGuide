-- AetherGuide/ConceptA.lua
-- Concept A (development overlay 2): an opt-in dashboard and tracker look in
-- midnight, indigo, violet and gold. Off by default; nothing changes until
-- the player turns it on.
--   /ag concepta            open the Concept A dashboard (a preview, no setting changes)
--   /ag concepta on | off   use it for /ag dashboard and the tracker's gear, and style the tracker
--   /ag concepta classic    the usual dashboard
--   /ag concepta route      the guide points under the tracker's step list, on or off
--   /ag concepta context    the progress line under the tracker's step list, on or off
--   /ag concepta reset      the home cards back in their first order, none folded
--   /ag concepta layout     layout, tracker detail, art and motion (the Tracker layout page)
--   /ag concepta tools | professions   open on that view
--   /ag concepta <view>     open on one view (home, guides, routes, quests, ...)
--
-- Thirteen files:
--   ConceptA.lua         this one: shared helpers, opening the existing tools,
--                        pages shown inside the window, the home card layout,
--                        settings and the ways in
--   ConceptACards.lua    what each view and each inside page shows
--   ConceptAWindow.lua   the window: rail, cards, the shared map, keys
--   ConceptARoles.lua    how each card is presented (its role) and where it goes
--   ConceptATracker.lua  the tracker's look and order, guide points and progress line
--   ConceptATrackerBody.lua  the tracker's body in sections: instructions,
--                        warnings, next steps and folding groups of notes
--   ConceptAWorkspaces.lua  the Studio and Trading desk pages, the look on the
--                        shared specialist windows and AetherGuide's own dialogs,
--                        and the result viewer for the list windows
--   ConceptAEditor.lua   the route editor inside the window (RouteEditor.lua's own logic)
--   ConceptAFactory.lua  Guide Factory, Studio rules and checks, recipe trees, crafting
--                        projects, instances and collection goals inside the window
--   ConceptAExchange.lua the text window (import, export, copy), saved imports,
--                        route choices, talent builds and step notes
--   ConceptAGuides.lua   the guide browser (recommended, all, favorites, filters,
--                        a preview, then a separate Select)
--   ConceptAGold.lua     the Gold view, read from the gold modules, and the gold goal
--   ConceptAGuided.lua   guided mode: goals, the guide wizard, welcome, back, help,
--                        search results and the guided pages
--
-- Never opens a Blizzard window (no ShowUIPanel, Toggle*, or Show on a
-- Blizzard frame): on WoW: Forever that runs the game's panel layout
-- tainted and blocks the action bars in the next fight.
--
-- The existing engines stay in charge: Concept A only shows what other
-- modules already know (the active guide, observed profession skill, the
-- Adventure Director, collections, the activity log, Hardcore risk, the
-- activity center's own rows) and opens the existing tools for the rest. It
-- never makes up data: the map draws the next few guide points, says that
-- they are not a checked walking path, and draws no dotted line between
-- them in Hardcore.
--
-- Works beside the 9.0 dashboard: opening one hides the other, the ? opens
-- the help center for the view (9270, with a way back), Tab moves through
-- the controls (9261), pinned commands (9263) are on the home view, the
-- Settings view links to the Commands and Dashboard panels sections (9265),
-- and the window fits the screen after the game's UI scale (9051). Its
-- place is kept with the other windows (AetherGuideDB.panels.conceptA), so
-- /ag reset layout covers it. The home card order and folded cards are in
-- AetherGuideDB.conceptALayout (a fixed list of card names, HistoryBounds).
--
-- Development overlay 8: softer gradients behind Concept A's own panels and
-- buttons (C:Gradient, never on the glass style's own textures), an icon
-- atlas with the game's icons as the fallback, the fold and move buttons
-- only while you customize, the map zoomed to the guide points, the
-- profession milestones from the profession guides, and the tracker's body
-- in sections (ConceptATrackerBody.lua).
--
-- Development overlay 9: the Gold view after Professions, the guide browser
-- (also from the tracker's guide name while the dashboard is on), a new
-- header, panel and icon atlas, tooltips kept on the screen, the same
-- warning shown once in the tracker, and ways to load installed content.
--
-- Development overlay 10: each card drawn in its role (a guide hero, numbered
-- steps, rings for collections, pictures for guides, gold and professions),
-- placed per view; the home view made tighter, then scrolling, when it
-- doesn't fit; carved edges and new art; the tracker's chapter header.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local C = { modernGlass = true, singleTracker = true, version = 12, tab = "home", profTab = "overview", widgets = {}, tabs = {}, embedPage = 1, craftCount = 1 }
E.ConceptA = C

local P = {
    bg = { 0.055, 0.066, 0.078 },
    panel = { 0.093, 0.113, 0.133 },
    violet = { 0.10, 0.34, 0.52 },
    glow = { 0.34, 0.76, 0.98 },
    gold = { 217 / 255, 181 / 255, 108 / 255 },
    text = { 243 / 255, 235 / 255, 221 / 255 },
    muted = { 0.70, 0.74, 0.84 },
    danger = { 1, 0.46, 0.43 },
    good = { 0.40, 0.9, 0.61 },
}
C.Palette = P

-- Bounds: pages inside the window show 24 rows at a time and keep at most
-- 2,000; the map has 16 art tiles and 64 dots, made once.
C.PAGE_SIZE = 24
C.MAX_RETAINED = 2000
C.MAX_TILES = 16
C.MAX_DOTS = 64
C.MAX_CARDS, C.MAX_ROWS, C.MAX_ACTIONS = 9, 6, 4
C.MAX_CRAFTS = 100
C.ART_HEADER = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Header"
C.ART_RAIL = "Interface\\AddOns\\AetherGuide\\Art\\ConceptARail"
C.ART_ORNAMENT = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Ornament"
C.ART_CORNER = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Corner"
C.ART_SHEEN = "Interface\\AddOns\\AetherGuide\\Art\\ConceptASheen"
C.ART_PROGRESS = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Progress"
C.ART_GUIDE = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Guide"
C.ART_CREST = "Interface\\AddOns\\AetherGuide\\Art\\ConceptACrest"
C.ART_GLOW = "Interface\\AddOns\\AetherGuide\\Art\\ConceptATitleGlow"
-- The soft gradients behind Concept A's own panels and buttons, the icon
-- atlas (8 x 4 icons) and the profession picture.
C.ART_ROOT = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Root"
C.ART_PANEL = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Panel"
C.ART_BUTTON = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Button"
C.ART_SELECTED = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Selected"
C.ART_ICONS = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Icons"
-- The window's header band (development overlay 9).
C.ART_HEAD = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Header"
C.ART_PROFESSION = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Professions"
-- Development overlay 10: the frame edges, row plates, progress rings and
-- the pictures for gold and the world (dungeons, exploring, collections).
C.ART_EDGE_H = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10EdgeH"
C.ART_EDGE_V = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10EdgeV"
C.ART_ROW = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Row"
C.ART_RINGS = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Rings"
C.ART_GOLD = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Gold"
C.ART_WORLD = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10World"
-- Development overlay 11: the tile behind each goal.
C.ART_GOAL_TILE = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA11GoalTile"

-- The one switch for the main look: the Modern Glass dashboard and tracker
-- settings take this as their default. On since DEV14: Modern Glass is the
-- primary UI. A player can still turn either back to the classic one.
C.PRIMARY = true

---------------------------------------------------------------------------
-- Small helpers (shared with the other Concept A files through C.U)
---------------------------------------------------------------------------
local function Report(where, err)
    if E.ReportError then E:ReportError("Concept A: " .. tostring(where), err) end
end

-- Calls a provider; an error is reported and gives nil, so one broken
-- module never stops a view from drawing.
local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    Report("data", a)
    return nil
end

local function Plain(x)
    if E.Plain then return E.Plain(x) end
    return x
end

local function Str(x)
    x = Plain(x)
    if type(x) == "string" or type(x) == "number" then return tostring(x) end
    return ""
end

local function Finite(x)
    x = tonumber(Plain(x))
    if x and x == x and math.abs(x) < math.huge then return x end
    return nil
end

local function Clamp(x, lo, hi)
    return math.max(lo, math.min(hi, Finite(x) or lo))
end

local function Setting(k) return E:GetSetting(k) end

local function Say(text) AetherGuide.Out(text) end

local function Fighting()
    return InCombatLockdown and Plain(InCombatLockdown()) == true
end

local function OnOff(v) return v and L["On"] or L["Off"] end

function C.Enabled() return Setting("conceptADashboard") == true end
function C.TrackerEnabled() return Setting("conceptATracker") == true end
-- The Modern Glass tracker has one layout: no route preview or progress
-- line under the step list (those belonged to the retired Concept A look).
function C.RouteEnabled() return false end
function C.ContextEnabled() return false end

function C:Contrast()
    return E.Access and E.Access.HighContrast and E.Access:HighContrast() and true or false
end

-- Decorative art (ornaments, corners, sheen, header pictures): off with
-- high contrast or the art setting.
function C:ArtOn()
    return not self:Contrast() and Setting("conceptAArt") ~= false
end

-- The short opening fade: only when asked for, never with high contrast.
function C:MotionOn()
    return Setting("conceptAMotion") == true and not self:Contrast()
end

C.DENSITIES = { standard = true, minimal = true, detailed = true }
function C.Density()
    local d = Setting("conceptATrackerDensity")
    return C.DENSITIES[d] and d or "standard"
end

-- Guided mode (overlay 11) was retired with Modern Glass: its Today, Guides
-- and Tools pages take the place of the goal wizard.
function C.Guided() return false end

function C:LargeText()
    return E.Access and E.Access.LargeText and E.Access:LargeText() and true or false
end

-- Hardcore: the realm's rules or a Hardcore-safe guide. No dotted lines then.
function C:Hardcore()
    local SW = E.SafeWay
    if SW and SW.IsHardcore then return Safe(SW.IsHardcore, SW) == true end
    return Safe(E.IsHardcoreProfile, E) == true
end

-- One soft gradient texture behind a frame Concept A made (or the
-- tracker while Concept A styles it), made once and reused. The glass
-- style's own textures are never changed, so turning Concept A off leaves
-- the plain look. Hidden with high contrast or with the art off.
function C:Gradient(f, role, selected, enabled)
    if not (f and f.CreateTexture) then return end
    local t = f.conceptAGradient
    if self.modernGlass or not enabled or not self:ArtOn() then
        if t then t:Hide() end
        return
    end
    if not t then
        local inset = role == "button" and 3 or 5
        t = f:CreateTexture(nil, "BACKGROUND", nil, -6)
        t:SetPoint("TOPLEFT", inset, -inset)
        t:SetPoint("BOTTOMRIGHT", -inset, inset)
        f.conceptAGradient = t
    end
    local path = role == "root" and C.ART_ROOT or role == "button" and (selected and C.ART_SELECTED or C.ART_BUTTON) or C.ART_PANEL
    if f.conceptAGradientPath ~= path then
        t:SetTexture(path)
        f.conceptAGradientPath = path
    end
    t:SetAlpha(0.96)
    t:Show()
end

function C:Paint(f, role, selected, alpha)
    if not (f and f.SetBackdropColor) then return end
    if f.conceptAShine then
        f.conceptAShine:SetShown(self:ArtOn())
        f.conceptAShine:SetAlpha(selected and 0.18 or 0.08)
    end
    if self.modernGlass and (f.conceptAOwned or f.modernTrackerSurface) and f.SetBackdrop and not f.modernBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1, insets = { left = 1, right = 1, top = 1, bottom = 1 } })
        f.modernBackdrop = true
    end
    local b = role == "root" and P.bg or P.panel
    local e = selected and P.glow or { 0.43, 0.49, 0.54 }
    if selected then b = P.violet end
    local contrast = self:Contrast()
    if contrast then
        b, e, alpha = { 0, 0, 0 }, { 1, 1, 1 }, 1
    end
    if self.modernGlass and role == "root" and f == self.frame and not contrast then
        alpha = Clamp(Setting("conceptAAlpha") or 0.96, 0.70, 1)
    end
    f:SetBackdropColor(b[1], b[2], b[3], alpha or 0.96)
    -- Softer trim than before: the gold edge is a hint, the glow marks the selected one.
    f:SetBackdropBorderColor(e[1], e[2], e[3], contrast and 1 or selected and 0.88 or role == "button" and 0.48 or 0.53)
    if f.conceptAOwned then
        f.conceptARole = role
        self:Gradient(f, role, selected, true)
        -- With the carved edges drawn, the plain border would double them.
        if role ~= "button" and f.conceptAEdges and not self.modernGlass and self:ArtOn() then f:SetBackdropBorderColor(0, 0, 0, 0) end
    end
end

local function Panel(parent, role)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f.conceptAOwned = true
    E.ApplyGlassStyle(f, 0.96)
    E.RoundGlass(f, 10)
    C:Paint(f, role)
    return f
end


local function Text(parent, size, color, template)
    local f = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    local path, _, flags = f:GetFont()
    if path then f:SetFont(path, size, flags or "") end
    local rgb = P[color or "text"]
    f:SetTextColor(rgb[1], rgb[2], rgb[3])
    f:SetJustifyH("LEFT")
    f:SetWordWrap(false)
    if E.Access and E.Access.SetBaseSize then E.Access:SetBaseSize(f, size)
    elseif E.Access and E.Access.StyleText then E.Access:StyleText(f) end
    return f
end

-- Where a tooltip goes when none is asked for: to the left of something in
-- the right part of the screen, else under it, so it stays on the screen
-- and off the cards beside it. Pure.
function C.TipAnchor(right, scale, screenW, rootScale)
    right, scale, screenW, rootScale = Finite(right), Finite(scale), Finite(screenW), Finite(rootScale)
    if right and scale and screenW and rootScale and rootScale > 0 and right * scale / rootScale > screenW * 0.55 then
        return "ANCHOR_LEFT"
    end
    return "ANCHOR_BOTTOMLEFT"
end

local function AnchorFor(owner)
    local root = UIParent
    return C.TipAnchor(Safe(owner.GetRight, owner), Safe(owner.GetEffectiveScale, owner),
        root and Safe(root.GetWidth, root), root and Safe(root.GetEffectiveScale, root))
end

-- A text cut short on screen (the game says), or true when it can't tell.
local function Truncated(fs)
    if not (fs and fs.IsTruncated) then return true end
    return Safe(fs.IsTruncated, fs) ~= false
end

local function Tooltip(owner, text, anchor)
    if not (GameTooltip and type(text) == "string" and text ~= "") then return end
    GameTooltip:SetOwner(owner, anchor or AnchorFor(owner))
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function HideTooltip()
    if GameTooltip then GameTooltip:Hide() end
end

-- A button's own words (its label), for its tooltip.
local function ButtonText(b)
    local t = b and b.label and b.label.GetText and b.label:GetText()
    if type(t) ~= "string" or t == "" then t = b and b.GetText and b:GetText() end
    return type(t) == "string" and t or ""
end

-- A button with Concept A's sheen and its whole label as a tooltip (a
-- label cut short by the button's width can still be read). tip: text or
-- a function giving it.
local function Button(parent, label, fn, tip)
    local b = E.CreateGlassButton(parent, 120, 25, label)
    b.conceptAOwned = true
    E.RoundGlass(b, 7, true)
    if b.label and b.label.GetFont then
        local path, _, flags = b.label:GetFont()
        if path then b.label:SetFont(path, 12, flags or "") end
        if E.Access and E.Access.SetBaseSize then E.Access:SetBaseSize(b.label, 12) end
    end
    local shine = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    shine:SetAllPoints()
    shine:SetTexture(C.ART_SHEEN)
    b.conceptAShine = shine
    C:Paint(b, "button")
    b:SetScript("OnClick", function()
        if not fn then return end
        local ok, err = pcall(fn)
        if not ok then Report("action", err) end
    end)
    b.conceptATip = tip
    b:SetScript("OnEnter", function(self)
        local t = self.conceptATip
        if type(t) == "function" then t = t(self) end
        if type(t) == "string" and t ~= "" then return Tooltip(self, t) end
        -- Only the label again: just when it doesn't fit on the button.
        if Truncated(self.label) then Tooltip(self, ButtonText(self)) end
    end)
    b:SetScript("OnLeave", HideTooltip)
    return b
end

-- Fit a button's label to its width (Theme.lua).
local function FitLabel(b)
    if E.FitButtonLabel and b and b.label then Safe(E.FitButtonLabel, b, b.label) end
end

-- The carved frame on a panel: four corners and four edges, made once and
-- shown with the art. The window itself (role root) gets bigger ones.
local CORNERS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
local function Corners(f)
    if not (f and f.CreateTexture) then return end
    local on = not C.modernGlass and C:ArtOn()
    -- 9.0 memory: made the first time they show (never with Modern Glass).
    if not f.conceptACorners and not on then return end
    if not f.conceptACorners then
        f.conceptACorners = {}
        for j, point in ipairs(CORNERS) do
            local t = f:CreateTexture(nil, "ARTWORK", nil, 4)
            t:SetPoint(point, f, point, 0, 0)
            t:SetTexture(C.ART_CORNER)
            -- One picture, mirrored for each corner.
            local right, bottom = j % 2 == 0, j > 2
            t:SetTexCoord(right and 1 or 0, right and 0 or 1, bottom and 1 or 0, bottom and 0 or 1)
            f.conceptACorners[j] = t
        end
        f.conceptAEdges = {}
        for j = 1, 4 do
            local t = f:CreateTexture(nil, "ARTWORK", nil, 3)
            t:SetTexture(j < 3 and C.ART_EDGE_H or C.ART_EDGE_V)
            f.conceptAEdges[j] = t
        end
    end
    local big = f.conceptARole == "root"
    local size, width = big and 38 or 20, big and 7 or 3
    for _, t in ipairs(f.conceptACorners) do t:SetSize(size, size); t:SetAlpha(big and 0.95 or 0.52); t:SetShown(on) end
    local e, pad = f.conceptAEdges, size - 2
    for _, t in ipairs(e) do t:ClearAllPoints(); t:SetAlpha(big and 0.95 or 0.44); t:SetShown(on) end
    e[1]:SetPoint("TOPLEFT", pad, 0); e[1]:SetPoint("TOPRIGHT", -pad, 0); e[1]:SetHeight(width); e[1]:SetTexCoord(0, 1, 0, 1)
    e[2]:SetPoint("BOTTOMLEFT", pad, 0); e[2]:SetPoint("BOTTOMRIGHT", -pad, 0); e[2]:SetHeight(width); e[2]:SetTexCoord(0, 1, 1, 0)
    e[3]:SetPoint("TOPLEFT", 0, -pad); e[3]:SetPoint("BOTTOMLEFT", 0, pad); e[3]:SetWidth(width); e[3]:SetTexCoord(0, 1, 0, 1)
    e[4]:SetPoint("TOPRIGHT", 0, -pad); e[4]:SetPoint("BOTTOMRIGHT", 0, pad); e[4]:SetWidth(width); e[4]:SetTexCoord(1, 0, 0, 1)
end

local function HideCorners(f)
    for _, t in ipairs(f and f.conceptACorners or {}) do t:Hide() end
    for _, t in ipairs(f and f.conceptAEdges or {}) do t:Hide() end
end

C.U = { Report = Report, Safe = Safe, Plain = Plain, Str = Str, Finite = Finite, Clamp = Clamp, Setting = Setting,
    Say = Say, Fighting = Fighting, OnOff = OnOff, Panel = Panel, Text = Text, Button = Button,
    Tooltip = Tooltip, HideTooltip = HideTooltip, Truncated = Truncated, ButtonText = ButtonText, FitLabel = FitLabel,
    Corners = Corners, HideCorners = HideCorners }

function C:Notify(s)
    if self.status then self.status:SetText(s or "") end
end

function C:Hide()
    if self.frame then self.frame:Hide() end
    -- A comparison isn't kept once the window closes.
    self.compareResult, self.dragKey = nil, nil
end

function C:IsShown()
    return self.frame ~= nil and self.frame:IsShown() and true or false
end

---------------------------------------------------------------------------
-- Opening the existing tools
---------------------------------------------------------------------------
-- An /ag command, as if typed (word and the rest of the line).
-- Nothing opens another window in a fight (development overlay 6).
local function NotInFight()
    if Fighting() then C:Notify(L["Not in a fight. Try again after it."]); return false end
    return true
end
C.U.NotInFight = NotInFight

function C:Launch(word, arg)
    if not NotInFight() then return false end
    local cmd = E.slashCommands and E.slashCommands[word]
    if not (cmd and type(cmd.fn) == "function") then
        self:Notify(L["That tool isn't in this version."])
        return false
    end
    self:Hide()
    local ok, err = pcall(cmd.fn, arg or "")
    if not ok then
        Report(word, err)
        self:Show()
        self:Notify(L["That tool couldn't open. /ag bug has the details."])
    end
    return ok
end

-- A page of the activity center in its own window (AdaptiveProgress.lua).
function C:Activity(key)
    if not NotInFight() then return false end
    local A = E.Adaptive
    if not (A and A.Open) then
        self:Notify(L["The activity center isn't loaded."])
        return false
    end
    self:Hide()
    local ok, err = pcall(A.Open, A, key)
    if not ok then
        Report(key, err)
        self:Show()
        self:Notify(L["That tool couldn't open. /ag bug has the details."])
    end
    return ok
end

-- Old links still use these view IDs. Open their modern destinations.
local oldViews = {
    foryou = "home", leveling = "guides", class = "guides", endgame = "guides", getmore = "guides",
    pvp = "guides", exploring = "routes", events = "collections", characters = "analytics",
}

-- With the Modern Glass dashboard off, the classic dashboard opens instead.
function C:Classic(view, section)
    if not NotInFight() then return false end
    if not C.Enabled() then
        local D = E.Dashboard
        self:Hide()
        if not D then return false end
        if view == "settings" and C.dashOpenSettings then
            C.dashOpenSettings(D, section)
            return true
        end
        if C.dashShow and not D:IsShown() then C.dashShow(D) end
        if view and C.dashSetView then C.dashSetView(D, view) end
        return true
    end
    if view == "settings" and self.OpenRegisteredSettings then
        return self:OpenRegisteredSettings(section) or self:OpenRegisteredSettings()
    end
    if not self:SetTab(oldViews[view] or view or "home") then self:SetTab("tools") end
    if not self:IsShown() then self:Show() end
    return true
end

-- The help center's entry for the view in front of you (9270). Its first
-- row comes back here.
C.HELP_FOR_TAB = { home = "dashboard", guides = "leveling", routes = "travel", quests = "quests", director = "director",
    dungeons = "dungeons", professions = "professions", gold = "gold", collections = "events", tools = "tools",
    analytics = "dashboard", settings = "settings" }
function C:OpenHelp()
    local PH = E.ProductHelp
    if not (PH and PH.OpenFrom) then
        self:Notify(L["The help center isn't loaded."])
        return false
    end
    local tab = self.tab
    local id = self.HELP_FOR_TAB[tab] or "dashboard"
    if PH.Exists and not PH:Exists(id) then id = "dashboard" end
    local back = { label = L["Concept A dashboard"], run = function() C:Show(); C:SetTab(tab) end }
    local ok = PH:OpenFrom(id, back)
    if ok then self:Hide() end
    return ok and true or false, id
end

---------------------------------------------------------------------------
-- Pages inside the window. Activity center pages come from the activity
-- center itself (A:Rows with a bridge, so its links stay here); Concept A's
-- own pages start with "@" (ConceptACards.lua). Other tools keep their own
-- windows.
---------------------------------------------------------------------------
function C:OpenEmbedded(key, title)
    if type(key) ~= "string" or key == "" or #key > 160 then return false end
    if self.inAction then
        -- A row is running: go there once it's done.
        self.pending = { key, title }
        return true
    end
    local A = E.Adaptive
    if key:sub(1, 1) ~= "@" and not (A and type(A.Rows) == "function") then return self:Activity(key) end
    if self.embedded ~= key then self.pageStatus = nil end
    self.embedded, self.embedTitle, self.embedPage, self.embedRows = key, title, 1, nil
    if not (C.EDIT_PAGES and C.EDIT_PAGES[key]) then self.editStatus = nil end
    if self.scroll then self.scroll:SetVerticalScroll(0) end
    if self:IsShown() then self:Render() end
    return true
end

function C:CloseEmbedded()
    self.embedded, self.embedTitle, self.embedRows = nil, nil, nil
    if self.scroll then self.scroll:SetVerticalScroll(0) end
    self:Render()
end

-- The bridge A:Rows uses for its own links: another page opens here, and
-- "close" closes Concept A.
C.bridge = {
    open = function(key) return C:OpenEmbedded(key) end,
    close = function() C:Hide() end,
}

-- A click on a row of an inside page. Some providers open the next page
-- with Adaptive:Open themselves; while the row runs, that page comes here
-- (A.redirect, AdaptiveProgress.lua), then the old handling is back.
function C:EmbeddedAction(fn, label)
    if type(fn) ~= "function" then return false end
    local A = E.Adaptive
    local before = self.embedded
    local oldRedirect = A and A.redirect
    local statusBefore = self.pageStatus
    self.inAction, self.pending = true, nil
    if A then A.redirect = function(page) C.pending = { page or "home" }; return true end end
    local ok, err = pcall(fn)
    if A then A.redirect = oldRedirect end
    self.inAction = false
    local target = self.pending
    self.pending = nil
    if not ok then
        Report("page row", err)
        self:Notify(L["That tool couldn't open. /ag bug has the details."])
        return false
    end
    if target then
        -- What the row said (a refusal) stays on the page it goes to.
        local said = self.pageStatus ~= statusBefore and self.pageStatus or nil
        local opened = self:OpenEmbedded(target[1], target[2] or label)
        if said and not self.pageStatus then
            self.pageStatus = said
            self.embedRows = nil
            if self:IsShown() then self:Render() end
        end
        return opened
    end
    if self:IsShown() and self.embedded == before then
        self.embedRows = nil
        self:Render()
    end
    return true
end

function C:PageMove(delta)
    self.embedPage = (self.embedPage or 1) + (delta or 0)
    if self.scroll then self.scroll:SetVerticalScroll(0) end
    self:Render()
end

---------------------------------------------------------------------------
-- The home cards: your order and the cards you folded. Only names from the
-- fixed lists below are kept; anything else in the saved table is dropped.
---------------------------------------------------------------------------
C.HOME_KEYS = { "guide", "director", "route", "quest", "profession", "risk", "collection", "activity", "pinned" }
C.CRITICAL = { risk = true } -- the danger card can't be folded

local function HomeKey(k)
    for _, h in ipairs(C.HOME_KEYS) do if h == k then return true end end
    return false
end

-- A card name another view may fold: "<view>:<n>" or "professions:<sub>:<n>".
function C.FoldableKey(k)
    if type(k) ~= "string" or #k > 40 then return false end
    if HomeKey(k) then return not C.CRITICAL[k] end
    local tab, n = k:match("^(%l+):(%d)$")
    if tab and tab ~= "home" and tab ~= "professions" and tonumber(n) >= 1 and tonumber(n) <= C.MAX_CARDS then
        for _, t in ipairs(C.TABS or {}) do if t[1] == tab then return true end end
        return false
    end
    local sub, m = k:match("^professions:(%l+):(%d)$")
    if sub and tonumber(m) >= 1 and tonumber(m) <= C.MAX_CARDS then
        for _, t in ipairs(C.PROF_TABS or {}) do if t[1] == sub then return true end end
    end
    return false
end

-- The window's saved place: a known anchor on both sides and finite
-- offsets within a screen of the middle; anything else is nil. Pure.
C.ANCHORS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }
function C.SafePosition(pos, screenW, screenH)
    if type(pos) ~= "table" or not C.ANCHORS[pos[1]] then return nil end
    local rel = pos[2] == nil and pos[1] or pos[2]
    if not C.ANCHORS[rel] then return nil end
    local x, y = Finite(pos[3]), Finite(pos[4])
    if not (x and y) then return nil end
    local w, h = Finite(screenW) or 4096, Finite(screenH) or 4096
    return { pos[1], rel, Clamp(x, -w, w), Clamp(y, -h, h) }
end

C.LAYOUT_SCHEMA = 2

-- The saved layout, cleaned. create: make the table when there's none.
function C:LayoutState(create)
    if type(AetherGuideDB) ~= "table" then return { order = {}, collapsed = {} } end
    local d = AetherGuideDB.conceptALayout
    if type(d) ~= "table" then
        if not create then return { order = {}, collapsed = {} } end
        d = { schema = C.LAYOUT_SCHEMA }
        AetherGuideDB.conceptALayout = d
    end
    if d.schema ~= C.LAYOUT_SCHEMA then d.schema = C.LAYOUT_SCHEMA end
    if type(d.order) ~= "table" then d.order = {} end
    if type(d.collapsed) ~= "table" then d.collapsed = {} end
    local order, seen = {}, {}
    for j = 1, #C.HOME_KEYS do
        local k = d.order[j]
        if HomeKey(k) and not seen[k] then seen[k] = true; order[#order + 1] = k end
    end
    d.order = order
    for k, v in pairs(d.collapsed) do
        if v ~= true or not C.FoldableKey(k) then d.collapsed[k] = nil end
    end
    return d
end

function C:HomeOrder()
    local d = self:LayoutState()
    local out, seen = {}, {}
    for _, k in ipairs(d.order) do seen[k] = true; out[#out + 1] = k end
    for _, k in ipairs(C.HOME_KEYS) do if not seen[k] then out[#out + 1] = k end end
    return out
end

function C:IsCollapsed(key)
    if not C.FoldableKey(key) then return false end
    return self:LayoutState().collapsed[key] == true
end

-- A home card one place up (-1) or down (+1).
function C:MoveCard(key, dir)
    if not HomeKey(key) then return false end
    local order = self:HomeOrder()
    for j, k in ipairs(order) do
        if k == key then
            local to = j + (dir or -1)
            if to < 1 or to > #order then return false end
            order[j], order[to] = order[to], order[j]
            break
        end
    end
    self:LayoutState(true).order = order
    if self:IsShown() then self:Render(true) end
    return true
end

-- A home card dropped on another: it takes that card's place.
function C:MoveCardTo(key, target)
    if key == target or not HomeKey(key) or not HomeKey(target) or Fighting() then return false end
    local order = self:HomeOrder()
    local from, to
    for j, k in ipairs(order) do
        if k == key then from = j end
        if k == target then to = j end
    end
    table.remove(order, from)
    table.insert(order, to, key)
    self:LayoutState(true).order = order
    if self:IsShown() then self:Render(true) end
    return true
end

function C:ToggleCard(key)
    if not C.FoldableKey(key) then return false end
    local d = self:LayoutState(true)
    d.collapsed[key] = (not d.collapsed[key]) or nil
    if self:IsShown() then self:Render(true) end
    return true
end

function C:ResetLayout()
    if type(AetherGuideDB) == "table" then AetherGuideDB.conceptALayout = nil end
    if self:IsShown() then self:Render() end
end

-- Names the cards of the view (home: by what they are; others: by place)
-- and puts the home ones in your order.
function C:Arrange(cards)
    if self.embedded or (self.modernGlass and self.tab == "home") then return cards end
    local prefix = self.tab .. ":" .. (self.tab == "professions" and (self.profTab .. ":") or "")
    for j, c in ipairs(cards) do
        if self.tab ~= "home" or not c.key then c.key = prefix .. j end
        c.critical = C.CRITICAL[c.key] or false
        c.collapsed = not c.critical and self:IsCollapsed(c.key)
    end
    if self.tab ~= "home" then return cards end
    local by, out = {}, {}
    for _, c in ipairs(cards) do by[c.key] = c end
    for _, k in ipairs(self:HomeOrder()) do if by[k] then out[#out + 1] = by[k]; by[k] = nil end end
    for _, c in ipairs(cards) do if by[c.key] then out[#out + 1] = c end end
    return out
end

---------------------------------------------------------------------------
-- Size and see-through
---------------------------------------------------------------------------
C.WIDTH, C.HEIGHT = 1180, 690
C.MIN_SCALE = 0.5
C.SCALES = { 0.70, 0.80, 0.90, 1, 1.10, 1.20 }
C.ALPHAS = { 0.70, 0.80, 0.90, 0.96, 1 }

-- The window's scale: your size setting, made smaller when the screen
-- (after the game's UI scale) has less room, so it always fits (9051).
function C.ScaleFor(screenW, screenH, wanted)
    local s = Clamp(wanted or 1, 0.60, 1.20)
    screenW, screenH = Finite(screenW), Finite(screenH)
    if screenW and screenW > 0 then s = math.min(s, (screenW - 24) / C.WIDTH) end
    if screenH and screenH > 0 then s = math.min(s, (screenH - 24) / C.HEIGHT) end
    return math.max(C.MIN_SCALE, s)
end

function C:Fit()
    if not self.frame then return end
    if self.ApplyLayout then self:ApplyLayout() end
    local w = GetScreenWidth and Safe(GetScreenWidth)
    local h = GetScreenHeight and Safe(GetScreenHeight)
    self.frame:SetScale(C.ScaleFor(w, h, Setting("conceptAScale")))
    self.frame:SetAlpha((self.modernGlass or self:Contrast()) and 1 or Clamp(Setting("conceptAAlpha") or 0.96, 0.65, 1))
end

-- The next value in a list after v (back to the first after the last).
local function NextIn(list, v)
    v = Finite(v)
    for _, x in ipairs(list) do
        if v and x > v + 0.001 then return x end
    end
    return list[1]
end
C.NextIn = NextIn

function C:CycleScale()
    E:SetSetting("conceptAScale", NextIn(C.SCALES, Setting("conceptAScale") or 1))
    self:Fit()
    self:Render()
end

function C:CycleAlpha()
    E:SetSetting("conceptAAlpha", NextIn(C.ALPHAS, Setting("conceptAAlpha") or 0.96))
    self:Fit()
    self:Render()
end

---------------------------------------------------------------------------
-- Settings (Tracker and display), all off by default
---------------------------------------------------------------------------
local function Percent(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end
local scaleChoices, alphaChoices = {}, {}
for _, v in ipairs(C.SCALES) do scaleChoices[#scaleChoices + 1] = { value = v, label = Percent(v) } end
for _, v in ipairs(C.ALPHAS) do alphaChoices[#alphaChoices + 1] = { value = v, label = Percent(v) } end
-- The tracker's own size and see-through: 0 keeps the theme's.
local trackerScales, trackerAlphas = { { value = 0, label = L["The theme's"] } }, { { value = 0, label = L["The theme's"] } }
for _, v in ipairs(scaleChoices) do trackerScales[#trackerScales + 1] = v end
for _, v in ipairs(alphaChoices) do trackerAlphas[#trackerAlphas + 1] = v end
C.TRACKER_SCALES, C.TRACKER_ALPHAS = trackerScales, trackerAlphas

local function TrackerChanged() if C.TrackerRefresh then C:TrackerRefresh() end end
local function TrackerExtras() if C.TrackerPreview then C:TrackerPreview() end end

E:RegisterSetting({ key = "conceptADashboard", section = "display", default = C.PRIMARY,
    label = L["Modern Glass dashboard"],
    tooltip = L["The gear and /ag dashboard open the Modern Glass dashboard. Off: the classic dashboard."],
    onChange = function(v)
        if not v then C:Hide() end
        -- The theme drawn again puts AetherGuide's own dialogs back too.
        if not v and E.ApplyLiveGlassTheme and not Fighting() then Safe(E.ApplyLiveGlassTheme)
        elseif C.SkinAllSpecialists then C:SkinAllSpecialists() end
    end })
E:RegisterSetting({ key = "conceptATracker", section = "display", default = C.PRIMARY,
    label = L["Modern Glass tracker"],
    tooltip = L["The tracker and arrow in the Modern Glass look. Off: the classic tracker in your theme."],
    onChange = function() if C.GlassTrackerSwitch then C:GlassTrackerSwitch() end; TrackerChanged() end })
E:RegisterSetting({ key = "conceptATrackerScale", section = "display", default = 0, choices = trackerScales,
    label = L["Tracker scale"],
    tooltip = L["Adjust the tracker scale."],
    onChange = TrackerChanged })
E:RegisterSetting({ key = "conceptATrackerAlpha", section = "display", default = 0, choices = trackerAlphas,
    label = L["Tracker opacity"],
    tooltip = L["Adjust the tracker opacity."],
    onChange = TrackerChanged })
E:RegisterSetting({ key = "conceptALayoutPreset", section = "display", default = "auto",
    choices = { { value = "auto", label = L["Automatic"] }, { value = "compact", label = L["Compact"] }, { value = "wide", label = L["Wide"] } },
    label = L["Window layout"],
    tooltip = L["Automatic fits the window to your screen; Compact keeps it small; Wide uses a large screen."],
    onChange = function() C:Fit(); if C:IsShown() then C:Render(true) end end })
E:RegisterSetting({ key = "conceptATrackerDensity", section = "display", default = "standard",
    choices = { { value = "standard", label = L["Standard"] }, { value = "minimal", label = L["Minimal"] }, { value = "detailed", label = L["Detailed"] } },
    label = L["Tracker detail"],
    tooltip = L["Choose a short, standard, or longer upcoming-step preview."],
    onChange = TrackerExtras })
E:RegisterSetting({ key = "conceptAArt", section = "display", default = true,
    label = L["Interface artwork"],
    tooltip = L["Ornaments, corners, sheen and the decorative pictures. High contrast always hides them."],
    onChange = function() TrackerChanged(); if C.SkinAllSpecialists then C:SkinAllSpecialists() end; if C:IsShown() then C:Render(true) end end })
E:RegisterSetting({ key = "conceptAAutoRefresh", section = "display", default = false,
    label = L["Auto-refresh Today"],
    tooltip = L["When your step changes, the Today view refreshes a moment later (only while it's open, never in a fight). Other views wait for Refresh."] })
E:RegisterSetting({ key = "conceptAMotion", section = "display", default = false,
    label = L["Dashboard opening fade"],
    tooltip = L["A short fade when the dashboard opens. Off by default."] })
E:RegisterSetting({ key = "conceptAScale", section = "display", default = 1, choices = scaleChoices,
    label = L["Window size"],
    tooltip = L["The dashboard scales down when the screen has less room."],
    onChange = function() C:Fit() end })
E:RegisterSetting({ key = "conceptAAlpha", section = "display", default = 0.96, choices = alphaChoices,
    label = L["Window opacity"],
    tooltip = L["Adjust the dashboard opacity."],
    onChange = function() C:Fit() end })

---------------------------------------------------------------------------
-- Ways in: the gear, /ag dashboard, /ag concepta
---------------------------------------------------------------------------
-- The gear: Concept A when it's on (unless the gear opens settings).
local oldGear = E.OnGearClick
E.OnGearClick = function(...)
    if C.Enabled() then
        if E:GetSetting("gearOpensSettings") ~= true then return C:Toggle() end
        if C:IsShown() and C.tab == "settings" then C:Hide(); return true end
        return E:ShowSettingsSection()
    end
    if C:IsShown() then C:Hide() end
    if oldGear then return oldGear(...) end
end

do
    local dash = E.slashCommands and E.slashCommands.dashboard
    if dash and type(dash.fn) == "function" then
        local original = dash.fn
        dash.fn = function(...)
            if C.Enabled() then return C:Toggle() end
            C:Hide()
            return original(...)
        end
    end
    -- With Modern Glass on, the classic dashboard's ways in open it instead;
    -- with it off they keep their own behaviour.
    local D = E.Dashboard
    if D then
        C.dashShow, C.dashToggle, C.dashOpenSettings = D.Show, D.Toggle, D.OpenSettings
        C.dashSetView, C.dashShowPack, C.dashOpenSearch = D.SetView, D.ShowPack, D.OpenSearch
        function D:Show(...)
            if not C.Enabled() and C.dashShow then return C.dashShow(self, ...) end
            return C:Classic("home")
        end
        function D:Toggle(...)
            if not C.Enabled() and C.dashToggle then return C.dashToggle(self, ...) end
            return C:Toggle()
        end
        function D:OpenSettings(id, ...)
            if not C.Enabled() and C.dashOpenSettings then return C.dashOpenSettings(self, id, ...) end
            return C:Classic("settings", id)
        end
        function D:SetView(id, ...)
            if not C.Enabled() and C.dashSetView then return C.dashSetView(self, id, ...) end
            return C:Classic(id)
        end
        function D:ShowPack(addon, ...)
            if not C.Enabled() and C.dashShowPack then return C.dashShowPack(self, addon, ...) end
            if not addon or not C.GuideFilters then return false end
            local f = C:GuideFilters()
            f.mode, f.pack, f.kind, f.owned, f.level, f.query = "all", addon, "all", false, false, ""
            C.guidePage = 1
            return C:Classic("guides")
        end
        function D:OpenSearch(...)
            if not C.Enabled() and C.dashOpenSearch then return C.dashOpenSearch(self, ...) end
            if not C:IsShown() then C:Show() end
            if C.search and C.search.SetFocus then C.search:SetFocus() end
            return true
        end
    end
end

C.VIEWS_HELP = "home, guides, routes, quests, director, dungeons, professions, gold, collections, tools, analytics, settings"
-- /ag glass: open the Modern Glass dashboard (or a view of it); on and off
-- switch the dashboard and tracker between Modern Glass and the classic look.
local function OpenModern(rest)
    local cmd = (Str(rest):match("^%s*(%S*)") or ""):lower()
    if cmd == "on" or cmd == "off" then
        local on = cmd == "on"
        E:SetSetting("conceptADashboard", on)
        E:SetSetting("conceptATracker", on)
        if on then C:Show() else C:Hide() end
        Say(on and L["Modern Glass is on: the dashboard and tracker use it. /ag glass off brings back the classic ones."]
            or L["The classic dashboard and tracker are back. /ag glass on returns to Modern Glass."])
        return true
    end
    if cmd == "layout" then C:Show(); return C:SetTab("settings") end
    if cmd == "" then return C:Toggle() end
    if C:SetTab(oldViews[cmd] or cmd) then return C:Show() end
    Say((L["/ag glass: on, off, layout, or a view: %s"]):format(C.VIEWS_HELP))
    return false
end

E:RegisterSlash("glass", OpenModern, L["the Modern Glass dashboard: on, off, or a view (home, guides, tools...)"])
-- Old macros keep working; classic and guided mean the classic look now.
E:RegisterSlash("concepta", function(rest)
    local cmd = (Str(rest):match("^%s*(%S*)") or ""):lower()
    if cmd == "classic" then cmd = "off" elseif cmd == "guided" or cmd == "advanced" then cmd = "" end
    return OpenModern(cmd)
end, nil, true)

---------------------------------------------------------------------------
-- Keeping it current
---------------------------------------------------------------------------
E:RegisterCallback("GLASS_THEME_APPLIED", function()
    if C.StyleTracker then C:StyleTracker() end
    if C:IsShown() then C:Fit(); C:Render(true) end
end)

E:RegisterCallback("ENGINE_READY", function()
    if C.HookTracker then C:HookTracker() end
    if C.StyleTracker then C:StyleTracker() end
end)

-- Only the cheap tracker extras follow each step; the open dashboard says
-- so and waits for Refresh, so no provider runs on every step.
E:RegisterCallback("STEP_CHANGED", function()
    C.cardCache = nil
    if C.TrackerPreview then C:TrackerPreview() end
    if not C:IsShown() then return end
    C:Notify(L["Your step changed. Refresh shows it."])
    C:QueueHomeRefresh()
end)

-- With "refreshes by itself" on: one redraw of the home view a moment after
-- a run of step changes (one timer for the whole run), only while home is
-- open and out of a fight. No polling.
C.REFRESH_DELAY = 0.4
local function HomeOpen() return C:IsShown() and C.tab == "home" and not C.embedded end
function C:QueueHomeRefresh()
    if Setting("conceptAAutoRefresh") ~= true or self.refreshQueued or not HomeOpen() or Fighting() then return false end
    if not (C_Timer and C_Timer.After) then return false end
    self.refreshQueued = true
    C_Timer.After(C.REFRESH_DELAY, function()
        C.refreshQueued = nil
        if HomeOpen() and not Fighting() and Setting("conceptAAutoRefresh") == true then C:Render() end
    end)
    return true
end

-- The game's UI scale or the screen changed while it's open: fit it again.
local function Refit()
    if C:IsShown() then C:Fit() end
end
E:OnGameEvent("UI_SCALE_CHANGED", "ConceptA", Refit)
-- Changes asked for in a fight (the tracker's look and size, the specialist
-- windows) wait for its end, then run once.
E:OnGameEvent("PLAYER_REGEN_ENABLED", "ConceptA", function()
    if C.trackerDeferred then
        C.trackerDeferred = nil
        C:TrackerRefresh()
    end
    if C.specialistDeferred then
        C.specialistDeferred = nil
        if C.SkinOwnDialogs then C:SkinOwnDialogs() end
        if C.SkinAllSpecialists then C:SkinAllSpecialists() end
    end
end)
E:OnGameEvent("DISPLAY_SIZE_CHANGED", "ConceptA", Refit)
