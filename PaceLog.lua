-- AetherGuide/PaceLog.lua
-- How long the guides really take, to tune the time estimates. While a guide
-- is active, the time each step is current is added to its guide and zone
-- (the step's zoneMapId, the way the route estimates group steps):
--   AetherGuideDB.paceLog[guideId][zoneKey] =
--     { seconds, steps, levelFrom, levelTo, runs, afk, first, cat, kinds }
-- A step current for more than 15 minutes counts as time away and is left
-- out (afk counts them). No per-frame work: only step changes and logout.
-- 10.0 (10-108): each timed step is also kept on its own, the newest
-- PL.STEPS_MAX of them, for TimePlan's medians of similar steps:
--   AetherGuideDB.paceSteps = { { t = seconds, k = kind, a = action }, ... } (oldest first)
-- /ag report pace shows it as text to copy (StepReport.lua).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local Plain = Engine.Plain

local PL = {}
Engine.PaceLog = PL
PL.AFK_SECONDS = 15 * 60

PL.clock = function() return GetTime and GetTime() or os.clock() end

local function Level()
    local v = UnitLevel and Plain(UnitLevel("player"))
    return type(v) == "number" and v or nil
end
PL.Level = Level

-- 9.0 (9156): what kind of time a step is. travel, preparation (buying,
-- training, gearing up) or objective (quests, kills, gathering); any other
-- step is "other", and a step left current past AFK_SECONDS is "away". Pure.
PL.CATEGORY = {
    TRAVEL = "travel", FLY = "travel", HEARTH = "travel", INSTANCE = "travel",
    BUY = "prep", TRAIN = "prep", TRAIN_RANK = "prep", EQUIP = "prep", LEARN_PROFESSION = "prep", LEARN_RECIPE = "prep",
    ENCHANT = "prep", CRAFT = "prep", ATTUNE = "prep",
    ACCEPT = "objective", COMPLETE = "objective", TURNIN = "objective", HANDIN = "objective", GRIND = "objective",
    BOSS = "objective", GATHER = "objective", GATHER_LOOP = "objective", ACQUIRE = "objective", REPUTATION = "objective",
    SKILL_TARGET = "objective",
}
PL.CATEGORIES = { "travel", "prep", "objective", "other", "away" }
function PL.Category(step)
    return PL.CATEGORY[type(step) == "table" and tostring(step.action or "") or ""] or "other"
end

-- This session's seconds by category (Pace.lua saves them with the session).
PL.session = {}

-- 10-108: the last steps one by one (seconds, kind, the step's action).
PL.STEPS_MAX = 2000
PL.ACTION_MAX = 24

-- The list, made when missing; an older or damaged one is put right
-- quietly (entries that aren't a step's time go, the oldest past the cap go).
function PL.Steps()
    if not AetherGuideDB then return {} end
    local list = AetherGuideDB.paceSteps
    if type(list) ~= "table" then
        list = {}
        AetherGuideDB.paceSteps = list
    elseif not PL.stepsChecked then
        local clean = {}
        for _, e in ipairs(list) do
            if type(e) == "table" and tonumber(e.t) and e.t >= 0 and type(e.k) == "string" then
                clean[#clean + 1] = { t = math.floor(e.t + 0.5), k = e.k, a = type(e.a) == "string" and e.a:sub(1, PL.ACTION_MAX) or nil }
            end
        end
        local extra = #clean - PL.STEPS_MAX
        if extra > 0 then for _ = 1, extra do table.remove(clean, 1) end end
        list = clean
        AetherGuideDB.paceSteps = list
    end
    PL.stepsChecked = true
    return list
end

function PL.AddStep(seconds, kind, action)
    if not AetherGuideDB then return end
    local list = PL.Steps()
    list[#list + 1] = { t = math.floor((tonumber(seconds) or 0) + 0.5), k = tostring(kind or "other"),
        a = type(action) == "string" and action ~= "" and action:sub(1, PL.ACTION_MAX) or nil }
    while #list > PL.STEPS_MAX do table.remove(list, 1) end
end

function PL.ZoneKey(step)
    local id = step and tonumber(step.zoneMapId)
    if id then return tostring(id) end
    return "none"
end

function PL.Log()
    if not AetherGuideDB then return {} end
    if type(AetherGuideDB.paceLog) ~= "table" then AetherGuideDB.paceLog = {} end
    return AetherGuideDB.paceLog
end

local function Entry(guideId, key)
    local log = PL.Log()
    log[guideId] = log[guideId] or {}
    local e = log[guideId][key]
    if not e then
        AetherGuideDB.paceLogOrder = (tonumber(AetherGuideDB.paceLogOrder) or 0) + 1
        e = { seconds = 0, steps = 0, runs = 0, afk = 0, first = AetherGuideDB.paceLogOrder }
        log[guideId][key] = e
    end
    return e
end

-- Close the step in progress: its time goes to its guide and zone.
function PL:Close()
    local cur = self.current
    self.current = nil
    if not (cur and AetherGuideDB) then return nil end
    local elapsed = self.clock() - cur.started
    if elapsed < 0 then elapsed = 0 end
    local e = Entry(cur.guide, cur.key)
    local cat = elapsed > self.AFK_SECONDS and "away" or (cur.cat or "other")
    local secs = math.floor(elapsed + 0.5)
    if elapsed > self.AFK_SECONDS then
        e.afk = (e.afk or 0) + 1
    else
        e.seconds = (e.seconds or 0) + secs
        e.steps = (e.steps or 0) + 1
        -- 9.0: steps of each kind, so TimePlan.lua can time a step by its kind.
        if type(e.kinds) ~= "table" then e.kinds = {} end
        e.kinds[cat] = (tonumber(e.kinds[cat]) or 0) + 1
        PL.AddStep(secs, cat, cur.action)
    end
    if type(e.cat) ~= "table" then e.cat = {} end
    e.cat[cat] = (tonumber(e.cat[cat]) or 0) + secs
    self.session[cat] = (self.session[cat] or 0) + secs
    local lvl = Level()
    for _, l in ipairs({ cur.level, lvl }) do
        if l then
            if not e.levelFrom or l < e.levelFrom then e.levelFrom = l end
            if not e.levelTo or l > e.levelTo then e.levelTo = l end
        end
    end
    return e
end

-- A step became current (STEP_CHANGED).
function PL:Begin(guide, step, idx)
    local cur = self.current
    if cur and guide and cur.guide == guide.id and cur.idx == idx then return end
    self:Close()
    if not (guide and guide.id and step and AetherGuideDB) then return end
    local key = self.ZoneKey(step)
    local where = guide.id .. "|" .. key
    -- A new run when the guide and zone differ from the last step's.
    local cdb = AetherGuideCharDB
    local last = cdb and cdb.paceLogLast or self.last
    if last ~= where then
        local e = Entry(guide.id, key)
        e.runs = (e.runs or 0) + 1
    end
    self.last = where
    if cdb then cdb.paceLogLast = where end
    self.current = { guide = guide.id, key = key, idx = idx, started = self.clock(), level = Level(), cat = self.Category(step),
        action = type(step.action) == "string" and step.action or nil }
end

function PL:Clear()
    self.current = nil
    self.last = nil
    if AetherGuideDB then AetherGuideDB.paceLog = nil; AetherGuideDB.paceLogOrder = nil; AetherGuideDB.paceSteps = nil end
    if AetherGuideCharDB then AetherGuideCharDB.paceLogLast = nil end
end

local function MapName(key)
    local id = tonumber(key)
    local info = id and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
    local name = info and Plain(info.name)
    return type(name) == "string" and name or nil
end

local function Clock(s)
    s = math.floor((s or 0) + 0.5)
    local h, m, sec = math.floor(s / 3600), math.floor(s / 60) % 60, s % 60
    if h > 0 then return ("%dh%02dm"):format(h, m) end
    return ("%dm%02ds"):format(m, sec)
end
PL.Clock = Clock

-- The log as text, one line per guide and zone, in the order first played.
function PL:CopyText()
    local rows = {}
    for guideId, zones in pairs(self.Log()) do
        if type(zones) == "table" then
            for key, e in pairs(zones) do
                if type(e) == "table" then rows[#rows + 1] = { guide = guideId, key = key, e = e } end
            end
        end
    end
    table.sort(rows, function(a, b)
        local fa, fb = a.e.first or 0, b.e.first or 0
        if fa ~= fb then return fa < fb end
        if a.guide ~= b.guide then return a.guide < b.guide end
        return a.key < b.key
    end)
    local lines = { ("AetherGuide pace log (%d), v%s; steps away over %dm left out"):format(#rows,
        tostring(Engine.PRODUCT_VERSION or "?"), math.floor(self.AFK_SECONDS / 60)) }
    for _, r in ipairs(rows) do
        local e = r.e
        local zone = "map " .. r.key
        local name = MapName(r.key)
        if name then zone = zone .. " " .. name end
        local per = (e.steps or 0) > 0 and math.floor((e.seconds or 0) / e.steps + 0.5) or 0
        lines[#lines + 1] = ("%s | %s | %s over %d steps (%ds/step) | L%s-%s | runs %d | away %d"):format(
            r.guide, zone, Clock(e.seconds), e.steps or 0, per,
            tostring(e.levelFrom or "?"), tostring(e.levelTo or "?"), e.runs or 0, e.afk or 0)
    end
    return table.concat(lines, "\n")
end

Engine:RegisterCallback("STEP_CHANGED", function(guide, step, idx) PL:Begin(guide, step, idx) end)
Engine:RegisterCallback("GUIDE_COMPLETED", function() PL:Close() end)

if CreateFrame then
    local events = AetherGuide:EventFrame("PaceLog")
    AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
    AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
    events:SetScript("OnEvent", Engine:Guard("paceLog", function(_, event)
        if event == "PLAYER_LOGOUT" then
            PL:Close()
        elseif not PL.current then
            local step, idx, guide = Engine:GetActiveStep()
            if step and guide then PL:Begin(guide, step, idx) end
        end
    end))
end
