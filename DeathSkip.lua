-- AetherGuide/DeathSkip.lua
-- Death skip (4.5). Off by default. With it on, and only when this isn't a
-- hardcore character or a hardcore route, a line under the step says when
-- dying here and taking the spirit healer would get you to the step clearly
-- sooner than travelling.
--
-- Where you come back is learned, not guessed: each time you die and release,
-- the spot you died at and the graveyard you appeared at are saved (for all
-- characters). The advice only uses a death you had close to where you stand,
-- so it knows which graveyard you'd come back at. It's only offered while
-- the spirit healer gives no resurrection sickness (level 10 and under);
-- your gear still loses durability, and the line says so.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local DS = {}
Engine.DeathSkip = DS

DS.NEAR = 200        -- yards: a past death this close counts as "here"
DS.OVERHEAD = 60     -- seconds to die, release and talk to the spirit healer
DS.MIN_GAIN = 120    -- seconds it must save
DS.KEEP = 200        -- deaths remembered

Engine:RegisterSetting({
    key = "deathSkip", section = "travel", default = false,
    label = "Death skip advice",
    tooltip = "Not for hardcore. When dying and taking the spirit healer gets you to the step clearly sooner, say so. Uses graveyards you've come back at before, and only at levels with no resurrection sickness.",
})

local function Dist(a, b)
    if not (a and b) or a.cont ~= b.cont then return nil end
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function Faction() return UnitFactionGroup and Engine.Plain(UnitFactionGroup("player")) or "?" end

local function Log()
    if not AetherGuideDB then return {} end
    if type(AetherGuideDB.deathSkips) ~= "table" then AetherGuideDB.deathSkips = {} end
    return AetherGuideDB.deathSkips
end
DS.Log = Log

-- Save a death and the graveyard it sent you to. Nearby repeats replace older ones.
function DS.Record(list, died, grave, faction)
    if not (died and grave) or died.cont ~= grave.cont then return end
    for i = #list, 1, -1 do
        local e = list[i]
        local d = Dist(e.died, died)
        if e.faction == faction and d and d < 30 then table.remove(list, i) end
    end
    list[#list + 1] = { died = died, grave = grave, faction = faction }
    while #list > DS.KEEP do table.remove(list, 1) end
end

-- Where you'd come back if you died here: the graveyard of the closest past death. Pure.
function DS.GraveFor(list, me, faction)
    local best, bestD
    for _, e in ipairs(list) do
        local d = e.faction == faction and Dist(e.died, me)
        if d and d <= DS.NEAR and (not bestD or d < bestD) then best, bestD = e.grave, d end
    end
    return best
end

-- { skip, go, grave yards to step } when dying is clearly quicker, else nil. Pure.
function DS.Advice(me, goal, grave, goCost, speed)
    if not (me and goal and grave and goCost) then return nil end
    local after = Dist(grave, goal)
    if not after then return nil end
    local skip = DS.OVERHEAD + after / speed
    if skip + DS.MIN_GAIN > goCost then return nil end
    return { skip = skip, go = goCost, yards = after }
end

-- Hardcore in any form: the route's profile or the game's rules.
function DS.Hardcore()
    if Engine.IsHardcoreProfile and Engine:IsHardcoreProfile() then return true end
    if C_GameRules and C_GameRules.IsHardcoreActive then
        local ok, on = pcall(C_GameRules.IsHardcoreActive)
        if ok and Engine.Plain(on) == true then return true end
    end
    return false
end

local function Duration(s)
    if Engine.Guidance and Engine.Guidance.Duration then return Engine.Guidance.Duration(s) end
    return ("%d min"):format(math.floor(s / 60 + 0.5))
end

local cache = { at = -100 }
function DS:Line(step)
    if not (step and Engine:GetSetting("deathSkip")) or DS.Hardcore() then return nil end
    if UnitIsDeadOrGhost and Engine.Plain(UnitIsDeadOrGhost("player")) then return nil end
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then return nil end
    local level = UnitLevel and Engine.Plain(UnitLevel("player")) or 1
    if not (Engine.Death and Engine.Death.SicknessSeconds(level) == 0) then return nil end
    local T = Engine.Travel
    if not T then return nil end
    local now = GetTime and GetTime() or 0
    if cache.step == step and now - cache.at < 2 then return cache.line end
    local line
    local me = T:PlayerWorld()
    local cont, x, y = Engine:GetStepWorldPos(step)
    local grave = me and DS.GraveFor(Log(), me, Faction())
    if grave and cont then
        local goal = { cont = cont, x = x, y = y }
        local speed = T:Speed()
        local ok, ctx = pcall(T.Context, T)
        local plan = ok and ctx and T:Plan(me, goal, ctx)
        local d = Dist(me, goal)
        local goCost = plan and plan.cost or (d and d / speed)
        local a = DS.Advice(me, goal, grave, goCost, speed)
        if a then
            line = AetherGuide:ThemeText("|cff7fd1ff") .. (L["Quicker to die: last time you died near here you came back %d yards from the step. Dying and taking the spirit healer gets you there in about %s, against %s. No resurrection sickness at your level, but your gear loses durability."]):format(
                math.floor(a.yards + 0.5), Duration(a.skip), Duration(a.go)) .. "|r"
        end
    end
    cache.step, cache.at, cache.line = step, now, line
    return line
end

Engine:RegisterNoteLine("deathSkip", function(step) return DS:Line(step) end, 19)

-- Learning: where you died, then where you appear once you release.
DS.pending = nil
function DS:OnDead()
    self.pending = Engine.Travel and Engine.Travel:PlayerWorld() or nil
end
function DS:OnAlive()
    local died = self.pending
    if not died then return end
    if not (UnitIsGhost and Engine.Plain(UnitIsGhost("player"))) then self.pending = nil; return end -- revived where you fell
    local grave = Engine.Travel and Engine.Travel:PlayerWorld()
    self.pending = nil
    DS.Record(Log(), died, grave, Faction())
end

local events = AetherGuide:EventFrame("DeathSkip")
AetherGuide.SafeRegister(events, "PLAYER_DEAD")
AetherGuide.SafeRegister(events, "PLAYER_ALIVE")
events:SetScript("OnEvent", Engine:Guard("deathSkip", function(_, event)
    if event == "PLAYER_DEAD" then DS:OnDead() else DS:OnAlive() end
end))
