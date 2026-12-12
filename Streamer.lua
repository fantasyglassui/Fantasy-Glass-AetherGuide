-- AetherGuide/Streamer.lua
-- Streamer mode (roadmap 4.0): big, clean text for a stream or a recording.
-- With it on, the tracker's text is larger and outlined so it reads at any
-- video size, the tracker gets a solid background so the game behind it
-- doesn't show through, and AetherGuide stays out of chat (answers to /ag
-- commands still show). Turning it off puts everything back.
-- /ag streamer switches it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Streamer = {}
Engine.Streamer = Streamer

Streamer.TEXT_SCALE = 1.3
Streamer.BACKGROUND_ALPHA = 0.95

function Streamer:On() return Engine:GetSetting("streamerMode") == true end
function Streamer:Quiet() return true end
function Streamer:TextScale() return self:On() and self.TEXT_SCALE or 1 end

-- The tracker's background colour in streamer mode: the theme's own colour,
-- made solid. Pure.
function Streamer.Background(cfg)
    local c = type(cfg) == "table" and type(cfg.bgColor) == "table" and cfg.bgColor or { 0.04, 0.035, 0.03 }
    return c[1] or 0, c[2] or 0, c[3] or 0, Streamer.BACKGROUND_ALPHA
end

local shown = false
-- fromTheme: the theme was just applied, so only add our look on top.
function Streamer:Apply(fromTheme)
    local p = Engine.trackerParts
    if self:On() then
        local r, g, b, a = self.Background(Engine.GetGlassConfig and Engine.GetGlassConfig())
        for _, f in ipairs({ p and p.frame, Engine.TrackerPill, p and p.drawer }) do
            if f and f.SetBackdropColor then f:SetBackdropColor(r, g, b, a) end
        end
        shown = true
    elseif shown and not fromTheme then
        shown = false
        -- Put the normal glass theme back.
        if Engine.SyncExternalGlassTheme then Engine:SyncExternalGlassTheme({}) end
    end
    if not fromTheme and Engine.Access then Engine.Access:Apply() end
end

Engine:RegisterSetting({
    key = "streamerMode", section = "display", default = false,
    label = "Streamer mode",
    tooltip = "Big outlined text on a solid tracker, and no AetherGuide chat messages. Made for streams and videos.",
    onChange = function() Streamer:Apply() end,
})

Engine:RegisterCallback("ENGINE_READY", function() if Streamer:On() then Streamer:Apply() end end)
Engine:RegisterCallback("GLASS_THEME_APPLIED", function() if Streamer:On() then Streamer:Apply(true) end end)

Engine:RegisterSlash("streamer", function()
    Engine:SetSetting("streamerMode", not Streamer:On())
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (Streamer:On()
        and L["streamer mode is on: big text, solid tracker, no chat messages. /ag streamer turns it off."]
        or L["streamer mode is off."]))
end, L["big clean text for streams and videos (on or off)"])
