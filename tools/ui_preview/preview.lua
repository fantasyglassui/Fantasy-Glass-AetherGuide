-- tools/ui_preview/preview.lua
-- Offline preview of the Modern Glass dashboard and tracker (a dev tool,
-- not shipped: tools/ is in .pkgmeta's ignore list).
--
-- Loads the whole add-on against the tests' stand-in WoW API
-- (tests/uistub.lua), gives the stand-in frames the few things a picture
-- needs (textures, texcoords, fonts, colours, scroll children, scale,
-- measured text), sets up a realistic state from the real Elwynn starter
-- guide, opens each page and writes every visible region as JSON:
-- absolute rect (screen pixels, y down), layer, colour and alpha, texture
-- path and texcoords, text (wrapped into lines), font size, justification
-- and the clip rect. tools/ui_preview/render.py draws the JSON to PNG.
--
--   lua5.1 tools/ui_preview/preview.lua OUTDIR [WIDTHxHEIGHT ...]
--
-- Run from the repo root. Default sizes: 1280x720 and 1920x1080 (UIParent
-- in UI units, one unit = one pixel). Text is measured with the widths in
-- tools/ui_preview/metrics.lua (render.py metrics writes it), so wrapping
-- here and drawing there agree.
local OUT = arg and arg[1] or "/tmp/glass_preview/dump"
local SIZES = {}
for i = 2, #(arg or {}) do
    local w, h = arg[i]:match("^(%d+)x(%d+)$")
    if w then SIZES[#SIZES + 1] = { tonumber(w), tonumber(h) } end
end
if #SIZES == 0 then SIZES = { { 1280, 720 }, { 1920, 1080 } } end

dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
-- AG_LOCALE=deDE (10.0, 10-705): the client's language, as the game gives it,
-- so the TOC's language file for it loads and every text is in it.
local LOCALE = os.getenv("AG_LOCALE")
if LOCALE and LOCALE ~= "" then GetLocale = function() return LOCALE end end

---------------------------------------------------------------------------
-- Text measuring (shared with render.py through metrics.lua)
---------------------------------------------------------------------------
local okMetrics, M = pcall(dofile, "tools/ui_preview/metrics.lua")
if not okMetrics or type(M) ~= "table" then M = { fonts = {}, lineHeight = 1.15 } end
local LINE = M.lineHeight or 1.15
local FALLBACK = { widths = {}, default = 55 }
-- The measured font a font path stands for (render.py font_key).
local function FontKey(path)
    path = tostring(path or "")
    if path:find("Inter%-SemiBold") then return "Inter-SemiBold" end
    if path:find("Inter%-Regular") then return "Inter-Regular" end
    return "game"
end

local function Codepoints(s)
    local out = {}
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local c = ch:byte(1)
        local cp
        if c < 128 then cp = c
        elseif c < 224 then cp = (c - 192) * 64 + (ch:byte(2) - 128)
        elseif c < 240 then cp = ((c - 224) * 64 + (ch:byte(2) - 128)) * 64 + (ch:byte(3) - 128)
        else cp = (((c - 240) * 64 + (ch:byte(2) - 128)) * 64 + (ch:byte(3) - 128)) * 64 + (ch:byte(4) - 128) end
        out[#out + 1] = { ch, cp }
    end
    return out
end
local function Width(s, size, key)
    local F = M.fonts[key or "game"] or M.fonts.game or FALLBACK
    local w = 0
    for _, c in ipairs(Codepoints(s)) do w = w + (F.widths[c[2]] or F.default) end
    return w * size / 100
end
-- Game markup: colour codes become the colour of the text, textures and
-- hyperlinks their plain words.
local function Plain(s)
    s = tostring(s or "")
    local color = s:match("^|c(%x%x%x%x%x%x%x%x)")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("||", "|")
    return s, color
end
-- Word wrap at a width (UI units); a word longer than the line is cut.
local function Wrap(text, width, size, wrap, key)
    local lines = {}
    for para in (text .. "\n"):gmatch("(.-)\n") do
        if not wrap or not width or width <= 0 then
            lines[#lines + 1] = para
        else
            local line = ""
            for space, word in para:gmatch("(%s*)(%S+)") do
                local try = line == "" and word or (line .. space .. word)
                if Width(try, size, key) <= width + 0.5 or line == "" then
                    line = try
                else
                    lines[#lines + 1] = line
                    line = word
                end
            end
            lines[#lines + 1] = line
        end
    end
    return lines
end
local function Ellipsis(s, width, size, key)
    if Width(s, size, key) <= width + 0.5 then return s, false end
    local cps = Codepoints(s)
    local out = ""
    for _, c in ipairs(cps) do
        if Width(out .. c[1] .. "...", size, key) > width then break end
        out = out .. c[1]
    end
    return out .. "...", true
end

---------------------------------------------------------------------------
-- Layout: anchors to absolute rects (screen pixels, y down)
---------------------------------------------------------------------------
local Rect
local function EffScale(r)
    local s = 1
    local f = r
    while f do
        if f.kind ~= "Texture" and f.kind ~= "FontString" then s = s * (f.scale or 1) end
        f = f.parent
    end
    return s
end
local function FontSize(r) return r.fontSize or 12 end
local function Lines(r, widthUnits)
    local text = Plain(r.text or "")
    if text == "" then return {} end
    local wrap = r.wordWrap ~= false
    local lines = Wrap(text, widthUnits, FontSize(r), wrap, FontKey(r.fontPath))
    if r.maxLines and r.maxLines > 0 and #lines > r.maxLines then
        for i = #lines, r.maxLines + 1, -1 do lines[i] = nil end
        lines[#lines] = lines[#lines] .. "..."
    end
    return lines
end
local function TextWidth(r)
    local w = 0
    for _, l in ipairs(Lines(r, nil)) do w = math.max(w, Width(l, FontSize(r), FontKey(r.fontPath))) end
    return w
end

local function Parse(r, p)
    if p[1] == "ALL" then return "ALL", p[2] or r.parent end
    local point, a, b, c, d = p[1], p[2], p[3], p[4], p[5]
    if type(a) == "table" or type(a) == "string" then
        if type(a) == "string" then a = _G[a] end
        if type(b) == "string" then return point, a, b, c or 0, d or 0 end
        return point, a, point, b or 0, c or 0
    end
    return point, r.parent, point, a or 0, b or 0
end
local function At(rect, point)
    local x = point:find("LEFT") and rect.l or point:find("RIGHT") and rect.r or (rect.l + rect.r) / 2
    local y = point:find("TOP") and rect.t or point:find("BOTTOM") and rect.b or (rect.t + rect.b) / 2
    return x, y
end

local resolving = {}
function Rect(r)
    if not r then return nil end
    if r == UIParent then
        local s = r.scale or 1
        return { l = 0, t = 0, r = r.w * s, b = r.h * s }
    end
    if resolving[r] then return nil end
    resolving[r] = true
    local es = EffScale(r)
    local L, R, T, B, CX, CY
    local rect
    if #r.points == 0 and r.scrollParent then
        local v = Rect(r.scrollParent)
        if v then
            local top = v.t - (r.scrollParent.vscroll or 0) * es
            rect = { l = v.l, t = top, r = v.l + (r.w or 0) * es, b = top + (r.h or 0) * es }
        end
        resolving[r] = nil
        return rect
    end
    for _, p in ipairs(r.points) do
        local point, rel, relPoint, x, y = Parse(r, p)
        if point == "ALL" then
            local rr = Rect(rel)
            if rr then L, R, T, B = rr.l, rr.r, rr.t, rr.b end
        else
            local rr = Rect(rel)
            if rr then
                local ax, ay = At(rr, relPoint)
                ax, ay = ax + x * es, ay - y * es
                if point:find("LEFT") then L = ax elseif point:find("RIGHT") then R = ax else CX = ax end
                if point:find("TOP") then T = ay elseif point:find("BOTTOM") then B = ay else CY = ay end
            end
        end
    end
    local text = r.kind == "FontString"
    local w = (r.w or 0) * es
    if L and R then w = R - L
    elseif w <= 0 and text then w = TextWidth(r) * es end
    if not L then L = R and R - w or CX and CX - w / 2 end
    if L and not R then R = L + w end
    local h = (r.h or 0) * es
    if T and B then h = B - T
    elseif h <= 0 and text then
        local n = #Lines(r, (R and L) and (R - L) / es or nil)
        h = n * FontSize(r) * LINE * es
    end
    if not T then T = B and B - h or CY and CY - h / 2 end
    if T and not B then B = T + h end
    resolving[r] = nil
    if not (L and R and T and B) then return nil end
    return { l = L, t = T, r = R, b = B }
end

---------------------------------------------------------------------------
-- The stand-in regions, taught to remember what a picture needs
---------------------------------------------------------------------------
local fontObjects = {}
local function FontObject(size) return { size = size, GetFont = function() return "Fonts\\FRIZQT__.TTF", size, "" end } end
local seq = 0
local Augment
local function NewChild(self, kind, layer, sub)
    local t = UI.newRegion(kind, self)
    table.insert(self.children, t)
    t.layer, t.sublevel = layer or (kind == "FontString" and "OVERLAY" or "ARTWORK"), sub or 0
    Augment(t)
    return t
end
function Augment(r)
    seq = seq + 1
    r.seq = seq
    r.alpha = 1
    r.SetTexture = function(self, path) self.tex = path; self.color = nil; self.coords = nil end
    r.SetAtlas = function(self, atlas) self.tex = "atlas:" .. tostring(atlas); self.color = nil end
    r.GetTexture = function(self) return self.tex end
    r.SetColorTexture = function(self, a, b, c, d) self.color = { a, b, c, d or 1 }; self.tex = nil end
    r.SetTexCoord = function(self, ...) self.coords = { ... } end
    r.SetVertexColor = function(self, a, b, c, d) self.vertex = { a, b, c, d or 1 } end
    r.SetGradient = function() end
    r.SetAlpha = function(self, a) self.alpha = a end
    r.GetAlpha = function(self) return self.alpha or 1 end
    r.SetDrawLayer = function(self, layer, sub) self.layer, self.sublevel = layer, sub or 0 end
    r.SetFont = function(self, path, size, flags) self.fontPath, self.fontSize, self.fontFlags = path, size, flags; return true end
    r.GetFont = function(self) return self.fontPath or "Fonts\\FRIZQT__.TTF", self.fontSize or 12, self.fontFlags or "" end
    r.SetFontObject = function(self, obj)
        if type(obj) == "table" and obj.size then self.fontSize = obj.size
        elseif obj == GameFontHighlightSmall or obj == GameFontNormalSmall then self.fontSize = 10
        else self.fontSize = 12 end
    end
    r.SetTextColor = function(self, a, b, c, d) self.textColor = { a, b, c, d or 1 } end
    r.GetTextColor = function(self) local c = self.textColor or { 1, .82, 0, 1 }; return c[1], c[2], c[3], c[4] end
    r.SetShadowColor = function() end
    r.SetShadowOffset = function() end
    r.SetJustifyH = function(self, j) self.justifyH = j end
    r.SetJustifyV = function(self, j) self.justifyV = j end
    r.SetWordWrap = function(self, v) self.wordWrap = v and true or false end
    r.SetMaxLines = function(self, n) self.maxLines = n end
    r.SetFormattedText = function(self, fmt, ...) self.text = fmt:format(...) end
    r.SetScale = function(self, s) self.scale = s end
    r.GetScale = function(self) return self.scale or 1 end
    r.GetEffectiveScale = function(self) return EffScale(self) end
    r.SetParent = function(self, p)
        if self.parent and self.parent.children then
            for i, c in ipairs(self.parent.children) do if c == self then table.remove(self.parent.children, i); break end end
        end
        self.parent = p
        if p and p.children then table.insert(p.children, self) end
    end
    r.GetParent = function(self) return self.parent end
    r.SetScrollChild = function(self, c) self.scrollChild = c; c.scrollParent = self end
    r.GetScrollChild = function(self) return self.scrollChild end
    r.SetVerticalScroll = function(self, v) self.vscroll = v end
    r.GetVerticalScroll = function(self) return self.vscroll or 0 end
    r.GetVerticalScrollRange = function(self)
        local c = self.scrollChild
        local view = Rect(self)
        if not (c and view) then return 0 end
        return math.max(0, (c.h or 0) - (view.b - view.t) / EffScale(self))
    end
    r.SetStatusBarTexture = function(self, p) self.barTex = p end
    r.SetStatusBarColor = function(self, a, b, c, d) self.barColor = { a, b, c, d or 1 } end
    r.SetMinMaxValues = function(self, lo, hi) self.minV, self.maxV = lo, hi end
    r.GetMinMaxValues = function(self) return self.minV or 0, self.maxV or 1 end
    r.SetValue = function(self, v) self.value = v end
    r.GetValue = function(self) return self.value or 0 end
    r.SetFrameStrata = function(self, s) self.strata = s end
    r.GetFrameStrata = function(self) return self.strata or (self.parent and self.parent.GetFrameStrata and self.parent:GetFrameStrata()) or "MEDIUM" end
    r.SetFrameLevel = function(self, l) self.level = l; self.explicitLevel = true end
    r.SetEnabled = function(self, v) self.enabled = v and true or false end
    r.Enable = function(self) self.enabled = true end
    r.Disable = function(self) self.enabled = false end
    r.IsEnabled = function(self) return self.enabled ~= false end
    r.SetTextInsets = function(self, a, b, c, d) self.insets = { a, b, c, d } end
    r.CreateTexture = function(self, _, layer, _, sub) return NewChild(self, "Texture", layer, sub) end
    r.CreateFontString = function(self, _, layer, template)
        local t = NewChild(self, "FontString", layer)
        t.fontSize = template and template:find("Small") and 10 or template and template:find("Large") and 16 or 12
        -- The game's templates: "Normal" text is gold, the rest white.
        t.textColor = template and template:find("Normal") and { 1, .82, 0, 1 } or { 1, 1, 1, 1 }
        return t
    end
    r.CreateLine = function(self, _, layer) local t = NewChild(self, "Line", layer); return t end
    -- Mask textures: placed like any region, never drawn themselves; a
    -- texture keeps the masks it was given (render.py cuts it by them).
    r.CreateMaskTexture = function(self)
        local m = UI.newRegion("MaskTexture", self)
        Augment(m)
        m.SetTexture = function(mask, path, wrapH, wrapV) mask.tex = path; mask.wrap = { wrapH, wrapV } end
        return m
    end
    r.AddMaskTexture = function(self, m)
        self.masks = self.masks or {}
        if #self.masks >= 3 then error("Texture:AddMaskTexture(): Texture already has the maximum number of mask textures (3)") end
        self.masks[#self.masks + 1] = m
    end
    r.RemoveMaskTexture = function(self, m)
        for i, x in ipairs(self.masks or {}) do if x == m then table.remove(self.masks, i); break end end
    end
    r.SetStartPoint = function(self, p, rel, x, y) self.lineStart = { p, rel, x, y } end
    r.SetEndPoint = function(self, p, rel, x, y) self.lineEnd = { p, rel, x, y } end
    r.SetThickness = function(self, t) self.thickness = t end
    -- Sizes and edges from the anchors, as the game works them out.
    r.GetWidth = function(self)
        if (self.w or 0) > 0 and #self.points <= 1 then return self.w end
        local rr = Rect(self)
        if rr then return (rr.r - rr.l) / EffScale(self) end
        return self.w or 0
    end
    r.GetHeight = function(self)
        if (self.h or 0) > 0 and #self.points <= 1 then return self.h end
        local rr = Rect(self)
        if rr then return (rr.b - rr.t) / EffScale(self) end
        return self.h or 0
    end
    r.GetSize = function(self) return self:GetWidth(), self:GetHeight() end
    -- The game's edges count up from the bottom of the screen, in the region's own units.
    local function Edge(self, which)
        local rr = Rect(self)
        if not rr then return nil end
        local H = UIParent.h * (UIParent.scale or 1)
        local es = EffScale(self)
        if which == "l" then return rr.l / es elseif which == "r" then return rr.r / es
        elseif which == "t" then return (H - rr.t) / es else return (H - rr.b) / es end
    end
    r.GetLeft = function(self) return Edge(self, "l") end
    r.GetRight = function(self) return Edge(self, "r") end
    r.GetTop = function(self) return Edge(self, "t") end
    r.GetBottom = function(self) return Edge(self, "b") end
    r.GetCenter = function(self)
        local l, rr, t, b = Edge(self, "l"), Edge(self, "r"), Edge(self, "t"), Edge(self, "b")
        if l and rr then return (l + rr) / 2, (t + b) / 2 end
    end
    r.GetStringWidth = function(self) return TextWidth(self) end
    r.GetUnboundedStringWidth = r.GetStringWidth
    r.GetStringHeight = function(self)
        local w = (self.w or 0) > 0 and self.w or nil
        if not w then local rr = Rect(self); w = rr and (rr.r - rr.l) / EffScale(self) or nil end
        local n = #Lines(self, w)
        return n * FontSize(self) * LINE
    end
    r.GetNumLines = function(self)
        local w = self:GetWidth()
        return #Lines(self, w > 0 and w or nil)
    end
    r.IsTruncated = function(self)
        local rr = Rect(self)
        if not rr then return false end
        local es = EffScale(self)
        local lines = Lines(self, (rr.r - rr.l) / es)
        return #lines * FontSize(self) * LINE > (rr.b - rr.t) / es + 0.5
            or (self.wordWrap == false and TextWidth(self) > (rr.r - rr.l) / es + 0.5)
    end
    return r
end

local baseCreate = CreateFrame
CreateFrame = function(kind, name, parent, template)
    local f = baseCreate(kind, name, parent, template)
    Augment(f)
    f.frameKind = kind or "Frame"
    return f
end
for _, n in ipairs({ "UIParent", "Minimap", "WorldMapFrame", "GameTooltip" }) do Augment(_G[n]) end
GameFontNormal, GameFontHighlight = FontObject(12), FontObject(12)
GameFontNormalSmall, GameFontHighlightSmall, GameFontDisable = FontObject(10), FontObject(10), FontObject(12)
GameFontNormalLarge, GameFontHighlightLarge = FontObject(16), FontObject(16)
function GetScreenWidth() return UIParent.w end
function GetScreenHeight() return UIParent.h end
GetItemIcon = function() return nil end

---------------------------------------------------------------------------
-- The add-on, the real Elwynn starter guide, the real NPC and quest names
---------------------------------------------------------------------------
local E = UI.loadAddon(UI.tocFiles())
local function LoadData(file)
    local chunk = loadfile(file)
    if chunk then local ok, err = pcall(chunk, "data", {}); if not ok then UI.errors[#UI.errors + 1] = file .. ": " .. tostring(err) end end
end
LoadData("AetherGuide_QuestNames/QuestNames.lua")
LoadData("AetherGuide_NPC/Data.lua")
if not E:GetGuide("starter_alliance_elwynn_1_12") then LoadData("AetherGuide_Starter/Alliance_Elwynn.lua") end
-- The campaign's catalog (read only, never changed): AG_PACKS=<packs worktree>
-- lists its guides as installed, as a player with the campaign has them.
local packs = os.getenv("AG_PACKS")
if packs and packs ~= "" then
    -- Its route add-ons are installed (they load when a guide of theirs is picked).
    C_AddOns.GetAddOnInfo = function(name)
        if type(name) == "string" and name:match("^AetherGuide_Campaign") then return name, name, "", false, "DEMAND_LOADED" end
    end
    for line in io.lines(packs .. "/AetherGuide_Campaign.toc") do
        line = line:gsub("\r", "")
        if line ~= "" and not line:match("^#") and line:match("%.lua$") then LoadData(packs .. "/" .. line) end
    end
end
-- AG_PACKS_LOAD=1: the Alliance campaign chapters loaded too (as after Load
-- to preview), so their own shortTitle and description show.
if packs and packs ~= "" and os.getenv("AG_PACKS_LOAD") == "1" then
    LoadData(packs .. "/AetherGuide_Campaign_Campaign/Alliance_Campaign_12_60.lua")
end
function UnitFactionGroup() return "Alliance" end
function UnitLevel() return 8 end
function UnitClass() return "Warrior", "WARRIOR" end
function UnitRace() return "Human", "Human" end
C_QuestLog.GetTitleForQuestID = function() return nil end
AetherGuideDB = nil
UI.login()
local C = E.ConceptA

local GUIDE = "starter_alliance_elwynn_1_12"
local guide = E:GetGuide(GUIDE)
local function FindStep(g, action, questId)
    for i, s in ipairs(g and g.steps or {}) do if s.action == action and s.questId == questId then return i end end
    return 1
end
local stepIndex = FindStep(guide, "TURNIN", 87) -- Turn in Goldtooth to "Auntie" Bernice Stonefield
E:SelectGuide(GUIDE, stepIndex)

-- A remembered danger record for this step, as a player's own deaths would leave
-- (the tracker's tinted box): the same numbers as the owner's capture.
local DE, SD = E.DangerEvidence, E.StepDanger
if DE then DE.StepRecord = function() return { deaths = 5, close = 0, attempts = 5 } end end
if SD then SD.Rate = function() return "high", 9, { "5 deaths in 5 tries" } end end
local snapBase = C.TrackerSnapshot
C.TrackerSnapshot = function(self, ...)
    local snap = snapBase and snapBase(self, ...) or {}
    snap.primary = snap.primary ~= "" and snap.primary or nil
    snap.critical = { "|cffff6666Danger: high (5 deaths in 5 tries).|r", "|cffff6666Deadly: 5 of your characters died here (5 tries).|r" }
    snap.criticalProviders = { "stepDanger", "dangerEvidence" }
    return snap
end
-- AG_SCENE=<file>: a scene that stands in for a player's own saved play
-- (tools/ui_preview/timeplan_scene.lua); it gets AG_PREVIEW = { E, C, guide, step }.
local scene = os.getenv("AG_SCENE")
if scene and scene ~= "" then
    AG_PREVIEW = { E = E, C = C, guide = guide, step = stepIndex }
    dofile(scene)
end
-- AG_PREVIEW_SETUP=<lua file>: a scene of your own (another guide or step,
-- quest log, bags, a level, saved answers), run before the pages are drawn
-- with the engine (E), Concept A (C) and the stand-in (UI).
local setup = os.getenv("AG_PREVIEW_SETUP")
if setup and setup ~= "" then assert(loadfile(setup))(E, C, UI) end
UI.runTimers(3)

-- AG_PREVIEW_DUO=1: the group sync scene (DuoSync.lua). Two partners as
-- their messages would arrive: Tengenn on your step with 5 of 8 wolf meat
-- (you have all 8), Anna two steps behind. A preview scene, not data.
if os.getenv("AG_PREVIEW_DUO") and E.DuoSync then
    local DS = E.DuoSync
    DS.EXPIRE = math.huge -- the stand-in clock runs fast while pages draw
    local wolves = FindStep(guide, "COMPLETE", 33)
    E:SelectGuide(GUIDE, wolves)
    C_QuestLog.GetQuestObjectives = function(q)
        if q == 33 then return { { text = "Tough Wolf Meat: 8/8", type = "item", numFulfilled = 8, numRequired = 8, finished = true } } end
        return {}
    end
    local partyNames = { "Anna", "Tengenn" }
    function IsInGroup() return true end
    function GetNumSubgroupMembers() return #partyNames end
    local baseExists = UnitExists
    function UnitExists(unit) return tostring(unit):match("^party[12]$") ~= nil or baseExists(unit) end
    local baseName = UnitName
    function UnitName(unit)
        local i = tonumber(tostring(unit):match("^party(%d)$"))
        if i then return partyNames[i] end
        return baseName(unit)
    end
    local function Hear(name, idx, objs)
        DS:Heard(DS.Encode({ flag = "s", guideId = GUIDE, idx = idx, count = #guide.steps, family = "starter",
            questId = 33, objectives = objs, title = guide.title }), name, "PARTY")
    end
    Hear("Tengenn", wolves, { { 5, 8 } })
    Hear("Anna", wolves - 2, {})
    UI.runTimers(3)
end
-- AG_TEXT_SCALE=1.5: the text size setting (90% to 150%); AG_CONTRAST=1:
-- high contrast. Both as a player sets them.
local textScale = tonumber(os.getenv("AG_TEXT_SCALE") or "")
if textScale then E:SetSetting("accessTextScale", textScale) end
if os.getenv("AG_CONTRAST") == "1" then E:SetSetting("accessHighContrast", true) end
UI.runTimers(2)

---------------------------------------------------------------------------
-- The dump
---------------------------------------------------------------------------
local LAYERS = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }
local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local function Clip(a, b)
    if not a then return b end
    if not b then return a end
    return { l = math.max(a.l, b.l), t = math.max(a.t, b.t), r = math.min(a.r, b.r), b = math.min(a.b, b.b) }
end
local function Visible(r)
    while r do
        if not r.shown then return false end
        if r == UIParent then return true end
        r = r.parent
    end
    return false
end
local function AlphaOf(r)
    local a = 1
    while r do a = a * (r.alpha or 1); r = r.parent end
    return a
end

local function Dump(roots)
    local items = {}
    local function Add(item) items[#items + 1] = item end
    local function Walk(f, clip, level, strata)
        if not f.shown then return end
        strata = f.strata or strata
        level = f.explicitLevel and f.level or level
        local rect = Rect(f)
        if f.scrollChild then
            -- what a scroll frame shows is cut to it
        end
        local childClip = clip
        if f.scrollChild and rect then childClip = Clip(clip, rect) end
        local es = EffScale(f)
        -- The frame's own regions
        for _, c in ipairs(f.children) do
            if (c.kind == "Texture" or c.kind == "FontString") and c.shown and c.layer ~= "HIGHLIGHT" then
                local rr = Rect(c)
                if rr and rr.r > rr.l and rr.b > rr.t then
                    local item = { kind = c.kind, rect = { rr.l, rr.t, rr.r - rr.l, rr.b - rr.t },
                        strata = STRATA[strata] or 3, level = level, layer = LAYERS[c.layer] or 3, sub = c.sublevel or 0,
                        seq = c.seq, alpha = AlphaOf(c), clip = clip and { clip.l, clip.t, clip.r - clip.l, clip.b - clip.t } or nil }
                    if c.kind == "Texture" then
                        if c.color then item.color = c.color
                        elseif c.tex then item.texture = tostring(c.tex) end
                        item.coords = c.coords
                        item.vertex = c.vertex
                        for _, m in ipairs(c.masks or {}) do
                            local mr = Rect(m)
                            if mr and m.tex then
                                item.masks = item.masks or {}
                                item.masks[#item.masks + 1] = { rect = { mr.l, mr.t, mr.r - mr.l, mr.b - mr.t },
                                    texture = tostring(m.tex), wrap = m.wrap and m.wrap[1] or "CLAMP" }
                            end
                        end
                        if item.color or item.texture then Add(item) end
                    else
                        local text, code = Plain(c.text or "")
                        if text ~= "" then
                            local size = FontSize(c)
                            local widthUnits = (rr.r - rr.l) / es
                            local lines
                            if c.wordWrap == false then
                                local cut, was = Ellipsis((text:gsub("\n.*", "")), widthUnits, size, FontKey(c.fontPath))
                                lines = { cut }
                                if was then item.cut = true end
                            else
                                lines = Lines(c, widthUnits)
                                -- More lines than the text's own height holds (a fixed height):
                                -- the game draws them over what's below or cuts them.
                                local hUnits = (rr.b - rr.t) / es
                                if (c.h or 0) > 0 and #lines * size * LINE > hUnits + size * 0.5 then item.overflow = true end
                                for _, l in ipairs(lines) do if l:sub(-3) == "..." and not text:find("...", 1, true) then item.cut = true end end
                            end
                            item.lines = lines
                            item.size = size * es
                            item.lineHeight = size * LINE * es
                            item.justifyH = c.justifyH or "CENTER"
                            item.justifyV = c.justifyV or "MIDDLE"
                            item.flags = c.fontFlags
                            local tc = c.textColor or { 1, 1, 1, 1 }
                            if code then
                                tc = { tonumber(code:sub(3, 4), 16) / 255, tonumber(code:sub(5, 6), 16) / 255, tonumber(code:sub(7, 8), 16) / 255, tc[4] }
                            end
                            item.textColor = tc
                            item.font = c.fontPath
                            -- A button's words: the button's box, to check they fit in it.
                            if f.frameKind == "Button" and rect then item.box = { rect.l, rect.t, rect.r - rect.l, rect.b - rect.t } end
                            if c.wordWrap == false then item.single = true end
                            Add(item)
                        end
                    end
                end
            end
        end
        -- A status bar's fill
        if f.frameKind == "StatusBar" and rect then
            local lo, hi = f.minV or 0, f.maxV or 1
            local share = hi > lo and math.max(0, math.min(1, ((f.value or 0) - lo) / (hi - lo))) or 0
            if share > 0 then
                Add({ kind = "Texture", rect = { rect.l, rect.t, (rect.r - rect.l) * share, rect.b - rect.t },
                    strata = STRATA[strata] or 3, level = level, layer = 3, sub = 0, seq = f.seq, alpha = AlphaOf(f),
                    color = f.barColor or { 1, 1, 1, 1 }, clip = clip and { clip.l, clip.t, clip.r - clip.l, clip.b - clip.t } or nil })
            end
        end
        -- An edit box's text
        if f.frameKind == "EditBox" and rect and (f.text or "") ~= "" then
            local ins = f.insets or { 0, 0, 0, 0 }
            Add({ kind = "FontString", rect = { rect.l + ins[1] * es, rect.t, rect.r - rect.l - (ins[1] + ins[2]) * es, rect.b - rect.t },
                strata = STRATA[strata] or 3, level = level, layer = 4, sub = 0, seq = f.seq, alpha = AlphaOf(f),
                lines = { (Plain(f.text)) }, size = (f.fontSize or 12) * es, lineHeight = (f.fontSize or 12) * LINE * es,
                justifyH = "LEFT", justifyV = "MIDDLE", textColor = { 1, 1, 1, 1 },
                clip = clip and { clip.l, clip.t, clip.r - clip.l, clip.b - clip.t } or nil })
        end
        for _, c in ipairs(f.children) do
            if c.kind ~= "Texture" and c.kind ~= "FontString" and c.kind ~= "Line" and c ~= f.scrollChild then
                Walk(c, clip, level + 1, strata)
            end
        end
        if f.scrollChild then Walk(f.scrollChild, childClip, level + 1, strata) end
    end
    for _, root in ipairs(roots) do
        if root and Visible(root) then
            local p, s = root.parent, nil
            while p and not s do s = p.strata; p = p.parent end
            Walk(root, nil, root.level or 1, root.strata or s or "MEDIUM")
        end
    end
    table.sort(items, function(a, b)
        if a.strata ~= b.strata then return a.strata < b.strata end
        if a.level ~= b.level then return a.level < b.level end
        if a.layer ~= b.layer then return a.layer < b.layer end
        if a.sub ~= b.sub then return a.sub < b.sub end
        return a.seq < b.seq
    end)
    return items
end

local function Json(v, out)
    local t = type(v)
    if t == "table" then
        if #v > 0 or next(v) == nil then
            out[#out + 1] = "["
            for i, x in ipairs(v) do if i > 1 then out[#out + 1] = "," end; Json(x, out) end
            out[#out + 1] = "]"
        else
            out[#out + 1] = "{"
            local first = true
            local keys = {}
            for k in pairs(v) do keys[#keys + 1] = tostring(k) end
            table.sort(keys)
            for _, k in ipairs(keys) do
                if not first then out[#out + 1] = "," end
                first = false
                out[#out + 1] = ("%q:"):format(k)
                Json(v[k], out)
            end
            out[#out + 1] = "}"
        end
    elseif t == "string" then
        out[#out + 1] = '"' .. v:gsub('[%c"\\]', function(c)
            if c == "\n" then return "\\n" elseif c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
            return ("\\u%04x"):format(c:byte())
        end) .. '"'
    elseif t == "number" then
        out[#out + 1] = (v ~= v or v == math.huge or v == -math.huge) and "0" or ("%.3f"):format(v):gsub("%.?0+$", "")
        if out[#out] == "" or out[#out] == "-" then out[#out] = "0" end
    elseif t == "boolean" then out[#out + 1] = tostring(v)
    else out[#out + 1] = "null" end
end

-- The cards the last draw placed (x, y, width, height in the window), for
-- the checks that nothing overlaps.
local function Cards()
    local out = {}
    for _, c in ipairs(C.glassLayout and C.glassLayout.cards or {}) do
        out[#out + 1] = { x = c.x or 0, y = c.y or 0, w = c.width or 0, h = c.height or 0 }
    end
    return out
end

local function Write(name, screen, items, extra)
    local doc = { screen = screen, items = items, scene = name }
    for k, v in pairs(extra or {}) do doc[k] = v end
    local out = {}
    Json(doc, out)
    local f = assert(io.open(OUT .. "/" .. name .. ".json", "w"))
    f:write(table.concat(out))
    f:close()
    print(("  %s: %d regions"):format(name, #items))
end

os.execute("mkdir -p '" .. OUT .. "'")
local trackerFrame = C.glassTrackerButtons and C.glassTrackerButtons[1] and C.glassTrackerButtons[1].button.parent
local arrow = E.ArrowWindow and E.ArrowWindow.frame
for _, size in ipairs(SIZES) do
    UIParent.w, UIParent.h = size[1], size[2]
    local tag = ("%dx%d"):format(size[1], size[2])
    local screen = { size[1] * (UIParent.scale or 1), size[2] * (UIParent.scale or 1) }
    C:Hide()
    C:Show(); C:Fit()
    for _, page in ipairs({ { "today", "home" }, { "guides", "guides" }, { "tools", "tools" } }) do
        C:SetTab(page[2])
        UI.runTimers(1)
        C:Render()
        Write(page[1] .. "-" .. tag, screen, Dump({ C.frame }), { layout = { content = C.glassLayout and C.glassLayout.contentHeight, view = C.glassLayout and C.glassLayout.viewHeight, cards = Cards() } })
    end
    -- A page inside the window (with Back): the travel itinerary.
    C:OpenEmbedded("@travelitinerary")
    UI.runTimers(1)
    Write("travel-" .. tag, screen, Dump({ C.frame }), { layout = { content = C.glassLayout and C.glassLayout.contentHeight, view = C.glassLayout and C.glassLayout.viewHeight, cards = Cards() } })
    C:CloseEmbedded()
    C:Hide()
    -- The tracker where a player keeps it (the classic frame's saved place), the arrow above it.
    if C.ReflowTracker then C:ReflowTracker() end
    UI.runTimers(2)
    local roots = { trackerFrame }
    if arrow and arrow.shown then roots[#roots + 1] = arrow end
    Write("tracker-" .. tag, screen, Dump(roots), { focus = trackerFrame and Rect(trackerFrame) and
        { Rect(trackerFrame).l, Rect(trackerFrame).t, Rect(trackerFrame).r - Rect(trackerFrame).l, Rect(trackerFrame).b - Rect(trackerFrame).t } or nil })
    -- Its Settings menu, unlocked to move (the outline and the hint).
    if C.GlassTrackerMenu and C.SetTrackerLocked then
        C:SetTrackerLocked(false)
        C:ReflowTracker()
        UI.runTimers(2)
        C:GlassTrackerMenu(true)
        local menuRoots = { trackerFrame, C.glassMenu }
        if arrow and arrow.shown then menuRoots[#menuRoots + 1] = arrow end
        local r = Rect(trackerFrame)
        local mr = C.glassMenu and Rect(C.glassMenu)
        local focus = r and { r.l, r.t, r.r - r.l, r.b - r.t } or nil
        if focus and mr then
            local l, t = math.min(r.l, mr.l), math.min(r.t, mr.t)
            focus = { l, t, math.max(r.r, mr.r) - l, math.max(r.b, mr.b) - t }
        end
        Write("menu-" .. tag, screen, Dump(menuRoots), { focus = focus })
        C:GlassTrackerMenu(false)
        C:SetTrackerLocked(true)
        if AetherGuideDB then AetherGuideDB.locked = nil end
        C:ReflowTracker()
        UI.runTimers(2)
    end
end
-- With the campaign (AG_PACKS): the tracker on entering a zone with its
-- shopping list (ZoneShop.lua): the Westfall chapter at the first step of
-- its long Redridge Mountains stay. The quest data (QuestFacts) gives the
-- items, counts and vendors; the bind types below are what the game says
-- of those items (cooking trade goods anyone can trade); items not listed
-- stay unanswered, as the game's item cache before it loads them.
local REDRIDGE = "campaign_alliance_westfall_12_20"
if packs and packs ~= "" and not E:GetGuide(REDRIDGE) then
    LoadData(packs .. "/AetherGuide_Campaign_Campaign/Alliance_Campaign_12_60.lua")
end
if packs and packs ~= "" and E:GetGuide(REDRIDGE) then
    local MAPS = { [1429] = "Elwynn Forest", [1433] = "Redridge Mountains", [1436] = "Westfall",
        [1439] = "Darkshore", [1453] = "Stormwind City" }
    local mapInfo = C_Map.GetMapInfo
    C_Map.GetMapInfo = function(id)
        local info = mapInfo(id)
        if MAPS[id] and info then info.name = MAPS[id] end
        return info
    end
    local TRADE_GOODS = { [2296] = "Great Goretusk Snout", [1080] = "Tough Condor Meat", [1081] = "Crisp Spider Meat" }
    local itemInfo = C_Item.GetItemInfo
    C_Item.GetItemInfo = function(id)
        if TRADE_GOODS[id] then return TRADE_GOODS[id], nil, 1, 15, 0, "Trade Goods", "Meat", 20, "", nil, 25, 7, 8, 0 end
        return itemInfo(id)
    end
    if DE then DE.StepRecord = function() return nil end end
    if SD then SD.Rate = function() return nil end end
    C.TrackerSnapshot = snapBase
    local g = E:GetGuide(REDRIDGE)
    local ZS = E.ZoneShop
    local start
    for _, r in ipairs(ZS.Runs(g.steps, function(st) return tonumber(st.zoneMapId) end)) do
        if r.zone == 1433 and r.last - r.first >= 10 then start = r.first; break end
    end
    E:SelectGuide(REDRIDGE, start or 1)
    -- The quest facts load in the background (a piece a frame).
    for _ = 1, 4 do
        UI.runTimers(1)
        for _ = 1, 100 do E:RunJobsOnce(0.016) end
    end
    for _, size in ipairs(SIZES) do
        UIParent.w, UIParent.h = size[1], size[2]
        local tag = ("%dx%d"):format(size[1], size[2])
        local screen = { size[1] * (UIParent.scale or 1), size[2] * (UIParent.scale or 1) }
        if C.ReflowTracker then C:ReflowTracker() end
        UI.runTimers(2)
        local roots = { trackerFrame }
        if arrow and arrow.shown then roots[#roots + 1] = arrow end
        local r = Rect(trackerFrame)
        Write("zoneshop-" .. tag, screen, Dump(roots), { focus = r and { r.l, r.t, r.r - r.l, r.b - r.t } or nil })
    end
end
-- AG_PREVIEW_NEWPLAYER=1: the 10.0 new-player cards (GlassWelcome.lua,
-- GlassHelp.lua, GlassSettings.lua): start here, pick up where you are,
-- What's new, the tour's three stops, a help page and the settings.
if os.getenv("AG_PREVIEW_NEWPLAYER") == "1" and E.GlassWelcome then
    local GW, GH, GS = E.GlassWelcome, E.GlassHelp, E.GlassSettings
    E:SelectGuide(GUIDE, stepIndex)
    if DE then DE.StepRecord = function() return { deaths = 5, close = 0, attempts = 5 } end end
    local function Box(frames)
        local l, t, r, b
        for _, f in ipairs(frames) do
            local rr = f and f.shown and Rect(f)
            if rr then
                l, t = math.min(l or rr.l, rr.l), math.min(t or rr.t, rr.t)
                r, b = math.max(r or rr.r, rr.r), math.max(b or rr.b, rr.b)
            end
        end
        return l and { l, t, r - l, b - t } or nil
    end
    for _, size in ipairs(SIZES) do
        UIParent.w, UIParent.h = size[1], size[2]
        local tag = ("%dx%d"):format(size[1], size[2])
        local screen = { size[1] * (UIParent.scale or 1), size[2] * (UIParent.scale or 1) }
        local function Card(name)
            UI.runTimers(1)
            Write(name .. "-" .. tag, screen, Dump({ GW.frame }), { focus = Box({ GW.frame }) })
        end
        C:Hide()
        GW:Draw(GW:StartHereView()); Card("starthere")
        GW.view = nil; GW:ShowPickup(); Card("pickup")
        GW.view = nil; GW:Draw(GW:NewsView()); Card("whatsnew")
        GW.view = nil; GW:Hide()
        for i = 1, #GW.TOUR do
            GW:ShowStop(i)
            UI.runTimers(1)
            C:Render()
            if C.ReflowTracker then C:ReflowTracker() end
            UI.runTimers(1)
            GW:ShowStop(i)
            local roots = { C.frame, trackerFrame, GW.callout, GW.callout.ring }
            Write(("tour%d-%s"):format(i, tag), screen, Dump(roots), { focus = i == 2 and Box({ trackerFrame, GW.callout }) or nil })
        end
        GW:EndTour()
        GH:Open("today"); UI.runTimers(1)
        Write("help-today-" .. tag, screen, Dump({ C.frame }), { layout = { content = C.glassLayout.contentHeight, view = C.glassLayout.viewHeight, cards = Cards() } })
        GH:Open("tracker"); UI.runTimers(1)
        Write("help-tracker-" .. tag, screen, Dump({ C.frame }), {})
        GS:OpenHome(); UI.runTimers(1)
        Write("settings-" .. tag, screen, Dump({ C.frame }), { layout = { content = C.glassLayout.contentHeight, view = C.glassLayout.viewHeight, cards = Cards() } })
        C.INPUT_PAGES[GS.HOME].submit("arrow"); UI.runTimers(1)
        Write("settings-search-" .. tag, screen, Dump({ C.frame }), {})
        GS.query = nil
        C:Hide()
    end
end
if #UI.errors > 0 then
    print("errors while drawing:")
    for _, e in ipairs(UI.errors) do print("  " .. e) end
end
print("ok")
