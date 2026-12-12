-- AetherGuide/SoundCues.lua
-- Sound cues (roadmap 4.5 #88): a mode for playing by ear. Each new step
-- plays a sound for its kind, and reaching the step's place plays another,
-- so you can follow the route without reading the tracker:
--   * pick up a quest: the quest window's open sound;
--   * hand one in: the quest-complete sound;
--   * kill, collect or use (and grinding): the quest log's sound;
--   * go somewhere (walk, fly, hearth, train, buy): the map ping;
--   * you're there: the ready-check bell.
-- With "Read steps aloud" on too (Speech.lua), the game's voice reads the
-- step after its sound. /ag cues plays each one so you can learn them.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SC = {}
Engine.SoundCues = SC

local K = SOUNDKIT or {}
SC.SOUNDS = {
    accept = K.IG_QUEST_LIST_OPEN or 875,
    turnin = K.IG_QUEST_LIST_COMPLETE or 878,
    task = K.IG_QUEST_LOG_OPEN or 844,
    travel = K.MAP_PING or 3175,
    arrived = K.READY_CHECK or 8960,
}
SC.KIND = {
    ACCEPT = "accept", TURNIN = "turnin",
    COMPLETE = "task", GRIND = "task",
    TRAVEL = "travel", FLY = "travel", HEARTH = "travel", TRAIN = "travel", BUY = "travel",
}
SC.ORDER = {
    { "accept", "pick up a quest" }, { "turnin", "hand in a quest" }, { "task", "kill, collect or use" },
    { "travel", "go somewhere" }, { "arrived", "you're there" },
}

function SC:On() return Engine:GetSetting("soundCues") == true end

-- The sound for a step, or nil. Pure.
function SC.For(step)
    local kind = type(step) == "table" and SC.KIND[tostring(step.action or ""):upper()]
    return kind and SC.SOUNDS[kind] or nil
end

function SC:Play(id)
    if not id or not PlaySound then return false end
    if Engine.InCutscene and Engine:InCutscene() then return false end
    pcall(PlaySound, id, "Master")
    self.last = id
    return true
end

Engine:RegisterSetting({
    key = "soundCues", section = "display", default = false,
    label = "Sound cues",
    tooltip = "Each new step plays a sound for its kind (pick up, hand in, kill or collect, go somewhere) and another when you reach it, so you can follow the route by ear. /ag cues plays them all.",
})

Engine:RegisterCallback("STEP_CHANGED", function(_, step)
    if SC:On() and step then SC:Play(SC.For(step)) end
end)

do
    local AW = Engine.ArrowWindow
    if AW and AW.SetArrived then
        local setArrived = AW.SetArrived
        function AW:SetArrived(on)
            local was = self.arrived
            setArrived(self, on)
            if on and not was and SC:On() then SC:Play(SC.SOUNDS.arrived) end
        end
    end
end

-- /ag cues: hear each one, a second apart.
Engine:RegisterSlash("cues", function()
    AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["the sound cues, one a second:"])
    for i, c in ipairs(SC.ORDER) do
        local id, label = SC.SOUNDS[c[1]], L[c[2]]
        local function go() AetherGuide.Out(("  %d. %s"):format(i, label)); SC:Play(id) end
        if C_Timer and C_Timer.After then C_Timer.After(i - 1, go) else go() end
    end
    if not SC:On() then AetherGuide.Out("  " .. L["Turn them on in settings: Sound cues."]) end
end, L["hear the sound cues for each kind of step"])
