-- AetherGuide/BuddyCheck.lua
-- Buddy check (4.5): when you play as a pair (a party of two), a line under
-- the step with your partner's health and how far away they are ("Buddy:
-- Anna, 45% health, about 80 yards away"). On a hardcore character it's
-- always shown; otherwise only when your partner is hurt (under half
-- health), far away (over 100 yards) or dead. When your partner drops under
-- 30% health, a line in chat and your warning sound, once until they recover.
-- Distance comes from the game's positions (not shown inside dungeons,
-- where the game hides them).
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local BC = {}
Engine.BuddyCheck = BC

BC.HURT = 0.5
BC.FAR = 100
BC.LOW = 0.3
BC.armed = true

Engine:RegisterSetting({
    key = "buddyCheck", section = "safety", default = false, hardcoreOnly = true,
    label = "Duo partner's health and distance",
    tooltip = "In a party of two, show your partner's health and distance under the step (always on hardcore, otherwise when they're hurt or far away), and warn when their health gets low. On by itself for Hardcore characters.",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

-- Your partner's unit in a party of two, or nil.
function BC.Partner()
    if IsInRaid and P(IsInRaid()) then return nil end
    local n = P(GetNumGroupMembers and GetNumGroupMembers()) or 0
    if n ~= 2 then return nil end
    if UnitExists and not P(UnitExists("party1")) then return nil end
    return "party1"
end

-- Yards between two units, or nil.
function BC.Yards(a, b)
    if not UnitPosition then return nil end
    local ay, ax, _, ai = UnitPosition(a)
    local by, bx, _, bi = UnitPosition(b)
    ay, ax, ai, by, bx, bi = P(ay), P(ax), P(ai), P(by), P(bx), P(bi)
    if not (ax and ay and bx and by) or ai ~= bi then return nil end
    return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

-- Your partner's state: { name, share, dead, yards }.
function BC:State(unit)
    local hp, max = P(UnitHealth and UnitHealth(unit)), P(UnitHealthMax and UnitHealthMax(unit))
    return {
        name = P(UnitName and UnitName(unit)) or "?",
        share = (hp and max and max > 0) and hp / max or nil,
        dead = UnitIsDeadOrGhost and P(UnitIsDeadOrGhost(unit)) and true or false,
        yards = BC.Yards("player", unit),
    }
end

-- Show it? Pure.
function BC.Worth(s, hardcore)
    if hardcore or s.dead then return true end
    if s.share and s.share < BC.HURT then return true end
    return s.yards ~= nil and s.yards > BC.FAR
end

-- The text. Pure.
function BC.Text(s)
    if s.dead then return (L["Buddy: %s is dead."]):format(s.name) end
    local parts = { s.name }
    if s.share then parts[#parts + 1] = (L["%d%% health"]):format(math.floor(s.share * 100 + 0.5)) end
    if s.yards then parts[#parts + 1] = (L["about %d yards away"]):format(math.floor(s.yards / 5 + 0.5) * 5) end
    return (L["Buddy: %s."]):format(table.concat(parts, ", "))
end

local function Hardcore()
    local SW = Engine.SafeWay
    return SW and SW.IsHardcore and SW:IsHardcore() or false
end

function BC:Line()
    local s=Engine.ConnectedTrip and Engine.ConnectedTrip.safety
    if s and s.hold then return "Hardcore Duo   /   "..s.hold end
    if s and s.warning and Engine.ConnectedTrip.partner.plan then return s.warning end
    if not Engine:HardcoreOnly("buddyCheck") then return nil end
    local unit = BC.Partner()
    if not unit then return nil end
    local s = self:State(unit)
    if not BC.Worth(s, Hardcore()) then return nil end
    local hurt = s.dead or (s.share and s.share < BC.HURT) or (s.yards and s.yards > BC.FAR)
    return AetherGuide:ThemeText(hurt and "|cffffb366" or "|cff99ddff") .. BC.Text(s) .. "|r"
end

Engine:RegisterNoteLine("buddyCheck", function() return BC:Line() end, 4)

-- Partner's health: warn once under 30%, again after they recover.
function BC:OnHealth(unit)
    if not Engine:HardcoreOnly("buddyCheck") or unit ~= BC.Partner() then return false end
    local s = self:State(unit)
    if s.dead or not s.share then return false end
    if self.armed and s.share < BC.LOW then
        self.armed = false
        Say(AetherGuide:ThemeText("|cffff7777") .. (L["%s is down to %d%% health."]):format(s.name, math.floor(s.share * 100 + 0.5)) .. "|r")
        if Engine.PlayWarningSound then Engine.PlayWarningSound() end
        return true
    elseif not self.armed and s.share >= BC.HURT then
        self.armed = true
    end
    return false
end

local events = AetherGuide:EventFrame("BuddyCheck")
AetherGuide.SafeRegister(events, "UNIT_HEALTH")
events:SetScript("OnEvent", Engine:Guard("buddyCheck", function(_, _, unit)
    unit = P(unit)
    if unit == "party1" then BC:OnHealth(unit) end
end))
