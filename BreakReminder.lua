-- AetherGuide/BreakReminder.lua
-- Pause reminders (roadmap 4.5 #90): if you want one, a short line in chat
-- after every hour (or two, or three) of play suggests a break. Off unless
-- you pick a time in settings (Other, "Break reminder").
--   * Only time you're playing counts: time marked away (AFK) doesn't.
--   * Ten minutes away counts as a break, and the clock starts again.
--   * Never in combat: the reminder waits until the fight is over.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local BR = {}
Engine.BreakReminder = BR
BR.TICK = 30             -- seconds between looks
BR.BREAK = 10 * 60       -- away this long counts as a break
BR.played = 0            -- seconds played since the last break or reminder
BR.away = 0              -- seconds away in a row
BR.due = false           -- a reminder waiting for the fight to end

BR.CHOICES = {
    { value = 0, label = "Off" },
    { value = 60, label = "Every hour" },
    { value = 120, label = "Every 2 hours" },
    { value = 180, label = "Every 3 hours" },
}

function BR:Minutes()
    local v = tonumber(Engine:GetSetting("breakReminder")) or 0
    for _, c in ipairs(self.CHOICES) do if c.value == v then return v end end
    return 0
end

function BR:Reset() self.played, self.away, self.due = 0, 0, false end

-- One look, dt seconds after the last. Returns true when it reminds. Pure
-- apart from Say.
function BR:Tick(dt, afk, fighting)
    local minutes = self:Minutes()
    if minutes <= 0 then self:Reset(); return false end
    dt = tonumber(dt) or 0
    if afk then
        self.away = self.away + dt
        if self.away >= self.BREAK then self:Reset() end
        return false
    end
    self.away = 0
    self.played = self.played + dt
    if self.played >= minutes * 60 then self.due = true end
    if self.due and not fighting then
        local hours = math.floor(self.played / 3600 + 0.5)
        self:Reset()
        self:Say(hours)
        return true
    end
    return false
end

function BR:Say(hours)
    local text = hours <= 1 and L["you've been playing for an hour. A good moment to stand up, stretch and rest your eyes."]
        or (L["you've been playing for %d hours. A good moment to stand up, stretch and rest your eyes."]):format(hours)
    -- Shown even with quiet chat on: it's the one thing you asked for.
    AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text)
    if Engine.PlayWarningSound then pcall(Engine.PlayWarningSound) end
end

Engine:RegisterSetting({
    key = "breakReminder", section = "other", default = 0,
    label = "Break reminder",
    tooltip = "A short reminder in chat to take a break after this much play. Time away (AFK) doesn't count, and ten minutes away starts the clock again. Click to pick how often.",
    choices = BR.CHOICES,
    onChange = function() BR:Reset() end,
})

if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(BR.TICK, Engine:Guard("break reminder", function()
        local afk = UnitIsAFK and AetherGuide.Plain(UnitIsAFK("player")) and true or false
        local fighting = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and AetherGuide.Plain(UnitAffectingCombat("player"))) or false
        BR:Tick(BR.TICK, afk, fighting and true or false)
    end))
end
