-- AetherGuide/Accessibility.lua
-- Easier to see: larger text, a high-contrast tracker, and map pins and an
-- arrow that don't rely on colour alone (each kind of step gets its own
-- symbol and pin shape, and the arrow gets a dark outline).
-- 5.0 #109: one text size for all of AetherGuide's own text (90% to 150%),
-- a word or mark wherever a colour alone carried meaning (danger on the
-- arrow, finished objectives, warnings on the dashboard, the heat map), and
-- high contrast reaches the arrow window and the dashboard too.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Access = {}
Engine.Access = Access

Access.TEXT_SCALE = 1.25 -- the old "Larger text" switch
Access.MIN_SCALE, Access.MAX_SCALE = 0.9, 1.5
Access.SCALES = {
    { value = 1, label = "100%" },
    { value = 1.1, label = "110%" },
    { value = 1.25, label = "125%" },
    { value = 1.4, label = "140%" },
    { value = 1.5, label = "150%" },
    { value = 0.9, label = "90%" },
}

-- A symbol and a shape for each kind of step. "!" and "?" are the marks
-- players already know from quest givers.
Access.PIN_STYLES = {
    ACCEPT   = { symbol = "!", shape = "diamond", word = L["Accept"] },
    TURNIN   = { symbol = "?", shape = "circle",  word = L["Turn in"] },
    COMPLETE = { symbol = "x", shape = "square",  word = L["Do"] },
    TRAVEL   = { symbol = ">", shape = "square",  word = L["Go to"] },
    FLY      = { symbol = "F", shape = "square",  word = L["Flight path"] },
    HEARTH   = { symbol = "H", shape = "square",  word = L["Hearth"] },
    TRAIN    = { symbol = "T", shape = "square",  word = L["Train"] },
    GRIND    = { symbol = "L", shape = "square",  word = L["Level up"] },
    BUY      = { symbol = "$", shape = "square",  word = L["Buy"] },
}

-- High contrast: near-black glass, white border and text, a yellow arrow
-- (yellow on black reads well for every kind of colour blindness).
Access.HIGH_CONTRAST = {
    bg = Engine.Palette.contrast.bg,
    border = Engine.Palette.contrast.border,
    text = Engine.Palette.contrast.text,
    arrow = Engine.Palette.contrast.arrow,
}

function Access:LargeText() return Engine:GetSetting("accessLargeText") == true end
function Access:HighContrast() return Engine:GetSetting("accessHighContrast") == true end
function Access:Shapes() return Engine:GetSetting("accessShapes") == true end
-- Words and marks beside colours: on with "Colour-blind friendly", and on
-- their own by default (they cost nothing).
function Access:Marks() return self:Shapes() or Engine:GetSetting("accessMarks") ~= false end

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------
-- The text scale from the setting and the old larger text switch. Pure.
function Access.ScaleFor(scale, large)
    scale = tonumber(scale) or 1
    if scale == 1 and large then scale = Access.TEXT_SCALE end
    if scale < Access.MIN_SCALE then scale = Access.MIN_SCALE end
    if scale > Access.MAX_SCALE then scale = Access.MAX_SCALE end
    return scale
end
function Access.ScaledSize(base, scale)
    base = tonumber(base) or 12
    return math.floor(base * (tonumber(scale) or 1) + 0.5)
end

-- What a colour means, said in a word or mark too.
Access.MARKS = {
    danger = L["Danger"],
    done = L["done"],
    warn = "!",
}
-- text with its meaning written beside it, when on. Pure.
function Access.WithMark(text, kind, on)
    text = tostring(text or "")
    local mark = on and kind and Access.MARKS[kind]
    if not mark then return text end
    if kind == "warn" then return mark .. " " .. text end
    if kind == "done" then return text .. " (" .. mark .. ")" end
    if text == "" then return mark end
    return mark .. ": " .. text
end

-- How busy a heat map square is, in plus signs (one to three). Pure.
function Access.HeatMark(n, most)
    n, most = tonumber(n) or 0, tonumber(most) or 0
    if n <= 0 or most <= 0 then return "" end
    local share = n / most
    if share >= 0.67 then return "+++" elseif share >= 0.34 then return "++" end
    return "+"
end

-- A colour made light enough to read on near-black glass. Pure.
local function Luma(c) return 0.2126 * c[1] + 0.7152 * c[2] + 0.0722 * c[3] end
Access.MIN_LUMA = 0.7
function Access.ContrastRGB(c, minLuma)
    minLuma = minLuma or Access.MIN_LUMA
    local l = Luma(c)
    if l >= minLuma then return { c[1], c[2], c[3] } end
    -- Mix toward white just enough: luma is linear in the mix.
    local t = (minLuma - l) / (1 - l)
    return { c[1] + (1 - c[1]) * t, c[2] + (1 - c[2]) * t, c[3] + (1 - c[3]) * t }
end
Access.Luma = Luma

-- The contrast ratio of two colours as WCAG counts it (1 to 21): text
-- should reach 4.5, and 7 with high contrast on (9055). Pure.
local function Linear(v)
    v = math.max(0, math.min(1, tonumber(v) or 0))
    if v <= 0.03928 then return v / 12.92 end
    return ((v + 0.055) / 1.055) ^ 2.4
end
function Access.Luminance(c)
    return 0.2126 * Linear(c[1]) + 0.7152 * Linear(c[2]) + 0.0722 * Linear(c[3])
end
function Access.ContrastRatio(a, b)
    local la, lb = Access.Luminance(a), Access.Luminance(b)
    if la < lb then la, lb = lb, la end
    return (la + 0.05) / (lb + 0.05)
end
Access.MIN_RATIO, Access.HIGH_RATIO = 4.5, 7

-- The label a pin shows: its symbol and step number when shapes are on.
function Access:PinLabel(step, idx)
    if not self:Shapes() then return tostring(idx) end
    local style = self.PIN_STYLES[step and step.action or ""]
    return (style and style.symbol or "") .. tostring(idx)
end
function Access:PinShape(step)
    local style = self.PIN_STYLES[step and step.action or ""]
    return style and style.shape or "square"
end

function Access:TextScale()
    return self.ScaleFor(Engine:GetSetting("accessTextScale"), self:LargeText())
end
function Access:Mark(text, kind) return self.WithMark(text, kind, self:Marks()) end

-- Font size for a text: its own size, scaled by the text size setting.
function Access:FontSize(base)
    base = tonumber(base) or 12
    local scale = self:TextScale()
    if scale == 1 then return base end
    return self.ScaledSize(base, scale)
end

-- A text whose size was set after it was made (the dashboard's): keep that
-- size as its own, then scale it.
function Access:SetBaseSize(fs, size)
    if not (fs and fs.GetFont) then return end
    local path, _, flags = fs:GetFont()
    if not path then return end
    fs.agBaseFont = { path, tonumber(size) or 12, flags or "" }
    self:StyleText(fs)
end

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
-- tracker: it's the tracker's own text, so the font choice (Fonts.lua) and
-- streamer mode apply too.
function Access:StyleText(fs, tracker)
    if not (fs and fs.GetFont and fs.SetFont) then return end
    if not fs.agBaseFont then
        local path, size, flags = fs:GetFont()
        if not path then return end
        fs.agBaseFont = { path, size, flags or "" }
    end
    local base = fs.agBaseFont
    local flags = base[3]
    if self:HighContrast() and not tostring(flags):find("OUTLINE") then
        flags = (flags ~= "" and (flags .. ",") or "") .. "OUTLINE"
    end
    local path, size = base[1], self:FontSize(base[2])
    local F = tracker and Engine.Fonts
    if F then path, size, flags = F:Path(path), F:Size(size), F:Flags(flags) end
    -- A font the game won't load: keep the text's own, never blank text.
    if (fs:SetFont(path, size, flags) == false or not fs:GetFont()) and path ~= base[1] then
        if F and F.Failed then F:Failed(path) end
        fs:SetFont(base[1], size, flags)
    end
end

local function EachTrackerText(fn)
    local p = Engine.trackerParts
    if not p then return end
    for _, k in ipairs({ "actionText", "noteText", "objectiveText", "utilityText", "selectorText", "distText" }) do
        if p[k] then fn(p[k], k) end
    end
    for _, row in ipairs(p.drawerRows or {}) do
        if row.txt then fn(row.txt, "drawer") end
    end
end

---------------------------------------------------------------------------
-- Tracker and arrow
---------------------------------------------------------------------------
local outline -- a dark copy of the arrow behind it

local function EnsureOutline()
    local p = Engine.trackerParts
    if outline or not (p and p.navBox and p.arrow) then return outline end
    outline = p.navBox:CreateTexture(nil, "ARTWORK")
    outline:SetTexture(Engine.Icons.Path("arrow"))
    outline:SetPoint("CENTER", p.arrow, "CENTER", 0, 0)
    local w, h = p.arrow:GetSize()
    outline:SetSize((w or 22) + 8, (h or 22) + 8)
    Engine:Tint(outline, "SetVertexColor", "black", 0.95)
    outline:Hide()
    if hooksecurefunc then
        hooksecurefunc(p.arrow, "SetRotation", function(_, angle)
            if outline then outline:SetRotation(angle) end
        end)
        hooksecurefunc(p.arrow, "Show", function()
            if outline and (Access:Shapes() or Access:HighContrast()) then outline:Show() end
        end)
        hooksecurefunc(p.arrow, "Hide", function() if outline then outline:Hide() end end)
    end
    return outline
end

---------------------------------------------------------------------------
-- The arrow window (ArrowWindow.lua): high contrast and text size reach it
-- too. Its theme is put back by its own ApplyTheme, which we follow.
---------------------------------------------------------------------------
function Access:ApplyArrowWindow()
    local AW = Engine.ArrowWindow
    if not (AW and AW.frame) then return end
    for _, fs in ipairs({ AW.dist, Engine.ArrowHints and Engine.ArrowHints.floorText }) do self:StyleText(fs) end
    if AW.dist and AW.dist.SetTextColor then
        if not AW.dist.agBaseColor and AW.dist.GetTextColor then AW.dist.agBaseColor = { AW.dist:GetTextColor() } end
        local c = self:HighContrast() and self.HIGH_CONTRAST.text or AW.dist.agBaseColor
        if c then AW.dist:SetTextColor(c[1], c[2], c[3]) end
    end
    if AW.ApplyTheme and not AW.agWrapped then
        AW.agWrapped = true
        local applyTheme = AW.ApplyTheme
        AW.ApplyTheme = function(aw, ...)
            applyTheme(aw, ...)
            if Access:HighContrast() then Access:ContrastArrowWindow() end
        end
    end
    if self:HighContrast() then
        self:ContrastArrowWindow()
        self.awContrast = true
    elseif self.awContrast then
        self.awContrast = false
        if AW.ApplyTheme then pcall(AW.ApplyTheme, AW) end
        if Engine.Palettes and Engine.Palettes.PaintArrow then pcall(Engine.Palettes.PaintArrow, Engine.Palettes) end
    end
    -- The arrow's colour and the word above it follow (danger stays red).
    if Engine.ArrowHints and Engine.ArrowHints.Update then pcall(Engine.ArrowHints.Update, Engine.ArrowHints, true) end
end

function Access:ContrastArrowWindow()
    local AW, hc = Engine.ArrowWindow, self.HIGH_CONTRAST
    if not AW then return end
    if AW.ring and AW.ring.SetVertexColor and not AW.arrived then
        AW.ring:SetVertexColor(hc.border[1], hc.border[2], hc.border[3], 1)
    end
    if AW.pill and AW.pill.SetBackdropColor then
        AW.pill:SetBackdropColor(hc.bg[1], hc.bg[2], hc.bg[3], hc.bg[4])
        AW.pill:SetBackdropBorderColor(hc.border[1], hc.border[2], hc.border[3], hc.border[4])
    end
    local danger = Engine.ArrowHints and Engine.ArrowHints.danger
    if AW.arrow and AW.arrow.SetVertexColor and not danger then
        AW.arrow:SetVertexColor(hc.arrow[1], hc.arrow[2], hc.arrow[3], hc.arrow[4])
    end
end

local applying = false
-- fromTheme: the glass theme was just applied, so only add our look on top.
function Access:Apply(fromTheme)
    if applying then return end
    applying = true
    local ok, err = pcall(function()
        local p = Engine.trackerParts
        EachTrackerText(function(fs, k)
            self:StyleText(fs, true)
            if k == "noteText" or k == "drawer" or k == "objectiveText" then
                if not fs.agBaseColor and fs.GetTextColor then fs.agBaseColor = { fs:GetTextColor() } end
                local c = self:HighContrast() and self.HIGH_CONTRAST.text or fs.agBaseColor
                if c and fs.SetTextColor then fs:SetTextColor(c[1], c[2], c[3]) end
            end
        end)
        for _, fs in ipairs(Engine.Panels and Engine.Panels.texts or {}) do self:StyleText(fs) end
        for _, fs in pairs(Engine.SharedText or {}) do self:StyleText(fs) end

        if p then
            local hc = self.HIGH_CONTRAST
            if self:HighContrast() then
                for _, k in ipairs({ "frame", "navBox", "drawer" }) do
                    local f = p[k]
                    if f and f.SetBackdropColor then
                        f:SetBackdropColor(hc.bg[1], hc.bg[2], hc.bg[3], hc.bg[4])
                        f:SetBackdropBorderColor(hc.border[1], hc.border[2], hc.border[3], hc.border[4])
                    end
                end
                if p.arrow then p.arrow:SetVertexColor(hc.arrow[1], hc.arrow[2], hc.arrow[3], hc.arrow[4]) end
                self.hcShown = true
            elseif self.hcShown and not fromTheme then
                -- Put the normal glass theme back (it calls us again afterwards).
                self.hcShown = false
                applying = false
                if Engine.SyncExternalGlassTheme then Engine:SyncExternalGlassTheme({}) end
                applying = true
            end

            local o = EnsureOutline()
            if o then
                if (self:Shapes() or self:HighContrast()) and p.arrow:IsShown() then o:Show() else o:Hide() end
            end
        end
        self:ApplyArrowWindow()
        local D = Engine.Dashboard
        if D and D.ApplyContrast then D:ApplyContrast() end
        if D and D.IsShown and D:IsShown() and D.Refresh then D:Refresh() end
        if Engine.RefreshObjectives then pcall(Engine.RefreshObjectives) end
        if Engine.RefreshWorldMapPins then Engine:RefreshWorldMapPins() end
    end)
    applying = false
    if not ok then Engine:ReportError("easier to see", err) end
end

---------------------------------------------------------------------------
-- Map pins: wrap the pin refresh and restyle the pins it placed.
---------------------------------------------------------------------------
local maskPath = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local function SetCircle(pin, on)
    if on and not pin.agMask and pin.CreateMaskTexture then
        local m = pin:CreateMaskTexture()
        m:SetTexture(maskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:SetAllPoints(pin)
        pin.agMask = m
    end
    if not pin.agMask then return end
    for _, t in ipairs({ pin.ring, pin.inner }) do
        if t and t.AddMaskTexture then
            if on and not t.agMasked then t:AddMaskTexture(pin.agMask); t.agMasked = true
            elseif not on and t.agMasked then t:RemoveMaskTexture(pin.agMask); t.agMasked = false end
        end
    end
end

function Access:StylePin(pin, isActive)
    local step, idx = pin.stepData, pin.stepIdx
    if not (step and idx) then return end
    if not pin.inner then
        -- The pin's second texture is its dark middle.
        for _, r in ipairs({ pin:GetRegions() }) do
            if r ~= pin.ring and r.GetObjectType and r:GetObjectType() == "Texture" then pin.inner = r end
        end
    end
    if pin.num then
        self:StyleText(pin.num)
        pin.num:SetText(self:PinLabel(step, idx))
    end
    local shapes = self:Shapes()
    local shape = shapes and self:PinShape(step) or "square"
    if pin.ring and pin.ring.SetRotation then pin.ring:SetRotation(shape == "diamond" and math.pi / 4 or 0) end
    SetCircle(pin, shape == "circle")
    if shapes or self:LargeText() then
        local w = pin.num and pin.num.GetStringWidth and pin.num:GetStringWidth() or 0
        local h = (isActive and 22 or 18) + (self:LargeText() and 4 or 0)
        local wide = math.max(h, w + 8)
        -- Diamonds and circles stay round; square pins can widen for the label.
        pin:SetSize(wide, shape == "square" and h or wide)
    end
    if self:HighContrast() then
        if pin.inner then Engine:Tint(pin.inner, "SetColorTexture", "black", 1) end
        if isActive and pin.ring then Engine:Tint(pin.ring, "SetColorTexture", "contrastArrow", 1) end
    elseif pin.inner then
        Engine:Tint(pin.inner, "SetColorTexture", "pinInterior", 0.90)
    end
end

---------------------------------------------------------------------------
-- Charts as tables (9.0 9266): every chart AetherGuide draws (the data
-- coverage bars, the gathering and incident heat maps) also has a table in
-- plain text, with the same numbers. /ag see charts lists them, /ag see
-- chart <name> prints one, and "Charts as tables" shows the table in place
-- of the bars where a screen draws bars.
--   Access:RegisterChart(id, { label = "...", data = function()
--       return columns, rows, note end })
--   columns = { { label = "Kind" }, { label = "Total", right = true }, ... }
--   rows    = { { "Quests", "1200", ... }, ... } (text cells)
---------------------------------------------------------------------------
Access.charts, Access.chartOrder = {}, {}

function Access:RegisterChart(id, def)
    if type(id) ~= "string" or type(def) ~= "table" or type(def.data) ~= "function" then return false end
    if not self.charts[id] then self.chartOrder[#self.chartOrder + 1] = id end
    self.charts[id] = def
    return true
end

function Access:ChartText() return Engine:GetSetting("accessChartText") == true end

-- Text width as the player sees it: colour codes and textures don't count,
-- an accented letter is one. Pure.
local function Width(text)
    text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
    local _, n = text:gsub("[^\128-\191]", "")
    return n
end
Access.TextWidth = Width

-- A table as lines of text: a header, a rule, then the rows, each column
-- padded to its widest cell (right = true pads on the left, for numbers).
-- Cells are joined with " | " so a screen reader or a copied line keeps
-- them apart. Pure.
function Access.TableLines(columns, rows)
    columns, rows = columns or {}, rows or {}
    local widths = {}
    for i, c in ipairs(columns) do widths[i] = Width(c.label) end
    for _, r in ipairs(rows) do
        for i = 1, #columns do widths[i] = math.max(widths[i], Width(r[i])) end
    end
    local function Line(cells)
        local out = {}
        for i, c in ipairs(columns) do
            local text = tostring(cells[i] == nil and "" or cells[i])
            local pad = (" "):rep(widths[i] - Width(text))
            out[i] = c.right and (pad .. text) or (text .. pad)
        end
        return (table.concat(out, " | "):gsub("%s+$", ""))
    end
    local labels = {}
    for i, c in ipairs(columns) do labels[i] = c.label end
    local lines = { Line(labels) }
    local rule = {}
    for i = 1, #columns do rule[i] = ("-"):rep(widths[i]) end
    lines[2] = table.concat(rule, "-+-")
    for _, r in ipairs(rows) do lines[#lines + 1] = Line(r) end
    return lines
end

-- A percent as text, for table cells. Pure.
function Access.Percent(part, total)
    part, total = tonumber(part) or 0, tonumber(total) or 0
    if total <= 0 then return "0%" end
    return ("%d%%"):format(math.floor(part / total * 100 + 0.5))
end

-- One chart's table: its name, then the lines (or a word that it has no
-- numbers yet).
function Access:ChartLines(id)
    local def = self.charts[id]
    if not def then return nil end
    local ok, columns, rows, note = pcall(def.data)
    local out = { L[def.label] }
    if not ok then
        Engine:ReportError("chart " .. id, columns)
        out[2] = L["This chart couldn't be read just now."]
        return out
    end
    if type(rows) ~= "table" or #rows == 0 then
        out[2] = note or L["No numbers for this chart yet."]
        return out
    end
    for _, line in ipairs(Access.TableLines(columns, rows)) do out[#out + 1] = line end
    if note then out[#out + 1] = note end
    return out
end

-- The charts there are: { { id, label } }.
function Access:ChartList()
    local out = {}
    for _, id in ipairs(self.chartOrder) do out[#out + 1] = { id = id, label = L[self.charts[id].label] } end
    return out
end

function Access:ChartCommand(word, more)
    if word == "charts" or (word == "chart" and tostring(more or ""):match("^%s*$")) then
        Engine:Print(L["Charts with a table (/ag see chart <name>):"])
        for _, c in ipairs(self:ChartList()) do AetherGuide.Out("  " .. c.id .. ": " .. c.label) end
        return true
    elseif word == "chart" then
        local id = tostring(more):lower():match("^%s*(%S+)")
        local lines = self:ChartLines(id)
        if not lines then Engine:Print(L["No chart with that name. /ag see charts lists them."]); return true end
        Engine:Print(lines[1])
        for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- Warning previews (9.0 9269): each way AetherGuide warns you, shown once
-- on purpose so you can see and hear it before it matters. A preview says
-- it is one ("Preview: ... (a test, nothing is wrong)"), only runs when you
-- ask (/ag see alert <name> or all, or the Preview rows under Safety), and
-- also says whether that warning is on now and what would keep it quiet.
--   banner    the centre-screen warning (rares, escorts)
--   errorline the line at the top of the screen (a way out, a quest item)
--   sound     the warning sound (danger nearby, rares)
--   arrow     Danger above the arrow, and the arrow turning red
--   chat      a warning line in chat
---------------------------------------------------------------------------
Access.PREVIEW_SECONDS = 5
local function SoundId() return (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959 end
Access.ALERTS = {
    { id = "banner", label = "Centre-screen warning", sample = "A rare is up nearby", settings = { "rareSpawnAlerts", "escortHelper" },
      ready = function() return RaidNotice_AddMessage ~= nil and RaidWarningFrame ~= nil and ChatTypeInfo ~= nil end,
      show = function(text) RaidNotice_AddMessage(RaidWarningFrame, text, ChatTypeInfo.RAID_WARNING) end },
    { id = "errorline", label = "Warning line at the top", sample = "Way out: Frost Nova", settings = { "escapeHints" },
      ready = function() return UIErrorsFrame ~= nil and UIErrorsFrame.AddMessage ~= nil end,
      show = function(text) UIErrorsFrame:AddMessage(text, 1, 0.82, 0.2) end },
    { id = "sound", label = "Warning sound", sample = "Danger nearby", settings = { "dangerSound" },
      ready = function() return PlaySound ~= nil end,
      show = function() PlaySound(SoundId(), "Master") end },
    { id = "arrow", label = "Danger above the arrow", sample = "Danger", settings = { "dangerNearby" },
      ready = function() local AH = Engine.ArrowHints; return AH ~= nil and AH.Ensure ~= nil and AH.Ensure() == true end,
      show = function(text)
          local AH = Engine.ArrowHints
          AH.previewUntil = (GetTime and GetTime() or 0) + Access.PREVIEW_SECONDS
          AH.floorText:SetText(text)
          AH.floorText:Show()
          if AH.ArrowColor then AH.ArrowColor(true) end
          local function Back() AH.previewUntil = nil; pcall(AH.Update, AH, true) end
          if C_Timer and C_Timer.After then C_Timer.After(Access.PREVIEW_SECONDS, Back) end
      end },
    { id = "chat", label = "Warning in chat", sample = "Elite enemies at the next step",
      ready = function() return true end,
      show = function(text) AetherGuide.Out(Engine:ThemeText("|cffff5555AetherGuide:|r ") .. text) end },
}

function Access:Alert(id)
    for _, a in ipairs(self.ALERTS) do if a.id == id then return a end end
end

-- The preview's text: clearly a test. Pure.
function Access.PreviewText(sample)
    return (L["Preview: %s (a test, nothing is wrong)"]):format(L[sample])
end

-- Is a warning on now? state "on", "off" (and the settings that are off)
-- or "unavailable" (the game doesn't offer it here).
function Access:AlertStatus(id)
    local a = self:Alert(id)
    if not a then return nil end
    local ok, ready = pcall(a.ready)
    if not (ok and ready) then return "unavailable", {} end
    local off, any = {}, false
    for _, key in ipairs(a.settings or {}) do
        if Engine:GetSettingDef(key) then
            any = true
            if Engine:GetSetting(key) == true then return "on", {} end
            off[#off + 1] = key
        end
    end
    if any then return "off", off end
    return "on", {}
end

-- The words for a status, with the settings that are off by name.
function Access:AlertStatusText(id)
    local state, off = self:AlertStatus(id)
    if state == "unavailable" then return L["not available here"] end
    if state == "on" then return L["on"] end
    local names = {}
    for _, key in ipairs(off or {}) do
        local def = Engine:GetSettingDef(key)
        names[#names + 1] = def and L[def.label] or key
    end
    return (L["off (turned on by: %s)"]):format(table.concat(names, ", "))
end

-- Show one warning now, marked as a preview. Returns true when it was
-- shown, or false and why.
function Access:PreviewAlert(id)
    local a = self:Alert(id)
    if not a then return false, "name" end
    local ok, ready = pcall(a.ready)
    if not (ok and ready) then return false, "unavailable" end
    local shown, err = pcall(a.show, Access.PreviewText(a.sample))
    if not shown then Engine:ReportError("warning preview", err); return false, "error" end
    self.lastPreview = id
    return true
end

function Access:AlertCommand(word, more)
    if word ~= "alerts" and word ~= "alert" then return false end
    local id = tostring(more or ""):lower():match("^%s*(%S+)")
    if not id then
        Engine:Print(L["Warnings AetherGuide can give (/ag see alert <name> shows a preview, /ag see alert all shows each):"])
        for _, a in ipairs(self.ALERTS) do
            AetherGuide.Out(("  %s: %s, %s"):format(a.id, L[a.label], self:AlertStatusText(a.id)))
        end
        return true
    end
    local list = {}
    if id == "all" then list = self.ALERTS else list = { self:Alert(id) } end
    if #list == 0 then Engine:Print(L["No warning with that name. /ag see alerts lists them."]); return true end
    for _, a in ipairs(list) do
        local ok, why = self:PreviewAlert(a.id)
        if ok then Engine:Print((L["Previewed: %s. It is %s."]):format(L[a.label], self:AlertStatusText(a.id)))
        else Engine:Print((L["%s can't be shown: %s."]):format(L[a.label], why == "unavailable" and L["not available here"] or L["it hit a problem"])) end
    end
    return true
end

---------------------------------------------------------------------------
-- Settings and hooks
---------------------------------------------------------------------------
local function Changed() Access:Apply() end

Engine:RegisterSetting({ key = "accessLargeText", section = "display", label = "Larger text", default = false, onChange = Changed,
    tooltip = "Makes the text in the tracker, the step list, map pins and AetherGuide's windows bigger." })
Engine:RegisterSetting({ key = "accessHighContrast", section = "display", label = "High-contrast tracker", default = false, onChange = Changed,
    tooltip = "A solid dark background with white text and border, and a bright yellow arrow." })
Engine:RegisterSetting({ key = "accessShapes", section = "display", label = "Colour-blind friendly", default = false, onChange = Changed,
    tooltip = "Map pins show a symbol and shape for each kind of step (! accept, ? turn in, x do, F flight path...) and the arrow gets a dark outline, so nothing relies on colour alone." })
Engine:RegisterSetting({ key = "accessTextScale", section = "display", label = L["Text size"], default = 1, min = 0.9, max = 1.5, onChange = Changed,
    tooltip = L["How big all of AetherGuide's own text is: the tracker, the arrow, the dashboard, map pins and windows. Click to try the next size."],
    choices = Access.SCALES })
Engine:RegisterSetting({ key = "accessMarks", section = "display", label = L["Words beside colours"], default = true, onChange = Changed,
    tooltip = L["Where a colour means something, a word or mark says it too: Danger above the arrow, (done) after finished objectives, ! before a warning, + on the heat map."] })

Engine:RegisterSetting({ key = "accessChartText", section = "display", label = L["Charts as tables"], default = false,
    tooltip = L["Where AetherGuide draws bars, show a table of the same numbers instead. /ag see charts lists every chart's table."] })

for _, a in ipairs(Access.ALERTS) do
    local id = a.id
    Engine:RegisterSettingAction({ id = "preview_" .. id, section = "safety", label = "Preview: " .. a.label,
        tooltip = "Shows this warning once, marked as a test, and says whether it is on.", button = "Preview",
        run = function() Access:AlertCommand("alert", id) end })
end

---------------------------------------------------------------------------
-- 9.0 (9140): navigation cues for low vision. Above the arrow, a short
-- text cue says where the step is with a shape made of plain characters
-- ("[^] ahead", "[<] left", "[v] behind") or as a clock face ("at 2
-- o'clock"), with the distance in words, so neither colour nor the arrow's
-- small turn carries the meaning alone. Optionally, a permitted game sound
-- (the map ping, played with PlaySound) when you turn to face the step.
-- Both are off until turned on; the text follows AetherGuide's text size.
---------------------------------------------------------------------------
Access.CUE_STYLES = { { value = "words", label = L["Words and shapes"] }, { value = "clock", label = L["Clock face"] } }
Access.CUE_AHEAD = math.pi / 8        -- within 22.5 degrees counts as ahead
Access.CUE_SOUND_GAP = 3              -- seconds between sounds
Access.CUE_SECTORS = {
    { shape = "[^]", word = L["ahead"] }, { shape = "[^<]", word = L["ahead, to the left"] }, { shape = "[<]", word = L["to your left"] },
    { shape = "[v<]", word = L["behind, to the left"] }, { shape = "[v]", word = L["behind you"] }, { shape = "[v>]", word = L["behind, to the right"] },
    { shape = "[>]", word = L["to your right"] }, { shape = "[^>]", word = L["ahead, to the right"] },
}

local function Norm(a)
    a = (tonumber(a) or 0) % (2 * math.pi)
    if a > math.pi then a = a - 2 * math.pi end
    return a
end
Access.NormAngle = Norm

-- The cue for the arrow: angle = the step's direction from where you face
-- (radians, positive to the left), yards, arrived, style "words"|"clock". Pure.
function Access.NavCue(angle, yards, arrived, style)
    if arrived then return L["[o] you're there"] end
    if angle == nil then return nil end
    local a = Norm(angle)
    local dist = yards and (L["%d yards"]):format(math.floor(yards + 0.5)) or nil
    local text
    if style == "clock" then
        local hour = math.floor(-a / (2 * math.pi) * 12 + 0.5) % 12
        if hour == 0 then hour = 12 end
        text = (L["at %d o'clock"]):format(hour)
    else
        local sector = math.floor((a % (2 * math.pi)) / (math.pi / 4) + 0.5) % 8 + 1
        local s = Access.CUE_SECTORS[sector]
        text = s.shape .. " " .. s.word
    end
    return dist and (text .. ", " .. dist) or text
end

function Access:NavCuesOn() return Engine:GetSetting("accessNavCues") == true end

function Access:NavCueNow()
    if not self:NavCuesOn() then return nil end
    local now = Engine.arrowNow
    if not (now and now.dist) then return nil end
    local AW = Engine.ArrowWindow
    return Access.NavCue(now.angle, now.dist, AW and AW.arrived, Engine:GetSetting("accessNavCueStyle"))
end

-- Should the "facing it" sound play? state = { ahead, at }. Pure on state.
function Access.FacingSound(state, angle, now)
    if angle == nil then state.ahead = nil; return false end
    local ahead = math.abs(Norm(angle)) <= Access.CUE_AHEAD
    local was = state.ahead
    state.ahead = ahead
    if ahead and was == false and (not state.at or now - state.at >= Access.CUE_SOUND_GAP) then
        state.at = now
        return true
    end
    return false
end

Access.facing = {}
function Access:NavSoundTick()
    if Engine:GetSetting("accessNavSound") ~= true then return end
    local now = Engine.arrowNow
    if not (now and now.dist) then return end
    if Access.FacingSound(self.facing, now.angle, GetTime and GetTime() or 0) then
        local SC = Engine.SoundCues
        if SC and SC.Play then SC:Play(SC.SOUNDS.travel) elseif PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.MAP_PING) or 3175, "Master") end
    end
end

Engine:RegisterSetting({ key = "accessNavCues", section = "display", label = L["Direction cue above the arrow"], default = false,
    tooltip = L["Above the arrow, words and a shape say where the step is (ahead, to your left, behind you) and how far, so the arrow's turn and colour aren't needed."] })
Engine:RegisterSetting({ key = "accessNavCueStyle", section = "display", label = L["Direction cue style"], default = "words",
    tooltip = L["Words and shapes ([<] to your left), or a clock face (at 9 o'clock)."], choices = Access.CUE_STYLES })
Engine:RegisterSetting({ key = "accessNavSound", section = "display", label = L["Sound when facing the step"], default = false,
    tooltip = L["Plays the map ping when you turn to face the step, at most every few seconds."] })

Engine:RegisterCallback("ENGINE_READY", function()
    Access:Apply()
end)
Engine:RegisterCallback("GLASS_THEME_APPLIED", function() Access:Apply(true) end)

Engine:RegisterSlash("see", function(rest)
    local word = (rest or ""):lower():match("^(%S+)")
    local keys = { text = "accessLargeText", contrast = "accessHighContrast", shapes = "accessShapes", words = "accessMarks",
        cues = "accessNavCues", cuesound = "accessNavSound" }
    local key = keys[word or ""]
    -- /ag see size 125: the text size in percent.
    local pct = tonumber((rest or ""):match("^%s*size%s+(%d+)"))
    if pct then
        Engine:SetSetting("accessTextScale", Access.ScaleFor(pct / 100))
        Engine:Print((L["Text size: %d%%."]):format(math.floor(Access:TextScale() * 100 + 0.5)))
        return
    end
    if key then
        Engine:SetSetting(key, not Engine:GetSetting(key))
    end
    local function onoff(k) return Engine:GetSetting(k) and AetherGuide:ThemeText("|cff66ff99on|r") or AetherGuide:ThemeText("|cffff5555off|r") end
    AetherGuide.Out((AetherGuide:ThemeText("|cff66d9ffAetherGuide, easier to see:|r ") .. L["larger text %s, high contrast %s, colour-blind friendly %s."])
        :format(onoff("accessLargeText"), onoff("accessHighContrast"), onoff("accessShapes")))
    if not key then
        AetherGuide.Out(L["  Switch one with /ag see text, /ag see contrast or /ag see shapes."])
        AetherGuide.Out(L["  Charts as tables: /ag see charts. Warning previews: /ag see alerts."])
        AetherGuide.Out((L["  Direction cue above the arrow %s (/ag see cues); sound when facing the step %s (/ag see cuesound)."])
            :format(onoff("accessNavCues"), onoff("accessNavSound")))
        AetherGuide.Out((L["  Text size %d%% (/ag see size 90 to 150); words beside colours %s (/ag see words)."])
            :format(math.floor(Access:TextScale() * 100 + 0.5), onoff("accessMarks")))
    end
end, "larger text, high contrast, colour-blind friendly pins")
