-- AetherGuide/ConceptA.lua
-- The Concept A files: what the Modern Glass dashboard and tracker
-- (GlassDashboard.lua, GlassTracker.lua, drawn with GlassFrame.lua) show.
-- The Concept A window, its guided mode, layouts, art and tracker look were
-- replaced by Modern Glass and retired (10-110); these files now build the
-- cards and pages Glass draws, and keep the ways in.
--   /ag glass               open or close the Modern Glass dashboard
--   /ag glass on | off      Modern Glass or the classic dashboard and tracker
--   /ag glass layout        the Settings view
--   /ag glass <view>        open on one view (home, guides, routes, quests, ...)
--   /ag concepta ...        the same (old macros keep working; classic means off)
--
-- The files:
--   ConceptA.lua         this one: shared helpers, opening the existing tools,
--                        pages shown inside the window, settings and the ways in
--   ConceptACards.lua    what each view and each inside page shows
--   ConceptAWindow.lua   the icon atlas, the route preview map, switching
--                        views, and moving through the controls with keys
--   ConceptATrackerBody.lua  the tracker's notes in sections and a step's
--                        objectives (for GlassTracker.lua)
--   ConceptAWorkspaces.lua  the Studio and Trading desk pages, the look on the
--                        shared specialist windows and AetherGuide's own dialogs,
--                        and the result viewer for the list windows
--   ConceptAEditor.lua   the route editor inside the window (RouteEditor.lua's own logic)
--   ConceptAFactory.lua  Guide Factory, Studio rules and checks, recipe trees, crafting
--                        projects, instances and collection goals inside the window
--   ConceptAExchange.lua the text window (import, export, copy) and step notes
--   ConceptAGuides.lua   the guide browser (the Guides view, filters, a preview,
--                        then a separate Select)
--   ConceptAGold.lua     the Gold view, read from the gold modules, and the gold goal
--
-- Never opens a Blizzard window (no ShowUIPanel, Toggle*, or Show on a
-- Blizzard frame): on WoW: Forever that runs the game's panel layout
-- tainted and blocks the action bars in the next fight.
--
-- The existing engines stay in charge: these files only show what other
-- modules already know (the active guide, observed profession skill, the
-- Adventure Director, collections, the activity log, Hardcore risk, the
-- activity center's own rows) and open the existing tools for the rest. They
-- never make up data: the map draws the next few guide points, says that
-- they are not a checked walking path, and draws no dotted line between
-- them in Hardcore.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local C = { tab = "home", profTab = "overview", embedPage = 1, craftCount = 1 }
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
C.MAX_ROWS, C.MAX_ACTIONS = 6, 4
C.MAX_CRAFTS = 100
C.ART_ORNAMENT = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Ornament"
C.ART_SHEEN = "Interface\\AddOns\\AetherGuide\\Art\\ConceptASheen"
C.ART_ICONS = "Interface\\AddOns\\AetherGuide\\Art\\ConceptA10Icons"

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

function C:Contrast()
    if E.RemasterStyle then return E.RemasterStyle:Contrast() end
    return E.Access and E.Access.HighContrast and E.Access:HighContrast() and true or false
end

-- Decorative art (ornaments, corners, sheen, header pictures): off with
-- high contrast or the art setting.
function C:ArtOn()
    if E.RemasterStyle then return E.RemasterStyle:Art() end
    return not self:Contrast() and Setting("conceptAArt") ~= false
end

C.DENSITIES = { standard = true, minimal = true, detailed = true }
function C.Density()
    local d = Setting("conceptATrackerDensity")
    return C.DENSITIES[d] and d or "standard"
end

-- Hardcore: the realm's rules or a Hardcore-safe guide. No dotted lines then.
function C:Hardcore()
    local SW = E.SafeWay
    if SW and SW.IsHardcore then return Safe(SW.IsHardcore, SW) == true end
    return Safe(E.IsHardcoreProfile, E) == true
end

function C:Paint(f, role, selected, alpha)
    if not (f and f.SetBackdropColor) then return end
    if f.conceptAShine then
        f.conceptAShine:SetShown(self:ArtOn())
        f.conceptAShine:SetAlpha(selected and 0.18 or 0.08)
    end
    if (f.conceptAOwned or f.modernTrackerSurface) and f.SetBackdrop and not f.modernBackdrop then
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
    f:SetBackdropColor(b[1], b[2], b[3], alpha or 0.96)
    -- Softer trim than before: the gold edge is a hint, the glow marks the selected one.
    f:SetBackdropBorderColor(e[1], e[2], e[3], contrast and 1 or selected and 0.88 or role == "button" and 0.48 or 0.53)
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

C.U = { Report = Report, Safe = Safe, Plain = Plain, Str = Str, Finite = Finite, Clamp = Clamp, Setting = Setting,
    Say = Say, Fighting = Fighting, OnOff = OnOff, Panel = Panel, Text = Text, Button = Button,
    Tooltip = Tooltip, HideTooltip = HideTooltip, Truncated = Truncated, ButtonText = ButtonText, FitLabel = FitLabel }

function C:Notify(s)
    if self.status then self.status:SetText(s or "") end
end

function C:Hide()
    if self.frame then self.frame:Hide() end
    -- A comparison isn't kept once the window closes.
    self.compareResult = nil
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
    if E.CompanionNav then E.CompanionNav:Remember(key) end
    if self.embedded ~= key then self.pageStatus = nil end
    self.embedded, self.embedTitle, self.embedPage, self.embedRows = key, title, 1, nil
    if not (C.EDIT_PAGES and C.EDIT_PAGES[key]) then self.editStatus = nil end
    if self.scroll then self.scroll:SetVerticalScroll(0) end
    if self:IsShown() then self:Render() end
    return true
end

function C:CloseEmbedded()
    if E.CompanionNav then E.CompanionNav:Clear() end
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

-- The theme drawn again: the classic tracker gets its own look back, and
-- the Glass tracker follows SETTING_CHANGED (GlassTracker.lua). In a fight
-- it waits for the fight's end (one refresh, PLAYER_REGEN_ENABLED below).
function C:TrackerRefresh()
    if Fighting() then C.trackerDeferred = true; return end
    if E.ApplyLiveGlassTheme then Safe(E.ApplyLiveGlassTheme) end
end
local function TrackerChanged() C:TrackerRefresh() end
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
E:RegisterSetting({ key = "conceptAScale", section = "display", default = 1, choices = scaleChoices,
    label = L["Window size"],
    tooltip = L["The dashboard scales down when the screen has less room."],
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
end, L["the Modern Glass dashboard: on, off, or a view (home, guides, tools...)"], true)

---------------------------------------------------------------------------
-- Keeping it current
---------------------------------------------------------------------------
E:RegisterCallback("GLASS_THEME_APPLIED", function()
    if C:IsShown() then C:Fit(); C:Render(true) end
end)

-- The open dashboard says the step changed and waits for Refresh (or the
-- auto-refresh of Today), so no provider runs on every step.
E:RegisterCallback("STEP_CHANGED", function()
    C.cardCache = nil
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
