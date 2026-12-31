-- AetherGuide/Gamepad.lua
-- Gamepad mode (roadmap 4.0): AetherGuide with a controller.
--   * Every tracker action has a binding the game's (and ConsolePort's)
--     binding screens list: next, back, skip, show or hide, search, pick a
--     guide, use the step's quest item and target a quest monster
--     (Bindings.xml, Keybinds.lua).
--   * With ConsolePort, AetherGuide's windows (settings, guide menu, bug
--     report, feedback, dashboard...) join its on-screen cursor, so you can
--     move through them with the sticks.
--   * The "Gamepad mode" setting makes the tracker's small buttons easier to
--     hit with a cursor. Nothing changes until you switch it on; it's
--     offered once in chat when a controller is in use.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Pad = {}
Engine.Gamepad = Pad
Pad.HIT_GROW = 6 -- extra pixels round each small button

-- Windows the ConsolePort cursor should know about.
Pad.CURSOR_FRAMES = {
    "AetherGuideDashboard", "AetherGuideMenu", "AetherGuideInspectorDialog", "AetherGuideImportDialog",
    "AetherGuideExportDialog", "AetherGuideFeedback", "AetherGuideRouteChoices",
    "AetherGuideGearOffer", "AetherGuideQuestTidy", "AetherGuideGlassDashboard", "AetherGuideGlassTrackerMenu",
}

function Pad:On() return Engine:GetSetting("gamepadMode") == true end

-- Is a controller in use? (ConsolePort loaded, or the game's gamepad on.)
function Pad.ControllerInUse()
    if _G.ConsolePort then return true end
    if C_GamePad and C_GamePad.IsEnabled then
        local ok, on = pcall(C_GamePad.IsEnabled)
        if ok and on then return true end
    end
    return false
end

-- Add our windows to ConsolePort's cursor. Returns how many were added.
function Pad:RegisterCursorFrames()
    local CP = _G.ConsolePort
    local add = CP and (CP.AddInterfaceCursorFrame or CP.AddFrame)
    if type(add) ~= "function" then return 0 end
    if InCombatLockdown and InCombatLockdown() then return 0 end
    if self.cursor~=CP then self.cursor=CP;self.registered={} end
    local n = 0
    for _, name in ipairs(self.CURSOR_FRAMES) do
        local f = _G[name]
        if f and self.registered[name]~=f then
            local ok,result=pcall(add,CP,f)
            if ok and result~=false then
                self.registered[name]=f
                n=n+1
            end
        end
    end
    return n
end

-- Bigger hit areas on the tracker's buttons (and back when off).
function Pad:Apply()
    local grow = self:On() and -self.HIT_GROW or 0
    for _, name in ipairs({ "AetherGuideTrackerPill", "AetherGuideTrackerFrame", "AetherGuideArrowFrame" }) do
        local parent = _G[name]
        if parent and parent.GetChildren then
            for _, child in ipairs({ parent:GetChildren() }) do
                local kind = child.GetObjectType and child:GetObjectType()
                local secure = child.IsProtected and child:IsProtected()
                if kind == "Button" and child.SetHitRectInsets and not (secure and InCombatLockdown and InCombatLockdown()) then
                    child:SetHitRectInsets(grow, grow, grow, grow)
                end
            end
        end
    end
    if self:On() or self.ControllerInUse() then self:RegisterCursorFrames() end
end

Engine:RegisterSetting({
    key = "gamepadMode", section = "display", default = false,
    label = "Gamepad mode",
    tooltip = "Bigger targets on the tracker's buttons, and AetherGuide's windows work with ConsolePort's cursor. Bind its actions in Key Bindings.",
    onChange = function() Pad:Apply() end,
})

Engine:RegisterCallback("ENGINE_READY", function()
    Pad:Apply()
    -- Offer it once when a controller is in use.
    if not Pad:On() and Pad.ControllerInUse() and AetherGuideDB and not AetherGuideDB.gamepadOffered then
        AetherGuideDB.gamepadOffered = true
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["playing with a controller? Turn on Gamepad mode in settings (Display), and bind AetherGuide's actions in Key Bindings."])
    end
end)
-- Windows made later (the dashboard, feedback) join the cursor when they appear.
Engine:RegisterCallback("STEP_CHANGED", function() if Pad.ControllerInUse() then Pad:RegisterCursorFrames() end end)
