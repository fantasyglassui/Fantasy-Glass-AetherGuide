-- AetherGuide/GlassThemes.lua
-- More glass themes (roadmap #42). Each theme tints the glass behind the
-- tracker and sets its edge color and opacity in one go. /ag theme lists
-- them; /ag theme <name> picks one; /ag theme next steps through them.
-- Your own slider and color choices in /ag config still work on top.
-- With Fantasy Glass UI matching on, its theme sets the edge color.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Themes = {}
Engine.GlassThemes = Themes

-- bg: the glass tint; edge: border color and alpha; alpha: glass opacity.
Themes.list = {
    -- The default look from 3.2: dark glass with a gold edge, like the game's own windows.
    { key = "goldtrim",  name = "Gold trim",  bg = { 0.04, 0.035, 0.03 }, edge = { 0.66, 0.52, 0.17, 1.00 }, alpha = 0.88 },
    { key = "aether",    name = "Aether",     bg = { 0.04, 0.06, 0.11 }, edge = { 0.45, 0.82, 1.00, 0.60 }, alpha = 0.66 },
    { key = "dusk",      name = "Dusk",       bg = { 0.09, 0.06, 0.13 }, edge = { 0.78, 0.56, 1.00, 0.62 }, alpha = 0.68 },
    { key = "moonwell",  name = "Moonwell",   bg = { 0.03, 0.08, 0.10 }, edge = { 0.42, 0.95, 0.90, 0.60 }, alpha = 0.64 },
    { key = "ember",     name = "Ember",      bg = { 0.11, 0.05, 0.03 }, edge = { 1.00, 0.55, 0.25, 0.65 }, alpha = 0.70 },
    { key = "verdant",   name = "Verdant",    bg = { 0.03, 0.09, 0.05 }, edge = { 0.48, 0.90, 0.48, 0.60 }, alpha = 0.66 },
    { key = "sunwell",   name = "Sunwell",    bg = { 0.10, 0.08, 0.03 }, edge = { 1.00, 0.84, 0.42, 0.66 }, alpha = 0.68 },
    { key = "bloodmoon", name = "Blood Moon", bg = { 0.08, 0.02, 0.03 }, edge = { 0.95, 0.26, 0.30, 0.66 }, alpha = 0.72 },
    { key = "frostfall", name = "Frostfall",  bg = { 0.07, 0.10, 0.13 }, edge = { 0.86, 0.95, 1.00, 0.58 }, alpha = 0.60 },
    { key = "fel",       name = "Fel",        bg = { 0.04, 0.08, 0.02 }, edge = { 0.64, 0.98, 0.28, 0.64 }, alpha = 0.70 },
    { key = "tidal",     name = "Tidal",      bg = { 0.02, 0.07, 0.12 }, edge = { 0.24, 0.66, 0.95, 0.62 }, alpha = 0.66 },
    { key = "rosepetal", name = "Rose Petal", bg = { 0.11, 0.05, 0.08 }, edge = { 1.00, 0.56, 0.70, 0.60 }, alpha = 0.64 },
    { key = "slate",     name = "Slate",      bg = { 0.06, 0.06, 0.07 }, edge = { 0.70, 0.74, 0.80, 0.55 }, alpha = 0.62 },
    { key = "obsidian",  name = "Obsidian",   bg = { 0.01, 0.01, 0.02 }, edge = { 0.55, 0.50, 0.70, 0.70 }, alpha = 0.82 },
    { key = "clear",     name = "Clear Pane", bg = { 0.05, 0.07, 0.10 }, edge = { 0.80, 0.88, 1.00, 0.40 }, alpha = 0.38 },
}

local function Norm(s) return ((s or ""):lower():gsub("[^%w]", "")) end

function Themes:Find(text)
    local want = Norm(text)
    if want == "" then return nil end
    for _, t in ipairs(self.list) do
        if t.key == want or Norm(t.name) == want then return t end
    end
    for _, t in ipairs(self.list) do -- start of a name is enough
        if Norm(t.name):sub(1, #want) == want then return t end
    end
end

function Themes:Current()
    local g = AetherGuideDB and AetherGuideDB.glass
    return g and g.themeKey and self:Find(g.themeKey) or nil
end

function Themes:Next()
    local cur = self:Current()
    for i, t in ipairs(self.list) do
        if cur and t.key == cur.key then return self.list[i % #self.list + 1] end
    end
    return self.list[1]
end

function Themes:Apply(t)
    if not (t and AetherGuideDB) then return false end
    AetherGuideDB.glass = AetherGuideDB.glass or {}
    local g = AetherGuideDB.glass
    g.bgColor = { t.bg[1], t.bg[2], t.bg[3] }
    g.themeKey = t.key
    g.profileName = nil
    if Engine.SyncExternalGlassTheme then
        Engine:SyncExternalGlassTheme({ bgAlpha = t.alpha, borderColor = { t.edge[1], t.edge[2], t.edge[3], t.edge[4] } })
    else
        g.bgAlpha, g.borderColor = t.alpha, { t.edge[1], t.edge[2], t.edge[3], t.edge[4] }
    end
    -- Fantasy Glass UI matching keeps its own edge color on top.
    if Engine.MatchFantasyGlassTheme then pcall(Engine.MatchFantasyGlassTheme) end
    return true
end

-- Back to the default AetherGuide look (the first theme, Gold trim).
function Themes:Reset()
    if not AetherGuideDB then return end
    self:Apply(self.list[1])
end

local function Say(msg) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg) end

local function Swatch(t)
    return ("|cff%02x%02x%02x%s|r"):format(math.floor(t.edge[1] * 255), math.floor(t.edge[2] * 255), math.floor(t.edge[3] * 255), L[t.name])
end

Engine:RegisterSlash("theme", function(rest)
    rest = (rest or ""):match("^%s*(.-)%s*$")
    if rest == "" then
        local names, cur = {}, Themes:Current()
        for _, t in ipairs(Themes.list) do
            names[#names + 1] = (cur and cur.key == t.key) and ("[" .. Swatch(t) .. "]") or Swatch(t)
        end
        Say(L["glass themes: "] .. table.concat(names, ", "))
        Say(L["/ag theme <name> to pick one, /ag theme next to step through, /ag theme reset for the default."])
        if Engine.FantasyGlassLook and Engine.FantasyGlassLook.API() then Say(L["/ag theme sync matches your Fantasy Glass UI look again."]) end
        return
    end
    local t
    if rest:lower() == "next" then t = Themes:Next()
    elseif rest:lower() == "reset" then Themes:Reset(); Say(L["back to the default glass."]); return
    elseif rest:lower() == "sync" and Engine.FantasyGlassLook then Engine.FantasyGlassLook:SyncCommand(); return
    else t = Themes:Find(rest) end
    if not t then Say((L["no glass theme called \"%s\". Type /ag theme to see them all."]):format(rest)); return end
    -- Picking a theme by hand stops matching Fantasy Glass UI (FantasyGlassLook.lua).
    local Look = Engine.FantasyGlassLook
    if Look and Look:Active() then
        Engine:SetSetting("matchFantasyGlass", false)
        Say(L["stopped matching Fantasy Glass UI. /ag theme sync brings its look back."])
    end
    Themes:Apply(t)
    Say((L["glass theme: %s."]):format(Swatch(t)))
end, "pick a glass theme for the tracker; /ag theme lists them")
