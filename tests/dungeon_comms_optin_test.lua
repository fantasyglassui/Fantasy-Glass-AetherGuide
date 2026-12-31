-- 6.0 final #10: dungeon communication is opt-in. Group sync (DungeonSync.lua)
-- sends nothing and takes nothing in until the player turns it on, Comms.lua
-- enforces that for the sync's message kinds, and a value saved by an older
-- version (when sync was on by default) goes back to off once.
-- v11: SharingConsent.lua (loaded right after Comms.lua, as in the TOC) gates
-- every send, and a member's report is advisory: it shows on the checklist
-- but never ticks off a boss on your own walkthrough.
-- Run from the repo root: lua5.1 tests/dungeon_comms_optin_test.lua
local now = 1000
function GetTime() return now end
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
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { prefix = prefix, text = text, channel = channel } end,
}
local where = { inside = true, iid = 36 }
IsInInstance = function() return where.inside, where.inside and "party" or "none" end
GetInstanceInfo = function() return "The Deadmines", "party", 1, "Normal", 5, 0, false, where.iid end

-- Saved by 5.x/6.0 beta: sync on (the old default), on the account and in a
-- character's own settings.
AetherGuideDB = { dungeonGroupSync = true, lookVersion = 2 }
AetherGuideCharDB = { ownSettings = { dungeonGroupSync = true } }

local realPrint = print
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "RouteNotice.lua", "Session.lua", "Pace.lua",
    "Comms.lua", "SharingConsent.lua", "Party.lua", "Walkthrough.lua", "PreRun.lua", "RunHistory.lua", "DungeonData.lua", "DungeonLoot.lua",
    "DungeonGear.lua", "RoleCards.lua", "DungeonAtlas.lua", "DungeonBriefing.lua", "DungeonSync.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local DS, Comms, WT = Engine.DungeonSync, Engine.Comms, Engine.Walkthrough
realPrint("AetherGuide dungeon communication opt-in")

Engine:RegisterGuide({ id = "wt_dm", title = "Deadmines walkthrough", kind = "walkthrough", faction = "Both", dungeon = "The Deadmines",
    instanceId = 36, minLevel = 15, maxLevel = 21, mapIds = { 291 },
    bosses = { { name = "Rhahk'Zor", npcId = 644 }, { name = "Edwin VanCleef", npcId = 639 } },
    steps = {
        { action = "COMPLETE", questId = 166, zoneMapId = 291, x = 40, y = 50, note = "The Defias Brotherhood." },
        { action = "BOSS", bossIndex = 1, note = "Kill Rhahk'Zor." },
        { action = "BOSS", bossIndex = 2, note = "Kill Edwin VanCleef." },
    } })

local function quiet(fn)
    print = function() end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
end

test("an old saved 'on' migrates to off, once", function()
    eq(AetherGuideDB.dungeonGroupSync, false, "account value reset")
    eq(AetherGuideCharDB.ownSettings.dungeonGroupSync, false, "character's own value reset")
    eq(Engine:GetSetting("dungeonGroupSync"), false, "reads off")
    eq(AetherGuideDB.optInDone.dungeonGroupSync, true, "remembered")
    -- The player turns it on: a later load keeps it on.
    Engine:SetSetting("dungeonGroupSync", true)
    Engine:MigrateMergedSettings(AetherGuideDB, AetherGuideCharDB)
    eq(Engine:GetSetting("dungeonGroupSync"), true, "a choice made after the reset sticks")
    Engine:SetSetting("dungeonGroupSync", false)
end)

test("a 5.0 save (no group sync key, never chosen) and a fresh install load with sync off", function()
    local keep, keepChar = AetherGuideDB, AetherGuideCharDB
    for _, saved in ipairs({ { lookVersion = 2, partySteps = true, seenNews = "5.0" }, false }) do
        AetherGuideDB = saved or nil
        AetherGuideCharDB = saved and { ownSettings = { partySteps = true } } or nil
        H.fire("ADDON_LOADED", "AetherGuide")
        eq(AetherGuideDB.dungeonGroupSync, false, saved and "5.0 upgrade: off" or "fresh install: off")
        eq(Engine:GetSetting("dungeonGroupSync"), false, "reads off")
        eq(AetherGuideDB.optInDone.dungeonGroupSync, true, "migration remembered")
    end
    AetherGuideDB, AetherGuideCharDB = keep, keepChar
end)

test("a new install starts with sync off", function()
    local db, cdb = {}, {}
    Engine:MigrateMergedSettings(db, cdb)
    eq(db.dungeonGroupSync, nil, "nothing saved")
    eq(Engine:GetSettingDef("dungeonGroupSync").default, false, "default off")
end)

test("off: nothing is sent to the group", function()
    sent = {}
    Comms:Reset()
    now = now + 100
    eq(DS:Hello(), false, "no hello")
    eq(DS:SendKills(true), false, "no kills")
    eq(DS:SendQuests(true), false, "no quests")
    -- Even a direct send of a sync kind is refused by Comms.
    eq(Comms:Send("WK", "1^36^1", "PARTY"), false, "Comms refuses the kind")
    eq(Comms:Send("WH", "1^36", "RAID"), false, "Comms refuses the hello")
    eq(#sent, 0, "nothing went out")
    eq(Comms:Allowed("WK"), false, "not allowed")
    eq(Comms:Allowed("S"), true, "other kinds are untouched")
end)

test("off: messages from the group are ignored", function()
    AetherGuideCharDB.walkthroughRuns = {}
    local g = DS:Here()
    assert(g, "inside the Deadmines walkthrough")
    sent = {}
    quiet(function()
        Comms:Receive("AetherGuide", "WK:1^36^2", "PARTY", "Anna")
        Comms:Receive("AetherGuide", "WQ:1^36^166:1", "PARTY", "Anna")
        Comms:Receive("AetherGuide", "WH:1^36", "PARTY", "Anna")
    end)
    eq(WT:IsKilled(g, 2), false, "no kill taken in")
    eq(next(DS.members), nil, "nobody remembered")
    eq(DS:NeedsQuest(166), nil, "no one needs anything")
    eq(DS:Count(), 0, "nobody sharing")
    eq(DS:PanelLine(), nil, "no panel line")
    eq(#sent, 0, "a hello isn't answered")
end)

test("the checklist offers the opt-in, and on means on", function()
    local rows = {}
    Engine.ActivityPages.checklist("checklist:36", rows, function() end)
    local offer
    for _, r in ipairs(rows) do if r.text == "Group sync is off. /ag groupsync on turns it on." then offer = r end end
    assert(offer and offer.onClick, "the checklist says how to turn it on")
    offer.onClick()
    eq(Engine:GetSetting("dungeonGroupSync"), true, "the click turns it on")
    rows = {}
    Engine.ActivityPages.checklist("checklist:36", rows, function() end)
    for _, r in ipairs(rows) do assert(r.text ~= offer.text, "no offer once on") end
    local g = DS:Here()
    quiet(function() Comms:Receive("AetherGuide", "WK:1^36^2", "PARTY", "Anna") end)
    local reports = DS:Reports(g)
    eq(#reports, 1, "on: the kill is heard")
    eq(reports[1].sender, "Anna", "from Anna"); eq(reports[1].index, 2, "Edwin VanCleef")
    eq(WT:IsKilled(g, 2), false, "a report never becomes your own kill")
    eq(DS:Count(), 1, "one member sharing")
    sent = {}
    Comms:Reset()
    now = now + 100
    eq(DS:SendKills(true), true, "on: kills go out")
    eq(#sent, 1, "one message"); eq(sent[1].channel, "PARTY", "to the group")
end)

H.done()
