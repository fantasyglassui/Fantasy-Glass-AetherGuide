-- AetherGuide/Floors.lua
-- Up and down hints (4.0). The game has a map for each floor of a building
-- or cave that has floors, and knows which is higher. When you finish a step
-- on such a floor, the floor is saved for that spot (for all characters and
-- routes). Next time, standing close to the step on another floor, the step
-- says "The step is 1 floor up" (or down, or inside, or outside).
-- Nothing is known for a spot until someone has done a step there.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local FL = {}
Engine.Floors = FL

FL.AT_STEP = 40   -- yards: you're at the step when it changes
FL.NEAR = 120     -- yards: close enough for a floor hint

Engine:RegisterSetting({
    key = "floorHints", section = "travel", default = true,
    label = "Up and down hints",
    tooltip = "Near a step on another floor, say if it's above or below you, or inside. Learned when you finish steps on floors.",
})

local function BestMap()
    return C_Map and C_Map.GetBestMapForUnit and Engine.Plain(C_Map.GetBestMapForUnit("player")) or nil
end

local function Info(map)
    if not (map and C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, map)
    return ok and type(info) == "table" and info or nil
end

-- How high a floor is in its group: index, group, or nil.
function FL.Height(map)
    if not (map and C_Map and C_Map.GetMapGroupID and C_Map.GetMapGroupMembersInfo) then return nil end
    local ok, group = pcall(C_Map.GetMapGroupID, map)
    if not ok or not group then return nil end
    local ok2, members = pcall(C_Map.GetMapGroupMembersInfo, group)
    if not ok2 or type(members) ~= "table" then return nil end
    for _, m in ipairs(members) do
        if m.mapID == map then return m.relativeHeightIndex, group end
    end
end

-- Is child inside parent (a cave or building map within a zone)?
local function Inside(child, parent)
    local info = Info(child)
    local hops = 0
    while info and hops < 4 do
        if info.parentMapID == parent then return true end
        info = Info(info.parentMapID)
        hops = hops + 1
    end
    return false
end

-- Where a step's saved floor is, seen from map `mine`: "up" or "down" with
-- how many floors, "inside" (with the floor's name), "outside", or nil.
-- Pure given the map API.
function FL.Where(stepFloor, mine)
    if not stepFloor or not mine or stepFloor == mine then return nil end
    local h1, g1 = FL.Height(stepFloor)
    local h2, g2 = FL.Height(mine)
    if h1 and h2 and g1 == g2 and h1 ~= h2 then
        return h1 > h2 and "up" or "down", math.abs(h1 - h2)
    end
    if Inside(stepFloor, mine) then
        local info = Info(stepFloor)
        return "inside", info and info.name
    end
    if Inside(mine, stepFloor) then return "outside" end
end

-- The hint for a step's saved floor, seen from map `mine`. Pure given the map API.
function FL.Hint(stepFloor, mine)
    local kind, n = FL.Where(stepFloor, mine)
    if kind == "up" then return n == 1 and L["The step is one floor up."] or L["The step is %d floors up."]:format(n) end
    if kind == "down" then return n == 1 and L["The step is one floor down."] or L["The step is %d floors down."]:format(n) end
    if kind == "inside" then return n and L["The step is inside: %s."]:format(n) or L["The step is inside or underground."] end
    if kind == "outside" then return L["The step is outside. Head back out."] end
end

-- Where the active step is from here, when it's close and its floor is
-- known: kind and count as FL.Where, or nil. The arrow shows it (ArrowHints.lua).
function FL:StepWhere(step)
    if not step then return nil end
    local floor = self:Saved(step)
    if not floor then return nil end
    local yards = Engine:GetDistanceToStep(step)
    if not yards or yards > self.NEAR then return nil end
    return FL.Where(floor, BestMap())
end

-- Saved floors: spot key -> map.
-- Learned here first, then shared or shipped (IndoorData.lua).
function FL:Saved(step)
    local key = G.SpotKey(step)
    if not key then return nil end
    local ID = Engine.IndoorData
    return G:Learned("floors")[key] or (ID and ID:Known("floors", key)) or nil
end

-- A step just changed: if you were at the old one, save the floor you're on.
function FL:Learn(step)
    if not step then return end
    local yards = Engine:GetDistanceToStep(step)
    local map = BestMap()
    local key = G.SpotKey(step)
    if not key or not map or not yards or yards > self.AT_STEP then return end
    local stepMap = Engine:GetStepPoint(step)
    if map ~= stepMap or G:Learned("floors")[key] then G:Learned("floors")[key] = map end
end

local last
Engine:RegisterCallback("STEP_CHANGED", function(_, step)
    if last and last ~= step then FL:Learn(last) end
    last = step
end)

Engine:RegisterNoteLine("floorHints", function(step)
    if not Engine:GetSetting("floorHints") or not step then return nil end
    local floor = FL:Saved(step)
    if not floor then return nil end
    local yards = Engine:GetDistanceToStep(step)
    if not yards or yards > FL.NEAR then return nil end
    return FL.Hint(floor, BestMap())
end, 14)

---------------------------------------------------------------------------
-- 9.0 (9132): the floor changes on the way. Two steps on different floors
-- of one building or cave (or inside and outside of it) aren't joined by a
-- straight line on the map (RouteLines.lua): the line would cross walls and
-- floors. Instead a ledger says where each floor change is and how the data
-- knows the way: a stair, portal, lift or ramp the route's own text names,
-- the floor map's order (DungeonFloors), or nothing documented.
---------------------------------------------------------------------------
FL.WAY_WORDS = { "stairs", "staircase", "steps up", "steps down", "ramp", "ladder", "lift", "elevator", "portal",
    "teleport", "tunnel", "upstairs", "downstairs" }

-- The kind of floor change between two maps: "up" or "down" (with how many
-- floors), "inside", "outside", "floor" (two floors of one dungeon's floor
-- map), or nil when they're the same place or not one building. Pure given
-- the map API; floorRoutes = DungeonFloors routes to look in.
function FL.Change(a, b, floorRoutes)
    if not a or not b or a == b then return nil end
    local kind, n = FL.Where(b, a)
    if kind then return kind, n end
    for _, route in ipairs(type(floorRoutes) == "table" and floorRoutes or {}) do
        local ia, ib
        for i, f in ipairs(route.floors or {}) do
            if f.id == a then ia = i end
            if f.id == b then ib = i end
        end
        if ia and ib then return "floor", math.abs(ib - ia), route end
    end
    return nil
end

-- The sentence of a note that names a way between floors, or nil. Pure.
function FL.WaySentence(note)
    if type(note) ~= "string" or note == "" then return nil end
    for sentence in (note .. " "):gmatch("([^%.!?]+[%.!?]?)%s") do
        local low = " " .. sentence:lower() .. " "
        for _, w in ipairs(FL.WAY_WORDS) do
            if low:find("%f[%w]" .. w:gsub("(%W)", "%%%1") .. "%f[%W]") then return (sentence:gsub("^%s+", "")) end
        end
    end
    return nil
end

local function FloorName(map, floorRoutes)
    for _, route in ipairs(type(floorRoutes) == "table" and floorRoutes or {}) do
        for _, f in ipairs(route.floors or {}) do if f.id == map and f.name then return f.name end end
    end
    local info = Info(map)
    return info and Engine.Plain(info.name) or ("#" .. tostring(map))
end

-- Where a step is, for the ledger: its saved floor, else its own map.
function FL:StepMap(step)
    if type(step) ~= "table" then return nil end
    local ok, saved = pcall(self.Saved, self, step)
    return (ok and saved) or Engine:GetStepPoint(step)
end

-- The ledger: { { from, to, fromMap, toMap, fromName, toName, kind, n, how, text } }
-- for each floor change between consecutive points ({ idx, step, map }).
-- how: "named" (text: the sentence), "order" (the floor map's order) or "none". Pure.
function FL.Ledger(points, floorRoutes)
    local out = {}
    for i = 1, #points - 1 do
        local a, b = points[i], points[i + 1]
        local kind, n, route = FL.Change(a.map, b.map, floorRoutes)
        if kind then
            local e = { from = a.idx, to = b.idx, fromMap = a.map, toMap = b.map, kind = kind, n = n,
                fromName = FloorName(a.map, floorRoutes), toName = FloorName(b.map, floorRoutes) }
            local said = FL.WaySentence(b.step and b.step.note) or FL.WaySentence(a.step and a.step.note)
            if said then e.how, e.text = "named", said
            elseif route then e.how = "order"
            else e.how = "none" end
            out[#out + 1] = e
        end
    end
    return out
end

function FL.ChangeWords(kind, n)
    n = n or 1
    if kind == "up" then return n == 1 and L["one floor up"] or (L["%d floors up"]):format(n) end
    if kind == "down" then return n == 1 and L["one floor down"] or (L["%d floors down"]):format(n) end
    if kind == "inside" then return L["going inside"] end
    if kind == "outside" then return L["going outside"] end
    return L["another floor"]
end

function FL.LedgerLines(ledger)
    local out = {}
    for _, e in ipairs(ledger or {}) do
        local change = FL.ChangeWords(e.kind, e.n)
        local head = (L["Step %d to %d: %s to %s (%s)."]):format(e.from, e.to, e.fromName, e.toName, change)
        local how
        if e.how == "named" then how = (L["The route says: %s"]):format(e.text)
        elseif e.how == "order" then how = L["The floor map goes this way, but doesn't mark the stairs or portal: follow the floor map."]
        else how = L["No stairs, portal or lift is documented here: look for the way between floors."] end
        out[#out + 1] = head .. " " .. how
    end
    return out
end

-- The ledger for the next steps of the active guide.
function FL:LedgerNow(count)
    local guide = Engine:GetActiveGuide()
    local _, idx = Engine:GetActiveStep()
    if not (guide and idx) then return {} end
    local points = {}
    local ids = Engine.GetUpcomingSteps and Engine:GetUpcomingSteps(guide, idx, count or 8) or { idx }
    for _, i in ipairs(ids) do
        local s = guide.steps[i]
        local map = self:StepMap(s)
        if map then points[#points + 1] = { idx = i, step = s, map = map } end
    end
    local wt = Engine.Wayfinding and Engine.Wayfinding.WalkthroughFor and Engine.Wayfinding.WalkthroughFor(guide.steps[idx], guide)
    local routes = wt and Engine.DungeonFloors and Engine.DungeonFloors[tonumber(wt.instanceId) or 0] or nil
    return FL.Ledger(points, routes)
end
