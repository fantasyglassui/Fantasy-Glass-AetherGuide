-- AetherGuide/Notebook.lua
-- Personal notebook (6.0 #6076): your own notes, attached to guides, steps,
-- zones and spots, all in one place. Step notes are StepNotes.lua's
-- (/ag note); this adds the rest and the notebook to read them in.
--   /ag notebook                 every note, numbered
--   /ag notebook guide <text>    a note on the guide you're on (said when you
--                                start that guide; nothing after it clears it)
--   /ag notebook zone <text>     a note on the zone you're in (said when you
--                                arrive there)
--   /ag notebook here <text>     a note on the spot you stand on (under the
--                                step when the step is there, and said when
--                                you walk by)
--   /ag notebook step <text>     the same as /ag note
--   /ag notebook find <words>    notes with those words
--   /ag notebook go <n>          point the arrow at note n's spot
--   /ag notebook del <n>         remove note n
--   /ag notebook clear           remove every guide, zone and spot note
-- The dashboard's home has a Your notebook panel with the latest notes.
-- Kept for all your characters in AetherGuideDB.notebook, up to 100 spots,
-- 100 zones and 100 guides (the oldest goes first).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local NB = {}
E.Notebook = NB

NB.MAX = 100       -- each of guides, zones and spots
NB.MAX_TEXT = 200
NB.NEAR = 60       -- yards: a spot note this close to you or the step counts
NB.CHIPS = 6       -- notes on the dashboard's panel

local function Now() return (time and time()) or os.time() end
local function P(v) return E.Plain(v) end

---------------------------------------------------------------------------
-- Storage
---------------------------------------------------------------------------
function NB.Store()
    if type(AetherGuideDB) ~= "table" then return { guides = {}, zones = {}, places = {} } end
    local s = AetherGuideDB.notebook
    if type(s) ~= "table" then s = {}; AetherGuideDB.notebook = s end
    s.guides = type(s.guides) == "table" and s.guides or {}
    s.zones = type(s.zones) == "table" and s.zones or {}
    s.places = type(s.places) == "table" and s.places or {}
    return s
end

-- Trimmed text, or nil when empty. Pure.
function NB.Clean(text)
    text = tostring(text or ""):gsub("|", "/"):match("^%s*(.-)%s*$")
    if text == "" then return nil end
    return text:sub(1, NB.MAX_TEXT)
end

-- Keep at most NB.MAX keyed notes, dropping the oldest. Pure on the table.
function NB.Trim(map)
    local n, oldest, oldKey = 0, nil, nil
    for k, v in pairs(map) do
        n = n + 1
        local t = type(v) == "table" and tonumber(v.t) or 0
        if not oldest or t < oldest then oldest, oldKey = t, k end
    end
    if n > NB.MAX and oldKey ~= nil then map[oldKey] = nil; return NB.Trim(map) end
    return map
end

function NB:SetGuide(guideId, text, title)
    local s = self.Store()
    text = NB.Clean(text)
    s.guides[guideId] = text and { text = text, t = Now(), title = title } or nil
    NB.Trim(s.guides)
    return text
end

function NB:SetZone(map, text, zone)
    local s = self.Store()
    text = NB.Clean(text)
    s.zones[map] = text and { text = text, t = Now(), zone = zone } or nil
    NB.Trim(s.zones)
    return text
end

function NB:AddPlace(map, x, y, text, zone)
    text = NB.Clean(text)
    if not (text and map and x and y) then return nil end
    local list = self.Store().places
    local note = { map = map, x = x, y = y, text = text, zone = zone, t = Now() }
    list[#list + 1] = note
    while #list > NB.MAX do table.remove(list, 1) end
    return note
end

---------------------------------------------------------------------------
-- Reading the notebook
---------------------------------------------------------------------------
-- Every note as rows: { kind, text, where, t, ref } in kinds guide, zone,
-- spot and step, newest first in each kind. stepNotes is StepNotes.lua's
-- table ([guideId][key] = text). Pure on its input.
function NB.Entries(store, stepNotes, guideTitle, questTitle)
    local out = {}
    local function Title(id) return (guideTitle and guideTitle(id)) or tostring(id) end
    local function StepName(key)
        key = tostring(key)
        local q = key:match("^%u+:(%d+)$")
        if q then return (questTitle and questTitle(tonumber(q))) or ("#" .. q) end
        return (L["step %s"]):format((key:gsub("^#", "")))
    end
    local group = {}
    for id, n in pairs(store.guides or {}) do
        group[#group + 1] = { kind = "guide", text = n.text, where = n.title or Title(id), t = n.t or 0, ref = id }
    end
    table.sort(group, function(a, b) return a.t > b.t end)
    for _, r in ipairs(group) do out[#out + 1] = r end
    group = {}
    for map, n in pairs(store.zones or {}) do
        group[#group + 1] = { kind = "zone", text = n.text, where = n.zone or ("#" .. tostring(map)), t = n.t or 0, ref = map }
    end
    table.sort(group, function(a, b) return a.t > b.t end)
    for _, r in ipairs(group) do out[#out + 1] = r end
    group = {}
    for i, n in ipairs(store.places or {}) do
        group[#group + 1] = { kind = "spot", text = n.text, t = n.t or 0, ref = i, place = n,
            where = ("%s%.1f, %.1f"):format(n.zone and (n.zone .. " ") or "", (n.x or 0) * 100, (n.y or 0) * 100) }
    end
    table.sort(group, function(a, b) return a.t > b.t end)
    for _, r in ipairs(group) do out[#out + 1] = r end
    group = {}
    for gid, notes in pairs(type(stepNotes) == "table" and stepNotes or {}) do
        if type(notes) == "table" then
            for key, text in pairs(notes) do
                group[#group + 1] = { kind = "step", text = tostring(text), t = 0, ref = { gid, key },
                    where = ("%s, %s"):format(Title(gid), StepName(key)) }
            end
        end
    end
    table.sort(group, function(a, b) return a.where < b.where end)
    for _, r in ipairs(group) do out[#out + 1] = r end
    return out
end

-- Rows whose text or place has every word. Pure.
function NB.Find(entries, query)
    local words = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    local out = {}
    for _, r in ipairs(entries) do
        local hay = (tostring(r.text) .. " " .. tostring(r.where)):lower()
        local all = true
        for _, w in ipairs(words) do if not hay:find(w, 1, true) then all = false; break end end
        if all then out[#out + 1] = r end
    end
    return out
end

local function GuideTitle(id)
    local g = E.GetGuide and E:GetGuide(id)
    return g and g.title or nil
end

local function QuestTitle(q)
    local ok, t = pcall(function() return E.QuestTitle and E:QuestTitle(q) end)
    return ok and t or nil
end

function NB:All()
    return NB.Entries(self.Store(), type(AetherGuideDB) == "table" and AetherGuideDB.stepNotes or nil, GuideTitle, QuestTitle)
end

-- Remove a row (from NB:All()). True when it went.
function NB:Remove(r)
    local s = self.Store()
    if r.kind == "guide" then s.guides[r.ref] = nil
    elseif r.kind == "zone" then s.zones[r.ref] = nil
    elseif r.kind == "spot" then
        for i, n in ipairs(s.places) do if n == r.place then table.remove(s.places, i); break end end
    elseif r.kind == "step" then
        local t = AetherGuideDB and AetherGuideDB.stepNotes and AetherGuideDB.stepNotes[r.ref[1]]
        if t then t[r.ref[2]] = nil end
    else return false end
    return true
end

NB.KIND_NAMES = { guide = L["Guide"], zone = L["Zone"], spot = L["Spot"], step = L["Step"] }

function NB.Line(i, r)
    local text = ("[%s] %s: %s"):format(NB.KIND_NAMES[r.kind] or r.kind, tostring(r.where), tostring(r.text))
    return i and (("%d. "):format(i) .. text) or text
end

---------------------------------------------------------------------------
-- Where you are
---------------------------------------------------------------------------
local function ZoneName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return type(info) == "table" and P(info.name) or nil
end

local function Here()
    local MP = E.MyPins
    if MP and MP.Here then return MP:Here() end
end

local function World(map, x, y)
    local T = E.Travel
    return T and T.ToWorld and T.ToWorld(map, x, y) or nil
end

-- Spot notes within NB.NEAR yards of a world point: { note }. World
-- points are worked out once per note and kept out of the saved data.
local worlds = setmetatable({}, { __mode = "k" })
function NB:Near(cont, wx, wy)
    local out = {}
    if not (cont and wx and wy) then return out end
    for _, n in ipairs(self.Store().places) do
        if worlds[n] == nil then worlds[n] = World(n.map, n.x, n.y) or false end
        local w = worlds[n]
        if w and w.cont == cont and math.sqrt((w.x - wx) ^ 2 + (w.y - wy) ^ 2) <= NB.NEAR then out[#out + 1] = n end
    end
    return out
end

E:RegisterNoteLine("notebookSpot", function(step)
    if type(step) ~= "table" or #NB.Store().places == 0 then return nil end
    local c, x, y = E:GetStepWorldPos(step)
    local near = NB:Near(c, x, y)
    if #near == 0 then return nil end
    local texts = {}
    for i = 1, math.min(2, #near) do texts[#texts + 1] = near[i].text end
    return E:ThemeText("|cff66ff99") .. L["Your note here:"] .. "|r " .. table.concat(texts, " / ")
end, 3)

-- Said once a session: a guide's note when you start it, a zone's when you
-- arrive and a spot's when you walk by.
NB.said = {}
local function SayOnce(key, text)
    if NB.said[key] then return end
    NB.said[key] = true
    E:Print(text)
end

E:RegisterCallback("STEP_CHANGED", function(guide)
    if type(guide) ~= "table" or not guide.id then return end
    local n = NB.Store().guides[guide.id]
    if n then SayOnce("g:" .. tostring(guide.id), (L["Your note on %s: %s"]):format(guide.title or guide.id, n.text)) end
end)

E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "Notebook", function()
    local map = Here()
    local n = map and NB.Store().zones[map]
    if n then SayOnce("z:" .. tostring(map), (L["Your note on %s: %s"]):format(n.zone or ZoneName(map) or "?", n.text)) end
end)

if E.RegisterNavigationTask then
    E:RegisterNavigationTask("notebook", 5, function()
        return type(AetherGuideDB) == "table" and type(AetherGuideDB.notebook) == "table"
            and type(AetherGuideDB.notebook.places) == "table" and #AetherGuideDB.notebook.places > 0
    end, function()
        local c, x, y = E:GetPlayerWorldPos()
        for _, n in ipairs(NB:Near(c, x, y)) do
            SayOnce(n, (L["You noted this spot: %s"]):format(n.text))
        end
    end)
end

---------------------------------------------------------------------------
-- /ag notebook
---------------------------------------------------------------------------
local function Redraw()
    local step, idx, guide = E:GetActiveStep()
    if guide then E:FireEvent("STEP_CHANGED", guide, step, idx) end
end

local function List(rows, head)
    if #rows == 0 then return false end
    E:Print(head)
    for i, r in ipairs(rows) do AetherGuide.Out("  " .. NB.Line(i, r)) end
    return true
end

E:RegisterSlash("notebook", function(rest)
    rest = tostring(rest or "")
    local word, text = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "guide" then
        local guide = E:GetActiveGuide()
        if not guide then E:Print(L["No guide is active."]); return end
        local t = NB:SetGuide(guide.id, text, guide.title)
        E:Print(t and (L["Note saved on %s."]):format(guide.title or guide.id) or (L["Note on %s cleared."]):format(guide.title or guide.id))
        return
    elseif word == "zone" then
        local map = Here()
        if not map then E:Print(L["Your spot can't be read here."]); return end
        local zone = ZoneName(map)
        local t = NB:SetZone(map, text, zone)
        E:Print(t and (L["Note saved on %s."]):format(zone or "?") or (L["Note on %s cleared."]):format(zone or "?"))
        return
    elseif word == "here" then
        if not NB.Clean(text) then E:Print(L["Try: /ag notebook here the cave entrance is behind the tree."]); return end
        local map, x, y = Here()
        if not map then E:Print(L["Your spot can't be read here."]); return end
        NB:AddPlace(map, x, y, text, ZoneName(map))
        E:Print(L["Note saved on this spot."])
        Redraw()
        return
    elseif word == "step" then
        local c = E.slashCommands and E.slashCommands.note
        if c and c.fn then c.fn(text) end
        return
    elseif word == "find" then
        if not List(NB.Find(NB:All(), text), (L["Notes with \"%s\":"]):format(text)) then E:Print(L["No note has those words."]) end
        return
    elseif word == "go" or word == "del" then
        local all = NB:All()
        local r = all[tonumber(text) or 0]
        if not r then E:Print(L["Which note? /ag notebook lists them with their numbers."]); return end
        if word == "del" then
            NB:Remove(r)
            E:Print((L["Note removed: %s"]):format(r.text))
            Redraw()
            return
        end
        local MP = E.MyPins
        if r.kind == "spot" and MP and MP:PointAt(r.place.map, r.place.x, r.place.y, r.text) then
            E:Print((L["The arrow points at: %s."]):format(r.text))
        else
            E:Print(L["That note has no spot. /ag notebook here <text> makes one where you stand."])
        end
        return
    elseif word == "clear" then
        if type(AetherGuideDB) == "table" then AetherGuideDB.notebook = nil end
        E:Print(L["Your guide, zone and spot notes were cleared. Step notes stay: /ag note clears the one on your step."])
        Redraw()
        return
    elseif word ~= "" then
        E:Print(L["Try: /ag notebook guide, zone, here or step <text>, find <words>, go <n>, del <n> or clear."])
        return
    end
    if not List(NB:All(), L["Your notebook:"]) then
        E:Print(L["Your notebook is empty. Try: /ag notebook here <text>, /ag notebook zone <text> or /ag note <text>."])
        return
    end
    E:Print(L["/ag notebook go <n> points the arrow at a spot; /ag notebook del <n> removes a note."])
end, L["your own notes on guides, steps, zones and spots, in one place"])

---------------------------------------------------------------------------
-- The dashboard's panel
---------------------------------------------------------------------------
NB.ICON = "Interface\\Icons\\INV_Misc_Note_01"

function NB.Items()
    local all = NB:All()
    table.sort(all, function(a, b) return (a.t or 0) > (b.t or 0) end)
    local out = {}
    for i = 1, math.min(NB.CHIPS, #all) do
        local r = all[i]
        local short = E.DashboardText and E.DashboardText.Short and E.DashboardText.Short(r.text, 28) or r.text
        out[#out + 1] = {
            text = short, icon = NB.ICON,
            tip = function() return tostring(r.where), { tostring(r.text), r.kind == "spot" and L["Click: point the arrow here."] or nil } end,
            click = function()
                local MP = E.MyPins
                if r.kind == "spot" and MP and MP:PointAt(r.place.map, r.place.x, r.place.y, r.text) then
                    E:Print((L["The arrow points at: %s."]):format(r.text))
                else
                    E:Print(NB.Line(nil, r))
                end
            end,
        }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "notebook", order = 63, head = L["Your notebook"], items = NB.Items })
end
