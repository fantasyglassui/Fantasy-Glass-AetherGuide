-- AetherGuide/SmartDetours.lua
-- Smart detours (6.0 #6003): things near you worth a short detour on the
-- way to your step, and how long each would add. "Busy area detours"
-- (Detours.lua, /ag detour) is about leaving a crowded place; this is about
-- picking things up on the way:
--   * later steps of your route that are close to the way now (a quest to
--     take, an item that starts one, a turn-in);
--   * world secrets a pack knows about (MapSecrets.lua);
--   * areas of the zone you haven't explored yet (Places.lua);
--   * rare monsters at your level (Rares.lua, the reference NPC data).
-- The time a detour adds is the way there and on to your step, minus the
-- way straight to the step, at your speed, plus a little time at the spot.
-- A line under the step names the best one when it adds under a minute;
-- /ag nearby lists them all and /ag nearby <n> points the arrow there.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SD = {}
E.SmartDetours = SD

SD.LOOK = 40           -- route steps ahead looked at
SD.MAX_ADD = 180       -- seconds: longer isn't a short detour
SD.LINE_ADD = 60       -- seconds: the line under the step only names these
SD.AT_STEP = 30        -- yards: closer to the step than this is the step itself
SD.SHOW = 8
SD.STAY = { ACCEPT = 15, TURNIN = 15, COMPLETE = 90, ACQUIRE = 60, BUY = 30,
    secret = 30, explore = 0, rare = 60 }
local SKIP = { TRAVEL = true, FLY = true, HEARTH = true, BOAT = true, GRIND = true, TRAIN = true, NOTE = true,
    DONE = true, BOSS = true, SKILL_TARGET = true, CRAFT = true }

E:RegisterSetting({ key = "smartDetours", section = "travel", default = true,
    label = L["Short detours on the way"],
    tooltip = L["A line under the step names something close to the way that's worth a short detour, and the time it adds. /ag nearby lists them all."],
    onChange = function() SD.line = nil; if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end end })

---------------------------------------------------------------------------
-- Pure: what each detour adds
---------------------------------------------------------------------------
local function Dist(a, b)
    if not (a and b) or a.cont ~= b.cont then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

-- Seconds a detour to c adds on the way from me to goal (or there and back
-- when there's no goal), or nil when it's out of reach.
function SD.Added(me, c, goal, speed, stay)
    local there = Dist(me, c)
    if not there then return nil end
    speed = speed or 7
    local extra
    local on, direct = Dist(c, goal), Dist(me, goal)
    if on and direct then extra = there + on - direct else extra = there * 2 end
    return math.max(0, extra) / speed + (stay or 0), there
end

-- cands = { { kind, name, world, stay, ... } } -> those adding at most
-- maxAdd seconds, quickest first, each with .added and .yards. Pure.
function SD.Rank(cands, me, goal, speed, maxAdd)
    local out = {}
    for _, c in ipairs(cands or {}) do
        local nearGoal = goal and Dist(c.world, goal)
        if not (nearGoal and nearGoal < SD.AT_STEP) then
            local added, yards = SD.Added(me, c.world, goal, speed, c.stay)
            if added and added <= (maxAdd or SD.MAX_ADD) then
                c.added, c.yards = added, yards
                out[#out + 1] = c
            end
        end
    end
    table.sort(out, function(a, b)
        if math.abs(a.added - b.added) > 0.5 then return a.added < b.added end
        return (a.yards or 0) < (b.yards or 0)
    end)
    return out
end

---------------------------------------------------------------------------
-- What's around, from the data the add-on has
---------------------------------------------------------------------------
local function Describe(step)
    if E.Journey and E.Journey.Describe then return E.Journey.Describe(step) end
    return step.note or step.action or "?"
end

local function World(map, x, y) -- x, y 0-1
    local T = E.Travel
    return T and T.ToWorld and T.ToWorld(map, x, y) or nil
end

-- Later steps of the route near you.
function SD:Steps(guide, idx)
    local out = {}
    for _, i in ipairs(E:GetUpcomingSteps(guide, idx + 2, SD.LOOK, SD.LOOK * 4)) do
        local s = guide.steps[i]
        if not SKIP[s.action] then
            local map, x, y = E:GetStepPoint(s)
            local w = map and World(map, x, y)
            if w then
                local what = Describe(s)
                if s.item then what = (L["%s (an item starts it)"]):format(what) end
                out[#out + 1] = { kind = "step", idx = i, name = (L["Step %d: %s"]):format(i, what), world = w,
                    map = map, x = x, y = y, stay = SD.STAY[s.action] or 30 }
            end
        end
    end
    return out
end

local function PlayerMap()
    local R = E.ReferenceWorld
    if R and R.PlayerPoint then return (R:PlayerPoint()) end
end

function SD:Secrets(map)
    local MS = E.MapSecrets
    local out = {}
    if not (MS and map) or E:GetSetting("mapSecrets") == false then return out end
    if MS.EnsureData then pcall(MS.EnsureData, MS) end
    for _, s in ipairs(MS:For(map)) do
        local w = World(map, s.x / 100, s.y / 100)
        if w then
            out[#out + 1] = { kind = "secret", name = (L["Secret: %s"]):format(s.name), world = w, map = map,
                x = s.x / 100, y = s.y / 100, stay = SD.STAY.secret }
        end
    end
    return out
end

function SD:Unexplored(map)
    local P = E.Places
    local out = {}
    if not (P and map and P.Unexplored) then return out end
    if P.EnsureData then pcall(P.EnsureData, P) end
    local ok, list = pcall(P.Unexplored, P, map)
    for _, a in ipairs(ok and list or {}) do
        local w = World(map, a.x / 100, a.y / 100)
        if w and a.name then
            out[#out + 1] = { kind = "explore", name = (L["Explore %s"]):format(a.name), world = w, map = map,
                x = a.x / 100, y = a.y / 100, stay = SD.STAY.explore }
        end
    end
    return out
end

function SD:Rares()
    local RA = E.Rares
    local out = {}
    if not (RA and RA.Current) then return out end
    local ok, list = pcall(RA.Current, RA)
    for _, r in ipairs(ok and list or {}) do
        local w = World(r.mapId, r.x / 100, r.y / 100)
        if w then
            out[#out + 1] = { kind = "rare", name = (L["Rare: %s"]):format(r.name), world = w, map = r.mapId,
                x = r.x / 100, y = r.y / 100, stay = SD.STAY.rare }
        end
    end
    return out
end

-- Every detour worth naming now. deep: also the slower sources (rares,
-- unexplored areas) for /ag nearby.
function SD:Find(deep)
    local step, idx, guide = E:GetActiveStep()
    local T = E.Travel
    local me = T and T.PlayerWorld and T:PlayerWorld()
    if not me then return {} end
    local goal
    if step then
        local c, x, y = E:GetStepWorldPos(step)
        if x then goal = { cont = c, x = x, y = y } end
    end
    local cands = {}
    local function Add(list) for _, c in ipairs(list) do cands[#cands + 1] = c end end
    if guide and idx then Add(self:Steps(guide, idx)) end
    local map = PlayerMap()
    Add(self:Secrets(map))
    if deep then
        Add(self:Unexplored(map))
        Add(self:Rares())
    end
    local speed = T.Speed and T:Speed() or 7
    return SD.Rank(cands, me, goal, speed, SD.MAX_ADD)
end

local function FormatTime(s)
    if s < 60 then return (L["%d s"]):format(math.max(5, math.floor(s / 5 + 0.5) * 5)) end
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return ("%dm"):format(math.floor(s / 60 + 0.5))
end
SD.FormatTime = FormatTime

---------------------------------------------------------------------------
-- The line under the step
---------------------------------------------------------------------------
function SD:Tick()
    local line
    local busy = (UnitOnTaxi and E.Plain(UnitOnTaxi("player"))) or (UnitAffectingCombat and E.Plain(UnitAffectingCombat("player")))
    if E:GetSetting("smartDetours") ~= false and not busy then
        local ok, list = pcall(self.Find, self, false)
        local best = ok and list and list[1]
        if best and best.added <= SD.LINE_ADD then
            line = (L["Worth a detour: %s, adds about %s (/ag nearby)."]):format(best.name, FormatTime(best.added))
        end
    end
    if line ~= self.line then
        self.line = line
        if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    end
end

E:RegisterNoteLine("smartDetours", function()
    if E:GetSetting("smartDetours") == false then return nil end
    return SD.line
end, 47)

E:RegisterNavigationTask("smartDetours", 5, function() return E:GetSetting("smartDetours") ~= false end,
    function() SD:Tick() end)
E:RegisterCallback("ROUTE_CACHES_STALE", function() SD.line = nil end)

---------------------------------------------------------------------------
-- /ag nearby
---------------------------------------------------------------------------
SD.last = {}

E:RegisterSlash("nearby", function(rest)
    local n = tonumber(tostring(rest or ""):match("(%d+)"))
    if n then
        local c = SD.last[n]
        local MP = E.MyPins
        if not c then return E:Print(L["No detour with that number: /ag nearby lists them."]) end
        if MP and MP:PointAt(c.map, c.x, c.y, c.name) then
            return E:Print((L["The arrow points at: %s. It goes back to your step when you get there."]):format(c.name))
        end
        return E:Print(L["The arrow can't point there from here."])
    end
    local list = SD:Find(true)
    SD.last = {}
    if #list == 0 then return E:Print(L["Nothing near you is worth a short detour right now."]) end
    E:Print(L["Worth a short detour (the time each adds on the way to your step):"])
    for i, c in ipairs(list) do
        if i > SD.SHOW then break end
        SD.last[i] = c
        AetherGuide.Out(("  %d. %s - %s"):format(i, c.name, (L["%d yards away, adds about %s"]):format(math.floor(c.yards + 0.5), FormatTime(c.added))))
    end
    AetherGuide.Out("  " .. L["/ag nearby <number> points the arrow there."])
end, L["things near you worth a short detour, and the time each adds (/ag nearby 2 points the arrow)"])
