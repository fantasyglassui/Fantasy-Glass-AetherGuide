-- AetherGuide/WalkOrFly.lua
-- Walk vs fly advice (4.5): standing at a flight master, a line under the
-- step says when running (or riding) to the step is quicker than taking a
-- flight path, with both times. Smart travel (Travel.lua) already leaves the
-- flight out of its plan when running wins; this says it out loud at the
-- moment you'd decide. Times are estimates: flight times come from the
-- transport data when the arrow follows the terrain, otherwise from the
-- straight line between the two flight masters.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local WF = {}
Engine.WalkOrFly = WF

WF.AT_MASTER = 60    -- yards: you're at a flight master
WF.MIN_YARDS = 400   -- the step must be at least this far for the advice to matter
WF.MIN_GAIN = 20     -- seconds running must win by

Engine:RegisterSetting({
    key = "walkOrFly", section = "travel", default = true,
    label = "Walk or fly advice",
    tooltip = "At a flight master, say when running to the step is quicker than flying, with both times.",
})

local function Dist(a, b)
    if not (a and b) or a.cont ~= b.cont then return nil end
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- Seconds for the quickest way to the goal that takes one flight, or nil.
-- Pure: start, goal { cont, x, y }; ctx as for Travel:Plan (taxi, flightEdges, speed).
function WF.FlyCost(start, goal, ctx)
    local C = Engine.Travel.constants
    local speed = (ctx.speed and ctx.speed > 0) and ctx.speed or C.RUN_SPEED
    local best
    for _, a in ipairs(ctx.taxi or {}) do
        local toA = Dist(start, a)
        if toA then
            for _, b in ipairs(ctx.taxi) do
                local fromB = b ~= a and Dist(b, goal)
                if fromB then
                    local fly
                    if ctx.flightEdges then
                        local e = a.id and ctx.flightEdges[a.id] and ctx.flightEdges[a.id][b.id]
                        fly = e and e.seconds
                    else
                        local d = Dist(a, b)
                        fly = d and (d * C.FLY_DETOUR / C.FLY_SPEED + C.FLY_OVERHEAD)
                    end
                    if fly then
                        local cost = toA / speed + fly + fromB / speed
                        if not best or cost < best then best = cost end
                    end
                end
            end
        end
    end
    return best
end

-- At a known flight master? Pure.
function WF.AtMaster(me, taxi)
    for _, n in ipairs(taxi or {}) do
        local d = Dist(me, n)
        if d and d <= WF.AT_MASTER then return n end
    end
    return nil
end

-- The advice: { walk = seconds, fly = seconds } when running wins, else nil. Pure.
function WF.Advice(me, goal, ctx)
    if not WF.AtMaster(me, ctx.taxi) then return nil end
    local d = Dist(me, goal)
    if not d or d < WF.MIN_YARDS then return nil end
    local speed = (ctx.speed and ctx.speed > 0) and ctx.speed or Engine.Travel.constants.RUN_SPEED
    local walk = d / speed
    local fly = WF.FlyCost(me, goal, ctx)
    if not fly or walk + WF.MIN_GAIN > fly then return nil end
    return { walk = walk, fly = fly }
end

local function Duration(s)
    if Engine.Guidance and Engine.Guidance.Duration then return Engine.Guidance.Duration(s) end
    return ("%d min"):format(math.floor(s / 60 + 0.5))
end

local cache = { at = -100 }
function WF:Line(step)
    if not (step and Engine:GetSetting("walkOrFly")) then return nil end
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then return nil end
    local T = Engine.Travel
    if not T then return nil end
    local now = GetTime and GetTime() or 0
    if cache.step == step and now - cache.at < 2 then return cache.line end
    local line
    local me = T:PlayerWorld()
    local cont, x, y = Engine:GetStepWorldPos(step)
    if me and cont then
        local ok, ctx = pcall(T.Context, T)
        local a = ok and ctx and WF.Advice(me, { cont = cont, x = x, y = y }, ctx)
        if a then
            line = AetherGuide:ThemeText("|cff7fd1ff") .. (L["Running there is quicker than flying: about %s on foot against %s by flight path."]):format(Duration(a.walk), Duration(a.fly)) .. "|r"
        end
    end
    cache.step, cache.at, cache.line = step, now, line
    return line
end

Engine:RegisterNoteLine("walkOrFly", function(step) return WF:Line(step) end, 16)
