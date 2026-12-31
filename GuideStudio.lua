-- AetherGuide/GuideStudio.lua
-- Guide creation studio (6.0), built on the route editor (RouteEditor.lua),
-- the recorder (Recorder.lua) and route compare (RouteCompare.lua):
--   Map designer     with "Place on map" on in the editor, click a zone map
--                    to add a step there; Shift-click moves the picked step.
--                    The draft's steps show on the map as numbered marks.
--   Drag and drop    drag a step in the editor's list onto another to move it.
--   Branches         "Only for" on a step: alliance, horde, a class, a race,
--                    "after <quest id>" or "path <option>"; /ag edit paths
--                    adds a choice (a question with options) to the route.
--   Test run         /ag tryroute (or Test run in the editor) plays the draft
--                    step by step as any side or class, without touching
--                    your saved progress.
--   Versions         saving one of your routes keeps the version before it
--                    (AetherGuideDB.guideVersions, capped); /ag versions
--                    lists, compares, restores as a copy and clears them.
--   Step compare     the compare window's Step by step button, and
--                    /ag versions compare <n>: what's the same, changed,
--                    added and gone, step by step.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GS = {}
E.GuideStudio = GS

GS.KEEP = 10         -- versions kept per route
GS.ROUTES = 30       -- routes with versions kept
GS.MAX_TEXT = 1048576 -- a version bigger than this isn't kept
GS.DIFF_CELLS = 400000

local function Say(text)
    if print then AetherGuide.Out(E:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
end
local function Editor() return E.RouteEditor end
local function Clean(s) return (tostring(s or ""):gsub("|", "/")) end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

---------------------------------------------------------------------------
-- Branches: who a step is for (6069)
---------------------------------------------------------------------------
GS.CLASSES = { warrior = "WARRIOR", paladin = "PALADIN", hunter = "HUNTER", rogue = "ROGUE", priest = "PRIEST",
    shaman = "SHAMAN", mage = "MAGE", warlock = "WARLOCK", druid = "DRUID" }
GS.RACES = { human = "Human", orc = "Orc", dwarf = "Dwarf", nightelf = "NightElf", ["night elf"] = "NightElf",
    undead = "Scourge", scourge = "Scourge", forsaken = "Scourge", tauren = "Tauren", gnome = "Gnome", troll = "Troll" }
GS.FACTIONS = { alliance = "Alliance", horde = "Horde" }
local CLASS_NAMES = { WARRIOR = L["Warrior"], PALADIN = L["Paladin"], HUNTER = L["Hunter"], ROGUE = L["Rogue"],
    PRIEST = L["Priest"], SHAMAN = L["Shaman"], MAGE = L["Mage"], WARLOCK = L["Warlock"], DRUID = L["Druid"] }
local RACE_NAMES = { Human = L["Human"], Orc = L["Orc"], Dwarf = L["Dwarf"], NightElf = L["Night Elf"],
    Scourge = L["Undead"], Tauren = L["Tauren"], Gnome = L["Gnome"], Troll = L["Troll"] }
local RACE_WORDS = { Human = "human", Orc = "orc", Dwarf = "dwarf", NightElf = "nightelf", Scourge = "undead",
    Tauren = "tauren", Gnome = "gnome", Troll = "troll" }
local FACTION_NAMES = { Alliance = L["Alliance"], Horde = L["Horde"] }

local function List(v)
    if v == nil then return {} end
    if type(v) == "table" then return v end
    return { v }
end
local function OneOrList(list)
    if #list == 0 then return nil end
    if #list == 1 then return list[1] end
    return list
end
local function AddUnique(list, v)
    for _, x in ipairs(list) do if x == v then return end end
    list[#list + 1] = v
end

-- The option a word names: by id or by its text, any case. Pure.
function GS.FindOption(guide, word)
    word = Trim(word):lower()
    if word == "" then return nil end
    for _, c in ipairs(type(guide) == "table" and guide.choices or {}) do
        for _, o in ipairs(c.options or {}) do
            if tostring(o.id):lower() == word or tostring(o.text or ""):lower() == word then return o.id, c, o end
        end
    end
    return nil
end

-- Read "Only for" text: comma separated words, any of alliance, horde, a
-- class, a race, "race <Name>" for a race not in the list, "after <quest
-- id>" and "path <option>". Empty or "everyone" clears it. Returns a table
-- { faction, class, race, pre, choice } (each a value or list, or nil), or
-- nil and what's wrong. Pure.
function GS.ParseWho(text, guide)
    local out = { faction = {}, class = {}, race = {}, pre = {}, choice = {} }
    text = Trim(text)
    if text == "" or text:lower() == "everyone" or text:lower() == "all" then
        return { }
    end
    for part in (text .. ","):gmatch("([^,]*),") do
        local word = Trim(part)
        local low = word:lower()
        if low ~= "" then
            local q = low:match("^after%s+quest%s+(%d+)$") or low:match("^after%s+#?(%d+)$")
            local path = word:match("^[Pp][Aa][Tt][Hh]%s*:?%s*(.+)$")
            local race = word:match("^[Rr][Aa][Cc][Ee]%s*:?%s*(%a+)$")
            if GS.FACTIONS[low] then AddUnique(out.faction, GS.FACTIONS[low])
            elseif GS.CLASSES[low] then AddUnique(out.class, GS.CLASSES[low])
            elseif GS.RACES[low] then AddUnique(out.race, GS.RACES[low])
            elseif q then AddUnique(out.pre, tonumber(q))
            elseif path then
                local id = GS.FindOption(guide, path)
                if not id then return nil, L["There's no path called %s. Add it first with /ag edit paths."]:format(Clean(path)) end
                AddUnique(out.choice, id)
            elseif race then AddUnique(out.race, race:sub(1, 1):upper() .. race:sub(2))
            else
                return nil, L["I don't know \"%s\". Use alliance, horde, a class, a race, after <quest id> or path <name>."]:format(Clean(word))
            end
        end
    end
    -- Both sides is the same as no side.
    if #out.faction == 2 then out.faction = {} end
    local res = {}
    res.faction = OneOrList(out.faction)
    res.class = OneOrList(out.class)
    res.race = OneOrList(out.race)
    res.pre = #out.pre > 0 and out.pre or nil
    res.choice = OneOrList(out.choice)
    return res
end

-- The step's "Only for" as text the box can read back. Pure.
function GS.WhoText(step, guide)
    if type(step) ~= "table" then return "" end
    local parts = {}
    for _, f in ipairs(List(step.faction)) do parts[#parts + 1] = tostring(f):lower() end
    for _, c in ipairs(List(step.class)) do parts[#parts + 1] = tostring(c):lower() end
    for _, r in ipairs(List(step.race)) do
        parts[#parts + 1] = RACE_WORDS[r] or ("race " .. tostring(r))
    end
    for _, q in ipairs(List(step.pre)) do parts[#parts + 1] = "after " .. tostring(q) end
    for _, c in ipairs(List(step.choice)) do
        local _, _, o = GS.FindOption(guide, c)
        parts[#parts + 1] = "path " .. tostring(o and o.text or c)
    end
    return table.concat(parts, ", ")
end

-- A short tag for the step list: "{Horde, Mage}". Pure apart from L.
function GS.WhoTag(step, guide)
    if type(step) ~= "table" then return nil end
    local parts = {}
    for _, f in ipairs(List(step.faction)) do parts[#parts + 1] = FACTION_NAMES[f] or tostring(f) end
    for _, c in ipairs(List(step.class)) do parts[#parts + 1] = CLASS_NAMES[c] or tostring(c) end
    for _, r in ipairs(List(step.race)) do parts[#parts + 1] = RACE_NAMES[r] or tostring(r) end
    for _, q in ipairs(List(step.pre)) do parts[#parts + 1] = L["after #%s"]:format(tostring(q)) end
    for _, c in ipairs(List(step.choice)) do
        local _, _, o = GS.FindOption(guide, c)
        parts[#parts + 1] = tostring(o and o.text or c)
    end
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

-- Set a step's "Only for" from text. True, or false and why.
function GS.SetWho(step, text, guide)
    if type(step) ~= "table" then return false, L["Pick a step first."] end
    local cond, err = GS.ParseWho(text, guide)
    if not cond then return false, err end
    step.faction, step.class, step.race, step.choice = cond.faction, cond.class, cond.race, cond.choice
    step.pre = cond.pre
    if not step.pre then step.preNeed = nil end
    return true
end

-- An id from text: letters, digits and _ only. Pure.
local function Slug(text, taken)
    local base = Trim(text):lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
    if base == "" then base = "path" end
    local id, n = base, 1
    while taken[id] do n = n + 1; id = base .. "_" .. n end
    taken[id] = true
    return id
end

-- Add a choice to a route: a question and its options (the first is the
-- default). Returns the group, or nil and why. Pure.
function GS.AddPath(guide, question, options)
    question = Trim(question)
    if question == "" then return nil, L["Write the question first, then its options: /ag edit paths Where to go at 20: Darkshore, Westfall"] end
    local names = {}
    for part in (tostring(options or "") .. ","):gmatch("([^,]*),") do
        local o = Trim(part)
        if o ~= "" then names[#names + 1] = o end
    end
    if #names < 2 then return nil, L["A path needs at least two options, separated by commas."] end
    guide.choices = guide.choices or {}
    local taken = {}
    for _, c in ipairs(guide.choices) do
        taken[c.group] = true
        if c.group:lower() == question:lower() then return nil, L["This route already asks that."] end
        for _, o in ipairs(c.options or {}) do taken[o.id] = true end
    end
    local group = { group = question, text = question, options = {} }
    for _, n in ipairs(names) do group.options[#group.options + 1] = { id = Slug(n, taken), text = n } end
    guide.choices[#guide.choices + 1] = group
    return group
end

-- Take the route's choices off, and "path" from every step. Pure.
function GS.ClearPaths(guide)
    guide.choices = nil
    for _, s in ipairs(guide.steps or {}) do s.choice = nil end
end

-- The branches of a route: { { tag, count, first, last } } in order of their
-- first step; steps for everyone are left out. Pure apart from L.
function GS.Outline(guide)
    local out, byTag = {}, {}
    for i, s in ipairs(guide and guide.steps or {}) do
        local tag = GS.WhoTag(s, guide)
        if tag then
            local b = byTag[tag]
            if not b then
                b = { tag = tag, count = 0, first = i }
                byTag[tag] = b
                out[#out + 1] = b
            end
            b.count, b.last = b.count + 1, i
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Drag and drop: move a step to another place (6068)
---------------------------------------------------------------------------
-- Move step `from` so it ends up at index `to` (the others shift). `to` is
-- held inside the list, so a drop past either end means first or last.
-- Nothing moves (nil) for an empty list, a step that isn't there, a drop on
-- the step itself or a place that isn't a number. Pure.
function GS.MoveTo(steps, from, to)
    if type(steps) ~= "table" then return nil end
    from, to = tonumber(from), tonumber(to)
    if not from or not to or from ~= from or to ~= to then return nil end
    if from ~= math.floor(from) or not steps[from] then return nil end
    to = math.max(1, math.min(math.floor(to), #steps))
    if to == from then return nil end
    local s = table.remove(steps, from)
    table.insert(steps, to, s)
    return to
end

---------------------------------------------------------------------------
-- Map designer (6065)
---------------------------------------------------------------------------
GS.mapPlacing = false

-- Can a step go on this map? Only zone-sized maps and smaller (a click on a
-- continent or the world map isn't a place to walk to).
function GS.PlaceableMap(mapId)
    if not mapId or mapId <= 0 then return false end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
    if not info or info.mapType == nil then return true end
    return info.mapType >= 3
end

-- A click on the world map at mapId, nx/ny (0-1). Adds a step there after
-- the picked one, or with move, moves the picked step there.
function GS:PlaceAt(mapId, nx, ny, move)
    local ED = Editor()
    if not (ED and ED.work) then return false, L["Open the route editor first (/ag edit)."] end
    if not GS.PlaceableMap(mapId) then return false, L["Open a zone map to place a step."] end
    if type(nx) ~= "number" or type(ny) ~= "number" or nx < 0 or nx > 1 or ny < 0 or ny > 1 then return false end
    local x = tonumber(("%.1f"):format(nx * 100))
    local y = tonumber(("%.1f"):format(ny * 100))
    local i
    if move then
        i = ED.sel
        if not ED:Step(i) then return false, L["Pick a step first."] end
    else
        i = ED:Add()
        if not i then return false end
    end
    local step = ED:Step(i)
    step.zoneMapId, step.x, step.y, step.coordUnit = mapId, x, y, "percent"
    ED.sel, ED.dirty = i, true
    if E.StudioDesk and E.StudioDesk:Attached() then E.StudioDesk:Capture() end
    if ED.Refresh then ED.Refresh() end
    return true, i
end

local marks, overlay = {}, nil
local function MarkFrame(n, parent)
    local m = marks[n]
    if m then return m end
    m = CreateFrame("Button", nil, parent)
    m:SetSize(16, 16)
    m.bg = m:CreateTexture(nil, "BACKGROUND")
    m.bg:SetAllPoints()
    m.bg:SetColorTexture(0.10, 0.55, 0.85, 0.9)
    m.num = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    m.num:SetPoint("CENTER")
    m:SetScript("OnClick", function(self)
        local ED = Editor()
        if ED and ED.work and self.index then ED.sel = self.index; if ED.Refresh then ED.Refresh() end end
    end)
    m:SetScript("OnEnter", function(self)
        local ED = Editor()
        local s = ED and ED:Step(self.index)
        if not (s and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Draft step %d"]:format(self.index))
        GameTooltip:AddLine(Clean((E.DescribeStep and E:DescribeStep(s)) or s.note or s.action), 1, 1, 1, true)
        GameTooltip:AddLine(L["Click to pick it in the editor."], 0.6, 0.9, 0.7)
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    marks[n] = m
    return m
end

-- The draft's steps on the open world map, while the editor is open.
function GS:RefreshMapMarks()
    for _, m in ipairs(marks) do m:Hide() end
    local ED = Editor()
    if not (ED and ED.work and ED.IsOpen and ED:IsOpen()) then return end
    if not (WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() and WorldMapFrame.ScrollContainer) then return end
    local mapId = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    if not mapId then return end
    if not overlay then
        local canvas = WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer
        overlay = CreateFrame("Frame", nil, canvas)
        overlay:SetAllPoints(canvas)
        overlay:SetFrameStrata("HIGH")
        overlay:SetFrameLevel(canvas:GetFrameLevel() + 12)
    end
    local w, h = overlay:GetWidth(), overlay:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local n = 0
    for i, s in ipairs(ED.work.steps) do
        if s.zoneMapId == mapId and s.x and s.y then
            local scale = s.coordUnit == "normalized" and 1 or 100
            n = n + 1
            local m = MarkFrame(n, overlay)
            m.index = i
            m.num:SetText(tostring(i))
            m:SetSize(i == ED.sel and 20 or 16, i == ED.sel and 20 or 16)
            m:ClearAllPoints()
            m:SetPoint("CENTER", overlay, "TOPLEFT", s.x / scale * w, -s.y / scale * h)
            m:Show()
            if n >= 150 then break end
        end
    end
end

local hooked = false
function GS:HookMap()
    local map = WorldMapFrame
    local sc = map and map.ScrollContainer
    if hooked or not (sc and sc.HookScript and sc.GetNormalizedCursorPosition and map.GetMapID) then return end
    hooked = true
    sc:HookScript("OnMouseUp", function(self, button)
        if not GS.mapPlacing or button ~= "LeftButton" then return end
        if IsControlKeyDown and IsControlKeyDown() then return end -- Ctrl-click is the map arrow (MyPins.lua)
        local ED = Editor()
        if not (ED and ED.IsOpen and ED:IsOpen()) then return end
        local x, y = self:GetNormalizedCursorPosition()
        local ok, res = GS:PlaceAt(map:GetMapID(), x, y, IsShiftKeyDown and IsShiftKeyDown())
        if not ok and res then Say(res) end
        GS:RefreshMapMarks()
    end)
    if map.HookScript then map:HookScript("OnShow", function() GS:RefreshMapMarks() end) end
    if map.SetMapID and hooksecurefunc then hooksecurefunc(map, "SetMapID", function() GS:RefreshMapMarks() end) end
end

function GS:SetMapPlacing(on)
    GS.mapPlacing = on and true or false
    if on then self:HookMap() end
    self:RefreshMapMarks()
    return GS.mapPlacing
end

E:OnGameEvent("PLAYER_ENTERING_WORLD", "GuideStudio", function() GS:HookMap() end)

---------------------------------------------------------------------------
-- Step by step compare (6072)
---------------------------------------------------------------------------
local function Place(s)
    local m = tonumber(s.zoneMapId) or 0
    if m <= 0 or not s.x then return nil end
    local scale = s.coordUnit == "normalized" and 100 or 1
    return m, (s.x or 0) * scale, (s.y or 0) * scale
end

-- What makes two steps "the same step": its type and quest, or its type
-- and rough place when it has no quest. Pure.
function GS.StepKey(s)
    local q = tonumber(s.questId) or 0
    if q > 0 then return ("%s:q%d:%s"):format(tostring(s.action), q, tostring(s.objective or s.objectiveSlot or "")) end
    local m, x, y = Place(s)
    if m then return ("%s:m%d:%d:%d"):format(tostring(s.action), m, math.floor(x / 5), math.floor(y / 5)) end
    return ("%s:n:%s"):format(tostring(s.action), tostring(s.note or ""))
end

-- What changed between two matched steps: a list of words. Pure.
function GS.StepChanges(a, b, ga, gb)
    local out = {}
    local ma, xa, ya = Place(a)
    local mb, xb, yb = Place(b)
    if ma ~= mb or (ma and (math.abs(xa - xb) > 1 or math.abs(ya - yb) > 1)) then out[#out + 1] = L["place"] end
    if (a.note or "") ~= (b.note or "") then out[#out + 1] = L["note"] end
    if (GS.WhoTag(a, ga) or "") ~= (GS.WhoTag(b, gb) or "") then out[#out + 1] = L["who it's for"] end
    if (a.optional and true or false) ~= (b.optional and true or false) then out[#out + 1] = L["optional"] end
    return out
end

-- Steps of two routes lined up: { { kind = "same"|"changed"|"gone"|"added",
-- a, b, changes } } and counts. Matching is by StepKey, longest common
-- order first (common start and end are cut first; a middle too big to
-- line up shows as gone and added). Pure.
function GS.Diff(ga, gb)
    local A, B = ga.steps or {}, gb.steps or {}
    local ka, kb = {}, {}
    for i, s in ipairs(A) do ka[i] = GS.StepKey(s) end
    for i, s in ipairs(B) do kb[i] = GS.StepKey(s) end
    local pairsList = {}
    local s0 = 0
    while s0 < #A and s0 < #B and ka[s0 + 1] == kb[s0 + 1] do s0 = s0 + 1; pairsList[#pairsList + 1] = { s0, s0 } end
    local ea, eb = #A, #B
    local tail = {}
    while ea > s0 and eb > s0 and ka[ea] == kb[eb] do table.insert(tail, 1, { ea, eb }); ea, eb = ea - 1, eb - 1 end
    local n, m = ea - s0, eb - s0
    local middle = {}
    if n > 0 and m > 0 and n * m <= GS.DIFF_CELLS then
        -- LCS table, rows of numbers.
        local T = {}
        for i = n + 1, 1, -1 do
            T[i] = {}
            for j = m + 1, 1, -1 do
                if i > n or j > m then T[i][j] = 0
                elseif ka[s0 + i] == kb[s0 + j] then T[i][j] = T[i + 1][j + 1] + 1
                else
                    local d, r = T[i + 1][j], T[i][j + 1]
                    T[i][j] = d >= r and d or r
                end
            end
        end
        local i, j = 1, 1
        while i <= n and j <= m do
            if ka[s0 + i] == kb[s0 + j] then middle[#middle + 1] = { s0 + i, s0 + j }; i, j = i + 1, j + 1
            elseif T[i + 1][j] >= T[i][j + 1] then middle[#middle + 1] = { s0 + i, nil }; i = i + 1
            else middle[#middle + 1] = { nil, s0 + j }; j = j + 1 end
        end
        while i <= n do middle[#middle + 1] = { s0 + i, nil }; i = i + 1 end
        while j <= m do middle[#middle + 1] = { nil, s0 + j }; j = j + 1 end
    else
        for i = s0 + 1, ea do middle[#middle + 1] = { i, nil } end
        for j = s0 + 1, eb do middle[#middle + 1] = { nil, j } end
    end
    for _, p in ipairs(middle) do pairsList[#pairsList + 1] = p end
    for _, p in ipairs(tail) do pairsList[#pairsList + 1] = p end
    local out, counts = {}, { same = 0, changed = 0, gone = 0, added = 0 }
    for _, p in ipairs(pairsList) do
        local a, b = p[1], p[2]
        local row
        if a and b then
            local ch = GS.StepChanges(A[a], B[b], ga, gb)
            row = { kind = #ch > 0 and "changed" or "same", a = a, b = b, changes = ch }
        elseif a then row = { kind = "gone", a = a }
        else row = { kind = "added", b = b } end
        counts[row.kind] = counts[row.kind] + 1
        out[#out + 1] = row
    end
    return out, counts
end

local function Describe(s)
    return Clean((E.DescribeStep and E:DescribeStep(s)) or s.note or s.action)
end

-- Lines for the compare window. Pure apart from L.
function GS.DiffLines(ga, gb, showSame)
    local rows, c = GS.Diff(ga, gb)
    local lines = {
        E:ThemeText("|cffffd966") .. L["%s compared with %s"]:format(Clean(ga.title or ga.id), Clean(gb.title or gb.id)) .. "|r",
        L["%d the same, %d changed, %d gone, %d added"]:format(c.same, c.changed, c.gone, c.added),
        " ",
    }
    for _, r in ipairs(rows) do
        if r.kind == "gone" then
            lines[#lines + 1] = (E:ThemeText("|cffff7777- %d. %s|r")):format(r.a, Describe(ga.steps[r.a]))
        elseif r.kind == "added" then
            lines[#lines + 1] = (E:ThemeText("|cff66ff99+ %d. %s|r")):format(r.b, Describe(gb.steps[r.b]))
        elseif r.kind == "changed" then
            lines[#lines + 1] = (E:ThemeText("|cffffd966~ %d > %d. %s (%s)|r")):format(r.a, r.b, Describe(gb.steps[r.b]), table.concat(r.changes, ", "))
        elseif showSame then
            lines[#lines + 1] = ("  %d > %d. %s"):format(r.a, r.b, Describe(gb.steps[r.b]))
        end
    end
    if c.gone + c.added + c.changed == 0 then lines[#lines + 1] = L["The steps are the same."] end
    return lines, c
end

function GS:ShowDiff(ga, gb)
    local G = E.Guidance
    local w = G and G:ListWindow("AetherGuideStepCompare", L["Compare step by step"], 1)
    local lines = GS.DiffLines(ga, gb, false)
    if not w then
        for _, l in ipairs(lines) do AetherGuide.Out(l) end
        return
    end
    local showSame = false
    w:SetColumns({ lines })
    w:SetButtons({
        { L["Show all steps"], function()
            showSame = not showSame
            w:SetColumns({ (GS.DiffLines(ga, gb, showSame)) })
        end },
        { L["Close"], function() w:Hide() end },
    })
    w:Show()
end

-- The route compare window gets a Step by step button.
local RC = E.RouteCompare
if RC and RC.Show then
    local show = RC.Show
    function RC:Show(a, b)
        local sa, sb = show(self, a, b)
        local G = E.Guidance
        local w = G and G.windows and G.windows.AetherGuideRouteCompare
        if w and w.SetButtons then
            w:SetButtons({
                { L["Step by step"], function() GS:ShowDiff(a, b) end },
                { L["Close"], function() w:Hide() end },
            })
        end
        return sa, sb
    end
end

---------------------------------------------------------------------------
-- Version history (6071)
---------------------------------------------------------------------------
local function Store()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.guideVersions) ~= "table" then AetherGuideDB.guideVersions = {} end
    return AetherGuideDB.guideVersions
end
local function Now() return (time and time()) or (os and os.time and os.time()) or 0 end

-- One kept version is { at, title, steps, text } with the route as text.
-- Anything else (a hand-edited or half-written save) is not a version.
local function GoodVersion(v) return type(v) == "table" and type(v.text) == "string" and v.text ~= "" end

-- Keep text as an earlier version of route id. Same as the newest: nothing.
-- Returns true when kept.
function GS:Snapshot(id, text, title, steps)
    if type(id) ~= "string" or type(text) ~= "string" or text == "" or #text > GS.MAX_TEXT then return false end
    local all = Store()
    local list = type(all[id]) == "table" and all[id] or {}
    all[id] = list
    -- Damaged entries left by an older or broken save are dropped.
    for i = #list, 1, -1 do if not GoodVersion(list[i]) then table.remove(list, i) end end
    local newest = list[#list]
    if newest and newest.text == text then return false end
    list[#list + 1] = { at = Now(), title = title, steps = steps, text = text }
    while #list > GS.KEEP do table.remove(list, 1) end
    -- Too many routes: drop the one changed longest ago.
    local n, oldestId, oldestAt = 0, nil, nil
    for rid, l in pairs(all) do
        n = n + 1
        local last = type(l) == "table" and l[#l]
        local at = type(last) == "table" and tonumber(last.at) or 0
        if rid ~= id and (not oldestAt or at < oldestAt) then oldestId, oldestAt = rid, at end
    end
    if n > GS.ROUTES and oldestId then all[oldestId] = nil end
    return true
end

-- The kept versions of route id, oldest first. Damaged entries are left out
-- (the numbers /ag versions shows are the numbers used here).
function GS:Versions(id)
    local l = Store()[id]
    if type(l) ~= "table" then return {} end
    local out = {}
    for _, v in ipairs(l) do if GoodVersion(v) then out[#out + 1] = v end end
    return out
end

function GS:ClearVersions(id)
    if type(AetherGuideDB) ~= "table" then return end
    if id then Store()[id] = nil else AetherGuideDB.guideVersions = nil end
end

local function When(at)
    if date and at and at > 0 then return date("%Y-%m-%d %H:%M", at) end
    return "?"
end
GS.When = When

-- A version as a route table, or nil and why. A version that no longer
-- reads (damaged, or from a format this add-on can't open) says so.
function GS:VersionGuide(id, n)
    n = tonumber(n)
    local v = n and self:Versions(id)[n]
    if not v then return nil, L["There's no version with that number."] end
    local ok, g = pcall(E.ParseGuideString, E, v.text)
    if not ok or type(g) ~= "table" then return nil, L["That version is damaged and can't be opened."] end
    return g, v
end

-- Open version n of route id in the editor. By default as a new copy; with
-- inPlace the route itself comes back as it was saved (same id, same
-- title), still a draft until you press Save, so nothing is lost on the way.
function GS:Restore(id, n, inPlace)
    local ED = Editor()
    if not ED then return false end
    if ED.work and ED.dirty then return false, L["save or close the route you're editing first (/ag edit)."] end
    local g, v = self:VersionGuide(id, n)
    if not g then return false, v end
    if inPlace then
        g.id = id
        ED.originalId = ED:IsOwn(id) and id or nil
    else
        g.id = ED:UniqueId(tostring(id) .. "_v" .. tostring(n))
        g.title = L["%s (version from %s)"]:format(tostring(g.title), When(v.at))
        ED.originalId = nil
    end
    ED.work, ED.sel, ED.dirty = g, #g.steps > 0 and 1 or nil, true
    ED:Open(false)
    return true
end

-- The route /ag versions talks about: the editor's, else the current one.
local function VersionRoute()
    local ED = Editor()
    local id = ED and ED.work and (ED.originalId or ED.work.id)
    if id and #GS:Versions(id) > 0 then return id end
    local g = E:GetActiveGuide()
    return g and g.id or id
end

E:RegisterSlash("versions", function(rest)
    local word, arg = tostring(rest or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local id = VersionRoute()
    if word == "clear" then
        if arg == "all" then GS:ClearVersions(nil); return Say(L["all earlier versions deleted."]) end
        if not id then return Say(L["pick one of your routes first."]) end
        GS:ClearVersions(id)
        return Say(L["earlier versions of this route deleted."])
    end
    if not id then return Say(L["pick one of your routes first."]) end
    local list = GS:Versions(id)
    if word == "restore" or word == "revert" or word == "compare" then
        local n = tonumber(arg)
        if word == "restore" or word == "revert" then
            local ok, err = GS:Restore(id, n, word == "revert")
            if ok and word == "revert" then return Say(L["the saved version is open in the editor in place of your route. Press Save to go back to it."]) end
            if ok then return Say(L["the version is open in the editor as a new route. Your route is unchanged."]) end
            return Say(err or L["There's no version with that number."])
        end
        local old, err = GS:VersionGuide(id, n)
        local cur = E:GetGuide(id) or (Editor() and Editor().work)
        if not old then return Say(err) end
        if not cur then return Say(L["That route isn't loaded."]) end
        return GS:ShowDiff(old, cur)
    end
    if #list == 0 then
        return Say(L["no earlier versions of this route yet. One is kept each time you save it in the editor."])
    end
    Say(L["earlier versions (/ag versions restore <n> opens one as a copy, compare <n> shows what changed, clear deletes them):"])
    for i = #list, 1, -1 do
        local v = list[i]
        AetherGuide.Out(("  %d. %s  %s  (%s)"):format(i, When(v.at), Clean(v.title or id), L["%d steps"]:format(tonumber(v.steps) or 0)))
    end
end, L["earlier versions of your route: /ag versions, restore <n>, compare <n>, clear"])

---------------------------------------------------------------------------
-- Test run (6070): play a draft without touching saved progress
---------------------------------------------------------------------------
local function Same(want, value)
    if want == value then return true end
    return type(want) == "string" and type(value) == "string" and #want >= 4
        and value:lower():sub(1, #want) == want:lower()
end
local function Matches(filter, value)
    if filter == nil then return true end
    for _, v in ipairs(List(filter)) do if Same(v, value) then return true end end
    return false
end

-- A new test run of guide as who ({ faction, class, race }). Pure.
function GS.NewSim(guide, who)
    local sim = { guide = guide, who = who or {}, picks = {}, done = {}, taken = {}, history = {}, inRoute = {} }
    for _, c in ipairs(guide.choices or {}) do
        if c.options and c.options[1] then sim.picks[c.group] = c.options[1].id end
    end
    for _, s in ipairs(guide.steps or {}) do
        if s.action == "TURNIN" and (s.questId or 0) > 0 then sim.inRoute[s.questId] = true end
    end
    sim.idx = GS.SimFind(sim, 1)
    return sim
end

-- Does a step apply in this test run? Pure.
function GS.SimApplies(sim, step, ignoreQuests)
    local who = sim.who
    if not (Matches(step.class, who.class) and Matches(step.race, who.race) and Matches(step.faction, who.faction)) then return false end
    if step.choice ~= nil then
        local ok = false
        for _, want in ipairs(List(step.choice)) do
            for _, picked in pairs(sim.picks) do if picked == want then ok = true end end
        end
        if not ok then return false end
    end
    if not ignoreQuests and type(step.pre) == "table" and #step.pre > 0 then
        local have = 0
        for _, q in ipairs(step.pre) do
            -- Only explicit scenario evidence or a simulated hand-in counts.
            if sim.done[q] then have = have + 1 end
        end
        if have < (tonumber(step.preNeed) or #step.pre) then return false end
    end
    return true
end

function GS.SimFind(sim, from)
    local steps = sim.guide.steps or {}
    for i = math.max(1, from), #steps do
        if GS.SimApplies(sim, steps[i]) then return i end
    end
    return nil
end

-- Things worth a look about the step the test run is on. Pure apart from L.
function GS.SimWarnings(sim, i)
    local s = sim.guide.steps[i]
    local out = {}
    if not s then return out end
    local q = tonumber(s.questId) or 0
    if (s.action == "ACCEPT" or s.action == "COMPLETE" or s.action == "TURNIN") and q <= 0 then
        out[#out + 1] = L["This step needs a quest ID."]
    end
    if not Place(s) and s.action ~= "HEARTH" then out[#out + 1] = L["This step has no place yet."] end
    if q > 0 then
        if s.action == "ACCEPT" and sim.done[q] then out[#out + 1] = L["This quest was already handed in earlier in the route."] end
        if (s.action == "COMPLETE" or s.action == "TURNIN") and not sim.taken[q] and not sim.done[q] then
            out[#out + 1] = L["This quest wasn't taken earlier in the route."]
        end
    end
    return out
end

-- Move on one step: what the current step did counts. Returns the new index.
function GS.SimNext(sim)
    local i = sim.idx
    if not i then return nil end
    local s = sim.guide.steps[i]
    local q = tonumber(s.questId) or 0
    sim.history[#sim.history + 1] = { idx = i, q = q, action = s.action, taken = sim.taken[q], done = sim.done[q] }
    if q > 0 then
        if s.action == "ACCEPT" then sim.taken[q] = true end
        if s.action == "TURNIN" then sim.done[q] = true end
    end
    sim.idx = GS.SimFind(sim, i + 1)
    return sim.idx
end

function GS.SimBack(sim)
    local h = table.remove(sim.history)
    if not h then return nil end
    if h.q > 0 then sim.taken[h.q], sim.done[h.q] = h.taken, h.done end
    sim.idx = h.idx
    return sim.idx
end

-- Steps this test run leaves out (for other sides, classes, paths). Pure.
function GS.SimLeftOut(sim)
    local n = 0
    for _, s in ipairs(sim.guide.steps or {}) do if not GS.SimApplies(sim, s, true) then n = n + 1 end end
    return n
end

local function PlaceText(s)
    local m, x, y = Place(s)
    if not m then return L["No place yet"] end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return ("%s  %.1f, %.1f"):format(info and info.name or L["Map %d"]:format(m), x, y)
end

-- Who you can test as: you, then each side, class and race the route names.
function GS.SimIdentities(guide, me)
    local out = { { label = L["You"], who = { faction = me.faction, class = me.class, race = me.race } } }
    local seen = {}
    local function add(field, value, label)
        local key = field .. ":" .. tostring(value)
        if seen[key] or me[field] == value then return end
        seen[key] = true
        local who = { faction = me.faction, class = me.class, race = me.race }
        who[field] = value
        out[#out + 1] = { label = label, who = who }
    end
    for _, s in ipairs(guide.steps or {}) do
        for _, f in ipairs(List(s.faction)) do add("faction", f, FACTION_NAMES[f] or tostring(f)) end
        for _, c in ipairs(List(s.class)) do add("class", c, CLASS_NAMES[c] or tostring(c)) end
        for _, r in ipairs(List(s.race)) do add("race", r, RACE_NAMES[r] or tostring(r)) end
    end
    return out
end

function GS.SimLines(sim, label)
    local steps = sim.guide.steps or {}
    local left = {}
    local i = sim.idx
    left[#left + 1] = E:ThemeText("|cffffd966") .. Clean(sim.guide.title or sim.guide.id) .. "|r"
    left[#left + 1] = L["Testing as: %s. Your saved progress isn't touched."]:format(label or L["You"])
    for _, c in ipairs(sim.guide.choices or {}) do
        local picked
        for _, o in ipairs(c.options or {}) do if o.id == sim.picks[c.group] then picked = o.text or o.id end end
        left[#left + 1] = L["Path: %s: %s"]:format(Clean(c.text or c.group), Clean(picked or "?"))
    end
    left[#left + 1] = " "
    if not i then
        left[#left + 1] = L["End of the route. %d steps played."]:format(#sim.history)
    else
        local s = steps[i]
        left[#left + 1] = E:ThemeText("|cff66d9ff") .. L["Step %d of %d"]:format(i, #steps) .. "|r"
        left[#left + 1] = Describe(s)
        left[#left + 1] = PlaceText(s)
        local tag = GS.WhoTag(s, sim.guide)
        if tag then left[#left + 1] = L["Only for: %s"]:format(tag) end
        for _, w in ipairs(GS.SimWarnings(sim, i)) do left[#left + 1] = E:ThemeText("|cffff7777") .. w .. "|r" end
        left[#left + 1] = " "
        left[#left + 1] = L["Next up:"]
        local j, n = i, 0
        while n < 6 do
            j = GS.SimFind(sim, j + 1)
            if not j then break end
            n = n + 1
            left[#left + 1] = ("  %d. %s"):format(j, Describe(steps[j]))
        end
    end
    local right = { E:ThemeText("|cffffd966") .. L["Branches"] .. "|r" }
    local outline = GS.Outline(sim.guide)
    if #outline == 0 then right[#right + 1] = L["Every step is for everyone."] end
    for _, b in ipairs(outline) do
        right[#right + 1] = L["%s: %d steps (%d-%d)"]:format(b.tag, b.count, b.first, b.last)
    end
    right[#right + 1] = " "
    right[#right + 1] = L["%d steps are left out for this test."]:format(GS.SimLeftOut(sim))
    return left, right
end

GS.sim = nil
local pointing = false

local function PointArrow()
    local MP = E.MyPins
    local s = GS.sim and GS.sim.idx and GS.sim.guide.steps[GS.sim.idx]
    if not (MP and s) then return end
    local m, x, y = Place(s)
    if m and MP:PointAt(m, x / 100, y / 100, L["Test run step %d"]:format(GS.sim.idx)) then pointing = true end
end

local function StopTest()
    if pointing and E.MyPins then E.MyPins:Stop() end
    pointing = false
    GS.sim = nil
end
GS.StopTest = StopTest

-- Start a test run of a route (the editor's draft when nothing is given).
-- With a scenario (StudioPublish.lua: side, class, race, level, quests done,
-- paths) the run starts as that player; GS.ApplyScenario sets it up.
function GS:Test(guide, scenario)
    local ED = Editor()
    guide = guide or (ED and ED.work)
    if not guide or #(guide.steps or {}) == 0 then return false, L["Open a route with steps in the editor first (/ag edit)."] end
    local me = {
        faction = UnitFactionGroup and UnitFactionGroup("player"),
        class = UnitClass and select(2, UnitClass("player")),
        race = UnitRace and select(2, UnitRace("player")),
    }
    local ids = GS.SimIdentities(guide, me)
    if scenario and GS.ApplyScenario then
        table.insert(ids, 1, { label = Clean(scenario.name or "?"), who = { faction = scenario.faction, class = scenario.class, race = scenario.race }, scenario = scenario })
    end
    local at = 1
    GS.sim = GS.NewSim(E:CopyRouteData(guide), ids[1].who)
    if ids[1].scenario then GS.ApplyScenario(GS.sim, ids[1].scenario) end
    local G = E.Guidance
    local w = G and G:ListWindow("AetherGuideTestRun", L["Test run"], 2)
    if not w then return true end
    local function Show()
        local left, right = GS.SimLines(GS.sim, ids[at].label)
        w:SetColumns({ left, right })
        PointArrow()
    end
    local function Restart()
        local picks = GS.sim and GS.sim.picks
        GS.sim = GS.NewSim(GS.sim.guide, ids[at].who)
        if picks then GS.sim.picks = picks; GS.sim.idx = GS.SimFind(GS.sim, 1) end
        if ids[at].scenario then GS.ApplyScenario(GS.sim, ids[at].scenario) end
        Show()
    end
    w:SetButtons({
        { L["Back"], function() if GS.sim then GS.SimBack(GS.sim); Show() end end },
        { L["Next"], function() if GS.sim then GS.SimNext(GS.sim); Show() end end },
        { L["Play as"], function() at = at % #ids + 1; Restart() end },
        { L["Path"], function()
            local sim = GS.sim
            local c = sim and sim.guide.choices and sim.guide.choices[1]
            if not c then return end
            -- Step through every combination of picks, first group fastest.
            for _, grp in ipairs(sim.guide.choices) do
                local k = 1
                for n, o in ipairs(grp.options) do if o.id == sim.picks[grp.group] then k = n end end
                local nextK = k % #grp.options + 1
                sim.picks[grp.group] = grp.options[nextK].id
                if nextK ~= 1 then break end
            end
            sim.history, sim.done, sim.taken = {}, {}, {}
            if ids[at].scenario then GS.ApplyScenario(sim, ids[at].scenario, true) end
            sim.idx = GS.SimFind(sim, 1)
            Show()
        end },
        { L["Close"], function() w:Hide() end },
    })
    if not w.studioHooked and w.HookScript then
        w.studioHooked = true
        w:HookScript("OnHide", function() StopTest() end)
    end
    w:Show()
    Show()
    return true
end

E:RegisterSlash("tryroute", function(rest)
    local guide
    rest = Trim(rest)
    if rest:lower() == "check" or rest:lower():match("^check%s") then
        local name = Trim(rest:sub(6))
        if name ~= "" and E.RouteCompare then guide = E.RouteCompare:Find(name) end
        if name ~= "" and not guide then return Say(L["That route isn't loaded."]) end
        return GS:CheckCommand(guide)
    end
    if rest ~= "" and E.RouteCompare then guide = E.RouteCompare:Find(rest) end
    if rest ~= "" and not guide then return Say(L["That route isn't loaded."]) end
    local ok, err = GS:Test(guide)
    if not ok and err then Say(err) end
end, L["test run your draft route (or a route you name) without touching your progress"])

---------------------------------------------------------------------------
-- Route check (6.0 final #16, #19): every way through a branching route,
-- and the prerequisites ("after <quest>") the player wrote
---------------------------------------------------------------------------
GS.MAX_RUNS = 3000   -- ways through a route that a check plays
GS.MAX_ISSUES = 8    -- lines a check shows before "and n more"

-- Can steps a and b both be on the way of one player? Different sides,
-- classes, races or paths of the same choice rule that out. Pure.
local function Overlap(a, b)
    if a == nil or b == nil then return true end
    for _, x in ipairs(List(a)) do for _, y in ipairs(List(b)) do if Same(x, y) or Same(y, x) then return true end end end
    return false
end
local function SameWay(guide, a, b)
    if not (Overlap(a.faction, b.faction) and Overlap(a.class, b.class) and Overlap(a.race, b.race)) then return false end
    if a.choice == nil or b.choice == nil then return true end
    local groupOf = {}
    for _, c in ipairs(guide.choices or {}) do for _, o in ipairs(c.options or {}) do groupOf[o.id] = c.group end end
    local byGroup = {}
    for _, o in ipairs(List(a.choice)) do
        local g = groupOf[o] or o
        byGroup[g] = byGroup[g] or {}
        byGroup[g][o] = true
    end
    local meets = {}
    for _, o in ipairs(List(b.choice)) do
        local g = groupOf[o] or o
        if byGroup[g] then meets[g] = meets[g] or byGroup[g][o] or false end
    end
    for _, ok in pairs(meets) do if not ok then return false end end
    return true
end

-- Problems with the prerequisites of a route's steps ("after <quest>", the
-- step's pre list): a quest that is handed in only later, never on the same
-- way, never at all, or steps that wait for each other. Returns a list of
-- { kind, step, quest, other, steps } where kind is "self", "later",
-- "branch", "unknown" or "cycle". Pure apart from E:QuestTitle.
function GS.PreIssues(guide)
    local out = {}
    local steps = type(guide) == "table" and guide.steps or {}
    local turnins = {}
    for i, s in ipairs(steps) do
        local q = tonumber(s.questId) or 0
        if s.action == "TURNIN" and q > 0 then turnins[q] = turnins[q] or {}; table.insert(turnins[q], i) end
    end
    local hard = {} -- step -> steps it can only start after
    for i, s in ipairs(steps) do
        local pre = type(s.pre) == "table" and s.pre or {}
        if #pre > 0 then
            local need = math.min(#pre, tonumber(s.preNeed) or #pre)
            local have, bad = 0, {}
            for _, q in ipairs(pre) do
                local list = turnins[q]
                local before, later, together
                for _, j in ipairs(list or {}) do
                    if j < i then
                        before = true
                        if SameWay(guide, steps[j], s) then together = true end
                    else
                        later = later or j
                    end
                end
                if together then
                    have = have + 1
                elseif q == tonumber(s.questId) and (list == nil or later) and (s.action == "TURNIN" or s.action == "ACCEPT" or s.action == "COMPLETE") then
                    bad[#bad + 1] = { kind = "self", step = i, quest = q }
                elseif before then
                    bad[#bad + 1] = { kind = "branch", step = i, quest = q, other = list[1] }
                elseif later then
                    bad[#bad + 1] = { kind = "later", step = i, quest = q, other = later }
                elseif E.QuestTitle and E:QuestTitle(q) then
                    -- Not in the route: taken as done before it.
                    have = have + 1
                else
                    bad[#bad + 1] = { kind = "unknown", step = i, quest = q }
                end
            end
            if have < need then
                for _, b in ipairs(bad) do out[#out + 1] = b end
            end
            -- Needing every one of them: the step waits for all their hand-ins.
            if need == #pre then
                local to = {}
                for _, q in ipairs(pre) do for _, j in ipairs(turnins[q] or {}) do to[#to + 1] = j end end
                hard[i] = to
            end
        end
    end
    -- Steps that wait for each other (a loop of "after" quests).
    -- A quest's hand-in follows its pickup, so that is a step it waits for too.
    local accepts = {}
    for i, s in ipairs(steps) do
        local q = tonumber(s.questId) or 0
        if s.action == "ACCEPT" and q > 0 then accepts[q] = accepts[q] or {}; table.insert(accepts[q], i) end
    end
    local function waitsFor(i)
        local to = {}
        for _, j in ipairs(hard[i] or {}) do to[#to + 1] = j end
        local s = steps[i]
        local q = tonumber(s.questId) or 0
        if (s.action == "TURNIN" or s.action == "COMPLETE") and q > 0 then
            for _, j in ipairs(accepts[q] or {}) do to[#to + 1] = j end
        end
        return to
    end
    local state, stack, cyc = {}, {}, {}
    local function visit(i)
        state[i] = 1
        stack[#stack + 1] = i
        for _, j in ipairs(waitsFor(i)) do
            if j ~= i then
                if state[j] == 1 then
                    for k = #stack, 1, -1 do
                        cyc[stack[k]] = true
                        if stack[k] == j then break end
                    end
                elseif not state[j] then visit(j) end
            end
        end
        stack[#stack] = nil
        state[i] = 2
    end
    for i in pairs(hard) do if not state[i] then visit(i) end end
    local members = {}
    for i in pairs(cyc) do members[#members + 1] = i end
    if #members > 0 then
        table.sort(members)
        -- Said once, not once per step.
        for k = #out, 1, -1 do if cyc[out[k].step] and out[k].kind == "later" then table.remove(out, k) end end
        out[#out + 1] = { kind = "cycle", step = members[1], steps = members }
    end
    table.sort(out, function(a, b)
        if a.step ~= b.step then return a.step < b.step end
        if a.kind ~= b.kind then return a.kind < b.kind end
        return (a.quest or 0) < (b.quest or 0)
    end)
    return out
end

-- Every way through a branching route, played step by step with the test
-- run's own rules: each combination of the route's paths, played as each
-- side, class and race it names (and as someone it names nothing for).
-- Returns { runs, truncated, unreachable, stalled, emptyPaths, endless, empty }:
--   unreachable   steps no way through ever plays
--   stalled       steps skipped on some way because a prerequisite never
--                 happens there (the route goes on without them)
--   emptyPaths    options of a choice that no step belongs to
--   endless       ways that never reached the end
--   empty         ways that play no step at all
-- The player's saved progress is not touched. Pure.
function GS.Simulate(guide)
    local steps = type(guide) == "table" and guide.steps or {}
    local res = { runs = 0, truncated = false, unreachable = {}, stalled = {}, emptyPaths = {}, endless = 0, empty = 0 }
    if #steps == 0 then return res end
    local values = { faction = {}, class = {}, race = {} }
    for _, s in ipairs(steps) do
        for field, list in pairs(values) do
            for _, v in ipairs(List(s[field])) do AddUnique(list, v) end
        end
    end
    -- false is "somebody the route names nothing for".
    local function withNone(list)
        local out = { false }
        for _, v in ipairs(list) do out[#out + 1] = v end
        return out
    end
    local factions, classes, races = withNone(values.faction), withNone(values.class), withNone(values.race)
    -- Paths: every combination of one option per choice.
    local combos = { {} }
    for _, c in ipairs(guide.choices or {}) do
        if type(c.options) == "table" and #c.options > 0 then
            local grown = {}
            for _, base in ipairs(combos) do
                for _, o in ipairs(c.options) do
                    if #grown >= GS.MAX_RUNS then res.truncated = true; break end
                    local copy = {}
                    for k, v in pairs(base) do copy[k] = v end
                    copy[c.group] = o.id
                    grown[#grown + 1] = copy
                end
            end
            combos = grown
        end
    end
    local played, stalled = {}, {}
    local work = E:CopyRouteData(guide)
    for _, picks in ipairs(combos) do
        for _, f in ipairs(factions) do
            for _, c in ipairs(classes) do
                for _, r in ipairs(races) do
                    if res.runs >= GS.MAX_RUNS then res.truncated = true; break end
                    res.runs = res.runs + 1
                    local sim = GS.NewSim(work, { faction = f or nil, class = c or nil, race = r or nil })
                    for g, o in pairs(picks) do sim.picks[g] = o end
                    sim.idx = GS.SimFind(sim, 1)
                    local n, seen = 0, {}
                    while sim.idx do
                        n = n + 1
                        seen[sim.idx] = true
                        played[sim.idx] = true
                        local before = sim.idx
                        local after = GS.SimNext(sim)
                        if n > #steps or (after and after <= before) then res.endless = res.endless + 1; break end
                    end
                    if n == 0 then res.empty = res.empty + 1 end
                    for i, s in ipairs(steps) do
                        if not seen[i] and GS.SimApplies(sim, s, true) and not GS.SimApplies(sim, s) then stalled[i] = true end
                    end
                end
            end
        end
    end
    for i = 1, #steps do
        if stalled[i] then res.stalled[#res.stalled + 1] = i
        elseif not played[i] and not res.truncated then res.unreachable[#res.unreachable + 1] = i end
    end
    -- A path no step belongs to.
    local used = {}
    for _, s in ipairs(steps) do for _, o in ipairs(List(s.choice)) do used[o] = true end end
    for _, c in ipairs(guide.choices or {}) do
        for _, o in ipairs(c.options or {}) do
            if not used[o.id] then res.emptyPaths[#res.emptyPaths + 1] = { group = c.group, option = o.text or o.id } end
        end
    end
    return res
end

-- Does the route's "next route" chain lead back to a route already in it?
-- Returns the id where it does, or nil. Pure apart from E:GetGuide.
function GS.NextLoop(guide)
    if type(guide) ~= "table" or type(guide.nextGuideId) ~= "string" or guide.nextGuideId == "" then return nil end
    local seen, id, n = { [guide.id] = true }, guide.nextGuideId, 0
    while id and id ~= "" and n < 200 do
        if seen[id] then return id end
        seen[id] = true
        local g = E.GetGuide and E:GetGuide(id)
        id = g and g.nextGuideId
        n = n + 1
    end
    return nil
end

-- Everything wrong with a route that a player should hear about, as
-- { kind, step, ref, text } in step order (route-wide ones last). `fast`
-- leaves out playing the route through. Pure apart from L.
function GS.RouteIssues(guide, fast)
    local out = {}
    local steps = type(guide) == "table" and guide.steps or {}
    local hasPre = {}
    for _, p in ipairs(GS.PreIssues(guide)) do
        local text
        if p.kind == "later" then
            text = L["Step %d needs quest %d handed in first, but that happens at step %d, later in the route."]:format(p.step, p.quest, p.other)
        elseif p.kind == "branch" then
            text = L["Step %d needs quest %d handed in first, but that is only done on another side or path (step %d)."]:format(p.step, p.quest, p.other)
        elseif p.kind == "unknown" then
            text = L["Step %d needs quest %d handed in first, but nothing in this route or the quest data knows that quest."]:format(p.step, p.quest)
        elseif p.kind == "self" then
            text = L["Step %d needs its own quest (%d) handed in first."]:format(p.step, p.quest)
        elseif p.kind == "cycle" then
            local names = {}
            for _, i in ipairs(p.steps) do names[#names + 1] = tostring(i) end
            text = L["Steps %s wait for each other, so none of them can ever start."]:format(table.concat(names, ", "))
        end
        if text then
            out[#out + 1] = { kind = p.kind, step = p.step, ref = steps[p.step], text = text }
            hasPre[p.step] = true
            for _, i in ipairs(p.steps or {}) do hasPre[i] = true end
        end
    end
    if not fast then
        local sim = GS.Simulate(guide)
        for _, i in ipairs(sim.unreachable) do
            if not hasPre[i] then
                out[#out + 1] = { kind = "never", step = i, ref = steps[i],
                    text = L["Step %d can never be reached, on any path or for any side."]:format(i) }
            end
        end
        for _, i in ipairs(sim.stalled) do
            if not hasPre[i] then
                out[#out + 1] = { kind = "stalled", step = i, ref = steps[i],
                    text = L["Step %d waits for a quest that is never handed in on some paths, so the route skips it there."]:format(i) }
            end
        end
        for _, p in ipairs(sim.emptyPaths) do
            out[#out + 1] = { kind = "emptyPath", step = 0, text = L["The path \"%s\" has no steps."]:format(Clean(p.option)) }
        end
        if sim.endless > 0 then
            out[#out + 1] = { kind = "endless", step = 0, text = L["Some ways through this route never reach an end."] }
        end
        if sim.empty > 0 then
            out[#out + 1] = { kind = "empty", step = 0, text = L["Some combinations of side, class and path would play no step at all."] }
        end
    end
    if GS.NextLoop(guide) then
        out[#out + 1] = { kind = "nextLoop", step = 0, text = L["This route's next route leads back to a route already played, so it never ends."] }
    end
    table.sort(out, function(a, b)
        local sa, sb = a.step == 0 and math.huge or a.step, b.step == 0 and math.huge or b.step
        if sa ~= sb then return sa < sb end
        return a.kind < b.kind
    end)
    return out
end

-- The issues as text lines: at most GS.MAX_ISSUES, then "and n more".
function GS.CheckLines(guide, fast)
    local issues = GS.RouteIssues(guide, fast)
    local lines = {}
    for i, p in ipairs(issues) do
        if i > GS.MAX_ISSUES then
            lines[#lines + 1] = L["...and %d more."]:format(#issues - GS.MAX_ISSUES)
            break
        end
        lines[#lines + 1] = p.text
    end
    return lines, issues
end

-- /ag tryroute check: the check for the draft (or a route you name).
function GS:CheckCommand(guide)
    local ED = Editor()
    guide = guide or (ED and ED.work)
    if not guide or #(guide.steps or {}) == 0 then return Say(L["Open a route with steps in the editor first (/ag edit)."]) end
    local lines = GS.CheckLines(guide)
    if #lines == 0 then return Say(L["Route check: no dead ends, loops or broken prerequisites."]) end
    for _, t in ipairs(lines) do Say(t) end
end

---------------------------------------------------------------------------
-- /ag edit paths: choices for the route in the editor
---------------------------------------------------------------------------
function GS:PathsCommand(raw)
    local ED = Editor()
    local work = ED and ED.work
    if not work then return Say(L["Open the route editor first (/ag edit)."]) end
    raw = Trim(raw)
    if raw:lower() == "clear" then
        GS.ClearPaths(work)
        ED.dirty = true
        if ED.Refresh then ED.Refresh() end
        return Say(L["the route's paths are removed."])
    end
    if raw == "" then
        if not work.choices or #work.choices == 0 then
            return Say(L["no paths yet. /ag edit paths <question>: <option>, <option> adds one."])
        end
        for _, c in ipairs(work.choices) do
            local names = {}
            for _, o in ipairs(c.options) do names[#names + 1] = o.text or o.id end
            AetherGuide.Out(("  %s: %s"):format(Clean(c.text or c.group), Clean(table.concat(names, ", "))))
        end
        return Say(L["put \"path <option>\" in a step's Only for box to make it part of that path."])
    end
    local question, options = raw:match("^(.-)%s*:%s*(.+)$")
    local group, err = GS.AddPath(work, question or raw, options)
    if not group then return Say(err) end
    ED.dirty = true
    if ED.Refresh then ED.Refresh() end
    Say(L["path added. The first option is the default; players pick with /ag path."])
end

---------------------------------------------------------------------------
-- Dashboard: your routes in the making
---------------------------------------------------------------------------
GS.ICON = "Interface\\Icons\\INV_Misc_Note_01"
function GS.Items()
    local out = {}
    local ED = Editor()
    local R = E.Recorder
    if R and R.IsRecording and R:IsRecording() then
        out[#out + 1] = { icon = GS.ICON, text = L["Recording: %d steps"]:format(R:Count()),
            tip = function() return L["Recording a route"], { { text = L["Click to stop and open it in the route editor."], color = "muted" } } end,
            click = function() R:Stop(); R:OpenInEditor() end }
    elseif R and R.Count and R:Count() > 0 then
        out[#out + 1] = { icon = GS.ICON, text = L["Recorded: %d steps"]:format(R:Count()),
            tip = function() return L["A finished recording"], { { text = L["Click to open it in the route editor."], color = "muted" } } end,
            click = function() R:OpenInEditor() end }
    end
    if ED and ED.work and ED.dirty then
        local title = Clean(ED.work.title)
        out[#out + 1] = { icon = GS.ICON, text = L["Not saved: %s"]:format(title),
            tip = function() return title, { { text = L["Click to go on editing. Right-click for a test run."], color = "muted" } } end,
            click = function() ED:Open(false) end,
            rightClick = function() GS:Test(ED.work) end }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "studio", order = 62, head = L["Your routes in the making"], items = GS.Items })
end

-- A line under the step while you record.
if E.RegisterNoteLine then
    E:RegisterNoteLine("routeRecording", function()
        local R = E.Recorder
        if R and R.IsRecording and R:IsRecording() then
            return L["Recording your route: %d steps (/ag rec stop)"]:format(R:Count())
        end
    end, 95)
end
