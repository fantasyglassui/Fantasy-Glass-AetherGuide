-- AetherGuide/ConceptAExchange.lua
-- Concept A (development overlay 7): routes in and out, route choices, the
-- talent build picker and step notes (ConceptA.lua has the overview). Each
-- is a face on the module that owns the work; nothing here keeps data of
-- its own or sends anything.
--
--   One text window for import, export and copy text. Import: the codec
--   reads every line first (nothing is loaded), the counts show, and only a
--   second click loads and keeps them (Importer.lua, as its own window
--   does); changed text is checked again. At most 1 MiB and 100 routes; more
--   goes to the import window. Export: the active guide (or the recording)
--   as AG2 or a Lua table; a protected route isn't exported. Copy text: the
--   exact text, selected for Ctrl+C. With the Concept A dashboard on, /ag
--   import, /ag export, the route editor's share text, copy text and the
--   verification export use it (Engine.TextExchange, a nil-safe slot that
--   UI.lua and RouteEditor.lua call); with it off, nothing changes.
--   Saved imports: each one, deleted after asking and only if it is still
--   the same text.
--   Route choices (Branches.lua): the path picked in each group and the
--   others; a pick is confirmed, checked again, then set. Never by itself.
--   Talent builds (SpecPicker.lua): the specs, yours marked, the class tips;
--   a pick is confirmed and checked again. It only changes which talent the
--   talent window marks; no points are spent, and the talent window is
--   never opened from here.
--   Step notes (StepReport.lua, Feedback.lua): a reason or a rating and an
--   optional note, saved on this computer only if the step is still the one
--   shown. Nothing is sent.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not (C and C.Pages) then return end
local U = C.U
local Safe, Str, Finite = U.Safe, U.Str, U.Finite
local Pages = C.Pages

C.MAX_EXCHANGE = 1048576 -- 1 MiB of text
C.MAX_IMPORT_LINES = 100

local function AddRow(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Back(rows, key, title) AddRow(rows, L["Back"], function() C:OpenEmbedded(key, title or C.EMBED_TITLES[key]) end) end
local function Status(rows) if C.pageStatus then table.insert(rows, 1, { text = C.pageStatus }) end end
local function ValidText(v) return type(v) == "string" and #v <= C.MAX_EXCHANGE end

---------------------------------------------------------------------------
-- The text window
---------------------------------------------------------------------------
local W, H = 560, 320

function C:CloseExchange()
    local d = self.exchange
    if not d then return end
    d.box:ClearFocus()
    d.box:SetText("")
    d:Hide()
    self.exchangeMode, self.exchangePending, self.exchangeGuide, self.exchangeOutput, self.exchangeFormat = nil, nil, nil, nil, nil
end

function C:BuildExchange()
    if self.exchange then return self.exchange end
    local d = CreateFrame("Frame", "AetherGuideConceptAExchange", UIParent, "BackdropTemplate")
    self.exchange = d
    E.ApplyGlassStyle(d, 0.96)
    E.RoundGlass(d, 8)
    self:Paint(d, "root")
    U.Corners(d)
    d:SetSize(W, H)
    d:SetPoint("CENTER")
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:SetClampedToScreen(true)
    d:EnableMouse(true)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "AetherGuideConceptAExchange") end
    d.title = U.Text(d, 16, "gold", "GameFontNormalLarge")
    d.title:SetPoint("TOPLEFT", 16, -12)
    d.title:SetPoint("TOPRIGHT", -16, -12)
    d.status = U.Text(d, 12, "muted")
    d.status:SetPoint("BOTTOMLEFT", 16, 46)
    d.status:SetPoint("BOTTOMRIGHT", -16, 46)
    d.status:SetWordWrap(true)
    local scroll = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -44)
    scroll:SetPoint("BOTTOMRIGHT", -36, 74)
    d.scroll = scroll
    local box = CreateFrame("EditBox", nil, scroll)
    d.box = box
    if box.SetMultiLine then box:SetMultiLine(true) end
    box:SetFontObject(ChatFontNormal or GameFontHighlight)
    box:SetAutoFocus(false)
    box:SetMaxLetters(C.MAX_EXCHANGE)
    box:SetSize(W - 64, 190)
    scroll:SetScrollChild(box)
    box:SetScript("OnEscapePressed", function() C:CloseExchange() end)
    box:SetScript("OnTextChanged", function(self)
        local lines = Finite(Safe(self.GetNumLines, self)) or 1
        self:SetHeight(math.max(190, math.min(200000, lines * 17 + 12)))
        if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
        -- Changed text is checked again before anything is loaded.
        if C.exchangeMode == "import" and C.exchangePending and self:GetText() ~= C.exchangePending then
            C.exchangePending = nil
            d.primary:SetText(L["Check"])
            d.status:SetText(L["Paste AG1 or AG2 strings (one per line)"])
        end
    end)
    d.close = U.Button(d, L["Close"], function() C:CloseExchange() end)
    d.close:SetSize(88, 26)
    d.close:SetPoint("BOTTOMRIGHT", -12, 12)
    d.primary = U.Button(d, L["Select all"], function() C:ExchangeAction() end)
    d.primary:SetSize(150, 26)
    d.primary:SetPoint("RIGHT", d.close, "LEFT", -8, 0)
    d.secondary = U.Button(d, L["Format: AG2"], function() C:ExchangeSecondary() end)
    d.secondary:SetSize(170, 26)
    d.secondary:SetPoint("BOTTOMLEFT", 12, 12)
    d:SetScript("OnHide", function()
        d.box:ClearFocus()
        C.exchangeMode, C.exchangePending, C.exchangeGuide, C.exchangeOutput, C.exchangeFormat = nil, nil, nil, nil, nil
    end)
    d:Hide()
    return d
end

-- mode: "import", "export" or "copy". True when shown.
function C:ShowExchange(mode, title, text)
    if U.Fighting() or (mode ~= "import" and mode ~= "export" and mode ~= "copy") then return false end
    text = text or ""
    if not ValidText(text) then return false end
    local d = self:BuildExchange()
    self:CloseExchange()
    self.exchangeMode = mode
    self.exchangeOutput = mode ~= "import" and text or nil
    d.title:SetText(Str(title))
    d.status:SetText(mode == "import" and L["Paste AG1 or AG2 strings (one per line)"] or L["(Ctrl+C to copy)"])
    d.box:SetText(text)
    d.primary:SetText(mode == "import" and L["Check"] or L["Select all"])
    d.secondary:SetShown(mode ~= "copy")
    d.secondary:SetText(mode == "import" and L["Open the import window"] or L["Format: AG2"])
    self:Paint(d, "root")
    U.Corners(d)
    local sw = GetScreenWidth and Finite(Safe(GetScreenWidth)) or 1280
    local sh = GetScreenHeight and Finite(Safe(GetScreenHeight)) or 720
    d:SetScale(math.max(0.5, math.min(1, (sw - 24) / W, (sh - 24) / H)))
    d:Show()
    if d.scroll.SetVerticalScroll then d.scroll:SetVerticalScroll(0) end
    d.box:SetFocus()
    if mode ~= "import" then d.box:HighlightText() end
    return true
end

-- Import: first click checks (nothing loaded), second click loads and keeps.
function C:ExchangeAction()
    local d = self.exchange
    if U.Fighting() or not (d and d:IsShown()) then return false end
    if self.exchangeMode ~= "import" then
        -- The exact text again, selected (in case it was edited).
        if self.exchangeOutput then d.box:SetText(self.exchangeOutput); d.box:SetFocus(); d.box:HighlightText(); return true end
        return false
    end
    local v = d.box:GetText()
    if not ValidText(v) or not v:match("%S") then
        self.exchangePending = nil
        d.status:SetText(L["Paste AG1 or AG2 strings (one per line)"])
        return false
    end
    if self.exchangePending ~= v then
        local preview = C.PreviewImport(v)
        if preview.tooMany then d.status:SetText(L["More than 100 routes: use the import window for these."]); return false end
        local summary = (L["Routes that read: %d. Errors: %d."]):format(preview.valid, preview.invalid)
        if preview.valid == 0 then d.status:SetText(summary .. " " .. Str(preview.firstError)); return false end
        self.exchangePending = v
        d.primary:SetText(L["Load and keep them"])
        d.status:SetText(summary .. " " .. L["Nothing is loaded until you press Load and keep them."])
        return false
    end
    self.exchangePending = nil
    d.primary:SetText(L["Check"])
    local n, g, errs = Safe(E.ImportBulkGuideStrings, E, v, true)
    if type(n) ~= "number" or n <= 0 or type(g) ~= "table" then
        d.status:SetText(L["Error:"] .. " " .. Str(g))
        return false
    end
    -- As the import window does: the last one loaded is the one you follow.
    Safe(E.SelectGuide, E, g.id)
    d.box:SetText("")
    d.status:SetText((L["Loaded %d routes. Following: %s"]):format(n, Str(g.title)) .. ((type(errs) == "table" and #errs > 0) and ("  " .. (L["Errors: %d"]):format(#errs)) or ""))
    return true
end

-- What an import would bring, without loading anything. Pure but for the codec.
function C.PreviewImport(text)
    local out = { valid = 0, invalid = 0, lines = 0 }
    local seen = {}
    for raw in Str(text):gmatch("[^\r\n]+") do
        local line = raw:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" then
            out.lines = out.lines + 1
            if out.lines > C.MAX_IMPORT_LINES then out.tooMany = true; return out end
            local g, err = Safe(E.ParseGuideString, E, line)
            if type(g) == "table" and type(g.id) == "string" and not seen[g.id] and not Safe(E.GetGuide, E, g.id) then
                out.valid = out.valid + 1
                seen[g.id] = true
            else
                out.invalid = out.invalid + 1
                out.firstError = out.firstError or (type(g) == "table" and L["Guide ID already exists."] or Str(err))
            end
        end
    end
    return out
end

-- The route export uses: the recording, else the active guide (as /ag export).
local function ExportRoute()
    local R = E.Recorder
    if R and R.IsRecording and Safe(R.IsRecording, R) then return Safe(R.BuildGuideTable, R) end
    return Safe(E.GetActiveGuide, E)
end

function C:OpenExport()
    if U.Fighting() then return false end
    local g = ExportRoute()
    if type(g) ~= "table" then self:Notify(L["Select an active guide or record steps first."]); return false end
    if g.protected then self:Notify(L["This campaign route is protected and cannot be exported."]); return false end
    local text = Safe(E.ExportGuideToString, E, g)
    if not ValidText(text) then self:Notify(L["That route couldn't be written out."]); return false end
    if not self:ShowExchange("export", L["Export"], text) then return false end
    self.exchangeGuide, self.exchangeFormat = g, "AG2"
    return true
end

function C:ExchangeSecondary()
    if self.exchangeMode == "import" then
        -- The import window itself (for bigger batches).
        self:CloseExchange()
        self.bypassExchange = true
        if E.OpenImport then Safe(E.OpenImport) end
        self.bypassExchange = nil
        return true
    end
    local g = self.exchangeGuide
    if U.Fighting() or self.exchangeMode ~= "export" or type(g) ~= "table" or g.protected then return false end
    local fmt = self.exchangeFormat == "AG2" and "LUA" or "AG2"
    local text = Safe(fmt == "LUA" and E.ExportGuideToLua or E.ExportGuideToString, E, g)
    if not ValidText(text) then self.exchange.status:SetText(L["That route couldn't be written out."]); return false end
    self.exchangeFormat, self.exchangeOutput = fmt, text
    local d = self.exchange
    d.box:SetText(text)
    d.secondary:SetText(fmt == "LUA" and L["Format: Lua Table"] or L["Format: AG2"])
    d.box:SetFocus()
    d.box:HighlightText()
    return true
end

-- The slot UI.lua and RouteEditor.lua call. True when Concept A showed it.
E.TextExchange = function(kind, title, text)
    if C.bypassExchange or not C.Enabled() or U.Fighting() then return false end
    if kind == "import" then return C:ShowExchange("import", L["Import"], "") end
    if kind == "export" then return C:OpenExport() end
    if kind == "copy" then return C:ShowExchange("copy", title or "", text or "") end
    return false
end

---------------------------------------------------------------------------
-- Saved imports
---------------------------------------------------------------------------
C.EMBED_TITLES["@imports"] = L["Your imported routes"]
C.EMBED_TITLES["@importdelete"] = L["Your imported routes"]
C.EMBED_NATIVE["@imports"] = function() C:ExchangeSecondaryImport() end
C.EMBED_NATIVE["@importdelete"] = C.EMBED_NATIVE["@imports"]
function C:ExchangeSecondaryImport()
    if U.Fighting() then return false end
    self:Hide()
    self.bypassExchange = true
    if E.OpenImport then Safe(E.OpenImport) end
    self.bypassExchange = nil
    return true
end

Pages["@imports"] = function(rows)
    AddRow(rows, L["Import"], function() C:ShowExchange("import", L["Import"], "") end)
    AddRow(rows, L["Export"], function() C:OpenExport() end)
    local saved = E.GetSavedImports and Safe(E.GetSavedImports, E)
    local ids = {}
    if type(saved) == "table" then
        for id, v in pairs(saved) do if type(id) == "string" and type(v) == "string" then ids[#ids + 1] = id end end
    end
    table.sort(ids)
    for j = 1, math.min(#ids, C.MAX_RETAINED - 5) do
        local id = ids[j]
        local raw = saved[id]
        local g = Safe(E.GetGuide, E, id)
        AddRow(rows, Str(type(g) == "table" and g.title or id), function()
            C.importDelete = { id = id, raw = raw }
            C:OpenEmbedded("@importdelete")
        end, L["Click to delete it (you'll be asked)."])
    end
    if #ids == 0 then AddRow(rows, L["No imported routes yet."]) end
    Status(rows)
end

Pages["@importdelete"] = function(rows)
    local p = C.importDelete
    if not p then AddRow(rows, L["This page has nothing to show yet."]); Back(rows, "@imports"); return end
    local g = Safe(E.GetGuide, E, p.id)
    AddRow(rows, (L["Delete the imported route %s? It's unloaded too."]):format(Str(type(g) == "table" and g.title or p.id)))
    AddRow(rows, L["Delete"], function()
        -- Only if it's still the same saved text.
        local saved = Safe(E.GetSavedImports, E)
        if not U.Fighting() and C.importDelete == p and type(saved) == "table" and saved[p.id] == p.raw then
            Safe(E.DeleteSavedImport, E, p.id)
            C.importDelete = nil
            return C:OpenEmbedded("@imports")
        end
        C.importDelete = nil
        C:OpenEmbedded("@imports")
        C:PageFail(L["That route changed. Pick it again."])
    end)
    Back(rows, "@imports")
end

---------------------------------------------------------------------------
-- Route choices
---------------------------------------------------------------------------
C.EMBED_TITLES["@choices"] = L["Route choices"]
C.EMBED_TITLES["@choiceconfirm"] = L["Route choices"]
C.EMBED_NATIVE["@choices"] = function()
    if U.Fighting() then return end
    local g = C.choiceGuide or Safe(E.GetActiveGuide, E)
    C:Hide()
    if E.Branches and E.Branches.OpenPicker then Safe(E.Branches.OpenPicker, E.Branches, g) end
end
C.EMBED_NATIVE["@choiceconfirm"] = C.EMBED_NATIVE["@choices"]

local function OptionLabel(opt) return Str(opt.text or opt.label or opt.id) end

Pages["@choices"] = function(rows)
    local B = E.Branches
    local g = Safe(E.GetActiveGuide, E)
    C.choiceGuide = g
    if not (B and g and type(g.choices) == "table" and #g.choices > 0) then AddRow(rows, L["this guide has no choices to make."]); return end
    for i = 1, math.min(#g.choices, 50) do
        local group = g.choices[i]
        if type(group) == "table" and type(group.group) == "string" and type(group.options) == "table" then
            AddRow(rows, Str(group.text or group.question or group.group))
            local current = Safe(B.GetChoice, B, g, group)
            for j = 1, math.min(#group.options, 50) do
                local opt = group.options[j]
                if type(opt) == "table" and type(opt.id) == "string" then
                    local label = OptionLabel(opt)
                    if current == opt.id then
                        AddRow(rows, "  " .. label .. "  ·  " .. L["your path"])
                    else
                        AddRow(rows, "  " .. label, function()
                            C.pendingChoice = { guide = g, group = group, groupKey = group.group, option = opt, id = opt.id, label = label }
                            C:OpenEmbedded("@choiceconfirm")
                        end, label)
                    end
                end
            end
        end
    end
    Status(rows)
end

Pages["@choiceconfirm"] = function(rows)
    local p = C.pendingChoice
    if not p then AddRow(rows, L["This page has nothing to show yet."]); Back(rows, "@choices"); return end
    AddRow(rows, (L["Take the path %s? Your place on the path you leave is kept."]):format(p.label))
    AddRow(rows, L["Take this path"], function()
        local B = E.Branches
        local g = Safe(E.GetActiveGuide, E)
        local same = false
        -- The same guide, group, option and label as shown.
        if g == p.guide and type(g.choices) == "table" then
            for _, group in ipairs(g.choices) do
                if group == p.group and group.group == p.groupKey and type(group.options) == "table" then
                    for _, opt in ipairs(group.options) do
                        if opt == p.option and opt.id == p.id and OptionLabel(opt) == p.label then same = true end
                    end
                end
            end
        end
        if same and not U.Fighting() and C.pendingChoice == p and B then
            Safe(B.SetChoice, B, g, p.groupKey, p.id)
            C.pendingChoice = nil
            return C:OpenEmbedded("@choices")
        end
        C.pendingChoice = nil
        C:OpenEmbedded("@choices")
        C:PageFail(L["That choice changed. Pick it again."])
    end)
    Back(rows, "@choices")
end

---------------------------------------------------------------------------
-- Talent builds
---------------------------------------------------------------------------
C.EMBED_TITLES["@specs"] = L["Pick your spec"]
C.EMBED_TITLES["@specconfirm"] = L["Pick your spec"]
C.EMBED_NATIVE["@specs"] = function()
    if U.Fighting() then return end
    C:Hide()
    -- AetherGuide's own picker window (not the game's talent window).
    if E.SpecPicker and E.SpecPicker.Open then Safe(E.SpecPicker.Open, E.SpecPicker) end
end
C.EMBED_NATIVE["@specconfirm"] = C.EMBED_NATIVE["@specs"]

local function Specs()
    local SPK = E.SpecPicker
    local list = SPK and SPK.Rows and Safe(SPK.Rows, SPK, true)
    if type(list) ~= "table" then return nil end
    local yours
    for _, r in ipairs(list) do if type(r) == "table" and r.yours then yours = r.id end end
    return list, yours
end

local function Spec(list, id)
    for _, r in ipairs(list or {}) do if type(r) == "table" and r.id == id then return r end end
    return nil
end

local HINT = L["Your talent window marks the next talent for the spec you pick. It never spends points for you."]

Pages["@specs"] = function(rows)
    local list, yours = Specs()
    AddRow(rows, HINT, nil, HINT)
    if not list or #list == 0 then AddRow(rows, L["the talent builds for your class come with the Dungeons and classes pack."]); return end
    for j = 1, math.min(#list, 40) do
        local r = list[j]
        if type(r) == "table" and type(r.id) == "string" then
            local name = Str(r.name or r.id)
            local text = name .. (r.role and ("  ·  " .. Str(r.role)) or "") .. (r.yours and ("  ·  " .. L["yours"]) or "")
            AddRow(rows, text, function()
                C.pendingSpec = { id = r.id, name = name, yours = yours }
                C:OpenEmbedded("@specconfirm")
            end, Str(r.desc) ~= "" and Str(r.desc) or nil)
        end
    end
    Status(rows)
end

Pages["@specconfirm"] = function(rows)
    local SPK = E.SpecPicker
    local p = C.pendingSpec
    local list, yours = Specs()
    local r = p and Spec(list, p.id)
    if not (p and r and yours == p.yours and Str(r.name or r.id) == p.name) then
        AddRow(rows, L["That spec changed. Pick it again."])
        Back(rows, "@specs")
        return
    end
    AddRow(rows, p.name)
    local advice = SPK.AdviceText and Safe(SPK.AdviceText, SPK, p.id)
    if type(advice) == "string" then
        local n = 0
        for line in advice:gmatch("[^\r\n]+") do
            n = n + 1
            if n > 40 then break end
            AddRow(rows, Str(line), nil, Str(line))
        end
    end
    AddRow(rows, HINT, nil, HINT)
    AddRow(rows, L["Pick this spec"], function()
        local nowList, nowYours = Specs()
        local nowSpec = Spec(nowList, p.id)
        if nowSpec and nowYours == p.yours and Str(nowSpec.name or nowSpec.id) == p.name and C.pendingSpec == p and not U.Fighting() then
            -- The talent window only marks the next talent; no points are spent.
            Safe(SPK.Choose, SPK, p.id, true)
            C.pendingSpec = nil
            return C:OpenEmbedded("@specs")
        end
        C.pendingSpec = nil
        C:OpenEmbedded("@specs")
        C:PageFail(L["That spec changed. Pick it again."])
    end)
    Back(rows, "@specs")
end

---------------------------------------------------------------------------
-- Step notes
---------------------------------------------------------------------------
C.EMBED_TITLES["@reportnote"] = L["Report this step"]
C.EMBED_TITLES["@feedbacknote"] = L["How was this step?"]
C.EMBED_TITLES["@notewrite"] = L["Report this step"]
C.EMBED_NATIVE["@reportnote"] = function() if not U.Fighting() then C:Hide(); if E.StepReport and E.StepReport.Open then Safe(E.StepReport.Open, E.StepReport) end end end
C.EMBED_NATIVE["@feedbacknote"] = function() if not U.Fighting() then C:Hide(); if E.Feedback and E.Feedback.Open then Safe(E.Feedback.Open, E.Feedback) end end end
C.EMBED_NATIVE["@notewrite"] = C.EMBED_NATIVE["@reportnote"]

-- The step a note is about, to check it's unchanged when saving.
local function Target()
    local step, i, g = Safe(E.GetActiveStep, E)
    if type(step) ~= "table" or type(g) ~= "table" then return nil end
    return { step = step, index = i, guide = g, note = step.note, action = step.action, quest = step.questId }
end
local function SameTarget(t)
    local now = Target()
    return t and now and now.step == t.step and now.index == t.index and now.guide == t.guide
        and now.note == t.note and now.action == t.action and now.quest == t.quest or false
end
C.SameNoteTarget = SameTarget

function C:OpenNotes(kind)
    if U.Fighting() then return false end
    local t = Target()
    if not t then self:Notify(L["there's no step to report. Pick a guide first."]); return false end
    self.noteTarget, self.noteKind = t, kind
    return self:OpenEmbedded(kind == "feedback" and "@feedbacknote" or "@reportnote")
end

local function Choice(rows, kind, reason, label)
    AddRow(rows, label, function()
        if not SameTarget(C.noteTarget) then return C:PageFail(L["That step changed. Pick it again."]) end
        C.noteChoice = { kind = kind, reason = reason, label = label, target = C.noteTarget }
        C:OpenEmbedded("@notewrite", kind == "feedback" and L["How was this step?"] or L["Report this step"])
    end)
end

local function NoteHead(rows)
    local t = C.noteTarget
    if not SameTarget(t) then AddRow(rows, L["That step changed. Pick it again."]); return false end
    AddRow(rows, Str(t.guide.title or t.guide.id) .. "  ·  " .. tostring(t.index))
    local d = C.Describe and C.Describe(t.step) or ""
    if d ~= "" then AddRow(rows, d, nil, d) end
    return true
end

Pages["@reportnote"] = function(rows)
    if NoteHead(rows) then
        local SR = E.StepReport
        for _, r in ipairs(SR and type(SR.REASONS) == "table" and SR.REASONS or {}) do
            if type(r) == "table" and type(r.key) == "string" and type(r.label) == "string" then Choice(rows, "report", r.key, L[r.label]) end
        end
        AddRow(rows, L["What's wrong? Saved on this computer. Nothing is sent."])
    end
    Status(rows)
end

Pages["@feedbacknote"] = function(rows)
    if NoteHead(rows) then
        Choice(rows, "feedback", "great", L["Great"])
        Choice(rows, "feedback", "bad", L["Bad"])
        AddRow(rows, L["What's wrong? Saved on this computer. Nothing is sent."])
    end
    Status(rows)
end

Pages["@notewrite"] = function(rows)
    local c = C.noteChoice
    if not (c and NoteHead(rows)) then Back(rows, "@reportnote"); return end
    AddRow(rows, c.label)
    AddRow(rows, L["A note is optional (up to 140 letters). Then Save; nothing is sent."])
    Back(rows, c.kind == "feedback" and "@feedbacknote" or "@reportnote")
    Status(rows)
end

C.INPUT_PAGES["@notewrite"] = { label = L["Save"], submit = function(text)
    local c = C.noteChoice
    if not (c and SameTarget(c.target)) then return C:PageFail(L["That step changed. Pick it again."]) end
    local M = c.kind == "feedback" and E.Feedback or E.StepReport
    if not M then return C:PageFail(L["That tool isn't in this version."]) end
    if #text > (M.MAX_NOTE or 140) then return C:PageFail(L["A note is optional (up to 140 letters). Then Save; nothing is sent."]) end
    local entry, why
    if c.kind == "feedback" then entry, why = Safe(M.Rate, M, c.reason, text) else entry, why = Safe(M.Save, M, c.reason, text) end
    if type(entry) ~= "table" then return C:PageFail(nil) end
    -- The module's own message (saved here; nothing sent).
    Safe(M.Saved, M, entry, why)
    C.noteChoice, C.noteTarget = nil, nil
    C:Notify(L["Saved on this computer. Nothing was sent."])
    C:CloseEmbedded()
    return true
end }

-- Closing Concept A drops pending choices and the text window.
local hide = C.Hide
function C:Hide()
    self.pendingChoice, self.importDelete, self.pendingSpec, self.noteChoice = nil, nil, nil, nil
    self:CloseExchange()
    return hide(self)
end

E:RegisterCallback("SETTING_CHANGED", function(key)
    if key == "conceptADashboard" and not C.Enabled() then C:CloseExchange() end
end)
