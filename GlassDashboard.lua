local E = AetherGuide
local C, G, L = E.ConceptA, E.GlassFrame, E.L
local U = C.U
local panel, canvas
local pages = { { "home", L["Today"] }, { "guides", L["Guides"] }, { "tools", L["Tools"] } }
local slots = {}
local artPath = "Interface\\AddOns\\AetherGuide\\Art\\"
local banners = { guides = "GlassLibrary", tools = "GlassTools" }

local function OpenSettings()
    C:OpenRegisteredSettings()
end

local function HeaderButton(parent, label, width, x, run)
    local button = G.Button(parent)
    button:SetSize(width, 28)
    button:SetPoint("TOPRIGHT", x, -11)
    G.Label(button, label, run)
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
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
    panel:SetScript("OnHide", function() if panel.search then panel.search:ClearFocus() end; if panel.input then panel.input:ClearFocus() end end)

    local brand = G.Text(panel, 17)
    brand:SetPoint("TOPLEFT", 46, -16)
    local mark = panel:CreateTexture(nil, "ARTWORK")
    mark:SetSize(23, 23)
    mark:SetPoint("TOPLEFT", 16, -12)
    mark:SetTexture(C.ART_CREST)
    brand:SetText("AetherGuide")
    HeaderButton(panel, "×", 30, -12, function() C:Hide() end)
    HeaderButton(panel, L["Settings"], 79, -48, OpenSettings)
    local search = CreateFrame("EditBox", nil, panel)
    search:SetPoint("TOPRIGHT", -137, -11)
    search:SetSize(228, 28)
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
    panel.search = search
    panel.searchHint = placeholder

    panel.tabs = {}
    for i, tab in ipairs(pages) do
        local button = G.Button(panel)
        G.Place(button, panel, 20 + (i - 1) * 89, 52, 81, 28)
        panel.tabs[tab[1]] = button
    end
    local back = G.Button(panel)
    back:SetSize(75, 28)
    back:SetPoint("TOPRIGHT", -12, -52)
    panel.back = back
    local line = G.Fill(panel, "ARTWORK", { .55, .71, .81, .21 })
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", 20, -87)
    line:SetPoint("TOPRIGHT", -20, -87)
    line:SetHeight(1)
    panel.divider = line
    panel.scroll, canvas = G.Scroll(panel)
    panel.scroll:SetPoint("TOPLEFT", 20, -101)
    panel.scroll:SetPoint("BOTTOMRIGHT", -20, 17)
    local status = G.Text(panel, 11, "muted")
    status:SetPoint("TOPRIGHT", -94, -60)
    status:SetWidth(235)
    status:SetJustifyH("RIGHT")
    panel.status = status

    local input = CreateFrame("EditBox", nil, panel)
    input:SetAutoFocus(false)
    input:SetFontObject(GameFontHighlight)
    input:SetTextInsets(8, 8, 0, 0)
    G.Fill(input, "BACKGROUND", { .58, .72, .82, .13 })
    input:SetPoint("TOPLEFT", 20, -100)
    input:SetSize(230, 27)
    input:SetScript("OnEscapePressed", input.ClearFocus)
    input:SetScript("OnEnterPressed", function(self) self:ClearFocus(); panel.submit.run() end)
    panel.input = input
    local submit = G.Button(panel)
    submit:SetPoint("LEFT", input, "RIGHT", 8, 0)
    submit:SetSize(158, 27)
    panel.submit = submit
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
    local inner, pad, at = width - 32, 16, 15
    local banner = style == "hero" and (data.banner == C.ART_PROFESSION and "GlassTailoring" or data.glassArtwork or "GlassForest")
        or style == "guide-detail" and data.glassArtwork or banners[style]
    if banner and C:ArtOn() then
        if not item.art then item.art = frame:CreateTexture(nil, "ARTWORK") end
        local artHeight = style == "hero" and 88 or style == "guide-detail" and 93 or 74
        G.Place(item.art, frame, 8, 7, width - 16, artHeight)
        item.art:SetTexture(artPath .. banner)
        local crop = math.max(0, (1 - artHeight * 4 / (width - 16)) / 2)
        item.art:SetTexCoord(0, 1, crop, 1 - crop)
        if not item.scrim then
            item.scrim = frame:CreateTexture(nil, "ARTWORK", nil, 1)
            item.scrim:SetTexture(artPath .. "GlassBannerScrim")
        end
        G.Place(item.scrim, frame, 8, 7, width - 16, artHeight)
        item.art:SetVertexColor(1, 1, 1, .94)
        inner = math.floor(width * (style == "guide-detail" and .72 or .55)) - pad
        at = style == "hero" and 14 or 28
    end
    if data.kicker or style == "focus" then
        at = G.Line(body, data.kicker or L["Current objective"], pad, at, inner, 11, "accent")
    end
    if style == "hero" then
        at = G.Line(body, data.title, pad, at, inner, 26)
        if type(data.progress) == "number" then
            local meter = math.min(228, math.floor(inner * .63))
            G.Line(body, ("%d%%"):format(math.floor(data.progress * 100 + .5)), pad + meter + 9, at - 2, inner - meter - 9, 12)
            at = G.Progress(body, data.progress, pad, at + 2, meter) + 9
        end
        for _, line in ipairs(data.lines or {}) do
            if type(line) == "string" then at = G.Line(body, line, pad, at, inner, 11, "muted") end
        end
        at = math.max(at, 96)
        frame:SetHeight(at)
        return at
    end
    at = G.Line(body, style == "tools" and L["Tools"] or data.title, pad, at, inner, style == "guide-detail" and 22 or banner and 24 or style == "focus" and 20 or 16)
    if banner and item.art and item.art:IsShown() then
        at = math.max(at, style == "guide-detail" and 108 or 89)
        inner = width - 32
    end
    if data.destination and data.destination ~= "" then
        at = G.Line(body, data.destination, pad, at, inner, 12, "accent")
    end
    local rowKind = style == "sections" or style == "guide-list" or style == "tool-group"
    for index, value in ipairs(data.lines or {}) do
        if type(value) == "table" then
            if value.run and rowKind then
                at = G.DirectoryRow(body, value, pad, at, inner, style == "sections",
                    index > 1, index < #data.lines)
            else
                local label = value.label or value.text or ""
                if data.key == "next" and value.number then
                    local mark = G.Take(body, "stepMarker")
                    G.Place(mark, body, pad, at + 1, 14, 14)
                    at = G.Line(body, label, pad + 23, at, inner - 23, 13)
                elseif type(value.progress) == "number" and value.value then
                    local meterY = at
                    at = G.Line(body, label, pad, at, inner - 66, 13)
                    G.Line(body, tostring(value.value), pad + inner - 61, meterY, 61, 12, "accent")
                else
                    if value.value then label = label .. "   ·   " .. tostring(value.value) end
                    if value.run then
                        at = G.Action(body, label, value.run, pad, at + 2, inner, value.selected, value.tip)
                    else
                        at = G.Line(body, label, pad, at, inner, 13, value.tone == "danger" and "warning")
                    end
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
        local height = style == "route" and 123 or 146
        G.Place(item.map, frame, pad, at, inner, height)
        C:DrawRoute(item.map, data.map, inner - 20, height - 30)
        at = at + height + 8
    end
    local actions = data.actions or {}
    local cols = style == "focus" and 1 or style == "guides" and width >= 680 and math.min(6, #actions)
        or width >= 520 and 3 or width >= 345 and 2 or 1
    local buttonWidth = math.floor((inner - (cols - 1) * 7) / cols)
    for i, action in ipairs(actions) do
        local xi = (i - 1) % cols
        G.Action(body, action.label, action.disabled ~= true and action.run or nil,
            pad + xi * (buttonWidth + 7), at + 4 + math.floor((i - 1) / cols) * 32, buttonWidth,
            action.selected == true or (style ~= "guides" and style ~= "guide-list" and style ~= "settings" and i == 1), action.tip)
    end
    at = at + math.ceil(#actions / cols) * 32 + 14
    frame:SetHeight(at)
    return at
end

local function Draw(self)
    local width = panel:GetWidth() - 40
    local tab = self.tab
    panel.searchHint:SetText(tab == "guides" and not self.embedded and L["Search guides by name or zone"]
        or L["Search guides, zones, or quests"])
    local current = (tab == "home" or tab == "guides") and tab or "tools"
    for _, info in ipairs(pages) do
        local key, label = info[1], info[2]
        G.Label(panel.tabs[key], label, function() C:SetTab(key) end, current == key and not self.embedded, nil, true)
    end
    panel.back:SetShown(self.embedded ~= nil or tab ~= current)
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
    local compactHeader = width < 740
    local tabsY = compactHeader and 49 or 11
    panel.search:SetWidth(math.max(120, math.min(228, width - 283)))
    for i, info in ipairs(pages) do
        local button = panel.tabs[info[1]]
        G.Place(button, panel, (compactHeader and 20 or 164) + (i - 1) * 68, tabsY, 61, 28)
        button.label:SetJustifyH("CENTER")
    end
    local ruleY = compactHeader and 86 or 49
    panel.back:ClearAllPoints()
    panel.back:SetPoint("TOPRIGHT", -20, compactHeader and -49 or -58)
    panel.divider:ClearAllPoints()
    panel.divider:SetPoint("TOPLEFT", 14, -ruleY)
    panel.divider:SetPoint("TOPRIGHT", -14, -ruleY)
    local contentTop = ruleY + (panel.back:IsShown() and not compactHeader and 44 or 12)
    input:SetPoint("TOPLEFT", 20, -contentTop)
    panel.status:ClearAllPoints()
    panel.status:SetPoint("TOPRIGHT", -105, -ruleY - 19)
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
        if #actions > 0 then
            cards = { { title = L["Settings"], actions = actions } }
        end
    end
    if not self.embedded and self.tab == "professions" then
        local actions = {}
        for _, info in ipairs(C.PROF_TABS) do
            local id = info[1]
            actions[#actions + 1] = { label = info[2], run = function() self:SetProfTab(id) end }
        end
        table.insert(cards, 1, { title = L["Professions"], actions = actions })
    end
    local y, gap = 0, 12
    for _, item in ipairs(slots) do item.frame:Hide() end
    if not self.embedded and tab == "home" and #cards >= 6 and width >= 700 then
        y = CardAt(1, cards[1], 0, y, width, "hero") + gap
        local left = math.floor(width * .20)
        local right = math.floor(width * .29)
        local middle = width - left - right - gap * 2
        local centerX, rightX = left + gap, left + middle + gap * 2
        local sectionsBottom = y + CardAt(2, cards[2], 0, y, left, "sections")
        local objectiveBottom = y + CardAt(3, cards[3], centerX, y, middle, "focus")
        local routeBottom = y + CardAt(4, cards[4], rightX, y, right, "route")
        local upcomingY = objectiveBottom + gap
        local upcomingBottom = upcomingY + CardAt(5, cards[5], centerX, upcomingY, middle)
        local recommendationsY = math.max(sectionsBottom, upcomingBottom, routeBottom) + gap
        y = recommendationsY + CardAt(6, cards[6], 0, recommendationsY, width)
        local nextGuide = self.NextLevelingCard and self:NextLevelingCard()
        if nextGuide then y = y + gap + CardAt(7, nextGuide, 0, y + gap, width) end
    elseif not self.embedded and tab == "guides" and #cards == 3 and width >= 650 then
        y = CardAt(1, cards[1], 0, y, width, "guides") + gap
        local left = math.floor(width * .39)
        local listBottom = y + CardAt(2, cards[2], 0, y, left, "guide-list")
        local previewBottom = y + CardAt(3, cards[3], left + gap, y, width - left - gap, "guide-detail")
        y = math.max(listBottom, previewBottom)
    elseif not self.embedded and tab == "tools" and #cards >= 4 and width >= 660 then
        y = CardAt(1, cards[1], 0, y, width, "tools") + gap
        local col = math.floor((width - gap * 2) / 3)
        y = y + math.max(CardAt(2, cards[2], 0, y, col, "tool-group"),
            CardAt(3, cards[3], col + gap, y, col, "tool-group"),
            CardAt(4, cards[4], (col + gap) * 2, y, width - (col + gap) * 2, "tool-group"))
        for i = 5, #cards do y = y + gap + CardAt(i, cards[i], 0, y + gap, width) end
    else
        for i, card in ipairs(cards) do
            local style = self.embedded == "@allsettings" and "settings"
                or not self.embedded and tab == "home" and (card.key == "sections" and "sections" or card.key == "objective" and "focus")
                or not self.embedded and i == 1 and (banners[tab] and tab or card.glassHero and "hero")
                or not self.embedded and tab == "guides" and (i == 2 and "guide-list" or i == 3 and "guide-detail")
            y = y + CardAt(i, card, 0, y, width, style) + gap
        end
    end
    canvas:SetSize(width, math.max(1, y))
    panel.scroll:SetVerticalScroll(math.min(panel.scroll:GetVerticalScroll(), panel.scroll:GetVerticalScrollRange()))
end

function C:Build()
    Build()
    self.frame, self.scroll, self.search, self.status = panel, panel.scroll, panel.search, panel.status
end

function C:Fit()
    if not panel then return end
    local scale = C.ScaleFor(UIParent:GetWidth(), UIParent:GetHeight(), U.Setting("conceptAScale"))
    panel:SetScale(scale)
    panel:SetSize(math.min(1000, UIParent:GetWidth() / scale - 30),
        math.min(670, UIParent:GetHeight() / scale - 35))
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
    self:Build()
    self:Fit()
    panel:Show()
    self:Render()
    return true
end
