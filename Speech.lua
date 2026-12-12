-- AetherGuide/Speech.lua
-- Steps read aloud (roadmap #65): with it turned on, the game's
-- text-to-speech reads each new step, its headline and then its note.
-- /ag speak reads the current step again.
--
-- Clients differ in how text-to-speech is called, so this uses Blizzard's
-- own helper (TextToSpeech_Speak) where the client has it, and otherwise
-- C_VoiceChat.SpeakText in the forms the clients use. Without either it
-- says so once and stays quiet.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Speech = {}
Engine.Speech = Speech

-- Notes longer than this are cut at a sentence end, so a step isn't read for a minute.
Speech.MAX_CHARS = 220

Engine:RegisterSetting({
    key = "speakSteps", section = "display",
    label = "Read steps aloud",
    tooltip = "The game's text-to-speech reads each new step. Uses the voice and speed set in the game's Accessibility options.",
    default = false,
})

-- Colour codes, textures and links out; what's left is what a voice can read.
function Speech.Plain(text)
    if type(text) ~= "string" then return "" end
    -- Our own icons are read as their words (Icons.lua); other pictures go.
    if Engine.PlainText then text = Engine.PlainText(text) end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|T.-|t", ""):gsub("|A.-|a", "")
    text = text:gsub("|H.-|h(.-)|h", "%1")
    text = text:gsub("%s+", " ")
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Cut at the last sentence end before the limit, or at the limit.
function Speech.Shorten(text, limit)
    limit = limit or Speech.MAX_CHARS
    if #text <= limit then return text end
    local cut = text:sub(1, limit)
    local last = cut:match("^.*()[%.!?]%s")
    if last and last > limit / 3 then return cut:sub(1, last) end
    return cut
end

-- What's read for a step.
function Speech:TextFor(step)
    if type(step) ~= "table" then return nil end
    local head = Engine.DescribeStep and Engine:DescribeStep(step) or step.action
    local note = Engine.GetStepNote and Engine:GetStepNote(step) or step.note
    local text = self.Plain(head or "")
    note = self.Plain(note or "")
    if note ~= "" and note ~= text then
        text = text .. (text:match("[%.!?]$") and " " or ". ") .. note
    end
    text = self.Shorten(text)
    return text ~= "" and text or nil
end

local function Voice()
    if C_TTSSettings and C_TTSSettings.GetVoiceOptionID and Enum and Enum.TtsVoiceType then
        local ok, id = pcall(C_TTSSettings.GetVoiceOptionID, Enum.TtsVoiceType.Standard)
        if ok and id then return id end
    end
    if C_VoiceChat and C_VoiceChat.GetTtsVoices then
        local ok, voices = pcall(C_VoiceChat.GetTtsVoices)
        if ok and type(voices) == "table" and voices[1] then return voices[1].voiceID end
    end
    return 0
end

local function Rate()
    if C_TTSSettings and C_TTSSettings.GetSpeechRate then
        local ok, r = pcall(C_TTSSettings.GetSpeechRate)
        if ok and r then return r end
    end
    return 0
end

local function Volume()
    if C_TTSSettings and C_TTSSettings.GetSpeechVolume then
        local ok, v = pcall(C_TTSSettings.GetSpeechVolume)
        if ok and v then return v end
    end
    return 100
end

-- True when the client took the text.
function Speech:Say(text)
    if not text or text == "" then return false end
    if C_VoiceChat and C_VoiceChat.StopSpeakingText then pcall(C_VoiceChat.StopSpeakingText) end
    if TextToSpeech_Speak and TextToSpeech_GetSelectedVoice and Enum and Enum.TtsVoiceType then
        local ok = pcall(TextToSpeech_Speak, text, TextToSpeech_GetSelectedVoice(Enum.TtsVoiceType.Standard))
        if ok then return true end
    end
    if C_VoiceChat and C_VoiceChat.SpeakText then
        local local_ = Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback or 1
        -- Older clients: (voice, text, destination, rate, volume); newer: (voice, text, rate, volume, overlap).
        if pcall(C_VoiceChat.SpeakText, Voice(), text, local_, Rate(), Volume()) then return true end
        if pcall(C_VoiceChat.SpeakText, Voice(), text, Rate(), Volume(), false) then return true end
    end
    return false
end

local warned = false
local lastSpoken
function Speech:OnStep(step, idx)
    if not Engine:GetSetting("speakSteps") or not step then return end
    if Engine.InCutscene and Engine:InCutscene() then return end -- Cutscenes.lua
    local key = tostring(idx) .. ":" .. tostring(step)
    if key == lastSpoken then return end
    lastSpoken = key
    if not self:Say(self:TextFor(step)) and not warned then
        warned = true
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["this game client has no text-to-speech, so steps can't be read aloud."])
    end
end

Engine:RegisterCallback("STEP_CHANGED", function(_, step, idx) Speech:OnStep(step, idx) end)

Engine:RegisterSlash("speak", function(rest)
    rest = (rest or ""):lower()
    if rest == "on" or rest == "off" then
        Engine:SetSetting("speakSteps", rest == "on")
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (rest == "on" and L["steps will be read aloud."] or L["steps won't be read aloud."]))
        return
    end
    local text = Speech:TextFor(Engine:GetActiveStep())
    if not (text and Speech:Say(text)) then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["nothing to read, or this game client has no text-to-speech."])
    end
end, "read the current step aloud; /ag speak on||off reads each new step")
