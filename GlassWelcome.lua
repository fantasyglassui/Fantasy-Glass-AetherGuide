-- AetherGuide/GlassWelcome.lua
-- 10.0 new-player experience in the Modern Glass look (10-201, 10-202,
-- 10-203, 10-206). One Glass card in the middle of the screen, made once
-- and drawn again for each of:
--   * Start here (10-202): the first time AetherGuide runs on an account,
--     "Level a new character", "Continue a character" or "Hardcore". The
--     first and last pick the best installed guide of that family for the
--     character (StartAnywhere's ranking) and select it with
--     Engine:SelectGuide, which keeps your place in it; "Continue" shows
--     the pick-up card. Or close it: nothing changes.
--   * Pick up where you are (10-203): from your level, your zone, the quests
--     in your log and the quests you've handed in (StartAnywhere and
--     CampaignContinuity), the best chapter and step in your installed
--     guides, "Start at step N of <chapter>" and why. It only moves you when
--     you click Start; "Not now" asks again a few levels later, as the
--     route notice does.
--   * What's new (10-206): once after each update, the release's highlights
--     from Changes.lua. The version you saw is AetherGuideDB.seenNews (one
--     string).
-- And the tour (10-201): three pointers, each a small Glass card beside
-- what it talks about with a blue ring round it: Today's Continue guide,
-- the tracker's Next and the Guides tab. It runs once per account
-- (AetherGuideDB.glassTourSeen), after the start-here card the first time;
-- Skip tour ends it, the help pages and /ag tour show it again. Never in a
-- fight: it waits, and a fight that starts during it hides it until the
-- fight ends.
-- With Modern Glass off, Welcome.lua and Tour.lua work as before.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local C, G = E.ConceptA, E.GlassFrame
if not (C and G) then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GW = {}
E.GlassWelcome = GW
GW.CARD_W = 460
GW.TOUR_W = 300
GW.PAD = 22
GW.OTHERS = 2       -- other places listed under the best one
GW.HIGHLIGHTS = 4   -- lines of the release notes on the What's new card

local function Fighting() return C.U and C.U.Fighting and C.U.Fighting() or false end
local function Safe(fn, ...) if type(fn) ~= "function" then return nil end; local ok, a, b = pcall(fn, ...); if ok then return a, b end end
local function Say(text) if E.Out then E.Out(E:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end end
local function PlayerLevel()
    local level = UnitLevel and E.Plain(UnitLevel("player"))
    return math.max(tonumber(level) or 1, tonumber(E.knownLevel) or 0)
end

-- Is Modern Glass the dashboard in use?
function GW:GlassOn() return C.Enabled() == true end

---------------------------------------------------------------------------
-- The card
---------------------------------------------------------------------------
function GW:Frame()
    if self.frame then return self.frame end
    local f = G.Surface(UIParent, .98, "AetherGuideGlassWelcome", G.STATE.window)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not Fighting() then self:StartMoving() end end)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    f.body = G.Canvas(f)
    f.body:SetAllPoints()
    local close = G.Button(f)
    G.Style(close, "×", function() f:Hide() end, "plain", L["Close"])
    close.label:ClearAllPoints()
    close.label:SetPoint("CENTER", 0, 1)
    close.label:SetJustifyH("CENTER")
    G.SetFont(close.label, 18)
    close:SetSize(30, 30)
    close:SetPoint("TOPRIGHT", -10, -10)
    f.close = close
    f:HookScript("OnHide", function() GW:Closed() end)
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideGlassWelcome") end
    self.frame = f
    return f
end

function GW:IsOpen() return self.frame ~= nil and self.frame:IsShown() == true end

-- view: { kind, kicker, title, lines = { text or { text, tone } }, rows =
-- { directory rows }, rowsTitle, actions = { { label, run, primary } }, onClose }
function GW:Draw(view)
    local f = self:Frame()
    local body, pad = f.body, self.PAD
    local w = math.floor(self.CARD_W * math.min(1.3, G.Grow(1000) / 1000) + .5)
    local inner = w - pad * 2
    f:SetWidth(w)
    G.Reset(body)
    local y = pad
    if view.kicker then y = G.Line(body, G.Caps(view.kicker), pad, y, inner - 36, 12, "accent", "bold", nil, 6) end
    y = G.Line(body, view.title, pad, y, inner - 36, 20, "white", "bold", nil, 10)
    local record = { kind = view.kind, title = view.title, lines = {}, rows = {}, actions = {} }
    for _, line in ipairs(view.lines or {}) do
        local text, tone = line, "muted"
        if type(line) == "table" then text, tone = line[1], line[2] or "muted" end
        y = G.Line(body, text, pad, y, inner, 14, tone, nil, nil, 8)
        record.lines[#record.lines + 1] = text
    end
    if view.rows and #view.rows > 0 then
        y = y + 4
        if view.rowsTitle then
            y = G.Line(body, G.Caps(view.rowsTitle), pad, y, inner, 11, "label", "bold", nil, 6)
            record.rowsTitle = view.rowsTitle
        end
        for _, row in ipairs(view.rows) do
            y = G.DirectoryRow(body, row, pad, y, inner)
            record.rows[#record.rows + 1] = row.label
        end
    end
    local actions = view.actions or {}
    if #actions > 0 then
        y = y + 8
        local h, gap = G.Grow(36), 10
        -- Two to a row at most; with three or more the primary has a row of its own.
        local rows = {}
        if #actions >= 3 then
            rows[1] = { actions[1] }
            rows[2] = {}
            for i = 2, #actions do rows[2][#rows[2] + 1] = actions[i] end
        else
            rows[1] = actions
        end
        for r, list in ipairs(rows) do
            if r > 1 then y = y + h + gap end
            local bw = math.floor((inner - gap * (#list - 1)) / #list)
            for i, a in ipairs(list) do
                local button = G.Take(body, "button")
                G.Style(button, a.label, a.run, a.primary and "primary" or "button", a.tip)
                G.SetFont(button.label, 14, "bold")
                button.label:ClearAllPoints()
                button.label:SetPoint("LEFT", 8, 0)
                button.label:SetPoint("RIGHT", -8, 0)
                button.label:SetJustifyH("CENTER")
                G.Place(button, body, pad + (i - 1) * (bw + gap), y, bw, h)
                G.FitLabel(button)
                record.actions[#record.actions + 1] = { label = a.label, primary = a.primary == true }
            end
        end
        y = y + h
    end
    f:SetHeight(y + pad)
    self.view, self.last = view, record
    f:Show()
    return f
end

function GW:Hide() if self.frame then self.frame:Hide() end end

-- The card went away (a button, ×, Escape): what the view wants then, once.
function GW:Closed()
    local view = self.view
    self.view = nil
    if view and type(view.onClose) == "function" then
        local ok, err = pcall(view.onClose)
        if not ok and E.ReportError then E:ReportError("glass welcome", err) end
    end
end

-- Close the card without its onClose (a choice made on it).
local function Done()
    GW.view = nil
    GW:Hide()
end

---------------------------------------------------------------------------
-- Picking a guide (10-202, 10-203)
---------------------------------------------------------------------------
-- The guide families each choice takes (Registry.lua's GuidePurpose).
GW.FAMILIES = {
    new = { purposes = { starter = true, campaign = true }, load = "campaign" },
    hardcore = { purposes = { hardcore = true }, starterUnder = 12, load = "hardcore" },
}

-- Load a campaign family that isn't loaded yet (its own add-on, on demand).
local function LoadFamily(family)
    if not family or Fighting() then return end
    if E.IsCampaignFamilyLoaded and Safe(E.IsCampaignFamilyLoaded, E, family) then return end
    if E.LoadCampaignFamily then Safe(E.LoadCampaignFamily, E, family) end
    local SA = E.StartAnywhere
    if SA and SA.InvalidateRank then SA:InvalidateRank() end
end

-- The best place for this character in a family: a StartAnywhere result
-- ({ guide, idx, why, expected, ... }) or nil. Pure but for what it reads.
function GW:BestOf(kind)
    local fam = self.FAMILIES[kind]
    local SA = E.StartAnywhere
    if not (fam and SA and SA.Rank) then return nil end
    LoadFamily(fam.load)
    local level = PlayerLevel()
    for _, r in ipairs(Safe(SA.Rank, SA) or {}) do
        local purpose = E.GuidePurpose and E:GuidePurpose(r.guide)
        if fam.purposes[purpose] or (fam.starterUnder and purpose == "starter" and level < fam.starterUnder) then
            return r
        end
    end
    return nil
end

-- A guide's name as a chapter: its short title, and the part of it
-- (GuideChapters.lua) the step is in when the guide has named parts.
function GW.ChapterName(guide, idx)
    local name = tostring(guide.shortTitle or guide.title or guide.id or "")
    local GC = E.GuideChapters
    if GC and GC.For and GC.Find then
        local c = GC.Find(GC:For(guide), idx)
        if c and type(c.title) == "string" and c.title ~= "" and c.title ~= name then name = name .. " · " .. c.title end
    end
    return name
end

-- Why a place was picked, as a line: the level, then StartAnywhere's reasons.
function GW.WhyLines(s)
    local out = {}
    local expected = tonumber(s.expected)
    if expected then
        out[#out + 1] = (L["You're level %d; this step is for about level %d."]):format(PlayerLevel(), math.floor(expected + .5))
    end
    if type(s.why) == "table" and #s.why > 0 then
        out[#out + 1] = (L["Why: %s."]):format(table.concat(s.why, ", "))
    end
    return out
end

local function StepWords(s)
    local step = s.guide.steps[s.idx]
    local what = step and (Safe(E.DescribeStep, E, step) or step.note)
    return type(what) == "string" and what ~= "" and what or nil
end

---------------------------------------------------------------------------
-- 10-202: start here
---------------------------------------------------------------------------
function GW:StartHereView()
    return {
        kind = "start", kicker = L["Welcome to AetherGuide"], title = L["Where do you want to start?"],
        lines = { L["Pick one and AetherGuide opens a guide for it. You can change guides any time on the Guides page."] },
        rows = {
            { label = L["Level a new character"], subtitle = L["The leveling route for where you are now"], icon = "guides",
              run = function() GW:Choose("new") end },
            { label = L["Continue a character"], subtitle = L["The step that fits your level, quests and zone"], icon = "map",
              run = function() GW:Choose("continue") end },
            { label = L["Hardcore"], subtitle = L["The Hardcore-safe routes: no risky elites or deadly quests."], icon = "risk",
              run = function() GW:Choose("hardcore") end },
        },
        actions = { { label = L["Not now"], run = function() GW:Hide() end } },
        onClose = function() GW:AfterStart() end,
    }
end

function GW:ShowStartHere(first)
    if Fighting() then self.pending = "start"; return nil end
    if AetherGuideDB and AetherGuideDB.firstRun then
        -- As the first welcome did: keep the settings for /ag setup undo (9268).
        local PX = E.ProductExperience
        if PX and PX.KeepBeforeSetup then Safe(PX.KeepBeforeSetup, PX) end
        AetherGuideDB.firstRun = nil
        first = true
    end
    self.firstStart = first == true
    return self:Draw(self:StartHereView())
end

-- One of the three choices.
function GW:Choose(kind)
    if Fighting() then return false end
    if kind=="new" and E.CampaignJourney and E.CampaignJourney:Starter() then
        self:Hide()
        E.CampaignJourney:Open()
        return true
    end
    if kind == "continue" then
        local first = self.firstStart
        self.view = nil
        self:ShowPickup()
        self.firstStart = first
        return true
    end
    local s = self:BestOf(kind)
    if not s then
        self.view = nil
        self:Draw(self:NothingView())
        return false
    end
    Done()
    -- Engine:SelectGuide keeps your place in the guide (the guide picker's own way).
    local ok = Safe(E.SelectGuide, E, s.guide.id) == true
    if ok and C.Show then C:SetTab("home"); C:Show() end
    self:AfterStart()
    return ok
end

function GW:NothingView()
    return {
        kind = "none", title = L["No guide fits yet"],
        lines = { L["No installed guide fits this character yet. The Guides page lists what you have."] },
        actions = {
            { label = L["Find a guide"], primary = true, run = function()
                Done(); if not Fighting() then C:SetTab("guides"); C:Show() end; GW:AfterStart()
            end },
            { label = L["Close"], run = function() GW:Hide() end },
        },
        onClose = function() GW:AfterStart() end,
    }
end

-- After the first start-here card: the tour, once.
function GW:AfterStart()
    if not self.firstStart then return end
    self.firstStart = false
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, function() GW:StartTour(false) end)
    else
        self:StartTour(false)
    end
end

---------------------------------------------------------------------------
-- 10-203: pick up where you are
---------------------------------------------------------------------------
function GW:PickupView(s)
    local SA = E.StartAnywhere
    local list = SA and Safe(SA.Rank, SA) or {}
    s = s or list[1]
    if not s then return self:NothingView() end
    local active = E.GetActiveGuide and E:GetActiveGuide()
    local here = active and s.guide.id == active.id and SA.IsBetter and not SA:IsBetter(s, "check")
    local name = GW.ChapterName(s.guide, s.idx)
    local lines = {}
    local what = StepWords(s)
    if what then lines[#lines + 1] = { what, "white" } end
    for _, line in ipairs(GW.WhyLines(s)) do lines[#lines + 1] = line end
    if here then
        local view = { kind = "pickup", kicker = L["Pick up where you are"],
            title = (L["You're in the right place: step %d of %s."]):format(s.idx, name), lines = lines,
            actions = { { label = L["Continue guide"], primary = true, run = function() GW:Hide() end } } }
        view.onClose = function() GW:AfterStart() end
        return view
    end
    local rows = {}
    for _, r in ipairs(list) do
        if #rows >= self.OTHERS then break end
        if r ~= s and r.guide.id ~= s.guide.id then
            local other = r
            rows[#rows + 1] = { label = (L["Step %d in %s"]):format(r.idx, GW.ChapterName(r.guide, r.idx)),
                subtitle = type(r.why) == "table" and #r.why > 0 and table.concat(r.why, ", ") or nil, icon = "guides",
                run = function() GW:StartAt(other) end }
        end
    end
    return {
        kind = "pickup", kicker = L["Pick up where you are"], place = s,
        title = (L["Start at step %d of %s"]):format(s.idx, name), lines = lines,
        rows = rows, rowsTitle = #rows > 0 and L["Other places that fit"] or nil,
        actions = {
            { label = L["Start there"], primary = true, run = function() GW:StartAt(s) end },
            { label = L["Not now"], run = function() GW:NotNow(s) end },
        },
        onClose = function() GW:AfterStart() end,
    }
end

function GW:ShowPickup(s)
    if Fighting() then return nil end
    return self:Draw(self:PickupView(s))
end

-- Only a click moves you (StartAnywhere:Apply: the route choices your
-- quests show, the step, then the guide).
function GW:StartAt(s)
    if Fighting() or not s then return false end
    local SA = E.StartAnywhere
    Done()
    local ok = SA and Safe(SA.Apply, SA, s) == true
    if ok and C.Show then C:SetTab("home"); C:Show() end
    self:AfterStart()
    return ok
end

-- As the route notice's Not now: asked again a few levels later.
function GW:NotNow(s)
    if AetherGuideCharDB and s and s.guide then
        AetherGuideCharDB.startOffer = { guide = s.guide.id, level = PlayerLevel() }
    end
    self:Hide()
end

---------------------------------------------------------------------------
-- 10-206: what's new
---------------------------------------------------------------------------
-- The release the notes are for: the newest entry in Changes.lua (the
-- release's own, as tests/release_metadata_test.lua checks).
function GW:NewsEntry()
    local CH = E.Changes
    return CH and CH.VERSIONS and CH.VERSIONS[1] or nil
end

function GW:NewsVersion()
    local e = self:NewsEntry()
    return e and e[1] or nil
end

function GW:NewsView()
    local e = self:NewsEntry()
    if not e then return nil end
    local lines = {}
    for i, text in ipairs(e[2]) do
        if i > self.HIGHLIGHTS then break end
        lines[#lines + 1] = { L[text], "white" }
    end
    local actions = { { label = L["Got it"], primary = true, run = function() GW:Hide() end } }
    if not (AetherGuideDB and AetherGuideDB.glassTourSeen) then
        actions[#actions + 1] = { label = L["Show me around"], run = function() Done(); GW:StartTour(true) end }
    end
    -- What changed since the version you played last (ProductExperience.lua).
    local PX = E.ProductExperience
    if PX and PX.OpenPage then
        actions[#actions + 1] = { label = L["What changed for you"], run = function()
            Done(); if not Fighting() then PX.OpenPage("pnew") end
        end }
    end
    return { kind = "news", kicker = L["Updated"], title = (L["What's new in AetherGuide %s"]):format(e[1]), lines = lines,
        actions = actions }
end

function GW:ShowNews()
    if Fighting() then self.pending = "news"; return nil end
    local view = self:NewsView()
    if not view then return nil end
    if AetherGuideDB then AetherGuideDB.seenNews = self:NewsVersion() end
    return self:Draw(view)
end

---------------------------------------------------------------------------
-- 10-201: the tour
---------------------------------------------------------------------------
-- A button of a dashboard card by its words.
local function CardButton(key, label)
    for _, rec in ipairs(C.glassLayout and C.glassLayout.cards or {}) do
        if rec.key == key and rec.frame then
            local body = rec.frame.glassBody
            for _, b in ipairs(body and body.pool and body.pool.button or {}) do
                if b:IsShown() and b.label and b.label:GetText() == label then return b end
            end
            return rec.frame
        end
    end
end

local function OpenToday()
    if not C:IsShown() then C:Show() end
    if C.embedded then C:CloseEmbedded() end
    C:SetTab("home")
end

GW.TOUR = {
    { id = "continue", title = L["Continue guide"], side = "beside",
      text = L["Today shows your step. Continue guide closes this window and takes you back to it."],
      show = OpenToday,
      target = function() return CardButton("objective", L["Continue guide"]) or CardButton("objective", L["Find a guide"]) end },
    { id = "next", title = L["Next"], side = "beside",
      text = L["Steps tick off by themselves as you play; Next on the tracker moves on by hand. Back and Skip are beside it."],
      show = function() C:Hide() end,
      target = function()
          local b = C.glassTrackerButtons and C.glassTrackerButtons[#C.glassTrackerButtons]
          return b and b.button or nil
      end },
    { id = "guides", title = L["Guides"], side = "below",
      text = L["Every guide you have, by kind, with the next one for your level first. Start guide keeps your place in it."],
      show = OpenToday,
      target = function() return C.frame and C.frame.tabs and C.frame.tabs.guides or nil end },
}

function GW:Callout()
    if self.callout then return self.callout end
    local c = G.Surface(UIParent, 1, "AetherGuideGlassTour", G.STATE.window)
    c:SetFrameStrata("FULLSCREEN_DIALOG")
    c:SetClampedToScreen(true)
    c:EnableMouse(true)
    c.body = G.Canvas(c)
    c.body:SetAllPoints()
    -- A line of the accent blue along its top: the card and the ring belong together.
    local accent = c:CreateTexture(nil, "ARTWORK")
    accent:SetColorTexture(.24, .65, .98, 1)
    accent:SetPoint("TOPLEFT", 14, 0)
    accent:SetPoint("TOPRIGHT", -14, 0)
    accent:SetHeight(3)
    c.accent = accent
    c:Hide()
    -- The ring round what the stop talks about (the accent blue, 2 wide).
    local ring = CreateFrame("Frame", nil, UIParent)
    ring:SetFrameStrata("FULLSCREEN_DIALOG")
    ring.edges = {}
    for i = 1, 4 do
        local t = ring:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(.24, .65, .98, 1)
        ring.edges[i] = t
    end
    local e = ring.edges
    e[1]:SetPoint("TOPLEFT"); e[1]:SetPoint("TOPRIGHT"); e[1]:SetHeight(2)
    e[2]:SetPoint("BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT"); e[2]:SetHeight(2)
    e[3]:SetPoint("TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT"); e[3]:SetWidth(2)
    e[4]:SetPoint("TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT"); e[4]:SetWidth(2)
    ring:Hide()
    c.ring = ring
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideGlassTour") end
    c:HookScript("OnHide", function()
        ring:Hide()
        -- Escape ends the tour (a fight hides it too, but keeps its place).
        if GW.tourAt and not GW.tourPaused then GW.tourAt = nil end
    end)
    self.callout = c
    return c
end

-- Where the card goes: beside the target (right, else left) or under it.
local function PlaceCallout(c, target, side)
    c:ClearAllPoints()
    if not (target and target.IsShown and target:IsShown()) then
        c:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        return "center"
    end
    if side == "below" then
        c:SetPoint("TOPLEFT", target, "BOTTOMLEFT", 0, -14)
        return "below"
    end
    local right = tonumber(target.GetRight and target:GetRight()) or 0
    local scale = tonumber(target.GetEffectiveScale and target:GetEffectiveScale()) or 1
    local ui = tonumber(UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
    local room = (UIParent:GetWidth() or 0) - right * scale / ui
    if room > GW.TOUR_W + 24 then
        c:SetPoint("LEFT", target, "RIGHT", 16, 0)
        return "right"
    end
    c:SetPoint("RIGHT", target, "LEFT", -16, 0)
    return "left"
end

function GW:ShowStop(i)
    local stop = self.TOUR[i]
    if not stop then return self:EndTour(true) end
    if Fighting() then self.tourAt, self.tourPaused = i, true; return nil end
    self.tourAt, self.tourPaused = i, nil
    if type(stop.show) == "function" then pcall(stop.show) end
    local c = self:Callout()
    local body, pad = c.body, 16
    local w = math.floor(self.TOUR_W * math.min(1.3, G.Grow(1000) / 1000) + .5)
    local inner = w - pad * 2
    c:SetWidth(w)
    G.Reset(body)
    local y = pad
    y = G.Line(body, G.Caps((L["%d of %d"]):format(i, #self.TOUR)), pad, y, inner, 11, "accent", "bold", nil, 6)
    y = G.Line(body, stop.title, pad, y, inner, 16, "white", "bold", nil, 6)
    y = G.Line(body, stop.text, pad, y, inner, 13, "muted", nil, nil, 10)
    local h, gap = G.Grow(30), 8
    local bw = math.floor((inner - gap) / 2)
    local skip = G.Take(body, "button")
    G.Style(skip, L["Skip tour"], function() GW:EndTour(false) end, "button")
    G.Place(skip, body, pad, y, bw, h)
    local nextB = G.Take(body, "button")
    G.Style(nextB, i == #self.TOUR and L["Done"] or L["Next"], function() GW:ShowStop(i + 1) end, "primary")
    G.Place(nextB, body, pad + bw + gap, y, bw, h)
    for _, b in ipairs({ skip, nextB }) do
        G.SetFont(b.label, 13, "bold")
        b.label:ClearAllPoints(); b.label:SetPoint("LEFT", 6, 0); b.label:SetPoint("RIGHT", -6, 0)
        b.label:SetJustifyH("CENTER")
        G.FitLabel(b)
    end
    y = y + h + pad
    c:SetHeight(y)
    local ok, target = pcall(stop.target)
    target = ok and target or nil
    local where = PlaceCallout(c, target, stop.side)
    local ring = c.ring
    ring:ClearAllPoints()
    if target and where ~= "center" then
        ring:SetPoint("TOPLEFT", target, "TOPLEFT", -4, 4)
        ring:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 4, -4)
        ring:Show()
    else
        ring:Hide()
    end
    c:Show()
    self.tourLast = { stop = stop.id, at = i, of = #self.TOUR, title = stop.title, text = stop.text, where = where,
        target = target, ring = ring:IsShown() }
    return c
end

-- Start the tour. auto = false/nil from the first start: only if it was
-- never shown on this account. By hand (true): always.
function GW:StartTour(byHand)
    if not self:GlassOn() then return nil end
    if not byHand and AetherGuideDB and AetherGuideDB.glassTourSeen then return nil end
    if Fighting() then self.pending = "tour"; return nil end
    if AetherGuideDB then AetherGuideDB.glassTourSeen = true end
    return self:ShowStop(1)
end

function GW:EndTour(finished)
    self.tourAt, self.tourPaused = nil, nil
    if self.callout then self.callout:Hide(); self.callout.ring:Hide() end
    self.tourFinished = finished == true
end

function GW:TourShown() return self.callout ~= nil and self.callout:IsShown() == true end

-- A fight: the tour steps aside and comes back where it was afterwards; a
-- card that waited for the fight to end shows then.
E:OnGameEvent("PLAYER_REGEN_DISABLED", "GlassWelcome", function()
    if GW.tourAt and GW:TourShown() then
        GW.tourPaused = true
        GW.callout:Hide()
    end
end)
E:OnGameEvent("PLAYER_REGEN_ENABLED", "GlassWelcome", function()
    if GW.tourAt and GW.tourPaused then GW:ShowStop(GW.tourAt) end
    local pending = GW.pending
    GW.pending = nil
    if pending == "start" then GW:ShowStartHere()
    elseif pending == "news" then GW:ShowNews()
    elseif pending == "tour" then GW:StartTour(true) end
end)

---------------------------------------------------------------------------
-- Hooks: the welcome at login, /ag welcome, /ag news, /ag tour, /ag start,
-- the empty Today
---------------------------------------------------------------------------
do
    local W = E.Welcome
    if W then
        local v = GW:NewsVersion()
        if v then W.NEWS_VERSION = v end
        local baseCheck, baseWelcome, baseNews = W.Check, W.ShowWelcome, W.ShowNews
        function W:Check(...)
            if not GW:GlassOn() then return baseCheck(self, ...) end
            if not AetherGuideDB then return end
            if AetherGuideDB.firstRun then
                AetherGuideDB.seenNews = GW:NewsVersion() or AetherGuideDB.seenNews
                return GW:ShowStartHere(true)
            elseif not E.FOUNDATION_PREVIEW and GW:NewsVersion() and AetherGuideDB.seenNews ~= GW:NewsVersion() then
                return GW:ShowNews()
            end
        end
        function W:ShowWelcome(...)
            if GW:GlassOn() then return GW:ShowStartHere() end
            return baseWelcome(self, ...)
        end
        function W:ShowNews(...)
            if GW:GlassOn() then return GW:ShowNews() end
            return baseNews(self, ...)
        end
    end
    -- /ag tour: the Glass tour (with words after it, the older tours).
    local tour = E.slashCommands and E.slashCommands.tour
    if tour and type(tour.fn) == "function" then
        local base = tour.fn
        tour.fn = function(rest, ...)
            if GW:GlassOn() and not tostring(rest or ""):match("%S") then
                if Fighting() then return Say(L["Not in a fight. Try again after it."]) end
                return GW:StartTour(true)
            end
            return base(rest, ...)
        end
    end
    local SA = E.StartAnywhere
    if SA then
        -- While a card is up, the route notice waits; /ag start's offer is
        -- the pick-up card in the Glass look.
        local baseCheck, baseOffer = SA.Check, SA.Offer
        function SA:Check(reason, ...)
            if reason ~= "ask" and GW:IsOpen() then return nil end
            return baseCheck(self, reason, ...)
        end
        function SA:Offer(s, reason, ...)
            if reason == "ask" and GW:GlassOn() and not Fighting() then
                self.lastOffer = s
                return GW:ShowPickup(s)
            end
            return baseOffer(self, s, reason, ...)
        end
    end
    -- Today without a guide: find your place, beside Find a guide.
    local baseToday = C.GlassToday
    if baseToday then
        function C:GlassToday(g, ...)
            local cards = baseToday(self, g, ...)
            if not g and type(cards) == "table" and cards[2] and type(cards[2].actions) == "table" then
                table.insert(cards[2].actions, { label = L["Pick up where you are"], run = function() GW:ShowPickup() end })
            end
            return cards
        end
    end
end
