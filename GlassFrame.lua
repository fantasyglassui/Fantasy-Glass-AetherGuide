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

-- The surfaces' own colours (Art/GlassSurfaces, tools/make_glass_art.py:
-- each state's fill), for the contrast checks. 0-255.
G.SURFACE_RGB = {
    [0] = { 23, 30, 37 }, [1] = { 32, 39, 46 }, [2] = { 34, 42, 50 }, [3] = { 21, 106, 171 },
    [4] = { 30, 54, 74 }, [5] = { 19, 25, 31 }, [6] = { 58, 38, 40 }, [7] = { 33, 41, 50 },
    [8] = { 30, 56, 76 }, [9] = { 26, 34, 41 },
}

---------------------------------------------------------------------------
-- Readable text (Feature 10): every text colour against its surface as WCAG
-- counts it, 4.5 for body text and 3 for large text (18 and up). A surface
-- drawn see-through is counted over the worst world behind it (white), so
-- a lower Tracker opacity lifts the tracker's quieter tones toward white
-- just enough, never below the ratio. High contrast: solid near-black
-- surfaces with a white edge, white text, yellow for the accent (7 to 1).
---------------------------------------------------------------------------
G.MIN_RATIO, G.LARGE_RATIO, G.LARGE_SIZE = 4.5, 3, 18
-- High contrast: how dark each surface is drawn (a multiplier on its art).
G.CONTRAST_SHADE = { [3] = .5, [4] = .6, [6] = .7, [8] = .6 }
G.CONTRAST_SHADE_OTHER = .35
G.CONTRAST_TONES = {
    white = { 1, 1, 1, 1 }, muted = { 1, 1, 1, 1 }, label = { 1, 1, 1, 1 }, quiet = { .78, .78, .78, 1 },
    accent = { 1, .86, .1, 1 }, warning = { 1, .82, .78, 1 }, caution = { 1, .86, .1, 1 },
}

function G.Contrast()
    local C = E.ConceptA
    return C and C.Contrast and C:Contrast() == true or false
end

local function Ratio(a, b)
    local A = E.Access
    if A and A.ContrastRatio then return A.ContrastRatio(a, b) end
    return 21
end
G.Ratio = Ratio

-- A surface's colour as you see it: its fill at opacity over the world
-- behind it (white, the worst case, unless said). contrast: as high
-- contrast draws it. Pure.
function G.SurfaceColor(state, opacity, contrast, behind)
    local rgb = G.SURFACE_RGB[state] or G.SURFACE_RGB[0]
    local shade = contrast and (G.CONTRAST_SHADE[state] or G.CONTRAST_SHADE_OTHER) or 1
    local a = math.max(0, math.min(1, tonumber(opacity) or 1))
    behind = behind or { 1, 1, 1 }
    local out = {}
    for i = 1, 3 do out[i] = rgb[i] / 255 * shade * a + behind[i] * (1 - a) end
    return out
end

-- The ratio a text needs: 3 when large (18 and up), else 4.5. Pure.
function G.NeedRatio(size)
    return (tonumber(size) or 0) >= G.LARGE_SIZE and G.LARGE_RATIO or G.MIN_RATIO
end

-- A colour mixed toward white just enough to reach need against bg
-- (white when even white can't). Pure.
function G.Lift(rgb, bg, need)
    if Ratio(rgb, bg) >= need then return { rgb[1], rgb[2], rgb[3], rgb[4] or 1 } end
    local lo, hi = 0, 1
    for _ = 1, 20 do
        local t = (lo + hi) / 2
        local c = { rgb[1] + (1 - rgb[1]) * t, rgb[2] + (1 - rgb[2]) * t, rgb[3] + (1 - rgb[3]) * t }
        if Ratio(c, bg) >= need then hi = t else lo = t end
    end
    return { rgb[1] + (1 - rgb[1]) * hi, rgb[2] + (1 - rgb[2]) * hi, rgb[3] + (1 - rgb[3]) * hi, rgb[4] or 1 }
end

-- A tone's colour: high contrast's, else the design's, lifted for the
-- surface it is on when that surface is see-through (backdrop =
-- { state, opacity }) so it still reads. size: the text's size.
local lifted = {}
function G.ToneColor(tone, backdrop, size, contrast)
    if contrast == nil then contrast = G.Contrast() end
    local base = (contrast and G.CONTRAST_TONES or tones)[tone or "white"] or (contrast and G.CONTRAST_TONES.white or tones.white)
    if not backdrop or contrast then return base end
    local need = G.NeedRatio(size)
    local key = tostring(tone) .. ":" .. tostring(backdrop[1]) .. ":" .. tostring(backdrop[2]) .. ":" .. need
    local c = lifted[key]
    if not c then
        c = G.Lift(base, G.SurfaceColor(backdrop[1], backdrop[2]), need)
        lifted[key] = c
    end
    return c
end

-- What a surface sits on: "world" (the dashboard window, the tracker),
-- "window" (a card, the search box), "card" (a button, a row, a warning on
-- a card), "tracker" (the tracker's buttons and warning). Pure.
G.WINDOW_OPACITY, G.CARD_OPACITY, G.TRACKER_OPACITY = .97, .96, .96
function G.Behind(on, contrast)
    if on == "window" then return G.SurfaceColor(G.STATE.window, G.WINDOW_OPACITY, contrast) end
    if on == "card" then return G.SurfaceColor(G.STATE.card, G.CARD_OPACITY, contrast, G.Behind("window", contrast)) end
    if on == "tracker" then return G.SurfaceColor(G.STATE.tracker, G.TRACKER_OPACITY, contrast) end
    return nil -- the world: white, the worst case
end

-- Every text colour Modern Glass puts on a surface: { tone, state,
-- opacity, size, on }. tests/glass_access_test.lua checks each one's ratio.
G.PAIRS = {
    -- the dashboard window over the world, and the header on it
    { "white", 0, .97, 21, "world" }, { "muted", 0, .97, 12, "world" }, { "white", 4, 1, 16, "window" },
    { "quiet", 5, 1, 13, "window" }, { "white", 5, 1, 13, "window" },
    -- a card, and what is on it
    { "white", 1, .96, 14, "window" }, { "muted", 1, .96, 13, "window" }, { "accent", 1, .96, 13, "window" },
    { "label", 1, .96, 11, "window" },
    { "white", 2, .92, 13, "card" }, { "quiet", 2, .92, 13, "card" }, { "white", 2, .80, 15, "card" },
    { "white", 3, 1, 13, "card" }, { "white", 4, 1, 14, "card" },
    { "white", 7, .90, 14, "card" }, { "muted", 7, .90, 13, "card" }, { "white", 8, 1, 14, "card" },
    { "muted", 8, 1, 13, "card" }, { "warning", 6, 1, 13, "card" },
    -- the tracker at its default opacity (.96) over the world; its buttons
    { "white", 9, .96, 12, "world" }, { "muted", 9, .96, 12, "world" }, { "accent", 9, .96, 12, "world" },
    { "label", 9, .96, 11, "world" }, { "white", 2, .92, 12, "tracker" }, { "white", 3, 1, 12, "tracker" },
    { "warning", 6, 1, 12, "tracker" },
}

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
-- The text size setting (Accessibility.lua, 90% to 150%) for all Modern
-- Glass text, the dashboard's and the tracker's.
function G.TextScale()
    if E.RemasterStyle then return E.RemasterStyle:Scale() end
    local A = E.Access
    local s = A and A.TextScale and A:TextScale() or 1
    return tonumber(s) or 1
end
-- A height or width that holds text, grown with the text size (and, for
-- the tracker, its own font size too). Never smaller than n.
function G.Grow(n, tracker)
    local s = G.TextScale()
    local F = E.Fonts
    if tracker and F and F.Scale then s = s * (tonumber(F:Scale()) or 1) end
    if s <= 1 then return n end
    return math.floor(n * s + 0.5)
end
G.texts = setmetatable({}, { __mode = "k" })
function G.SetFont(text, size, weight, tracker)
    text.glassBase = { size, weight, tracker }
    G.texts[text] = true
    local A = E.Access
    if E.RemasterStyle and E.RemasterStyle:Value("text") then size=math.floor(size*G.TextScale()+.5)
    elseif A and A.FontSize then size = A:FontSize(size) end
    local path = weight=="heading" and E.RemasterStyle and E.RemasterStyle:HeaderFont() or G.FontPath(weight)
    local F = E.Fonts
    if tracker and F then
        if F.Path then path = F:Path(path) or path end
        if F.Size then size = F:Size(size) end
    end
    local flags = tracker and F and F.Flags and F:Flags("") or ""
    local loaded,ok = pcall(text.SetFont,text,path,size,flags)
    if not loaded or ok == false then
        if path == G.FONTS.regular or path == G.FONTS.bold then G.fontFailed = true end
        pcall(text.SetFont,text,G.GameFont(),size,flags)
    end
    text.glassSize, text.glassWeight = size, weight
end

local function Tone(tone, backdrop, size)
    if E.RemasterStyle then return E.RemasterStyle:Tone(tone) end
    return G.ToneColor(tone, backdrop, size)
end
function G.Words(s)
    return E.RemasterStyle and E.RemasterStyle:Text(s) or s
end

-- After the text size or high contrast changed: every Glass text gets its
-- size and colour again (the views draw their own again too).
function G.Restyle()
    if G.Repaint then G.Repaint() end
    for text in pairs(G.texts) do
        local base = text.glassBase
        if base then G.SetFont(text, base[1], base[2], base[3]) end
        if text.glassTone then text:SetTextColor(unpack(Tone(text.glassTone, text.glassBackdrop, text.glassSize))) end
    end
end
-- A text's tone, kept so a change of look can colour it again.
function G.SetTone(text, tone, backdrop)
    text.glassTone, text.glassBackdrop = tone, backdrop
    text:SetTextColor(unpack(Tone(tone, backdrop, text.glassSize)))
end

-- A small heading in capitals ("CURRENT OBJECTIVE"), as the design targets
-- have them. Only where capitals are a thing and string.upper is safe:
-- ASCII letters and the accented Latin ones (U+00E0-U+00FE but the
-- division sign, and oe), so French, German, Spanish and Portuguese come
-- out whole. Russian, Korean and Chinese keep their words as they are.
G.KEEP_CASE = { ruRU = true, koKR = true, zhCN = true, zhTW = true }
function G.Caps(text, locale)
    if type(text) ~= "string" then return text end
    locale = locale or (E.TextLocale and E:TextLocale()) or (GetLocale and GetLocale()) or "enUS"
    if G.KEEP_CASE[locale] then return text end
    text = text:gsub("[a-z]+", string.upper)
    text = text:gsub("\195([\160-\190])", function(b)
        if b == "\183" then return nil end
        return "\195" .. string.char(b:byte() - 32)
    end)
    return (text:gsub("\197\147", "\197\146"))
end

function G.Text(parent, size, tone, weight)
    local text = parent:CreateFontString(nil, "OVERLAY")
    G.SetFont(text, size or 13, weight)
    G.SetTone(text, tone)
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

-- Nine pieces made the first time they're painted with a look (9.0
-- memory): a button drawn as plain words, and every button's hover, never
-- needs them until then. Paint fills it in.
local function LazySlice(parent, layer, corner)
    return { lazy = { parent, layer, corner } }
end
local function Fill(pieces)
    local l = pieces.lazy
    pieces.lazy = nil
    for i, texture in ipairs(Slice(l[1], l[2], l[3])) do pieces[i] = texture end
end
G.LazySlice = LazySlice

-- The texcoords of a state's nine pieces. Pure.
function G.SliceCoords(state, i)
    local x = math.floor(state / 8) * 64 + ((i - 1) % 3) * 16
    local y = (state % 8) * 64 + math.floor((i - 1) / 3) * 16
    return x / 128, (x + 16) / 128, y / 512, (y + 16) / 512
end

-- High contrast's white edge round a surface or button: four 1 px lines,
-- made once per frame.
local function Edge(owner, on)
    if not owner then return end
    if on and not owner.glassEdge then
        owner.glassEdge = {}
        for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
            local t = owner:CreateTexture(nil, "BORDER")
            t:SetColorTexture(1, 1, 1, 1)
            if side == "TOP" or side == "BOTTOM" then
                t:SetPoint(side .. "LEFT", 0, 0); t:SetPoint(side .. "RIGHT", 0, 0); t:SetHeight(1)
            else
                t:SetPoint("TOP" .. side, 0, 0); t:SetPoint("BOTTOM" .. side, 0, 0); t:SetWidth(1)
            end
            owner.glassEdge[#owner.glassEdge + 1] = t
        end
    end
    for _, t in ipairs(owner.glassEdge or {}) do t:SetShown(on == true) end
end

G.painted = setmetatable({}, { __mode = "k" })
local function Paint(pieces, state, opacity, owner)
    local contrast = owner ~= nil and state ~= nil and G.Contrast()
    local shade = contrast and (G.CONTRAST_SHADE[state] or G.CONTRAST_SHADE_OTHER) or 1
    if pieces.lazy and state then Fill(pieces) end
    local style=E.RemasterStyle
    local skin=style and style:Material() or atlas
    -- Solid text fields, translucent highlights. Keep requested opacity
    -- in saved settings even where a reading surface needs a higher floor.
    if state and style then
        shade=1
        if owner or state~=G.STATE.button then opacity=1 else opacity=.20 end
    end
    for i, texture in ipairs(pieces) do
        if state then
            if pieces.material~=skin then
                local ok,loaded=pcall(texture.SetTexture,texture,skin)
                texture.flatSkin=not ok or loaded==false
                if texture.flatSkin and texture.SetColorTexture then
                    if style and style:Skin()=="Paper" then texture:SetColorTexture(.98,.93,.82,1)
                    else texture:SetColorTexture(.04,.07,.10,1) end
                end
            end
            if not texture.flatSkin then texture:SetTexCoord(G.SliceCoords(state, i)) end
            texture:SetAlpha(contrast and 1 or opacity)
            if texture.SetVertexColor then texture:SetVertexColor(shade, shade, shade, 1) end
            texture:Show()
        else
            texture:Hide()
        end
    end
    if state then pieces.material=skin end
    if owner then
        owner.glassContrast = contrast and true or false
        G.painted[owner] = true
        Edge(owner, contrast and opacity > 0)
    end
end

function G.Surface(parent, opacity, name, state)
    local frame = CreateFrame("Frame", name, parent)
    frame.glass = Slice(frame, "BACKGROUND", 16)
    frame.glassStyle = state or (name and G.STATE.window or G.STATE.card)
    G.Opacity(frame, opacity or .95)
    return frame
end

local function Same(frame, state, opacity)
    return frame.glassStyle == state and frame.glassOpacity == opacity
        and (frame.glassContrast == true) == (state ~= nil and G.Contrast())
end
function G.Opacity(frame, opacity)
    if Same(frame, frame.glassStyle, opacity) then return end
    frame.glassOpacity = opacity
    Paint(frame.glass, frame.glassStyle, opacity, frame)
end

-- Another look for a surface (nil: nothing drawn, as a banner's picture is
-- the card).
function G.SurfaceStyle(frame, state, opacity)
    if Same(frame, state, opacity) then return end
    frame.glassStyle, frame.glassOpacity = state, opacity
    Paint(frame.glass, state, opacity, frame)
end

-- Every surface and button drawn again in the look of now (high contrast
-- on or off).
function G.Repaint()
    for owner in pairs(G.painted) do
        if owner.glass then Paint(owner.glass, owner.glassStyle, owner.glassOpacity or 1, owner) end
    end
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

-- A glyph in the middle of a button (a star, the filter funnel) instead of
-- words; the button's tip says what it does. G.Style hides it again, so a
-- pooled button taken for words never shows an old glyph.
function G.Glyph(button, name, size, r, g, b, a)
    if not button.glyph then
        button.glyph = button:CreateTexture(nil, "ARTWORK", nil, 2)
        button.glyph:SetPoint("CENTER", 0, 0)
    end
    button.glyph:SetSize(size or 16, size or 16)
    G.SetIcon(button.glyph, name, r, g, b, a)
    button.glyph:Show()
    return button.glyph
end

-- The add-on's own glyphs (Art/GlassIcons, 128 x 32, white, tinted here).
G.ICONS = { star = 0, starFilled = 1, filter = 2, more = 3 }
function G.SetIcon(texture, name, r, g, b, a)
    local cell = G.ICONS[name] or 0
    texture:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\GlassIcons")
    texture:SetTexCoord(cell / 4, (cell + 1) / 4, 0, 1)
    texture:SetVertexColor(r or 1, g or 1, b or 1, a or 1)
end

-- Rounded corners: ONE mask a texture (the game allows at most three on a
-- texture, so four corner masks fail). The mask is a rounded rectangle
-- stretched over the whole picture; to keep its corners round it comes in
-- shapes 1:1, 2:1, 4:1, 8:1 and 16:1 (each 64 high, its corner 6 of 64),
-- and the one nearest the picture's own shape is used. Made once per
-- picture and kept; a client without mask textures keeps square corners.
-- owner: the frame the texture is on (its parent by default); width/height:
-- the picture's size when it isn't set yet. Changes no size or place.
-- Returns true when the corners are rounded.
G.MASK_SHAPES = { 1, 2, 4, 8, 16 }
G.MASK_RADIUS = 6 / 64 -- the corner cut as a share of the mask's height

function G.MaskShape(width, height)
    width, height = tonumber(width) or 0, tonumber(height) or 0
    if width <= 0 or height <= 0 then return 4 end
    local ratio, best, bestGap = width / height, 1, math.huge
    for _, shape in ipairs(G.MASK_SHAPES) do
        local gap = math.abs(math.log(ratio) - math.log(shape))
        if gap < bestGap then best, bestGap = shape, gap end
    end
    return best
end

function G.RoundCorners(texture, radius, owner, width, height)
    if not texture then return false end
    owner = owner or (texture.GetParent and texture:GetParent())
    if not texture.glassMask then
        if not (owner and owner.CreateMaskTexture and texture.AddMaskTexture) then return false end
        local ok, mask = pcall(owner.CreateMaskTexture, owner)
        if not ok or not mask then return false end
        mask:SetAllPoints(texture)
        local added = pcall(texture.AddMaskTexture, texture, mask)
        if not added then return false end
        texture.glassMask = mask
    end
    local w = width or (texture.GetWidth and texture:GetWidth()) or 0
    local h = height or (texture.GetHeight and texture:GetHeight()) or 0
    local shape = G.MaskShape(w, h)
    if texture.glassMaskShape ~= shape then
        texture.glassMask:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\GlassMaskRound" .. shape, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        texture.glassMask.glassFile = "GlassMaskRound" .. shape
        texture.glassMaskShape = shape
    end
    return true
end

-- The rounded slices on a frame made elsewhere (an edit box).
function G.Skin(frame, state, opacity, corner)
    frame.glass = frame.glass or Slice(frame, "BACKGROUND", corner or 8)
    frame.glassStyle, frame.glassOpacity = state, opacity
    Paint(frame.glass, state, opacity, frame)
end

---------------------------------------------------------------------------
-- Buttons. Kinds: "primary" (the one blue action), "button" (quiet, an
-- outlined box), "tab" (a pill; selected: outlined in blue), "plain" (just
-- the word: the header's tabs not selected), "row" / "rowSelected" (a
-- list entry), "timeline" (a section on the guide's timeline: no box).
---------------------------------------------------------------------------
function G.Button(parent)
    local button = CreateFrame("Button", nil, parent)
    button.glass = LazySlice(button, "BACKGROUND", 8)
    -- The hover look is made the first time the pointer is over it.
    button.hover = LazySlice(button, "HIGHLIGHT", 8)
    button.label = G.Text(button, 13, "white", "bold")
    button.label:SetPoint("LEFT", 12, 0)
    button.label:SetPoint("RIGHT", -10, 0)
    button.label:SetJustifyV("MIDDLE")
    button.label:SetWordWrap(false)
    -- A pooled control may be reused while the pointer is held down.
    button:SetScript("OnMouseDown",function(self)
        self.pressLabel,self.pressAction=self.label:GetText(),self.run
    end)
    button:SetScript("OnClick", function(self)
        local old,fn=self.pressLabel,self.pressAction
        self.pressLabel,self.pressAction=nil,nil
        if old and (old~=self.label:GetText() or fn~=self.run) then return end
        if self.run then self.run() end
    end)
    button:SetScript("OnEnter", function(self)
        Paint(self.hover, G.STATE.button, .55)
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
    -- The tab you're on is filled in the blue, as the design's Leveling pill.
    tabSelected = { G.STATE.primary, 1 },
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
    if button.glyph then button.glyph:Hide() end
    button.label:SetText(G.Words(label))
    button.tip, button.run, button.kind = tip or label, run, kind
    local enabled = run ~= nil
    -- A primary action that can't be used now looks like a quiet button:
    -- its grey words would not read on the blue (2.1 to 1).
    local look = (kind == "primary" and not enabled) and KINDS.button or KINDS[kind]
    if not Same(button, look[1], look[2]) or button.glassKind ~= kind then
        button.glassOpacity, button.glassStyle, button.glassKind = look[2], look[1], kind
        Paint(button.glass, look[1], look[2], button)
    end
    button:SetEnabled(enabled)
    local tone = (kind == "plain") and "muted" or (enabled or kind == "timeline") and "white" or "quiet"
    G.SetTone(button.label, tone)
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
    -- The label sits 12 in from the left and 10 from the right (G.Button).
    if E.FitButtonLabel and button and button.label then E.FitButtonLabel(button, button.label, 22) end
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
    region.glassX, region.glassY = x, y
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
    box.glassStyle, box.glassOpacity = G.STATE.warning, 1
    Paint(box.glass, G.STATE.warning, 1, box)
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
    hover = function(parent)
        -- A see-through spot over a line that shows its tooltip; clicks
        -- and drags go through to the frame under it.
        local f = CreateFrame("Frame", nil, parent)
        if f.SetMouseClickEnabled and f.SetMouseMotionEnabled then
            f:SetMouseClickEnabled(false)
            f:SetMouseMotionEnabled(true)
        else
            f:EnableMouse(true)
        end
        f:SetScript("OnEnter", function(self)
            if not (GameTooltip and self.tipTitle) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.tipTitle, 1, 1, 1)
            for _, line in ipairs(self.tipLines or {}) do GameTooltip:AddLine(line, .8, .86, .9, true) end
            GameTooltip:Show()
        end)
        f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        return f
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

-- A line of text at x, y; returns the y under it. weight "bold" for titles;
-- tracker = true lets the tracker's font settings apply.
function G.Line(parent, value, x, y, width, size, tone, weight, tracker, gap)
    local text = G.Take(parent, "text")
    G.SetFont(text, size or 13, weight, tracker)
    G.SetTone(text, tone, parent.glassBackdrop)
    text:SetJustifyH("LEFT")
    text:SetHeight(0)
    text:SetWordWrap(true)
    text:SetText(G.Words(value or ""))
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
-- row.wrap with a picture (the Modern Glass guide list): a roomy row, a
-- larger picture, the whole name on up to two lines and the status under it.
G.ROOMY_ROW = { min = 72, picture = { 58, 52 }, title = 16, status = 14 }
function G.DirectoryRow(parent, row, x, y, width, timeline, before, after, tall)
    local button = G.Take(parent, "directory")
    local thumbnail = not timeline and row.artwork and E.ConceptA:ArtOn()
    local roomy = row.wrap and thumbnail and true or false
    local height = G.Grow(timeline and (row.subtitle and 46 or 30) or thumbnail and 54 or row.subtitle and 44 or 34)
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
    button.subtitle:SetText(G.Words(row.subtitle or ""))
    button.subtitle:SetShown(row.subtitle ~= nil)
    local inset = timeline and 26 or roomy and (G.ROOMY_ROW.picture[1] + 22) or thumbnail and 62 or 38
    local titleY = row.subtitle and G.Grow(10) or 0
    if timeline then titleY = height / 2 - 14 end
    button.label:ClearAllPoints()
    if timeline then
        -- A section: its name (on two lines when it needs them, never cut
        -- mid-word), its state under it, the dot by the name's first line.
        local textW = width - inset - 6
        G.SetFont(button.label, 15, "bold")
        G.SetFont(button.subtitle, 14)
        button.label:SetWordWrap(true)
        if button.label.SetMaxLines then button.label:SetMaxLines(2) end
        button.label:SetJustifyV("TOP")
        button.label:SetWidth(textW)
        local size = button.label.glassSize or 15
        local lineH = math.max(18, math.floor(size * 1.2 + 0.5))
        local measured = G.TextHeight(button.label, row.label, textW, size)
        local lines = measured > size * 1.7 and 2 or 1
        local subH = math.max(17, math.floor((button.subtitle.glassSize or 14) * 1.2 + 0.5))
        button.label:SetPoint("TOPLEFT", inset, -2)
        button.label:SetHeight(lines * lineH)
        button.subtitle:ClearAllPoints()
        button.subtitle:SetPoint("TOPLEFT", inset, -(2 + lines * lineH + 3))
        button.subtitle:SetPoint("RIGHT", -6, 0)
        button.subtitle:SetHeight(row.subtitle and subH or 1)
        height = math.max(height, 2 + lines * lineH + (row.subtitle and (subH + 3) or 0) + 9)
        button.glassRoomy = true
    elseif roomy then
        -- The name wraps (never cut mid-word with "..."), at most two lines.
        local R = G.ROOMY_ROW
        local textW = width - inset - 12
        G.SetFont(button.label, R.title, "bold")
        G.SetFont(button.subtitle, R.status)
        button.label:SetWordWrap(true)
        if button.label.SetMaxLines then button.label:SetMaxLines(2) end
        button.label:SetJustifyV("TOP")
        button.label:SetWidth(textW)
        local title = button.label.glassSize or R.title
        local status = button.subtitle.glassSize or R.status
        local lineH = math.floor(title * 1.2 + 0.5)
        local measured = G.TextHeight(button.label, row.label, textW, title)
        local lines = measured > title * 1.7 and 2 or 1
        local statusH = row.subtitle and (math.floor(status * 1.2 + 0.5) + 4) or 0
        local content = lines * lineH + statusH
        height = math.max(G.Grow(R.min), content + 26)
        local top = math.floor((height - content) / 2)
        button.label:SetPoint("TOPLEFT", inset, -top)
        button.label:SetHeight(lines * lineH)
        button.subtitle:ClearAllPoints()
        button.subtitle:SetPoint("TOPLEFT", inset, -(top + lines * lineH + 6))
        button.subtitle:SetPoint("RIGHT", -12, 0)
        button.subtitle:SetHeight(math.floor(status * 1.2 + 0.5))
        button.glassRoomy = true
    else
        if button.glassRoomy then
            button.label:SetWordWrap(false)
            if button.label.SetMaxLines then button.label:SetMaxLines(1) end
            button.label:SetJustifyV("MIDDLE")
            button.label:SetHeight(0)
            button.subtitle:SetHeight(0)
            G.SetFont(button.subtitle, 13)
            button.glassRoomy = nil
        end
        button.label:SetPoint("LEFT", inset, titleY)
        button.label:SetPoint("RIGHT", -9, titleY)
        G.SetFont(button.label, timeline and 16 or 14, "bold")
        G.SetFont(button.subtitle, timeline and 14 or 13)
        button.subtitle:ClearAllPoints()
        local subY = timeline and (height / 2 - 36) or -10
        button.subtitle:SetPoint("LEFT", inset, subY)
        button.subtitle:SetPoint("RIGHT", -9, subY)
    end
    button.icon:ClearAllPoints()
    if timeline then
        local state = row.sectionState or 0
        -- The design's dot: 18 across, centred on the line (x 10).
        button.icon:SetSize(18, 18)
        button.icon:SetPoint("TOPLEFT", 1, -3)
        button.icon:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\GlassTimeline")
        button.icon:SetTexCoord(state / 4, (state + 1) / 4, 0, 1)
    elseif thumbnail then
        local pw, ph = 46, 42
        if roomy then pw, ph = G.ROOMY_ROW.picture[1], G.ROOMY_ROW.picture[2] end
        button.icon:SetSize(pw, ph)
        button.icon:SetPoint("LEFT", roomy and 10 or 7, 0)
        button.icon:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\" .. row.artwork)
        button.icon:SetTexCoord(.60, .88, .08, .92)
        if roomy then G.RoundCorners(button.icon, 5, button) end
    else
        button.icon:SetSize(18, 18)
        button.icon:SetPoint("LEFT", 10, 0)
        E.ConceptA:Icon(button.icon, row.icon or "guides", "INV_Misc_Book_09")
    end
    -- The timeline's line: from the dot above to the dot below.
    if timeline and not button.railAbove then
        button.railAbove = button:CreateTexture(nil, "BORDER")
        button.railAbove:SetColorTexture(.39, .52, .61, .75)
        button.railAbove:SetWidth(2)
        button.railAbove:SetPoint("TOP", button, "TOPLEFT", 10, 0)
        button.railAbove:SetPoint("BOTTOM", button.icon, "TOP")
        button.railBelow = button:CreateTexture(nil, "BORDER")
        button.railBelow:SetColorTexture(.39, .52, .61, .75)
        button.railBelow:SetWidth(2)
        button.railBelow:SetPoint("TOP", button.icon, "BOTTOM")
        button.railBelow:SetPoint("BOTTOM", button, "BOTTOMLEFT", 10, 0)
    end
    if button.railAbove then
        button.railAbove:SetShown(timeline and before == true)
        button.railBelow:SetShown(timeline and after == true)
    end
    G.Place(button, parent, x, y, width, height)
    return y + height + (timeline and 0 or (roomy and 10 or 6))
end

function G.Progress(parent, value, x, y, width)
    local bar = G.Take(parent, "bar")
    if E.RemasterStyle then bar:SetStatusBarColor(unpack(E.RemasterStyle:Tone("accent"))) end
    bar:SetValue(value or 0)
    G.Place(bar, parent, x, y, width, 4)
    return y + 12
end

function G.Rule(parent, x, y, width)
    local line=G.Take(parent,"rule")
    if E.RemasterStyle then local ink=E.RemasterStyle:Tone("muted");line:SetColorTexture(ink[1],ink[2],ink[3],.45) end
    G.Place(line,parent,x,y,width,1)
    return y + 10
end

-- A quiet line (advice, a mild warning: no box) with a tooltip when tip
-- lines are given; returns the y under it.
function G.Hint(parent, value, x, y, width, size, tone, tipTitle, tipLines, tracker)
    local bottom = G.Line(parent, value, x, y, width, size, tone, nil, tracker, 4)
    if tipTitle then
        local hover = G.Take(parent, "hover")
        hover.tipTitle, hover.tipLines = tipTitle, tipLines
        G.Place(hover, parent, x, y, width, math.max(1, bottom - y - 4))
    end
    return bottom
end

-- A warning in its tinted box; returns the y under the box.
function G.Warning(parent, value, x, y, width, size, tracker)
    local box = G.Take(parent, "warnbox")
    local text = box.text
    if not Same(box, G.STATE.warning, 1) then Paint(box.glass, G.STATE.warning, 1, box) end
    G.SetFont(text, size or 13, "bold", tracker)
    G.SetTone(text, "warning")
    text:SetWidth(width - 28)
    text:SetWordWrap(true)
    text:SetText(G.Words(value or ""))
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
