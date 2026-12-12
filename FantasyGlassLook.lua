-- AetherGuide/FantasyGlassLook.lua
-- 5.0 #110: a deeper Fantasy Glass UI look. When Fantasy Glass UI is loaded and
-- "Match Fantasy Glass UI" is on, AetherGuide takes its glass colour, edge colour,
-- opacity and fonts, so the tracker, arrow window, dashboard and side panels look
-- like part of it. Everything is read through its public table
-- (FantasyGlassUI_API), each call wrapped in pcall; nothing here errors when it
-- is missing. Without it AetherGuide keeps its own Gold trim look.
--
-- Re-applied when Fantasy Glass UI changes its theme (FantasyGlass.lua hands its
-- OnThemeChanged here), when AetherGuide's own glass is re-drawn
-- (GLASS_THEME_APPLIED) and when the setting changes (SETTING_CHANGED).
-- /ag theme sync matches it again by hand.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local Look = {}
E.FantasyGlassLook = Look

-- Folder names Fantasy Glass UI is installed under.
Look.FOLDERS = { "FantasyGlassUI", "FantasyGlass" }

-- AetherGuide's own look (Gold trim, the first glass theme). Used for anything
-- Fantasy Glass UI doesn't give.
Look.DEFAULT = {
    bg = { 0.04, 0.035, 0.03 },
    edge = { 0.66, 0.52, 0.17, 1.00 },
    alpha = 0.88,
    title = "Fonts\\MORPHEUS.TTF",
}

-- Fantasy Glass UI's styles: glass is see-through, the others are solid panels.
Look.STYLE_ALPHA = { GLASS = 0.78, FANTASY = 0.95, CELESTIAL = 0.92 }
Look.STYLE_EDGE_ALPHA = { GLASS = 0.70, FANTASY = 1.00, CELESTIAL = 0.85 }
-- The opacity slider in /ag config goes from 20% to 95%.
Look.MIN_ALPHA, Look.MAX_ALPHA = 0.20, 0.95

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------
local function Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end
Look.Clamp = Clamp

local function Num(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

-- { r, g, b } from three numbers or a table, each kept within 0..1; nil if it isn't a colour.
function Look.Color(r, g, b)
    if type(r) == "table" then r, g, b = r[1], r[2], r[3] end
    if not (Num(r) and Num(g) and Num(b)) then return nil end
    return { Clamp(r, 0, 1), Clamp(g, 0, 1), Clamp(b, 0, 1) }
end

-- An opacity as 0..1 (Fantasy Glass UI keeps percentages), within the slider's range.
function Look.Opacity(v)
    if not Num(v) then return nil end
    if v > 1 then v = v / 100 end
    return Clamp(v, Look.MIN_ALPHA, Look.MAX_ALPHA)
end

-- A font file path the game can be asked for; nil otherwise.
function Look.Font(path)
    if type(path) ~= "string" then return nil end
    path = path:match("^%s*(.-)%s*$")
    if path == "" or #path > 260 then return nil end
    if not path:lower():match("%.[ot]tf$") then return nil end
    return path
end

-- What Fantasy Glass UI says (raw values) -> AetherGuide's look.
-- read = { border = {r,g,b}, accent = {r,g,b}, bg = {r,g,b}, text = {r,g,b},
--          style = "GLASS"|"FANTASY"|"CELESTIAL", opacity = 0..1 or 0..100,
--          body = font path, title = font path }
-- Anything missing or broken falls back to Gold trim.
function Look.Map(read)
    read = type(read) == "table" and read or {}
    local D = Look.DEFAULT
    local style = type(read.style) == "string" and read.style:upper() or nil
    if style and not Look.STYLE_ALPHA[style] then style = nil end
    local edge = Look.Color(read.border) or Look.Color(read.accent)
    local edgeAlpha = style and Look.STYLE_EDGE_ALPHA[style] or 0.70
    local bg = Look.Color(read.bg)
    return {
        bg = bg or { D.bg[1], D.bg[2], D.bg[3] },
        edge = edge and { edge[1], edge[2], edge[3], edgeAlpha } or { D.edge[1], D.edge[2], D.edge[3], D.edge[4] },
        alpha = Look.Opacity(read.opacity) or (style and Look.STYLE_ALPHA[style]) or D.alpha,
        title = Look.Font(read.title),
        body = Look.Font(read.body),
        text = Look.Color(read.text),
        style = style,
        matched = (edge or bg) and true or false,
    }
end

-- Two colours the same, near enough (alpha only if both have one).
function Look.SameColor(a, b, eps)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    eps = eps or 0.002
    for i = 1, 3 do
        if not (Num(a[i]) and Num(b[i])) or math.abs(a[i] - b[i]) > eps then return false end
    end
    if Num(a[4]) and Num(b[4]) and math.abs(a[4] - b[4]) > eps then return false end
    return true
end

-- A short key for a look, to tell when Fantasy Glass UI changed.
function Look.Key(look)
    if type(look) ~= "table" then return "" end
    local function c(t) return t and ("%.3f,%.3f,%.3f"):format(t[1], t[2], t[3]) or "-" end
    return table.concat({ c(look.bg), c(look.edge), ("%.2f"):format(look.alpha or 0),
        look.title or "-", look.body or "-", look.style or "-" }, "|")
end

-- "rrggbb" for a colour.
function Look.Hex(c)
    c = Look.Color(c)
    if not c then return nil end
    return ("%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

---------------------------------------------------------------------------
-- Reading Fantasy Glass UI
---------------------------------------------------------------------------
-- Its public table, if it's there and new enough.
function Look.API()
    local ok, fg = pcall(function() return _G.FantasyGlassUI_API end)
    if ok and type(fg) == "table" and (tonumber(rawget(fg, "version")) or 0) >= 1 then return fg end
    return nil
end

-- Is Fantasy Glass UI loaded? Its add-on folder, or its public table.
function Look.Installed()
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if type(isLoaded) == "function" then
        for _, folder in ipairs(Look.FOLDERS) do
            local ok, loaded = pcall(isLoaded, folder)
            if ok and loaded then return true end
        end
    end
    return Look.API() ~= nil
end

local function Call(fg, name, ...)
    local fn = fg and rawget(fg, name)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

-- Fantasy Glass UI's current look, raw (each piece nil if it couldn't be read).
function Look.Read()
    local fg = Look.API()
    if not fg then return nil end
    local read = {}
    for _, role in ipairs({ "border", "accent", "bg", "text" }) do
        local ok, r, g, b = Call(fg, "GetColor", role)
        if ok then read[role] = Look.Color(r, g, b) end
    end
    local ok, style = Call(fg, "GetStyle")
    if ok and type(style) == "string" then read.style = style end
    local okF, body, title = Call(fg, "GetFonts")
    if okF then read.body, read.title = body, title end
    -- Not in API version 1; used if a later version adds it.
    local okO, opacity = Call(fg, "GetOpacity")
    if okO then read.opacity = opacity end
    return read
end

---------------------------------------------------------------------------
-- Applying it
---------------------------------------------------------------------------
function Look.On()
    return not (AetherGuideDB and AetherGuideDB.matchFantasyGlass == false)
end

-- Matching right now: the setting is on and Fantasy Glass UI is there.
function Look:Active()
    return Look.On() and Look.API() ~= nil and self.current ~= nil
end

-- Fonts for Theme.lua (titles) and Fonts.lua (the tracker's "Standard" font).
function Look:TitleFont()
    return self:Active() and self.current.title or nil
end
function Look:BodyFont()
    return self:Active() and self.current.body or nil
end

local applying = false

-- Put Fantasy Glass UI's look on AetherGuide's frames. force: even if nothing
-- seems to have changed (start-up, /ag theme sync). Returns true if it did.
function Look:Apply(force)
    if applying or not AetherGuideDB then return false end
    if not Look.On() or not Look.API() then self.current = nil; return false end
    local read = Look.Read()
    local look = Look.Map(read)
    if not look.matched then return false end
    local key = Look.Key(look)
    AetherGuideDB.glass = AetherGuideDB.glass or {}
    local g = AetherGuideDB.glass
    local changed = key ~= self.lastKey
    local drifted = not Look.SameColor(g.bgColor, look.bg) or not Look.SameColor(g.borderColor, look.edge)
    self.current = look
    if not (force or changed or drifted) then return false end
    applying = true
    g.bgColor = { look.bg[1], look.bg[2], look.bg[3] }
    g.themeKey = "fgui"
    g.profileName = nil
    local opts = { borderColor = { look.edge[1], look.edge[2], look.edge[3], look.edge[4] } }
    -- Opacity only when Fantasy Glass UI's changed, so the slider in /ag config still works.
    if force or changed then opts.bgAlpha = look.alpha end
    self.lastKey = key
    local ok, err = true, nil
    if E.SyncExternalGlassTheme then ok, err = pcall(E.SyncExternalGlassTheme, E, opts) end
    applying = false
    if not ok and E.ReportError then E:ReportError("Fantasy Glass UI look", err) end
    return ok
end

-- Fantasy Glass UI went away (or matching was switched off): nothing of it stays.
function Look:Forget()
    self.current, self.lastKey = nil, nil
end

-- A look saved while Fantasy Glass UI was installed, now that it isn't: back to Gold trim.
function Look:Standalone()
    local g = AetherGuideDB and AetherGuideDB.glass
    if Look.API() or not (g and g.themeKey == "fgui") then return false end
    self:Forget()
    local T = E.GlassThemes
    if T and T.list and T.list[1] then T:Apply(T.list[1]) end
    return true
end

local function Say(msg) AetherGuide.Out(E:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg) end

-- /ag theme sync
function Look:SyncCommand()
    if not Look.API() then
        Say(L["Fantasy Glass UI isn't loaded, so there's no theme to match."])
        return false
    end
    if not Look.On() then E:SetSetting("matchFantasyGlass", true) end
    self:Apply(true)
    Say(L["matching your Fantasy Glass UI theme."])
    return true
end

E:RegisterCallback("ENGINE_READY", function()
    if Look.API() then
        Look:Apply(true)
        -- Fantasy Glass UI may set its theme a moment after us.
        if C_Timer and C_Timer.After then C_Timer.After(1, function() Look:Apply() end) end
    else
        Look:Standalone()
    end
end)

E:RegisterCallback("GLASS_THEME_APPLIED", function()
    if not applying and Look.On() and Look.API() then Look:Apply() end
end)

E:RegisterCallback("SETTING_CHANGED", function(key, value)
    if key ~= "matchFantasyGlass" then return end
    if value == false then Look:Forget() else Look:Apply(true) end
end)
