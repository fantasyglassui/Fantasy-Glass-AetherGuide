-- AetherGuide/SidePanel.lua
-- A side panel that fits the moment (5.0 #103): a small glass panel next to
-- the tracker with the few tools for what you're doing right now.
--   * Questing: the next steps (/ag now), the other spot when the step has
--     one (/ag alt) and how much room is left in your quest log.
--   * In a dungeon: the dungeon plan, the boss cards and your role's notes.
--   * Crafting (the profession window is open, or the step is a craft or a
--     skill target): the next craft and the shopping list.
--   * Traveling (on a flight, or the step is far off or in another zone):
--     flight advice, where to bind and how sure the arrow's path is.
--   * Trading (6.0: a vendor, the auction house, the mailbox or the bank is
--     open): what to sell or keep, your wealth and where your gold goes.
-- SP.Context decides which, from plain facts, so it can be tested. The panel
-- is off by default; /ag panel turns it on and off. Its buttons only run
-- slash commands, so nothing here is protected in combat.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = {}
E.SidePanel = SP

SP.FAR = 1000           -- yards: further than this, the step counts as travel
SP.WIDTH = 150
SP.LOG_LOW = 3          -- free quest log slots left before the tidy button shows

E:RegisterSetting({
    key = "sidePanel", section = "display", default = false,
    label = L["Side panel for what you're doing"],
    tooltip = L["Show a small panel next to the tracker with the tools for what you're doing now: questing, a dungeon, crafting or traveling. /ag panel turns it on and off."],
    onChange = function() SP:Refresh() end,
})

local function On() return E:GetSetting("sidePanel") == true end

---------------------------------------------------------------------------
-- What you're doing (pure)
---------------------------------------------------------------------------

-- facts = { instanceType, tradeSkillOpen, shopOpen, onTaxi, stepAction,
--           stepMap, playerMap, distance }
-- Returns "dungeon", "crafting", "trading", "traveling" or "questing".
function SP.Context(facts)
    facts = facts or {}
    if facts.instanceType == "party" then return "dungeon" end
    if facts.tradeSkillOpen then return "crafting" end
    if facts.shopOpen then return "trading" end
    if facts.onTaxi then return "traveling" end
    local a = facts.stepAction
    if a == "CRAFT" or a == "SKILL_TARGET" then return "crafting" end
    local sm, pm = tonumber(facts.stepMap), tonumber(facts.playerMap)
    if sm and pm and sm ~= pm then return "traveling" end
    if tonumber(facts.distance) and facts.distance > SP.FAR then return "traveling" end
    return "questing"
end

SP.TITLES = {
    questing = L["Questing"],
    dungeon = L["Dungeon"],
    crafting = L["Crafting"],
    traveling = L["Traveling"],
    trading = L["Trading"],
}

-- The rows for a context: { word = slash word, label = ... } for a button,
-- { text = ... } for a line. info = { hasAlt, logUsed, logMax, role,
-- flightLine, pathText, projectLine, radar, combos, gps, gpsLine, journey,
-- trip, pins, offRoute, returnLine, nearby }. Pure.
function SP.Rows(context, info)
    info = info or {}
    local rows = {}
    local function Button(word, label) rows[#rows + 1] = { word = word, label = label } end
    local function Line(text) if text and text ~= "" then rows[#rows + 1] = { text = text } end end
    if context == "dungeon" then
        Button("dungeonplan", L["Dungeon plan"])
        Button("bosses", L["Boss cards"])
        Button("bosscard", L["Next boss by role"])
        if info.role then Line((L["Your role: %s"]):format(info.role)) else Line(L["Set your role with /ag role."]) end
        if info.isTank then Button("tanktips", L["Tank tips"]) end
        Button("checklist", L["Checklist"])
        Line(info.checklist)
        Button("dungeonatlas", L["Dungeon atlas"])
        Line(info.groupSync)
    elseif context == "crafting" then
        Button("nextcraft", L["Next craft"])
        Button("shoplist", L["Shopping list"])
        if info.projectLine then
            Line(info.projectLine)
            Button("project", L["Crafting project"])
        end
    elseif context == "trading" then
        Button("sellplan", L["Sell or keep"])
        Line(info.sellLine)
        Button("wealth", L["Your wealth"])
        if info.spending then Button("expenses", L["Where gold goes"]) end
    elseif context == "traveling" then
        Line(info.flightLine)
        Line(info.gpsLine)
        if info.gps then Button("gps", L["Directions"]) end
        if info.journey then Button("journey", L["Journey"]) end
        Button("flights", L["Flight paths"])
        Button("bind", L["Where to bind"])
        if info.trip then Button("trip", L["Your trip"]) end
        if info.pins then Button("pins", L["Your places"]) end
        Line(info.pathText)
    else
        Line(info.returnLine)
        if info.offRoute then Button("return", L["Back to the route"]) end
        Button("now", L["Next steps"])
        if info.hasAlt then Button("alt", L["Other spot"]) end
        if info.afterRun then Button("afterrun", L["After the dungeon"]) end
        if info.briefing then Button("briefing", L["Dungeon briefing"]) end
        if info.nearby then Button("nearby", L["Worth a detour"]) end
        local used, max = tonumber(info.logUsed), tonumber(info.logMax)
        if used and max then
            Line((L["Quest log: %d of %d"]):format(used, max))
            if max - used <= SP.LOG_LOW then Button("tidy", L["Make room"]) end
        end
        -- 6.0: quests you can take nearby (QuestIntel.lua) and quests to do together (QuestCombos.lua).
        local near = tonumber(info.radar)
        if near and near > 0 then
            Line((L["Quests you can take nearby: %d"]):format(near))
            Button("radar", L["Quests near you"])
        end
        if (tonumber(info.combos) or 0) > 0 then Button("combos", L["Quests to do together"]) end
    end
    return rows
end

-- Rows other files add (6.0): SP:AddRows(fn), fn(context, info) returns
-- more rows in the same shapes, or nil. They go after the panel's own.
SP.extraRows = {}
function SP:AddRows(fn)
    if type(fn) == "function" then self.extraRows[#self.extraRows + 1] = fn end
end

function SP:MoreRows(context, info, rows)
    for _, fn in ipairs(self.extraRows) do
        local ok, more = pcall(fn, context, info)
        if not ok then E:ReportError("side panel", more)
        elseif type(more) == "table" then
            for _, r in ipairs(more) do rows[#rows + 1] = r end
        end
    end
    return rows
end

---------------------------------------------------------------------------
-- Facts from the game
---------------------------------------------------------------------------

SP.tradeSkillOpen = false

function SP:Facts()
    local facts = { tradeSkillOpen = self.tradeSkillOpen }
    local MT, Sp = E.MoneyTrend, E.Spending
    local open = Sp and Sp.open or {}
    facts.shopOpen = (MT and MT.open and MT.open.merchant) or open.auction or open.mail or open.bank or nil
    if IsInInstance then
        local inside, kind = IsInInstance()
        if inside then facts.instanceType = E.Plain(kind) end
    end
    facts.onTaxi = UnitOnTaxi and E.Plain(UnitOnTaxi("player")) and true or false
    local step = E.GetActiveStep and E:GetActiveStep()
    if step then
        facts.stepAction = step.action
        facts.stepMap = E.GetStepPoint and E:GetStepPoint(step) or step.zoneMapId
        facts.playerMap = C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player"))
        facts.distance = E.GetDistanceToStep and E:GetDistanceToStep(step)
    end
    return facts, step
end

function SP:Info(context, step)
    local info = {}
    if context == "questing" then
        local GE = E.GuideEngine
        info.hasAlt = GE and GE.AltSpot and GE:AltSpot(step) ~= nil
        local Tidy = E.QuestLogTidy
        if Tidy and Tidy.LogQuests and Tidy.MaxQuests then
            info.logUsed, info.logMax = #Tidy:LogQuests(), Tidy:MaxQuests()
        end
        local DC = E.DungeonCompanion
        if DC then
            local a = DC.After and DC.After()
            info.afterRun = a ~= nil and time ~= nil and time() - (a.at or 0) <= DC.AFTER_FOR
            local g = DC.BriefFor and DC:BriefFor(step, E.GetActiveGuide and E:GetActiveGuide())
            info.briefing = g ~= nil and g ~= false
        end
        local QI = E.QuestIntel
        if QI and QI.SideCount then
            local ok, n = pcall(QI.SideCount, QI)
            if ok then info.radar = n end
        end
        local QC = E.QuestCombos
        if QC and QC.Combos and E:GetSetting("questCombos") then
            local ok, list = pcall(QC.Combos, QC)
            if ok and type(list) == "table" then info.combos = #list end
        end
        local RR = E.ReturnRoute
        if RR and RR.off then
            info.offRoute = true
            local ok, line = pcall(RR.Line, RR)
            if ok then info.returnLine = line end
        end
        info.nearby = E.SmartDetours ~= nil and E.SmartDetours.line ~= nil
    elseif context == "dungeon" then
        local DD = E.DungeonData
        local role = DD and DD.Role and DD:Role()
        if role then
            info.role = DD.ROLE_NAMES and DD.ROLE_NAMES[role] or role
            info.isTank = role == "tank"
        end
        local DC, DS = E.DungeonCompanion, E.DungeonSync
        if DC and DC.PanelLine then
            local ok, line = pcall(DC.PanelLine, DC)
            if ok then info.checklist = line end
        end
        if DS and DS.PanelLine then
            local ok, line = pcall(DS.PanelLine, DS)
            if ok then info.groupSync = line end
        end
    elseif context == "crafting" then
        local CPJ = E.CraftProjects
        if CPJ and CPJ.PanelLine then
            local ok, line = pcall(CPJ.PanelLine, CPJ)
            if ok then info.projectLine = line end
        end
    elseif context == "trading" then
        local Wl = E.Wealth
        if Wl and Wl.SellPlanCached then
            local ok, plan = pcall(Wl.SellPlanCached, Wl)
            if ok and plan then info.sellLine = Wl.PlanSummary(plan) end
        end
        info.spending = E:GetSetting("recordSpending") == true
    elseif context == "traveling" then
        info.gps = E.AdventureGPS ~= nil
        info.gpsLine = E.AdventureGPS and E.AdventureGPS.line or nil
        info.journey = E.Journey ~= nil and step ~= nil
        local IT = E.Itinerary
        info.trip = IT ~= nil and #IT.Trip().stops > 0
        info.pins = E.MyPins ~= nil and type(AetherGuideDB) == "table" and type(AetherGuideDB.myPins) == "table" and #AetherGuideDB.myPins > 0
        local W = E.Wayfinding
        if W then
            if W.FlightLine then
                local ok, line = pcall(W.FlightLine, W)
                if ok then info.flightLine = line end
            end
            if W.ConfidenceShort then
                local ok, text = pcall(W.ConfidenceShort, W)
                if ok and text then info.pathText = text end
            elseif W.PathState and W.PATH_TEXT then
                local ok, state = pcall(W.PathState, W)
                if ok and state then info.pathText = W.PATH_TEXT[state] end
            end
        end
    end
    return info
end

-- Your pinned commands (9263, DashboardSettings.lua) at the end, whatever
-- you're doing, each with a word under it when it won't do much now.
function SP.PinnedRows(rows, palette)
    rows = rows or {}
    if palette == nil then
        local S = E.DashboardSettings
        palette = S and S.Palette and S.Palette() or {}
    end
    if #palette == 0 then return rows end
    rows[#rows + 1] = { text = E:ThemeText("|cffffd966") .. L["Pinned"] .. "|r", pinned = true }
    for _, p in ipairs(palette) do
        rows[#rows + 1] = { word = p.word, label = p.label, hint = p.hint, pinned = true }
        if p.hint then rows[#rows + 1] = { text = "|cff99aabb" .. p.hint .. "|r", pinned = true } end
    end
    return rows
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------

local panel, title
local buttons, lines = {}, {}

local function Run(word, rest)
    local c = E.slashCommands and E.slashCommands[word]
    if c and c.fn then c.fn(rest or "") end
end

local function Build()
    if panel or not CreateFrame or not UIParent then return panel end
    local tracker = _G.AetherGuideTrackerFrame
    if not tracker then return nil end
    panel = CreateFrame("Frame", "AetherGuideSidePanel", tracker, "BackdropTemplate")
    panel:SetWidth(SP.WIDTH)
    panel:SetHeight(60)
    E.ApplyGlassStyle(panel, 0.85)
    if E.RoundGlass then E.RoundGlass(panel, 12) end
    title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -8)
    title:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -8)
    title:SetJustifyH("LEFT")
    if E.StyleTitle then E:StyleTitle(title) elseif E.Tint then E:Tint(title, "SetTextColor", "accent", 1) end
    panel:Hide()
    return panel
end

local function Button(i)
    if buttons[i] then return buttons[i] end
    local b = E.CreateGlassButton(panel, SP.WIDTH - 20, 20, "")
    if E.RoundGlass then E.RoundGlass(b, "pill", true) end
    b:SetScript("OnClick", E:Guard("side panel", function(self)
        if self.word then Run(self.word, self.rest) end
        SP:Refresh()
    end))
    b:SetScript("OnEnter", function(self)
        if not (GameTooltip and self.word) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("/ag " .. self.word .. (self.rest and (" " .. self.rest) or ""), 1, 0.85, 0.42, 1, true)
        local c = E.slashCommands and E.slashCommands[self.word]
        if c and c.help then GameTooltip:AddLine(tostring(c.help), 0.9, 0.9, 0.9, true) end
        if self.hint then GameTooltip:AddLine(self.hint, 1, 0.82, 0.38, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    buttons[i] = b
    return b
end

local function Line(i)
    if lines[i] then return lines[i] end
    local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetWidth(SP.WIDTH - 20)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(true) end
    lines[i] = fs
    return fs
end

-- Next to the tracker, on the side with more room.
local function Dock()
    local tracker = _G.AetherGuideTrackerFrame
    panel:ClearAllPoints()
    local left = tracker.GetLeft and tracker:GetLeft()
    local width = UIParent.GetWidth and UIParent:GetWidth()
    if left and width and left + (tracker:GetWidth() or 0) / 2 > width / 2 then
        panel:SetPoint("TOPRIGHT", tracker, "TOPLEFT", -6, 0)
    else
        panel:SetPoint("TOPLEFT", tracker, "TOPRIGHT", 6, 0)
    end
end

function SP:Refresh()
    if not On() then
        if panel then panel:Hide() end
        return nil
    end
    local facts, step = self:Facts()
    local context = SP.Context(facts)
    local info = self:Info(context, step)
    local rows = SP.PinnedRows(self:MoreRows(context, info, SP.Rows(context, info)))
    self.context, self.rows = context, rows
    if not Build() then return context end
    title:SetText(SP.TITLES[context] or "")
    local y, nb, nl = -28, 0, 0
    for _, r in ipairs(rows) do
        if r.word then
            nb = nb + 1
            local b = Button(nb)
            b.word, b.rest, b.hint = r.word, r.rest, r.hint
            if b.label then b.label:SetText(r.label) elseif b.SetText then b:SetText(r.label) end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y)
            b:Show()
            y = y - 24
        else
            nl = nl + 1
            local fs = Line(nl)
            fs:SetText(r.text)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, y - 2)
            fs:Show()
            y = y - (fs:GetStringHeight() or 12) - 6
        end
    end
    for i = nb + 1, #buttons do buttons[i].word = nil; buttons[i]:Hide() end
    for i = nl + 1, #lines do lines[i]:Hide() end
    panel:SetHeight(-y + 6)
    Dock()
    panel:Show()
    return context
end

function SP:Frame() return panel end

local function Refresh() SP:Refresh() end

-- /ag panel pin <word>, unpin <word>, pins: your pinned commands (9263).
local PIN_WHY = { unknown = "There's no /ag command called that. /ag help lists them.",
    full = "You can pin %d commands. Unpin one first." }
function SP.PinCommand(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    local S = E.DashboardSettings
    if not S then return false end
    if word == "pin" or word == "unpin" then
        if arg == "" then E:Print(L["Which command? /ag panel pin bags"]); return true end
        local ok, why = S.SetPinned(arg, word == "pin")
        if ok then
            local w = arg:lower():gsub("^/?ag%s+", "")
            E:Print((word == "pin" and L["/ag %s is pinned."] or L["/ag %s is unpinned."]):format(w))
        else
            E:Print((L[PIN_WHY[why] or PIN_WHY.unknown]):format(S.PIN_MAX))
        end
        SP:Refresh()
        return true
    elseif word == "pins" then
        local pal = S.Palette()
        if #pal == 0 then E:Print(L["Nothing pinned. Pin a command in the dashboard's Commands settings, or /ag panel pin <command>."]); return true end
        E:Print(L["Pinned commands:"])
        for _, p in ipairs(pal) do
            AetherGuide.Out("  " .. p.label .. (p.help ~= "" and (": " .. p.help) or "") .. (p.hint and ("  (" .. p.hint .. ")") or ""))
        end
        return true
    end
    return false
end

E:RegisterSlash("panel", function(rest)
    if SP.PinCommand(rest) then return end
    local on = not On()
    E:SetSetting("sidePanel", on)
    E:Print(on and L["Side panel on."] or L["Side panel off."])
    SP:Refresh()
end, L["a side panel with the tools for what you're doing now, on or off; pin, unpin or pins for your pinned commands"])

E:RegisterCallback("STEP_CHANGED", Refresh)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "SidePanel", Refresh)
E:OnGameEvent("PLAYER_ENTERING_WORLD", "SidePanel", Refresh)
E:OnGameEvent("TRADE_SKILL_SHOW", "SidePanel", function() SP.tradeSkillOpen = true; SP:Refresh() end)
E:OnGameEvent("TRADE_SKILL_CLOSE", "SidePanel", function() SP.tradeSkillOpen = false; SP:Refresh() end)
E:OnGameEvent("CRAFT_SHOW", "SidePanel", function() SP.tradeSkillOpen = true; SP:Refresh() end)
E:OnGameEvent("CRAFT_CLOSE", "SidePanel", function() SP.tradeSkillOpen = false; SP:Refresh() end)
for _, ev in ipairs({ "MERCHANT_SHOW", "AUCTION_HOUSE_SHOW", "MAIL_SHOW", "BANKFRAME_OPENED" }) do
    E:OnGameEvent(ev, "SidePanel", Refresh)
end
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("sidePanel", 2, function() return On() or (panel ~= nil and panel:IsShown()) end, Refresh)
end
