-- AetherGuide/ConceptAExchange.lua
-- Concept A (development overlay 7): routes in and out and step notes
-- (ConceptA.lua has the overview). Each is a face on the module that owns
-- the work; nothing here keeps data of its own or sends anything.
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
--   (The pages for saved imports, route choices and talent builds were
--   only reached from the retired Concept A window and went with it,
--   10-110: the import window, Branches.lua and SpecPicker.lua have their own.)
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
    if E.StudioDesk then E.StudioDesk.shelf.pasting=nil end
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
    local shelf=E.StudioDesk and E.StudioDesk.shelf
    if shelf and shelf.pasting then
        local ok,why=shelf:Stage(v)
        if not ok then d.status:SetText(why or L["Review unavailable."]);return false end
        self:CloseExchange()
        E.StudioDesk:Show("shelfReview")
        return true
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
    if shelf and not shelf:BulkCheck(v) then
        d.status:SetText(L["Check each guide in Community Library. No routes were added."])
        return false
    end
    local n, g, errs = Safe(E.ImportBulkGuideStrings, E, v, true)
    if type(n) ~= "number" or n <= 0 or type(g) ~= "table" then
        d.status:SetText(L["Error:"] .. " " .. Str(g))
        return false
    end
    -- Importing never selects a replacement for the active route.
    d.box:SetText("")
    d.status:SetText((L["Kept %d routes. Last copy   /   %s"]):format(n, Str(g.title)) .. ((type(errs) == "table" and #errs > 0) and ("  " .. (L["Errors: %d"]):format(#errs)) or ""))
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
