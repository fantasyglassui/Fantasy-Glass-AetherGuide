-- AetherGuide/DashboardLogin.lua
-- Dashboard on login (roadmap 4.5 #24): with the setting "Open the dashboard
-- when you log in" on (it's off at first), the dashboard opens a moment
-- after you log in, once a session: not after a /reload or a loading screen,
-- and not in a fight.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local DL = {}
Engine.DashboardLogin = DL
DL.DELAY = 3 -- seconds after logging in, so the game's own windows settle first

Engine:RegisterSetting({
    key = "dashboardOnLogin", section = "display", default = false,
    label = "Open the dashboard when you log in",
    tooltip = "Once a session, a moment after you log in, the dashboard opens with what you're on and your picks. Not after a /reload.",
})

DL.opened = false

-- Open it now if it should: the setting is on, it hasn't opened this
-- session, and you're not in a fight. True when it opened.
function DL:Open()
    if self.opened or Engine:GetSetting("dashboardOnLogin") ~= true then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    local D = Engine.Dashboard
    if not D then return false end
    self.opened = true
    if not D:IsShown() then D:Show() end
    return true
end

-- PLAYER_ENTERING_WORLD: isLogin is true only for a real login (a /reload
-- gives isReload instead). Older clients without the arguments count the
-- first one only.
function DL:OnEnteringWorld(isLogin, isReload)
    if self.seen then return end
    self.seen = true
    if isReload == true or isLogin == false then return end
    local function Go() DL:Open() end
    if C_Timer and C_Timer.After then C_Timer.After(self.DELAY, Engine:Guard("dashboard on login", Go)) else Go() end
end

local events = AetherGuide:EventFrame("DashboardLogin")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Engine:Guard("dashboard on login", function(_, event, isLogin, isReload)
    if event == "PLAYER_ENTERING_WORLD" then DL:OnEnteringWorld(isLogin, isReload) end
end))
