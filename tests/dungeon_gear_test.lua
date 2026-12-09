-- Leveling gear by dungeon and the loot wishlist.
-- Run from the repo root: lua5.1 tests/dungeon_gear_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Session.lua", "DungeonData.lua", "DungeonGear.lua" })
local test, eq, Engine, fire = H.test, H.eq, H.Engine, H.fire
local DG, DD = Engine.DungeonGear, Engine.DungeonData
print("AetherGuide dungeon gear and wishlist")

AetherGuideCharDB = AetherGuideCharDB or {}
Engine:RegisterGuide({ id = "wt_dm", title = "Deadmines", kind = "walkthrough", dungeon = "The Deadmines", instanceId = 36,
    minLevel = 15, maxLevel = 21, bosses = { { name = "Rhahk'Zor", npcId = 644 }, { name = "Edwin VanCleef", npcId = 639 } },
    steps = { H.at("TRAVEL", { note = "In." }) } })
Engine:RegisterGuide({ id = "wt_strat", title = "Stratholme", kind = "walkthrough", dungeon = "Stratholme", instanceId = 329,
    minLevel = 55, maxLevel = 60, bosses = { { name = "Baron Rivendare", npcId = 10440 } }, steps = { H.at("TRAVEL") } })
AetherGuide.DungeonExtras = {
    items = {
        [872] = { 3, 18, 17, 2, 1, -1 },        -- two-hander, any class
        [5193] = { 3, 17, 16, 4, 0, -1 },       -- cloak
        [10399] = { 2, 19, 5, 4, 2, 8 },        -- rogue-only chest
        [13340] = { 3, 58, 16, 4, 0, -1 },      -- Stratholme cloak
    },
    loot = {
        [36] = { { npc = 644, name = "Rhahk'Zor", items = { 872 } }, { npc = 639, name = "Edwin VanCleef", items = { 5193, 10399 } } },
        [329] = { { npc = 10440, name = "Baron Rivendare", items = { 13340 } } },
    },
}

test("class masks and item kinds", function()
    eq(DG.ClassMayUse({ 3, 18, 17, 2, 1, -1 }, "WARRIOR"), true, "any class")
    eq(DG.ClassMayUse({ 2, 19, 5, 4, 2, 8 }, "WARRIOR"), false, "rogue only")
    eq(DG.ClassMayUse({ 2, 19, 5, 4, 2, 8 }, "ROGUE"), true, "rogue")
    eq(DG.ClassMayUse({ 1, 19, 5, 4, 2, -1 }, "ROGUE"), false, "grey")
    eq(DG.ClassMayUse({ 2, 0, 0, 9, 3, -1 }, "ROGUE"), false, "a recipe")
end)

test("only dungeons near your level, items you could wear soon", function()
    local c = DG:Candidates(17, "WARRIOR")
    eq(c[329], nil, "Stratholme is too high")
    eq(#c[36], 2, "the two-hander and the cloak, not the rogue chest")
    eq(DG:Candidates(40, "WARRIOR")[36], nil, "too low at 40")
end)

test("best upgrade per slot and the ranking", function()
    local gains = { [872] = { slot = 16, gain = 0.5, wearable = false, reqLevel = 18 }, [5193] = { slot = 15, gain = 0.2, wearable = true } }
    local best, total = DG.BestPerSlot({ { 872, 644 }, { 5193, 639 } }, function(id) return gains[id] end)
    eq(#best, 2, "two slots"); eq(best[1].id, 872, "biggest first"); eq(math.floor(total * 10 + 0.5), 7, "summed")
    local ranked = DG:Rank(17, function(id) return gains[id] end)
    eq(ranked[1].iid, 36, "Deadmines")
end)

test("wishlist: auto picks, note line, tooltip, drop and loot", function()
    local gains = { [872] = { slot = 16, gain = 0.5 }, [5193] = { slot = 15, gain = 0.2 } }
    eq(DG:Auto(17, function(id) return gains[id] end), 2, "two added")
    eq(DG:IsWished(872), true, "two-hander")
    eq(#DG:InDungeon(36), 2, "both in the Deadmines")
    eq(DG:TooltipLine("|cff0070dd|Hitem:872::|h[Rockslicer]|h|r"):find("Rhahk'Zor in The Deadmines", 1, true) ~= nil, true, "tooltip names the boss")
    eq(DG:Seen("|Hitem:872::|h[Rockslicer]|h"), true, "called out")
    eq(DG:Seen("|Hitem:872::|h[Rockslicer]|h"), false, "only once a loot window")
    LOOT_ITEM_SELF = "You receive loot: %s."
    fire("CHAT_MSG_LOOT", "You receive loot: |Hitem:872::|h[Rockslicer]|h.")
    eq(DG:IsWished(872), false, "looted: off the list")
    DG:Add(13340)
    eq(AetherGuideCharDB.lootWishlist[13340].iid, 329, "added by hand, with its dungeon")
    eq(DG.ItemId("13340"), 13340, "an ID"); eq(DG.ItemId("|Hitem:5193:0|h"), 5193, "a link")
end)

test("commands run", function()
    for _, a in ipairs({ "", "20", "60" }) do assert(pcall(Engine.slashCommands.dungeongear.fn, a), "dungeongear " .. a) end
    for _, a in ipairs({ "", "auto", "add 5193", "remove 5193", "add", "clear" }) do assert(pcall(Engine.slashCommands.wishlist.fn, a), "wishlist " .. a) end
    for _, a in ipairs({ "", "tank", "dps", "nope" }) do assert(pcall(Engine.slashCommands.role.fn, a), "role " .. a) end
    eq(DD:Role(), "damage", "dps is damage")
end)

H.done()
