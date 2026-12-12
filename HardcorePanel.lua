-- AetherGuide/HardcorePanel.lua
-- 8.1 phase 06, the advanced Hardcore guardian, part 3: the emergency
-- reference panel (8057). A small panel for the zone you're in, to glance
-- at before or during trouble:
--   * where to retreat: the spots you picked yourself (/ag risk retreat add),
--     nearest first with how far and which way; the zone's inn or flight
--     master from the reference data; the way you came (HardcoreSafeWay.lua);
--   * dangers near you: the hazard map's nearest places (HazardMap.lua) and
--     the incidents recorded around here (HardcoreIncidents.lua);
--   * preparation: what the next risky step calls for that you don't have
--     (HardcoreGuardian.lua) and your escape kit (/ag escapeprep);
--   * your own note for the zone (/ag risk note <text>).
-- /ag risk panel shows or hides it. Retreat spots and notes are things you
-- typed: they're kept for the account (60 spots, one note per zone).
-- Only plain frames: it can be opened in a fight.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local HP = {}
E.HardcorePanel = HP

HP.KEEP = 60          -- retreat spots kept
HP.NOTES = 100        -- zone notes kept
HP.NOTE_LEN = 200     -- characters in a note
HP.NAME_LEN = 40
HP.SHOW = 3           -- retreat spots and hazards the panel lists
HP.REFRESH = 3        -- seconds between refreshes while it's open
HP.WIDTH = 300

local function P(v) return E.Plain(v) end
local function Clock() return (time and time()) or 0 end
local function Say(text) E:Print(text) end

---------------------------------------------------------------------------
-- Saved spots and notes
---------------------------------------------------------------------------
function HP:Retreats()
    local db = AetherGuideDB
    if type(db) ~= "table" then return {} end
    if type(db.hcRetreats) ~= "table" then db.hcRetreats = {} end
    return db.hcRetreats
end

function HP:Notes()
    local db = AetherGuideDB
    if type(db) ~= "table" then return {} end
    if type(db.hcZoneNotes) ~= "table" then db.hcZoneNotes = {} end
    return db.hcZoneNotes
end

local function Clean(text, max)
    text = tostring(text or ""):gsub("|", ""):gsub("[\r\n]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if #text > max then text = text:sub(1, max) end
    return text
end
HP.Clean = Clean

-- Add a spot (map %, on map m); the oldest goes past the cap. Pure on the list.
function HP.AddSpot(list, m, x, y, name, at, keep)
    m, x, y = tonumber(m), tonumber(x), tonumber(y)
    if not (m and x and y) then return nil end
    local spot = { m = m, x = math.floor(x * 10 + 0.5) / 10, y = math.floor(y * 10 + 0.5) / 10,
        name = Clean(name, HP.NAME_LEN), at = at }
    if spot.name == "" then spot.name = nil end
    list[#list + 1] = spot
    while #list > (keep or HP.KEEP) do table.remove(list, 1) end
    return spot
end

-- Spots on map m, nearest to x, y first, each with d (map %). Pure.
function HP.OnMap(list, m, x, y)
    local out = {}
    for i, s in ipairs(list or {}) do
        if tonumber(s.m) == tonumber(m) then
            local c = { n = i, m = s.m, x = s.x, y = s.y, name = s.name, at = s.at }
            if x and y then c.d = math.sqrt((s.x - x) ^ 2 + (s.y - y) ^ 2) end
            out[#out + 1] = c
        end
    end
    table.sort(out, function(a, b) return (a.d or 0) < (b.d or 0) end)
    return out
end

-- Keep at most keep notes: the oldest go. Pure on the map.
function HP.TrimNotes(notes, keep)
    local list = {}
    for m, n in pairs(notes) do list[#list + 1] = { m = m, at = type(n) == "table" and tonumber(n.at) or 0 } end
    if #list <= keep then return 0 end
    table.sort(list, function(a, b) return a.at < b.at end)
    for i = 1, #list - keep do notes[list[i].m] = nil end
    return #list - keep
end

-- The panel's lines from what's known: { { head = true, text } | { text } }. Pure apart from L.
-- info = { zone, retreats = { texts }, town, back, hazards = { texts }, incidents = { d, c, h },
--          prep = { step, rating, missing = { texts } }, kit = { ready, known }, note }
function HP.Lines(info)
    info = info or {}
    local lines = {}
    local function Head(t) lines[#lines + 1] = { head = true, text = t } end
    local function Line(t) lines[#lines + 1] = { text = t } end
    Head(L["Where to retreat"])
    for _, t in ipairs(info.retreats or {}) do Line(t) end
    if info.town then Line(info.town) end
    if info.back then Line(info.back) end
    if #(info.retreats or {}) == 0 and not info.town and not info.back then
        Line(L["No retreat known here. /ag risk retreat add marks where you stand."])
    end
    Head(L["Dangers near you"])
    for _, t in ipairs(info.hazards or {}) do Line(t) end
    local inc = info.incidents
    if inc and (inc.d + inc.c + inc.h) > 0 then
        Line((L["Recorded near here: %d deaths, %d close calls, %d hard fights."]):format(inc.d, inc.c, inc.h))
    end
    if #(info.hazards or {}) == 0 and not (inc and (inc.d + inc.c + inc.h) > 0) then
        Line(L["Nothing recorded near you. That isn't proof it's safe."])
    end
    Head(L["Preparation"])
    local prep = info.prep
    if prep and #prep.missing > 0 then
        Line((L["Step %d is risky (%s): you have no %s."]):format(prep.step, prep.rating, table.concat(prep.missing, ", ")))
    elseif prep then
        Line((L["Step %d is risky (%s): you have what it calls for."]):format(prep.step, prep.rating))
    else
        Line(L["No risky step documented in the next few."])
    end
    if info.kit and info.kit.known > 0 then Line((L["Escape kit: %d of %d ready."]):format(info.kit.ready, info.kit.known)) end
    if info.note then
        Head(L["Your note"])
        Line(info.note)
    end
    return lines
end

---------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------
local function Here()
    local R = E.ReferenceWorld
    if not (R and R.PlayerPoint) then return nil end
    local m, x, y = R:PlayerPoint()
    if not m then return nil end
    return m, x * 100, y * 100
end

local function Round(y) return math.max(10, math.floor((y or 0) / 10 + 0.5) * 10) end

local function SpotText(s, hx, hy)
    local name = s.name or (L["Spot %d"]):format(s.n or 0)
    local yards = E.GetDistanceToStep and E:GetDistanceToStep({ zoneMapId = s.m, x = s.x, y = s.y })
    local SW = E.SafeWay
    local dir = SW and SW.Compass and hx and SW.Compass((s.x - hx) / 100, (s.y - hy) / 100)
    if yards and dir then return (L["%s: about %d yards %s"]):format(name, Round(yards), dir) end
    if yards then return (L["%s: about %d yards"]):format(name, Round(yards)) end
    return (L["%s (%.0f, %.0f)"]):format(name, s.x, s.y)
end

function HP:Info()
    local info = { retreats = {}, hazards = {} }
    local m, x, y = Here()
    info.map = m
    local HG = E.HardcoreGuardian
    info.zone = m and HG and HG.MapName and HG.MapName(m) or (GetRealZoneText and P(GetRealZoneText())) or nil
    if m then
        for i, s in ipairs(HP.OnMap(self:Retreats(), m, x, y)) do
            if i > HP.SHOW then break end
            info.retreats[#info.retreats + 1] = SpotText(s, x, y)
        end
        local n = self:Notes()[m]
        if type(n) == "table" and type(n.text) == "string" then info.note = n.text end
    end
    local SW = E.SafeWay
    if SW and SW.Options then
        local ok, opts = pcall(SW.Options, SW)
        for _, o in ipairs(ok and opts or {}) do
            if o.kind == "town" then info.town = (L["Documented: %s"]):format(o.text)
            elseif o.kind == "back" then info.back = (L["The way you came: %s"]):format(o.text) end
        end
    end
    local HM = E.HazardMap
    if HM and HM.Near and HM.Text then
        local ok, near = pcall(HM.Near, HM, HM.NEAR_YARDS)
        for i, h in ipairs(ok and near or {}) do
            if i > HP.SHOW then break end
            info.hazards[#info.hazards + 1] = HM.Text(h)
        end
    end
    local HI = E.HardcoreIncidents
    if HI and m then
        local inc = { d = 0, c = 0, h = 0 }
        for _, ev in ipairs(HI.Near(HI:All(), m, x, y)) do
            if ev.k == "death" then inc.d = inc.d + 1 elseif ev.k == "close" then inc.c = inc.c + 1 elseif ev.k == "hard" then inc.h = inc.h + 1 end
        end
        info.incidents = inc
    end
    local _, idx, guide = E:GetActiveStep()
    if HG and guide then
        local ok, list = pcall(HG.RiskyAhead, HG, guide, (idx or 1) - 1, HG.PREP_LOOK, 1)
        local r = ok and list and list[1]
        if r then
            local missing = HG.Deficits(HG:Kit(r.step), r.rating)
            local texts = {}
            for _, mm in ipairs(missing) do texts[#texts + 1] = mm.text end
            info.prep = { step = r.idx, rating = HG.RATING[r.rating] or r.rating, missing = texts }
        end
    end
    local HR = E.HardcoreReadiness
    if HR and HR.EscapeItems and HR.Kit then
        local ok, items = pcall(HR.EscapeItems, HR, (E:GetActiveStep()))
        if ok then
            local ready, known = HR.Kit(items)
            info.kit = { ready = ready, known = known }
        end
    end
    return info
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local frame
local function Theme(text, color) return E.ThemeText and E:ThemeText(color) .. text .. "|r" or text end

function HP.Text(lines)
    local out = {}
    for _, l in ipairs(lines) do
        out[#out + 1] = l.head and Theme(l.text, "|cffffd966") or ("  " .. l.text)
    end
    return table.concat(out, "\n")
end

local function SavePos(f)
    if type(AetherGuideDB) ~= "table" or not f.GetPoint then return end
    local point, _, rel, x, y = f:GetPoint()
    AetherGuideDB.hcPanelPos = { point = point, rel = rel, x = math.floor((x or 0) + 0.5), y = math.floor((y or 0) + 0.5) }
end

function HP:Build()
    if frame or not CreateFrame then return frame end
    local f = CreateFrame("Frame", "AetherGuideEmergencyPanel", UIParent, "BackdropTemplate")
    f:SetSize(HP.WIDTH, 200)
    f:SetFrameStrata("MEDIUM")
    local pos = type(AetherGuideDB) == "table" and AetherGuideDB.hcPanelPos
    if type(pos) == "table" and pos.point then f:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0)
    else f:SetPoint("RIGHT", UIParent, "RIGHT", -60, 60) end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(s) s:StartMoving() end)
    f:SetScript("OnDragStop", function(s) s:StopMovingOrSizing(); SavePos(s) end)
    if E.ApplyGlassStyle then E.ApplyGlassStyle(f, 0.85) end
    if E.RoundGlass then E.RoundGlass(f, 8) end
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetJustifyH("LEFT")
    f.title = title
    local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    body:SetPoint("TOPLEFT", 10, -28)
    body:SetWidth(HP.WIDTH - 20)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    f.body = body
    local make = E.CreateGlassButton
    if make then
        local close = make(f, 20, 18, "x")
        close:SetPoint("TOPRIGHT", -6, -6)
        close:SetScript("OnClick", function() HP:Hide() end)
        local mark = make(f, 132, 20, L["Mark retreat here"])
        mark:SetPoint("BOTTOMLEFT", 8, 8)
        mark:SetScript("OnClick", function() HP:AddHere(); HP:Refresh() end)
        local out = make(f, 132, 20, L["Way out now"])
        out:SetPoint("BOTTOMRIGHT", -8, 8)
        out:SetScript("OnClick", function() local c = E.slashCommands and E.slashCommands.safe; if c and c.fn then c.fn("") end end)
        f.buttons = { close, mark, out }
    end
    f:Hide()
    frame = f
    return f
end

function HP:Refresh()
    if not (frame and frame:IsShown()) then return end
    local ok, info = pcall(self.Info, self)
    if not ok then return end
    frame.title:SetText(info.zone and (L["Emergency: %s"]):format(info.zone) or L["Emergency reference"])
    frame.body:SetText(HP.Text(HP.Lines(info)))
    local h = frame.body.GetStringHeight and frame.body:GetStringHeight() or 160
    frame:SetHeight(math.max(120, (tonumber(h) or 160) + 64))
end

function HP:Show()
    local f = self:Build()
    if not f then
        local lines = HP.Lines(self:Info())
        for _, l in ipairs(lines) do AetherGuide.Out(l.head and l.text or ("  " .. l.text)) end
        return
    end
    f:Show()
    self:Refresh()
end
function HP:Hide() if frame then frame:Hide() end end
function HP:Toggle()
    if frame and frame:IsShown() then self:Hide() else self:Show() end
end
function HP:Shown() return frame and frame:IsShown() and true or false end

E:RegisterNavigationTask("hardcorePanel", HP.REFRESH, function() return HP:Shown() end, function() HP:Refresh() end)
E:RegisterCallback("STEP_CHANGED", function() HP:Refresh() end)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "HardcorePanel", function() HP:Refresh() end)

---------------------------------------------------------------------------
-- Commands: /ag risk panel, retreat, note
---------------------------------------------------------------------------
function HP:AddHere(name)
    local m, x, y = Here()
    if not m then Say(L["Couldn't tell where you are."]) return nil end
    local spot = HP.AddSpot(self:Retreats(), m, x, y, name, Clock())
    local HG = E.HardcoreGuardian
    local zone = HG and HG.MapName and HG.MapName(m) or ""
    Say((L["Retreat spot marked in %s at %.0f, %.0f%s."]):format(zone, spot.x, spot.y, spot.name and (": " .. spot.name) or ""))
    return spot
end

function HP:RetreatCommand(rest)
    local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "add" then self:AddHere(more); return self:Refresh() end
    local m, x, y = Here()
    local here = m and HP.OnMap(self:Retreats(), m, x, y) or {}
    if word == "remove" then
        local n = tonumber(more)
        local s = n and here[n]
        if not s then return Say(L["Name the spot's number from /ag risk retreat."]) end
        table.remove(self:Retreats(), s.n)
        Say(L["Retreat spot removed."])
        return self:Refresh()
    elseif word == "clear" then
        local list = self:Retreats()
        for i = #list, 1, -1 do if tonumber(list[i].m) == m then table.remove(list, i) end end
        Say(L["Retreat spots in this zone removed."])
        return self:Refresh()
    end
    if #here == 0 then return Say(L["No retreat spots in this zone. /ag risk retreat add [name] marks where you stand."]) end
    Say(L["Your retreat spots in this zone, nearest first:"])
    for i, s in ipairs(here) do AetherGuide.Out(("  %d. %s"):format(i, SpotText(s, x, y))) end
    AetherGuide.Out("  " .. L["/ag risk retreat remove <n> removes one; /ag risk panel shows them."])
end

function HP:NoteCommand(rest)
    local m = Here()
    if not m then return Say(L["Couldn't tell where you are."]) end
    local text = Clean(rest, HP.NOTE_LEN)
    local notes = self:Notes()
    if text == "" then
        local n = notes[m]
        return Say(type(n) == "table" and (L["Your note here: %s"]):format(n.text) or L["No note for this zone. /ag risk note <text> adds one."])
    elseif text:lower() == "clear" then
        notes[m] = nil
        Say(L["Note removed."])
    else
        notes[m] = { text = text, at = Clock() }
        HP.TrimNotes(notes, HP.NOTES)
        Say(L["Note kept for this zone; the emergency panel shows it."])
    end
    self:Refresh()
end

local HC = E.HardcoreCompanion
if HC then
    HC.SUB = HC.SUB or {}
    HC.SUB.panel = function() HP:Toggle() end
    HC.SUB.retreat = function(rest) HP:RetreatCommand(rest) end
    HC.SUB.note = function(rest) HP:NoteCommand(rest) end
end

local HG = E.HardcoreGuardian
if HG and HG.ITEMS then
    HG.ITEMS[#HG.ITEMS + 1] = function()
        return { text = L["Emergency panel"], click = function() HP:Toggle() end,
            tip = function() return L["Emergency reference"], { L["Where to retreat, dangers near you and what to prepare, for this zone."] } end }
    end
end
