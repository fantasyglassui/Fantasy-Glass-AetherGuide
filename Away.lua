-- AetherGuide/Away.lua
-- Away pause (roadmap, 4.0): pace, splits and session times stop counting
-- while the game marks you away (AFK), so a break doesn't spoil your XP an
-- hour or your best split. The game sets AFK after a few idle minutes (or
-- when you type /afk); time before that still counts.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Away = {}
Engine.Away = Away

Engine:RegisterSetting({
    key = "awayPause", section = "display", default = true,
    label = "Stop timers while away",
    tooltip = "Pace, split and session timers stop while the game marks you away (AFK).",
})

Away.raw = function() return GetTime and GetTime() or os.clock() end
Away.awayTotal = 0   -- seconds spent away so far
Away.awaySince = nil -- raw time the current spell away began

-- A clock that stands still while you're away.
function Away.Clock()
    local now = Away.raw()
    local away = Away.awayTotal + (Away.awaySince and (now - Away.awaySince) or 0)
    return now - away
end

function Away:SetAway(on)
    local now = self.raw()
    if on and not self.awaySince and Engine:GetSetting("awayPause") ~= false then
        self.awaySince = now
    elseif not on and self.awaySince then
        self.awayTotal = self.awayTotal + (now - self.awaySince)
        self.awaySince = nil
    end
end

function Away:IsAway() return self.awaySince ~= nil end

-- Pace and splits take their time from this clock.
if Engine.Pace then Engine.Pace.clock = Away.Clock end
if Engine.Splits then Engine.Splits.clock = Away.Clock end

local events = AetherGuide:EventFrame("Away")
AetherGuide.SafeRegister(events, "PLAYER_FLAGS_CHANGED")
events:SetScript("OnEvent", Engine:Guard("away", function(_, _, unit)
    if unit ~= nil and unit ~= "player" then return end
    Away:SetAway(UnitIsAFK and AetherGuide.Plain(UnitIsAFK("player")) and true or false)
end))
