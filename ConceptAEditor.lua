-- AetherGuide/ConceptAEditor.lua
-- Concept A (development overlay 4): the route editor inside the window
-- (ConceptA.lua has the overview). It is a second face on RouteEditor.lua:
-- every change goes through the editor's own functions (Begin, CopyOf, Set,
-- SetTitle, CycleAction, UsePosition, Add, Move, Delete, Undo, Problems,
-- Save), so a route is checked and written exactly as the editor window
-- would (AG2 text, read back, registered, your place carried over).
--
--   New route, or the current guide: your own route is edited, a pack's
--   route becomes your copy, a protected route can't be edited (the
--   editor's own rule).
--   Name, note, quest ID, step type, map ID, X and Y, your position; add,
--   move and delete steps (Undo takes back adds, moves and deletes).
--   Review and save: the editor's problems are listed; saving is refused
--   while there are any, they are checked again when you press Save, and
--   nothing is saved without that button.
--
-- The draft lives only in RouteEditor (like the window's); it is never
-- saved by itself. Unsaved work is never replaced: start something else
-- only after saving it. Nothing here runs in a fight or while the editor
-- window is open.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not (C and C.Pages) then return end
local U = C.U
local Safe, Str, Finite = U.Safe, U.Str, U.Finite
local Pages = C.Pages

C.MAX_NAME, C.MAX_NOTE = 160, 500
C.MAX_ID = 2147483647
-- What can be typed: { field, label }.
C.EDIT_FIELDS = {
    { "title", L["Name:"] }, { "note", L["Note:"] }, { "questId", L["Quest ID:"] },
    { "zoneMapId", L["Map ID:"] }, { "x", L["X (0 to 100):"] }, { "y", L["Y (0 to 100):"] },
}
local EDIT_PAGES = { ["@routeeditor"] = true, ["@stepedit"] = true, ["@editfield"] = true, ["@editreview"] = true, ["@editdelete"] = true }
C.EDIT_PAGES = EDIT_PAGES

local function AddRow(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

for key in pairs(EDIT_PAGES) do C.EMBED_TITLES[key] = L["Route editor"] end
local function OpenWindow()
    local ed = E.RouteEditor
    if ed and ed.work and ed.Open then
        C:Hide()
        if not Safe(ed.Open, ed, false) then C:Show() end
    else
        C:Launch("edit", "")
    end
end
for key in pairs(EDIT_PAGES) do C.EMBED_NATIVE[key] = OpenWindow end

-- The editor, when it can be used from here; else nil and why.
function C:Editor()
    local ed = E.RouteEditor
    if not (ed and type(ed.Begin) == "function" and type(ed.Save) == "function") then return nil, L["The route editor isn't loaded."] end
    if U.Fighting() then return nil, L["Not in a fight. Try again after it."] end
    if ed.IsOpen and Safe(ed.IsOpen, ed) == true then return nil, L["The route editor window is open. Finish there, or close it first."] end
    return ed
end

function C:EditFail(why)
    self.editStatus = type(why) == "string" and why ~= "" and why or L["Nothing changed."]
    self:Notify(self.editStatus)
    return false
end

-- One of the editor's own changes: true when it was made.
function C:EditOperation(method, ...)
    local ed, why = self:Editor()
    if not ed then return self:EditFail(why) end
    if type(ed[method]) ~= "function" then return self:EditFail(L["The route editor isn't loaded."]) end
    local ok, a, b = pcall(ed[method], ed, ...)
    if not ok then U.Report("editor " .. method, a); return self:EditFail(nil) end
    if a == nil or a == false then return self:EditFail(b) end
    self.editStatus = nil
    self.embedRows = nil
    return true, a
end

local function Dirty(ed) return ed.work ~= nil and ed.dirty == true end

-- Start: a new route (id nil) or a loaded one. Refused while there's unsaved work.
function C:BeginEdit(id)
    local ed, why = self:Editor()
    if not ed then return self:EditFail(why) end
    if Dirty(ed) then return self:EditFail(L["You have unsaved changes. Save them first."]) end
    return self:EditOperation("Begin", id)
end

-- A generated draft (GuideGenerator.lua) as a new route of your own.
function C:EditDraftCopy(id)
    local ed, why = self:Editor()
    if not ed then return self:EditFail(why) end
    if Dirty(ed) then return self:EditFail(L["You have unsaved changes. Save them first."]) end
    local GEN = E.GuideGen
    local g, err
    if GEN and GEN.Get then g, err = Safe(GEN.Get, id) end
    if type(g) ~= "table" then return self:EditFail(err) end
    local work, cwhy = Safe(ed.CopyOf, ed, g)
    if type(work) ~= "table" or work == g then return self:EditFail(cwhy) end
    -- As the editor's own Begin does for a route that isn't yours.
    ed.work, ed.originalId, ed.dirty, ed.copyOf = work, nil, true, g.id
    ed.sel = #work.steps > 0 and 1 or nil
    self.editStatus = nil
    return self:OpenEmbedded("@routeeditor", L["Route editor"])
end

local function FieldLabel(field)
    for _, f in ipairs(C.EDIT_FIELDS) do if f[1] == field then return f[2] end end
    return nil
end

-- Pick a value to change. Remembers which route and step it belongs to,
-- so a value typed for one can't land on another.
function C:ChooseField(field)
    if not FieldLabel(field) then return false end
    local ed, why = self:Editor()
    if not (ed and ed.work) then return self:EditFail(why) end
    local step = ed:Step()
    if field ~= "title" and not step then return self:EditFail(L["Pick a step first."]) end
    self.editField, self.editWork, self.editStep, self.editIndex = field, ed.work, step, ed.sel
    self.editStatus = nil
    return self:OpenEmbedded("@editfield", L["Route editor"])
end

-- The value being changed, or nil when the route or step is no longer the
-- one it was picked for.
function C:FieldValue()
    local ed = self:Editor()
    if not (ed and self.editField and ed.work and self.editWork == ed.work) then return nil end
    if self.editField == "title" then return Str(ed.work.title) end
    local step = ed:Step()
    if step ~= self.editStep or ed.sel ~= self.editIndex or type(step) ~= "table" then return nil end
    local v = step[self.editField]
    if (self.editField == "x" or self.editField == "y") and step.coordUnit == "normalized" and Finite(v) then v = v * 100 end
    return v == nil and "" or tostring(v)
end

-- Text from the box, checked here and again by the editor.
function C.CheckFieldValue(field, text)
    if type(text) ~= "string" or #text > C.MAX_NOTE then return nil end
    if field == "title" or field == "note" then
        -- No escape codes or line breaks in a route's own text.
        text = text:gsub("[%c|]", " ")
        if field == "title" and (not text:match("%S") or #text > C.MAX_NAME) then return nil end
        return text
    end
    local n = tonumber((text:gsub("^%s+", ""):gsub("%s+$", "")))
    if not n or n ~= n or n == math.huge or n < 0 then return nil end
    if (field == "questId" or field == "zoneMapId") and (n % 1 ~= 0 or n > C.MAX_ID) then return nil end
    if (field == "x" or field == "y") and n > 100 then return nil end
    return n
end

function C:ApplyField(text)
    local ed, why = self:Editor()
    if not ed then return self:EditFail(why) end
    if self:FieldValue() == nil then return self:EditFail(L["That step changed. Pick it again."]) end
    if text == nil and self.editorInput then text = self.editorInput:GetText() end
    local field = self.editField
    local v = C.CheckFieldValue(field, text)
    if v == nil then return self:EditFail(L["That value can't be used here."]) end
    if field == "title" then
        Safe(ed.SetTitle, ed, v)
        if ed.work.title ~= v then return self:EditFail(nil) end
        self.editStatus = nil
    elseif not self:EditOperation("Set", ed.sel, field, v) then
        return false
    end
    self.editField = nil
    return self:OpenEmbedded(field == "title" and "@routeeditor" or "@stepedit", L["Route editor"])
end

-- Save, after checking again that nothing is left to fix.
function C:SaveEdit()
    if E.StudioDesk and E.StudioDesk:Attached() then E.StudioDesk:Show("desk");return true end
    local ed, why = self:Editor()
    if not (ed and ed.work) then return self:EditFail(why) end
    if #ed.work.steps == 0 then return self:EditFail(L["Add at least one step first."]) end
    local problems = Safe(ed.Problems, ed)
    if type(problems) ~= "table" then return self:EditFail(nil) end
    if #problems > 0 then return self:EditFail(L["Fix the problems first; then save."]) end
    if not self:EditOperation("Save") then return false end
    self.editStatus = L["Saved. Pick it from the guide list to play it."]
    self:OpenEmbedded("@routeeditor", L["Route editor"])
    return true
end

---------------------------------------------------------------------------
-- The pages
---------------------------------------------------------------------------
local function Describe(step)
    local d = Str(C.Describe and C.Describe(step) or "")
    if d == "" then d = Str(step.note or step.action) end
    return d
end

local function Status(rows)
    if C.editStatus then table.insert(rows, 1, { text = C.editStatus }) end
end

local function Back(rows, key)
    AddRow(rows, L["Back"], function() C:OpenEmbedded(key, L["Route editor"]) end)
end

Pages["@routeeditor"] = function(rows)
    local ed, why = C:Editor()
    if not ed then AddRow(rows, why); Back(rows, "@studio"); return end
    local work = ed.work
    if E.StudioDesk and E.StudioDesk:Attached() then
        AddRow(rows,L["Private draft   /   Back to Studio"],function() E.StudioDesk:Show("desk") end)
    end
    if not Dirty(ed) then
        AddRow(rows, L["New route"], function() C:BeginEdit(nil) end)
        local _, _, g = C:Active()
        if g and g.id then
            if g.protected then
                AddRow(rows, L["This route is protected and can't be edited. You can still make your own."])
            elseif ed.IsOwn and Safe(ed.IsOwn, ed, g.id) then
                AddRow(rows, (L["Edit %s"]):format(Str(g.title)), function() C:BeginEdit(g.id) end)
            else
                AddRow(rows, (L["Make your own copy of %s"]):format(Str(g.title)), function() C:BeginEdit(g.id) end)
            end
        end
    end
    if type(work) == "table" and type(work.steps) == "table" then
        local head = (L["%s · %d steps"]):format(Str(work.title), #work.steps)
        if ed.dirty then head = head .. "  ·  " .. L["Not saved yet"] end
        AddRow(rows, head)
        AddRow(rows, L["Name:"] .. " " .. Str(work.title), function() C:ChooseField("title") end)
        AddRow(rows, L["Add step"], function() C:EditOperation("Add") end)
        AddRow(rows, L["Undo"], function() C:EditOperation("Undo") end)
        AddRow(rows, L["Review and save"], function() C:OpenEmbedded("@editreview", L["Route editor"]) end)
        for j = 1, math.min(#work.steps, C.MAX_RETAINED - 10) do
            local i, step = j, work.steps[j]
            AddRow(rows, ("%d. %s"):format(i, Describe(step)), function()
                local now = C:Editor()
                if now and now.work == work and work.steps[i] == step then
                    now.sel = i
                    C:OpenEmbedded("@stepedit", L["Route editor"])
                end
            end)
        end
    end
    Status(rows)
end

Pages["@stepedit"] = function(rows)
    local ed, why = C:Editor()
    local step = ed and ed.work and ed:Step()
    if type(step) ~= "table" then
        AddRow(rows, why or L["Pick a step first."])
        Back(rows, "@routeeditor")
        Status(rows)
        return
    end
    local work = ed.work
    if E.StudioDesk and E.StudioDesk:Attached() then
        E.StudioDesk:Select(ed.sel)
        AddRow(rows,L["All actions and fields"],function() E.StudioDesk:Show("deskStep") end)
    end
    -- A click only counts for the step it was shown for.
    local function Same() local now = C:Editor(); return now and now.work == work and now:Step() == step end
    local function Do(method, ...)
        if not Same() then return C:EditFail(L["That step changed. Pick it again."]) end
        return C:EditOperation(method, ...)
    end
    AddRow(rows, ("%d. %s"):format(ed.sel or 0, Describe(step)))
    AddRow(rows, L["Step type:"] .. " " .. Str(ed.ActionName and ed.ActionName(step.action) or step.action), function() Do("CycleAction", ed.sel) end)
    for j = 2, #C.EDIT_FIELDS do
        local f = C.EDIT_FIELDS[j]
        local v = step[f[1]]
        if (f[1] == "x" or f[1] == "y") and step.coordUnit == "normalized" and Finite(v) then v = v * 100 end
        AddRow(rows, f[2] .. " " .. Str(v), function() if Same() then C:ChooseField(f[1]) end end)
    end
    AddRow(rows, L["Use my position"], function() Do("UsePosition", ed.sel) end)
    AddRow(rows, L["Up"], function() Do("Move", ed.sel, -1) end)
    AddRow(rows, L["Down"], function() Do("Move", ed.sel, 1) end)
    AddRow(rows, L["Delete"], function()
        if Same() then
            C.deleteWork, C.deleteStep = work, step
            C:OpenEmbedded("@editdelete", L["Route editor"])
        end
    end)
    Back(rows, "@routeeditor")
    Status(rows)
end

Pages["@editfield"] = function(rows)
    local v = C:FieldValue()
    if v == nil then
        AddRow(rows, L["That step changed. Pick it again."])
    else
        AddRow(rows, FieldLabel(C.editField) or "")
        AddRow(rows, v ~= "" and v or "-", nil, v)
        AddRow(rows, L["Type the new value in the box below, then Apply."])
    end
    Back(rows, C.editField == "title" and "@routeeditor" or "@stepedit")
    Status(rows)
end

Pages["@editdelete"] = function(rows)
    local ed = C:Editor()
    AddRow(rows, L["Delete this step? Undo brings it back."])
    AddRow(rows, L["Delete"], function()
        local now = C:Editor()
        if now and now.work == C.deleteWork and now:Step() == C.deleteStep then
            C:EditOperation("Delete", now.sel)
        else
            C:EditFail(L["That step changed. Pick it again."])
        end
        C.deleteWork, C.deleteStep = nil, nil
        C:OpenEmbedded("@routeeditor", L["Route editor"])
    end)
    Back(rows, ed and ed.work and "@stepedit" or "@routeeditor")
end

Pages["@editreview"] = function(rows)
    local ed, why = C:Editor()
    if not (ed and type(ed.work) == "table") then AddRow(rows, why or L["Nothing to save."]); Back(rows, "@routeeditor"); return end
    local problems = Safe(ed.Problems, ed)
    if type(problems) ~= "table" then
        AddRow(rows, L["The route can't be checked right now."])
    elseif #ed.work.steps == 0 then
        AddRow(rows, L["Add at least one step first."])
    elseif #problems > 0 then
        AddRow(rows, L["Fix the problems first; then save."])
        for j = 1, math.min(#problems, 200) do AddRow(rows, Str(problems[j])) end
    else
        AddRow(rows, L["No problems found."])
        -- Saving over a route you already have: your place moves with the steps you keep (RouteEditor:Save).
        if ed.originalId and E.GetGuide and Safe(E.GetGuide, E, ed.originalId) then
            AddRow(rows, L["Saving replaces your route. Your place in it moves with the steps you kept."])
        end
        AddRow(rows, L["Save"], function() C:SaveEdit() end)
    end
    Back(rows, "@routeeditor")
    Status(rows)
end
