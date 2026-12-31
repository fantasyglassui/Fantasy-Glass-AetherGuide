-- AetherGuide/Recorder.lua
-- Record a route as you play (6.0: gameplay route recorder and quest event
-- recorder). Off until you turn on "Record routes" (or /ag rec on). Then:
--   /ag rec start [title]   start a recording
--   /ag rec mark [note]     add a step where you stand
--   /ag rec stop            stop recording (the steps are kept)
--   /ag rec edit            open the recording in the route editor as a draft
--   /ag rec load            play it as it is
--   /ag rec clear           throw the recording away
-- What it records: quests taken and handed in, each quest objective as you
-- finish it (or the whole quest when it's ready), flights taken, Hearthstone
-- uses and, with "Record travel points" on, a point when you've walked a
-- good way or changed zone. Places are where you stood. The recording is
-- kept per character (AetherGuideCharDB.routeRecording) so a reload doesn't
-- lose it, and it's capped: past MAX steps the oldest go.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Recorder = {}
Engine.Recorder = Recorder

Recorder.MAX = 500          -- steps kept in one recording
Recorder.TRAVEL_YARDS = 250 -- a travel point after walking this far from the last step
Recorder.SIMPLIFY_YARDS = 20 -- a walked point this close to the straight line between its neighbours is left out
Recorder.HEARTHSTONE = 8690 -- the Hearthstone spell (Core.lua uses the same)

Engine:RegisterSetting({
    key = "recordRoutes", section = "other", default = false,
    label = L["Record routes"],
    tooltip = L["Lets /ag rec start record the quests you take, finish and hand in, as steps of your own route. Nothing is recorded until you start a recording."],
})
Engine:RegisterSetting({
    key = "recordTravelPoints", section = "other", default = false,
    label = L["Record travel points"],
    tooltip = L["While recording, also add a travel step when you've walked a good way or changed zone."],
})
Engine:RegisterSetting({
    key = "recordObjectives", section = "other", default = true,
    label = L["Record each quest objective"],
    tooltip = L["While recording, add a step for each quest objective as you finish it. Off: one step when the whole quest is ready."],
})

local function Say(text)
    if print then AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
end

-- The saved recording: { meta, steps, recording, done = {quest=true},
-- objs = {["quest:slot"]=true}, dropped }.
local function State()
    if type(AetherGuideCharDB) ~= "table" then
        Recorder.mem = Recorder.mem or { steps = {}, done = {}, objs = {} }
        return Recorder.mem
    end
    local s = AetherGuideCharDB.routeRecording
    if type(s) ~= "table" then
        s = { steps = {}, done = {}, objs = {} }
        AetherGuideCharDB.routeRecording = s
    end
    s.steps = type(s.steps) == "table" and s.steps or {}
    s.done = type(s.done) == "table" and s.done or {}
    s.objs = type(s.objs) == "table" and s.objs or {}
    return s
end
Recorder.State = State

-- Read without making the saved table (dashboard, note line, the ticker).
local EMPTY = { steps = {}, done = {}, objs = {} }
local function Peek()
    if type(AetherGuideCharDB) ~= "table" then return Recorder.mem or EMPTY end
    local s = AetherGuideCharDB.routeRecording
    if type(s) ~= "table" or type(s.steps) ~= "table" then return EMPTY end
    return s
end

local function GetPlayerCoords()
    local mapId = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not mapId then return 0, 0, 0 end
    local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapId, "player")
    if not pos then return mapId, 0, 0 end
    local px, py = pos.x, pos.y
    if pos.GetXY then px, py = pos:GetXY() end
    local x = tonumber(("%.1f"):format((px or 0) * 100)) or 0
    local y = tonumber(("%.1f"):format((py or 0) * 100)) or 0
    return mapId, x, y
end

local function ZoneName(mapId)
    local info = C_Map and C_Map.GetMapInfo and mapId and C_Map.GetMapInfo(mapId)
    return info and info.name or L["Map %d"]:format(tonumber(mapId) or 0)
end

local function GetQuestName(questId)
    return Engine:QuestTitle(questId) or L["Quest #%s"]:format(tostring(questId))
end

-- The objective's words without the count ("Kobold Vermin slain: 4/10"
-- -> "Kobold Vermin slain"), so the step matches it at any count. Pure.
function Recorder.ObjectiveName(text)
    text = tostring(text or "")
    text = text:gsub("%s*:%s*%d+%s*/%s*%d+%s*$", ""):gsub("^%s*%d+%s*/%s*%d+%s*", "")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    return text ~= "" and text or nil
end

-- Add a step at the player's spot. extra: fields to set on the step.
local function AppendStep(action, questId, customNote, extra)
    local st = State()
    if not st.recording then return nil end
    local mapId, x, y = GetPlayerCoords()
    questId = tonumber(questId) or 0
    if questId <= 0 and (action == "ACCEPT" or action == "COMPLETE" or action == "TURNIN") then action = "TRAVEL" end
    local qName = questId > 0 and GetQuestName(questId) or nil
    local defaultNote = (action == "ACCEPT" and L["Accept %s"]:format(qName))
        or (action == "COMPLETE" and L["Complete objectives for %s"]:format(qName))
        or (action == "TURNIN" and L["Turn in %s"]:format(qName))
        or qName
    local step = { action = action, questId = questId, zoneMapId = mapId, x = x, y = y, note = customNote or defaultNote }
    for k, v in pairs(extra or {}) do step[k] = v end
    table.insert(st.steps, step)
    while #st.steps > Recorder.MAX do
        table.remove(st.steps, 1)
        if not st.dropped then
            st.dropped = true
            Say(L["the recording is full. The oldest steps are being dropped."])
        end
    end
    st.last = { map = mapId, x = x, y = y }
    if print then
        AetherGuide.Out((Engine:ThemeText("|cff66d9ff[AetherGuide Rec]|r ") .. L["#%d [%s] %s (Map %d @ %.1f, %.1f)"]):format(
            #st.steps, action, tostring(step.note or qName or ""), mapId, x, y))
    end
    Engine:FireEvent("RECORDING_CHANGED")
    return step
end
Recorder.AppendStep = AppendStep

function Recorder:IsAllowed() return Engine:GetSetting("recordRoutes") == true end

function Recorder:Start(title, category)
    if not self:IsAllowed() then
        Say(L["recording is off. Turn on Record routes in the settings (Other), or type /ag rec on."])
        return false
    end
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "Both"
    local lvl = UnitLevel and UnitLevel("player") or 1
    local stamp = tostring(time and time() or (GetTime and math.floor(GetTime())) or math.random(1000, 9999))
    local st = State()
    st.meta = {
        id = "rec_" .. stamp,
        title = (title and title ~= "") and title or L["Recorded Route %s"]:format(stamp),
        category = (category and category ~= "") and category or L["Recorded Routes"],
        faction = (faction == "Alliance" or faction == "Horde") and faction or "Both",
        minLevel = math.max(1, lvl), maxLevel = math.min(60, math.max(1, lvl) + 5),
    }
    st.steps, st.done, st.objs, st.dropped, st.last, st.taxi = {}, {}, {}, nil, nil, nil
    st.interrupted=nil
    st.recording = true
    self:Listen()
    Say(L["recording started. Quests you take, finish and hand in become steps. /ag rec stop ends it."])
    return true
end

function Recorder:AddManualMark(note)
    if not Peek().recording then
        Say(L["Start recording first with /ag rec start."])
        return
    end
    local step = Engine:GetActiveStep()
    local qid = (step and step.questId) or 0
    AppendStep(qid > 0 and "COMPLETE" or "TRAVEL", qid, (note and note ~= "") and note or L["Waypoint marker"])
end

function Recorder:Stop()
    local st = Peek()
    if not st.recording then
        Say(L["AetherGuide Recorder is not running."])
        return nil
    end
    st.recording = false
    self:Listen()
    Say(L["recording stopped with %d steps. /ag rec edit opens it in the route editor."]:format(#st.steps))
    Engine:FireEvent("RECORDING_CHANGED")
    return self:BuildGuideTable()
end

function Recorder:Clear()
    if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.routeRecording = nil end
    self.mem = nil
    self:Listen()
    Engine:FireEvent("RECORDING_CHANGED")
end

---------------------------------------------------------------------------
-- Simplify the walked path (6.0 final #18)
---------------------------------------------------------------------------
-- How many yards a map is wide and high, or nil when the game won't say.
-- (A function of its own so a test can stand in for the game.)
function Recorder.MapSize(mapId)
    local G = Engine.Guidance
    if G and G.MapYards then return G.MapYards(mapId) end
end

-- Is this step a walked point the recorder added by itself? Quest steps,
-- flights, Hearthstones, "Into <zone>" points (a map change), your own marks
-- and anything you've added to the step are never one. Pure.
function Recorder.IsWalkPoint(step)
    if type(step) ~= "table" or step.action ~= "TRAVEL" then return false end
    if (tonumber(step.questId) or 0) ~= 0 then return false end
    if step.note ~= nil and step.note ~= L["Walk here"] then return false end
    for k in pairs(step) do
        if k ~= "action" and k ~= "questId" and k ~= "zoneMapId" and k ~= "x" and k ~= "y" and k ~= "note" then return false end
    end
    return type(step.x) == "number" and type(step.y) == "number" and (tonumber(step.zoneMapId) or 0) > 0
end

-- Which of points (each { x, y } in yards) to keep so the line stays within
-- tolerance of the original: Douglas-Peucker. The first and last always stay.
-- Returns a table keep[i] = true. Pure.
function Recorder.DouglasPeucker(points, tolerance)
    local n = #points
    local keep = {}
    if n == 0 then return keep end
    keep[1], keep[n] = true, true
    local todo = { { 1, n } }
    while #todo > 0 do
        local range = table.remove(todo)
        local a, b = range[1], range[2]
        if b - a > 1 then
            local ax, ay, bx, by = points[a][1], points[a][2], points[b][1], points[b][2]
            local dx, dy = bx - ax, by - ay
            local len2 = dx * dx + dy * dy
            local far, at = -1, nil
            for i = a + 1, b - 1 do
                local px, py = points[i][1], points[i][2]
                local d
                if len2 == 0 then
                    d = math.sqrt((px - ax) ^ 2 + (py - ay) ^ 2)
                else
                    -- Distance to the segment, not the endless line: a point
                    -- that goes past an end (a turn back) is far from it.
                    local t = math.max(0, math.min(1, ((px - ax) * dx + (py - ay) * dy) / len2))
                    d = math.sqrt((px - (ax + t * dx)) ^ 2 + (py - (ay + t * dy)) ^ 2)
                end
                if d > far then far, at = d, i end
            end
            if at and far > tolerance then
                keep[at] = true
                todo[#todo + 1] = { a, at }
                todo[#todo + 1] = { at, b }
            end
        end
    end
    return keep
end

-- A recording with its redundant walked points taken out: runs of walked
-- points on one map are thinned so the line you walked stays within
-- `tolerance` yards (default SIMPLIFY_YARDS). Turns stay, the point where
-- you changed map stays, and every other kind of step stays. Returns the
-- new list (the steps themselves are not copied) and how many were left
-- out. Without the map's size nothing is guessed: only a point on top of
-- the one before it goes. Pure.
function Recorder.Simplify(steps, tolerance)
    tolerance = tonumber(tolerance) or Recorder.SIMPLIFY_YARDS
    local out, dropped = {}, 0
    local i, n = 1, #steps
    while i <= n do
        local s = steps[i]
        if not Recorder.IsWalkPoint(s) then
            out[#out + 1] = s
            i = i + 1
        else
            -- A run of walked points on the same map.
            local j = i
            while j < n and Recorder.IsWalkPoint(steps[j + 1]) and steps[j + 1].zoneMapId == s.zoneMapId do j = j + 1 end
            local map = s.zoneMapId
            local w, h = Recorder.MapSize(map)
            local list = {}
            local prev, nxt = steps[i - 1], steps[j + 1]
            local function onMap(t) return type(t) == "table" and t.zoneMapId == map and type(t.x) == "number" and type(t.y) == "number" end
            local function yards(t)
                if w and h then return { t.x / 100 * w, t.y / 100 * h } end
                return { t.x, t.y }
            end
            local lead = 0
            if onMap(prev) then list[#list + 1] = yards(prev); lead = 1 end
            for k = i, j do list[#list + 1] = yards(steps[k]) end
            if onMap(nxt) then list[#list + 1] = yards(nxt) end
            local keep
            if w and h then
                keep = Recorder.DouglasPeucker(list, tolerance)
            else
                -- Unknown size: keep everything but a repeat of the point before.
                keep = {}
                for k = 1, #list do
                    local p, q = list[k], list[k - 1]
                    keep[k] = k == 1 or k == #list or not (q and math.abs(p[1] - q[1]) < 0.01 and math.abs(p[2] - q[2]) < 0.01)
                end
            end
            for k = i, j do
                if keep[k - i + 1 + lead] then out[#out + 1] = steps[k] else dropped = dropped + 1 end
            end
            i = j + 1
        end
    end
    return out, dropped
end

function Recorder:BuildGuideTable()
    local st = Peek()
    if not st.meta or #st.steps == 0 then
        return nil, L["No recorded steps available."]
    end
    -- Redundant walked points are left out; the recording itself is kept as it was.
    local steps, dropped = Recorder.Simplify(st.steps)
    return {
        id = st.meta.id,
        title = st.meta.title,
        category = st.meta.category,
        faction = st.meta.faction,
        minLevel = st.meta.minLevel,
        maxLevel = st.meta.maxLevel,
        steps = steps,
    }, dropped
end

-- Turn the recording into a draft in the route editor (nothing is saved
-- until you press Save there).
function Recorder:OpenInEditor()
    local Editor = Engine.RouteEditor
    local guide, dropped = self:BuildGuideTable()
    if not guide then Say(L["No recorded steps to load."]); return false end
    if not Editor then return false end
    if Editor.work and Editor.dirty then
        Say(L["save or close the route you're editing first (/ag edit)."])
        return false
    end
    local work = Engine:CopyRouteData(guide)
    work.id = Editor:UniqueId("my_" .. tostring(guide.id))
    work.category = L["My Routes"]
    Editor.work, Editor.originalId, Editor.sel, Editor.dirty = work, nil, 1, true
    Editor:Open(false)
    if (dropped or 0) > 0 then Say(L["Tidied the walk: %d travel points on straight stretches were left out."]:format(dropped)) end
    return true
end

function Recorder:LoadIntoEngine()
    local guide = self:BuildGuideTable()
    if not guide then
        Say(L["No recorded steps to load."])
        return false
    end
    guide = Engine:CopyRouteData(guide)
    if Engine:GetGuide(guide.id) then
        guide.id = guide.id .. "_" .. tostring(math.random(10, 99))
    end

    local ok = Engine:RegisterGuide(guide)
    if ok then
        if AetherGuideDB then
            AetherGuideDB.recordedGuides = AetherGuideDB.recordedGuides or {}
            AetherGuideDB.recordedGuides[guide.id] = guide
        end
        Engine:SelectGuide(guide.id)
        Say(L["Loaded & saved recorded guide:"] .. " " .. guide.title)
        return true
    end
    return false
end

function Recorder:LoadSavedRecordings()
    if not AetherGuideDB or type(AetherGuideDB.recordedGuides) ~= "table" then
        return
    end
    for id, guide in pairs(AetherGuideDB.recordedGuides) do
        if type(guide) == "table" and type(guide.steps) == "table" and #guide.steps > 0 then
            guide.id = id
            Engine:RegisterGuide(guide)
        end
    end
end

function Recorder:IsRecording()
    return Peek().recording == true
end

function Recorder:Count() return #Peek().steps end

---------------------------------------------------------------------------
-- Quest objectives
---------------------------------------------------------------------------
-- New objective steps for one quest: objectives { text, type, finished }
-- and what's already recorded (objs, "quest:slot" keys). Returns a list of
-- { slot, objective, objectiveType, objectiveSlot }. Pure.
function Recorder.NewObjectives(questId, objectives, objs)
    local out, perType = {}, {}
    for i, o in ipairs(objectives or {}) do
        local kind = o.type
        if kind then perType[kind] = (perType[kind] or 0) + 1 end
        local key = questId .. ":" .. i
        if o.finished and not objs[key] then
            out[#out + 1] = { key = key, objective = Recorder.ObjectiveName(o.text),
                objectiveType = kind, objectiveSlot = kind and perType[kind] or nil }
        end
    end
    return out
end

local function QuestsInLog()
    local out = {}
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return out end
    local n = C_QuestLog.GetNumQuestLogEntries() or 0
    for i = 1, n do
        local info = C_QuestLog.GetInfo(i)
        if info and info.questID and not info.isHeader then out[#out + 1] = info.questID end
    end
    return out
end

function Recorder:ScanQuests()
    local st = State()
    if not st.recording then return end
    local perObjective = Engine:GetSetting("recordObjectives") ~= false
    for _, q in ipairs(QuestsInLog()) do
        if not st.done[q] then
            if perObjective and C_QuestLog.GetQuestObjectives then
                local objectives = C_QuestLog.GetQuestObjectives(q) or {}
                for _, o in ipairs(Recorder.NewObjectives(q, objectives, st.objs)) do
                    st.objs[o.key] = true
                    AppendStep("COMPLETE", q, o.objective, { objective = o.objective,
                        objectiveType = o.objectiveType, objectiveSlot = o.objectiveSlot })
                end
            end
            local ready = (C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(q))
                or (C_QuestLog.IsComplete and C_QuestLog.IsComplete(q))
            if ready then
                st.done[q] = true
                local any = false
                for k in pairs(st.objs) do if k:match("^(%d+):") == tostring(q) then any = true; break end end
                if not any then AppendStep("COMPLETE", q) end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Travel points, flights
---------------------------------------------------------------------------
-- Should a travel point go in? last/here: { map, x, y } (percent), yards:
-- the distance between them in yards or nil when unknown. Pure.
function Recorder.WantTravelPoint(last, here, yards)
    if not here or (here.map or 0) <= 0 then return false end
    if not last then return true end
    if last.map ~= here.map then return true end
    return yards ~= nil and yards >= Recorder.TRAVEL_YARDS
end

local function Yards(a, b)
    local G = Engine.Guidance
    if not (G and G.World and G.Yards) then return nil end
    local wa = G.World(a.map, a.x / 100, a.y / 100)
    local wb = G.World(b.map, b.x / 100, b.y / 100)
    return G.Yards(wa, wb)
end

function Recorder:Tick()
    if not Peek().recording then return end
    local st = State()
    if st.questsDirty then
        st.questsDirty = nil
        self:ScanQuests()
    end
    local onTaxi = UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player"))
    if onTaxi and not st.taxi then
        st.taxi = true
        AppendStep("FLY", 0, L["Take the flight"])
    elseif not onTaxi and st.taxi then
        st.taxi = nil
        local map, x, y = GetPlayerCoords()
        st.last = { map = map, x = x, y = y } -- landing: walk from here
    end
    if onTaxi or Engine:GetSetting("recordTravelPoints") ~= true then return end
    local map, x, y = GetPlayerCoords()
    local here = { map = map, x = x, y = y }
    local last = st.last
    local yards = last and last.map == map and Yards(last, here) or nil
    if Recorder.WantTravelPoint(last, here, yards) then
        local note = (last and last.map ~= map) and L["Into %s"]:format(ZoneName(map)) or L["Walk here"]
        AppendStep("TRAVEL", 0, note)
    end
end

Engine:RegisterNavigationTask("routeRecorder", 2, function() return Recorder.mem ~= nil or (type(AetherGuideCharDB) == "table"
    and type(AetherGuideCharDB.routeRecording) == "table" and AetherGuideCharDB.routeRecording.recording == true) end,
    function() Recorder:Tick() end)

local function OnEvent(event, arg1, arg2, arg3)
    if not Peek().recording then return end
    local st = State()
    if event == "QUEST_ACCEPTED" then
        -- Older clients pass the log index first and the quest id second.
        local q = (type(arg2) == "number" and arg2 > 0) and arg2 or arg1
        if type(q) == "number" then AppendStep("ACCEPT", q) end
    elseif event == "QUEST_TURNED_IN" and type(arg1) == "number" then
        st.done[arg1] = true
        AppendStep("TURNIN", arg1)
    elseif event == "QUEST_LOG_UPDATE" then
        st.questsDirty = true
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and arg1 == "player" and arg3 == Recorder.HEARTHSTONE then
        AppendStep("HEARTH", 0, L["Use your Hearthstone"])
    end
end

-- Listened to only while a recording is running (6.0 final #29): quest log
-- and spell events fire all the time and a recording needs them only then.
local RECORDER_EVENTS = { "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE", "UNIT_SPELLCAST_SUCCEEDED" }
function Recorder:Listen()
    if not Engine.OnGameEvent then return end
    local want = Peek().recording == true
    if want and not self.listening then
        self.listening = true
        for _, ev in ipairs(RECORDER_EVENTS) do
            Engine:OnGameEvent(ev, "Recorder", OnEvent, ev == "UNIT_SPELLCAST_SUCCEEDED" and "player" or nil)
        end
    elseif not want and self.listening then
        self.listening = false
        for _, ev in ipairs(RECORDER_EVENTS) do Engine:OffGameEvent(ev, "Recorder") end
    end
end
Engine:RegisterCallback("ENGINE_READY", function() Recorder:Listen() end)

---------------------------------------------------------------------------
-- /ag rec (UI.lua passes everything after "rec")
---------------------------------------------------------------------------
function Recorder:Command(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "on" or word == "off" then
        Engine:SetSetting("recordRoutes", word == "on")
        if word == "off" and self:IsRecording() then self:Stop() end
        return Say(word == "on" and L["route recording is on. /ag rec start begins a recording."] or L["route recording is off."])
    elseif word == "start" then return self:Start(arg)
    elseif word == "mark" then return self:AddManualMark(arg)
    elseif word == "stop" then return self:Stop()
    elseif word == "load" then return self:LoadIntoEngine()
    elseif word == "edit" then return self:OpenInEditor()
    elseif word == "clear" then
        self:Clear()
        return Say(L["the recording is deleted."])
    end
    local st = Peek()
    if st.recording then
        Say(L["recording: %d steps so far. /ag rec mark, stop, edit or clear."]:format(#st.steps))
    elseif #st.steps > 0 then
        Say(L["a stopped recording with %d steps. /ag rec edit opens it, /ag rec clear deletes it."]:format(#st.steps))
    else
        Say(L["record your own route: /ag rec start, mark, stop, edit, load, clear (on or off turns it on or off)."])
    end
end
