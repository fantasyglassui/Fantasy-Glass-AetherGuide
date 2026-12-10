-- AetherGuide/Fonts.lua
-- Font choices (roadmap 4.0): pick the tracker's font and text size in
-- settings (Display). The game's own fonts, so every client has them, and
-- (4.5, roadmap #86) OpenDyslexic, a font made to be easier to read with
-- dyslexia. It ships in Art/Fonts unchanged, under the SIL Open Font
-- License 1.1 (Art/Fonts/OFL.txt). It has no Korean or Chinese letters,
-- so it isn't offered on those clients (it does have Cyrillic).
-- Accessibility.lua applies them with larger text and high contrast, on the
-- tracker's step, note, objectives and step list.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Fonts = {}
Engine.Fonts = Fonts

-- value "" keeps the tracker's own font.
-- The game's Latin fonts have no Cyrillic, Korean or Chinese letters (text in
-- them shows as blanks), so those clients get their own files instead.
Fonts.CLIENT_FACES = {
    ruRU = {
        { value = "Fonts\\FRIZQT___CYR.TTF", label = "Friz Quadrata" },
        { value = "Fonts\\ARIALN.TTF", label = "Arial Narrow" },
        { value = "Fonts\\MORPHEUS_CYR.TTF", label = "Morpheus" },
        { value = "Fonts\\SKURRI_CYR.TTF", label = "Skurri" },
    },
    koKR = {
        { value = "Fonts\\2002B.TTF", label = "Bold" },
        { value = "Fonts\\K_Pagetext.TTF", label = "Quest text" },
        { value = "Fonts\\K_Damage.TTF", label = "Damage numbers" },
    },
    zhCN = {
        { value = "Fonts\\ARHei.ttf", label = "Chat" },
        { value = "Fonts\\ARKai_C.ttf", label = "Damage numbers" },
    },
    zhTW = {
        { value = "Fonts\\bHEI01B.ttf", label = "Chat" },
        { value = "Fonts\\bKAI00M.ttf", label = "Damage numbers" },
    },
}
Fonts.LATIN_FACES = {
    { value = "Fonts\\FRIZQT__.TTF", label = "Friz Quadrata" },
    { value = "Fonts\\ARIALN.TTF", label = "Arial Narrow" },
    { value = "Fonts\\MORPHEUS.TTF", label = "Morpheus" },
    { value = "Fonts\\skurri.ttf", label = "Skurri" },
}
-- The choices for a client language. Pure.
function Fonts.FacesFor(loc)
    local out = { { value = "", label = "Standard" } }
    for _, c in ipairs(Fonts.CLIENT_FACES[loc] or Fonts.LATIN_FACES) do out[#out + 1] = c end
    return out
end
Fonts.FACES = Fonts.FacesFor(Engine.LOCALE or (Engine.TextLocale and Engine:TextLocale()) or (GetLocale and GetLocale()) or "enUS")
-- OpenDyslexic (SIL Open Font License 1.1, by Abbie Gonzalez; unmodified).
Fonts.DYSLEXIA = "Interface\\AddOns\\AetherGuide\\Art\\Fonts\\OpenDyslexic-Regular.otf"
Fonts.LATIN_ONLY = { [Fonts.DYSLEXIA] = true }
Fonts.NO_LATIN_CLIENTS = { koKR = true, zhCN = true, zhTW = true }
function Fonts.ClientReadsLatin()
    local loc = Engine.LOCALE or (Engine.TextLocale and Engine:TextLocale()) or (GetLocale and GetLocale()) or "enUS"
    return not Fonts.NO_LATIN_CLIENTS[loc]
end
if Fonts.ClientReadsLatin() then
    Fonts.FACES[#Fonts.FACES + 1] = { value = Fonts.DYSLEXIA, label = "OpenDyslexic (dyslexia-friendly)" }
end

Fonts.SIZES = {
    { value = 1, label = "Normal" },
    { value = 1.15, label = "Large" },
    { value = 1.3, label = "Larger" },
    { value = 1.5, label = "Largest" },
    { value = 0.9, label = "Small" },
}

local function Known(list, v)
    for _, c in ipairs(list) do if c.value == v then return true end end
    return false
end

-- Fonts the game wouldn't load (Accessibility.lua then keeps the text's own).
Fonts.failed = {}
function Fonts:Failed(path) if path then self.failed[path] = true end end

-- The font file for text whose own font is path.
function Fonts:Path(path)
    local v = Engine:GetSetting("trackerFont")
    if type(v) == "string" and v ~= "" and Known(self.FACES, v) and not self.failed[v] then
        if self.LATIN_ONLY[v] and not self.ClientReadsLatin() then return path end
        return v
    end
    -- Standard: Fantasy Glass UI's font when matching it (FantasyGlassLook.lua).
    local fg = (v == nil or v == "") and Engine.FantasyGlassLook and Engine.FantasyGlassLook:BodyFont()
    if fg and not self.failed[fg] then return fg end
    return path
end

-- How much bigger the tracker's text is (font size choice and streamer mode).
function Fonts:Scale()
    local v = tonumber(Engine:GetSetting("trackerFontSize")) or 1
    if not Known(self.SIZES, v) then v = 1 end
    local extra = Engine.Streamer and Engine.Streamer:TextScale() or 1
    return v * extra
end

function Fonts:Size(size)
    size = tonumber(size) or 12
    return math.floor(size * self:Scale() + 0.5)
end

-- Outline flags: streamer mode outlines text so it reads on any background.
function Fonts:Flags(flags)
    flags = flags or ""
    if Engine.Streamer and Engine.Streamer:On() and not tostring(flags):find("OUTLINE") then
        flags = (flags ~= "" and (flags .. ",") or "") .. "OUTLINE"
    end
    return flags
end

function Fonts:Apply()
    if Engine.Access then Engine.Access:Apply() end
end

Engine:RegisterSetting({
    key = "trackerFont", section = "display", default = "",
    label = "Tracker font",
    tooltip = "The lettering of the tracker's step, note and step list. Click to try the next one.",
    choices = Fonts.FACES,
    onChange = function() Fonts:Apply() end,
})
Engine:RegisterSetting({
    key = "trackerFontSize", section = "display", default = 1,
    label = "Tracker text size",
    tooltip = "How big the tracker's text is. Click to try the next size.",
    choices = Fonts.SIZES,
    onChange = function() Fonts:Apply() end,
})
