-- AetherGuide/TravelSummary.lua
-- Travel summary (4.5): how this session's time splits between getting
-- around and questing. Every second is counted as:
--   * flying: on a flight path;
--   * on the move: moving and out of combat (running, riding, boats);
--   * questing: everything else (fighting, talking, looting, standing at
--     a quest giver).
-- Time away (AFK) and while dead isn't counted. The split is added to the
-- session line (/ag session, and when you log out).
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local TS = {}
Engine.TravelSummary = TS

TS.MOVE_YARDS = 1.5   -- yards a second: slower than this is standing still
TS.MAX_DT = 3         -- seconds one tick may add (no catch-up after a long frame)

Engine:RegisterSetting({
    key = "travelSummary", section = "travel", default = true,
    label = "Travel time in the session line",
    tooltip = "Add how long you spent travelling (and flying) against questing to the session line (/ag session, and when you log out).",
})

TS.totals = { flying = 0, moving = 0, questing = 0 }

-- Which kind of second is this? Pure on a snapshot.
-- s: { away, dead, taxi, combat, yards (moved since last tick), dt }
function TS.Classify(s)
    if s.away or s.dead then return nil end
    if s.taxi then return "flying" end
    if not s.combat and s.yards and s.dt > 0 and s.yards / s.dt >= TS.MOVE_YARDS then return "moving" end
    return "questing"
end

function TS.Add(totals, kind, dt)
    if kind and dt and dt > 0 then totals[kind] = totals[kind] + math.min(dt, TS.MAX_DT) end
end

local last = {}
function TS:Tick()
    local now = GetTime and GetTime() or 0
    local cont, x, y = Engine:GetPlayerWorldPos()
    local yards
    if last.cont ~= nil and cont == last.cont and x and last.x then
        yards = math.sqrt((x - last.x) ^ 2 + (y - last.y) ^ 2)
    end
    local dt = last.at and (now - last.at) or 0
    last.at, last.cont, last.x, last.y = now, cont, x, y
    local P = Engine.Plain
    TS.Add(self.totals, TS.Classify({
        away = Engine.Away and Engine.Away:IsAway(),
        dead = UnitIsDeadOrGhost and P(UnitIsDeadOrGhost("player")),
        taxi = UnitOnTaxi and P(UnitOnTaxi("player")),
        combat = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and P(UnitAffectingCombat("player"))),
        yards = yards, dt = dt,
    }), dt)
end

local function Format(s)
    if Engine.Pace and Engine.Pace.FormatTime then return Engine.Pace.FormatTime(s) end
    return ("%dm"):format(math.floor(s / 60 + 0.5))
end

-- "35m travelling (10m flying), 1h 5m questing", or nil before a minute is counted. Pure on totals.
function TS.Part(t)
    local travel = t.flying + t.moving
    if travel + t.questing < 60 then return nil end
    local part = (L["%s travelling"]):format(Format(travel))
    if t.flying >= 60 then part = part .. " " .. (L["(%s flying)"]):format(Format(t.flying)) end
    return part .. ", " .. (L["%s questing"]):format(Format(t.questing))
end

function TS:Line()
    if Engine:GetSetting("travelSummary") == false then return nil end
    return TS.Part(self.totals)
end

Engine:RegisterNavigationTask("travelSummary", 1, function() return Engine:GetSetting("travelSummary") ~= false end,
    function() TS:Tick() end)
