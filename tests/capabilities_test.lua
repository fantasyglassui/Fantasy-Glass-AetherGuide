-- 9.0 (9121): capability negotiation. A feature says what it needs from the
-- client; only a feature whose needs are missing is turned off, and the
-- combat journal stays off where the combat log is closed (secret values).
-- Run from the repo root: lua5.1 tests/capabilities_test.lua
issecretvalue = function() return false end            -- a client with secret values
CombatLogGetCurrentEventInfo = function() end
C_VoiceChat = nil
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
C_Traits = { GetNodeInfo = function() end }
GetTalentInfo, GetNumTalentTabs = nil, nil
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "CombatJournal.lua", "TalentMarks.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide capability negotiation")

test("the client's talent system, combat log and secret values are capabilities", function()
    eq(Engine:Can("secretValues"), true, "secret values")
    eq(Engine:Can("combatLog"), false, "the combat log is closed with secret values")
    eq(Engine:Can("traitTalents"), true, "the newer talent system")
    eq(Engine:Can("classicTalents"), false, "no talent tabs")
end)

test("only the feature that needs a missing call is turned off", function()
    local ran = {}
    Engine:NeedsCapabilities("T_Speaker", { "tts" })
    Engine:NeedsCapabilities("T_Talents", { { "traitTalents", "classicTalents" } })
    Engine:OnGameEvent("T_EVENT", "T_Speaker", function() ran.speaker = true end)
    Engine:OnGameEvent("T_EVENT", "T_Talents", function() ran.talents = true end)
    Engine:OnGameEvent("T_EVENT", "T_Plain", function() ran.plain = true end)
    H.fire("T_EVENT")
    eq(ran.speaker, nil, "no text to speech: off")
    eq(ran.talents, true, "one of the two talent systems is enough")
    eq(ran.plain, true, "a feature without needs runs")
    eq(Engine:FeatureAvailable("T_Speaker"), false, "not available")
    eq(Engine:MissingCapabilities("T_Speaker")[1], "tts", "says what's missing")
    eq(Engine:EnableFeature("T_Speaker"), false, "turning it on can't help")
    local found = false
    for _, r in ipairs(Engine:CapabilityReport()) do if r.owner == "T_Speaker" then found = true end end
    assert(found, "listed for /ag features")
end)

test("a capability that turns up later (an interface part loaded) turns the feature back on", function()
    C_VoiceChat = { SpeakText = function() end }
    Engine:RecheckCapabilities()
    eq(Engine:FeatureAvailable("T_Speaker"), true, "now there")
    eq(Engine.disabledFeatures.T_Speaker, nil, "back on")
    C_VoiceChat = nil
    Engine:RecheckCapabilities()
end)

test("the combat journal stays off where add-ons can't read the combat log", function()
    eq(Engine.CombatJournal:Available(), false, "not available")
    Engine:SetSetting("combatJournal", true)
    eq(Engine.CombatJournal:On(), false, "off whatever the setting says")
    eq(Engine:FeatureAvailable("TalentMarks"), true, "the talent marks still run")
end)

test("/ag features names what this client can't run", function()
    local said = {}
    local print0 = Engine.Print
    Engine.Print = function(_, t) said[#said + 1] = t end
    Engine.slashCommands.features.fn("")
    Engine.Print = print0
    local all = table.concat(said, "\n")
    assert(all:find("CombatJournal can't run in this game client: it has no combatLog.", 1, true), all)
end)

H.done()
