-- AetherGuide/Sounds.lua
-- Sound options (roadmap, 4.0): pick the sound for a finished step, a
-- finished guide and warnings, or turn each off.
--   /ag sound                 shows the choices
--   /ag sound step bell       (step, guide or warn) + a sound name or "off"
-- The "Sound" switch in settings still turns step sounds off altogether.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SO = {}
Engine.Sounds = SO

local K = SOUNDKIT or {}
SO.CHOICES = {
    chime = 8959,
    bell = K.READY_CHECK or 8960,
    ding = K.IG_QUEST_LIST_COMPLETE or 878,
    fanfare = K.LEVELUPSOUND or 888,
    ping = K.MAP_PING or 3175,
    warning = K.RAID_WARNING or 8959,
}
SO.ORDER = { "chime", "bell", "ding", "fanfare", "ping", "warning" }
-- What each event plays by default, and the sound id the code asks for.
SO.EVENTS = {
    step = { default = "chime", id = 8959, label = "a finished step" },
    guide = { default = "fanfare", id = 888, label = "a finished guide" },
    warn = { default = "warning", label = "warnings" },
}

local function Choices()
    if not AetherGuideDB then return {} end
    AetherGuideDB.soundChoices = AetherGuideDB.soundChoices or {}
    return AetherGuideDB.soundChoices
end

-- The sound id to play for an event, or nil for off. Pure on choices.
function SO.For(event, choices)
    local e = SO.EVENTS[event]
    if not e then return nil end
    local pick = choices[event] or e.default
    if pick == "off" then return nil end
    return SO.CHOICES[pick] or SO.CHOICES[e.default]
end

-- Core.lua asks with its built-in id; give back the player's choice.
function Engine.PickSound(id)
    for name, e in pairs(SO.EVENTS) do
        if e.id == id then return SO.For(name, Choices()) end
    end
    return id
end

function Engine.PlayWarningSound()
    if Engine.InCutscene and Engine:InCutscene() then return end -- Cutscenes.lua
    local id = SO.For("warn", Choices())
    if id and PlaySound then pcall(PlaySound, id) end
end

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSlash("sound", function(rest)
    local event, pick = (rest or ""):lower():match("^%s*(%S+)%s+(%S+)")
    if event and SO.EVENTS[event] then
        if pick ~= "off" and not SO.CHOICES[pick] then
            return Say((L["sounds you can pick: %s, or off."]):format(table.concat(SO.ORDER, ", ")))
        end
        Choices()[event] = pick
        local id = SO.For(event, Choices())
        if id and PlaySound then pcall(PlaySound, id) end
        return Say((L["sound for %s: %s."]):format(L[SO.EVENTS[event].label], pick))
    end
    Say(L["sounds now (change one with /ag sound <step||guide||warn> <name||off>):"])
    for _, name in ipairs({ "step", "guide", "warn" }) do
        AetherGuide.Out(("  %s: %s"):format(L[SO.EVENTS[name].label], Choices()[name] or SO.EVENTS[name].default))
    end
    AetherGuide.Out("  " .. (L["Sounds you can pick: %s, or off."]):format(table.concat(SO.ORDER, ", ")))
end, L["pick the sounds for a finished step, a finished guide and warnings"])
