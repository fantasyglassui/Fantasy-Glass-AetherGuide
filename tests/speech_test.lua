-- Steps read aloud (Speech.lua).
-- Run from the repo root: lua5.1 tests/speech_test.lua
local H = dofile("tests/harness.lua")({ "Speech.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local S = Engine.Speech
print("Speech tests")

local said = {}
C_VoiceChat = { SpeakText = function(voice, text, dest, rate, volume) said[#said + 1] = text end,
    GetTtsVoices = function() return { { voiceID = 3 } } end }
Engine.DescribeStep = function(_, step) return step.head end

test("plain text: colours, textures and links out", function()
    eq(S.Plain("|cffffd966Kill|r 8 |TInterface\\Icons\\x:0|t |Hitem:1|h[Linen]|h  now"), "Kill 8 [Linen] now", "plain")
end)

test("long notes are cut at a sentence end", function()
    local long = ("Walk east along the road. "):rep(20)
    local cut = S.Shorten(long, 100)
    eq(#cut <= 100, true, "within the limit")
    eq(cut:sub(-1), ".", "ends at a sentence")
end)

test("a step reads as its headline, then its note", function()
    local step = { action = "ACCEPT", head = "Accept: The Fargodeep Mine", note = "From |cffffd966Marshal Dughan|r." }
    eq(S:TextFor(step), "Accept: The Fargodeep Mine. From Marshal Dughan.", "spoken text")
    eq(S:TextFor({ action = "TRAVEL", head = "Go to: Goldshire" }), "Go to: Goldshire.", "no note")
end)

test("off by default; turned on, each new step is read once", function()
    said = {}
    local step = { action = "TRAVEL", head = "Go to: Goldshire" }
    S:OnStep(step, 1)
    eq(#said, 0, "off by default")
    Engine:SetSetting("speakSteps", true)
    S:OnStep(step, 1)
    S:OnStep(step, 1)
    eq(#said, 1, "read once")
    S:OnStep({ action = "TRAVEL", head = "Go to: Northshire" }, 2)
    eq(#said, 2, "the next step is read")
    eq(said[2], "Go to: Northshire.", "its words")
end)

test("a client without text-to-speech: one notice, then quiet", function()
    local saved = C_VoiceChat
    C_VoiceChat = nil
    local out = {}
    local realPrint = print
    print = function(s) out[#out + 1] = s end
    S:OnStep({ action = "TRAVEL", head = "A" }, 10)
    S:OnStep({ action = "TRAVEL", head = "B" }, 11)
    print = realPrint
    eq(#out, 1, "said once")
    C_VoiceChat = saved
    Engine:SetSetting("speakSteps", false)
end)

-- 10.0 (10-706): one plain line per step for text-to-speech and screen readers.
test("10-706 the step's plain line: objective, NPC, zone and coordinates, the next step, then the note", function()
    local first = { action = "TURNIN", head = "Turn in: |cffffd966Goldtooth|r", questId = 87, zoneMapId = 1429, x = 34.5, y = 84.2,
        note = "|TInterface\\x:0|t Hand it to her." }
    local second = { action = "ACCEPT", head = "Accept: Kobold Candles" }
    local guide = { id = "speak_g", steps = { first, second } }
    local mapInfo = C_Map.GetMapInfo
    C_Map.GetMapInfo = function(id) return id == 1429 and { name = "Elwynn Forest" } or nil end
    Engine.ConceptA = { StepNpc = function(step) return step.questId == 87 and "Auntie Bernice Stonefield" or nil end }
    local upcoming = Engine.GetUpcomingSteps
    Engine.GetUpcomingSteps = function(_, g, from, n) return g == guide and from == 2 and { 2 } or {} end
    local line = Engine:StepPlainLine(first, 1, guide)
    eq(line, "Turn in: Goldtooth. NPC: Auntie Bernice Stonefield. In Elwynn Forest at 34.5, 84.2. Then: Accept: Kobold Candles. Hand it to her.", "line")
    assert(not line:find("|", 1, true), "no codes")
    eq(Engine:StepPlainLine({ action = "TRAVEL", head = "Go to: the hill", x = 0.5, y = 0.25, coordUnit = "normalized" }),
        "Go to: the hill. At 50.0, 25.0.", "coordinates without a known zone")
    eq(S:TextFor(first, 1, guide), line, "what's read")
    C_Map.GetMapInfo, Engine.ConceptA, Engine.GetUpcomingSteps = mapInfo, nil, upcoming
end)

test("10-706 read on demand (/ag speak and the key) even while reading each step is off", function()
    said = {}
    eq(Engine:GetSetting("speakSteps"), false, "off by default")
    local step = { action = "TRAVEL", head = "Go to: Goldshire" }
    local active = Engine.GetActiveStep
    Engine.GetActiveStep = function() return step, 1, { id = "g", steps = { step } } end
    eq(S:ReadNow(), true, "read")
    eq(said[#said], "Go to: Goldshire.", "the line")
    Engine.slashCommands.speak.fn("", "speak")
    eq(#said, 2, "/ag speak")
    Engine.GetActiveStep = active
end)

test("the newer client form is tried when the older one fails", function()
    said = {}
    C_VoiceChat.SpeakText = function(voice, text, a, b, c)
        if type(c) ~= "boolean" then error("bad args") end
        said[#said + 1] = text
    end
    eq(S:Say("hello"), true, "spoken")
    eq(said[1], "hello", "newer form")
end)

H.done()
