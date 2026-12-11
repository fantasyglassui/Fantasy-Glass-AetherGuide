-- AetherGuide/DurabilityForecast.lua
-- Durability forecast (4.5): whether your gear will break before the next
-- place on the route where you can repair.
--
-- How fast your gear wears is learned from you: while you play, every drop
-- of your most worn piece's durability is counted against the time played
-- (deaths aren't counted: they can't be forecast). After half an hour of
-- that, saved per character, the forecast is your most worn piece's
-- durability divided by that rate. The next repair is the first route step
-- within 150 yards of a vendor who repairs (the NPC data's repair flag) of
-- your faction; how far off it is comes from the route's time estimate.
-- A line under the step only when the gear won't last that long.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local DF = {}
Engine.DurabilityForecast = DF

DF.LEARN = 1800        -- seconds of play before the rate is used
DF.TICK = 30           -- seconds between play-time ticks
DF.DEATH_GRACE = 60    -- seconds after a death whose losses aren't wear
DF.NEAR = 150          -- yards from a step that count as "at" a repairer
DF.LOOK = 150          -- steps looked ahead for a repairer
DF.REPAIR_FLAG = 16384 -- the NPC data's repair flag
DF.MAX_MINUTES = 600   -- don't look for a repairer when gear lasts longer than this

Engine:RegisterSetting({
    key = "durabilityForecast", section = "gear", default = true,
    label = "Durability forecast",
    tooltip = "Under the step, say when your gear will break before the next repair on the route, at the rate your gear wears (learned while you play).",
})

local function P(v) return Engine.Plain(v) end
local function Now() return (GetTime and GetTime()) or os.clock() end

---------------------------------------------------------------------------
-- Learning the rate
---------------------------------------------------------------------------
function DF:Store()
    local db = AetherGuideCharDB
    local s = db and db.durabilityWear or self.mem
    if type(s) ~= "table" then
        s = { lost = 0, seconds = 0 }
        if db then db.durabilityWear = s else self.mem = s end
    end
    return s
end

-- Durability points (percent) lost an hour, or nil while still learning. Pure on a record.
function DF.Rate(rec)
    if type(rec) ~= "table" or (tonumber(rec.seconds) or 0) < DF.LEARN then return nil end
    return (tonumber(rec.lost) or 0) * 3600 / rec.seconds
end

-- Minutes until the most worn piece breaks, or nil. Pure.
function DF.MinutesLeft(lowest, ratePerHour)
    if not lowest or not ratePerHour or ratePerHour <= 0 then return nil end
    return lowest / ratePerHour * 60
end

function DF.Lowest()
    local R = Engine.Reminders
    if not (R and R.LowestDurability and GetInventoryItemDurability) then return nil end
    return R.LowestDurability(function(slot)
        local cur, max = GetInventoryItemDurability(slot)
        return P(cur), P(max)
    end)
end

DF.last = nil       -- last reading of the most worn piece
DF.diedAt = nil

-- A new reading: count a drop as wear unless it came from a death.
function DF:Observe(lowest, t)
    t = t or Now()
    if lowest == nil then return end
    local last = self.last
    self.last = lowest
    if not last or lowest >= last then return end -- first reading, or repaired
    if self.diedAt and t - self.diedAt <= DF.DEATH_GRACE then return end
    if UnitIsDeadOrGhost and P(UnitIsDeadOrGhost("player")) then return end
    local s = self:Store()
    s.lost = (s.lost or 0) + (last - lowest)
end

-- Play time ticks (not while away or dead).
function DF:Tick()
    if UnitIsAFK and P(UnitIsAFK("player")) then return end
    if UnitIsDeadOrGhost and P(UnitIsDeadOrGhost("player")) then return end
    local s = self:Store()
    s.seconds = (s.seconds or 0) + DF.TICK
end

---------------------------------------------------------------------------
-- The next repairer on the route
---------------------------------------------------------------------------
function DF.IsRepairer(flags)
    return math.floor((tonumber(flags) or 0) / DF.REPAIR_FLAG) % 2 == 1
end

local function WorldPos(mid, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and mid and x and y) then return nil end
    local v = CreateVector2D and CreateVector2D(x / 100, y / 100) or { x = x / 100, y = y / 100 }
    local cont, world = C_Map.GetWorldPosFromMapPos(mid, v)
    if not world then return nil end
    return cont, P(world.x), P(world.y)
end

local repairers = {} -- map -> { { name, cont, x, y } }
function DF:Repairers(mid)
    if repairers[mid] then return repairers[mid] end
    local R = Engine.ReferenceWorld
    local out = {}
    if R and R.Services and R.NPC then
        local side = UnitFactionGroup and P(UnitFactionGroup("player")) or nil
        for _, s in ipairs(R:Services(mid, "vendor", side) or {}) do
            local npc = R:NPC(s[1])
            if npc and DF.IsRepairer(npc.npcFlags) then
                local c, x, y = WorldPos(mid, s[5], s[6])
                if x then out[#out + 1] = { name = s[2], cont = c, x = x, y = y } end
            end
        end
    end
    repairers[mid] = out
    return out
end

-- A repairer near a step: its name, or nil.
function DF:RepairNear(step)
    local mid = type(step) == "table" and tonumber(step.zoneMapId)
    if not mid then return nil end
    local c, sx, sy = Engine:GetStepWorldPos(step)
    if not sx then return nil end
    for _, r in ipairs(self:Repairers(mid)) do
        if r.cont == c and math.sqrt((r.x - sx) ^ 2 + (r.y - sy) ^ 2) <= DF.NEAR then return r.name end
    end
    return nil
end

local nextCache = {}
-- The next route step at a repairer from idx: index, name (or nil).
function DF:NextRepair(guide, idx)
    local key = tostring(guide.id) .. ":" .. tostring(idx)
    local hit = nextCache[key]
    if hit then return hit[1], hit[2] end
    local foundIdx, name
    for i = idx, math.min(#guide.steps, idx + DF.LOOK) do
        local s = guide.steps[i]
        if Engine:IsStepApplicable(s) and not Engine:IsStepSkipped(guide.id, i) then
            name = self:RepairNear(s)
            if name then foundIdx = i break end
        end
    end
    nextCache[key] = { foundIdx, name }
    return foundIdx, name
end
Engine:RegisterCallback("STEP_CHANGED", function() nextCache = {} end)

---------------------------------------------------------------------------
-- The line
---------------------------------------------------------------------------
local function Fmt(minutes)
    if Engine.Pace and Engine.Pace.FormatTime then return Engine.Pace.FormatTime(minutes * 60) end
    return ("%d min"):format(math.floor(minutes + 0.5))
end

function DF:Line(step, guide, idx)
    if not Engine:GetSetting("durabilityForecast") or not (guide and idx) then return nil end
    local G = Engine.Guidance
    if G and G.InCombat and G.InCombat() then return nil end -- the reference data loads out of combat only
    local left = DF.MinutesLeft(DF.Lowest(), DF.Rate(self:Store()))
    if not left or left > DF.MAX_MINUTES then return nil end
    local at, name = self:NextRepair(guide, idx)
    if at == idx then return nil end -- you're at one
    local text
    if at then
        local CT = Engine.ClassTime
        if not CT then return nil end
        local ok, m = pcall(CT.Minutes, CT, guide, idx, at)
        m = ok and tonumber(m) or nil
        if not m or m <= left then return nil end
        text = (L["At the rate your gear wears, it breaks in about %s; the next repair on the route (%s) is about %s away."])
            :format(Fmt(left), name, Fmt(m))
    else
        text = (L["At the rate your gear wears, it breaks in about %s, and there's no repair on the route for a long while."]):format(Fmt(left))
    end
    return AetherGuide:ThemeText("|cffffb366") .. text .. "|r"
end

Engine:RegisterNoteLine("durabilityForecast", function(step, guide, idx) return DF:Line(step, guide, idx) end, 61)

local events = AetherGuide:EventFrame("DurabilityForecast")
AetherGuide.SafeRegister(events, "UPDATE_INVENTORY_DURABILITY")
AetherGuide.SafeRegister(events, "PLAYER_DEAD")
AetherGuide.SafeRegister(events, "PLAYER_ALIVE")   -- released or resurrected: the spirit healer's loss lands here
AetherGuide.SafeRegister(events, "PLAYER_UNGHOST")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Engine:Guard("durabilityForecast", function(_, event)
    if event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        DF.diedAt = Now()
    elseif event == "PLAYER_ENTERING_WORLD" then
        DF.last = DF.Lowest()
    else
        DF:Observe(DF.Lowest())
    end
end))
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(DF.TICK, Engine:Guard("durabilityForecast", function() DF:Tick() end))
end
