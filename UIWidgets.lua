-- Shared frame construction; no frames are created at file load.
local Engine=AetherGuide
function Engine.CreateGlassSlider(parent, name)
    local s = CreateFrame("Slider", name, parent, "BackdropTemplate")
    s:SetOrientation("HORIZONTAL")
    s:SetHeight(16)
    s:EnableMouse(true)
    s:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    Engine:Tint(s, "SetBackdropColor", "background", 0.8)
    Engine:Tint(s, "SetBackdropBorderColor", "border", 0.45)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 18)
    Engine:Tint(thumb, "SetColorTexture", "border", 0.9)
    s:SetThumbTexture(thumb)
    s.Low = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.Low:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 0, -2)
    s.High = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.High:SetPoint("TOPRIGHT", s, "BOTTOMRIGHT", 0, -2)
    s.Text = s:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    s.Text:SetPoint("BOTTOM", s, "TOP", 0, 2)
    return s
end
