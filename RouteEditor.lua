-- AetherGuide/RouteEditor.lua
-- Make your own routes: a small in-game editor for routes you recorded,
-- imported or started from scratch (list the steps, change a step's type,
-- quest and note, set its place from where you stand, move, delete, add),
-- and sharing them: the AG2 text that /ag import reads, or straight to your
-- group or guild (they're asked before anything is added).
--
-- Saved routes are kept as AG2 text in AetherGuideDB.importedGuides, the same
-- place imports live, so the import window can list and delete them too.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine or not Engine.ExportGuideToString then return end
local L = Engine.L

local Editor = {}
Engine.RouteEditor = Editor

-- Step types the AG2 text keeps everything for.
Editor.ACTIONS = { "ACCEPT", "COMPLETE", "TURNIN", "TRAVEL", "FLY", "HEARTH", "TRAIN", "CHECKLIST", "ENCHANT", "BOSS" }
local ACTION_OK = {}
for _, a in ipairs(Editor.ACTIONS) do ACTION_OK[a] = true end

local ACTION_NAMES = { ACCEPT = L["ACCEPT"], COMPLETE = L["COMPLETE"], TURNIN = L["TURN IN"], TRAVEL = L["TRAVEL"],
    FLY = L["FLIGHT PATH"], HEARTH = L["HEARTH"], TRAIN = L["TRAIN"] }
function Editor.ActionName(a) return ACTION_NAMES[a] or tostring(a or "?") end

Editor.work = nil   -- the route being edited (a copy; nothing changes until Save)
Editor.sel = nil    -- selected step index
Editor.dirty = false

Engine:RegisterSetting({
    key = "routeOffers", section = "party",
    label = "Route offers from other players",
    tooltip = "Let group and guild members offer you routes they made. You're always asked before a route is added.",
    default = true,
})

local function Saved()
    if not AetherGuideDB then return {}, {} end
    AetherGuideDB.importedGuides = AetherGuideDB.importedGuides or {}
    AetherGuideDB.recordedGuides = AetherGuideDB.recordedGuides or {}
    return AetherGuideDB.importedGuides, AetherGuideDB.recordedGuides
end

-- A route this player owns (made, recorded or imported), not one from a pack.
function Editor:IsOwn(id)
    local imported, recorded = Saved()
    return imported[id] ~= nil or recorded[id] ~= nil
end

-- An id no other route uses: letters, digits and _ only.
function Editor:UniqueId(base)
    base = tostring(base or "my_route"):gsub("[^%w_]", "_")
    if base == "" then base = "my_route" end
    local imported, recorded = Saved()
    local id, n = base, 1
    while Engine:GetGuide(id) or imported[id] or recorded[id] do
        n = n + 1
        id = base .. "_" .. n
    end
    return id
end

local function PlayerPlace()
    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not mapId then return nil end
    local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapId, "player")
    if not pos then return nil end
    local x = tonumber(("%.1f"):format((pos.x or 0) * 100))
    local y = tonumber(("%.1f"):format((pos.y or 0) * 100))
    return mapId, x, y
end

local function CopyStep(s) return Engine:CopyRouteData(s) end

-- Start editing a route. With no id, start a new, empty one. A route from a
-- pack is copied (the copy is yours; the pack's route is left alone).
function Editor:Begin(id)
    if id == nil then
        local lvl = UnitLevel and UnitLevel("player") or 1
        self.work = {
            id = self:UniqueId("my_" .. tostring(time and time() or os.time())),
            title = L["My route"],
            category = L["My Routes"],
            faction = UnitFactionGroup and UnitFactionGroup("player") or "Both",
            minLevel = lvl, maxLevel = math.min(60, lvl + 5),
            steps = {},
        }
        self.originalId, self.sel, self.dirty, self.copyOf = nil, nil, true, nil
        return self.work
    end
    local guide = Engine:GetGuide(id)
    if not guide then return nil, L["That route isn't loaded."] end
    if guide.protected then return nil, L["This route is protected and can't be edited. You can still make your own."] end
    local work
    if self:IsOwn(id) then
        work = Engine:CopyRouteData(guide)
        self.originalId, self.dirty, self.copyOf = id, false, nil
    else
        work = self:CopyOf(guide)
        self.originalId, self.dirty, self.copyOf = nil, true, guide.id
    end
    self.work = work
    self.sel = #work.steps > 0 and 1 or nil
    return work
end

-- Your own copy of a route that isn't yours (a pack's): a new id, "(my
-- copy)" on the title, in My Routes. The route itself is left alone.
function Editor:CopyOf(guide)
    if type(guide) ~= "table" then return nil, L["That route isn't loaded."] end
    if guide.protected then return nil, L["This route is protected and can't be edited. You can still make your own."] end
    local work = Engine:CopyRouteData(guide)
    work.id = self:UniqueId("my_" .. guide.id)
    work.title = L["%s (my copy)"]:format(guide.title)
    work.category = L["My Routes"]
    return work
end

function Editor:Step(i) return self.work and self.work.steps[i or self.sel or 0] end

local function Touch(self)
    self.dirty=true
    local d=Engine.StudioDesk
    if d and d:Attached() then return d:Capture() end
    return true
end

-- Undo for the list: adding, deleting and moving steps can be taken back
-- (the last UNDO_MAX of them, for the route being edited).
Editor.UNDO_MAX = 30
local function Remember(self)
    if not self.work then return end
    if self.undoOf ~= self.work then self.undoOf, self.undoStack = self.work, {} end
    local copy = {}
    for i, st in ipairs(self.work.steps) do copy[i] = st end
    table.insert(self.undoStack, { steps = copy, sel = self.sel })
    while #self.undoStack > Editor.UNDO_MAX do table.remove(self.undoStack, 1) end
end

-- Take back the last add, delete or move. Returns true, or false and why.
function Editor:Undo()
    if Engine.StudioDesk and Engine.StudioDesk:Attached() then return Engine.StudioDesk:Undo() end
    if not self.work or self.undoOf ~= self.work or not self.undoStack or #self.undoStack == 0 then
        return false, L["Nothing to undo."]
    end
    local last = table.remove(self.undoStack)
    local steps = self.work.steps
    for i = #steps, 1, -1 do steps[i] = nil end
    for i, st in ipairs(last.steps) do steps[i] = st end
    self.sel = last.sel and math.min(last.sel, #steps) or nil
    if self.sel == 0 then self.sel = nil end
    Touch(self)
    return true
end

-- Add a step at the player's spot, after step `after` (default: the
-- selected one, or the end). Returns its index.
function Editor:Add(after)
    if not self.work then return nil end
    local steps = self.work.steps
    after = after or self.sel or #steps
    after = math.max(0, math.min(after, #steps))
    local mapId, x, y = PlayerPlace()
    local step = { action = "TRAVEL", questId = 0, zoneMapId = mapId or 0, x = x or 0, y = y or 0, note = nil }
    -- A new step after a quest step is usually about the same quest.
    local prev = steps[after]
    if prev and prev.questId and prev.questId > 0 and prev.action ~= "TURNIN" then
        step.questId = prev.questId
    end
    Remember(self)
    table.insert(steps, after + 1, step)
    self.sel = after + 1
    Touch(self)
    return self.sel
end

-- Delete step i (default the selected one). The selection stays on the same
-- step unless that is the one that went.
function Editor:Delete(i)
    i = i or self.sel
    local steps = self.work and self.work.steps
    if not steps or not steps[i] then return false end
    Remember(self)
    table.remove(steps, i)
    if #steps == 0 then self.sel = nil
    elseif not self.sel or self.sel == i then self.sel = math.min(i, #steps)
    elseif self.sel > i then self.sel = self.sel - 1 end
    Touch(self)
    return true
end

-- Index of a step table in the list, or nil.
local function IndexOf(steps, step)
    for i, st in ipairs(steps) do if st == step then return i end end
end

-- Move step i up (-1) or down (+1). The selection stays on the step it was on.
function Editor:Move(i, delta)
    i = i or self.sel
    local steps = self.work and self.work.steps
    local j = i and (i + delta)
    if not steps or not steps[i] or not steps[j] then return false end
    Remember(self)
    steps[i], steps[j] = steps[j], steps[i]
    if self.sel == i then self.sel = j elseif self.sel == j then self.sel = i end
    Touch(self)
    return true
end

-- Move step `from` to index `to` (drag and drop in the list). Returns true,
-- and, when the move puts a step before a quest it needs, what is wrong now.
-- Nothing changes (false) for a drop on itself or a step that isn't there.
function Editor:MoveTo(from, to)
    local steps = self.work and self.work.steps
    local GS = Engine.GuideStudio
    if not (steps and GS) then return false end
    local selStep = self.sel and steps[self.sel]
    local before = {}
    for _, p in ipairs(GS.RouteIssues(self.work, true)) do if p.ref then before[p.ref] = (before[p.ref] or "") .. p.kind end end
    Remember(self)
    local at = GS.MoveTo(steps, from, to)
    if not at then table.remove(self.undoStack); return false end
    -- The selection stays on its step; with none selected, the moved one is.
    self.sel = selStep and IndexOf(steps, selStep) or at
    Touch(self)
    for _, p in ipairs(GS.RouteIssues(self.work, true)) do
        if p.ref and not (before[p.ref] or ""):find(p.kind, 1, true) then return true, p.text end
    end
    return true
end

-- Who a step is for, from text (GuideStudio.lua reads it).
function Editor:SetWho(i, text)
    local GS = Engine.GuideStudio
    if not GS then return false end
    local ok, err = GS.SetWho(self:Step(i), text, self.work)
    if ok then Touch(self) end
    return ok, err
end

-- Change one field of a step. Returns false (with a reason) for a value the
-- route couldn't keep.
function Editor:Set(i, field, value)
    local step = self:Step(i)
    if not step then return false, L["Pick a step first."] end
    if field == "action" then
        if not ACTION_OK[value] and Engine.GuideFormat then
            for _,k in ipairs(Engine.GuideFormat.ACTIONS) do if value==k then ACTION_OK[k]=true;break end end
        end
        if not ACTION_OK[value] then return false, L["That step type can't be used here."] end
        step.action = value
    elseif field == "questId" then
        local q = tonumber(value)
        if value == "" or value == nil then q = 0 end
        if not q or q < 0 or q ~= math.floor(q) then return false, L["A quest ID is a whole number."] end
        step.questId = q
    elseif field == "note" then
        local note = tostring(value or ""):gsub("[\r\n]+", " ")
        step.note = note ~= "" and note or nil
    elseif field == "x" or field == "y" then
        local v = tonumber(value)
        if not v or v < 0 or v > 100 then return false, L["Map positions go from 0 to 100."] end
        if step.coordUnit == "normalized" then
            step.x,step.y=(step.x or 0)*100,(step.y or 0)*100
            step.coordUnit="percent"
        end
        step[field] = v
    elseif field == "zoneMapId" then
        local v = tonumber(value)
        if not v or v < 0 then return false, L["That isn't a map number."] end
        step.zoneMapId = v
    else
        return false, "unknown field"
    end
    Touch(self)
    return true
end

-- The next step type in the list (for the type button).
function Editor:CycleAction(i)
    local step = self:Step(i)
    if not step then return nil end
    local at = 0
    for k, a in ipairs(self.ACTIONS) do if a == step.action then at = k end end
    local nextA = self.ACTIONS[at % #self.ACTIONS + 1]
    self:Set(i, "action", nextA)
    return nextA
end

function Editor:UsePosition(i)
    local step = self:Step(i)
    if not step then return false, L["Pick a step first."] end
    local mapId, x, y = PlayerPlace()
    if not mapId then return false, L["The game won't say where you are here."] end
    step.zoneMapId, step.x, step.y, step.coordUnit = mapId, x, y, "percent"
    Touch(self)
    return true
end

function Editor:SetTitle(text)
    if not self.work then return end
    text = tostring(text or ""):gsub("[\r\n]+", " ")
    if text == "" then return end
    self.work.title = text
    Touch(self)
end

-- Steps that look unfinished (shown as a warning when saving, not blocking).
function Editor:Problems()
    local out = {}
    for i, s in ipairs(self.work and self.work.steps or {}) do
        if (s.action == "ACCEPT" or s.action == "COMPLETE" or s.action == "TURNIN") and (s.questId or 0) <= 0 then
            out[#out + 1] = L["Step %d needs a quest ID."]:format(i)
        elseif (s.zoneMapId or 0) <= 0 then
            out[#out + 1] = L["Step %d has no place yet."]:format(i)
        end
    end
    -- Prerequisites that can't be met and ways through the route that stop
    -- (GuideStudio.lua).
    local GS = Engine.GuideStudio
    if GS and GS.RouteIssues and self.work then
        for _, p in ipairs(GS.RouteIssues(self.work)) do out[#out + 1] = p.text end
    end
    return out
end

-- Save: the route is written as AG2 text and loaded from that text, so what
-- you play is exactly what you'd share.
function Editor:Save()
    if Engine.StudioDesk and Engine.StudioDesk:Attached() then
        Engine.StudioDesk:Show("desk")
        return true
    end
    local work = self.work
    if not work then return false, L["Nothing to save."] end
    if #work.steps == 0 then return false, L["Add at least one step first."] end
    local text, err = Engine:ExportGuideToString(work)
    if not text then return false, err end
    local parsed, perr = Engine:ParseGuideString(text)
    if not parsed then return false, perr end

    local imported, recorded = Saved()
    local activeId = AetherGuideCharDB and AetherGuideCharDB.activeGuideId
    if Engine:GetGuide(parsed.id) and not self:IsOwn(parsed.id) then return false, L["Guide ID already exists."] end
    -- Check the previous edition before detaching the registered guide.
    -- A duplicate of the most recent snapshot is already recoverable.
    local GS = Engine.GuideStudio
    local before = imported[self.originalId or parsed.id] or recorded[self.originalId or parsed.id]
    if GS and before ~= nil then
        if type(before)=="table" then before=Engine:ExportGuideToString(before) end
        if before~=text then
            local prior=type(before)=="string" and Engine:ParseGuideString(before)
            local history=GS:Versions(parsed.id)
            if not prior or not (history[#history] and history[#history].text==before)
                and not GS:Snapshot(parsed.id,before,prior.title,#prior.steps) then
                return false,"The previous edition could not be saved. Keep the original and use a separate project."
            end
        end
    end
    -- Your place in the route moves with its steps (Development.lua, 9034).
    local carry = false
    if Engine:GetGuide(parsed.id) then
        carry = Engine:NoteRouteLayoutBeforeEdit(Engine:GetGuide(parsed.id))
        Engine:UnregisterGuide(parsed.id)
    end
    if self.originalId and self.originalId ~= parsed.id then
        imported[self.originalId], recorded[self.originalId] = nil, nil
    end
    imported[parsed.id] = text
    recorded[parsed.id] = nil
    Engine:RegisterGuide(parsed)
    if carry then Engine:CarryRouteProgress(parsed) end
    if activeId == parsed.id then
        Engine:SelectGuide(parsed.id, AetherGuideCharDB and AetherGuideCharDB.stepIndex)
    end
    self.originalId, self.dirty = parsed.id, false
    return true, parsed
end

-- The AG2 text for a route (what /ag import reads).
function Editor:ShareText(guide)
    guide = guide or self.work
    if not guide then return nil, L["Nothing to share."] end
    if guide.protected then return nil, L["This route is protected and can't be shared."] end
    return Engine:ExportGuideToString(guide)
end

---------------------------------------------------------------------------
-- Sending a route to the group or guild, and being offered one.
---------------------------------------------------------------------------
local Comms = Engine.Comms

-- where: "group" or "guild".
function Editor:Send(guide, where)
    if not Comms then return false, L["Sharing in game isn't available here."] end
    local text, err = self:ShareText(guide)
    if not text then return false, err end
    local channel
    if where == "guild" then
        if not (IsInGuild and IsInGuild()) then return false, L["You're not in a guild."] end
        channel = "GUILD"
    else
        channel = Comms:GroupChannel()
        if not channel then return false, L["You're not in a group."] end
    end
    -- 11.0: you asked to send this route there (SharingConsent.lua).
    if Engine.SharingConsent then Engine.SharingConsent:Act({ "R" }, channel) end
    local ok, pieces = Comms:SendLong("R", text, channel)
    if not ok then return false, L["This route is too long to send. Copy its share text instead."] end
    return true, pieces
end

Editor.offer = nil -- { sender, text, guide } waiting for the player's answer

local function Clean(s) return tostring(s or ""):gsub("|", "/") end

function Editor:OfferText(offer)
    return L["%s wants to share the route \"%s\" (%d steps) with you. Add it?"]:format(
        Clean(offer.sender), Clean(offer.guide.title), #offer.guide.steps)
end

-- A whole route arrived from someone. Ask before adding it.
function Editor:Offered(sender, text)
    if Engine:GetSetting("routeOffers") == false then return false end
    local guide = Engine:ParseGuideString(text)
    if not guide then return false end
    -- A link in chat to look at it first (RoutePreview.lua).
    local previewId = Engine.RoutePreview and Engine.RoutePreview:Add(sender, text, guide)
    if self.offer then return previewId ~= nil end -- one question at a time; the link stays
    self.offer = { sender = sender, text = text, guide = guide, previewId = previewId }
    if StaticPopup_Show and StaticPopupDialogs then
        StaticPopupDialogs.AETHERGUIDE_ROUTE_OFFER = StaticPopupDialogs.AETHERGUIDE_ROUTE_OFFER or {
            text = "%s",
            button1 = L["Add route"],
            button2 = L["No thanks"],
            button3 = Engine.RoutePreview and L["Look first"] or nil,
            OnAccept = function() Editor:AcceptOffer() end,
            OnCancel = function() Editor:DeclineOffer() end,
            OnAlt = function()
                local id = Editor.offer and Editor.offer.previewId
                Editor:DeclineOffer()
                if id and Engine.RoutePreview then Engine.RoutePreview:Show(id) end
            end,
            timeout = 60, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
        StaticPopup_Show("AETHERGUIDE_ROUTE_OFFER", self:OfferText(self.offer))
    end
    return true
end

function Editor:AcceptOffer()
    local offer = self.offer
    self.offer = nil
    if not offer then return false end
    local guide = offer.guide
    local text = offer.text
    local d=Engine.StudioDesk
    if d and d.author then
        local ok,why=d.shelf:Stage(text)
        if ok then d:Show("shelfReview") else Engine:Print(why or "Review unavailable.") end
        return ok
    end
    if Engine:GetGuide(guide.id) or self:IsOwn(guide.id) then
        guide.id = self:UniqueId(guide.id)
        text = Engine:ExportGuideToString(guide)
    end
    local ok, res = Engine:ImportGuideString(text, true)
    if ok and print then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["added the route %s. Pick it from the guide list."]:format(Clean(res.title)))
    end
    return ok, res
end

function Editor:DeclineOffer() self.offer = nil end

if Comms then
    -- Only from our group or guild, never from strangers' whispers.
    local FROM = { PARTY = true, RAID = true, INSTANCE_CHAT = true, GUILD = true }
    Comms:Register("R", function(payload, sender, channel)
        if not FROM[channel] then return end
        local text = Comms:Collect(sender, payload)
        if text then Editor:Offered(sender, text) end
    end)
end

---------------------------------------------------------------------------
-- The editor window
---------------------------------------------------------------------------
local win, rows, status, titleBox, typeBtn, questBox, noteBox, placeText, shareWin, whoBox, mapBtn
local ROWS, offset = 12, 0
local dragFrom

function Editor:IsOpen() return win ~= nil and win:IsShown() and true or false end

local function SetStatus(text, bad)
    if not status then return end
    status:SetText(text and ((bad and AetherGuide:ThemeText("|cffff7777") or AetherGuide:ThemeText("|cff66ff99")) .. text .. "|r") or "")
end

local function PlaceLine(step)
    if not step or (step.zoneMapId or 0) <= 0 then return L["No place yet"] end
    local name
    if C_Map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(step.zoneMapId)
        name = info and info.name
    end
    return ("%s  %.1f, %.1f"):format(name or L["Map %d"]:format(step.zoneMapId), step.x or 0, step.y or 0)
end

local Refresh
Refresh = function()
    if not win or not Editor.work then return end
    local steps = Editor.work.steps
    if not titleBox:HasFocus() then titleBox:SetText(Editor.work.title or "") end
    if Editor.sel then
        if Editor.sel <= offset then offset = Editor.sel - 1 end
        if Editor.sel > offset + ROWS then offset = Editor.sel - ROWS end
    end
    offset = math.max(0, math.min(offset, math.max(0, #steps - ROWS)))
    for r = 1, ROWS do
        local i = offset + r
        local row, s = rows[r], steps[i]
        if s then
            local q = tonumber(s.questId) or 0
            local note = s.note or (q > 0 and (Engine:QuestTitle(q) or L["Quest #%s"]:format(q))) or ""
            local tag = Engine.GuideStudio and Engine.GuideStudio.WhoTag(s, Editor.work)
            row.text:SetText(("%s%d. [%s] %s%s"):format(i == Editor.sel and AetherGuide:ThemeText("|cff66ff99>|r ") or "", i, Editor.ActionName(s.action),
                tag and (AetherGuide:ThemeText("|cffffd966") .. "{" .. tag .. "}|r ") or "", note))
            row.index = i
            row:Show()
        else
            row:Hide()
        end
    end
    local step = Editor:Step()
    typeBtn:SetText(step and Editor.ActionName(step.action) or "-")
    if not questBox:HasFocus() then questBox:SetText(step and tostring(step.questId or 0) or "") end
    if not noteBox:HasFocus() then noteBox:SetText(step and step.note or "") end
    placeText:SetText(PlaceLine(step))
    if not whoBox:HasFocus() then whoBox:SetText(step and Engine.GuideStudio and Engine.GuideStudio.WhoText(step, Editor.work) or "") end
    local GS = Engine.GuideStudio
    mapBtn:SetText(GS and GS.mapPlacing and L["Place on map: on"] or L["Place on map: off"])
    if GS then GS:RefreshMapMarks() end
    win.dirtyText:SetText(Editor.dirty and (AetherGuide:ThemeText("|cffffd966") .. L["Not saved yet"] .. "|r") or "")
end
Editor.Refresh = function() if Refresh then Refresh() end end

local function ShowShareText(text)
    -- Another face for the text when one is set (ConceptAExchange.lua); else this window.
    if Engine.TextExchange and Engine.TextExchange("copy", L["Share text"], text) then return end
    local make = Engine.CreateGlassButton
    if not shareWin then
        shareWin = CreateFrame("Frame", "AetherGuideShareText", UIParent, "BackdropTemplate")
        shareWin:SetSize(420, 150)
        shareWin:SetPoint("CENTER", 0, 120)
        shareWin:SetFrameStrata("FULLSCREEN_DIALOG")
        shareWin:EnableMouse(true)
        if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(shareWin, 0.97) end
        local t = shareWin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        t:SetPoint("TOPLEFT", 12, -10)
        t:SetText(AetherGuide:ThemeText("|cff66d9ff") .. L["Share text"] .. "|r  " .. L["(Ctrl+C to copy)"])
        local hint = shareWin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", 12, -30)
        hint:SetPoint("RIGHT", -12, 0)
        hint:SetJustifyH("LEFT")
        hint:SetText(L["Anyone with AetherGuide can paste this into /ag import."])
        local box = CreateFrame("EditBox", nil, shareWin, "InputBoxTemplate")
        box:SetSize(390, 22)
        box:SetPoint("TOPLEFT", 16, -56)
        box:SetAutoFocus(false)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus(); shareWin:Hide() end)
        shareWin.box = box
        local close = make(shareWin, 74, 22, L["Close"])
        close:SetPoint("BOTTOMRIGHT", -12, 10)
        close:SetScript("OnClick", function() shareWin:Hide() end)
        if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideShareText") end
    end
    shareWin:Show()
    shareWin.box:SetText(text)
    shareWin.box:SetFocus()
    shareWin.box:HighlightText()
end

local function Build()
    if win then return win end
    local make = Engine.CreateGlassButton
    if not make or not CreateFrame or not UIParent then return nil end
    win = CreateFrame("Frame", "AetherGuideRouteEditor", UIParent, "BackdropTemplate")
    win:SetSize(560, 440)
    win:SetPoint("CENTER")
    win:SetFrameStrata("DIALOG")
    win:SetToplevel(true)
    win:EnableMouse(true)
    win:SetMovable(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    win:SetClampedToScreen(true)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(win, 0.97) end
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideRouteEditor") end

    local head = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    head:SetPoint("TOPLEFT", 14, -12)
    head:SetText(AetherGuide:ThemeText("|cff66d9ffAetherGuide — ") .. L["Route editor"] .. "|r")
    win.dirtyText = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    win.dirtyText:SetPoint("TOPRIGHT", -14, -14)

    local nameLabel = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameLabel:SetPoint("TOPLEFT", 14, -40)
    nameLabel:SetText(L["Name:"])
    titleBox = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
    titleBox:SetSize(300, 20)
    titleBox:SetPoint("LEFT", nameLabel, "RIGHT", 10, 0)
    titleBox:SetAutoFocus(false)
    titleBox:SetScript("OnTextChanged", function(self, user) if user then Editor:SetTitle(self:GetText()); Refresh() end end)
    titleBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    titleBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    -- Step list
    rows = {}
    for r = 1, ROWS do
        local row = CreateFrame("Button", nil, win)
        row:SetSize(300, 20)
        row:SetPoint("TOPLEFT", 12, -64 - (r - 1) * 21)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        Engine:Tint(hl, "SetColorTexture", "highlight", 0.22)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", 4, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row:SetScript("OnClick", function(self) Editor.sel = self.index; SetStatus(nil); Refresh() end)
        -- Drag a step onto another to move it there.
        row:RegisterForDrag("LeftButton")
        row:SetScript("OnDragStart", function(self)
            dragFrom = self.index
            Editor.sel = self.index
            SetStatus(L["Drop it on the step whose place it should take."])
            Refresh()
        end)
        row:SetScript("OnDragStop", function()
            local from = dragFrom
            dragFrom = nil
            if not from then return end
            local to
            for _, other in ipairs(rows) do
                if other:IsShown() and other:IsMouseOver() then to = other.index end
            end
            if not to and rows[1]:IsShown() and rows[1].GetTop and GetCursorPosition then
                -- Below the last row: to the end; above the first: to the top.
                local _, cy = GetCursorPosition()
                local scale = row:GetEffectiveScale()
                cy = cy / (scale or 1)
                local top = rows[1]:GetTop()
                if top and cy > top then to = offset + 1 else to = #Editor.work.steps end
            end
            local moved, warn
            if to then moved, warn = Editor:MoveTo(from, to) end
            if moved and warn then SetStatus(L["Step %d moved to %d."]:format(from, to) .. " " .. warn, true)
            elseif moved then SetStatus(L["Step %d moved to %d."]:format(from, to))
            else SetStatus(nil) end
            Refresh()
        end)
        rows[r] = row
    end
    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3; Refresh() end)

    local function Btn(w, text, fn)
        local b = make(win, w, 20, text)
        b:SetScript("OnClick", function()
            local ok, err = fn()
            if ok == false and err then SetStatus(err, true) else SetStatus(nil) end
            Refresh()
        end)
        return b
    end
    local addBtn = Btn(70, L["Add step"], function() return Editor:Add() ~= nil end)
    addBtn:SetPoint("TOPLEFT", 12, -64 - ROWS * 21 - 6)
    local upBtn = Btn(46, L["Up"], function() return Editor:Move(nil, -1) end)
    upBtn:SetPoint("LEFT", addBtn, "RIGHT", 4, 0)
    local downBtn = Btn(46, L["Down"], function() return Editor:Move(nil, 1) end)
    downBtn:SetPoint("LEFT", upBtn, "RIGHT", 4, 0)
    local delBtn = Btn(60, L["Delete"], function() return Editor:Delete() end)
    delBtn:SetPoint("LEFT", downBtn, "RIGHT", 4, 0)

    -- The selected step
    local x0 = 330
    local function Label(text, y)
        local fs = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", x0, y)
        fs:SetText(text)
        return fs
    end
    Label(L["Step type:"], -68)
    typeBtn = Btn(110, "-", function() return Editor:CycleAction() ~= nil end)
    typeBtn:SetPoint("TOPLEFT", x0 + 100, -64)
    Label(L["Quest ID:"], -96)
    questBox = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
    questBox:SetSize(100, 20)
    questBox:SetPoint("TOPLEFT", x0 + 104, -92)
    questBox:SetAutoFocus(false)
    questBox:SetScript("OnTextChanged", function(self, user)
        if not user then return end
        local ok, err = Editor:Set(nil, "questId", self:GetText())
        SetStatus(not ok and err or nil, true)
        Refresh()
    end)
    questBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    questBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    Label(L["Note:"], -124)
    noteBox = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
    noteBox:SetSize(210, 20)
    noteBox:SetPoint("TOPLEFT", x0 + 4, -140)
    noteBox:SetAutoFocus(false)
    noteBox:SetScript("OnTextChanged", function(self, user)
        if user then Editor:Set(nil, "note", self:GetText()); Refresh() end
    end)
    noteBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    noteBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    Label(L["Place:"], -172)
    placeText = win:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    placeText:SetPoint("TOPLEFT", x0, -188)
    placeText:SetPoint("RIGHT", -14, 0)
    placeText:SetJustifyH("LEFT")
    local posBtn = Btn(130, L["Use my position"], function() return Editor:UsePosition() end)
    posBtn:SetPoint("TOPLEFT", x0, -206)

    Label(L["Only for:"], -238)
    whoBox = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
    whoBox:SetSize(210, 20)
    whoBox:SetPoint("TOPLEFT", x0 + 4, -254)
    whoBox:SetAutoFocus(false)
    local function ApplyWho(self)
        local ok, err = Editor:SetWho(nil, self:GetText())
        SetStatus(not ok and err or nil, true)
        self:ClearFocus()
        Refresh()
    end
    whoBox:SetScript("OnEnterPressed", ApplyWho)
    whoBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    if whoBox.SetScript and GameTooltip then
        whoBox:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(L["Only for"])
            GameTooltip:AddLine(L["Leave empty for everyone. Or, with commas: alliance, horde, a class (mage), a race (orc), after <quest id>, path <option>. Press Enter to keep it."], 1, 1, 1, true)
            GameTooltip:AddLine(L["Add paths with /ag edit paths <question>: <option>, <option>."], 0.6, 0.9, 0.7, true)
            GameTooltip:Show()
        end)
        whoBox:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    local tip = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tip:SetPoint("TOPLEFT", x0, -284)
    tip:SetPoint("RIGHT", -14, 0)
    tip:SetJustifyH("LEFT")
    Engine:Tint(tip, "SetTextColor", "mutedText")
    tip:SetText(L["Walk to a spot and press Add step, or turn on Place on map and click the world map. Drag steps in the list to move them."])

    -- Bottom bar
    status = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("BOTTOMLEFT", 14, 68)
    status:SetPoint("RIGHT", -14, 0)
    status:SetJustifyH("LEFT")

    local saveBtn = make(win, 64, 22, L["Save"])
    saveBtn:SetPoint("BOTTOMLEFT", 12, 10)
    saveBtn:SetScript("OnClick", function()
        local ok, res = Editor:Save()
        if ok then
            local problems = Editor:Problems()
            SetStatus(#problems > 0 and (L["Saved. Check:"] .. " " .. problems[1]) or L["Saved. Pick it from the guide list to play it."], #problems > 0)
        else
            SetStatus(res, true)
        end
        Refresh()
    end)
    local newBtn = make(win, 84, 22, L["New route"])
    newBtn:SetPoint("LEFT", saveBtn, "RIGHT", 4, 0)
    newBtn:SetScript("OnClick", function() Editor:Begin(nil); offset = 0; SetStatus(nil); Refresh() end)
    local textBtn = make(win, 84, 22, L["Share text"])
    textBtn:SetPoint("LEFT", newBtn, "RIGHT", 4, 0)
    textBtn:SetScript("OnClick", function()
        local text, err = Editor:ShareText()
        if text then ShowShareText(text) else SetStatus(err, true) end
    end)
    local groupBtn = make(win, 92, 22, L["Send to group"])
    groupBtn:SetPoint("LEFT", textBtn, "RIGHT", 4, 0)
    groupBtn:SetScript("OnClick", function()
        local ok, err = Editor:Send(Editor.work, "group")
        SetStatus(ok and L["Sent. Your group will be asked if they want it."] or err, not ok)
    end)
    local guildBtn = make(win, 92, 22, L["Send to guild"])
    guildBtn:SetPoint("LEFT", groupBtn, "RIGHT", 4, 0)
    guildBtn:SetScript("OnClick", function()
        if StaticPopup_Show and StaticPopupDialogs then
            StaticPopupDialogs.AETHERGUIDE_SEND_GUILD = {
                text = L["Send this route to everyone in your guild who uses AetherGuide? Each of them is asked before it's added."],
                button1 = L["Send"], button2 = L["Cancel"],
                OnAccept = function()
                    local ok, err = Editor:Send(Editor.work, "guild")
                    SetStatus(ok and L["Sent to your guild."] or err, not ok)
                end,
                timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
            }
            StaticPopup_Show("AETHERGUIDE_SEND_GUILD")
        end
    end)
    -- Studio row (GuideStudio.lua): map placing, test run, versions.
    mapBtn = make(win, 140, 22, L["Place on map: off"])
    mapBtn:SetPoint("BOTTOMLEFT", 12, 38)
    mapBtn:SetScript("OnClick", function()
        local GS = Engine.GuideStudio
        if not GS then return end
        local on = GS:SetMapPlacing(not GS.mapPlacing)
        SetStatus(on and L["Click a zone on the world map to add a step there. Shift-click moves the picked step."] or nil)
        if on and not (WorldMapFrame and WorldMapFrame:IsShown()) and ToggleWorldMap then pcall(ToggleWorldMap) end
        Refresh()
    end)
    local testBtn = make(win, 84, 22, L["Test run"])
    testBtn:SetPoint("LEFT", mapBtn, "RIGHT", 4, 0)
    testBtn:SetScript("OnClick", function()
        local GS = Engine.GuideStudio
        local ok, err = GS and GS:Test(Editor.work)
        if GS and not ok then SetStatus(err, true) end
    end)
    local verBtn = make(win, 84, 22, L["Versions"])
    verBtn:SetPoint("LEFT", testBtn, "RIGHT", 4, 0)
    verBtn:SetScript("OnClick", function()
        local cmd = Engine.slashCommands and Engine.slashCommands.versions
        if cmd then cmd.fn("") end
    end)

    local undoBtn = make(win, 64, 22, L["Undo"])
    undoBtn:SetPoint("LEFT", verBtn, "RIGHT", 4, 0)
    undoBtn:SetScript("OnClick", function()
        local ok, err = Editor:Undo()
        SetStatus(ok and L["Undone."] or err, not ok)
        Refresh()
    end)

    Editor.studioButtons = { map = mapBtn, test = testBtn, versions = verBtn, undo = undoBtn }

    local closeBtn = make(win, 64, 22, L["Close"])
    closeBtn:SetPoint("BOTTOMRIGHT", -12, 10)
    closeBtn:SetScript("OnClick", function() win:Hide() end)
    win:HookScript("OnHide", function()
        local GS = Engine.GuideStudio
        if GS then GS:SetMapPlacing(false) end
    end)

    win:Hide()
    return win
end

function Editor:Open(id)
    if id ~= false then
        local ok, err = self:Begin(id)
        if not ok then
            if print then AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. tostring(err)) end
            return false
        end
    end
    if not Build() then return false end
    offset = 0
    SetStatus(nil)
    win:Show()
    Refresh()
    return true
end

Engine:RegisterSlash("edit", function(rest)
    local raw = rest or ""
    rest = raw:lower()
    if rest == "new" then return Editor:Open(nil) end
    if rest:match("^paths") and Engine.GuideStudio then
        return Engine.GuideStudio:PathsCommand(raw:match("^%S+%s*(.*)$"))
    end
    local guide = Engine:GetActiveGuide()
    -- Carry on with unsaved work on the same route.
    if Editor.work and Editor.dirty and (not guide or Editor.originalId == guide.id or Editor.work.id == guide.id) then
        return Editor:Open(false)
    end
    if not guide then return Editor:Open(nil) end
    return Editor:Open(guide.id)
end, "edit the current route, or start a new one with /ag edit new (/ag edit paths adds choices)")

Engine:RegisterSlash("share", function(rest)
    rest = (rest or ""):lower()
    local guide = Engine:GetActiveGuide()
    if not guide then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["pick a route first."])
        return
    end
    if rest == "group" or rest == "party" or rest == "guild" then
        local ok, err = Editor:Send(guide, rest == "guild" and "guild" or "group")
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (ok and L["sent %s. They'll be asked if they want it."]:format(guide.title) or tostring(err)))
        return
    end
    local text, err = Editor:ShareText(guide)
    if text then ShowShareText(text) else AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. tostring(err)) end
end, "share the current route: text to copy, or /ag share group or guild")
