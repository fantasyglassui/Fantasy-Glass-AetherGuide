-- AetherGuide/ConceptAWorkspaces.lua
-- Concept A (development overlay 3): two workspaces inside the window, and
-- its look on the shared specialist windows (ConceptA.lua has the overview).
--
-- Studio: your generated drafts (GuideGenerator.lua), the workbench review
-- of the guide you're on (StudioWorkbench.lua), and the route editor for
-- the rest. Nothing here saves or publishes: "Open in the editor" hands the
-- draft to the editor, where only its own Save keeps it.
--
-- Trading desk: your watchlist (TradingDesk.lua, the market engine owns the
-- prices), each item's price range from your own scans, adding an item by
-- its id and taking one off. Nothing is bought or sold, and a price the
-- engine hasn't seen is never shown.
--
-- Specialist windows: the shared list windows (Guidance:ListWindow) and the
-- route editor get Concept A's colours and ornament while the Concept A
-- dashboard is on; their paging and editing are untouched, and turning it
-- off draws their usual glass again.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not (C and C.Pages) then return end
local U = C.U
local Safe, Str, Finite = U.Safe, U.Str, U.Finite
local Pages = C.Pages

C.MAX_REVIEW_LINES = 500
C.MAX_ITEM_ID = 2147483647

local function AddRow(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

C.EMBED_TITLES["@studio"] = L["Studio"]
C.EMBED_TITLES["@studioreview"] = L["Review guide"]
C.EMBED_TITLES["@draft"] = L["Your drafts"]
C.EMBED_TITLES["@market"] = L["Market"]
C.EMBED_TITLES["@marketitem"] = L["Market"]
C.EMBED_NATIVE["@studio"] = function() C:Launch("studio", "") end
C.EMBED_NATIVE["@studioreview"] = function() C:Launch("studio", "") end
C.EMBED_NATIVE["@draft"] = function() C:Launch("studio", "drafts") end
C.EMBED_NATIVE["@market"] = function() C:Launch("market", "desk") end
C.EMBED_NATIVE["@marketitem"] = function()
    if C.marketItem then C:Launch("market", "range " .. tostring(C.marketItem)) else C:Launch("market", "desk") end
end

---------------------------------------------------------------------------
-- Studio
---------------------------------------------------------------------------
Pages["@studio"] = function(rows)
    if E.StudioDesk then
        AddRow(rows,L["Projects and private drafts"],function() E.StudioDesk:Show() end)
        AddRow(rows,L["Community Library"],function() E.StudioDesk:Show("shelf") end)
    end
    local GEN, WB = E.GuideGen, E.StudioWorkbench
    local _, _, g = C:Active()
    AddRow(rows, L["Route editor"], function() C:OpenEmbedded("@routeeditor", L["Route editor"]) end)
    AddRow(rows, L["Guide Factory"], function() C:OpenEmbedded("@factory") end)
    AddRow(rows, L["Guide rules"], function() C:OpenEmbedded("@rules") end)
    AddRow(rows, L["Test players"], function() C:OpenEmbedded("@scenarios") end)
    AddRow(rows, L["Publication check"], function() C:OpenEmbedded("@publishcheck") end)
    AddRow(rows, L["Compare two guides"], function() C.compareResult = nil; C:OpenEmbedded("@compare") end)
    if g and WB and WB.Lines then
        AddRow(rows, L["Review guide"], function() C:OpenEmbedded("@studioreview", L["Review guide"]) end)
    end
    local drafts = GEN and GEN.Drafts and Safe(GEN.Drafts)
    local n = 0
    if type(drafts) == "table" then
        for j = 1, math.min(#drafts, GEN.MAX_DRAFTS or 15) do
            local r = drafts[j]
            if type(r) == "table" and (type(r.id) == "string" or type(r.id) == "number") then
                local id = r.id
                n = n + 1
                AddRow(rows, Str(r.title) .. "  ·  " .. (L["Steps: %s"]):format(tostring(Finite(r.steps) or "?")), function()
                    C.studioDraft = id
                    C:OpenEmbedded("@draft", Str(r.title))
                end)
            end
        end
    end
    if n == 0 then AddRow(rows, L["No drafts yet. /ag studio gen makes one from the loaded packs."]) end
end

Pages["@studioreview"] = function(rows)
    local _, _, g = C:Active()
    local WB = E.StudioWorkbench
    local lines = g and WB and WB.Lines and Safe(WB.Lines, g, false)
    if type(lines) == "table" then
        for j = 1, math.min(#lines, C.MAX_REVIEW_LINES) do
            local t = Str(lines[j])
            if t ~= "" then AddRow(rows, t, nil, t) end
        end
    end
    if #rows == 0 then AddRow(rows, L["No guide is selected."]) end
    AddRow(rows, L["Studio"], function() C:OpenEmbedded("@studio", L["Studio"]) end)
end

Pages["@draft"] = function(rows)
    local GEN = E.GuideGen
    local id = C.studioDraft
    local g, rec
    if GEN and GEN.Get and id ~= nil then g, rec = Safe(GEN.Get, id) end
    if type(g) == "table" then
        -- The editor gets the draft; only its own Save keeps anything.
        AddRow(rows, L["Open in the editor"], function()
            local ed = E.RouteEditor
            if ed and ed.work and ed.dirty then C:EditFail(L["You have unsaved changes. Save them first."]); return end
            if Safe(GEN.Open, GEN, id) then C:Hide() end
        end)
        if not g.protected and C.EditDraftCopy then
            AddRow(rows, L["Edit a copy here"], function() C:EditDraftCopy(id) end)
        end
        local lines = GEN.ReviewLines and Safe(GEN.ReviewLines, g, rec)
        if type(lines) == "table" then
            for j = 1, math.min(#lines, C.MAX_REVIEW_LINES) do
                local t = Str(lines[j])
                if t ~= "" then AddRow(rows, t, nil, t) end
            end
        end
    else
        AddRow(rows, type(rec) == "string" and rec or L["That draft is damaged and can't be opened."])
    end
    AddRow(rows, L["Studio"], function() C:OpenEmbedded("@studio", L["Studio"]) end)
end

---------------------------------------------------------------------------
-- Trading desk
---------------------------------------------------------------------------
local function Store()
    local TD = E.TradingDesk
    return TD and TD.Store and Safe(TD.Store)
end

Pages["@market"] = function(rows)
    local TD = E.TradingDesk
    local store = Store()
    local ids = store and TD.Watched and Safe(TD.Watched, store)
    if type(ids) == "table" then
        for j = 1, math.min(#ids, TD.MAX_WATCH or 60) do
            local id = Finite(ids[j])
            if id and id > 0 and id % 1 == 0 then
                local line = Str(Safe(TD.WatchLine, TD, id))
                AddRow(rows, line, function()
                    C.marketItem = id
                    C:OpenEmbedded("@marketitem", L["Market"])
                end, line)
            end
        end
    end
    if #rows == 0 then AddRow(rows, L["Nothing on your watchlist. Add an item: /ag market watch <item>."]) end
end

Pages["@marketitem"] = function(rows)
    local TD = E.TradingDesk
    local id = Finite(C.marketItem)
    if TD and id then
        AddRow(rows, Str(Safe(TD.WatchLine, TD, id)))
        -- The range from your own scans; nothing when there are none.
        local range = TD.RangeOf and Safe(TD.RangeOf, TD, id, nil, 30)
        local lines = type(range) == "table" and TD.RangeLines and Safe(TD.RangeLines, range, 30)
        if type(lines) == "table" then
            for j = 1, math.min(#lines, 100) do AddRow(rows, Str(lines[j])) end
        end
        AddRow(rows, L["Take off watchlist"], function() C:RemoveMarketItem(id) end)
    end
    AddRow(rows, L["Market"], function() C:OpenEmbedded("@market", L["Market"]) end)
end

-- A whole item id from 1 up, or nil.
function C.ItemId(text)
    text = Str(text):match("^%s*(%d+)%s*$")
    local id = tonumber(text)
    if not id or id < 1 or id > C.MAX_ITEM_ID or id % 1 ~= 0 then return nil end
    return id
end

-- The id in the box onto the watchlist. True when it was added.
function C:AddMarketItem(text)
    local TD = E.TradingDesk
    if text == nil and self.marketInput then text = self.marketInput:GetText() end
    local id = C.ItemId(text)
    if not id then self:Notify(L["Type an item id: a whole number."]); return false end
    local store = Store()
    if not (store and TD.Watch) then self:Notify(L["That tool isn't in this version."]); return false end
    local ok, why = Safe(TD.Watch, store, id)
    if not ok then
        local name = Str(E.ItemName and Safe(E.ItemName, E, id))
        if name == "" then name = "#" .. id end
        if why == "full" then self:Notify((L["Your watchlist is full (%d items). Take one off first: /ag market watch remove <item>."]):format(TD.MAX_WATCH or 60))
        else self:Notify((L["%s is on your watchlist already."]):format(name)) end
        return false
    end
    if self.marketInput then self.marketInput:SetText("") end
    self.embedRows = nil
    if self:IsShown() then self:Render() end
    return true
end

-- Off the watchlist, only when you ask.
function C:RemoveMarketItem(id)
    local TD = E.TradingDesk
    local store = Store()
    if store and TD.Unwatch then Safe(TD.Unwatch, store, id) end
    C.marketItem = nil
    return self:OpenEmbedded("@market", L["Market"])
end

---------------------------------------------------------------------------
-- The specialist windows
---------------------------------------------------------------------------
C.specialistWindows = setmetatable({}, { __mode = "k" })

-- The usual glass back (Theme.lua keeps each window's own see-through).
local function Unpaint(f)
    local opts = E.SharedGlass and E.SharedGlass[f]
    if opts and not opts.explicit and E.ApplyGlassStyle then E.ApplyGlassStyle(f, opts.alpha) end
end

-- A frame the game protects is never touched.
local function Protected(w) return w.IsProtected and Safe(w.IsProtected, w) == true end
C.IsProtectedFrame = Protected

function C:SkinSpecialist(w)
    if not (w and w.CreateTexture and w.SetBackdropColor) or Protected(w) then return end
    -- Never repainted in a fight: once it ends (ConceptA.lua).
    if U.Fighting() then self.specialistDeferred = true; return end
    local buttons = type(w.buttons) == "table" and w.buttons or {}
    if not self.Enabled() then
        if w.conceptAOrnament then
            w.conceptAOrnament:Hide()
            if w.conceptAStrip then w.conceptAStrip:Hide() end
            if w.conceptAView then w.conceptAView:Hide() end
            Unpaint(w)
            for _, b in ipairs(buttons) do Unpaint(b) end
        end
        return
    end
    if not w.conceptAOrnament then
        local o = w:CreateTexture(nil, "ARTWORK", nil, 1)
        o:SetSize(104, 13)
        o:SetPoint("TOP", w, "TOP", 0, 0)
        o:SetTexture(C.ART_ORNAMENT)
        o:SetAlpha(0.65)
        w.conceptAOrnament = o
        local strip = w:CreateTexture(nil, "BACKGROUND", nil, 1)
        strip:SetPoint("TOPLEFT", 2, -2)
        strip:SetPoint("TOPRIGHT", -2, -2)
        strip:SetHeight(30)
        strip:SetTexture(C.ART_SHEEN)
        w.conceptAStrip = strip
    end
    local art = self:ArtOn()
    w.conceptAOrnament:SetShown(art)
    w.conceptAStrip:SetShown(art)
    if w.conceptAView then w.conceptAView:Show() end
    self:Paint(w, "root", false, 0.97)
    for _, b in ipairs(buttons) do self:Paint(b, "button") end
end

-- The list windows' results in the dashboard (ConceptA.lua's own page).
local function Viewable(w) return type(w.cols) == "table" and type(w.SetColumns) == "function" end

function C:TrackSpecialist(w)
    if not (w and w.CreateTexture and w.SetBackdropColor) or Protected(w) then return end
    if self.specialistWindows[w] then self:SkinSpecialist(w); return end
    self.specialistWindows[w] = true
    if w.HookScript then w:HookScript("OnShow", function() C:SkinSpecialist(w) end) end
    if type(w.SetButtons) == "function" and hooksecurefunc then
        hooksecurefunc(w, "SetButtons", function(self) C:SkinSpecialist(self) end)
    end
    if Viewable(w) and w.CreateTexture then
        local b = U.Button(w, L["Show in the dashboard"], function() C:ShowSpecialist(w) end)
        b:SetSize(150, 22)
        b:SetPoint("TOPRIGHT", -8, -6)
        b:Hide()
        w.conceptAView = b
    end
    self:SkinSpecialist(w)
end

function C:ShowSpecialist(w)
    if U.Fighting() or not w then return false end
    self.specialistSource = w
    w:Hide()
    self:Show()
    return self:OpenEmbedded("@specialist", L["Results"])
end

-- Back to the list window (its own buttons do the rest there).
local function BackToWindow(w, button)
    if U.Fighting() then return end
    C:Hide()
    w:Show()
    if button then
        local click = button.GetScript and button:GetScript("OnClick")
        if click then
            local ok, err = pcall(click, button, "LeftButton")
            if not ok then U.Report("specialist button", err) end
        end
    end
end

C.EMBED_TITLES["@specialist"] = L["Results"]
C.EMBED_NATIVE["@specialist"] = function() local w = C.specialistSource; if w then BackToWindow(w) end end

Pages["@specialist"] = function(rows)
    local w = C.specialistSource
    if not (w and type(w.data) == "table") then AddRow(rows, L["This page has nothing to show yet."]); return end
    AddRow(rows, L["Open in its own window"], function() BackToWindow(w) end)
    -- Its own actions, run in its own window when you pick one.
    for j = 1, math.min(#(type(w.buttons) == "table" and w.buttons or {}), 12) do
        local b = w.buttons[j]
        local label = b and b:IsShown() and Str(U.ButtonText(b)) or ""
        if label ~= "" then AddRow(rows, label, function() BackToWindow(w, b) end, L["Open in its own window"]) end
    end
    for c = 1, math.min(#w.data, 4) do
        local col = w.data[c]
        if type(col) == "table" then
            if #w.data > 1 then AddRow(rows, (L["Column %d"]):format(c)) end
            for j = 1, math.min(#col, 450) do
                local t = Str(col[j])
                if t ~= "" then AddRow(rows, t, nil, t) end
            end
        end
    end
end

-- AetherGuide's own dialogs (never Blizzard's or another add-on's): named
-- here one by one.
-- Development overlay 6: AetherGuide's own named windows (each made by
-- this add-on: the route editor and its share text, route choices, class
-- macros, the dungeon floor view, feedback, gear offers, quest tidy, the
-- spec picker, step reports, the tour card and the import, export and
-- inspector dialogs; development overlay 7 adds the welcome and news
-- windows). The Hardcore emergency panel keeps its own look.
C.OWN_DIALOGS = { "AetherGuideRouteEditor", "AetherGuideShareText", "AetherGuideRouteChoices", "AetherGuideMacros",
    "AetherGuideDungeonFloorView", "AetherGuideFeedback", "AetherGuideGearOffer", "AetherGuideQuestTidy",
    "AetherGuideSpecPicker", "AetherGuideStepReport", "AetherGuideTourCard", "AetherGuideImportDialog",
    "AetherGuideExportDialog", "AetherGuideInspectorDialog", "AetherGuideWelcomeFrame", "AetherGuideNewsFrame" }
-- AetherGuide's other named windows, listed by the window check only (never
-- restyled: the tracker and its parts, map and minimap overlays, the
-- Hardcore panel, bars and timers keep their own look).
C.AUDIT_ONLY = { "AetherGuideConceptADashboard", "AetherGuideConceptAExchange", "AetherGuideDashboard",
    "AetherGuideTrackerFrame", "AetherGuideTrackerPill", "AetherGuideStepDrawer", "AetherGuideZoneBanner",
    "AetherGuideSidePanel", "AetherGuideStepPreview", "AetherGuideArrowFrame", "AetherGuideMinimapArrow",
    "AetherGuideRouteNotice", "AetherGuidePartyNudge", "AetherGuideGroupBar", "AetherGuideSpeedTimer",
    "AetherGuideRecipeVendors", "AetherGuideGatherHeat", "AetherGuideIncidentHeat", "AetherGuideEmergencyPanel",
    "AetherGuideItemStartMarkers", "AetherGuideRouteLinesMap", "AetherGuideRouteLinesMinimap",
    "AetherGuideWorldMapOverlay", "AetherGuideMenu" }
local OWN = {}
for _, name in ipairs(C.OWN_DIALOGS) do OWN[name] = true end

function C:SkinOwnDialogs()
    if U.Fighting() then self.specialistDeferred = true; return end
    for _, name in ipairs(C.OWN_DIALOGS) do
        local w = _G[name]
        if type(w) == "table" and (self.Enabled() or self.specialistWindows[w]) then self:TrackSpecialist(w) end
    end
end

-- Each named window: "missing" (not made yet), "styled" (Concept A's look)
-- or "own" (its own look).
function C:WindowAudit()
    local out, seen = {}, {}
    local function Add(name, w)
        if seen[name] then return end
        seen[name] = true
        local state = "missing"
        if type(w) == "table" then
            local styled = (self.Enabled() and self.specialistWindows[w] and not Protected(w))
                or w == self.frame or w == self.exchange
            state = styled and "styled" or "own"
        end
        out[#out + 1] = { name = name, state = state }
    end
    for _, name in ipairs(C.OWN_DIALOGS) do Add(name, _G[name]) end
    for _, name in ipairs(C.AUDIT_ONLY) do Add(name, _G[name]) end
    -- The shared list windows, once made (Guidance.lua).
    local made = E.Guidance and E.Guidance.windows
    if type(made) == "table" then
        for name, w in pairs(made) do
            if type(name) == "string" and name:sub(1, 11) == "AetherGuide" then Add(name, w) end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- A named window made later (they're made the first time they open): its
-- look follows as soon as it gets its glass, outside a fight.
if hooksecurefunc and type(E.ApplyGlassStyle) == "function" then
    hooksecurefunc(E, "ApplyGlassStyle", function(w)
        if type(w) ~= "table" or not w.GetName or C.specialistWindows[w] or not C.Enabled() then return end
        local name = Safe(w.GetName, w)
        if not OWN[name] then return end
        if U.Fighting() then C.specialistDeferred = true else C:TrackSpecialist(w) end
    end)
end

function C:SkinAllSpecialists()
    for w in pairs(self.specialistWindows) do self:SkinSpecialist(w) end
end

if hooksecurefunc then
    local G = E.Guidance
    if G and type(G.ListWindow) == "function" then
        hooksecurefunc(G, "ListWindow", function(self, name)
            local w = type(self) == "table" and self.windows and self.windows[name]
            if w then C:TrackSpecialist(w) end
        end)
    end
    local RE = E.RouteEditor
    if RE and type(RE.Open) == "function" then
        hooksecurefunc(RE, "Open", function()
            local w = _G.AetherGuideRouteEditor
            if w then C:TrackSpecialist(w) end
        end)
    end
end

E:RegisterCallback("ENGINE_READY", function() C:SkinOwnDialogs() end)
E:RegisterCallback("GLASS_THEME_APPLIED", function()
    C:SkinOwnDialogs()
    C:SkinAllSpecialists()
end)
