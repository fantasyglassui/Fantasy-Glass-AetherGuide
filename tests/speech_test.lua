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
    eq(S:TextFor({ action = "TRAVEL", head = "Go to: Goldshire" }), "Go to: Goldshire", "no note")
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
    eq(said[2], "Go to: Northshire", "its words")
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
