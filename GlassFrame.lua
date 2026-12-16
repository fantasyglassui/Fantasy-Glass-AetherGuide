-- AetherGuide/GlassFrame.lua
-- Modern Glass (DEV14): the drawing kit the dashboard (GlassDashboard.lua)
-- and the tracker (GlassTracker.lua) share. Charcoal nine-slice surfaces
-- from Art/GlassSurfaces, text, buttons, bars, rules and a scroll canvas.
-- Every region a surface draws is taken from its own pool and reused on the
-- next draw (quest and bag updates draw often), never created again.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local G = {}
E.GlassFrame = G

local white = { .94, .97, 1, 1 }
-- The font the game uses for normal text (the stand-ins in tests have none).
function G.FontPath()
    local f = GameFontNormal
    local path = f and f.GetFont and f:GetFont()
    return type(path) == "string" and path or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end
local muted = { .69, .76, .81, 1 }
local blue = { .24, .67, 1, 1 }

function G.Fill(parent, layer, color)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetAllPoints()
    texture:SetColorTexture(unpack(color))
    return texture
end

local atlas = "Interface\\AddOns\\AetherGuide\\Art\\GlassSurfaces"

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

local function Paint(pieces, state, opacity)
    for i, texture in ipairs(pieces) do
        local x = ((i - 1) % 3) * 16
        local y = math.floor((i - 1) / 3) * 16 + state * 64
        texture:SetTexCoord(x / 64, (x + 16) / 64, y / 256, (y + 16) / 256)
        texture:SetAlpha(opacity)
    end
end

function G.Surface(parent, opacity, name)
    local frame = CreateFrame("Frame", name, parent)
    frame.glass = Slice(frame, "BACKGROUND", 16)
    frame.glassStyle = name and 0 or (opacity and opacity < .82 and 1 or 0)
    G.Opacity(frame, opacity or .95)
    return frame
end

function G.Opacity(frame, opacity)
    if frame.glassOpacity == opacity then return end
    frame.glassOpacity = opacity
    Paint(frame.glass, frame.glassStyle, opacity)
end

function G.Text(parent, size, tone)
    local text = parent:CreateFontString(nil, "OVERLAY")
    text:SetFont(G.FontPath(), size or 13, "")
    text:SetTextColor(unpack(tone == "muted" and muted or tone == "accent" and blue or white))
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    return text
end

function G.Button(parent)
    local button = CreateFrame("Button", nil, parent)
    button.glass = Slice(button, "BACKGROUND", 8)
    button.hover = Slice(button, "HIGHLIGHT", 8)
    Paint(button.hover, 2, .36)
    button.label = G.Text(button, 12)
    button.label:SetPoint("LEFT", 9, 0)
    button.label:SetPoint("RIGHT", -8, 0)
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

function G.Label(button, label, run, selected, tip, quiet)
    button.label:SetText(label)
    button.tip, button.run = tip or label, run
    local style = selected and 3 or 2
    local opacity = quiet and (selected and .38 or (quiet == "timeline" and 0 or .19))
        or (selected and .88 or .57)
    if button.glassStyle ~= style or button.glassOpacity ~= opacity then
        button.glassOpacity = opacity
        button.glassStyle = style
        Paint(button.glass, style, opacity)
    end
    button:SetEnabled(run ~= nil)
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
    rule = function(parent) return G.Fill(parent, "ARTWORK", { .78, .89, .95, .19 }) end,
    -- The tinted box behind a warning (a soft red, with its edge a step lighter).
    warnbox = function(parent)
        local box = parent:CreateTexture(nil, "BORDER")
        box:SetColorTexture(.42, .13, .12, .38)
        return box
    end,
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

function G.Line(parent, value, x, y, width, size, tone)
    local text = G.Take(parent, "text")
    text:SetFont(G.FontPath(), size or 13, "")
    text:SetTextColor(unpack(tone == "muted" and muted or tone == "accent" and blue
        or tone == "warning" and { 1, .76, .48, 1 } or white))
    text:SetHeight(0)
    text:SetWordWrap(true)
    text:SetText(value or "")
    G.Place(text, parent, x, y, width)
    return y + math.max(size or 13, G.TextHeight(text, value, width, size)) + 6
end

function G.Action(parent, label, run, x, y, width, primary, tip)
    local button = G.Take(parent, "button")
    G.Label(button, label, run, primary, tip)
    G.Place(button, parent, x, y, width, 26)
    return y + 30
end

-- Directory entries keep their secondary text inside the click target.
function G.DirectoryRow(parent, row, x, y, width, timeline, before, after)
    local button = G.Take(parent, "directory")
    local thumbnail = not timeline and row.artwork and E.ConceptA:ArtOn()
    local height = thumbnail and 43 or row.subtitle and (timeline and 32 or 37) or 29
    if not button.subtitle then
        button.subtitle = G.Text(button, 10, "muted")
        button.subtitle:SetPoint("LEFT", 35, -8)
        button.subtitle:SetPoint("RIGHT", -9, -8)
        button.subtitle:SetWordWrap(false)
        button.icon = button:CreateTexture(nil, "ARTWORK", nil, 1)
        button.icon:SetSize(18, 18)
        button.icon:SetPoint("LEFT", 9, 0)
    end
    local tip = row.label
    if row.tip or row.subtitle then tip = tip .. "\n" .. (row.tip or row.subtitle) end
    G.Label(button, row.label, row.run, row.selected, tip, timeline and "timeline" or true)
    button.subtitle:SetText(row.subtitle or "")
    button.subtitle:SetShown(row.subtitle ~= nil)
    button.label:ClearAllPoints()
    local titleY = row.subtitle and 7 or 0
    local inset = thumbnail and 52 or 35
    button.subtitle:ClearAllPoints()
    button.subtitle:SetPoint("LEFT", inset, -8)
    button.subtitle:SetPoint("RIGHT", -9, -8)
    button.label:SetPoint("LEFT", inset, titleY)
    button.icon:SetSize(thumbnail and 34 or 18, thumbnail and 34 or 18)
    button.label:SetPoint("RIGHT", -9, titleY)
    if timeline then
        local state = row.sectionState or 0
        button.icon:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\GlassTimeline")
        button.icon:SetTexCoord(state / 4, (state + 1) / 4, 0, 1)
    elseif thumbnail then
        button.icon:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\" .. row.artwork)
        button.icon:SetTexCoord(.64, .85, .08, .92)
    else
        E.ConceptA:Icon(button.icon, row.icon or "guides", "INV_Misc_Book_09")
    end
    if timeline and not button.railAbove then
        button.railAbove = button:CreateTexture(nil, "ARTWORK")
        button.railAbove:SetColorTexture(.42, .58, .68, .65)
        button.railAbove:SetWidth(1)
        button.railAbove:SetPoint("TOP", button, "TOPLEFT", 18, 0)
        button.railAbove:SetPoint("BOTTOM", button.icon, "CENTER")
        button.railBelow = button:CreateTexture(nil, "ARTWORK")
        button.railBelow:SetColorTexture(.42, .58, .68, .65)
        button.railBelow:SetWidth(1)
        button.railBelow:SetPoint("TOP", button.icon, "CENTER")
        button.railBelow:SetPoint("BOTTOM", button, "BOTTOMLEFT", 18, -3)
    end
    if button.railAbove then
        button.railAbove:SetShown(timeline and before == true)
        button.railBelow:SetShown(timeline and after == true)
    end
    G.Place(button, parent, x, y, width, height)
    return y + height + (timeline and 3 or 4)
end

function G.Progress(parent, value, x, y, width)
    local bar = G.Take(parent, "bar")
    bar:SetValue(value or 0)
    G.Place(bar, parent, x, y, width, 5)
    return y + 13
end

function G.Rule(parent, x, y, width)
    G.Place(G.Take(parent, "rule"), parent, x, y, width, 1)
    return y + 10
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
