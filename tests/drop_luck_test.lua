-- Drop luck tracker and rare sightings.
-- Run from the repo root: lua5.1 tests/drop_luck_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Session.lua", "EventCountdown.lua", "DropLuck.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local DL = Engine.DropLuck
print("AetherGuide drop luck")

AetherGuideCharDB, AetherGuideDB = {}, {}
local clock = 100000
time = function() return clock end
local function guid(npc, spawn) return ("Creature-0-1-2-3-%d-%08X"):format(npc, spawn) end

test("pure helpers", function()
    eq(DL.NpcId(guid(1561, 1)), 1561, "npc id"); eq(DL.NpcId("Player-1-0001"), nil, "a player")
    eq(DL.ItemId("|cff1eff00|Hitem:8494::::::::|h[Parrot Cage]|h|r"), 8494, "item id")
    eq(DL.Odds(nil, 10), nil, "no chance, no odds")
    eq(math.floor(DL.Odds(0.01, 100) * 100), 63, "1% over 100 tries")
    eq(DL.ShortestGap({ 0, 10, 1000, 1600 }), 600, "10 seconds is two monsters; 600 is the quickest respawn")
end)

test("steps with luck are tracked when their guide registers", function()
    Engine:RegisterGuide({ id = "pets_test", title = "Pets", steps = {
        { action = "TRAVEL", zoneMapId = 1434, x = 30, y = 20, note = "farm",
          luck = { itemId = 8494, name = "Parrot Cage (Hyacinth Macaw)", mobIds = { 1561, 1562 } } },
        { action = "TRAVEL", zoneMapId = 1434, x = 30, y = 20, note = "rare",
          luck = { itemId = 8499, name = "Tiny Crimson Whelpling", mobIds = { 9999 }, chance = 0.5, rare = true } } } })
    eq(DL.items[8494].name, "Parrot Cage (Hyacinth Macaw)", "tracked"); eq(DL.byMob[1562][1], 8494, "by monster")
end)

test("an attempt per monster you fought that died, once each", function()
    local events = {}
    CombatLogGetCurrentEventInfo = function() return unpack(events) end
    UnitGUID = function(u) return u == "player" and "Player-1-0001" or nil end
    events = { 0, "SWING_DAMAGE", false, "Player-1-0001", "Me", 0, 0, guid(1561, 1), "Pirate" }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
    events = { 0, "UNIT_DIED", false, "", "", 0, 0, guid(1561, 1), "Pirate" }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
    -- A pirate someone else killed doesn't count; looting the same pirate doesn't count twice.
    events = { 0, "UNIT_DIED", false, "", "", 0, 0, guid(1561, 2), "Pirate" }
    fire("COMBAT_LOG_EVENT_UNFILTERED")
    GetNumLootItems = function() return 1 end
    GetLootSourceInfo = function() return guid(1561, 1) end
    fire("LOOT_OPENED")
    eq(AetherGuideCharDB.dropLuck[8494].attempts, 1, "one attempt")
    GetLootSourceInfo = function() return guid(1562, 3) end
    fire("LOOT_OPENED")
    eq(AetherGuideCharDB.dropLuck[8494].attempts, 2, "a looted one counts too")
end)

test("the drop ends the count", function()
    fire("CHAT_MSG_LOOT", "You receive loot: |cff1eff00|Hitem:8494::::::::|h[Parrot Cage]|h|r.")
    eq(AetherGuideCharDB.dropLuck[8494].got, 2, "got it on the second")
    fire("CHAT_MSG_LOOT", "Bob receives loot: |cff1eff00|Hitem:8499::::::::|h[Whelpling]|h|r.")
    eq(AetherGuideCharDB.dropLuck[8499], nil, "someone else's loot isn't yours")
end)

test("rare sightings and the quickest respawn, per account", function()
    DL:Attempt(guid(9999, 1), 9999); clock = clock + 900
    DL:Attempt(guid(9999, 2), 9999)
    eq(#AetherGuideDB.rareSightings[9999].kills, 2, "two kills")
    UnitGUID = function(u) return u == "target" and guid(9999, 3) or nil end
    clock = clock + 60; fire("PLAYER_TARGET_CHANGED")
    eq(AetherGuideDB.rareSightings[9999].seen, clock, "seen")
    local lines = DL:RareLines(DL.items[8499], clock + 60)
    assert(lines[1]:find("15m", 1, true), lines[1])
    assert(DL:Line(DL.items[8499]):find("75%", 1, true), DL:Line(DL.items[8499]))
end)

test("the command", function()
    assert(pcall(Engine.slashCommands.luck.fn, ""), "list")
    assert(pcall(Engine.slashCommands.luck.fn, "whelp"), "one")
    assert(pcall(Engine.slashCommands.luck.fn, "nothing"), "none")
end)

H.done()
