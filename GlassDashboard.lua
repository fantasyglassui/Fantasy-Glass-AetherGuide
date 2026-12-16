-- AetherGuide/GlassDashboard.lua
-- The Modern Glass dashboard (DEV14): one window with Today, Guides and
-- Tools in its header, a search box and a close button. It draws the cards
-- the Concept A files build (ConceptACards.lua, ConceptAGuides.lua, the
-- pages) with GlassFrame.lua: illustrated banners, charcoal surfaces, soft
-- borders and one blue primary action per view (a card action marked
-- primary = true; every other button is quiet).
-- Today: the guide banner; sections, the current objective (the largest
-- card) and the route preview side by side; the next steps under them; a
-- card for a blocker only when there is one. Guides: the library banner
-- and its tabs, the list beside the preview. Tools: the pinned row, then
-- Play, Plan and Review in three columns.
-- Every frame is made once and reused; C.glassLayout says what the last
-- draw put where (for the tests and /ag glass layout checks).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local C, G = E.ConceptA, E.GlassFrame
if not (C and G) then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local U = C.U
local panel, canvas
local pages = { { "home", L["Today"] }, { "guides", L["Guides"] }, { "tools", L["Tools"] } }
local slots = {}
local artPath = "Interface\\AddOns\\AetherGuide\\Art\\"
local banners = { guides = "GlassLibrary", tools = "GlassTools" }
C.GLASS_GAP = 12
C.GLASS_MAX_W, C.GLASS_MAX_H = 1000, 670
C.GLASS_HEADER = 49

local function HeaderButton(parent, label, width, x, run, tip)
    local button = G.Button(parent)
    button:SetSize(width, 28)
    button:SetPoint("TOPRIGHT", x, -11)
    G.Label(button, label, run, false, tip)
    button.label:SetJustifyH("CENTER")
    return button
end

local function Build()
    if panel then return end
    panel = G.Surface(UIParent, .91, "AetherGuideGlassDashboard")
    if UISpecialFrames then table.insert(UISpecialFrames, panel:GetName()) end
    panel:Hide()
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG")
    panel:EnableMouse(true)
    panel:SetMovable(true)
    panel:SetClampedToScreen(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", function(self) if not U.Fighting() then self:StartMoving() end end)
    panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
    panel:SetScript("OnHide", function() if panel.search then panel.search:ClearFocus() end; if panel.input then panel.input:ClearFocus() end end)

    local mark = panel:CreateTexture(nil, "ARTWORK")
    mark:SetSize(23, 23)
    mark:SetPoint("TOPLEFT", 16, -14)
    mark:SetTexture(C.ART_CREST)
    local brand = G.Text(panel, 17)
    brand:SetPoint("TOPLEFT", 46, -18)
    brand:SetText(L["AetherGuide"])
    panel.close = HeaderButton(panel, "×", 30, -12, function() C:Hide() end, L["Close"])
    local search = CreateFrame("EditBox", nil, panel)
    search:SetPoint("TOPRIGHT", -54, -11)
    search:SetSize(240, 28)
    search:SetAutoFocus(false)
    search:SetFontObject(GameFontHighlightSmall)
    search:SetTextInsets(9, 8, 0, 0)
    search:SetMaxLetters(100)
    G.Fill(search, "BACKGROUND", { .58, .72, .82, .13 })
    search:SetScript("OnEscapePressed", search.ClearFocus)
    search:SetScript("OnEnterPressed", function(self)
        local query = self:GetText()
        self:ClearFocus()
        if C.tab == "guides" and not C.embedded then
            C:GuideSearch(query)
        elseif query:match("%S") then
            C:OpenUnifiedSearch(query)
        end
    end)
    local placeholder = G.Text(search, 12, "muted")
    placeholder:SetPoint("LEFT", 9, 0)
    placeholder:SetPoint("RIGHT", -8, 0)
    placeholder:SetWordWrap(false)
    placeholder:SetJustifyV("MIDDLE")
    placeholder:SetText(L["Search guides, zones, or quests"])
    search:SetScript("OnTextChanged", function(self) placeholder:SetShown(self:GetText() == "") end)
    panel.search, panel.searchHint = search, placeholder

    panel.tabs = {}
    for _, tab in ipairs(pages) do
        local button = G.Button(panel)
        button.label:SetJustifyH("CENTER")
        panel.tabs[tab[1]] = button
    end
    panel.back = G.Button(panel)
    panel.back.label:SetJustifyH("CENTER")
    local line = G.Fill(panel, "ARTWORK", { .55, .71, .81, .21 })
    line:ClearAllPoints()
    line:SetHeight(1)
    panel.divider = line
    panel.scroll, canvas = G.Scroll(panel)
    panel.scroll:SetPoint("BOTTOMRIGHT", -20, 17)
    local status = G.Text(panel, 11, "muted")
    status:SetWidth(320)
    status:SetJustifyH("RIGHT")
    panel.status = status

    local input = CreateFrame("EditBox", nil, panel)
    input:SetAutoFocus(false)
    input:SetFontObject(GameFontHighlight)
    input:SetTextInsets(8, 8, 0, 0)
    G.Fill(input, "BACKGROUND", { .58, .72, .82, .13 })
    input:SetSize(230, 27)
    input:SetScript("OnEscapePressed", input.ClearFocus)
    input:SetScript("OnEnterPressed", function(self) self:ClearFocus(); if panel.submit.run then panel.submit.run() end end)
    panel.input = input
    local submit = G.Button(panel)
    submit:SetPoint("LEFT", input, "RIGHT", 8, 0)
    submit:SetSize(158, 27)
    panel.submit = submit
end

-- The record of the last draw: each card's place and its buttons.
local layout
local function Record(item, data, style, x, y, width)
    local rec = { key = data.key, style = style or "plain", title = data.title, x = x, y = y, width = width,
        actions = {}, rows = 0, frame = item.frame }
    for _, v in ipairs(data.lines or {}) do if type(v) ~= "string" or v ~= "" then rec.rows = rec.rows + 1 end end
    layout.cards[#layout.cards + 1] = rec
    return rec
end
local function RecordButton(rec, button, label, primary)
    local fits = true
    local fs = button.label
    local w = button:GetWidth()
    local sw = fs and fs.GetStringWidth and fs:GetStringWidth()
    sw = sw and tonumber(sw)
    if w and w > 0 and sw then fits = sw <= w - 8 + 0.5 end
    rec.actions[#rec.actions + 1] = { label = label, primary = primary == true, fits = fits }
    if primary then layout.primary = layout.primary + 1 end
end

-- One action button: the primary one in the strong blue, the rest quiet.
local function Act(body, rec, action, x, y, width)
    local button = G.Take(body, "button")
    local run = action.disabled ~= true and action.run or nil
    if action.primary then
        G.Label(button, action.label, run, true, action.tip)
    else
        G.Label(button, action.label, run, false, action.tip, action.selected and "tab" or nil)
    end
    button.label:SetJustifyH(action.primary and "LEFT" or "CENTER")
    G.Place(button, body, x, y, width, 28)
    G.FitLabel(button)
    RecordButton(rec, button, action.label, action.primary)
    return y + 32
end

local function CardAt(slot, data, x, y, width, style)
    local item = slots[slot]
    if not item then
        local frame = G.Surface(canvas, .59)
        local body = G.Canvas(frame)
        body:SetAllPoints()
        item = { frame = frame, body = body }
        slots[slot] = item
    end
    local frame, body = item.frame, item.body
    G.Opacity(frame, C:Contrast() and 1 or .88)
    G.Place(frame, canvas, x, y, width)
    G.Reset(body)
    if item.map then item.map:Hide() end
    if item.art then item.art:Hide() end
    if item.scrim then item.scrim:Hide() end
    if item.objectiveIcon then item.objectiveIcon:Hide() end
    local rec = Record(item, data, style, x, y, width)
    local inner, pad, at = width - 32, 16, 15
    local banner = (style == "hero" or style == "guide-banner" or style == "tools-banner")
        and (data.banner == C.ART_PROFESSION and style == "hero" and "GlassTailoring"
            or data.glassArtwork or banners[style == "guide-banner" and "guides" or style == "tools-banner" and "tools" or ""] or "GlassForest")
        or style == "guide-detail" and data.glassArtwork or nil
    local artHeight = (style == "guide-detail" and 86) or (style == "hero" and 84) or 70
    if banner and C:ArtOn() then
        if not item.art then item.art = frame:CreateTexture(nil, "ARTWORK") end
        G.Place(item.art, frame, 8, 7, width - 16, artHeight)
        item.art:SetTexture(artPath .. banner)
        local crop = math.max(0, (1 - artHeight * 4 / math.max(1, width - 16)) / 2)
        item.art:SetTexCoord(0, 1, crop, 1 - crop)
        item.art:SetVertexColor(1, 1, 1, .94)
        if not item.scrim then
            item.scrim = frame:CreateTexture(nil, "ARTWORK", nil, 1)
            item.scrim:SetTexture(artPath .. "GlassBannerScrim")
        end
        G.Place(item.scrim, frame, 8, 7, width - 16, artHeight)
    elseif banner then
        banner = nil -- decorations off: a plain card with the same words
    end
    -- Banners: the title (and the hero's progress line) over the picture.
    if style == "hero" or style == "guide-banner" or style == "tools-banner" then
        local textW = banner and math.floor(width * .62) or inner
        at = G.Line(body, data.title, pad + 6, banner and 24 or at, textW, 26)
        for _, line in ipairs(data.lines or {}) do
            if type(line) == "string" and line ~= "" then at = G.Line(body, line, pad + 6, at - 2, textW, 12, "muted") end
        end
        if type(data.progress) == "number" then
            at = G.Progress(body, data.progress, pad + 6, at, math.min(240, textW))
        end
        at = math.max(at, banner and artHeight + 7 or at)
        if #(data.actions or {}) > 0 then
            -- The tabs (Guides) or the pinned tools (Tools) under the banner.
            at = at + 8
            local label = style == "tools-banner" and L["Pinned"] or nil
            local x0 = pad
            if label then
                G.Line(body, label, pad, at + 6, 56, 12)
                x0 = pad + 60
            end
            local n = #data.actions
            local cols = math.min(n, 6)
            local avail = width - x0 - pad
            local bw = math.min(style == "tools-banner" and 170 or 150, math.floor((avail - (cols - 1) * 8) / cols))
            for i, action in ipairs(data.actions) do
                local col = (i - 1) % cols
                local row = math.floor((i - 1) / cols)
                Act(body, rec, action, x0 + col * (bw + 8), at + row * 34, bw)
            end
            at = at + math.ceil(n / cols) * 34
        end
        at = at + 10
        frame:SetHeight(at)
        rec.height = at
        return at
    end
    if banner then
        inner = math.floor(width * .72) - pad
        at = 24
    end
    if data.kicker then
        at = G.Line(body, data.kicker, pad, at, inner, 11, "accent")
    end
    local titleSize = style == "focus" and 22 or style == "guide-detail" and 22 or 15
    at = G.Line(body, style == "group" and data.title or data.title, pad, at, inner, titleSize)
    if banner then
        at = math.max(at, artHeight + 14)
        inner = width - 32
    end
    if data.destination and data.destination ~= "" then
        at = G.Line(body, data.destination, pad, at, inner, 12, "accent")
    end
    local lines = data.lines or {}
    if data.presentation == "inline" then
        -- The next steps on one line, as the design has them.
        local words = {}
        for _, value in ipairs(lines) do
            local label = type(value) == "table" and (value.label or value.text) or value
            if type(label) == "string" and label ~= "" then words[#words + 1] = label end
        end
        at = G.Line(body, table.concat(words, "   •   "), pad, at + 2, inner, 13)
        lines = {}
    end
    local directory = data.presentation == "directory"
    for index, value in ipairs(lines) do
        if type(value) == "table" then
            if value.run and directory then
                at = G.DirectoryRow(body, value, pad, at, inner, style == "sections", index > 1, index < #lines)
            else
                local label = value.label or value.text or ""
                if type(value.progress) == "number" and value.value then
                    local meterY = at
                    at = G.Line(body, label, pad, at, inner - 66, 13)
                    G.Line(body, tostring(value.value), pad + inner - 61, meterY, 61, 12, "accent")
                elseif value.run then
                    at = Act(body, rec, { label = value.value and (label .. "   ·   " .. tostring(value.value)) or label,
                        run = value.run, tip = value.tip, selected = value.selected }, pad, at + 2, inner)
                else
                    if value.value then label = label .. "   ·   " .. tostring(value.value) end
                    local tone = value.tone == "danger" and "warning" or value.tone == "muted" and "muted" or nil
                    local size = value.tone == "npc" and 15 or 13
                    at = G.Line(body, label, pad, at, inner, size, tone)
                end
                if value.subtitle then at = G.Line(body, value.subtitle, pad, at, inner, 11, "muted") end
                if type(value.progress) == "number" then at = G.Progress(body, value.progress, pad, at, inner) end
            end
        elseif type(value) == "string" and value ~= "" then
            if index == 1 and style == "focus" and data.objectiveTexture and inner >= 140 and C:ArtOn() then
                item.objectiveIcon = item.objectiveIcon or body:CreateTexture(nil, "ARTWORK")
                item.objectiveIcon:SetTexture(data.objectiveTexture)
                item.objectiveIcon:SetTexCoord(.07, .93, .07, .93)
                G.Place(item.objectiveIcon, body, pad, at, 40, 40)
                at = math.max(at + 47, G.Line(body, value, pad + 50, at + 3, inner - 50, 13, "muted"))
            else
                at = G.Line(body, value, pad, at, inner, 13, "muted")
            end
        end
    end
    if type(data.progress) == "number" then at = G.Progress(body, data.progress, pad, at + 4, inner) end
    if data.map and data.map.points and #data.map.points > 0 then
        item.map = item.map or C:NewMap(frame)
        local height = style == "route" and 128 or 150
        G.Place(item.map, frame, pad, at, inner, height)
        C:DrawRoute(item.map, data.map, inner - 20, height - 30)
        at = at + height + 8
        rec.map = true
    end
    local actions = data.actions or {}
    -- The primary action gets its own full-width row; the others share rows.
    local primary, rest = nil, {}
    for _, action in ipairs(actions) do
        if action.primary and not primary then primary = action else rest[#rest + 1] = action end
    end
    if style == "focus" and primary then
        -- The objective card keeps its button at the bottom of the row's height.
        at = math.max(at + 6, (data.minHeight or 0) - 44)
    end
    if primary then at = Act(body, rec, primary, pad, at + 4, inner) end
    if #rest > 0 then
        local cols = style == "guides" and width >= 680 and math.min(6, #rest)
            or width >= 520 and math.min(3, #rest) or width >= 300 and math.min(2, #rest) or 1
        local buttonWidth = math.floor((inner - (cols - 1) * 7) / cols)
        for i, action in ipairs(rest) do
            local xi = (i - 1) % cols
            Act(body, rec, action, pad + xi * (buttonWidth + 7), at + 4 + math.floor((i - 1) / cols) * 32, buttonWidth)
        end
        at = at + math.ceil(#rest / cols) * 32 + 4
    end
    at = math.max(at + 12, data.minHeight or 0)
    frame:SetHeight(at)
    rec.height = at
    return at
end

-- Cards of one row get the same height (the tallest one's).
local function Row(list)
    local h = 0
    for _, c in ipairs(list) do h = math.max(h, c.height or 0) end
    for _, c in ipairs(list) do c.frame:SetHeight(h); c.height = h end
    return h
end

local function Draw(self)
    local width = panel:GetWidth() - 40
    local tab = self.tab
    layout = { tab = tab, embedded = self.embedded, cards = {}, primary = 0, width = width }
    C.glassLayout = layout
    panel.searchHint:SetText(tab == "guides" and not self.embedded and L["Search guides by name or zone"]
        or L["Search guides, zones, or quests"])
    local current = (tab == "home" or tab == "guides") and tab or "tools"
    for i, info in ipairs(pages) do
        local key, label = info[1], info[2]
        local button = panel.tabs[key]
        G.Label(button, label, function() C:SetTab(key) end, current == key and not self.embedded, nil, "tab")
        G.Place(button, panel, 164 + (i - 1) * 74, 11, 68, 28)
        G.FitLabel(button)
    end
    layout.header = { search = panel.search:IsShown() and true or false, close = panel.close:IsShown() and true or false,
        tabs = { L["Today"], L["Guides"], L["Tools"] } }
    local sub = self.embedded ~= nil or tab ~= current
    panel.back:SetShown(sub)
    G.Label(panel.back, L["Back"], function()
        if C.embedded then C:CloseEmbedded() else C:SetTab("tools") end
    end)
    local key = tostring(tab) .. ":" .. tostring(self.embedded)
    if panel.pageKey ~= key then panel.scroll:SetVerticalScroll(0); panel.pageKey = key end
    panel.status:SetText(self.pageStatus or "")
    local inputPage = C.INPUT_PAGES and C.INPUT_PAGES[self.embedded]
    local editing = self.embedded == "@editfield" and self.FieldValue and self:FieldValue() ~= nil
    local market = self.embedded == "@market" and self.AddMarketItem
    local hasInput = inputPage or editing or market
    local input, submit = panel.input, panel.submit
    input:SetShown(not not hasInput)
    submit:SetShown(not not hasInput)
    if hasInput then
        local inputKey = editing and table.concat({ key, tostring(self.editField), tostring(self.editWork),
            tostring(self.editIndex) }, ":") or key
        input:SetNumeric(not not market)
        input:SetMaxLetters(market and 10 or 500)
        if panel.inputKey ~= inputKey then
            input:SetText(inputPage and inputPage.initial and inputPage.initial() or editing and self:FieldValue() or "")
        end
        panel.inputKey = inputKey
        if market then
            self.marketInput = input
            G.Label(submit, L["Add to watchlist"], function() self:AddMarketItem() end, true)
        else
            self.editorInput = input
            G.Label(submit, inputPage and inputPage.label or L["Apply"], function() self:SubmitInput() end, true)
        end
    else
        input:ClearFocus()
        panel.inputKey = nil
    end
    local ruleY = C.GLASS_HEADER
    panel.search:SetWidth(math.max(140, math.min(260, width - 420)))
    panel.divider:ClearAllPoints()
    panel.divider:SetPoint("TOPLEFT", 14, -ruleY)
    panel.divider:SetPoint("TOPRIGHT", -14, -ruleY)
    panel.back:ClearAllPoints()
    panel.back:SetPoint("TOPLEFT", 20, -(ruleY + 9))
    panel.back:SetSize(80, 26)
    local contentTop = ruleY + (sub and 44 or 12)
    input:ClearAllPoints()
    input:SetPoint("TOPLEFT", 20, -contentTop)
    panel.status:ClearAllPoints()
    panel.status:SetPoint("TOPRIGHT", -24, -(ruleY + 16))
    panel.scroll:SetPoint("TOPLEFT", 20, -(contentTop + (hasInput and 39 or 0)))
    G.Opacity(panel, self:Contrast() and 1 or .97)
    local cards = self.embedded and self:EmbeddedCards() or self:Cards()
    if self.embedded == "@allsettings" and #cards > 1 then
        local actions = {}
        for i = 2, #cards do
            for _, row in ipairs(cards[i].lines or {}) do
                if type(row) == "table" and row.run then
                    actions[#actions + 1] = { label = row.label, run = row.run, tip = row.tip }
                end
            end
        end
        if #actions > 0 then cards = { { title = L["Settings"], actions = actions } } end
    end
    if not self.embedded and self.tab == "professions" then
        local actions = {}
        for _, info in ipairs(C.PROF_TABS) do
            local id = info[1]
            actions[#actions + 1] = { label = info[2], selected = self.profTab == id, run = function() self:SetProfTab(id) end }
        end
        table.insert(cards, 1, { title = L["Professions"], actions = actions })
    end
    local y, gap = 0, C.GLASS_GAP
    for _, item in ipairs(slots) do item.frame:Hide() end
    local home = not self.embedded and tab == "home"
    if home and #cards >= 5 and width >= 700 then
        y = CardAt(1, cards[1], 0, y, width, "hero") + gap
        -- Sections, the objective (the widest) and the route preview in one row.
        local left = math.floor(width * .22)
        local right = math.floor(width * .27)
        local middle = width - left - right - gap * 2
        local a = CardAt(2, cards[2], 0, y, left, "sections")
        local b = CardAt(4, cards[4], left + middle + gap * 2, y, right, "route")
        cards[3].minHeight = math.max(a, b)
        CardAt(3, cards[3], left + gap, y, middle, "focus")
        local rowH = Row({ layout.cards[2], layout.cards[3], layout.cards[4] })
        y = y + rowH + gap
        for i = 5, #cards do y = y + CardAt(i, cards[i], 0, y, width, cards[i].key == "next" and "next" or "attention") + gap end
    elseif not self.embedded and tab == "guides" and #cards >= 3 and width >= 650 then
        y = CardAt(1, cards[1], 0, y, width, "guide-banner") + gap
        local left = math.floor(width * .38)
        local a = CardAt(2, cards[2], 0, y, left, "guide-list")
        local b = CardAt(3, cards[3], left + gap, y, width - left - gap, "guide-detail")
        y = y + Row({ layout.cards[2], layout.cards[3] }) + gap
        for i = 4, #cards do y = y + CardAt(i, cards[i], 0, y, width) + gap end
    elseif not self.embedded and tab == "tools" and #cards >= 4 and width >= 660 then
        y = CardAt(1, cards[1], 0, y, width, "tools-banner") + gap
        local col = math.floor((width - gap * 2) / 3)
        CardAt(2, cards[2], 0, y, col, "group")
        CardAt(3, cards[3], col + gap, y, col, "group")
        CardAt(4, cards[4], (col + gap) * 2, y, width - (col + gap) * 2, "group")
        y = y + Row({ layout.cards[2], layout.cards[3], layout.cards[4] }) + gap
        for i = 5, #cards do y = y + CardAt(i, cards[i], 0, y, width) + gap end
    else
        for i, card in ipairs(cards) do
            local style = self.embedded == "@allsettings" and "settings"
                or home and (card.glassHero and "hero" or card.key == "sections" and "sections"
                    or card.key == "objective" and "focus" or card.key == "route" and "route" or card.key == "next" and "next")
                or not self.embedded and i == 1 and (tab == "guides" and "guide-banner" or tab == "tools" and "tools-banner"
                    or card.glassHero and "hero")
                or not self.embedded and tab == "guides" and (i == 2 and "guide-list" or i == 3 and "guide-detail")
                or not self.embedded and tab == "tools" and card.presentation == "directory" and "group"
            y = y + CardAt(i, card, 0, y, width, style) + gap
        end
    end
    canvas:SetSize(width, math.max(1, y))
    layout.contentHeight = math.max(0, y - gap)
    layout.viewHeight = panel:GetHeight() - (contentTop + (hasInput and 39 or 0)) - 17
    panel.scroll:SetVerticalScroll(math.min(panel.scroll:GetVerticalScroll() or 0, panel.scroll:GetVerticalScrollRange() or 0))
end

function C:Build()
    Build()
    self.frame, self.scroll, self.search, self.status = panel, panel.scroll, panel.search, panel.status
end

-- The window's size for a screen: at most 1000 x 670, always inside it.
function C.GlassSize(screenW, screenH, scale)
    scale = scale or 1
    return math.min(C.GLASS_MAX_W, screenW / scale - 30), math.min(C.GLASS_MAX_H, screenH / scale - 35)
end

function C:Fit()
    if not panel then return end
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local scale = C.ScaleFor(sw, sh, U.Setting("conceptAScale"))
    panel:SetScale(scale)
    panel:SetSize(C.GlassSize(sw, sh, scale))
end

function C:Render()
    if not panel or not panel:IsShown() or self.rendering then return end
    self.rendering = true
    local ok, err = pcall(Draw, self)
    self.rendering = false
    if not ok then
        for _, item in ipairs(slots) do item.frame:Hide() end
        U.Report("glass dashboard", err)
        self:Notify(L["That tool couldn't open. /ag bug has the details."])
    end
end

function C:Show()
    if U.Fighting() then return self:Notify(L["Not in a fight. Try again after it."]) end
    self:Build()
    self:Fit()
    panel:Show()
    self:Render()
    return true
end
