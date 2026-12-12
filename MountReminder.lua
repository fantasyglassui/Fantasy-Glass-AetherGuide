-- AetherGuide/MountReminder.lua
-- Mount reminder (4.5): a few seconds after you hand in a quest or come out
-- of a cave or building, if you're on foot and the next step is a good run
-- away, a line in chat reminds you to mount. Only for characters that have
-- been seen riding (Travel.lua notes your riding speed the first time), so
-- nobody without a mount is nagged.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local MR = {}
Engine.MountReminder = MR

MR.DELAY = 3          -- seconds after the turn-in or leaving the cave
MR.MIN_YARDS = 150    -- the next step must be at least this far
MR.QUIET = 60         -- seconds between reminders

Engine:RegisterSetting({
    key = "mountReminder", section = "travel", default = true,
    label = "Mount reminder",
    tooltip = "After a turn-in or coming out of a cave, remind you to mount when the next step is a good run away. Only once you've ridden a mount on this character.",
})

-- Should we remind now? Pure on a snapshot of the game.
-- s: { hasMount, mounted, combat, dead, taxi, indoors, swimming, instance, yards, now, last }
function MR.ShouldRemind(s)
    if not s.hasMount or s.mounted or s.combat or s.dead or s.taxi or s.indoors or s.swimming or s.instance then return false end
    if not s.yards or s.yards < MR.MIN_YARDS then return false end
    if s.last and s.now - s.last < MR.QUIET then return false end
    return true
end

local function Call(fn, ...) if fn then return Engine.Plain(fn(...)) end end

function MR:Snapshot()
    local t = AetherGuideCharDB and AetherGuideCharDB.travel
    local step = Engine:GetActiveStep()
    local inInstance = IsInInstance and IsInInstance()
    return {
        hasMount = t and t.mountSpeed and true or false,
        mounted = Call(IsMounted) and true or false,
        combat = (InCombatLockdown and InCombatLockdown()) or (Call(UnitAffectingCombat, "player") and true) or false,
        dead = Call(UnitIsDeadOrGhost, "player") and true or false,
        taxi = Call(UnitOnTaxi, "player") and true or false,
        indoors = Call(IsIndoors) and true or false,
        swimming = Call(IsSwimming) and true or false,
        instance = inInstance and true or false,
        yards = step and Engine:GetDistanceToStep(step) or nil,
        now = GetTime and GetTime() or 0,
        last = self.last,
    }
end

MR.due = nil      -- when to check after a trigger
MR.wasIndoors = nil

function MR:Trigger(now) self.due = (now or (GetTime and GetTime() or 0)) + self.DELAY end

function MR:Tick()
    local now = GetTime and GetTime() or 0
    local indoors = Call(IsIndoors) and true or false
    if self.wasIndoors and not indoors then self:Trigger(now) end
    self.wasIndoors = indoors
    if not self.due or now < self.due then return end
    self.due = nil
    local s = self:Snapshot()
    if not MR.ShouldRemind(s) then return end
    self.last = now
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (L["Mount up: the next step is %d yards away."]):format(math.floor(s.yards + 0.5)))
end

Engine:RegisterNavigationTask("mountReminder", 1, function() return Engine:GetSetting("mountReminder") ~= false end, function() MR:Tick() end)

local events = AetherGuide:EventFrame("MountReminder")
AetherGuide.SafeRegister(events, "QUEST_TURNED_IN")
events:SetScript("OnEvent", Engine:Guard("mountReminder", function()
    if Engine:GetSetting("mountReminder") ~= false then MR:Trigger() end
end))
