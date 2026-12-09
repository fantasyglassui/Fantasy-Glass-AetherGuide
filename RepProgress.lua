-- AetherGuide/RepProgress.lua
-- Reputation progress bar (roadmap, 4.0; Mounts and pets and Battlegrounds
-- packs). A step with repGoal = { factionId = 72, standing = 8 } (standing
-- 1-8, 8 = Exalted) gets a line under its note with your standing from the
-- game, a bar for the way through it, and how much is left to the goal:
-- "Stormwind: Honored 3400/12000 [####------], 24600 to Exalted".
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RP = {}
Engine.RepProgress = RP

RP.NAMES = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
-- Points in each standing (the game's reputation ladder).
RP.WIDTH = { 36000, 3000, 3000, 3000, 6000, 12000, 21000, 1000 }

local function Plain(v) return Engine.Plain and Engine.Plain(v) or v end

-- { name, standing, current, maximum } from the game, or nil.
function RP.Read(factionId)
    local name, standing, lo, hi, value
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local ok, d = pcall(C_Reputation.GetFactionDataByID, factionId)
        if ok and type(d) == "table" then
            name, standing, lo, hi, value = Plain(d.name), Plain(d.reaction), Plain(d.currentReactionThreshold), Plain(d.nextReactionThreshold), Plain(d.currentStanding)
        end
    end
    if not standing and GetFactionInfoByID then
        local ok, n, _, s, a, b, c = pcall(GetFactionInfoByID, factionId)
        if ok and n then name, standing, lo, hi, value = Plain(n), Plain(s), Plain(a), Plain(b), Plain(c) end
    end
    if type(standing) ~= "number" or not RP.NAMES[standing] then return nil end
    local cur, max
    if type(value) == "number" and type(lo) == "number" and type(hi) == "number" then
        cur, max = math.max(0, value - lo), math.max(0, hi - lo)
    end
    return { name = name, standing = standing, current = cur, maximum = max }
end

-- Points left to reach `goal` (a standing). Pure on r.
function RP.Left(r, goal)
    if not r or r.standing >= goal then return 0 end
    if not (r.current and r.maximum) then return nil end
    local left = r.maximum - r.current
    for s = r.standing + 1, goal - 1 do left = left + RP.WIDTH[s] end
    return left
end

-- "[####------]". Pure.
function RP.Bar(cur, max, width)
    width = width or 10
    if not (cur and max and max > 0) then return nil end
    local n = math.max(0, math.min(width, math.floor(cur / max * width + 0.5)))
    return "[" .. ("#"):rep(n) .. ("-"):rep(width - n) .. "]"
end

function RP.Line(goal, r)
    if type(goal) ~= "table" or type(goal.factionId) ~= "number" then return nil end
    local target = tonumber(goal.standing) or 8
    if not r then return nil end
    local name = r.name or goal.name or ("#" .. goal.factionId)
    if r.standing >= target then return (L["%s: %s, done"]):format(name, L[RP.NAMES[r.standing]]) end
    local line = (L["%s: %s"]):format(name, L[RP.NAMES[r.standing]])
    if r.current and r.maximum then line = line .. (" %d/%d %s"):format(r.current, r.maximum, RP.Bar(r.current, r.maximum) or "") end
    local left = RP.Left(r, target)
    if left then line = line .. ", " .. (L["%d to %s"]):format(left, L[RP.NAMES[target]]) end
    return line
end

Engine:RegisterNoteLine("repGoal", function(step)
    local goal = step and step.repGoal
    if type(goal) ~= "table" then return nil end
    return RP.Line(goal, RP.Read(goal.factionId))
end, 55)
