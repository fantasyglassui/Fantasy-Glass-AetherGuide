-- AetherGuide/Speech.lua
-- Steps read aloud (roadmap #65): with it turned on, the game's
-- text-to-speech reads each new step, its headline and then its note.
-- /ag speak reads the current step again.
--
-- 10.0 (10-706): what's read is one plain line per step, for a screen
-- reader as much as for the game's voice: the objective, who it's with,
-- the zone and coordinates, then the next step, then the note
-- (Engine:StepPlainLine). A key in the game's Key Bindings ("Read the step
-- aloud") reads it on demand; reading each new step stays off until you
-- turn it on.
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

-- Lines longer than this are cut at a sentence end, so a step isn't read
-- for a minute (the objective, NPC, place and next step come first).
Speech.MAX_CHARS = 300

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
    -- Keep the last code point whole when the byte limit lands inside it.
    if text:byte(limit+1) and text:byte(limit+1)>=128 and text:byte(limit+1)<192 then
        cut=cut:gsub("[\192-\255][\128-\191]*$","")
    end
    local last = cut:match("^.*()[%.!?]%s")
    if last and last > limit / 3 then return cut:sub(1, last) end
    return cut
end

local function Sentence(text)
    text = Speech.Plain(text or "")
    if text == "" then return nil end
    return text:match("[%.!?]$") and text or (text .. ".")
end

-- The step's zone and coordinates in words: zone (the game's map name) and
-- "34.5, 84.2" (the guide's own coordinates); either may be nil.
function Speech.Place(step)
    if type(step) ~= "table" then return nil, nil end
    local map = tonumber(step.zoneMapId)
    local zone
    if map and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, map)
        local name = ok and type(info) == "table" and Engine.Plain(info.name) or nil
        if type(name) == "string" and name ~= "" then zone = name end
    end
    local x, y = tonumber(step.x), tonumber(step.y)
    if step.coordUnit == "normalized" and x and y then x, y = x * 100, y * 100 end
    local coords = x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 and (x ~= 0 or y ~= 0)
        and ("%.1f, %.1f"):format(x, y) or nil
    return zone, coords
end

-- Who the step is with, when the add-on knows a single NPC (Modern Glass's
-- own lookup; it never loads data for this).
local function Npc(step)
    local C = Engine.ConceptA
    if not (C and C.StepNpc) then return nil end
    local ok, name = pcall(C.StepNpc, step, false)
    return ok and type(name) == "string" and name ~= "" and name or nil
end

-- One plain line for a step (10-706): "Turn in: Goldtooth. NPC: Auntie
-- Bernice Stonefield. In Elwynn Forest at 34.5, 84.2. Then: Accept: ...",
-- then the step's note. No colour codes or pictures: for text-to-speech and
-- screen readers. guide and idx default to the active step's.
function Engine:StepPlainLine(step, idx, guide)
    if type(step) ~= "table" then return nil end
    if not (idx and guide) then
        local s, i, g = self:GetActiveStep()
        if s == step then idx, guide = i, g end
    end
    local parts = {}
    local function Add(text) if text then parts[#parts + 1] = text end end
    Add(Sentence(self.DescribeStep and self:DescribeStep(step) or step.action))
    local npc = Npc(step)
    if npc then Add(Sentence(L["NPC: %s"]:format(npc))) end
    local zone, coords = Speech.Place(step)
    if zone and coords then Add(Sentence(L["In %s at %s"]:format(zone, coords)))
    elseif zone then Add(Sentence(L["In %s"]:format(zone)))
    elseif coords then Add(Sentence(L["At %s"]:format(coords))) end
    if guide and idx and self.GetUpcomingSteps and type(guide.steps) == "table" then
        local ok, list = pcall(self.GetUpcomingSteps, self, guide, idx + 1, 1)
        local nextStep = ok and type(list) == "table" and list[1] and guide.steps[list[1]]
        local said = nextStep and self.DescribeStep and self:DescribeStep(nextStep)
        if said then Add(Sentence(L["Then: %s"]:format(Speech.Plain(said)))) end
    end
    local head = table.concat(parts, " ")
    local note = Speech.Plain(self.GetStepNote and self:GetStepNote(step, guide, idx) or step.note or "")
    if note ~= "" and not head:find(note, 1, true) then head = head .. (head ~= "" and " " or "") .. Sentence(note) end
    return head ~= "" and head or nil
end

-- What's read for a step: its plain line, cut at a sentence end.
function Speech:TextFor(step, idx, guide)
    if type(step) ~= "table" then return nil end
    local text = Engine:StepPlainLine(step, idx, guide) or ""
    local x=Engine.ConnectedTrip and Engine.ConnectedTrip.expedition
    text = self.Shorten(x and x:Safe(text,step) or text)
    return text ~= "" and text or nil
end

-- Read the current step now (/ag speak, the "Read the step aloud" key).
function Speech:ReadNow()
    if Engine.RemasterStyle and Engine.RemasterStyle.Announce then return Engine.RemasterStyle:Announce("step") end
    local step, idx, guide = Engine:GetActiveStep()
    local text = self:TextFor(step, idx, guide)
    if not (text and self:Say(text)) then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["nothing to read, or this game client has no text-to-speech."])
        return false
    end
    return true
end

local function Voice()
    if C_TTSSettings and C_TTSSettings.GetVoiceOptionID and Enum and Enum.TtsVoiceType then
        local ok, id = pcall(C_TTSSettings.GetVoiceOptionID, Enum.TtsVoiceType.Standard)
        id = ok and Engine.Plain(id) or nil
        if id then return id end
    end
    if C_VoiceChat and C_VoiceChat.GetTtsVoices then
        local ok, voices = pcall(C_VoiceChat.GetTtsVoices)
        local id = ok and type(voices) == "table" and voices[1] and Engine.Plain(voices[1].voiceID) or nil
        if id then return id end
    end
    return 0
end

local function Rate()
    if C_TTSSettings and C_TTSSettings.GetSpeechRate then
        local ok, r = pcall(C_TTSSettings.GetSpeechRate)
        r = ok and Engine.Plain(r) or nil
        if r then return r end
    end
    return 0
end

local function Volume()
    if C_TTSSettings and C_TTSSettings.GetSpeechVolume then
        local ok, v = pcall(C_TTSSettings.GetSpeechVolume)
        v = ok and Engine.Plain(v) or nil
        if v then return v end
    end
    return 100
end

-- True when the client took the text.
function Speech:Say(text)
    local x=Engine.ConnectedTrip and Engine.ConnectedTrip.expedition
    if x then text=x:Safe(text) end
    if not text or text == "" then return false end
    if self.Stop then self:Stop()
    elseif C_VoiceChat and C_VoiceChat.StopSpeakingText then pcall(C_VoiceChat.StopSpeakingText) end
    if TextToSpeech_Speak and TextToSpeech_GetSelectedVoice and Enum and Enum.TtsVoiceType then
        local good,id=pcall(TextToSpeech_GetSelectedVoice,Enum.TtsVoiceType.Standard)
        if good then
            local ok,v=pcall(TextToSpeech_Speak,text,id)
            if ok and v~=false then return true end
        end
    end
    if C_VoiceChat and C_VoiceChat.SpeakText then
        local local_ = Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback or 1
        -- Older clients: (voice, text, destination, rate, volume); newer: (voice, text, rate, volume, overlap).
        local ok,v=pcall(C_VoiceChat.SpeakText,Voice(),text,local_,Rate(),Volume())
        if ok then return v~=false end
        ok,v=pcall(C_VoiceChat.SpeakText,Voice(),text,Rate(),Volume(),false)
        if ok and v~=false then return true end
    end
    return false
end

local warned = false
local lastSpoken
function Speech:OnStep(step, idx)
    if not Engine:GetSetting("speakSteps") or not step then
        if self.Stop then self:Stop() end
        lastSpoken=nil;return
    end
    if Engine.InCutscene and Engine:InCutscene() then return end -- Cutscenes.lua
    local key = tostring(idx) .. ":" .. tostring(step)
    if key == lastSpoken then return end
    lastSpoken = key
    if Engine.RemasterStyle and Engine.RemasterStyle.Announce then Engine.RemasterStyle:Announce("step",true);return end
    if not self:Say(self:TextFor(step, idx)) and not warned then
        warned = true
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["this game client has no text-to-speech, so steps can't be read aloud."])
    end
end

Engine:RegisterCallback("STEP_CHANGED", function(_, step, idx) Speech:OnStep(step, idx) end)

Engine:RegisterSlash("speak", function(rest)
    rest = (rest or ""):lower()
    if rest=="stop" and Speech.Stop then Speech:Stop();return end
    if (rest=="focus" or rest=="warning" or rest=="text") and Engine.RemasterStyle then
        local d=Engine.RemasterStyle
        if rest=="text" then Engine:Print(d:Reading("step") or L["No active guide selected."]) else d:Announce(rest) end
        return
    end
    if rest == "on" or rest == "off" then
        Engine:SetSetting("speakSteps", rest == "on")
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (rest == "on" and L["steps will be read aloud."] or L["steps won't be read aloud."]))
        return
    end
    Speech:ReadNow()
end, "read the current step aloud; /ag speak on||off reads each new step")
