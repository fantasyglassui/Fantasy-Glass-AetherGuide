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
-- The rows stretch to fill the window, so a page ends at its bottom edge
-- as the design's do. tools/ui_preview draws these pages offline.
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
C.GLASS_GAP = 14
C.GLASS_MAX_W, C.GLASS_MAX_H = 1000, 670
C.GLASS_HEADER = 62
-- The window is drawn at 1000 x 670 units and shown up to 10% larger where
-- the screen has the room (type and padding grow with it), smaller where
-- it hasn't (C.GlassScale).
C.GLASS_GROW = 1.1

-- The design's measures (the window is at most 1000 x 670).
C.GLASS_PAD = 18
C.GLASS_BANNER = { hero = 124, ["guide-banner"] = 112, ["tools-banner"] = 136 }
-- 10-105: at large text (C.COMPACT_TEXT and up) Today tightens so it fits
-- the window on a 1920x1080 screen: three sections instead of five, one
-- step under Up next, and a lower banner with a smaller title. Nothing is
-- cut: text still wraps, and a smaller screen still scrolls.
C.COMPACT_TEXT = 1.25
C.COMPACT_SECTIONS, C.COMPACT_NEXT = 3, 1
C.COMPACT_BANNER_TITLE = 30
C.COMPACT_NEXT_TITLE_W = 110
function C.TodayCompact() return G.TextScale() >= C.COMPACT_TEXT end
C.GLASS_BUTTON_H = 38
-- The library's tabs and the pinned tools: taller, wider pills.
C.GLASS_TAB_H, C.GLASS_TAB_MIN = 42, 140
-- Rounded corners on the banner pictures (units).
C.GLASS_ART_RADIUS = 10
-- Inside a card, as the design's.
C.GLASS_CARD_PAD = 21
-- Tools: the Play, Plan and Review columns are roomier than other cards.
C.GLASS_GROUP_PAD = 22
-- The next chapter's picture in the Guides preview.
C.GLASS_DETAIL_ART = 132
-- The route preview's "You" and "Destination" tags: pills, as the design's.
C.GLASS_PILL = { size = 14, padX = 12, padY = 7, lift = 14 }
-- The banner pictures' width to height (the others are 4:1).
local ART_ASPECT = { GlassForest = 2 }

local function Build()
    if panel then return end
    panel = G.Surface(UIParent, .97, "AetherGuideGlassDashboard")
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
    panel:SetScript("OnHide", function()
        if panel.search then panel.search:ClearFocus() end
        if panel.input then panel.input:ClearFocus() end
        C:ShowFocus(nil)
    end)
    -- Keys (Feature 10): Tab and Shift-Tab, Enter or Space, Escape, and the
    -- arrows on the header's tabs. Other keys, and every key in a fight, go
    -- on to the game.
    if panel.EnableKeyboard then panel:EnableKeyboard(true) end
    panel:SetScript("OnKeyDown", function(self, key)
        local used = C:Key(key)
        if self.SetPropagateKeyboardInput and not U.Fighting() then self:SetPropagateKeyboardInput(not used) end
    end)

    -- The header: the name, Today / Guides / Tools, the search box and ×.
    local brand = G.Text(panel, 21, "white", "bold")
    brand:SetPoint("LEFT", panel, "TOPLEFT", C.GLASS_PAD + 2, -31)
    brand:SetText(L["AetherGuide"])
    panel.brand = brand
    local close = G.Button(panel)
    close:SetSize(32, 32)
    close:SetPoint("TOPRIGHT", -14, -15)
    G.Style(close, "×", function() C:Hide() end, "plain", L["Close"])
    close.label:ClearAllPoints()
    close.label:SetPoint("CENTER", 0, 1)
    close.label:SetJustifyH("CENTER")
    G.SetFont(close.label, 18)
    panel.close = close
    -- 10.0 (10-204): "?" opens the help for the page you're on (GlassHelp.lua).
    local help = G.Button(panel)
    help:SetSize(32, 32)
    G.Style(help, "?", function() if E.GlassHelp then E.GlassHelp:OpenForDashboard() end end, "plain", L["Help"])
    help.label:ClearAllPoints()
    help.label:SetPoint("CENTER", 0, 0)
    help.label:SetJustifyH("CENTER")
    G.SetFont(help.label, 16, "bold")
    panel.help = help
    local search = CreateFrame("EditBox", nil, panel)
    search:SetPoint("TOPRIGHT", -54, -15)
    search:SetSize(300, 32)
    search:SetAutoFocus(false)
    search:SetFontObject(GameFontHighlightSmall)
    G.SetFont(search, 13)
    search:SetTextInsets(12, 10, 0, 0)
    search:SetMaxLetters(100)
    G.Skin(search, G.STATE.field, 1)
    search:SetScript("OnEscapePressed", search.ClearFocus)
    search:SetScript("OnTabPressed", function() C:FocusMove((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1) end)
    search:SetScript("OnEnterPressed", function(self)
        local query = self:GetText()
        self:ClearFocus()
        if C.tab == "guides" and not C.embedded then
            C:GuideSearch(query)
        elseif query:match("%S") then
            C:OpenUnifiedSearch(query)
        end
    end)
    local placeholder = G.Text(search, 13, "quiet")
    placeholder:SetPoint("LEFT", 12, 0)
    placeholder:SetPoint("RIGHT", -10, 0)
    placeholder:SetWordWrap(false)
    placeholder:SetJustifyV("MIDDLE")
    placeholder:SetText(L["Search guides, zones, or quests"])
    search:SetScript("OnTextChanged", function(self) placeholder:SetShown(self:GetText() == "") end)
    panel.search, panel.searchHint = search, placeholder

    panel.tabs = {}
    for _, tab in ipairs(pages) do
        local button = G.Button(panel)
        button.label:ClearAllPoints()
        button.label:SetPoint("LEFT", 6, 0)
        button.label:SetPoint("RIGHT", -6, 0)
        button.label:SetJustifyH("CENTER")
        G.SetFont(button.label, 16)
        panel.tabs[tab[1]] = button
    end
    panel.back = G.Button(panel)
    panel.scroll, canvas = G.Scroll(panel)
    panel.scroll:SetPoint("BOTTOMRIGHT", -C.GLASS_PAD, 16)
    local status = G.Text(panel, 12, "muted")
    status:SetWidth(320)
    status:SetJustifyH("RIGHT")
    panel.status = status

    local input = CreateFrame("EditBox", nil, panel)
    input:SetAutoFocus(false)
    input:SetFontObject(GameFontHighlight)
    G.SetFont(input, 13)
    input:SetTextInsets(10, 10, 0, 0)
    G.Skin(input, G.STATE.field, 1)
    input:SetSize(260, 32)
    input:SetScript("OnEscapePressed", input.ClearFocus)
    input:SetScript("OnTabPressed", function() C:FocusMove((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1) end)
    input:SetScript("OnEnterPressed", function(self) self:ClearFocus(); if panel.submit.run then panel.submit.run() end end)
    panel.input = input
    local submit = G.Button(panel)
    submit:SetPoint("LEFT", input, "RIGHT", 10, 0)
    submit:SetSize(170, 32)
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

-- One action button: the primary one in the strong blue, the rest quiet
-- (outlined); a tab is a pill, outlined in blue when it is the one shown.
local function Act(body, rec, action, x, y, width, height, kind, size)
    local button = G.Take(body, "button")
    local run = action.disabled ~= true and action.run or nil
    kind = action.primary and "primary" or kind or (action.selected and "tabSelected" or "button")
    if kind == "tab" and action.selected then kind = "tabSelected" end
    G.Style(button, action.label, run, kind, action.tip)
    G.SetFont(button.label, size or 15, "bold")
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", 14, 0)
    button.label:SetPoint("RIGHT", -10, 0)
    button.label:SetJustifyH("LEFT")
    -- Taller with larger text (the text size setting), never cut.
    local h = G.Grow(height or C.GLASS_BUTTON_H)
    G.Place(button, body, x, y, width, h)
    G.FitLabel(button)
    RecordButton(rec, button, action.label, action.primary)
    return y + h + 10
end

-- A small square button: a page arrow, or a glyph (Filters: the funnel)
-- whose tip names it.
local function SmallButton(body, rec, action, x, y)
    local button = G.Take(body, "button")
    local run = action.disabled ~= true and action.run or nil
    G.Style(button, action.label, run, "button", action.tip)
    G.SetFont(button.label, 15, "bold")
    button.label:ClearAllPoints()
    button.label:SetPoint("CENTER", 0, 0)
    button.label:SetJustifyH("CENTER")
    if action.icon then G.Glyph(button, action.icon, 16, .85, .9, .95, run and 1 or .5) end
    G.Place(button, body, x, y, G.Grow(34), G.Grow(30))
    RecordButton(rec, button, action.label ~= "" and action.label or action.tip, false)
    if action.icon then rec.icons = rec.icons or {}; rec.icons[#rec.icons + 1] = action.icon end
    return button
end

-- How wide a pill must be for its words.
local function PillWidth(body, label, min, size)
    local probe = G.Take(body, "text")
    G.SetFont(probe, size or 15, "bold")
    probe:SetWordWrap(false)
    probe:SetText(label)
    local w = tonumber(probe.GetStringWidth and probe:GetStringWidth()) or (#label * 7)
    probe:Hide()
    return math.max(min or 96, math.floor(w + 56))
end

-- A picture across the top of a card (or the whole of a banner), cut to
-- its box without stretching, with the scrim that keeps the words readable.
local function Picture(item, frame, art, x, y, w, h)
    if not item.art then item.art = frame:CreateTexture(nil, "ARTWORK") end
    G.Place(item.art, frame, x, y, w, h)
    item.art:SetTexture(artPath .. art)
    local aspect = ART_ASPECT[art] or 4
    local crop = math.max(0, (1 - h * aspect / math.max(1, w)) / 2)
    item.art:SetTexCoord(0, 1, crop, 1 - crop)
    item.art:SetVertexColor(1, 1, 1, .96)
    if not item.scrim then
        item.scrim = frame:CreateTexture(nil, "ARTWORK", nil, 1)
        item.scrim:SetTexture(artPath .. "GlassBannerScrim")
    end
    G.Place(item.scrim, frame, x, y, math.floor(w * .66), h)
    G.RoundCorners(item.art, C.GLASS_ART_RADIUS, frame, w, h)
    G.RoundCorners(item.scrim, C.GLASS_ART_RADIUS, frame, math.floor(w * .66), h)
end

local function CardAt(slot, data, x, y, width, style)
    local item = slots[slot]
    if not item then
        local frame = G.Surface(canvas, .59)
        local body = G.Canvas(frame)
        body:SetAllPoints()
        frame.glassBody = body
        item = { frame = frame, body = body }
        slots[slot] = item
    end
    local frame, body = item.frame, item.body
    local contrast = C:Contrast()
    G.SurfaceStyle(frame, G.STATE.card, contrast and 1 or .96)
    G.Place(frame, canvas, x, y, width)
    G.Reset(body)
    if item.map then item.map:Hide() end
    if item.art then item.art:Hide() end
    if item.scrim then item.scrim:Hide() end
    if item.objectiveIcon then item.objectiveIcon:Hide() end
    local rec = Record(item, data, style, x, y, width)
    local pad = style == "group" and C.GLASS_GROUP_PAD or C.GLASS_CARD_PAD
    local inner, at = width - pad * 2, style == "group" and pad + 6 or pad
    local bannerStyle = style == "hero" or style == "guide-banner" or style == "tools-banner"
    local art = C:ArtOn()
    -- Banners: the picture is the card, the title (and the hero's progress
    -- line) over it; the tabs (Guides) or the pinned tools (Tools) under it.
    if bannerStyle then
        local bh = C.GLASS_BANNER[style]
        local picture = data.banner == C.ART_PROFESSION and style == "hero" and "GlassTailoring"
            or data.glassArtwork or banners[style == "guide-banner" and "guides" or style == "tools-banner" and "tools" or ""] or "GlassForest"
        local textW = math.floor(width * .62)
        local lines = {}
        for _, line in ipairs(data.lines or {}) do
            if type(line) == "string" and line ~= "" then lines[#lines + 1] = line end
        end
        local top = #lines > 0 and math.floor(bh / 2 - 36) or math.floor(bh / 2 - 23)
        local titleSize = 38
        if style == "hero" and C.TodayCompact() then
            -- Large text: the words set the banner's height, from a smaller title.
            titleSize, top, bh = C.COMPACT_BANNER_TITLE, 14, 0
        end
        at = G.Line(body, data.title, C.GLASS_PAD + 6, top, textW, titleSize, "white", "bold", nil, 4)
        for _, line in ipairs(lines) do at = G.Line(body, line, C.GLASS_PAD + 6, at, textW, 17, "white") end
        -- Larger text: the banner grows to hold its words.
        bh = math.max(bh, math.floor(at + 12))
        if art then
            G.SurfaceStyle(frame, nil, 0)
            Picture(item, frame, picture, 0, 0, width, bh)
        end
        at = bh
        if not art then
            -- Decorations off: a plain card with the same words.
            frame:SetHeight(bh)
        end
        if #(data.actions or {}) > 0 then
            local H = G.Grow(C.GLASS_TAB_H)
            at = at + 14
            local x0 = 0
            -- More (Tools): a quiet button at the end of the pinned row.
            local row, more = {}, nil
            for _, action in ipairs(data.actions) do
                if action.glassMore and not more then more = action else row[#row + 1] = action end
            end
            local moreW = more and PillWidth(body, more.label, 96, 16) or 0
            if style == "tools-banner" then
                local pinnedW = math.max(92, PillWidth(body, L["Pinned"], 0, 18) - 48)
                G.Line(body, L["Pinned"], 4, at + math.floor((H - G.Grow(18)) / 2) - 1, pinnedW, 18, "white", "bold")
                x0 = pinnedW + 8
            end
            local room = width - x0 - (more and (moreW + 16) or 0)
            local pinnedW = math.min(250, math.floor((room - 12 * math.max(0, #row - 1)) / math.max(1, #row)))
            for _, action in ipairs(row) do
                local bw = style == "tools-banner" and pinnedW or PillWidth(body, action.label, C.GLASS_TAB_MIN, 16)
                if x0 + bw > width - (more and moreW + 16 or 0) and x0 > 0 then x0 = 0; at = at + H + 8 end
                Act(body, rec, action, x0, at, bw, C.GLASS_TAB_H, "tab", 16)
                x0 = x0 + bw + 12
            end
            if more then
                Act(body, rec, more, width - moreW, at, moreW, C.GLASS_TAB_H, "button", 16)
                rec.more = more.label
            end
            at = at + H
        end
        frame:SetHeight(at)
        rec.height = at
        return at
    end
    -- A strip under the tool groups (more tools, pinned commands): its name,
    -- then its tools as pills, a note under them; no card around it.
    if style == "strip" then
        G.SurfaceStyle(frame, nil, 0)
        local labelW = 168
        G.Line(body, data.title, 4, 10, labelW - 12, 16, "white", "bold")
        local items, notes = {}, {}
        for _, v in ipairs(data.lines or {}) do
            if type(v) == "table" and v.run then items[#items + 1] = { label = v.label, run = v.run, tip = v.tip }
            elseif type(v) == "table" and v.label then notes[#notes + 1] = v.label
            elseif type(v) == "string" and v ~= "" then notes[#notes + 1] = v end
        end
        for _, a in ipairs(data.actions or {}) do items[#items + 1] = a end
        local x0, top = labelW, 0
        for _, it in ipairs(items) do
            local bw = math.min(width - labelW, PillWidth(body, it.label, 120))
            if x0 + bw > width and x0 > labelW then x0 = labelW; top = top + G.Grow(C.GLASS_BUTTON_H) + 8 end
            Act(body, rec, it, x0, top, bw)
            x0 = x0 + bw + 10
        end
        at = #items > 0 and top + G.Grow(C.GLASS_BUTTON_H) + 6 or 8
        for _, note in ipairs(notes) do at = G.Line(body, note, labelW, at, width - labelW, 13, "muted") end
        at = math.max(at, G.Grow(C.GLASS_BUTTON_H))
        frame:SetHeight(at)
        rec.height = at
        return at
    end
    -- The next chapter's preview: its picture inside the card, the title over it.
    local pictured = style == "guide-detail" and data.glassArtwork and art
    if pictured then
        local ph = C.GLASS_DETAIL_ART
        Picture(item, frame, data.glassArtwork, 8, 8, width - 16, ph)
        local textW = math.floor((width - 16) * .84)
        local top = data.kicker and 38 or 50
        if data.kicker then top = G.Line(body, G.Caps(data.kicker), pad + 8, top, textW, 14, "accent", "bold", nil, 6) end
        G.Line(body, data.title, pad + 8, top, textW, 30, "white", "bold")
        -- Favorite: a star on the picture (Modern Glass has no button for it).
        local fav = data.favorite
        if fav then
            local star = G.Take(body, "button")
            G.Style(star, "", fav.run, "field", fav.tip)
            G.Glyph(star, fav.on and "starFilled" or "star", 18, fav.on and 1 or .93, fav.on and .82 or .96, fav.on and .32 or .98, 1)
            G.Place(star, body, width - 8 - 12 - 34, 8 + 12, 34, 34)
            rec.favorite = fav.on == true
        end
        at = 8 + ph + 22
    else
        if data.kicker then at = G.Line(body, G.Caps(data.kicker), pad, at, inner, 14, "accent", "bold", nil, 8) end
        local titleSize = style == "focus" and 30 or (style == "guide-detail" or style == "group") and 28 or 18
        -- Small buttons beside the title (a list's page arrows).
        local small = data.titleActions or {}
        local titleW = inner - #small * (G.Grow(34) + 4)
        for i, action in ipairs(small) do
            SmallButton(body, rec, action, pad + inner - (#small - i + 1) * (G.Grow(34) + 4) + 4, at - 4)
        end
        if style == "next" and data.presentation == "inline" and C.TodayCompact() then
            -- Large text (10-105): the next steps beside the title, not under it.
            local col = G.Grow(C.COMPACT_NEXT_TITLE_W)
            local words = {}
            for _, value in ipairs(data.lines or {}) do
                local label = type(value) == "table" and (value.label or value.text) or value
                if type(label) == "string" and label ~= "" then words[#words + 1] = label end
            end
            local a = G.Line(body, data.title, pad, at, col - 12, titleSize, "white", "bold", nil, 12)
            local b = G.Line(body, table.concat(words, "   •   "), pad + col, at, inner - col, 18, "white", nil, nil, 12)
            at = math.max(a, b)
            data = setmetatable({ lines = {}, presentation = "inline-done" }, { __index = data })
        else
            at = G.Line(body, data.title, pad, at, titleW, titleSize, "white", "bold", nil, style == "focus" and 10 or style == "group" and 24 or 12)
        end
    end
    if data.destination and data.destination ~= "" then
        at = G.Line(body, data.destination, pad, at, inner, 13, "accent")
    end
    local lines = data.lines or {}
    if data.presentation == "inline-done" then
        for _, a in ipairs(data.advice or {}) do
            at = G.Hint(body, a.text, pad, at, inner, 14, a.tone or "muted", a.tipTitle, a.tip)
            rec.advice = rec.advice or {}
            rec.advice[#rec.advice + 1] = a.text
        end
    elseif data.presentation == "inline" then
        -- The next steps on one line, as the design has them.
        local words = {}
        for _, value in ipairs(lines) do
            local label = type(value) == "table" and (value.label or value.text) or value
            if type(label) == "string" and label ~= "" then words[#words + 1] = label end
        end
        at = G.Line(body, table.concat(words, "   •   "), pad, at + 4, inner, 18, "white")
        lines = {}
        for _, a in ipairs(data.advice or {}) do
            at = G.Hint(body, a.text, pad, at, inner, 14, a.tone or "muted", a.tipTitle, a.tip)
            rec.advice = rec.advice or {}
            rec.advice[#rec.advice + 1] = a.text
        end
    end
    local directory = data.presentation == "directory"
    -- The guide's timeline spreads over the height its row gives it, and a
    -- tool group's buttons over theirs.
    local tall
    local toolGap = 12
    if style == "group" and data.minHeight and #lines > 0 then
        toolGap = math.max(12, math.min(40, (data.minHeight - at - pad - #lines * G.Grow(44)) / #lines))
    end
    if style == "sections" and data.minHeight and #lines > 0 then
        tall = math.min(G.Grow(58), (data.minHeight - at - pad) / #lines)
    end
    for index, value in ipairs(lines) do
        if type(value) == "table" then
            if value.run and directory and style == "group" then
                -- A tool group: each tool an outlined button.
                at = Act(body, rec, { label = value.label, run = value.run, tip = value.tip }, pad, at + 2, inner, 42, nil, 16) - 10 + toolGap
            elseif value.run and directory then
                at = G.DirectoryRow(body, value, pad, at, inner, style == "sections", index > 1, index < #lines, tall)
            else
                local label = value.label or value.text or ""
                if type(value.progress) == "number" and value.value then
                    local meterY = at
                    at = G.Line(body, label, pad, at, inner - 70, 14)
                    G.Line(body, tostring(value.value), pad + inner - 64, meterY, 64, 13, "accent")
                elseif value.run then
                    at = Act(body, rec, { label = value.value and (label .. "   ·   " .. tostring(value.value)) or label,
                        run = value.run, tip = value.tip, selected = value.selected }, pad, at + 2, inner, 32)
                elseif value.tone == "danger" then
                    at = G.Warning(body, label, pad, at + 2, inner, 14) + 6
                elseif value.tone == "body" then
                    -- A guide's description, under its status line.
                    at = G.Line(body, label, pad, at + 4, inner, 17, "white", nil, nil, 10)
                else
                    if value.value then label = label .. "   ·   " .. tostring(value.value) end
                    local tone = value.tone == "muted" and "muted" or nil
                    local size = value.tone == "npc" and 19 or value.tone == "muted" and 15 or 14
                    at = G.Line(body, label, pad, at, inner, size, tone, nil, nil, value.tone == "npc" and 8 or 6)
                end
                if value.subtitle then at = G.Line(body, value.subtitle, pad, at - 2, inner, 12, "muted") end
                if type(value.progress) == "number" then at = G.Progress(body, value.progress, pad, at, inner) end
            end
        elseif type(value) == "string" and value ~= "" then
            if index == 1 and style == "focus" and data.objectiveTexture and inner >= 140 and art then
                item.objectiveIcon = item.objectiveIcon or body:CreateTexture(nil, "ARTWORK")
                item.objectiveIcon:SetTexture(data.objectiveTexture)
                item.objectiveIcon:SetTexCoord(.07, .93, .07, .93)
                G.Place(item.objectiveIcon, body, pad, at, 40, 40)
                at = math.max(at + 47, G.Line(body, value, pad + 50, at + 3, inner - 50, 14, "muted"))
            else
                at = G.Line(body, value, pad, at, inner, style == "guide-detail" and 17 or 14,
                    style == "guide-detail" and index > 1 and "white" or "muted", nil, nil, style == "guide-detail" and 10 or 6)
            end
        end
    end
    if type(data.progress) == "number" then at = G.Progress(body, data.progress, pad, at + 4, inner) end
    local actions = data.actions or {}
    -- The primary action gets its own full-width row; the others share rows.
    local primary, rest = nil, {}
    for _, action in ipairs(actions) do
        if action.primary and not primary then primary = action else rest[#rest + 1] = action end
    end
    local restRows, cols = 0, 1
    if #rest > 0 then
        cols = style == "guides" and width >= 680 and math.min(6, #rest)
            or width >= 520 and math.min(3, #rest) or width >= 260 and math.min(2, #rest) or 1
        if style == "route" then cols = 1 elseif style == "guide-list" then cols = math.min(3, #rest) end
        restRows = math.ceil(#rest / cols)
    end
    local BH = G.Grow(C.GLASS_BUTTON_H)
    local buttonRows = restRows + (primary and 1 or 0)
    local buttonsH = buttonRows > 0 and (buttonRows * BH + (buttonRows - 1) * 8) or 0
    -- The map: what is left of the card above its buttons (a route card).
    if data.map and data.map.points and #data.map.points > 0 then
        item.map = item.map or C:NewMap(frame)
        local map = item.map
        if E.ShowRoundGlass then E.ShowRoundGlass(map, false) end
        if map.label then map.label:Hide() end
        if map.area and not map.glassArea then
            map.area:ClearAllPoints()
            map.area:SetAllPoints(map)
            map.glassArea = true
        end
        local height = style == "route" and math.max(G.Grow(110), (data.minHeight or 0) - at - buttonsH - pad - 18) or G.Grow(150)
        -- No zone art: a one-line note under the map, taken out of its height
        -- (never over the pins).
        local noteH = data.map.note and (G.Grow(11) + 6) or 0
        height = math.max(G.Grow(80), height - noteH)
        G.Place(map, frame, pad, at, inner, height)
        C:DrawRoute(map, data.map, inner, height)
        if map.label then map.label:Hide() end
        -- No zone art: the note on one line under the map.
        if data.map.note then
            map.glassNote = map.glassNote or G.Text(frame, 11, "muted")
            map.glassNote:ClearAllPoints()
            map.glassNote:SetPoint("TOPLEFT", map, "BOTTOMLEFT", 0, -4)
            map.glassNote:SetPoint("TOPRIGHT", map, "BOTTOMRIGHT", 0, -4)
            map.glassNote:SetJustifyH("LEFT")
            map.glassNote:SetWordWrap(false)
            map.glassNote:SetText(data.map.note)
            map.glassNote:Show()
        elseif map.glassNote then
            map.glassNote:Hide()
        end
        -- Its tags ("You", "Destination") as small dark pills over the map.
        for _, key in ipairs({ "destTag", "youTag" }) do
            local tag = map[key]
            if tag and tag:IsShown() then
                local anchor = key == "destTag" and map.pins and map.pins[1] or map.playerMark
                G.SetFont(tag, C.GLASS_PILL.size, "bold")
                tag:SetTextColor(.93, .96, .98, 1)
                if anchor then
                    tag:ClearAllPoints()
                    tag:SetPoint("BOTTOM", anchor, "TOP", 0, C.GLASS_PILL.lift)
                end
                G.PillBehind(map.area, tag, C.GLASS_PILL.padX, C.GLASS_PILL.padY, G.STATE.tab, 8)
                rec.pills = rec.pills or {}
                rec.pills[#rec.pills + 1] = { text = tag:GetText(), size = C.GLASS_PILL.size }
            elseif tag then
                G.HidePill(tag)
            end
        end
        at = at + height + 14
        rec.map = true
    end
    -- Cards in a row keep their buttons at the bottom, level with each other.
    if buttonRows > 0 then
        if (style == "focus" or style == "route" or style == "guide-detail" or style == "guide-list") and data.minHeight then
            at = math.max(at + 4, data.minHeight - pad - buttonsH)
        else
            at = at + 4
        end
    end
    if #rest > 0 then
        local buttonWidth = math.floor((inner - (cols - 1) * 8) / cols)
        for i, action in ipairs(rest) do
            local xi = (i - 1) % cols
            Act(body, rec, action, pad + xi * (buttonWidth + 8), at + math.floor((i - 1) / cols) * (BH + 8), buttonWidth)
        end
        at = at + restRows * (BH + 8)
    end
    if primary then at = Act(body, rec, primary, pad, at, inner) end
    if buttonRows > 0 then at = at - 10 + pad else at = at - 6 + pad - 6 end
    -- A list's pages (the guide list): "Page 1 of 3" and two arrows at its foot.
    local pager = data.pageActions or {}
    if #pager > 0 then
        local sh, sw = G.Grow(30), G.Grow(34) + 4
        local fy = math.max(at - pad + 6, (data.minHeight or 0) - pad - sh)
        for i, action in ipairs(pager) do SmallButton(body, rec, action, pad + inner - (#pager - i + 1) * sw + 4, fy) end
        if data.pageText then G.Line(body, data.pageText, pad, fy + 8, inner - #pager * sw - 8, 13, "muted") end
        at = fy + sh + pad
        rec.pager = data.pageText or true
    end
    at = math.max(at, data.minHeight or 0)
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
    local width = panel:GetWidth() - C.GLASS_PAD * 2
    local tab = self.tab
    layout = { tab = tab, embedded = self.embedded, cards = {}, primary = 0, width = width }
    C.glassLayout = layout
    panel.searchHint:SetText(tab == "guides" and not self.embedded and L["Search guides by name or zone"]
        or L["Search guides, zones, or quests"])
    local current = (tab == "home" or tab == "guides") and tab or "tools"
    -- The pills sit close to the name.
    -- The header grows with the text size: taller tabs, the search box on a
    -- row of its own when its words no longer fit beside them.
    local tabH = G.Grow(36)
    local headerRow = 13 + tabH + 13
    panel.brand:ClearAllPoints()
    panel.brand:SetPoint("LEFT", panel, "TOPLEFT", C.GLASS_PAD + 2, -(13 + math.floor(tabH / 2)))
    local closeW = G.Grow(32)
    panel.close:SetSize(closeW, closeW)
    panel.close:ClearAllPoints()
    panel.close:SetPoint("TOPRIGHT", -14, -(13 + math.floor((tabH - closeW) / 2)))
    panel.help:SetSize(closeW, closeW)
    panel.help:ClearAllPoints()
    panel.help:SetPoint("RIGHT", panel.close, "LEFT", -4, 0)
    local helpW = closeW + 4
    local tabX = C.GLASS_PAD + 2 + math.floor(tonumber((panel.brand:GetStringWidth())) or 120) + 16
    for _, info in ipairs(pages) do
        local key, label = info[1], info[2]
        local button = panel.tabs[key]
        local selected = current == key and not self.embedded
        G.Style(button, label, function() C:SetTab(key) end, selected and "plainSelected" or "plain")
        button.label:SetTextColor(.93, .96, .98, 1)
        local w = math.max(70, math.floor((tonumber((button.label:GetStringWidth())) or 40) + 34))
        G.Place(button, panel, tabX, 13, w, tabH)
        G.FitLabel(button)
        tabX = tabX + w + 8
    end
    layout.header = { search = panel.search:IsShown() and true or false, close = panel.close:IsShown() and true or false,
        help = panel.help:IsShown() and true or false,
        tabs = { L["Today"], L["Guides"], L["Tools"] } }
    local sub = self.embedded ~= nil or tab ~= current
    panel.back:SetShown(sub)
    G.Style(panel.back, L["Back"], function()
        if C.embedded then C:CloseEmbedded() else C:SetTab("tools") end
    end, "button")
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
            G.Style(submit, L["Add to watchlist"], function() self:AddMarketItem() end, "primary")
        else
            self.editorInput = input
            G.Style(submit, inputPage and inputPage.label or L["Apply"], function() self:SubmitInput() end, "primary")
        end
    else
        input:ClearFocus()
        panel.inputKey = nil
    end
    local ruleY = math.max(C.GLASS_HEADER, headerRow)
    local search, searchH = panel.search, G.Grow(32)
    local hint = panel.searchHint
    local need = math.floor((tonumber(hint.GetUnboundedStringWidth and hint:GetUnboundedStringWidth() or hint:GetStringWidth()) or 0) + 24)
    local room = panel:GetWidth() - tabX - 16 - (14 + closeW + helpW + 8)
    local searchW = math.max(160, math.min(G.Grow(300), room, width - 470 + math.max(0, G.Grow(300) - 300)))
    search:ClearAllPoints()
    search:SetHeight(searchH)
    -- Large text: a short hint ("Search") keeps the box on the header row
    -- when the long one wouldn't fit beside the tabs, "?" and ×.
    if G.TextScale() > 1 and searchW < need then
        hint:SetText(L["Search"])
        need = math.floor((tonumber(hint.GetUnboundedStringWidth and hint:GetUnboundedStringWidth() or hint:GetStringWidth()) or 0) + 24)
    end
    if G.TextScale() <= 1 or searchW >= need then
        search:SetPoint("TOPRIGHT", -(14 + closeW + helpW + 8), -(13 + math.floor((tabH - searchH) / 2)))
        search:SetWidth(searchW)
        layout.header.searchRow = 1
    else
        search:SetPoint("TOPLEFT", C.GLASS_PAD, -headerRow)
        search:SetWidth(width)
        ruleY = headerRow + searchH + 10
        layout.header.searchRow = 2
    end
    layout.header.height = ruleY
    panel.back:ClearAllPoints()
    panel.back:SetPoint("TOPLEFT", C.GLASS_PAD, -ruleY)
    panel.back:SetSize(G.Grow(90), G.Grow(30))
    local contentTop = ruleY + (sub and (G.Grow(30) + 12) or 0)
    local inputRow = G.Grow(32) + 10
    input:SetSize(G.Grow(260), G.Grow(32))
    submit:SetSize(G.Grow(170), G.Grow(32))
    input:ClearAllPoints()
    input:SetPoint("TOPLEFT", C.GLASS_PAD, -contentTop)
    panel.status:ClearAllPoints()
    panel.status:SetPoint("TOPRIGHT", -24, -(ruleY + 8))
    panel.scroll:SetPoint("TOPLEFT", C.GLASS_PAD, -(contentTop + (hasInput and inputRow or 0)))
    G.Opacity(panel, self:Contrast() and 1 or .97)
    local view = panel:GetHeight() - (contentTop + (hasInput and inputRow or 0)) - 16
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
        -- Sections, the objective (the widest) and the route preview in one
        -- row that takes the room the next steps leave.
        local left = math.floor(width * .245)
        local right = math.floor(width * .27)
        local middle = width - left - right - gap * 2
        local rowY = y
        local function DrawRow(minH)
            local first = #layout.cards
            cards[2].minHeight, cards[4].minHeight = minH, minH
            local a = CardAt(2, cards[2], 0, rowY, left, "sections")
            local b = CardAt(4, cards[4], left + middle + gap * 2, rowY, right, "route")
            cards[3].minHeight = math.max(a, b, minH or 0)
            CardAt(3, cards[3], left + gap, rowY, middle, "focus")
            return Row({ layout.cards[first + 1], layout.cards[first + 2], layout.cards[first + 3] })
        end
        local rowH = DrawRow(0)
        y = rowY + rowH + gap
        local tail = {}
        for i = 5, #cards do tail[#tail + 1] = i end
        local after = y
        for _, i in ipairs(tail) do after = after + CardAt(i, cards[i], 0, after, width, cards[i].key == "next" and "next" or "attention") + gap end
        local slack = math.floor(view - (after - gap))
        if slack > 0 then
            -- Fill the window: the row grows, the cards under it move down.
            for j = #layout.cards, 2, -1 do layout.cards[j] = nil end
            rowH = DrawRow(rowH + slack)
            y = rowY + rowH + gap
            for _, i in ipairs(tail) do y = y + CardAt(i, cards[i], 0, y, width, cards[i].key == "next" and "next" or "attention") + gap end
        else
            y = after
        end
    elseif not self.embedded and tab == "guides" and #cards >= 3 and width >= 650 then
        y = CardAt(1, cards[1], 0, y, width, "guide-banner") + gap
        local left = math.floor(width * .355)
        -- The list and the preview take the rest of the window.
        local fill = #cards == 3 and math.max(0, math.floor(view - y)) or 0
        cards[2].minHeight, cards[3].minHeight = fill, fill
        CardAt(2, cards[2], 0, y, left, "guide-list")
        CardAt(3, cards[3], left + gap, y, width - left - gap, "guide-detail")
        y = y + Row({ layout.cards[2], layout.cards[3] }) + gap
        for i = 4, #cards do y = y + CardAt(i, cards[i], 0, y, width) + gap end
    elseif not self.embedded and tab == "tools" and #cards >= 4 and width >= 660 then
        y = CardAt(1, cards[1], 0, y, width, "tools-banner") + gap
        local col = math.floor((width - gap * 2) / 3)
        local rowY = y
        -- Play, Plan and Review, then the strips; the groups take the room left.
        local function Groups(minH)
            for i = 2, 4 do cards[i].minHeight = minH end
            CardAt(2, cards[2], 0, rowY, col, "group")
            CardAt(3, cards[3], col + gap, rowY, col, "group")
            CardAt(4, cards[4], (col + gap) * 2, rowY, width - (col + gap) * 2, "group")
            local n = #layout.cards
            return Row({ layout.cards[n - 2], layout.cards[n - 1], layout.cards[n] })
        end
        local function Strips(at)
            for i = 5, #cards do at = at + CardAt(i, cards[i], 0, at, width, "strip") + gap end
            return at
        end
        local rowH = Groups(0)
        y = Strips(rowY + rowH + gap)
        local slack = math.floor(view - (y - gap))
        if slack > 0 then
            for j = #layout.cards, 2, -1 do layout.cards[j] = nil end
            rowH = Groups(rowH + slack)
            y = Strips(rowY + rowH + gap)
        end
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
    layout.viewHeight = view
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

-- Its scale: the Window size setting, then up to C.GLASS_GROW larger as far
-- as the screen has room for the whole window (type and padding grow with
-- it). A screen without the room keeps the setting's scale and the window
-- gets smaller instead (C.GlassSize). Pure.
function C.GlassScale(screenW, screenH, wanted)
    local scale = C.ScaleFor(screenW, screenH, wanted)
    local room = math.min((screenW - 30) / C.GLASS_MAX_W, (screenH - 35) / C.GLASS_MAX_H)
    return math.max(scale, math.min(scale * C.GLASS_GROW, room))
end

function C:Fit()
    if not panel then return end
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local scale = C.GlassScale(sw, sh, U.Setting("conceptAScale"))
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
    -- Opened again: the Leveling list starts on the chapter you're on (10-106).
    if not panel:IsShown() then self.guidePageOpen = true end
    panel:Show()
    self:Render()
    return true
end

---------------------------------------------------------------------------
-- The window without the mouse (Feature 10, after 9261): Tab and Shift-Tab
-- go through its controls in reading order (the header's Today, Guides and
-- Tools, the search box, ×, Back and a page's own box, then each card from
-- the top left, its buttons from the top left), a ring in the accent blue
-- (yellow with high contrast) shows which one, with its tip; Enter or
-- Space presses it; Escape closes the window. On Today, Guides or Tools in
-- the header, Left and Right switch between them. In a fight, or while
-- you type in another box, every key goes on to the game.
---------------------------------------------------------------------------
local function Shown(r) return r ~= nil and r.IsShown ~= nil and r:IsShown() == true end
local function Usable(r) return Shown(r) and (not r.IsEnabled or r:IsEnabled() ~= false) end

function C:FocusList()
    local out = {}
    if not (panel and panel:IsShown()) then return out end
    local function Add(r, opts)
        if not Usable(r) then return end
        opts = opts or {}
        local label = opts.label or (r.label and r.label.GetText and r.label:GetText()) or r.tip or ""
        out[#out + 1] = { region = r, label = label, edit = opts.edit, header = opts.header, page = opts.page }
    end
    for _, info in ipairs(pages) do Add(panel.tabs[info[1]], { header = true, page = info[1], label = info[2] }) end
    Add(panel.search, { edit = true, label = L["Search"] })
    Add(panel.help, { label = L["Help"] })
    Add(panel.close, { label = L["Close"] })
    Add(panel.back, { label = L["Back"] })
    Add(panel.input, { edit = true, label = L["Apply"] })
    Add(panel.submit)
    -- The cards, from the top left; inside each, its buttons from the top left.
    local cards = {}
    for _, item in ipairs(slots) do
        if Shown(item.frame) then cards[#cards + 1] = item.frame end
    end
    local function Before(a, b)
        local ay, by = math.floor((a.glassY or 0) + .5), math.floor((b.glassY or 0) + .5)
        if ay ~= by then return ay < by end
        return (a.glassX or 0) < (b.glassX or 0)
    end
    table.sort(cards, Before)
    for _, card in ipairs(cards) do
        local body = card.glassBody
        local buttons = {}
        for _, kind in ipairs({ "button", "directory" }) do
            for _, b in ipairs(body and body.pool and body.pool[kind] or {}) do
                if Usable(b) then buttons[#buttons + 1] = b end
            end
        end
        table.sort(buttons, Before)
        for _, b in ipairs(buttons) do
            b.glassCard = card
            Add(b)
        end
    end
    return out
end

-- The ring round the control in focus (2 px, the accent; high contrast:
-- yellow), its tip shown, the page scrolled to it.
function C:ShowFocus(item)
    if not panel then return end
    local ring = panel.focusRing
    if not ring then
        if not item then return end
        ring = CreateFrame("Frame", nil, panel)
        ring:SetFrameStrata("TOOLTIP")
        ring:EnableMouse(false)
        ring.lines = {}
        for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
            local t = ring:CreateTexture(nil, "OVERLAY")
            if side == "TOP" or side == "BOTTOM" then
                t:SetPoint(side .. "LEFT", 0, 0); t:SetPoint(side .. "RIGHT", 0, 0); t:SetHeight(2)
            else
                t:SetPoint("TOP" .. side, 0, 0); t:SetPoint("BOTTOM" .. side, 0, 0); t:SetWidth(2)
            end
            ring.lines[#ring.lines + 1] = t
        end
        panel.focusRing = ring
    end
    if not item then
        ring:Hide()
        self.focusRegion, self.focusLabel = nil, nil
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
        return
    end
    local c = self:Contrast() and G.CONTRAST_TONES.accent or G.TONES.accent
    for _, t in ipairs(ring.lines) do t:SetColorTexture(c[1], c[2], c[3], 1) end
    local r = item.region
    ring:ClearAllPoints()
    ring:SetPoint("TOPLEFT", r, "TOPLEFT", -3, 3)
    ring:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 3, -3)
    ring:Show()
    self.focusRegion, self.focusLabel = r, item.label
    -- A control further down the page: scroll to it.
    local card = r.glassCard
    if card and card:IsShown() and panel.scroll then
        local top = (card.glassY or 0) + (r.glassY or 0)
        local bottom = top + (r.GetHeight and r:GetHeight() or 0)
        local view = panel.scroll:GetHeight() or 0
        local at = panel.scroll:GetVerticalScroll() or 0
        local range = panel.scroll:GetVerticalScrollRange() or 0
        if top < at then at = top - 8 elseif view > 0 and bottom > at + view then at = bottom - view + 8 end
        panel.scroll:SetVerticalScroll(math.max(0, math.min(range, at)))
    end
    local enter = r.GetScript and r:GetScript("OnEnter")
    if enter then pcall(enter, r) end
    if item.edit and r.SetFocus then r:SetFocus() end
end

-- Another add-on's or the game's text box has the keys (chat): not ours.
local function TypingElsewhere()
    local box = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    return box ~= nil and box ~= panel.search and box ~= panel.input
end

function C:Key(key)
    key = tostring(key or "")
    if U.Fighting() or not panel or TypingElsewhere() then return false end
    if key == "ESCAPE" then self:ShowFocus(nil); self:Hide(); return true end
    if key == "TAB" then
        self:FocusMove((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1)
        return true
    end
    if (key == "ENTER" or key == "SPACE") and self.focusRegion then return self:FocusActivate() end
    if (key == "LEFT" or key == "RIGHT") and self.focusRegion then
        local at
        for i, info in ipairs(pages) do if panel.tabs[info[1]] == self.focusRegion then at = i end end
        if not at then return false end
        local i = (at - 1 + (key == "RIGHT" and 1 or -1)) % #pages + 1
        local page = pages[i][1]
        if self.embedded and self.CloseEmbedded then self:CloseEmbedded() end
        self:SetTab(page)
        for _, item in ipairs(self:FocusList()) do
            if item.page == page then self:ShowFocus(item) end
        end
        return true
    end
    return false
end

-- A fight starts: every key goes to the game again at once (a key we kept
-- before the fight must not hold the next one back).
E:OnGameEvent("PLAYER_REGEN_DISABLED", "GlassDashboardKeys", function()
    if panel and panel.SetPropagateKeyboardInput then panel:SetPropagateKeyboardInput(true) end
end)

-- The text size or high contrast changed: every Glass text gets its size
-- and colour again, and the window draws again.
local RESTYLE = { accessTextScale = true, accessLargeText = true, accessHighContrast = true, trackerFontSize = true,
    trackerFont = true, streamerMode = true }
E:RegisterCallback("SETTING_CHANGED", function(key)
    if not RESTYLE[key] then return end
    G.Restyle()
    if C.Render then C:Render() end
    if C.glassMenu and C.glassMenu:IsShown() and C.GlassTrackerMenuDraw then C:GlassTrackerMenuDraw() end
end)
