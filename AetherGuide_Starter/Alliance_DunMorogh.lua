-- AetherGuide_Starter/Alliance_DunMorogh.lua
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end

AetherGuide:RegisterGuide({
    id = "starter_alliance_dunmorogh_1_12",
    title = "Dun Morogh (1-12)",
    category = "Starter Zones (Free)",
    faction = "Alliance",
    minLevel = 1,
    maxLevel = 12,
    nextGuideId = "campaign_alliance_westfall_12_20",
    steps = {
        { action = "ACCEPT", questId = 179, zoneMapId = 1426, x = 29.9, y = 71.2, note = "Accept Dwarven Outfitters from Sten Stoutarm in Coldridge Valley." },
        { action = "COMPLETE", questId = 179, zoneMapId = 1426, x = 29.5, y = 74.5, note = "Hunt Ragged Young Wolves for 8 Tough Wolf Meat." },
        { action = "TURNIN", questId = 179, zoneMapId = 1426, x = 29.9, y = 71.2, note = "Return to Sten Stoutarm." },
        { action = "ACCEPT", questId = 3106, zoneMapId = 1426, x = 29.9, y = 71.2, class = "WARRIOR", race = { "Dwarf" }, note = "Warrior: accept Simple Rune from Sten Stoutarm." }, -- class
        { action = "TURNIN", questId = 3106, zoneMapId = 1426, x = 28.8, y = 67.2, class = "WARRIOR", race = { "Dwarf" }, note = "Warrior: turn in Simple Rune to Thran Khorman." }, -- class
        { action = "ACCEPT", questId = 3107, zoneMapId = 1426, x = 29.9, y = 71.2, class = "PALADIN", race = { "Dwarf" }, note = "Paladin: accept Consecrated Rune from Sten Stoutarm." }, -- class
        { action = "TURNIN", questId = 3107, zoneMapId = 1426, x = 28.8, y = 68.3, class = "PALADIN", race = { "Dwarf" }, note = "Paladin: turn in Consecrated Rune to Bromos Grummner." }, -- class
        { action = "ACCEPT", questId = 3108, zoneMapId = 1426, x = 29.9, y = 71.2, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: accept Etched Rune from Sten Stoutarm." }, -- class
        { action = "TURNIN", questId = 3108, zoneMapId = 1426, x = 29.2, y = 67.5, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: turn in Etched Rune to Thorgas Grimson." }, -- class
        { action = "ACCEPT", questId = 3109, zoneMapId = 1426, x = 29.9, y = 71.2, class = "ROGUE", race = { "Dwarf" }, note = "Rogue: accept Encrypted Rune from Sten Stoutarm." }, -- class
        { action = "TURNIN", questId = 3109, zoneMapId = 1426, x = 28.4, y = 67.5, class = "ROGUE", race = { "Dwarf" }, note = "Rogue: turn in Encrypted Rune to Solm Hargrin." }, -- class
        { action = "ACCEPT", questId = 3110, zoneMapId = 1426, x = 29.9, y = 71.2, class = "PRIEST", race = { "Dwarf" }, note = "Priest: accept Hallowed Rune from Sten Stoutarm." }, -- class
        { action = "TURNIN", questId = 3110, zoneMapId = 1426, x = 28.6, y = 66.4, class = "PRIEST", race = { "Dwarf" }, note = "Priest: turn in Hallowed Rune to Branstock Khalder." }, -- class
        { action = "ACCEPT", questId = 3112, zoneMapId = 1426, x = 29.9, y = 71.2, class = "WARRIOR", race = { "Gnome" }, note = "Warrior: accept Simple Memorandum from Sten Stoutarm." }, -- class
        { action = "TURNIN", questId = 3112, zoneMapId = 1426, x = 28.8, y = 67.2, class = "WARRIOR", race = { "Gnome" }, note = "Warrior: turn in Simple Memorandum to Thran Khorman." }, -- class
        { action = "ACCEPT", questId = 3113, zoneMapId = 1426, x = 29.9, y = 71.2, class = "ROGUE", race = { "Gnome" }, note = "Rogue: accept Encrypted Memorandum from Sten Stoutarm." }, -- class
        { action = "TURNIN", questId = 3113, zoneMapId = 1426, x = 28.4, y = 67.5, class = "ROGUE", race = { "Gnome" }, note = "Rogue: turn in Encrypted Memorandum to Solm Hargrin." }, -- class
        { action = "ACCEPT", questId = 3114, zoneMapId = 1426, x = 29.9, y = 71.2, class = "MAGE", race = { "Gnome" }, note = "Mage: accept Glyphic Memorandum from Sten Stoutarm." }, -- class
        { action = "TURNIN", questId = 3114, zoneMapId = 1426, x = 28.7, y = 66.4, class = "MAGE", race = { "Gnome" }, note = "Mage: turn in Glyphic Memorandum to Marryk Nurribit." }, -- class
        { action = "ACCEPT", questId = 3115, zoneMapId = 1426, x = 29.9, y = 71.2, class = "WARLOCK", race = { "Gnome" }, note = "Warlock: accept Tainted Memorandum from Sten Stoutarm." }, -- class
        { action = "TURNIN", questId = 3115, zoneMapId = 1426, x = 28.6, y = 66.1, class = "WARLOCK", race = { "Gnome" }, note = "Warlock: turn in Tainted Memorandum to Alamar Grimm." }, -- class
        { action = "ACCEPT", questId = 233, zoneMapId = 1426, x = 29.9, y = 71.2, note = "Accept Coldridge Valley Mail Delivery." },
        { action = "ACCEPT", questId = 170, zoneMapId = 1426, x = 29.7, y = 71.2, note = "Accept A New Threat from Balir Frosthammer." },
        { action = "ACCEPT", questId = 1599, zoneMapId = 1426, x = 28.6, y = 66.1, class = "WARLOCK", note = "Warlock: accept Beginnings from Alamar Grimm." }, -- class
        { action = "COMPLETE", questId = 1599, zoneMapId = 1426, x = 29.7, y = 81.4, class = "WARLOCK", note = "Warlock: Beginnings: Collect Feather Charm from Frostmane Novice." }, -- class
        { action = "TURNIN", questId = 1599, zoneMapId = 1426, x = 28.6, y = 66.1, class = "WARLOCK", note = "Warlock: turn in Beginnings to Alamar Grimm." }, -- class
        { action = "COMPLETE", questId = 170, zoneMapId = 1426, x = 31.2, y = 76.5, note = "Slay Rockjaw Troggs and Burly Rockjaw Troggs." },
        { action = "TURNIN", questId = 170, zoneMapId = 1426, x = 28.7, y = 67.8, note = "Turn in A New Threat to Balir Frosthammer." },
        { action = "TURNIN", questId = 233, zoneMapId = 1426, x = 22.6, y = 71.4, note = "Deliver the mail to Talin Keeneye at the western camp." },
        { action = "ACCEPT", questId = 234, zoneMapId = 1426, x = 22.6, y = 71.4, note = "Accept Coldridge Valley Mail Delivery (Part 2)." },
        { action = "ACCEPT", questId = 183, zoneMapId = 1426, x = 22.6, y = 71.4, note = "Accept The Boar Hunter from Talin Keeneye." },
        { action = "COMPLETE", questId = 183, zoneMapId = 1426, x = 24.5, y = 74.0, note = "Hunt Small Crag Boars around the western ridge." },
        { action = "TURNIN", questId = 183, zoneMapId = 1426, x = 22.6, y = 71.4, note = "Return to Talin Keeneye." },
        { action = "TURNIN", questId = 234, zoneMapId = 1426, x = 25.1, y = 75.7, note = "Speak with Grelin Whitebeard at the southern camp." },
        { action = "ACCEPT", questId = 182, zoneMapId = 1426, x = 25.1, y = 75.7, note = "Accept The Troll Cave." },
        { action = "COMPLETE", questId = 182, zoneMapId = 1426, x = 26.8, y = 79.5, note = "Defeat Frostmane Troll Whelps south of the camp." },
        { action = "TURNIN", questId = 182, zoneMapId = 1426, x = 25.1, y = 75.7, note = "Return to Grelin Whitebeard." },
        { action = "ACCEPT", questId = 218, zoneMapId = 1426, x = 25.1, y = 75.7, note = "Accept The Stolen Journal." },
        { action = "COMPLETE", questId = 218, zoneMapId = 1426, x = 30.5, y = 80.1, note = "Enter the Frostmane cave and defeat Grik'nir the Cold for the journal." },
        { action = "TURNIN", questId = 218, zoneMapId = 1426, x = 25.1, y = 75.7, note = "Return Grelin Whitebeard's Journal." },
        { action = "ACCEPT", questId = 282, zoneMapId = 1426, x = 25.1, y = 75.7, note = "Accept Senir's Observations." },
        { action = "TURNIN", questId = 282, zoneMapId = 1426, x = 33.5, y = 71.8, note = "Speak with Mountaineer Thalos at the tunnel entrance." },
        { action = "ACCEPT", questId = 420, zoneMapId = 1426, x = 33.5, y = 71.8, note = "Accept Senir's Observations (Part 2)." },
        { action = "ACCEPT", questId = 2160, zoneMapId = 1426, x = 33.8, y = 72.2, note = "Accept Supplies to Tannok from Hands Springsprocket." },
        { action = "TURNIN", questId = 420, zoneMapId = 1426, x = 46.7, y = 53.8, note = "Follow the road northeast to Kharanos and speak with Senir Whitebeard." },
        { action = "TURNIN", questId = 2160, zoneMapId = 1426, x = 47.2, y = 52.2, note = "Deliver supplies to Innkeeper Belm inside Thunderbrew Distillery." },
        { action = "ACCEPT", questId = 384, zoneMapId = 1426, x = 46.8, y = 52.4, note = "Accept Beer Basted Boar Ribs from Ragnar Thunderbrew." },
        { action = "ACCEPT", questId = 400, zoneMapId = 1426, x = 46.0, y = 51.7, note = "Accept Tools for Steelgrill from Tharek Blackstone." },
        { action = "ACCEPT", questId = 317, zoneMapId = 1426, x = 49.4, y = 48.4, note = "Accept Stocking Jetsteam from Pilot Bellowfiz." },
        { action = "TURNIN", questId = 400, zoneMapId = 1426, x = 50.4, y = 49.1, note = "Deliver tools to Beldin Steelgrill at Steelgrill's Depot." },
        { action = "COMPLETE", questId = 317, zoneMapId = 1426, x = 48.5, y = 44.2, note = "Hunt Crag Boars and Bears for Chunk of Boar Meat and Thick Bear Fur." },
        { action = "COMPLETE", questId = 384, zoneMapId = 1426, x = 48.5, y = 44.2, note = "Collect 6 Crag Boar Ribs and buy Rhapsody Malt from Innkeeper Belm." },
        { action = "TURNIN", questId = 317, zoneMapId = 1426, x = 49.4, y = 48.4, note = "Return to Pilot Bellowfiz." },
        { action = "TURNIN", questId = 384, zoneMapId = 1426, x = 46.8, y = 52.4, note = "Turn in Beer Basted Boar Ribs to Ragnar Thunderbrew." },
        { action = "ACCEPT", questId = 312, zoneMapId = 1426, x = 34.6, y = 51.6, note = "Head west to Tundra MacGrann and accept Tundra MacGrann's Stolen Stash." },
        { action = "COMPLETE", questId = 312, zoneMapId = 1426, x = 38.5, y = 53.9, note = "Sneak or fight past Old Icebeard to loot MacGrann's Meat Locker." },
        { action = "ACCEPT", questId = 5626, zoneMapId = 1426, x = 28.6, y = 66.4, class = "PRIEST", race = { "Dwarf" }, note = "Priest: accept In Favor of the Light from Branstock Khalder." }, -- class
        { action = "TURNIN", questId = 5626, zoneMapId = 1426, x = 47.3, y = 52.2, class = "PRIEST", race = { "Dwarf" }, note = "Priest: turn in In Favor of the Light to Maxan Anvol." }, -- class
        { action = "ACCEPT", questId = 5625, zoneMapId = 1426, x = 47.3, y = 52.2, class = "PRIEST", race = { "Dwarf" }, note = "Priest: accept Garments of the Light from Maxan Anvol." }, -- class
        { action = "COMPLETE", questId = 5625, zoneMapId = 1426, x = 45.8, y = 54.6, class = "PRIEST", race = { "Dwarf" }, note = "Priest: Garments of the Light: Heal and fortify Mountaineer Dolf." }, -- class
        { action = "TURNIN", questId = 5625, zoneMapId = 1426, x = 47.3, y = 52.2, class = "PRIEST", race = { "Dwarf" }, note = "Priest: turn in Garments of the Light to Maxan Anvol." }, -- class
        { action = "TURNIN", questId = 312, zoneMapId = 1426, x = 34.6, y = 51.6, note = "Return the stash to Tundra MacGrann." },
        { action = "ACCEPT", questId = 419, zoneMapId = 1426, x = 83.8, y = 39.2, note = "Travel east to Amberstill Ranch and continue to Pilot Stonebeard." },
        { action = "TURNIN", questId = 419, zoneMapId = 1426, x = 79.7, y = 36.2, note = "Examine the Dwarven Corpse in the ravine to the northwest." },
        { action = "ACCEPT", questId = 417, zoneMapId = 1426, x = 79.7, y = 36.2, note = "Accept A Pilot's Revenge." },
        { action = "COMPLETE", questId = 417, zoneMapId = 1426, x = 78.5, y = 37.6, note = "Defeat Mangeclaw to recover the Mangy Claw." },
        { action = "TURNIN", questId = 417, zoneMapId = 1426, x = 83.8, y = 39.2, note = "Return to Pilot Stonebeard before heading east into Loch Modan." },
        { action = "ACCEPT", questId = 1679, zoneMapId = 1426, x = 47.4, y = 52.6, class = "WARRIOR", note = "Warrior: accept Muren Stormpike from Granis Swiftaxe." }, -- class
        { action = "TURNIN", questId = 1679, zoneMapId = 1455, x = 70.8, y = 90.3, class = "WARRIOR", note = "Warrior: turn in Muren Stormpike to Muren Stormpike." }, -- class
        { action = "ACCEPT", questId = 1879, zoneMapId = 1426, x = 47.5, y = 52.1, class = "MAGE", race = { "Gnome" }, note = "Mage: accept Speak with Bink from Magis Sparkmantle." }, -- class
        { action = "TURNIN", questId = 1879, zoneMapId = 1455, x = 27.2, y = 8.3, class = "MAGE", race = { "Gnome" }, note = "Mage: turn in Speak with Bink to Bink." }, -- class
        { action = "ACCEPT", questId = 2218, zoneMapId = 1426, x = 47.6, y = 52.6, class = "ROGUE", note = "Rogue: accept Road to Salvation from Hogral Bakkan." }, -- class
        { action = "TURNIN", questId = 2218, zoneMapId = 1455, x = 52.0, y = 14.8, class = "ROGUE", note = "Rogue: turn in Road to Salvation to Hulfdan Blackbeard." }, -- class
        { action = "ACCEPT", questId = 6064, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: accept Taming the Beast from Grif Wildheart." }, -- class
        { action = "COMPLETE", questId = 6064, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6064, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: turn in Taming the Beast to Grif Wildheart." }, -- class
        { action = "ACCEPT", questId = 6074, zoneMapId = 1426, x = 29.2, y = 67.5, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: accept The Hunter's Path from Thorgas Grimson." }, -- class
        { action = "TURNIN", questId = 6074, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: turn in The Hunter's Path to Grif Wildheart." }, -- class
        { action = "ACCEPT", questId = 6075, zoneMapId = 1455, x = 69.9, y = 82.9, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: accept The Hunter's Path from Regnus Thundergranite." }, -- class
        { action = "TURNIN", questId = 6075, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: turn in The Hunter's Path to Grif Wildheart." }, -- class
        { action = "ACCEPT", questId = 2997, zoneMapId = 1426, x = 47.6, y = 52.1, class = "PALADIN", race = { "Dwarf" }, note = "Paladin: accept Tome of Divinity from Azar Stronghammer." }, -- class
        { action = "TURNIN", questId = 2997, zoneMapId = 1455, x = 27.6, y = 12.2, class = "PALADIN", race = { "Dwarf" }, note = "Paladin: turn in Tome of Divinity to Tiza Battleforge." }, -- class
        { action = "ACCEPT", questId = 2999, zoneMapId = 1455, x = 23.1, y = 6.1, class = "PALADIN", race = { "Dwarf" }, note = "Paladin: accept Tome of Divinity from Brandur Ironhammer." }, -- class
        { action = "TURNIN", questId = 2999, zoneMapId = 1455, x = 27.6, y = 12.2, class = "PALADIN", race = { "Dwarf" }, note = "Paladin: turn in Tome of Divinity to Tiza Battleforge." }, -- class
        { action = "ACCEPT", questId = 1678, zoneMapId = 1455, x = 70.8, y = 90.3, class = "WARRIOR", note = "Warrior: accept Vejrek from Muren Stormpike." }, -- class
        { action = "COMPLETE", questId = 1678, zoneMapId = 1426, x = 27.8, y = 58.0, class = "WARRIOR", note = "Warrior: Vejrek: Collect Vejrek's Head from Vejrek." }, -- class
        { action = "TURNIN", questId = 1678, zoneMapId = 1455, x = 70.8, y = 90.3, class = "WARRIOR", note = "Warrior: turn in Vejrek to Muren Stormpike." }, -- class
        { action = "ACCEPT", questId = 1880, zoneMapId = 1455, x = 27.2, y = 8.3, class = "MAGE", race = { "Gnome" }, note = "Mage: accept Mage-tastic Gizmonitor from Bink." }, -- class
        { action = "COMPLETE", questId = 1880, zoneMapId = 1426, x = 27.7, y = 36.4, class = "MAGE", race = { "Gnome" }, note = "Mage: Mage-tastic Gizmonitor: Collect Mage-tastic Gizmonitor from Bink's Toolbox." }, -- class
        { action = "TURNIN", questId = 1880, zoneMapId = 1455, x = 27.2, y = 8.3, class = "MAGE", race = { "Gnome" }, note = "Mage: turn in Mage-tastic Gizmonitor to Bink." }, -- class
        { action = "ACCEPT", questId = 2238, zoneMapId = 1455, x = 52.0, y = 14.8, class = "ROGUE", note = "Rogue: accept Simple Subterfugin' from Hulfdan Blackbeard." }, -- class
        { action = "TURNIN", questId = 2238, zoneMapId = 1426, x = 25.2, y = 44.5, class = "ROGUE", note = "Rogue: turn in Simple Subterfugin' to Onin MacHammar." }, -- class
        { action = "ACCEPT", questId = 6084, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: accept Taming the Beast from Grif Wildheart." }, -- class
        { action = "COMPLETE", questId = 6084, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6084, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: turn in Taming the Beast to Grif Wildheart." }, -- class
        { action = "ACCEPT", questId = 1680, zoneMapId = 1455, x = 70.8, y = 90.3, class = "WARRIOR", note = "Warrior: accept Tormus Deepforge from Muren Stormpike." }, -- class
        { action = "TURNIN", questId = 1680, zoneMapId = 1455, x = 48.6, y = 42.5, class = "WARRIOR", note = "Warrior: turn in Tormus Deepforge to Tormus Deepforge." }, -- class
        { action = "ACCEPT", questId = 2239, zoneMapId = 1426, x = 25.2, y = 44.5, class = "ROGUE", note = "Rogue: accept Onin's Report from Onin MacHammar." }, -- class
        { action = "TURNIN", questId = 2239, zoneMapId = 1455, x = 52.0, y = 14.8, class = "ROGUE", note = "Rogue: turn in Onin's Report to Hulfdan Blackbeard." }, -- class
        { action = "ACCEPT", questId = 6085, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: accept Taming the Beast from Grif Wildheart." }, -- class
        { action = "COMPLETE", questId = 6085, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6085, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: turn in Taming the Beast to Grif Wildheart." }, -- class
        { action = "ACCEPT", questId = 1681, zoneMapId = 1455, x = 48.6, y = 42.5, class = "WARRIOR", note = "Warrior: accept Ironband's Compound from Tormus Deepforge." }, -- class
        { action = "COMPLETE", questId = 1681, zoneMapId = 1426, x = 78.0, y = 62.2, class = "WARRIOR", note = "Warrior: Ironband's Compound: Collect Umbral Ore from Ironband's Strongbox." }, -- class
        { action = "TURNIN", questId = 1681, zoneMapId = 1455, x = 48.6, y = 42.5, class = "WARRIOR", note = "Warrior: turn in Ironband's Compound to Tormus Deepforge." }, -- class
        { action = "ACCEPT", questId = 6086, zoneMapId = 1426, x = 45.8, y = 53.0, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: accept Training the Beast from Grif Wildheart." }, -- class
        { action = "TURNIN", questId = 6086, zoneMapId = 1455, x = 70.9, y = 85.8, class = "HUNTER", race = { "Dwarf" }, note = "Hunter: turn in Training the Beast to Belia Thundergranite." }, -- class
        { action = "ACCEPT", questId = 1682, zoneMapId = 1455, x = 48.6, y = 42.5, class = "WARRIOR", note = "Warrior: accept Grey Iron Weapons from Tormus Deepforge." }, -- class
        { action = "TURNIN", questId = 1682, zoneMapId = 1455, x = 48.6, y = 42.5, class = "WARRIOR", note = "Warrior: turn in Grey Iron Weapons to Tormus Deepforge." }, -- class
    }
})
