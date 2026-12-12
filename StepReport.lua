-- AetherGuide/StepReport.lua
-- "This step is wrong": a small button on the tracker's Back/Skip/Steps row
-- opens a little window with a few quick reasons and an optional note. The
-- report is saved on this computer (account-wide, the newest 200) with the
-- step, where you stood and your character, so you can paste them to us:
--   /ag report         how many are saved
--   /ag report show    all of them as text to copy (Ctrl+A, Ctrl+C), with a
--                      link that opens a GitHub issue with them filled in
--   /ag report clear   delete them (asks again first)
--   /ag report pace    your pace log (PaceLog.lua), as text to copy
--   /ag report errors  AetherGuide's own Lua errors (ErrorCatch.lua), kept
--                      in the same list; clear deletes just those
--   /ag report export | triage | evidence | fix ...   9.0 (GuideReliability.lua):
--                      plain lines to send, your reports by step, what backs
--                      the step, and a preview of a correction
-- Nothing is ever sent by itself.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local SR = {}
Engine.StepReport = SR
SR.MAX = 200
SR.MAX_NOTE = 140
SR.MAX_TEXT = 200
SR.CONFIRM_SECONDS = 30

SR.REASONS = {
    { key = "place", label = "Wrong place" },
    { key = "offered", label = "Quest not offered" },
    { key = "cant", label = "Already done / can't do" },
    { key = "order", label = "Wrong order" },
    { key = "text", label = "Text is wrong" },
    { key = "other", label = "Other" },
}
local reasonByKey = {}
for _, r in ipairs(SR.REASONS) do reasonByKey[r.key] = r end

local function Now() return (time and time()) or os.time() end

function SR.List()
    if not AetherGuideDB then return {} end
    if type(AetherGuideDB.reports) ~= "table" then AetherGuideDB.reports = {} end
    return AetherGuideDB.reports
end

-- One line of plain text: no colour codes, no line breaks, no pipes.
local function Clean(s, max)
    if s == nil then return nil end
    s = tostring(s)
    if Engine.PlainText then s = Engine.PlainText(s) end
    s = s:gsub("|", " "):gsub("[\r\n\t]+", " "):gsub("%s%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if max and #s > max then s = s:sub(1, max) end
    return s ~= "" and s or nil
end
SR.Clean = Clean

local function Round1(v)
    v = tonumber(v)
    if not v then return nil end
    return math.floor(v * 10 + 0.5) / 10
end

-- Where the player stands and who they are. Every value read from the game
-- goes through Engine.Plain, so a hidden ("secret") value is left out.
function SR.Where()
    local w = {}
    local mapId = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    if type(mapId) == "number" then
        w.map = mapId
        local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapId, "player")
        if pos then
            local px, py = Plain(pos.x), Plain(pos.y)
            if type(px) == "number" and type(py) == "number" then
                w.x, w.y = Round1(px * 100), Round1(py * 100)
            end
        end
    end
    w.zone = Clean(GetZoneText and Plain(GetZoneText()), 60)
    w.subzone = Clean(GetSubZoneText and Plain(GetSubZoneText()), 60)
    local level = UnitLevel and Plain(UnitLevel("player"))
    w.level = type(level) == "number" and level or nil
    if UnitRace then
        local _, race = UnitRace("player")
        w.race = Clean(Plain(race), 30)
    end
    if UnitClass then
        local _, class = UnitClass("player")
        w.class = Clean(Plain(class), 30)
    end
    w.faction = Clean(UnitFactionGroup and Plain(UnitFactionGroup("player")), 20)
    return w
end

-- Save a report about the step in focus. Returns the entry, or nil and why
-- ("nostep" or "reason").
function SR:Save(reason, note)
    if not reasonByKey[reason] then return nil, "reason" end
    local step, idx, guide = Engine:GetActiveStep()
    if not (step and guide) then return nil, "nostep" end
    local w = self.Where()
    local entry = {
        at = Now(),
        version = Engine.PRODUCT_VERSION,
        guide = guide.id,
        title = Clean(guide.title, 80),
        step = idx,
        stepId = type(step.stepId) == "string" and step.stepId or nil,
        questId = tonumber(step.questId),
        action = step.action and tostring(step.action) or nil,
        text = Clean(step.note, self.MAX_TEXT),
        map = w.map, x = w.x, y = w.y, zone = w.zone, subzone = w.subzone,
        level = w.level, race = w.race, class = w.class, faction = w.faction,
        reason = reason,
        note = Clean(note, self.MAX_NOTE),
    }
    -- 9.0 (9102, 9104): the step's stable id (the guide manifest's), the game
    -- build, why the step is where it is, and a small fixture to replay it.
    local GR = Engine.GuideReliability
    if GR then
        entry.sid = GR.StepId(guide, idx)
        entry.build = GR.ClientBuild()
        if Engine.Why and Engine.Why.Explain then
            local ok, _, reasons = pcall(Engine.Why.Explain, Engine.Why, guide, idx)
            if ok and type(reasons) == "table" then entry.why = Clean(table.concat(reasons, " "), GR.MAX_WHY) end
        end
        local ok, fx = pcall(GR.Fixture, guide, idx)
        if ok and type(fx) == "table" then entry.fixture = fx end
    end
    local list = self.List()
    list[#list + 1] = entry
    while #list > self.MAX do table.remove(list, 1) end
    return entry
end

local function Stamp(t)
    local fmt = date or os.date
    return t and fmt("%Y-%m-%d %H:%M", t) or "?"
end

-- One report as one line, short enough to paste into a chat.
function SR.Line(e, n)
    if e.kind == "error" and Engine.ErrorCatch then return Engine.ErrorCatch.Line(e, n) end
    local parts = {}
    local head = ("#%d %s v%s [%s]"):format(n or 0, Stamp(e.at), tostring(e.version or "?"), tostring(e.reason or "?"))
    parts[1] = head
    local step = ("%s step %s"):format(tostring(e.guide or "?"), tostring(e.step or "?"))
    if e.stepId then step = step .. " id=" .. e.stepId end
    if e.action then step = step .. " " .. e.action end
    if e.questId then step = step .. " q" .. e.questId end
    if e.title then step = step .. (" (%s)"):format(e.title) end
    parts[#parts + 1] = step
    local where = "map " .. tostring(e.map or "?")
    if e.x and e.y then where = where .. (" %.1f,%.1f"):format(e.x, e.y) end
    local place = e.zone or ""
    if e.subzone and e.subzone ~= e.zone then place = place ~= "" and (place .. " / " .. e.subzone) or e.subzone end
    if place ~= "" then where = where .. " " .. place end
    parts[#parts + 1] = where
    parts[#parts + 1] = ("L%s %s %s %s"):format(tostring(e.level or "?"), tostring(e.race or "?"),
        tostring(e.class or "?"), tostring(e.faction or "?"))
    if e.note then parts[#parts + 1] = "note: " .. e.note end
    if e.text then parts[#parts + 1] = "step: " .. e.text end
    return table.concat(parts, " | ")
end

function SR:CopyText()
    local list = self.List()
    local lines = { ("AetherGuide step reports (%d), v%s"):format(#list, tostring(Engine.PRODUCT_VERSION or "?")) }
    for i, e in ipairs(list) do lines[#lines + 1] = SR.Line(e, i) end
    return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- A link to send them: a new issue on the add-on's public GitHub page, with
-- the reports filled in. Long lists are cut (newest kept) so the link stays
-- short enough for every browser; the link says how many it holds.
---------------------------------------------------------------------------
SR.ISSUE_URL = "https://github.com/fantasyglassui/Fantasy-Glass-AetherGuide/issues/new"
SR.MAX_URL = 6000
-- The website's Corrections page takes the same reports without a GitHub account.
SR.CORRECTIONS_URL = "https://aetherguide.fantasyglassui.com/corrections/"

-- Percent-encode everything but the unreserved characters (RFC 3986).
function SR.Encode(s)
    return (tostring(s or ""):gsub("[^%w%-%._~]", function(c) return ("%%%02X"):format(c:byte()) end))
end

local function IssueTitle(n)
    return ("Step reports (%d), v%s"):format(n, tostring(Engine.PRODUCT_VERSION or "?"))
end

-- The issue's text: the same shape as .github/ISSUE_TEMPLATE/step_report.md.
function SR.IssueBody(lines, total)
    local out = {
        "**Step reports from AetherGuide**",
        "",
        ("AetherGuide v%s, %d of %d saved reports."):format(tostring(Engine.PRODUCT_VERSION or "?"), #lines, total),
        "",
        "```",
    }
    for _, l in ipairs(lines) do out[#out + 1] = l end
    out[#out + 1] = "```"
    out[#out + 1] = ""
    out[#out + 1] = "**Anything else?**"
    out[#out + 1] = ""
    return table.concat(out, "\n")
end

-- The link, and how many reports it holds (newest first until it's full).
function SR:IssueURL()
    local list = self.List()
    local lines, n = {}, 0
    local function Build(ls, count)
        return self.ISSUE_URL .. "?title=" .. SR.Encode(IssueTitle(count)) .. "&body=" .. SR.Encode(SR.IssueBody(ls, #list))
    end
    local url = Build(lines, 0)
    for i = #list, 1, -1 do
        local try = { SR.Line(list[i], i) }
        for _, l in ipairs(lines) do try[#try + 1] = l end
        local longer = Build(try, #try)
        if #longer > self.MAX_URL then break end
        lines, url, n = try, longer, #try
    end
    return url, n, #list
end

-- What /ag report show gives you: the link first, then the reports.
function SR:ShowText()
    local url, n, total = self:IssueURL()
    if total == 0 then return self:CopyText() end
    return (L["Copy this link into your browser to send these reports (%d of %d in the link):"]):format(n, total)
        .. "\n" .. url .. "\n\n"
        .. (L["No GitHub account? Paste the reports below on the Corrections page: %s"]):format(self.CORRECTIONS_URL)
        .. "\n\n" .. self:CopyText()
end

function SR:Clear()
    if AetherGuideDB then AetherGuideDB.reports = nil end
    self.clearAsked = nil
end

local function Say(text) AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
SR.Say = Say

function SR:Saved(entry, why)
    if not entry then
        Say(why == "nostep" and L["there's no step to report. Pick a guide first."] or L["pick a reason first."])
        return
    end
    Say((L["step reported (%d saved). Type /ag report show to copy them for us. Nothing is sent by itself."]):format(#self.List()))
end

---------------------------------------------------------------------------
-- The little window
---------------------------------------------------------------------------
function SR:Window()
    if self.frame then return self.frame end
    if not (CreateFrame and UIParent and Engine.CreateGlassButton) then return nil end
    local f = CreateFrame("Frame", "AetherGuideStepReport", UIParent, "BackdropTemplate")
    f:SetSize(300, 168)
    f:SetPoint("CENTER", 0, 120)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(f, 0.95) end
    if Engine.RoundGlass then Engine.RoundGlass(f, 10) end
    f:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideStepReport") end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText(L["Report this step"])
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 12, -28)
    hint:SetPoint("RIGHT", -12, 0)
    hint:SetJustifyH("LEFT")
    hint:SetText(L["What's wrong? Saved on this computer. Nothing is sent."])
    f.hint = hint

    f.pills = {}
    local function Pick(key)
        f.reason = key
        for _, p in ipairs(f.pills) do
            if p.sel then p.sel:SetShown(p.key == key) end
        end
    end
    f.Pick = Pick
    for i, r in ipairs(self.REASONS) do
        local p = Engine.CreateGlassButton(f, 88, 22, L[r.label])
        if Engine.RoundGlass then Engine.RoundGlass(p, "pill", true) end
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        p:SetPoint("TOPLEFT", 10 + col * 94, -48 - row * 26)
        p.key = r.key
        if p.CreateTexture then
            p.sel = p:CreateTexture(nil, "ARTWORK")
            p.sel:SetAllPoints()
            Engine:Tint(p.sel, "SetColorTexture", "highlight", 0.35)
            p.sel:Hide()
        end
        p:SetScript("OnClick", function() Pick(r.key) end)
        f.pills[i] = p
    end

    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(270, 20)
    box:SetPoint("TOPLEFT", 16, -104)
    box:SetAutoFocus(false)
    box:SetMaxLetters(self.MAX_NOTE)
    box:SetScript("OnEscapePressed", function(b) b:ClearFocus(); f:Hide() end)
    f.box = box

    local save = Engine.CreateGlassButton(f, 90, 22, L["Save"])
    save:SetPoint("BOTTOMRIGHT", -12, 10)
    if Engine.StylePrimary then Engine.StylePrimary(save) end
    local function DoSave()
        local entry, why = SR:Save(f.reason, box:GetText())
        if not entry and why == "reason" then
            hint:SetText(L["pick a reason first."])
            return
        end
        SR:Saved(entry, why)
        f:Hide()
    end
    save:SetScript("OnClick", DoSave)
    box:SetScript("OnEnterPressed", function(b) b:ClearFocus(); DoSave() end)
    local cancel = Engine.CreateGlassButton(f, 80, 22, L["Cancel"])
    cancel:SetPoint("RIGHT", save, "LEFT", -6, 0)
    cancel:SetScript("OnClick", function() f:Hide() end)
    f.save, f.cancel = save, cancel
    self.frame = f
    return f
end

function SR:Open()
    local step = Engine:GetActiveStep()
    if not step then Say(L["there's no step to report. Pick a guide first."]); return nil end
    local f = self:Window()
    if not f then return nil end
    f.Pick(nil)
    f.box:SetText("")
    f.hint:SetText(L["What's wrong? Saved on this computer. Nothing is sent."])
    f:Show()
    return f
end

---------------------------------------------------------------------------
-- The tracker button: a small note icon after Back, Skip, Steps.
---------------------------------------------------------------------------
SR.BUTTON_W = 22
function SR:CreateButton()
    if self.button then return self.button end
    local parts = Engine.trackerParts
    local steps = parts and parts.stepsButton
    if not (steps and parts.frame and Engine.CreateGlassButton) then return nil end
    -- A child of the Steps button, so compact mode hides it with the row.
    local btn = Engine.CreateGlassButton(steps, self.BUTTON_W, 22, "")
    if Engine.RoundGlass then Engine.RoundGlass(btn, "pill", true) end
    btn:SetPoint("LEFT", steps, "RIGHT", 4, 0)
    if btn.CreateTexture then
        local icon = btn:CreateTexture(nil, "OVERLAY")
        icon:SetSize(14, 14)
        icon:SetPoint("CENTER")
        icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
        icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
        btn.icon = icon
    end
    btn:SetScript("OnClick", function() SR:Open() end)
    btn:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:SetText(L["Report this step"])
        GameTooltip:AddLine(L["Something wrong with this step? Pick a reason; it's saved for you to send us."], 0.9, 0.9, 0.9, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Make room: the row's three buttons share what's left after this one.
    local frame = parts.frame
    local function Size()
        local w = math.floor(((frame:GetWidth() or 392) - 10 - 24 - 12 - self.BUTTON_W - 4) / 3)
        if w < 40 then w = 40 end
        for _, b in ipairs({ parts.prevButton, parts.skipButton, steps }) do
            if b and b.SetWidth then b:SetWidth(w) end
        end
    end
    if frame.HookScript then frame:HookScript("OnSizeChanged", Size) end
    Size()
    self.button = btn
    return btn
end

---------------------------------------------------------------------------
-- /ag report
---------------------------------------------------------------------------
function SR:Slash(rest)
    local word, more = (rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    local raw = more or ""
    more = (more or ""):lower()
    local n = #self.List()
    local EC = Engine.ErrorCatch
    if word == "" then
        local errors = EC and #EC:List() or 0
        Say((L["%d step reports saved. /ag report show to copy them, /ag report clear to delete them."]):format(n - errors))
        if errors > 0 then Say((L["%d AetherGuide errors saved too. /ag report errors shows them."]):format(errors)) end
    elseif word == "errors" and EC then
        if more == "clear" then
            EC:Clear()
            Say(L["saved errors deleted."])
        elseif #EC:List() == 0 then
            Say(L["no AetherGuide errors saved."])
        elseif Engine.OpenCopyText then
            Engine.OpenCopyText(L["AetherGuide errors"], EC:CopyText())
        end
    elseif word == "show" then
        if Engine.OpenCopyText then Engine.OpenCopyText(L["Step reports"], self:ShowText()) end
    elseif word == "clear" then
        local now = Now()
        if more == "yes" or (self.clearAsked and now - self.clearAsked <= self.CONFIRM_SECONDS) then
            self:Clear()
            Say(L["step reports deleted."])
        else
            self.clearAsked = now
            Say((L["delete all %d step reports? Type /ag report clear again to confirm."]):format(n))
        end
    elseif Engine.GuideReliability and Engine.GuideReliability:Slash(word, raw) then
        return
    elseif word == "pace" then
        local PL = Engine.PaceLog
        if not PL then return end
        if more == "clear" then
            PL:Clear()
            Say(L["pace log deleted."])
        elseif Engine.OpenCopyText then
            Engine.OpenCopyText(L["Pace log"], PL:CopyText())
        end
    else
        Say(L["try /ag report, show, export, triage, evidence, fix, clear, pace or errors."])
    end
end

Engine:RegisterSlash("report", function(rest) SR:Slash(rest) end,
    L["report a wrong step; show, export, triage, evidence, fix, clear, or pace for your pace log (saved here, never sent)"])

if not SR:CreateButton() then
    Engine:RegisterCallback("ENGINE_READY", function() SR:CreateButton() end)
end
