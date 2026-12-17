-- AetherGuide/GlassFrame.lua
-- Modern Glass (DEV14): the drawing kit the dashboard (GlassDashboard.lua)
-- and the tracker (GlassTracker.lua) share. Charcoal nine-slice surfaces
-- with a soft 1px edge from Art/GlassSurfaces (tools/make_glass_art.py),
-- text, buttons, tabs, bars, rules and a scroll canvas.
-- Every region a surface draws is taken from its own pool and reused on the
-- next draw (quest and bag updates draw often), never created again.
-- The lettering is Inter (Art/Fonts, SIL Open Font License 1.1), the clean
-- sans of the design targets, on clients that read Latin or Cyrillic
-- letters; Korean and Chinese clients keep the game's own font, and so does
-- any client where the file would not load.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local G = {}
E.GlassFrame = G

-- The colours of the design targets.
G.TONES = {
    white = { .93, .96, .98, 1 },
    muted = { .69, .77, .84, 1 },
    quiet = { .55, .62, .69, 1 },
    accent = { .49, .77, .96, 1 },
    label = { .55, .69, .80, 1 },
    warning = { 1, .73, .67, 1 },
    caution = { 1, .80, .52, 1 },
}
local tones = G.TONES

---------------------------------------------------------------------------
-- Lettering
---------------------------------------------------------------------------
local FONT_DIR = "Interface\\AddOns\\AetherGuide\\Art\\Fonts\\"
G.FONTS = { regular = FONT_DIR .. "Inter-Regular.otf", bold = FONT_DIR .. "Inter-SemiBold.otf" }
G.fontFailed = false
-- The game's font for normal text (the stand-ins in tests have none).
function G.GameFont()
    local f = GameFontNormal
    local path = f and f.GetFont and f:GetFont()
    return type(path) == "string" and path or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end
-- Inter where the client reads its letters, else the game's font.
function G.OwnFont()
    if G.fontFailed then return false end
    local F = E.Fonts
    if F and F.ClientReadsLatin then return F.ClientReadsLatin() == true end
    return true
end
function G.FontPath(weight)
    if not G.OwnFont() then return G.GameFont() end
    return weight == "bold" and G.FONTS.bold or G.FONTS.regular
end
-- Set a text's font. tracker = true: the tracker's own font and text size
-- settings (Fonts.lua) apply on top. A file that fails to load falls back
-- to the game's font, for good.
function G.SetFont(text, size, weight, tracker)
    local path = G.FontPath(weight)
    local F = E.Fonts
    if tracker and F then
        if F.Path then path = F:Path(path) or path end
        if F.Size then size = F:Size(size) end
    end
    local flags = tracker and F and F.Flags and F:Flags("") or ""
    local ok = text:SetFont(path, size, flags)
    if ok == false then
        if path == G.FONTS.regular or path == G.FONTS.bold then G.fontFailed = true end
        text:SetFont(G.GameFont(), size, flags)
    end
    text.glassSize, text.glassWeight = size, weight
end

local function Tone(tone) return tones[tone or "white"] or tones.white end

function G.Text(parent, size, tone, weight)
    local text = parent:CreateFontString(nil, "OVERLAY")
    G.SetFont(text, size or 13, weight)
    text:SetTextColor(unpack(Tone(tone)))
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    return text
end

function G.Fill(parent, layer, color)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetAllPoints()
    texture:SetColorTexture(unpack(color))
    return texture
end

---------------------------------------------------------------------------
-- Surfaces: a nine-slice from the atlas (128 x 512, sixteen 64 px cells)
---------------------------------------------------------------------------
local atlas = "Interface\\AddOns\\AetherGuide\\Art\\GlassSurfaces"
G.STATE = { window = 0, card = 1, button = 2, primary = 3, tab = 4, field = 5, warning = 6, row = 7,
    rowSelected = 8, tracker = 9 }

local function Slice(parent, layer, corner)
    local pieces = {}
    for row = 0, 2 do
        for col = 0, 2 do
            local texture = parent:CreateTexture(nil, layer)
            local horizontal = col == 0 and "LEFT" or "RIGHT"
            local vertical = row == 0 and "TOP" or "BOTTOM"
            if row == 1 and col == 1 then
                texture:SetPoint("TOPLEFT", corner, -corner)
                texture:SetPoint("BOTTOMRIGHT", -corner, corner)
            elseif row == 1 then
                texture:SetPoint("TOP" .. horizontal, 0, -corner)
                texture:SetPoint("BOTTOM" .. horizontal, 0, corner)
                texture:SetWidth(corner)
            elseif col == 1 then
                texture:SetPoint(vertical .. "LEFT", corner, 0)
                texture:SetPoint(vertical .. "RIGHT", -corner, 0)
                texture:SetHeight(corner)
            else
                texture:SetPoint(vertical .. horizontal)
                texture:SetSize(corner, corner)
            end
            texture:SetTexture(atlas)
            pieces[#pieces + 1] = texture
        end
    end
    return pieces
end

-- The texcoords of a state's nine pieces. Pure.
function G.SliceCoords(state, i)
    local x = math.floor(state / 8) * 64 + ((i - 1) % 3) * 16
    local y = (state % 8) * 64 + math.floor((i - 1) / 3) * 16
    return x / 128, (x + 16) / 128, y / 512, (y + 16) / 512
end

local function Paint(pieces, state, opacity)
    for i, texture in ipairs(pieces) do
        if state then
            texture:SetTexCoord(G.SliceCoords(state, i))
            texture:SetAlpha(opacity)
            texture:Show()
        else
            texture:Hide()
        end
    end
end

function G.Surface(parent, opacity, name, state)
    local frame = CreateFrame("Frame", name, parent)
    frame.glass = Slice(frame, "BACKGROUND", 16)
    frame.glassStyle = state or (name and G.STATE.window or G.STATE.card)
    G.Opacity(frame, opacity or .95)
    return frame
end

function G.Opacity(frame, opacity)
    if frame.glassOpacity == opacity then return end
    frame.glassOpacity = opacity
    Paint(frame.glass, frame.glassStyle, opacity)
end

-- Another look for a surface (nil: nothing drawn, as a banner's picture is
-- the card).
function G.SurfaceStyle(frame, state, opacity)
    if frame.glassStyle == state and frame.glassOpacity == opacity then return end
    frame.glassStyle, frame.glassOpacity = state, opacity
    Paint(frame.glass, state, opacity)
end

-- A rounded box drawn behind a text (a tag on the route map), on the
-- text's own frame (parent), so it stays under the words. Made once per text.
function G.PillBehind(parent, text, padX, padY, state, corner)
    local pieces = text.glassPill
    corner = corner or 6
    if not pieces then
        pieces = {}
        for row = 0, 2 do
            for col = 0, 2 do
                local t = parent:CreateTexture(nil, "ARTWORK", nil, 6)
                t:SetTexture(atlas)
                local l = col == 0 and -padX or col == 1 and (-padX + corner) or nil
                local r = col == 2 and padX or col == 1 and (padX - corner) or nil
                local top = row == 0 and padY or row == 1 and (padY - corner) or nil
                local b = row == 2 and -padY or row == 1 and (-padY + corner) or nil
                if col == 0 then t:SetWidth(corner) elseif col == 2 then t:SetWidth(corner) end
                if row == 0 then t:SetHeight(corner) elseif row == 2 then t:SetHeight(corner) end
                if l then t:SetPoint(top and "TOPLEFT" or "BOTTOMLEFT", text, top and "TOPLEFT" or "BOTTOMLEFT", l, top or b) end
                if r then t:SetPoint(top and "TOPRIGHT" or "BOTTOMRIGHT", text, top and "TOPRIGHT" or "BOTTOMRIGHT", r, top or b) end
                if row == 1 then
                    -- the middle row runs between the corners
                    local x = col == 0 and -padX or col == 2 and padX or nil
                    t:ClearAllPoints()
                    if col == 1 then
                        t:SetPoint("TOPLEFT", text, "TOPLEFT", -padX + corner, padY - corner)
                        t:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT", padX - corner, -padY + corner)
                    else
                        local side = col == 0 and "LEFT" or "RIGHT"
                        t:SetPoint("TOP" .. side, text, "TOP" .. side, x, padY - corner)
                        t:SetPoint("BOTTOM" .. side, text, "BOTTOM" .. side, x, -padY + corner)
                    end
                elseif col == 1 then
                    local edge = row == 0 and "TOP" or "BOTTOM"
                    local y = row == 0 and padY or -padY
                    t:ClearAllPoints()
                    t:SetPoint(edge .. "LEFT", text, edge .. "LEFT", -padX + corner, y)
                    t:SetPoint(edge .. "RIGHT", text, edge .. "RIGHT", padX - corner, y)
                else
                    local h = col == 0 and "LEFT" or "RIGHT"
                    local v = row == 0 and "TOP" or "BOTTOM"
                    t:ClearAllPoints()
                    t:SetPoint(v .. h, text, v .. h, col == 0 and -padX or padX, row == 0 and padY or -padY)
                end
                pieces[#pieces + 1] = t
            end
        end
        text.glassPill = pieces
    end
    Paint(pieces, state or G.STATE.window, 1)
    return pieces
end
function G.HidePill(text)
    for _, t in ipairs(text and text.glassPill or {}) do t:Hide() end
end

-- The rounded slices on a frame made elsewhere (an edit box).
function G.Skin(frame, state, opacity, corner)
    frame.glass = frame.glass or Slice(frame, "BACKGROUND", corner or 8)
    frame.glassStyle, frame.glassOpacity = state, opacity
    Paint(frame.glass, state, opacity)
end

---------------------------------------------------------------------------
-- Buttons. Kinds: "primary" (the one blue action), "button" (quiet, an
-- outlined box), "tab" (a pill; selected: outlined in blue), "plain" (just
-- the word: the header's tabs not selected), "row" / "rowSelected" (a
-- list entry), "timeline" (a section on the guide's timeline: no box).
---------------------------------------------------------------------------
function G.Button(parent)
    local button = CreateFrame("Button", nil, parent)
    button.glass = Slice(button, "BACKGROUND", 8)
    button.hover = Slice(button, "HIGHLIGHT", 8)
    Paint(button.hover, G.STATE.button, .55)
    button.label = G.Text(button, 13, "white", "bold")
    button.label:SetPoint("LEFT", 12, 0)
    button.label:SetPoint("RIGHT", -10, 0)
    button.label:SetJustifyV("MIDDLE")
    button.label:SetWordWrap(false)
    button:SetScript("OnClick", function(self)
        if self.run then self.run() end
    end)
    button:SetScript("OnEnter", function(self)
        if not self.tip or self.tip == "" then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:AddLine(self.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

local KINDS = {
    primary = { G.STATE.primary, 1 },
    button = { G.STATE.button, .92 },
    tab = { G.STATE.button, .80 },
    tabSelected = { G.STATE.tab, 1 },
    plain = { nil, 0 },
    plainSelected = { G.STATE.tab, 1 },
    row = { G.STATE.row, .90 },
    rowSelected = { G.STATE.rowSelected, 1 },
    timeline = { nil, 0 },
    timelineSelected = { G.STATE.row, .75 },
    field = { G.STATE.field, 1 },
}
G.KINDS = KINDS

-- The words, the job and the look of a button. kind: see above.
function G.Style(button, label, run, kind, tip)
    kind = KINDS[kind] and kind or "button"
    button.label:SetText(label)
    button.tip, button.run, button.kind = tip or label, run, kind
    local look = KINDS[kind]
    if button.glassStyle ~= look[1] or button.glassOpacity ~= look[2] or button.glassKind ~= kind then
        button.glassOpacity, button.glassStyle, button.glassKind = look[2], look[1], kind
        Paint(button.glass, look[1], look[2])
    end
    local enabled = run ~= nil
    button:SetEnabled(enabled)
    local tone = (kind == "plain") and "muted" or (enabled or kind == "timeline") and "white" or "quiet"
    button.label:SetTextColor(unpack(Tone(tone)))
end

-- The older call: selected = the blue primary; quiet = "tab" (a pill),
-- "timeline", or true (a list row).
function G.Label(button, label, run, selected, tip, quiet)
    local kind
    if quiet == "tab" then kind = selected and "tabSelected" or "tab"
    elseif quiet == "timeline" then kind = selected and "timelineSelected" or "timeline"
    elseif quiet then kind = selected and "rowSelected" or "row"
    else kind = selected and "primary" or "button" end
    G.Style(button, label, run, kind, tip)
end

-- A long label (a translation, a large font) shrinks to its button and is
-- cut there, never spilling over the next one (Theme.lua's rule).
function G.FitLabel(button)
    if E.FitButtonLabel and button and button.label then E.FitButtonLabel(button, button.label) end
end

-- How tall a text is once wrapped: the game measures it; without a
-- measurement (tests, a frame not drawn yet) it is worked out from the
-- letters, so layouts never get a nil.
function G.TextHeight(text, value, width, size)
    local h = text.GetStringHeight and text:GetStringHeight()
    h = h and tonumber(h)
    if h and h > 0 then return h end
    value = tostring(value or "")
    if value == "" then return 0 end
    local perLine = math.max(8, math.floor((width or 200) / ((size or 13) * 0.5)))
    local lines = 0
    for line in (value .. "\n"):gmatch("(.-)\n") do lines = lines + math.max(1, math.ceil(#line / perLine)) end
    return lines * (size or 13) * 1.2
end

function G.Bar(parent)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetStatusBarColor(.24, .65, .98)
    bar:SetMinMaxValues(0, 1)
    G.Fill(bar, "BACKGROUND", { .66, .77, .83, .23 })
    return bar
end

function G.Place(region, parent, x, y, w, h)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    region:SetWidth(math.max(1, w))
    if h then region:SetHeight(h) end
    region:Show()
end

-- Each surface owns its regions. Repeated quest and bag updates reuse them:
-- each kind of region has its own pool and cursor, so a draw that takes
-- the same kinds in another order still reuses what is there.
function G.Reset(parent)
    parent.cursor = 0
    for kind in pairs(parent.cursors) do parent.cursors[kind] = 0 end
    for _, region in ipairs(parent.regions) do region:Hide() end
end

-- A tinted box behind text (a warning): the same rounded slices as a button.
local function Box(parent)
    local box = CreateFrame("Frame", nil, parent)
    box.glass = Slice(box, "BACKGROUND", 8)
    Paint(box.glass, G.STATE.warning, 1)
    box.text = G.Text(box, 13, "warning", "bold")
    box.text:SetPoint("TOPLEFT", 14, -11)
    return box
end

local factories = {
    text = function(parent) return G.Text(parent, 13) end,
    button = G.Button,
    directory = G.Button,
    stepMarker = function(parent)
        local icon = parent:CreateTexture(nil, "ARTWORK")
        icon:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\GlassTimeline")
        icon:SetTexCoord(0, .25, 0, 1)
        return icon
    end,
    bar = G.Bar,
    rule = function(parent) return G.Fill(parent, "ARTWORK", { .78, .89, .95, .12 }) end,
    warnbox = Box,
}
function G.Take(parent, kind)
    parent.cursor = parent.cursor + 1
    local i = (parent.cursors[kind] or 0) + 1
    parent.cursors[kind] = i
    parent.pool[kind] = parent.pool[kind] or {}
    local group = parent.pool[kind]
    if not group[i] then
        group[i] = factories[kind](parent)
        parent.regions[#parent.regions + 1] = group[i]
    end
    return group[i]
end

function G.Canvas(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame.regions, frame.pool, frame.cursor, frame.cursors = {}, {}, 0, {}
    return frame
end

-- A line of text at x, y; returns the y under it. weight "bold" for titles;
-- tracker = true lets the tracker's font settings apply.
function G.Line(parent, value, x, y, width, size, tone, weight, tracker, gap)
    local text = G.Take(parent, "text")
    G.SetFont(text, size or 13, weight, tracker)
    text:SetTextColor(unpack(Tone(tone)))
    text:SetJustifyH("LEFT")
    text:SetHeight(0)
    text:SetWordWrap(true)
    text:SetText(value or "")
    G.Place(text, parent, x, y, width)
    local shown = text.glassSize or size or 13
    return y + math.max(shown, G.TextHeight(text, value, width, shown)) + (gap or 6)
end

function G.Action(parent, label, run, x, y, width, primary, tip)
    local button = G.Take(parent, "button")
    G.Style(button, label, run, primary and "primary" or "button", tip)
    G.Place(button, parent, x, y, width, 28)
    return y + 32
end

-- Directory entries keep their secondary text inside the click target.
-- timeline: a section on the guide's timeline (a dot on a line, no box).
function G.DirectoryRow(parent, row, x, y, width, timeline, before, after, tall)
    local button = G.Take(parent, "directory")
    local thumbnail = not timeline and row.artwork and E.ConceptA:ArtOn()
    local height = timeline and (row.subtitle and 46 or 30) or thumbnail and 54 or row.subtitle and 44 or 34
    if tall and tall > height then height = math.floor(tall) end
    if not button.subtitle then
        button.subtitle = G.Text(button, 13, "muted")
        button.subtitle:SetWordWrap(false)
        button.icon = button:CreateTexture(nil, "ARTWORK", nil, 1)
        button.icon:SetSize(18, 18)
        button.icon:SetPoint("LEFT", 9, 0)
    end
    local tip = row.label
    if row.tip or row.subtitle then tip = tip .. "\n" .. (row.tip or row.subtitle) end
    local kind = timeline and (row.selected and "timelineSelected" or "timeline") or (row.selected and "rowSelected" or "row")
    G.Style(button, row.label, row.run, kind, tip)
    button.subtitle:SetText(row.subtitle or "")
    button.subtitle:SetShown(row.subtitle ~= nil)
    local inset = timeline and 26 or thumbnail and 62 or 38
    local titleY = row.subtitle and 10 or 0
    if timeline then titleY = height / 2 - 14 end
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", inset, titleY)
    button.label:SetPoint("RIGHT", -9, titleY)
    G.SetFont(button.label, 14, "bold")
    button.subtitle:ClearAllPoints()
    local subY = timeline and (height / 2 - 33) or -10
    button.subtitle:SetPoint("LEFT", inset, subY)
    button.subtitle:SetPoint("RIGHT", -9, subY)
    button.icon:ClearAllPoints()
    if timeline then
        local state = row.sectionState or 0
        button.icon:SetSize(14, 14)
        button.icon:SetPoint("TOPLEFT", 3, -(row.subtitle and 6 or 8))
        button.icon:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\GlassTimeline")
        button.icon:SetTexCoord(state / 4, (state + 1) / 4, 0, 1)
    elseif thumbnail then
        button.icon:SetSize(46, 42)
        button.icon:SetPoint("LEFT", 7, 0)
        button.icon:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\" .. row.artwork)
        button.icon:SetTexCoord(.62, .86, .1, .9)
    else
        button.icon:SetSize(18, 18)
        button.icon:SetPoint("LEFT", 10, 0)
        E.ConceptA:Icon(button.icon, row.icon or "guides", "INV_Misc_Book_09")
    end
    -- The timeline's line: from the dot above to the dot below.
    if timeline and not button.railAbove then
        button.railAbove = button:CreateTexture(nil, "BORDER")
        button.railAbove:SetColorTexture(.39, .52, .61, .75)
        button.railAbove:SetWidth(1)
        button.railAbove:SetPoint("TOP", button, "TOPLEFT", 10, 0)
        button.railAbove:SetPoint("BOTTOM", button.icon, "TOP")
        button.railBelow = button:CreateTexture(nil, "BORDER")
        button.railBelow:SetColorTexture(.39, .52, .61, .75)
        button.railBelow:SetWidth(1)
        button.railBelow:SetPoint("TOP", button.icon, "BOTTOM")
        button.railBelow:SetPoint("BOTTOM", button, "BOTTOMLEFT", 10, 0)
    end
    if button.railAbove then
        button.railAbove:SetShown(timeline and before == true)
        button.railBelow:SetShown(timeline and after == true)
    end
    G.Place(button, parent, x, y, width, height)
    return y + height + (timeline and 0 or 6)
end

function G.Progress(parent, value, x, y, width)
    local bar = G.Take(parent, "bar")
    bar:SetValue(value or 0)
    G.Place(bar, parent, x, y, width, 4)
    return y + 12
end

function G.Rule(parent, x, y, width)
    G.Place(G.Take(parent, "rule"), parent, x, y, width, 1)
    return y + 10
end

-- A warning in its tinted box; returns the y under the box.
function G.Warning(parent, value, x, y, width, size, tracker)
    local box = G.Take(parent, "warnbox")
    local text = box.text
    G.SetFont(text, size or 13, "bold", tracker)
    text:SetWidth(width - 28)
    text:SetWordWrap(true)
    text:SetText(value or "")
    local h = math.max(text.glassSize or 13, G.TextHeight(text, value, width - 28, text.glassSize))
    G.Place(box, parent, x, y, width, h + 22)
    return y + h + 22
end

function G.Scroll(parent)
    local view = CreateFrame("ScrollFrame", nil, parent)
    local canvas = G.Canvas(view)
    canvas:SetSize(1, 1)
    view:SetScrollChild(canvas)
    view:EnableMouseWheel(true)
    view:SetScript("OnMouseWheel", function(self, delta)
        self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - delta * 44)))
    end)
    return view, canvas
end
