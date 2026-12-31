-- AetherGuide/GlassTracker.lua
-- The Modern Glass tracker (DEV14): one charcoal surface over the classic
-- tracker's place. The classic tracker frame stays the controller of
-- position and visibility (and its buttons do the work); while Modern
-- Glass is on it waits under a hidden parent so its own look never shows
-- beside this one. With the "Modern Glass tracker" setting off, the classic
-- tracker comes back as it was. Switching only happens out of combat.
-- The card follows the design target: the zone and a Settings button, the
-- objective in the strongest type, the NPC, one note line, one tinted box
-- per risk, "Up next" and one step, then Back / Skip / Undo Skip / Next
-- (Next the one blue button). Its size follows the Tracker scale setting
-- (else the glass look's scale) and its text the tracker font settings.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local C, G = E.ConceptA, E.GlassFrame
if not (C and G) then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local tracker, host, scroll, body, headerText, parking, shopCard
local active, pendingSwitch
local upcomingOpen = true
local updateQueued
C.GLASS_TRACKER_EXTRAS = C.GLASS_TRACKER_EXTRAS or {}
local lastStep
local Queue

local function Click(part)
    local button = E.trackerParts[part]
    if button then
        if button:IsEnabled() then button:Click() end
        return
    end
    -- The classic tracker isn't made while this one is used (UI.lua, 10.0): the same action.
    local act = E.TrackerActions and E.TrackerActions[part]
    if act then act() end
end

local function Travel()
    if C:Show() then C:OpenEmbedded("@travelitinerary") end
end

-- One warning for one risk: the step's danger rating and what your own
-- characters met there become one line ("High danger • 5 deaths in 5
-- tries"); other hazards (a patrol, an elite, Hardcore advice) keep their
-- own line, each once. Returns the lines (with the plain colour codes off)
-- and the providers they came from. Pure on its inputs but for the rating.
C.DANGER_PROVIDERS = { stepDanger = true, dangerEvidence = true }
function C.TrackerWarnings(step, critical, providers)
    local out, from, seen = {}, {}, {}
    local danger
    local SD, DE = E.StepDanger, E.DangerEvidence
    local hasDanger = false
    for j, line in ipairs(critical or {}) do
        if C.DANGER_PROVIDERS[providers and providers[j] or ""] then hasDanger = true end
    end
    if hasDanger and step and SD and SD.Rate then
        local rating, _, why = C.U.Safe(SD.Rate, SD, step)
        local word = rating == "high" and L["High danger"] or rating == "medium" and L["Some danger"] or nil
        local rec = DE and DE.StepRecord and C.U.Safe(DE.StepRecord, DE, step)
        local tries = rec and DE.Tries and DE.Tries(rec) or 0
        local evidence
        if rec and tries > 0 then
            if (rec.deaths or 0) > 1 then evidence = (L["%d deaths in %d tries"]):format(rec.deaths, tries)
            elseif rec.deaths == 1 then evidence = (L["1 death in %d tries"]):format(tries)
            elseif (rec.close or 0) > 1 then evidence = (L["%d close calls in %d tries"]):format(rec.close, tries)
            elseif rec.close == 1 then evidence = (L["1 close call in %d tries"]):format(tries) end
        end
        if word or evidence then
            local reason = evidence or (type(why) == "table" and type(why[1]) == "string" and why[1]) or nil
            danger = word and reason and (L["%s • %s"]):format(word, reason) or word or reason
        end
    end
    if danger then out[1], from[1], seen[danger] = danger, "danger", true end
    for j, line in ipairs(critical or {}) do
        local id = providers and providers[j]
        if not (danger and C.DANGER_PROVIDERS[id or ""]) then
            local plain = tostring(line):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if plain ~= "" and not seen[plain] then
                seen[plain] = true
                out[#out + 1], from[#out + 1] = plain, id
            end
        end
    end
    return out, from
end

-- Advice under the objective (E.TrackerAdvice: turn-ins in one hub, bag
-- space before a zone, ...): { { text, tone, tipTitle, tip } } in the
-- providers' order. A provider returns one line or a list of them.
function C.AdviceLines(step, guide, index, where, limit)
    local out = {}
    local list = {}
    -- Stable for equal priority. Stop once the requesting surface is full.
    -- Required warnings are collected separately and are never truncated.
    for _,p in ipairs(E.TrackerAdvice or {}) do
        local i=#list+1
        while i>1 and (list[i-1].order or 50)>(p.order or 50) do
            list[i]=list[i-1]
            i=i-1
        end
        list[i]=p
    end
    for _, p in ipairs(list) do
        local ok, r = pcall(p.fn, step, guide, index, where)
        if ok and type(r) == "table" then
            if r.text then r = { r } end
            for _, line in ipairs(r) do
                if type(line) == "table" and type(line.text) == "string" and line.text ~= "" then
                    line.provider = p.id
                    out[#out + 1] = line
                    if limit and #out>=limit then return out end
                end
            end
        end
    end
    return out
end

-- The tracker's one note line: the first line of the step's notes that
-- says something the objective and the NPC line don't (a turn-in note that
-- only names the quest and its NPC again is left out). Colour codes off.
-- Pure but for the quest's name.
function C.TrackerNote(text, step, npc)
    if type(text) ~= "string" or text == "" then return nil end
    local quest = step and step.questId and E.QuestTitle and C.U.Safe(E.QuestTitle, E, step.questId)
    quest = type(quest) == "string" and quest ~= "" and quest or nil
    for line in (text .. "\n"):gmatch("(.-)\n") do
        local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", "")
        -- The NPC's name as shown (no quotes) against the note's, quotes or not.
        local bare = C.PlainNpcName and C.PlainNpcName(plain) or plain
        local who = npc and C.PlainNpcName and C.PlainNpcName(npc) or npc
        local repeats = who and quest and bare:find(who, 1, true) and bare:find(quest, 1, true)
        if plain ~= "" and not repeats then return plain end
    end
    return nil
end

-- The tracker's size: your tracker scale (Tracker scale, else the glass
-- look's scale), its see-through (Tracker opacity).
function C.GlassTrackerScale()
    local wanted = tonumber(C.U.Setting and C.U.Setting("conceptATrackerScale"))
    if wanted and wanted > 0 then return math.max(.65, math.min(1.3, wanted)) end
    local cfg = E.GetGlassConfig and E.GetGlassConfig() or {}
    local scale = tonumber(cfg.scale)
    return scale and scale > 0 and math.max(.65, math.min(1.35, scale)) or 1
end
local function TrackerOpacity()
    if C:Contrast() then return 1 end
    local a = tonumber(C.U.Setting and C.U.Setting("conceptATrackerAlpha"))
    if a and a > 0 then return math.max(.65, math.min(1, a)) end
    return .96
end

C.GLASS_TRACKER_W = 340
-- The footer's widths: Back, Skip, Undo Skip (Next takes the rest).
C.GLASS_TRACKER_FOOTER = { 56, 56, 86 }
C.GLASS_TRACKER_TOP, C.GLASS_TRACKER_FOOT = 40, 48
C.GLASS_TRACKER_PAD = 12

-- The arrow just above the tracker (the "Arrow above the tracker" setting,
-- on by default): while the Glass tracker shows, else the arrow's own window.
function C:ArrowAboveTracker()
    return active == true and tracker ~= nil and tracker:IsShown() and E:GetSetting("glassArrowAbove") ~= false
        and not (E.ArrowWindow and E.ArrowWindow:ArrowOnly())
end
function C:DockArrow()
    local AW = E.ArrowWindow
    if not (AW and AW.Dock) then return end
    AW:Dock(self:ArrowAboveTracker() and tracker or nil)
end

-- 9.0: the zone's shopping list (ZoneShop.lua), a small card under the
-- objective: "Shopping for <zone>", the vendor items (each vendor's place
-- once) then the Auction House ones, how many each, a count of the items
-- that can't be bought, "and N more", Full list, Next town and Dismiss.
-- 10.0: vendor rows come under their town ("on the way" first), the vendor
-- is a button that sets a waypoint there, and "Have 3 (2 in the bank)" shows
-- under an item the bank holds some of. Returns the y under it. Never drawn
-- in combat (the caller asks ZoneShop, which says no).
C.GLASS_SHOP_PAD = 10
local function ShopText(value, x, y, w, size, tone, weight, justify)
    local text = G.Take(shopCard, "text")
    G.SetFont(text, size, weight, true)
    G.SetTone(text,tone)
    text:SetJustifyH(justify or "LEFT")
    text:SetHeight(0)
    text:SetWordWrap(true)
    text:SetText(value or "")
    G.Place(text, shopCard, x, y, w)
    local shown = text.glassSize or size
    return y + math.max(shown, G.TextHeight(text, value, w, shown))
end
local function ShopButton(label, run, x, y, w)
    local button = G.Take(shopCard, "button")
    G.Style(button, label, run, "button")
    G.SetFont(button.label, 11, "bold")
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", 8, 0)
    button.label:SetPoint("RIGHT", -6, 0)
    G.Place(button, shopCard, x, y, w, 22)
    G.FitLabel(button)
    return button
end
-- A vendor's name as a quiet button: a waypoint to that vendor.
local function ShopVendor(label, spot, x, y, w)
    local button = G.Take(shopCard, "button")
    local BL = E.BuyList
    local run = spot and BL and BL.GoTo and function() BL.GoTo(spot) end or nil
    G.Style(button, label, run, "plain", run and L["Set a waypoint to this vendor."] or label)
    G.SetFont(button.label, 11)
    button.label:ClearAllPoints()
    button.label:SetPoint("LEFT", 0, 0)
    button.label:SetPoint("RIGHT", 0, 0)
    G.Place(button, shopCard, x, y, w, 16)
    G.FitLabel(button)
    return y + 16, button
end
local function DrawShop(view, width, top, record)
    local ZS = E.ZoneShop
    local pad = C.GLASS_SHOP_PAD
    local inner = width - pad * 2
    local countW = 92
    -- Its glass is made the first time a zone has a list (9.0 memory).
    if not shopCard.glass then G.Skin(shopCard, G.STATE.row, .9, 8) end
    G.Reset(shopCard)
    local y = ShopText(view.title, pad, pad, inner, 12, "white", "bold") + 6
    local shown = { title = view.title, rows = {}, places = {}, notes = {}, more = view.more }
    for _, group in ipairs(view.groups) do
        y = ShopText(G.Caps(group.label), pad, y, inner, 10, "label", "bold") + 3
        for _, row in ipairs(group.rows) do
            if row.place and group.kind == "vendor" then
                local vendorButton
                if row.spot then
                    y, vendorButton = ShopVendor(row.place, row.spot, pad, y, inner)
                    y = y + 2
                    shown.vendorButtons = shown.vendorButtons or {}
                    shown.vendorButtons[#shown.vendorButtons + 1] = vendorButton
                else
                    y = ShopText(row.place, pad, y, inner, 11, "muted") + 2
                end
                shown.places[#shown.places + 1] = row.place
            end
            ShopText(row.quantity, pad + inner - countW, y, countW, 11, "accent", "bold", "RIGHT")
            y = ShopText(row.name, pad, y, inner - countW - 4, 12, "white") + 2
            if row.have then y = ShopText(row.have, pad, y, inner, 11, "muted") + 2 end
            shown.rows[#shown.rows + 1] = { name = row.name, quantity = row.quantity, kind = group.kind, have = row.have }
            if row.place and group.kind ~= "vendor" then
                y = ShopText(row.place, pad, y, inner, 11, "muted") + 2
                shown.places[#shown.places + 1] = row.place
            end
        end
        y = y + 4
    end
    for _, note in ipairs(view.notes) do
        y = ShopText(note, pad, y, inner, 11, "quiet") + 4
        shown.notes[#shown.notes + 1] = note
    end
    -- The footer: "and N more" over it; Full list, Next town and Dismiss.
    local dismissW, fullW, laterW = 64, 66, 72
    y = y + 2
    if view.more > 0 then
        shown.moreText = (L["and %d more"]):format(view.more)
        y = ShopText(shown.moreText, pad, y, inner, 11, "muted") + 4
    end
    local full = ShopButton(L["Full list"], function() ZS:OpenFull() end, pad + inner - dismissW - laterW - fullW - 12, y, fullW)
    local later = ShopButton(L["Next town"], function() ZS:RemindLater() end, pad + inner - dismissW - laterW - 6, y, laterW)
    later.tip = L["Remind me at the next town: the list comes back when you walk into a town with a vendor."]
    local dismiss = ShopButton(L["Dismiss"], function() ZS:Dismiss() end, pad + inner - dismissW, y, dismissW)
    shown.buttons = { { label = L["Full list"], button = full }, { label = L["Next town"], button = later },
        { label = L["Dismiss"], button = dismiss } }
    y = y + 22 + pad
    G.Place(shopCard, body, 0, top, width, y)
    shown.height = y
    record.shop = shown
    return top + y
end

local function Draw()
    if not tracker then return end
    local visible = active and host:IsShown() and (not E.ArrowWindow or not E.ArrowWindow:ArrowOnly())
    tracker:SetShown(visible)
    if not visible then
        if C.glassMenu then C.glassMenu:Hide() end
        C:DockArrow()
        return
    end
    local step, index, guide = C:Active()
    if lastStep ~= step then
        scroll:SetVerticalScroll(0)
        lastStep = step
    end
    local scale = C.GlassTrackerScale()
    if tracker:GetScale() ~= scale then tracker:SetScale(scale) end
    local opacity = TrackerOpacity()
    G.Opacity(tracker, opacity)
    C:GlassTrackerLayout()
    -- The tracker's quieter words stay readable on the world behind it.
    local backdrop = { G.STATE.tracker, opacity }
    body.glassBackdrop = backdrop
    G.SetTone(headerText, "muted", backdrop)
    C:GlassTrackerMoveLook()
    local width = tracker:GetWidth() - 36
    local y = 0
    G.Reset(body)
    local record = { buttons = C.glassTrackerButtons, warnings = {}, next = {}, scale = scale }
    record.objective=step
    C.glassTrackerLayout = record
    local D,F=E.RemasterStyle,E.TrackerFocus
    record.advice,record.skin={},D:Skin()
    D:Chrome(tracker,"top")
    local trip=F:Read()
    F:Footer(tracker,trip)
    if trip then
        shopCard:Hide()
        record.header=L["Active trip"]
        headerText:SetText(record.header)
        G.SetTone(headerText,"accent",backdrop)
        y=F:Draw(trip,body,width,record)
    else
    local snap = C:TrackerSnapshot()
    -- The zone you're heading for (the step's map), else the guide.
    local location
    if step and step.zoneMapId and C_Map and C_Map.GetMapInfo then
        local info = C.U.Safe(C_Map.GetMapInfo, step.zoneMapId)
        location = info and C.U.Str(C.U.Plain(info.name))
        if location == "" then location = nil end
    end
    local header = location or (guide and guide.title) or L["Select a Guide..."]
    G.SetFont(headerText, 12, "bold", true)
    headerText:SetText(G.Words(header))
    G.SetTone(headerText,"accent",backdrop)
    record.header = header
    -- The objective in the strongest type, then who it's with, then one note.
    local title = step and C.GlassDescribe(step) or guide and L["Route complete"] or L["No active guide selected."]
    y = G.Line(body, title, 0, y, width, 18, "white", "bold", true, 6)
    record.title = title
    local npc = step and C.StepNpc and C.StepNpc(step, false)
    if npc then y = G.Line(body, npc, 0, y, width, 13, "white", nil, true, 4) end
    record.npc = npc
    local instructions = snap and snap.primary
    if not instructions or instructions == "" then
        instructions = step and (E.GetStepNote and E:GetStepNote(step, guide, index) or step.note)
    end
    local note = C.TrackerNote(instructions, step, npc)
    if D:Detail()~="brief" and note and note ~= title then
        y = G.Line(body, note, 0, y, width, 12, "muted", nil, true, 4)
        record.note = note
    end
    -- Warnings: one box for each risk.
    if snap then
        local lines = C.TrackerWarnings(step, snap.critical, snap.criticalProviders)
        for _, warning in ipairs(lines) do
            y = G.Warning(body, "!   "..warning, 0, y + 6, width, 12, true) + 2
            record.warnings[#record.warnings + 1] = warning
        end
    end
    local safety=E.ConnectedTrip and E.ConnectedTrip.safety
    local group,ready=D:PartnerStatus()
    if group then
        if ready then y=G.Line(body,group,0,y,width,13,"accent","bold",true,5)
        else
            record.warnings[#record.warnings+1]=group
            y=G.Warning(body,"!   "..group,0,y+6,width,12,true)+2
        end
    elseif safety and safety.hold then
        record.warnings[#record.warnings+1]=safety.hold
        y=G.Warning(body,"!   "..safety.hold,0,y+6,width,12,true)+2
    end
    local objectives = C.ObjectiveRows(step)
    if step and guide and index and #guide.steps>0 and (not objectives or #objectives==0) then
        local label=("%d / %d"):format(index,#guide.steps)
        record.position=label
        y=G.Rule(body,0,y+4,width)
        y=G.Line(body,"Step   "..label,0,y,width,12,"accent","bold",true,5)
        y=G.Progress(body,(index-1)/#guide.steps,0,y,width)
    end
    if objectives and #objectives > 0 then y = y + 2 end
    for _, row in ipairs(objectives or {}) do
        local count = row.have and row.need and ("%d / %d"):format(row.have, row.need)
        local countWidth = count and math.min(width*.45,G.Grow(74,true)) or 0
        if count then G.Line(body, count, width - countWidth, y, countWidth, 12, "accent", "bold", true) end
        y = G.Line(body, row.label, 0, y, width - countWidth, 12, "white", nil, true)
        if row.progress then y = G.Progress(body, row.progress, 0, y, width) end
    end
    local hint=E.TrackerFocus:Tip(record,step,guide,index)
    if hint then
        y=G.Hint(body,"+   "..hint.text,0,y+3,width,12,"caution",hint.tipTitle,hint.tip,true)
    end
    if step then
        local arrival, direction = C:TravelContext(step)
        if arrival then
            y = G.Rule(body, 0, y + 6, width)
            local actionY = y + 2
            y = G.Line(body, direction or L["Travel"], 0, y, width - 104, 12, "white", "bold", true)
            y = G.Line(body, arrival, 0, y, width - 104, 11, "muted", nil, true)
            y = math.max(y, G.Action(body, L["Travel details"], Travel, width - 98, actionY, 98))
        end
    end
    -- The zone's shopping list, when there is one (ZoneShop.lua).
    local ZS = E.ZoneShop
    local shop = ZS and not (C.U.Fighting and C.U.Fighting()) and C.U.Safe(ZS.Card, ZS) or nil
    if type(shop) == "table" then
        y = DrawShop(shop, width, y + 8, record) + 2
    else
        shopCard:Hide()
    end
    -- What other files add (DuoSync.lua: your group's steps).
    for _, extra in ipairs(C.GLASS_TRACKER_EXTRAS or {}) do
        local ok, below = pcall(extra, G, body, y, width, record)
        if ok and type(below) == "number" then y = below end
    end
    -- Up next: one step.
    local steps = step and D:Detail()~="brief" and C:Steps(guide, index + 1, C.TRACKER_NEXT) or {}
    if #steps > 0 then
        y = G.Line(body, G.Caps(L["Up next"]), 0, y + 8, width, 11, "label", "bold", true, 3)
        record.upNext = G.Caps(L["Up next"])
        for i = 1, #steps do
            local text = C.GlassDescribe(steps[i].step)
            y = G.Line(body, text, 0, y, width, 12, "white", nil, true, 2)
            record.next[#record.next + 1] = text
        end
    end
    end
    body:SetSize(width, math.max(y, 1))
    local chrome = C.glassTrackerTop + C.glassTrackerFoot
    local screenRoom = math.max(chrome+54, math.min(600,(UIParent:GetHeight()-24)/scale,(tracker:GetTop() or UIParent:GetHeight())-12))
    tracker:SetHeight(math.min(y + chrome, screenRoom))
    record.height = y + chrome
    C:DockArrow()
    record.arrowAbove = C:ArrowAboveTracker()
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll() or 0, scroll:GetVerticalScrollRange() or 0))
    if E.RuntimeHealth and E.RuntimeHealth.active then E.RuntimeHealth:Tracker(guide,step,index) end
end
C.TRACKER_NEXT = 1

---------------------------------------------------------------------------
-- Its size with the text (Feature 10): the width, the header, the footer
-- and the buttons grow with the text size (and the tracker's own font
-- size), up to C.GLASS_TRACKER_GROW times, so larger words wrap or fit
-- instead of being cut. Laid out again only when that changes.
---------------------------------------------------------------------------
C.GLASS_TRACKER_GROW = 1.6
function C.GlassTrackerMeasures()
    local grow = math.min(C.GLASS_TRACKER_GROW, G.Grow(1000, true) / 1000)
    local function N(n) return math.floor(n * grow + 0.5) end
    local m = { grow = grow, width = N(C.GLASS_TRACKER_W), top = N(C.GLASS_TRACKER_TOP), foot = N(C.GLASS_TRACKER_FOOT),
        buttonH = N(26), settingsH = N(22), gap = 8, pad = C.GLASS_TRACKER_PAD, widths = {} }
    local target=E.RemasterStyle:Target()
    m.buttonH=math.max(target,m.buttonH)
    m.settingsH=math.max(target,m.settingsH)
    m.top=math.max(m.top,m.settingsH+8)
    m.foot=math.max(m.foot,m.buttonH+8)
    for i, w in ipairs(C.GLASS_TRACKER_FOOTER) do m.widths[i] = N(w) end
    m.widths[4] = m.width - m.pad * 2 - m.gap * 3 - m.widths[1] - m.widths[2] - m.widths[3]
    m.settingsW = N(70)
    return m
end
C.glassTrackerTop, C.glassTrackerFoot = C.GLASS_TRACKER_TOP, C.GLASS_TRACKER_FOOT

-- How wide a button must be for its label at full size (the text and its insets).
function C.LabelNeed(label)
    if not (label and label.GetStringWidth) then return 0 end
    if label.SetWidth then label:SetWidth(0) end
    local w = label:GetStringWidth()
    w = w and tonumber(w) or 0
    return math.ceil(w + 24) -- G.Button keeps 22 beside its label
end

-- The footer's widths (10-705): each button at least as wide as its label
-- needs, Next the rest; when they can't all fit, the room is shared by what
-- each needs (the label then shrinks a little, Theme.lua FitLabel). Pure.
function C.FooterWidths(base, need, room)
    local n = #base
    local out, used = {}, 0
    for i = 1, n - 1 do out[i] = math.max(base[i], need[i] or 0); used = used + out[i] end
    out[n] = room - used
    if out[n] >= (need[n] or 0) then return out end
    local total = 0
    for i = 1, n do total = total + math.max(base[i], need[i] or 0) end
    used = 0
    for i = 1, n - 1 do out[i] = math.floor(room * math.max(base[i], need[i] or 0) / total); used = used + out[i] end
    out[n] = room - used
    return out
end
local laidOut
function C:GlassTrackerLayout(force)
    if not tracker then return end
    local m = C.GlassTrackerMeasures()
    local key = m.grow.."/"..m.buttonH.."/"..m.settingsH.."/"..E:TextLocale()
    if laidOut == key and not force then return end
    laidOut = key
    C.glassTrackerTop, C.glassTrackerFoot, C.glassTrackerMeasures = m.top, m.foot, m
    tracker:SetWidth(m.width)
    local settings = tracker.settings
    -- 10.0 (10-705): longer words (German, Russian) get the room they need.
    G.SetFont(settings.label, 11, "bold")
    m.settingsW = math.max(m.settingsW, math.min(140, C.LabelNeed(settings.label)))
    settings:ClearAllPoints()
    settings:SetSize(m.settingsW, m.settingsH)
    settings:SetPoint("TOPRIGHT", -10, -math.floor((m.top - m.settingsH) / 2))
    G.SetFont(settings.label, 11, "bold")
    G.FitLabel(settings)
    local help = tracker.help
    help:ClearAllPoints()
    help:SetSize(m.settingsH, m.settingsH)
    help:SetPoint("RIGHT", settings, "LEFT", -8, 0)
    G.SetFont(help.label, 12, "bold")
    local guides = tracker.guides
    G.SetFont(guides.label, 11, "bold")
    m.guidesW = math.max(math.floor(64 * m.grow), math.min(134, C.LabelNeed(guides.label)))
    guides:ClearAllPoints()
    guides:SetSize(m.guidesW, m.settingsH)
    guides:SetPoint("RIGHT", help, "LEFT", -8, 0)
    G.FitLabel(guides)
    local mid = -math.floor(m.top / 2)
    local titleY, inset = mid, m.settingsW + m.settingsH + m.guidesW + 34
    -- Give the zone a separate line if translated controls take up most of it.
    if m.width - m.pad - inset < 110 * m.grow then
        titleY, inset = -m.top - G.Grow(8, true), m.pad
        m.top = m.top + G.Grow(22, true)
        C.glassTrackerTop = m.top
    end
    headerText:ClearAllPoints()
    headerText:SetPoint("LEFT", tracker, "TOPLEFT", m.pad, titleY)
    headerText:SetPoint("RIGHT", tracker, "TOPRIGHT", -inset, titleY)
    G.SetFont(headerText, 12, "bold", true)
    local hint = tracker.moveHint
    hint:ClearAllPoints()
    hint:SetPoint("LEFT", tracker, "TOPLEFT", m.pad - 12, mid)
    hint:SetPoint("RIGHT", tracker, "TOPRIGHT", -(m.settingsW + m.settingsH + 18), mid)
    hint:SetHeight(m.settingsH)
    G.SetFont(hint.label, 11, "bold", true)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", m.pad, -m.top)
    scroll:SetPoint("BOTTOMRIGHT", -m.pad, m.foot)
    local need = {}
    for i, b in ipairs(C.glassTrackerButtons or {}) do
        G.SetFont(b.button.label, 12, "bold")
        need[i] = C.LabelNeed(b.button.label)
    end
    if #need == #m.widths then m.widths = C.FooterWidths(m.widths, need, m.width - m.pad * 2 - m.gap * (#need - 1)) end
    local x = m.pad
    for i, b in ipairs(C.glassTrackerButtons or {}) do
        local button = b.button
        button:ClearAllPoints()
        button:SetSize(m.widths[i], m.buttonH)
        button:SetPoint("BOTTOMLEFT", x, math.floor((m.foot - m.buttonH) / 2))
        x = x + m.widths[i] + m.gap
        G.SetFont(button.label, 12, "bold")
        G.FitLabel(button)
    end
end

---------------------------------------------------------------------------
-- Moving it (Feature 7). The lock is AetherGuideDB.locked, as /ag lock and
-- the "Lock tracker position" setting have it: off (nil) by default, so
-- the tracker drags as it always has. "Unlock to move" also shows that it
-- is movable (an outline, a hint) until you lock it. Letting go lines it
-- up with the screen's edges and centre lines (within 12) when "Snap to
-- screen edges" is on; the classic frame keeps the place (AetherGuideDB.
-- point) and the docked arrow moves with the tracker. Nothing moves in a
-- fight.
---------------------------------------------------------------------------
local moving -- unlocked to move: outline and hint shown
function C:TrackerLocked() return AetherGuideDB ~= nil and AetherGuideDB.locked == true end
function C:TrackerMoveMode() return moving == true end
local function Fighting() return (C.U and C.U.Fighting and C.U.Fighting()) or (InCombatLockdown and InCombatLockdown()) or false end
local function Say(text) if AetherGuide.Out then AetherGuide.Out(text) end end

local function Outline()
    tracker.outline = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = tracker:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(G.TONES.accent[1], G.TONES.accent[2], G.TONES.accent[3], .7)
        if side == "TOP" or side == "BOTTOM" then
            t:SetPoint(side .. "LEFT", -2, side == "TOP" and 2 or -2); t:SetPoint(side .. "RIGHT", 2, side == "TOP" and 2 or -2); t:SetHeight(2)
        else
            t:SetPoint("TOP" .. side, side == "LEFT" and -2 or 2, 2); t:SetPoint("BOTTOM" .. side, side == "LEFT" and -2 or 2, -2); t:SetWidth(2)
        end
        t:Hide()
        tracker.outline[#tracker.outline + 1] = t
    end
end

function C:GlassTrackerMoveLook()
    if not tracker then return end
    local on = moving == true
    if on and not tracker.outline then Outline() end
    for _, t in ipairs(tracker.outline or {}) do t:SetShown(on) end
    tracker.moveHint:SetShown(on)
    if on then G.SetTone(tracker.moveHint.label, "accent", { G.STATE.tracker, TrackerOpacity() }) end
    headerText:SetShown(not on)
    tracker.guides:SetShown(not on)
end

-- Lock (true) or unlock to move (false). Unlocking waits for the end of a
-- fight; locking never has to. Returns true when done.
function C:SetTrackerLocked(lock)
    if not lock and Fighting() then Say(L["Not in a fight. Try again after it."]); return false end
    if AetherGuideDB then AetherGuideDB.locked = lock and true or false end
    moving = not lock
    self:GlassTrackerMoveLook()
    if E.FireEvent then E:FireEvent("SETTING_CHANGED", "locked", lock and true or false) end
    return true
end

-- Where the tracker goes when you let go: its rect in UIParent units
-- (left, top: top-left origin, y down), the screen, the classic frame's
-- scale (it keeps the place) and whether to snap. Returns the saved point
-- and the left and top it lined up to. Pure but for Snap.
function C.TrackerDropPoint(left, top, w, h, sw, sh, hostScale, snap)
    if snap and E.Snap and E.Snap.PlaceLines then left, top = E.Snap.PlaceLines(left, top, w, h, sw, sh) end
    hostScale = (tonumber(hostScale) or 1) > 0 and hostScale or 1
    return { "TOPLEFT", "UIParent", "TOPLEFT", left / hostScale, -top / hostScale }, left, top
end

function C:GlassTrackerDragStart()
    if not tracker or Fighting() or self:TrackerLocked() then return end
    if self.glassMenu then self.glassMenu:Hide() end
    tracker:SetMovable(true)
    tracker:StartMoving()
    tracker.glassMoving = true
end

function C:GlassTrackerDragStop()
    if not (tracker and tracker.glassMoving) then return end
    tracker.glassMoving = nil
    tracker:StopMovingOrSizing()
    tracker.displayCentered=nil
    local ts = tracker:GetScale() or 1
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local l, t = tracker:GetLeft(), tracker:GetTop()
    local point
    if l and t and sw and sh then
        point = C.TrackerDropPoint(l * ts, sh - t * ts, tracker:GetWidth() * ts, tracker:GetHeight() * ts, sw, sh,
            host:GetScale() or 1, E:GetSetting("snapTracker") ~= false)
    else
        local p, _, rel, x, y = tracker:GetPoint()
        local ratio = ts / math.max(.01, host:GetScale() or 1)
        point = { p, "UIParent", rel, (x or 0) * ratio, (y or 0) * ratio }
    end
    host:ClearAllPoints()
    host:SetPoint(point[1], UIParent, point[3], point[4], point[5])
    if AetherGuideDB then AetherGuideDB.point = point end
    tracker:ClearAllPoints()
    tracker:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    Draw()
end

-- Back to where it starts (out of a fight).
function C:ResetTrackerPosition()
    if Fighting() then Say(L["Not in a fight. Try again after it."]); return false end
    if E.ResetTrackerLayout then E.ResetTrackerLayout()
    elseif host then
        host:ClearAllPoints()
        host:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -180)
        if AetherGuideDB then AetherGuideDB.point = { "TOPLEFT", "UIParent", "TOPLEFT", 40, -180 } end
    end
    if tracker then
        tracker:ClearAllPoints()
        tracker:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    end
    Queue()
    return true
end

-- The tracker size steps (the Tracker scale setting's): -1 smaller, +1 larger.
function C:StepTrackerSize(delta)
    local list = C.TRACKER_SCALES or {}
    local now = tonumber(E:GetSetting("conceptATrackerScale")) or 0
    local at = 1
    for i, c in ipairs(list) do if c.value == now then at = i end end
    local i = math.max(1, math.min(#list, at + (delta or 0)))
    if list[i] and list[i].value ~= now then E:SetSetting("conceptATrackerScale", list[i].value) end
    return list[i] and list[i].value
end
function C:TrackerSizeLabel()
    local now = tonumber(E:GetSetting("conceptATrackerScale")) or 0
    for _, c in ipairs(C.TRACKER_SCALES or {}) do if c.value == now then return c.label end end
    return ("%d%%"):format(math.floor(now * 100 + 0.5))
end

---------------------------------------------------------------------------
-- The Settings menu: a small Glass card under the button. Made once.
---------------------------------------------------------------------------
C.GLASS_MENU_W = 236
local function MenuRows()
    local snapOn = E:GetSetting("snapTracker") ~= false
    local rows={
        { key = "state", text = C:TrackerLocked() and L["Tracker position: locked"] or L["Tracker position: can be moved"] },
        { key = "lock", label = moving and L["Lock"] or L["Unlock to move"],
            run = function() C:SetTrackerLocked(moving == true); C.glassMenu:Hide() end },
        { key = "snap", label = (L["%s: %s"]):format(L["Snap to screen edges"], snapOn and L["On"] or L["Off"]),
            run = function() E:SetSetting("snapTracker", not snapOn); C:GlassTrackerMenuDraw() end },
        { key = "reset", label = L["Reset position"], run = function() if C:ResetTrackerPosition() then C.glassMenu:Hide() end end },
        { key = "size", label = (L["%s: %s"]):format(L["Tracker size"], C:TrackerSizeLabel()) },
        {key="appearance",label=L["Appearance"],run=function() C.glassMenu:Hide();E.RemasterStyle:Open() end},
        {key="journey",label=L["Journey"],run=function() C.glassMenu:Hide();E.CampaignJourney:Open("journey") end},
        { key = "all", label = L["All tracker settings"], run = function() C.glassMenu:Hide(); E:ShowSettingsSection("display") end },
        { key = "help", label = L["Help"], run = function() C.glassMenu:Hide(); if E.GlassHelp then E.GlassHelp:Open("trackermenu") end end },
    }
    if C.glassTrackerLayout and C.glassTrackerLayout.tipKey then
        table.insert(rows,#rows,{key="dismiss",label="Dismiss suggestion",run=function()
            E.TrackerFocus:Dismiss();C.glassMenu:Hide()
        end})
    end
    return rows
end

function C:GlassTrackerMenuDraw()
    local menu = self.glassMenu
    if not menu then return end
    local m = C.GlassTrackerMeasures()
    local w = math.floor(C.GLASS_MENU_W * m.grow + 0.5)
    local rowH, pad = G.Grow(28, true), 8
    menu:SetWidth(w)
    G.Reset(menu.body)
    local y = pad
    local record, focus = {}, {}
    for _, row in ipairs(MenuRows()) do
        if row.text then
            y = G.Line(menu.body, row.text, 12, y + 2, w - 24, 11, "muted", "bold", true, 6)
        elseif row.key == "size" then
            local label = G.Line(menu.body, row.label, 12, y + math.floor((rowH - G.Grow(12, true)) / 2), w - 24 - rowH * 2 - 8, 12, "white", nil, true, 0)
            local list = C.TRACKER_SCALES or {}
            local now = tonumber(E:GetSetting("conceptATrackerScale")) or 0
            local first, last = list[1] and list[1].value == now, list[#list] and list[#list].value == now
            local smaller = G.Take(menu.body, "button")
            G.Style(smaller, "-", not first and function() C:StepTrackerSize(-1); C:GlassTrackerMenuDraw() end or nil, "button", L["Smaller"])
            G.Place(smaller, menu.body, w - pad - rowH * 2 - 4, y, rowH, rowH)
            local larger = G.Take(menu.body, "button")
            G.Style(larger, "+", not last and function() C:StepTrackerSize(1); C:GlassTrackerMenuDraw() end or nil, "button", L["Larger"])
            G.Place(larger, menu.body, w - pad - rowH, y, rowH, rowH)
            for _, b in ipairs({ smaller, larger }) do
                b.label:ClearAllPoints(); b.label:SetPoint("CENTER", 0, 0); b.label:SetJustifyH("CENTER")
                G.SetFont(b.label, 14, "bold", true)
            end
            focus[#focus + 1] = { key = "smaller", region = smaller, label = L["Smaller"] }
            focus[#focus + 1] = { key = "larger", region = larger, label = L["Larger"] }
            y = math.max(label, y + rowH) + 4
        else
            local button = G.Take(menu.body, "button")
            G.Style(button, row.label, row.run, "row")
            G.SetFont(button.label, 12, nil, true)
            button.label:ClearAllPoints()
            button.label:SetPoint("LEFT", 10, 0); button.label:SetPoint("RIGHT", -8, 0); button.label:SetJustifyH("LEFT")
            G.Place(button, menu.body, pad, y, w - pad * 2, rowH)
            G.FitLabel(button)
            focus[#focus + 1] = { key = row.key, region = button, label = row.label }
            y = y + rowH + 4
        end
        record[#record + 1] = row.text or row.label
    end
    menu:SetHeight(y + pad - 4)
    C.glassTrackerMenuRows = record
    menu.focusItems = focus
    -- Drawn again (a size step, the snap toggle): the ring stays on the
    -- same row, or the nearest one that can still be used.
    if menu.focusKey then C:GlassTrackerMenuFocus(menu.focusKey) end
end

---------------------------------------------------------------------------
-- The menu without the mouse (10-104): Tab and Shift-Tab, or the arrows,
-- walk its rows; Enter or Space uses the one in focus; Escape closes it.
-- The ring is the dashboard's (2 px, the accent; yellow with high
-- contrast). In a fight, or while another text box has the keys, every
-- key goes on to the game.
---------------------------------------------------------------------------
local function Usable(r)
    return r ~= nil and r.run ~= nil and r:IsShown() == true and (not r.IsEnabled or r:IsEnabled() ~= false)
end

function C:GlassTrackerMenuFocusList()
    local out, menu = {}, self.glassMenu
    if not (menu and menu:IsShown()) then return out end
    for _, item in ipairs(menu.focusItems or {}) do
        if Usable(item.region) then out[#out + 1] = item end
    end
    return out
end

local function MenuRing(menu)
    local ring = menu.focusRing
    if ring then return ring end
    ring = CreateFrame("Frame", nil, menu)
    ring:SetFrameStrata("TOOLTIP")
    ring:EnableMouse(false)
    ring.lines = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = ring:CreateTexture(nil, "OVERLAY")
        if side == "TOP" or side == "BOTTOM" then
            t:SetPoint(side .. "LEFT", 0, 0); t:SetPoint(side .. "RIGHT", 0, 0); t:SetHeight(2)
        else
            t:SetPoint("TOP" .. side, 0, 0); t:SetPoint("BOTTOM" .. side, 0, 0); t:SetWidth(2)
        end
        ring.lines[#ring.lines + 1] = t
    end
    menu.focusRing = ring
    return ring
end

-- Puts the ring on the row with this key (or, if it can't be used now, the
-- row after it, else the one before); nil takes it away.
function C:GlassTrackerMenuFocus(key)
    local menu = self.glassMenu
    if not menu then return nil end
    local item
    if key then
        local all, at = menu.focusItems or {}, nil
        for i, it in ipairs(all) do if it.key == key then at = i end end
        if at then
            for i = at, #all do if Usable(all[i].region) then item = all[i]; break end end
            if not item then for i = at - 1, 1, -1 do if Usable(all[i].region) then item = all[i]; break end end end
        end
    end
    if not item then
        if menu.focusRing then menu.focusRing:Hide() end
        menu.focusKey, self.glassMenuFocus = nil, nil
        return nil
    end
    local ring = MenuRing(menu)
    local c=E.RemasterStyle:Tone("caution")
    for _, t in ipairs(ring.lines) do t:SetColorTexture(c[1], c[2], c[3], 1) end
    ring:ClearAllPoints()
    ring:SetPoint("TOPLEFT", item.region, "TOPLEFT", -3, 3)
    ring:SetPoint("BOTTOMRIGHT", item.region, "BOTTOMRIGHT", 3, -3)
    ring:Show()
    menu.focusKey, self.glassMenuFocus = item.key, item
    local enter = item.region.GetScript and item.region:GetScript("OnEnter")
    if enter then pcall(enter, item.region) end
    return item
end

function C:GlassTrackerMenuMove(delta)
    local list = self:GlassTrackerMenuFocusList()
    if #list == 0 then self:GlassTrackerMenuFocus(nil); return nil end
    local at = 0
    local key = self.glassMenu and self.glassMenu.focusKey
    for i, item in ipairs(list) do if item.key == key then at = i end end
    local i
    if at == 0 then i = (delta or 1) >= 0 and 1 or #list
    else i = (at - 1 + (delta or 1)) % #list + 1 end
    return self:GlassTrackerMenuFocus(list[i].key)
end

local function TypingElsewhere()
    return GetCurrentKeyBoardFocus ~= nil and GetCurrentKeyBoardFocus() ~= nil
end

-- true when the key was the menu's; false sends it on to the game.
function C:GlassTrackerMenuKey(key)
    key = tostring(key or "")
    local menu = self.glassMenu
    if not (menu and menu:IsShown()) or Fighting() or TypingElsewhere() then return false end
    if key == "ESCAPE" then menu:Hide(); return true end
    if key == "TAB" then
        self:GlassTrackerMenuMove((IsShiftKeyDown and IsShiftKeyDown()) and -1 or 1)
        return true
    end
    if not menu.focusKey then return false end
    if key == "DOWN" or key == "RIGHT" then self:GlassTrackerMenuMove(1); return true end
    if key == "UP" or key == "LEFT" then self:GlassTrackerMenuMove(-1); return true end
    if key == "ENTER" or key == "SPACE" then
        local item = self.glassMenuFocus
        if not (item and Usable(item.region)) then return false end
        local run = item.region.run
        if run then
            local ok, err = pcall(run)
            if not ok and C.U and C.U.Report then C.U.Report("key", err) end
        end
        return true
    end
    return false
end

function C:GlassTrackerMenu(show)
    if not tracker then return end
    local menu = self.glassMenu
    if not menu then
        menu = G.Surface(UIParent, 1, "AetherGuideGlassTrackerMenu", G.STATE.window)
        menu:SetFrameStrata("DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        menu.body = G.Canvas(menu)
        menu.body:SetAllPoints()
        if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideGlassTrackerMenu") end
        if menu.EnableKeyboard then menu:EnableKeyboard(true) end
        E.CompanionNav:Keys(menu,"GlassTrackerMenuKey")
        menu:HookScript("OnHide", function()
            local had = menu.focusKey ~= nil
            C:GlassTrackerMenuFocus(nil)
            if had and GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
        end)
        menu:Hide()
        self.glassMenu = menu
    end
    if show == nil then show = not menu:IsShown() end
    if not show then menu:Hide(); return false end
    menu:ClearAllPoints()
    menu:SetScale(tracker:GetScale() or 1)
    menu:SetPoint("TOPRIGHT", tracker.settings, "BOTTOMRIGHT", 0, -4)
    self:GlassTrackerMenuDraw()
    menu:Show()
    if E.Gamepad and E.Gamepad.Connect then E.Gamepad:Connect() end
    return true
end

Queue = function()
    if updateQueued then return end
    local token={}
    updateQueued=token
    local function refresh(request)
        if updateQueued~=request then return end
        updateQueued=false
        if E.FoundationRecovery then E.FoundationRecovery:Draw("GlassTracker",Draw) else Draw() end
    end
    if C_Timer and C_Timer.After then
        local original=token
        if pcall(C_Timer.After,0,function() refresh(original) end) or updateQueued~=token then return end
        E.jobMetrics.timerFallbacks=E.jobMetrics.timerFallbacks+1
        -- A late callback from a failed timer cannot consume a future request.
        token={}
        updateQueued=token
    end
    if not E:AddJob("glassTrackerRefresh",function() refresh(token);return true end,
        {owner="GlassTracker",oncePerFrame=true}) then updateQueued=false end
end

-- A redraw of the Glass tracker, queued (one per frame), while it is the
-- tracker on screen or about to be; with the classic tracker nothing.
local function GlassOwns() return active or C.TrackerEnabled() == true end
function C:ReflowTracker() if GlassOwns() then return Queue() end end
function C:TrackerPreview() if GlassOwns() then return Queue() end end

-- Is the Modern Glass tracker the one on screen?
function C:GlassTrackerActive() return active == true end

-- Follow the "Modern Glass tracker" setting. The classic frame keeps the
-- position and visibility: a hidden parent keeps its chrome and mouse
-- targets from coming back when a profile, compact mode or a skin updates
-- its children. Reparenting waits for the end of a fight.
function C:GlassTrackerSwitch()
    if not (tracker and host) then return end
    local want = C.TrackerEnabled() == true
    if want == active then pendingSwitch = nil; return end
    if C.U and C.U.Fighting and C.U.Fighting() then pendingSwitch = true; return end
    pendingSwitch = nil
    active = want
    host:SetParent(want and parking or UIParent)
    if not want then
        tracker:Hide()
        -- Back on the classic tracker: its next-step chips (UI.lua) again.
        if E.RefreshTrackerChips then pcall(E.RefreshTrackerChips) end
    end
    if E.ArrowWindow and E.ArrowWindow.Sync then E.ArrowWindow:Sync() end
    Queue()
end

E:RegisterCallback("ENGINE_READY", function()
    if tracker or not (E.trackerParts and E.trackerParts.frame) then return end
    C.glassTrackerTried = true
    host = E.trackerParts.frame
    parking = CreateFrame("Frame", nil, UIParent)
    parking:Hide()
    -- Its own OnShow and OnHide scripts do not run under a hidden parent.
    -- The separate arrow still shares the tracker visibility state.
    local function VisibilityChanged()
        if E.ArrowWindow then E.ArrowWindow:Sync() end
        Queue()
    end
    tracker = G.Surface(UIParent, .96, nil, G.STATE.tracker)
    C.tripTracker=tracker
    tracker:SetFrameStrata("MEDIUM")
    tracker:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    tracker:SetSize(C.GLASS_TRACKER_W, 200)
    tracker:SetClampedToScreen(true)
    tracker:EnableMouse(true)
    tracker:RegisterForDrag("LeftButton")
    tracker:SetScript("OnDragStart", function() C:GlassTrackerDragStart() end)
    tracker:SetScript("OnDragStop", function() C:GlassTrackerDragStop() end)
    -- Settings, as a word: a small menu (move, snap, reset, size, all).
    local settings = G.Button(tracker)
    G.Style(settings, L["Settings"], function() C:GlassTrackerMenu() end, "button", L["Move, lock or resize the tracker"])
    tracker.settings = settings
    -- 10.0 (10-204): "?" beside Settings opens the tracker's help (GlassHelp.lua).
    local help = G.Button(tracker)
    G.Style(help, "?", function() if E.GlassHelp then E.GlassHelp:Open("tracker") end end, "button", L["Help"])
    help.label:ClearAllPoints()
    help.label:SetPoint("CENTER", 0, 0)
    help.label:SetJustifyH("CENTER")
    tracker.help = help
    local guides = G.Button(tracker)
    G.Style(guides, L["Guides"], function()
        if C:OpenGuideBrowser("all", "leveling", "campaign") and C.glassMenu then C.glassMenu:Hide() end
    end, "button", L["Guide library"])
    tracker.guides = guides
    headerText = G.Text(tracker, 12, "muted", "bold")
    headerText:SetJustifyV("MIDDLE")
    headerText:SetWordWrap(false)
    -- While unlocked to move: a soft outline (made the first time, C:GlassTrackerMoveLook)
    -- and a hint (click it to lock).
    local hint = G.Button(tracker)
    G.Style(hint, L["Drag to move · Lock"], function() C:SetTrackerLocked(true) end, "plain", L["Drag the tracker where you want it. Click here to lock it in place."])
    hint:Hide()
    tracker.moveHint = hint

    scroll, body = G.Scroll(tracker)
    shopCard = G.Canvas(body)
    shopCard:Hide()
    local actions = {
        { L["Back"], "prevButton" },
        { L["Skip"], "skipButton" },
        { L["Undo Skip"], "undoSkipButton" },
        { L["Next"], "nextButton" },
    }
    C.glassTrackerButtons = {}
    for i, action in ipairs(actions) do
        local button = G.Button(tracker)
        G.Style(button, action[1], function() Click(action[2]) end, i == #actions and "primary" or "button")
        C.glassTrackerButtons[i] = { label = action[1], primary = i == #actions, button = button }
    end
    C:GlassTrackerLayout(true)
    hooksecurefunc(host, "Show", VisibilityChanged)
    hooksecurefunc(host, "Hide", VisibilityChanged)
    hooksecurefunc(host, "SetShown", VisibilityChanged)
    tracker:Hide()
    C:GlassTrackerSwitch()
end)

E:OnGameEvent("PLAYER_REGEN_ENABLED", "GlassTracker", function()
    if pendingSwitch then C:GlassTrackerSwitch() end
    Queue()
end)
-- A fight starts: a drag in hand ends where it is, the menu closes, and
-- the shopping card goes.
E:OnGameEvent("PLAYER_REGEN_DISABLED", "GlassTracker", function()
    if tracker and tracker.glassMoving then C:GlassTrackerDragStop() end
    if C.glassMenu then
        if C.glassMenu.SetPropagateKeyboardInput then C.glassMenu:SetPropagateKeyboardInput(true) end
        C.glassMenu:Hide()
    end
    Queue()
end)

for _, event in ipairs({ "STEP_CHANGED", "GUIDE_COMPLETED", "TRACKER_NOTES",
    "TRACKER_LAYOUT_CHANGED", "NAVIGATION_CONTEXT_CHANGED", "SETTING_CHANGED", "GROUP_STEPS_CHANGED", "ZONE_SHOP_CHANGED" }) do
    E:RegisterCallback(event, Queue, "GlassTracker")
end
