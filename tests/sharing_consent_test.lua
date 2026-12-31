-- 11.0 sharing consent (SharingConsent.lua): a sharing feature sends only
-- after the player turns it on in this session. A value loaded from the
-- saves at login grants nothing until it is turned on again or confirmed
-- (/ag sharing confirm); a choice keeps working after the group changes; and
-- turning it off stops it. Checked for dungeon progress, duo sync, group
-- play, the guild board and rare sightings, with the mentor's whispers,
-- version checks and the confirm command.
-- Run from the repo root: lua5.1 tests/sharing_consent_test.lua
local now = 1000
function GetTime() return now end
function time() return 5000000 end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
function IsInGroup(cat) if cat == 2 then return false end return true end
local party = { "Anna" }
function GetNumSubgroupMembers() return #party end
function UnitExists() return true end
function UnitName(unit)
    if unit == "player" then return "Me" end
    local i = tonumber((unit or ""):match("^party(%d)$"))
    return i and party[i] or nil
end
function Ambiguate(name) return (name:gsub("%-Realm$", ""):gsub("%-Forever$", "")) end
local fighting = false
function InCombatLockdown() return fighting end
function UnitAffectingCombat() return fighting end
local guildName = "Sky Riders"
function IsInGuild() return guildName ~= nil end
function GetGuildInfo() return guildName end
function GetRealmName() return "Forever" end
local roster = {
    { "Me-Forever", "Officer", 1, 20, "Warrior", "Elwynn", "", "", true, 0, "WARRIOR" },
    { "Anna-Forever", "Guild Master", 0, 42, "Mage", "Duskwood", "", "", true, 0, "MAGE" },
}
function GetNumGuildMembers() return #roster end
function GetGuildRosterInfo(i) return unpack(roster[i]) end
local friends = { { name = "Cid", connected = true } }
C_FriendList = { GetNumFriends = function() return #friends end, GetFriendInfoByIndex = function(i) return friends[i] end,
    GetFriendInfo = function(name) for _, f in ipairs(friends) do if f.name == name then return f end end end }
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel, target)
        sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = target }
    end,
}
local where = { inside = true, iid = 36 }
IsInInstance = function() return where.inside, where.inside and "party" or "none" end
GetInstanceInfo = function() return "The Deadmines", "party", 1, "Normal", 5, 0, false, where.iid end
strsplit = strsplit or function(sep, s)
    local out = {}
    for part in (s .. sep):gmatch("(.-)%" .. sep) do out[#out + 1] = part end
    return unpack(out)
end

-- Saved by an earlier session: every one of these sharing settings shows on.
AetherGuideDB = { lookVersion = 2, optInDone = { dungeonGroupSync = true }, dungeonGroupSync = true,
    duoSyncShare = "on", partySteps = true, guildBoard = true, guildRares = true }
AetherGuideCharDB = {}

local realPrint = print
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteNotice.lua", "Session.lua", "Pace.lua", "Rares.lua",
    "Comms.lua", "SharingConsent.lua", "Party.lua", "Extras.lua", "Walkthrough.lua", "PreRun.lua", "RunHistory.lua", "DungeonData.lua",
    "DungeonLoot.lua", "DungeonGear.lua", "RoleCards.lua", "Social.lua", "GuildBoard.lua", "PackData.lua", "RareWatch.lua",
    "Mentor.lua", "VersionFriends.lua", "DungeonAtlas.lua", "DungeonBriefing.lua", "DungeonSync.lua",
    "QuestState.lua", "BuyList.lua", "DuoSync.lua", "GroupPlay.lua", "StepNotes.lua", "GuildRoutes.lua",
    "ProductSystems.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local SC, Comms = Engine.SharingConsent, Engine.Comms
local Dungeon, Duo, GP, Board, RW = Engine.DungeonSync, Engine.DuoSync, Engine.GroupPlay, Engine.GuildBoard, Engine.RareWatch
realPrint("AetherGuide sharing consent")

local packInstalled = Engine.PackInstalled
Engine.PackInstalled = function(self, pack) if pack == RW.PACK then return true end return packInstalled(self, pack) end

Engine:RegisterGuide({ id = "wt_dm", title = "Deadmines walkthrough", kind = "walkthrough", faction = "Both", dungeon = "The Deadmines",
    instanceId = 36, minLevel = 15, maxLevel = 21, mapIds = { 291 },
    bosses = { { name = "Rhahk'Zor", npcId = 644 }, { name = "Edwin VanCleef", npcId = 639 } },
    steps = { { action = "BOSS", bossIndex = 1, note = "Kill Rhahk'Zor." }, { action = "BOSS", bossIndex = 2, note = "Kill Edwin VanCleef." } } })

local said = {}
local function quiet(fn)
    print = function(s) said[#said + 1] = tostring(s) end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
end
local function of(kind)
    local list = {}
    for _, m in ipairs(sent) do if m.text:match("^" .. kind .. ":") then list[#list + 1] = m end end
    return list
end
local function fresh() sent = {}; Comms:Reset(); now = now + 1000 end

local npc = 100
-- Each feature: its setting, the values for on and off, its kind and a send.
local features = {
    { id = "dungeonSync", name = "dungeon progress", key = "dungeonGroupSync", on = true, off = false, kind = "WK", channel = "PARTY",
      send = function() return Dungeon:SendKills(true) end },
    { id = "duoSync", name = "duo sync", key = "duoSyncShare", on = "on", off = "off", kind = "DY", channel = "PARTY",
      send = function() return Duo:Schedule("h", true) end },
    { id = "partySteps", name = "group play", key = "partySteps", on = true, off = false, kind = "DG", channel = "PARTY",
      send = function() return GP:Schedule("h", true) end },
    { id = "guildBoard", name = "guild board", key = "guildBoard", on = true, off = false, kind = "GB", channel = "GUILD",
      send = function() return Board:SendCard(true) end },
    { id = "rareWatch", name = "rare sightings", key = "guildRares", on = true, off = false, kind = "RW", channel = "GUILD",
      send = function() npc = npc + 1; return RW:Share(npc, true, "Rare " .. npc, nil, now) end },
}
-- Group play's DG is also duo sync's: keep duo sync off while it is checked.
local function sends(f)
    fresh()
    quiet(function() f.send() end)
    return #of(f.kind) > 0
end

test("loaded from the saves alone: every setting shows on, nothing is sent", function()
    for _, f in ipairs(features) do
        eq(Engine:GetSetting(f.key), f.on, f.name .. " shows on")
        eq(SC:Chosen(f.id), false, f.name .. " not chosen this session")
        eq(sends(f), false, f.name .. ": nothing sent")
        eq(Comms:Send(f.kind, "1", f.channel), false, f.name .. ": a direct send is refused too")
    end
    eq(#sent, 0, "nothing went out at all")
    local waiting = table.concat(SC:Waiting(), ",")
    for _, f in ipairs(features) do assert(waiting:find(f.id, 1, true), f.id .. " is listed as waiting: " .. waiting) end
end)

test("/ag sharing lists what waits", function()
    said = {}
    quiet(function() Engine.slashCommands.sharing.fn("") end)
    local all = table.concat(said, "\n")
    assert(all:find("Share dungeon progress with your group", 1, true), all)
    assert(all:find("Guild progress board", 1, true), all)
    eq(#sent, 0, "listing sends nothing")
end)

for _, f in ipairs(features) do
    test(f.name .. ": turning it on sends, a roster change keeps it, off stops it", function()
        if f.id == "partySteps" then quiet(function() Engine:SetSetting("duoSyncShare", "off") end) end
        -- On again while it already shows on: the player's confirmation.
        quiet(function() Engine:SetSetting(f.key, f.on) end)
        eq(SC:Chosen(f.id), true, "chosen")
        eq(sends(f), true, "on: sent")
        eq(of(f.kind)[1].channel, f.channel, "on its channel")
        -- The group changes: the choice still holds for the new group.
        party = { "Anna", "Bo" }
        quiet(function() fire("GROUP_ROSTER_UPDATE") end)
        eq(sends(f), true, "after a roster change: still sent")
        -- Off: nothing more, not even a direct send.
        quiet(function() Engine:SetSetting(f.key, f.off) end)
        eq(SC:Chosen(f.id), false, "not chosen once off")
        eq(sends(f), false, "off: nothing sent")
        eq(Comms:Send(f.kind, "1", f.channel), false, "off: a direct send is refused")
        -- Off, then on: on again.
        quiet(function() Engine:SetSetting(f.key, f.on) end)
        eq(sends(f), true, "off then on: sent")
        party = { "Anna" }
        quiet(function() fire("GROUP_ROSTER_UPDATE") end)
        eq(sends(f), true, "a second roster change: still sent")
        quiet(function() Engine:SetSetting(f.key, f.off) end)
        eq(sends(f), false, "off at the end")
    end)
end

test("a value put back by undo, a workspace or Lite mode grants nothing", function()
    quiet(function() Engine:SetSetting("guildBoard", false); Engine:SetSetting("guildBoard", true, true) end)
    eq(Engine:GetSetting("guildBoard"), true, "shows on")
    eq(SC:Chosen("guildBoard"), false, "not a choice")
    eq(sends(features[4]), false, "nothing sent")
    quiet(function() Engine:SetSetting("guildBoard", false); Engine:SetSetting("guildBoard", true) end)
    quiet(function() Engine.Extras:Undo() end) -- back to off: off still revokes
    eq(Engine:GetSetting("guildBoard"), false, "undone")
    eq(sends(features[4]), false, "undo to off: nothing sent")
end)

test("imported text and rollback points (NotAChoice) turn sharing off, never on", function()
    quiet(function() Engine:SetSetting("guildBoard", true) end)
    eq(SC:Chosen("guildBoard"), true, "chosen")
    quiet(function() SC:NotAChoice(function() Engine:SetSetting("guildBoard", false) end) end)
    eq(SC:Chosen("guildBoard"), false, "off from an import: no longer chosen")
    quiet(function() SC:NotAChoice(function() Engine:SetSetting("guildBoard", true) end) end)
    eq(Engine:GetSetting("guildBoard"), true, "shows on")
    eq(SC:Chosen("guildBoard"), false, "on from an import: not a choice")
    eq(sends(features[4]), false, "nothing sent")
end)

test("/ag sharing confirm turns on what shows on, for this session", function()
    quiet(function()
        Engine:SetSetting("guildBoard", true, true)
        Engine:SetSetting("guildRares", true, true)
    end)
    eq(SC:Chosen("guildBoard") or SC:Chosen("rareWatch"), false, "waiting")
    said = {}
    quiet(function() Engine.slashCommands.sharing.fn("confirm") end)
    assert(table.concat(said, "\n"):find("Sharing on for this session", 1, true), table.concat(said, "\n"))
    eq(SC:Chosen("guildBoard"), true, "board chosen"); eq(SC:Chosen("rareWatch"), true, "rares chosen")
    eq(sends(features[4]), true, "board sends"); eq(sends(features[5]), true, "rares send")
    eq(sends(features[1]), false, "dungeon progress is off: confirm doesn't turn anything on")
end)

test("a message waiting for the old group doesn't go to the new one", function()
    quiet(function() Engine:SetSetting("dungeonGroupSync", true) end)
    fresh()
    fighting = true
    eq(Comms:Send("WQ", "1^36^old", "PARTY"), true, "queued for this group")
    eq(Comms:QueueLength(), 1, "waiting while in combat")
    quiet(function() fire("GROUP_ROSTER_UPDATE") end)
    fighting = false
    quiet(function() Comms:Pump() end)
    for _, m in ipairs(sent) do assert(m.text ~= "WQ:1^36^old", "the old group's message went out") end
    eq(sends(features[1]), true, "a new message goes to the new group")
end)

test("the guild board needs a new choice in a new guild", function()
    quiet(function() Engine:SetSetting("guildBoard", true) end)
    quiet(function() fire("PLAYER_GUILD_UPDATE") end)
    eq(sends(features[4]), true, "same guild: still sent")
    guildName = "Other Guild"
    quiet(function() fire("PLAYER_GUILD_UPDATE") end)
    eq(sends(features[4]), false, "another guild: not sent")
    quiet(function() Engine:SetSetting("guildBoard", true) end)
    eq(sends(features[4]), true, "turned on again there: sent")
    guildName = "Sky Riders"
end)

test("/ag mentor <name> whispers only them, and stop is the last message", function()
    local M = Engine.Mentor
    fresh()
    quiet(function() M:Start("Cid") end)
    eq(#of("MS"), 1, "status whispered"); eq(of("MS")[1].target, "Cid", "to Cid")
    eq(Comms:Send("MS", "x", "WHISPER", "Dee"), false, "nobody else")
    quiet(function() fire("GROUP_ROSTER_UPDATE") end)
    fresh()
    eq(M:SendStatus(), true, "a roster change doesn't end it")
    fresh()
    quiet(function() M:Stop() end)
    eq(#of("MS"), 1, "the stop message went out")
    eq(Comms:Send("MS", "x", "WHISPER", "Cid"), false, "nothing after it")
end)

test("version check: friends are whispered once it's turned on this session", function()
    local VF = Engine.VersionFriends
    -- On by default and never chosen (put back as a workspace would).
    quiet(function() Engine:SetSetting("friendVersions", false); Engine:SetSetting("friendVersions", true, true) end)
    VF.sentGuild, VF.sentTo = nil, {}
    fresh()
    quiet(function() VF:Share() end)
    eq(#of("V"), 0, "default on alone: nothing")
    fresh()
    quiet(function() Engine:SetSetting("friendVersions", true) end) -- turning it on shares at once
    quiet(function() VF:Share() end)
    eq(#of("V"), 2, "guild and Cid, once each")
    eq(of("V")[2].target, "Cid", "whispered to Cid")
    quiet(function() Engine:SetSetting("friendVersions", false) end)
    VF.sentGuild, VF.sentTo = nil, {}
    fresh()
    quiet(function() VF:Share() end)
    eq(#of("V"), 0, "off: nothing")
end)

test("logging out forgets every choice", function()
    quiet(function() Engine:SetSetting("guildRares", true) end)
    eq(sends(features[5]), true, "on")
    quiet(function() fire("PLAYER_LOGOUT") end)
    eq(SC:Chosen("rareWatch"), false, "forgotten")
    eq(sends(features[5]), false, "nothing sent")
end)

test("a refused send says once a session how to confirm", function()
    quiet(function() fire("PLAYER_LOGOUT") end) -- a new session
    said = {}
    quiet(function() Dungeon:SendKills(true); Board:SendCard(true); RW:Share(9999, true, "Rare", nil, now) end)
    local hints = 0
    for _, s in ipairs(said) do if s:find("/ag sharing confirm", 1, true) then hints = hints + 1 end end
    eq(hints, 1, "one hint")
end)

-- The first-run setup and its undo (ProductExperience.lua). Its help pages
-- need the knowledge search, which this test doesn't load.
Engine.RegisterKnowledgeProvider = Engine.RegisterKnowledgeProvider or function() end
for _, file in ipairs({ "ProductHelp.lua", "ProductExperience.lua" }) do assert(loadfile(file))("AetherGuide", {}) end
local PX = Engine.ProductExperience

test("/ag setup undo puts sharing back as it was, but never chooses it", function()
    quiet(function() fire("PLAYER_LOGOUT") end) -- a new session
    quiet(function()
        Engine:SetSetting("duoSyncShare", "off")
        Engine:SetSetting("guildBoard", true); Engine:SetSetting("partySteps", true)
    end)
    eq(SC:Chosen("guildBoard"), true, "board chosen before the setup")
    AetherGuideDB.onboardingUndo = nil
    eq(PX:KeepBeforeSetup(), true, "the setup keeps what was there")
    -- The setup turns both off.
    quiet(function() Engine:SetSetting("guildBoard", false); Engine:SetSetting("partySteps", false) end)
    eq(SC:Chosen("guildBoard"), false, "off in the setup")
    local n
    quiet(function() n = PX:UndoSetup() end)
    assert(n and n >= 2, "settings put back: " .. tostring(n))
    eq(Engine:GetSetting("guildBoard"), true, "board shows on again")
    eq(Engine:GetSetting("partySteps"), true, "group play shows on again")
    eq(SC:Chosen("guildBoard"), false, "board: not a choice")
    eq(SC:Chosen("partySteps"), false, "group play: not a choice")
    eq(sends(features[4]), false, "board: nothing sent")
    eq(sends(features[3]), false, "group play: nothing sent")
    -- /ag sharing lists them, and confirming turns them on.
    local waiting = table.concat(SC:Waiting(), ",")
    assert(waiting:find("guildBoard", 1, true) and waiting:find("partySteps", 1, true), waiting)
    quiet(function() Engine.slashCommands.sharing.fn("confirm") end)
    eq(sends(features[4]), true, "confirmed: board sends")
    quiet(function() Engine:SetSetting("guildBoard", false); Engine:SetSetting("partySteps", false) end)
end)

test("/ag gpush step: an officer's push goes out, though they never touched the receive option", function()
    quiet(function() fire("PLAYER_LOGOUT") end) -- a new session
    eq(Engine:GetSetting("guildPushes"), true, "receiving pushes is on by default")
    eq(SC:Chosen("guildPushes"), false, "never chosen")
    Engine:SelectGuide("wt_dm", 1)
    fresh(); said = {}
    quiet(function() Engine.slashCommands.gpush.fn("step") end)
    eq(#of("GW"), 1, "the step went to the guild")
    eq(of("GW")[1].channel, "GUILD", "on the guild channel")
    assert(table.concat(said, "\n"):find("pushed your step to the guild", 1, true), table.concat(said, "\n"))
    eq(SC:Chosen("guildPushes"), false, "pushing doesn't choose the receive option")
    -- A refused send is not reported as sent.
    local send = Comms.Send
    Comms.Send = function() return false end
    fresh(); said = {}
    quiet(function() Engine.slashCommands.gpush.fn("step") end)
    Comms.Send = send
    local all = table.concat(said, "\n")
    assert(not all:find("pushed your step to the guild", 1, true), "refused, yet reported as pushed: " .. all)
    assert(all:find("couldn't push your step", 1, true), all)
end)

test("/ag groupsync now sends what you asked for, even when the setting only came from the saves", function()
    quiet(function() fire("PLAYER_LOGOUT") end) -- a new session
    eq(SC:Chosen("dungeonGroupSync"), false, "carried over from the saves, not chosen")
    assert(Dungeon:Here(), "inside the test dungeon")
    fresh(); said = {}
    quiet(function() Engine.slashCommands.groupsync.fn("now") end)
    assert(table.concat(said, "\n"):find("Your dungeon progress was sent to your group.", 1, true), table.concat(said, "\n"))
    eq(#of("WK") > 0, true, "the kills went out")
    eq(SC:Chosen("dungeonGroupSync"), false, "asking once doesn't choose the setting")
end)

H.done()
