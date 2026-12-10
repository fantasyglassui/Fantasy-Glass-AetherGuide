-- AetherGuide/ClassCards.lua
-- (roadmap, 4.5) Rotation cards and macro sets, from the Dungeons and classes pack.
--   /ag rotation [spec]   the card for your spec and level: what to press, in order.
--                         Spells you haven't learned yet are listed under it.
--   /ag macros            ready macros for your class in boxes to copy. Add-ons
--                         can't make a macro for you: copy one, then paste it
--                         into a new macro (Esc, Macros).
-- The pack registers AetherGuide:RegisterPackData("classCards", { [CLASS] = {
-- spells = { [name] = { rank 1 spell ID, level, 1 if talent } }, rotations = { { spec,
-- specName, lo, hi, lines, spells } }, macros = { { name, body, what, spells } } },
-- ALL = { macros } }). Your spec comes from the talent order (/ag spec).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local CC = {}
Engine.ClassCards = CC

CC.PACK = "AetherGuide_DungeonsAndClasses"
CC.KIND = "classCards"

local function Say(text) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Plain(v) return Engine.Plain and Engine.Plain(v) or v end
local function ClassFile() return UnitClass and Plain(select(2, UnitClass("player"))) or nil end
local function Level() return math.max(Plain(UnitLevel and UnitLevel("player")) or 1, Engine.knownLevel or 0) end

function CC:Data(load)
    local t = load and Engine.WantPackData and Engine:WantPackData(self.KIND, self.PACK) or Engine:PackData(self.KIND)
    return t
end

-- The card for a class's data, spec ID (or nil) and level. Pure.
-- Under 20 the class-wide card; from 20 the spec's card for that level (the
-- first spec's when spec is nil or unknown).
function CC.Pick(classData, spec, level)
    if type(classData) ~= "table" then return nil end
    local rots = classData.rotations or {}
    level = tonumber(level) or 1
    local first, mine
    for _, r in ipairs(rots) do
        if r.spec and level >= r.lo and level <= r.hi then
            first = first or r
            if r.spec == spec then return r end
        end
        -- The spec's nearest card below your level, if none covers it.
        if r.spec and r.spec == spec and level >= 20 and r.lo <= level and (not mine or r.hi > mine.hi) then mine = r end
    end
    if mine or first then return mine or first end
    local best
    for _, r in ipairs(rots) do
        if not r.spec and level >= r.lo and level <= r.hi then return r end
        if not best or r.hi > best.hi then best = r end
    end
    return best
end

-- Is a spell known? IsSpellKnown / IsPlayerSpell with the rank 1 ID; nil when
-- the client can't say.
function CC.Known(id)
    if not id then return nil end
    if IsPlayerSpell then
        local ok, v = pcall(IsPlayerSpell, id)
        if ok and v ~= nil then return Plain(v) and true or false end
    end
    if IsSpellKnown then
        local ok, v = pcall(IsSpellKnown, id)
        if ok and v ~= nil then return Plain(v) and true or false end
    end
    return nil
end

-- The game's (localized) name of a spell, or the pack's English one.
function CC.LocalName(name, rec)
    if rec and rec[1] and GetSpellInfo then
        local ok, n = pcall(GetSpellInfo, rec[1])
        n = ok and Plain(n) or nil
        if type(n) == "string" and n ~= "" then return n end
    end
    return name
end

-- Spells on a card or macro you don't have yet: { "Mortal Strike (talent)", "Execute (level 24)" }.
function CC.Missing(classData, names, known)
    local out = {}
    for _, name in ipairs(names or {}) do
        local rec = classData.spells and classData.spells[name]
        if rec and (known or CC.Known)(rec[1]) == false then
            local n = CC.LocalName(name, rec)
            out[#out + 1] = rec[3] and (L["%s (talent)"]):format(n) or (L["%s (level %d)"]):format(n, rec[2])
        end
    end
    return out
end

-- A macro's text with the game's own spell names (for clients in another language). Pure but for LocalName.
function CC.LocalBody(classData, m)
    local body = m.body or ""
    for _, name in ipairs(m.spells or {}) do
        local n = CC.LocalName(name, classData.spells and classData.spells[name])
        if n ~= name then
            body = body:gsub("/cast " .. name:gsub("%p", "%%%0"), function() return "/cast " .. n end)
        end
    end
    return body
end

function CC:Spec()
    local TO = Engine.TalentOrder
    local b = TO and TO.Spec and TO:Spec(true)
    return b and b.id or nil
end

-- The card lines to show: a heading, the lines, and what's not learned yet.
function CC:CardLines(classData, card)
    local out = {}
    local head = card.specName and (L["%s, levels %d-%d"]):format(card.specName, card.lo, card.hi)
        or (L["Levels %d-%d"]):format(card.lo, card.hi)
    out[#out + 1] = head
    for _, line in ipairs(card.lines or {}) do out[#out + 1] = "- " .. line end
    local missing = CC.Missing(classData, card.spells)
    if #missing > 0 then out[#out + 1] = (L["Not learned yet: %s"]):format(table.concat(missing, ", ")) end
    return out
end

local function Need(self)
    local data = self:Data(true)
    local class = ClassFile()
    local cd = class and data[class]
    if not cd then
        if next(data) == nil then Say(L["this needs the Dungeons and classes pack (version 1.3 or later)."])
        else Say(L["no rotation card for your class yet."]) end
        return nil
    end
    return cd, data
end

Engine:RegisterSlash("rotation", function(rest)
    local cd = Need(CC)
    if not cd then return end
    local want = (rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local spec = CC:Spec()
    if want ~= "" then
        spec = nil
        local names = {}
        for _, r in ipairs(cd.rotations or {}) do
            if r.spec and (r.spec == want or (r.specName or ""):lower() == want) then spec = r.spec end
            if r.spec and r.lo == 20 then names[#names + 1] = r.specName or r.spec end
        end
        if not spec then return Say((L["no spec called %s. Yours: %s"]):format(want, table.concat(names, ", "))) end
    end
    local card = CC.Pick(cd, spec, Level())
    if not card then return Say(L["no rotation card for your class yet."]) end
    local lines = CC:CardLines(cd, card)
    Say(lines[1])
    for i = 2, #lines do print("  " .. lines[i]) end
end, L["the rotation card for your spec and level (/ag rotation [spec])"])

---------------------------------------------------------------------------
-- Macros: a window with one box per macro, to copy.
---------------------------------------------------------------------------
function CC:Macros()
    local data = self:Data(true)
    local class = ClassFile()
    local cd = class and data[class]
    local out = {}
    for _, m in ipairs(cd and cd.macros or {}) do
        out[#out + 1] = { name = m.name, what = m.what, body = CC.LocalBody(cd, m),
                          missing = CC.Missing(cd, m.spells) }
    end
    for _, m in ipairs(data.ALL and data.ALL.macros or {}) do
        out[#out + 1] = { name = m.name, what = m.what, body = m.body, missing = {} }
    end
    return out, cd
end

CC.ROW_H = 74

function CC:Window()
    if self.frame then return self.frame end
    if not (CreateFrame and UIParent and Engine.CreateGlassButton) then return nil end
    local f = CreateFrame("Frame", "AetherGuideMacros", UIParent, "BackdropTemplate")
    f:SetSize(380, 120)
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(f, 0.95) end
    if Engine.RoundGlass then Engine.RoundGlass(f, 10) end
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideMacros") end
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText(L["Macros for your class"])
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 12, -28)
    hint:SetPoint("RIGHT", -12, 0)
    hint:SetJustifyH("LEFT")
    hint:SetText(L["Click a box and press Ctrl+C, then paste it into a new macro. Add-ons can't make macros for you."])
    f.rows = {}
    local open = Engine.CreateGlassButton(f, 110, 22, L["Open macros"])
    open:SetPoint("BOTTOMLEFT", 12, 10)
    open:SetScript("OnClick", function()
        if InCombatLockdown and InCombatLockdown() then return end
        if ShowMacroFrame then ShowMacroFrame() end
    end)
    local close = Engine.CreateGlassButton(f, 80, 22, L["Close"])
    close:SetPoint("BOTTOMRIGHT", -12, 10)
    close:SetScript("OnClick", function() f:Hide() end)
    self.frame = f
    return f
end

local function Row(f, i)
    local r = f.rows[i]
    if r then return r end
    r = {}
    r.label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.label:SetPoint("TOPLEFT", 14, -50 - (i - 1) * CC.ROW_H)
    r.label:SetPoint("RIGHT", -14, 0)
    r.label:SetJustifyH("LEFT")
    local box = CreateFrame("EditBox", nil, f, "BackdropTemplate")
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    box:SetSize(350, 40)
    box:SetPoint("TOPLEFT", 14, -66 - (i - 1) * CC.ROW_H)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(box, 0.6) end
    box:SetTextInsets(6, 6, 4, 4)
    -- Read-only: typing puts the macro back; focus selects it all for Ctrl+C.
    box:SetScript("OnTextChanged", function(b, user) if user and b.body then b:SetText(b.body); b:HighlightText() end end)
    box:SetScript("OnEditFocusGained", function(b) b:HighlightText() end)
    box:SetScript("OnEscapePressed", function(b) b:ClearFocus() end)
    r.box = box
    f.rows[i] = r
    return r
end

function CC:Open()
    local list, cd = self:Macros()
    if #list == 0 or not cd then
        Need(self)
        return nil
    end
    local f = self:Window()
    if not f then return nil end
    for i, m in ipairs(list) do
        local r = Row(f, i)
        local label = AetherGuide:ThemeText("|cffffd966" .. m.name .. ":|r ") .. (m.what or "")
        if #m.missing > 0 then label = label .. " " .. (L["Not learned yet: %s"]):format(table.concat(m.missing, ", ")) end
        r.label:SetText(label)
        r.box.body = m.body
        r.box:SetText(m.body)
        r.label:Show(); r.box:Show()
    end
    for i = #list + 1, #f.rows do f.rows[i].label:Hide(); f.rows[i].box:Hide() end
    f:SetHeight(50 + #list * CC.ROW_H + 40)
    f:Show()
    return f
end

Engine:RegisterSlash("macros", function() CC:Open() end, L["ready macros for your class, to copy (/ag macros)"])
