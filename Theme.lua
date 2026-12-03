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
P.rgb={ background=P.background, highlight=P.highlight, border={.45,.82,1}, navigation={.40,.88,1}, pinInterior={.05,.08,.14}, white={1,1,1}, black={0,0,0}, contrastArrow={1,.86,.1}, marker={1,.85,.40}, itemGold={1,.82,.30}, itemText={1,.88,.50}, mutedText={.7,.78,.9}, progressTrack={.15,.22,.35}, noteText={.92,.95,1}, exportText={.85,.90,.98} }
function Engine:Tint(object,method,role,alpha)
    local rgb=assert(P.rgb[role] or P.actionRGB[role],"Unknown palette role: "..tostring(role))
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
    Engine.SharedGlass[f]={alpha=bgAlpha,explicit=borderR~=nil or borderG~=nil or borderB~=nil or borderA~=nil}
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

local function CreateGlassButton(parent, width, height, text)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width, height)
    ApplyGlassStyle(btn, 0.52)

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Engine:Tint(hl, "SetColorTexture", "highlight", 0.22)

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER")
    fs:SetText(text or "")
    textCount=textCount+1; Engine.SharedText[textCount]=fs
    if Engine.Access and Engine.Access.StyleText then Engine.Access:StyleText(fs) end
    btn.label = fs

    function btn:SetText(t)
        fs:SetText(t)
    end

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

-- Shared with Gear.lua so its window matches the tracker.
Engine.ApplyGlassStyle = ApplyGlassStyle
Engine.CreateGlassButton = CreateGlassButton

Engine.GetGlassConfig = GetGlassConfig

function Engine:RefreshSharedGlass()
    for frame,opts in pairs(self.SharedGlass) do
        if not opts.explicit then ApplyGlassStyle(frame,opts.alpha) end
    end
end
