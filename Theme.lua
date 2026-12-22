-- Shared palette and glass factories; loaded before UI consumers.
local Engine = AetherGuide
Engine.SharedText = setmetatable({}, {__mode="v"})
Engine.SharedGlass = setmetatable({}, {__mode="k"})
local textCount=0
local P = {background={0.04,0.06,0.11},highlight={0.35,0.72,0.98},accent="66d9ff",muted="8899aa",success="66ff99",warning="ffd966",danger="ff7a7a",actions={ACCEPT="66ff99",COMPLETE="ffd966",TURNIN="66d9ff",TRAVEL="c0c8ff",FLY="c0c8ff",HEARTH="d9b3ff",TRAIN="ff9f66",GRIND="ff7a7a",BUY="ffe08a"}}
P.contrast={bg={0,0,0,.92},border={1,1,1,1},text={1,1,1},arrow={1,.86,.1,1}}
P.legacy={ ["66d9ff"]="accent",["66ff99"]="success",["ffd966"]="warning",["ff7a7a"]="danger",["ff5555"]="danger",["ff6666"]="danger",["ff7777"]="danger",["ff4444"]="danger",["ffcc66"]="warning",["ffb366"]="warning",["ff8800"]="warning",["ff9f66"]="training",["8899aa"]="muted",["99aabb"]="muted",["999999"]="muted",["ffffff"]="whiteText",["88ccff"]="accent",["99ccff"]="accent",["101820"]="darkText" }
P.training="ff9f66"; P.whiteText="ffffff"; P.darkText="101820"
Engine.Palette=P
function Engine:ColorText(role,text) local c=P.actions[role] or P[role]; return "|cff"..(type(c)=="string" and c or P.accent)..tostring(text or "").."|r" end
function Engine:HexRGB(hex) return tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255 end
P.actionRGB={}
for action,hex in pairs(P.actions) do P.actionRGB[action]={Engine:HexRGB(hex)} end
P.rgb={ background=P.background, highlight=P.highlight, border={.45,.82,1}, navigation={.40,.88,1}, pinInterior={.05,.08,.14}, white={1,1,1}, black={0,0,0}, contrastArrow={1,.86,.1}, arrived={.30,.85,.45}, progressLit={.40,1,.60}, marker={1,.85,.40}, itemGold={1,.82,.30}, itemText={1,.88,.50}, mutedText={.7,.78,.9}, progressTrack={.15,.22,.35}, noteText={.92,.95,1}, exportText={.85,.90,.98} }
function Engine:Tint(object,method,role,alpha)
    local rgb=P.rgb[role] or P.actionRGB[role]
    if not rgb and type(P[role])=="string" then rgb={Engine:HexRGB(P[role])} end -- text roles: warning, accent, success, danger, muted, training
    assert(rgb,"Unknown palette role: "..tostring(role))
    if alpha==nil then object[method](object,rgb[1],rgb[2],rgb[3]) else object[method](object,rgb[1],rgb[2],rgb[3],alpha) end
end
local function GetGlassConfig()
    if AetherGuideDB and type(AetherGuideDB.glass) == "table" then
        return AetherGuideDB.glass
    end
    return {
        bgAlpha = 0.88,
        scale = 1.0,
        bgColor = { 0.04, 0.035, 0.03 },
        borderColor = { 0.66, 0.52, 0.17, 1.0 },
        themeKey = "goldtrim",
    }
end

local function ApplyGlassStyle(f, bgAlpha, borderR, borderG, borderB, borderA)
    Engine.SharedGlass[f]={alpha=bgAlpha,explicit=borderR~=nil or borderG~=nil or borderB~=nil or borderA~=nil,
        border={borderR,borderG,borderB,borderA}}
    local cfg = GetGlassConfig()
    local bc = cfg.borderColor or { 0.45, 0.82, 1.0, 0.60 }

    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        tile = false,
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    local bg=(type(cfg.bgColor)=="table" and #cfg.bgColor>=3) and cfg.bgColor or Engine.Palette.background
    f:SetBackdropColor(bg[1],bg[2],bg[3],bgAlpha or cfg.bgAlpha or 0.66)
    f:SetBackdropBorderColor(
        borderR or bc[1] or 0.45,
        borderG or bc[2] or 0.82,
        borderB or bc[3] or 1.0,
        borderA or bc[4] or 0.60
    )
end

-- A label that is longer than its button (a long translation) shrinks, down
-- to FIT_MIN points, and past that is cut with "..." instead of spilling out
-- of the button (6.0 final #34). Pure: the font size for a text that is
-- `width` wide in a space `avail` wide, at `base` points.
Engine.LABEL_FIT_MIN = 8
function Engine.FitFontSize(base, avail, width, min)
    base, min = tonumber(base) or 12, tonumber(min) or Engine.LABEL_FIT_MIN
    avail, width = tonumber(avail), tonumber(width)
    if not avail or avail <= 0 or not width or width <= avail then return base end
    return math.max(math.min(base, min), math.floor(base * avail / width))
end

-- inset: what the button keeps beside its label (8; Glass buttons 22).
local function FitLabel(btn, fs, inset)
    local ok = pcall(function()
        local w = btn:GetWidth()
        if not w or w <= 12 then return end
        local avail = w - (inset or 8)
        local file, size, flags = fs:GetFont()
        if not file or not size then return end
        if not btn.labelFitSize or size ~= btn.labelFitSize then btn.labelBaseSize = size end
        fs:SetWidth(0) -- measure the whole text, not the cut-off one
        local want = Engine.FitFontSize(btn.labelBaseSize, avail, fs:GetStringWidth())
        if want ~= size then fs:SetFont(file, want, flags) end
        btn.labelFitSize = want
        fs:SetWidth(avail)
        fs:SetWordWrap(false)
    end)
    return ok
end
Engine.FitButtonLabel = FitLabel

local function CreateGlassButton(parent, width, height, text)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width, height)
    ApplyGlassStyle(btn, 0.52)

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Engine:Tint(hl, "SetColorTexture", "highlight", 0.22)
    btn.squareHighlight = hl

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER")
    fs:SetText(text or "")
    textCount=textCount+1; Engine.SharedText[textCount]=fs
    if Engine.Access and Engine.Access.StyleText then Engine.Access:StyleText(fs) end
    btn.label = fs

    function btn:SetText(t)
        fs:SetText(t)
        FitLabel(self, fs)
    end
    FitLabel(btn, fs)
    if btn.HookScript then btn:HookScript("OnSizeChanged", function(self) FitLabel(self, fs) end) end

    return btn
end

-- A step's main button (Next) is filled with the theme's edge color.
local function StylePrimary(btn, bc)
    if not (btn and btn.SetBackdropColor) then return end
    bc = bc or GetGlassConfig().borderColor or { 0.66, 0.52, 0.17, 1.0 }
    btn:SetBackdropColor(math.min(1, bc[1] * 1.25), math.min(1, bc[2] * 1.25), math.min(1, bc[3] * 1.25), 0.95)
    btn:SetBackdropBorderColor(bc[1], bc[2], bc[3], 1)
    if btn.label and btn.label.SetTextColor then btn.label:SetTextColor(0.08, 0.06, 0.03) end
end
Engine.StylePrimary = StylePrimary

-- A window's header: a darker band across the top with a line in the theme's
-- edge color under it (the tracker, the dashboard, the guide menu).
Engine.headerBands = {}
local function AddHeaderBand(f, height)
    local band = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    band:SetPoint("TOPLEFT", 1, -1)
    band:SetPoint("TOPRIGHT", -1, -1)
    band:SetHeight(height or 34)
    band:SetColorTexture(0, 0, 0, 0.35)
    local line = f:CreateTexture(nil, "BORDER")
    line:SetPoint("TOPLEFT", band, "BOTTOMLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT", 0, 0)
    line:SetHeight(1)
    local bc = GetGlassConfig().borderColor or { 0.66, 0.52, 0.17, 1.0 }
    line:SetColorTexture(bc[1], bc[2], bc[3], (bc[4] or 0.6) * 0.8)
    Engine.headerBands[#Engine.headerBands + 1] = line
    return band, line
end
Engine.AddHeaderBand = AddHeaderBand

function Engine:RecolorHeaderBands()
    local bc = GetGlassConfig().borderColor or { 0.66, 0.52, 0.17, 1.0 }
    for _, line in ipairs(self.headerBands) do line:SetColorTexture(bc[1], bc[2], bc[3], (bc[4] or 0.6) * 0.8) end
end

-- The theme's edge color, lightened, as a color code for text ("ffd96a").
function Engine:EdgeHex()
    local bc = GetGlassConfig().borderColor or { 0.66, 0.52, 0.17, 1.0 }
    local function c(v) return math.floor(math.min(1, v * 0.55 + 0.45) * 255 + 0.5) end
    return ("%02x%02x%02x"):format(c(bc[1]), c(bc[2]), c(bc[3]))
end

-- Titles in the game's quest-title lettering, in the theme's light edge color.
function Engine:StyleTitle(fs, size)
    if not (fs and fs.SetFont) then return end
    local font = Engine.FantasyGlassLook and Engine.FantasyGlassLook:TitleFont()
    if not font or fs:SetFont(font, size or 14, "") == false or not fs:GetFont() then
        fs:SetFont("Fonts\\MORPHEUS.TTF", size or 14, "")
    end
    local hex = self:EdgeHex()
    fs:SetTextColor(tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255)
end

-- Rounded glass (3.6.3): a frame drawn as a soft-cornered card, or as a pill
-- when radius is "pill" (half its height). Two stretched art pieces, an edge
-- ring and a fill, each cut into nine parts so the corners stay round at any
-- size. The frame keeps answering SetBackdropColor and SetBackdropBorderColor
-- (the theme, Next's gold fill and high contrast all use them), and
-- SetBackdrop does nothing for it.
local ROUND_ART = "Interface\\AddOns\\AetherGuide\\Art\\Round"
local CUTS = { -- left, right, top, bottom of the art for each of the nine parts
    { 0, 0.5, 0, 0.5 }, { 0.49, 0.51, 0, 0.5 }, { 0.5, 1, 0, 0.5 },
    { 0, 0.5, 0.49, 0.51 }, { 0.49, 0.51, 0.49, 0.51 }, { 0.5, 1, 0.49, 0.51 },
    { 0, 0.5, 0.5, 1 }, { 0.49, 0.51, 0.5, 1 }, { 0.5, 1, 0.5, 1 },
}
-- High-resolution art (4.0): on screens 1440 pixels tall or more the art
-- comes from the 256 px copies (Art/Round*HD.tga, tools/make_round_art.py),
-- so the corners stay sharp when the game draws them large.
Engine.HD_SCREEN_HEIGHT = 1440
function Engine.RoundArtSuffix()
    if Engine.roundArtSuffix == nil then
        local h
        if GetPhysicalScreenSize then
            local ok, _, ph = pcall(GetPhysicalScreenSize)
            h = ok and tonumber(ph) or nil
        end
        Engine.roundArtSuffix = (h and h >= Engine.HD_SCREEN_HEIGHT) and "HD" or ""
    end
    return Engine.roundArtSuffix
end
local function NineParts(f, art, layer, sub)
    local t = {}
    for i = 1, 9 do
        local x = f:CreateTexture(nil, layer, nil, sub)
        x:SetTexture(ROUND_ART .. art .. Engine.RoundArtSuffix())
        x:SetTexCoord(CUTS[i][1], CUTS[i][2], CUTS[i][3], CUTS[i][4])
        t[i] = x
    end
    return t
end
local function PlaceParts(f, t, c)
    for i = 1, 9 do t[i]:ClearAllPoints() end
    t[1]:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0); t[1]:SetSize(c, c)
    t[3]:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0); t[3]:SetSize(c, c)
    t[7]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0); t[7]:SetSize(c, c)
    t[9]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0); t[9]:SetSize(c, c)
    t[2]:SetPoint("TOPLEFT", t[1], "TOPRIGHT"); t[2]:SetPoint("BOTTOMRIGHT", t[3], "BOTTOMLEFT")
    t[8]:SetPoint("TOPLEFT", t[7], "TOPRIGHT"); t[8]:SetPoint("BOTTOMRIGHT", t[9], "BOTTOMLEFT")
    t[4]:SetPoint("TOPLEFT", t[1], "BOTTOMLEFT"); t[4]:SetPoint("BOTTOMRIGHT", t[7], "TOPRIGHT")
    t[6]:SetPoint("TOPLEFT", t[3], "BOTTOMLEFT"); t[6]:SetPoint("BOTTOMRIGHT", t[9], "TOPRIGHT")
    t[5]:SetPoint("TOPLEFT", t[1], "BOTTOMRIGHT"); t[5]:SetPoint("BOTTOMRIGHT", t[9], "TOPLEFT")
end
local function CornerSize(f)
    local r = f.agRadius
    local w, h = f:GetWidth() or 0, f:GetHeight() or 0
    local half = math.max(1, math.min(w > 0 and w or 999, h > 0 and h or 999) / 2)
    if r == "pill" then return half end
    return math.min(tonumber(r) or 8, half)
end
local function LayoutRound(f)
    local R = f.agRound
    if not R then return end
    local c = CornerSize(f)
    if R.c == c then return end
    R.c = c
    PlaceParts(f, R.edge, c)
    PlaceParts(f, R.fill, c)
    if R.glow then PlaceParts(f, R.glow, c) end
end
local function Paint(t, r, g, b, a)
    for i = 1, 9 do t[i]:SetVertexColor(r or 0, g or 0, b or 0, a or 1) end
end

function Engine.RoundGlass(f, radius, glow)
    if not f or f.agRound then return f end
    if f.SetBackdrop then f:SetBackdrop(nil) end
    if f.squareHighlight then f.squareHighlight:SetAlpha(0) end
    f.agRadius = radius or 8
    local R = { edge = NineParts(f, "Edge", "BACKGROUND", -7), fill = NineParts(f, "Fill", "BACKGROUND", -8) }
    if glow then
        R.glow = NineParts(f, "Fill", "HIGHLIGHT", 0)
        Paint(R.glow, 1, 0.9, 0.6, 0.12)
    end
    f.agRound = R
    f.SetBackdrop = function() end
    f.SetBackdropColor = function(_, r, g, b, a) Paint(R.fill, r, g, b, a) end
    f.SetBackdropBorderColor = function(_, r, g, b, a) Paint(R.edge, r, g, b, a) end
    f:HookScript("OnSizeChanged", LayoutRound)
    LayoutRound(f)
    local opts = Engine.SharedGlass[f]
    if opts then
        local b = opts.border or {}
        ApplyGlassStyle(f, opts.alpha, b[1], b[2], b[3], b[4])
    end
    return f
end

-- Hide or show a rounded frame's own drawing (compact mode hides the card).
function Engine.ShowRoundGlass(f, on)
    local R = f and f.agRound
    if not R then return end
    for _, set in pairs({ R.edge, R.fill, R.glow }) do
        for i = 1, 9 do if on then set[i]:Show() else set[i]:Hide() end end
    end
end
Engine.LayoutRoundGlass = LayoutRound

-- Shared with Gear.lua so its window matches the tracker.
Engine.ApplyGlassStyle = ApplyGlassStyle
Engine.CreateGlassButton = CreateGlassButton

Engine.GetGlassConfig = GetGlassConfig

function Engine:RefreshSharedGlass()
    for frame,opts in pairs(self.SharedGlass) do
        if not opts.explicit then ApplyGlassStyle(frame,opts.alpha) end
    end
end
