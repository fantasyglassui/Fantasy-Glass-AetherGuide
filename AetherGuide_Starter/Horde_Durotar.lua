-- AetherGuide_Starter/Horde_Durotar.lua
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end

AetherGuide:RegisterGuide({
    id = "starter_horde_durotar_1_12",
    title = "Durotar (1-12)",
    category = "Starter Zones (Free)",
    faction = "Horde",
    minLevel = 1,
    maxLevel = 12,
    nextGuideId = "campaign_horde_barrens_12_20",
    steps = {
        { action = "ACCEPT", questId = 4641, zoneMapId = 1411, x = 43.3, y = 68.5, note = "Accept Your Place In The World from Kaltunk in the Valley of Trials." },
        { action = "TURNIN", questId = 4641, zoneMapId = 1411, x = 42.1, y = 68.4, note = "Speak with Gornek inside the den." },
        { action = "ACCEPT", questId = 788, zoneMapId = 1411, x = 42.1, y = 68.4, note = "Accept Cutting Teeth." },
        { action = "ACCEPT", questId = 790, zoneMapId = 1411, x = 40.6, y = 62.6, note = "Accept Sarkoth from Hana'zua to the northwest." },
        { action = "COMPLETE", questId = 790, zoneMapId = 1411, x = 40.6, y = 67.1, note = "Climb the ridge south of Hana'zua and defeat Sarkoth." },
        { action = "TURNIN", questId = 790, zoneMapId = 1411, x = 40.6, y = 62.6, note = "Return Sarkoth's Mangled Claw to Hana'zua." },
        { action = "ACCEPT", questId = 804, zoneMapId = 1411, x = 40.6, y = 62.6, note = "Accept Sarkoth (Part 2)." },
        { action = "COMPLETE", questId = 788, zoneMapId = 1411, x = 44.2, y = 64.5, note = "Slay 10 Mottled Boars in the Valley of Trials." },
        { action = "TURNIN", questId = 788, zoneMapId = 1411, x = 42.1, y = 68.4, note = "Return to Gornek." },
        { action = "ACCEPT", questId = 2383, zoneMapId = 1411, x = 42.1, y = 68.3, class = "WARRIOR", race = { "Orc" }, note = "Warrior: accept Simple Parchment from Gornek." }, -- class
        { action = "TURNIN", questId = 2383, zoneMapId = 1411, x = 42.9, y = 69.4, class = "WARRIOR", race = { "Orc" }, note = "Warrior: turn in Simple Parchment to Frang." }, -- class
        { action = "ACCEPT", questId = 3065, zoneMapId = 1411, x = 42.1, y = 68.3, class = "WARRIOR", race = { "Troll" }, note = "Warrior: accept Simple Tablet from Gornek." }, -- class
        { action = "TURNIN", questId = 3065, zoneMapId = 1411, x = 42.9, y = 69.4, class = "WARRIOR", race = { "Troll" }, note = "Warrior: turn in Simple Tablet to Frang." }, -- class
        { action = "ACCEPT", questId = 3082, zoneMapId = 1411, x = 42.1, y = 68.3, class = "HUNTER", race = { "Troll" }, note = "Hunter: accept Etched Tablet from Gornek." }, -- class
        { action = "TURNIN", questId = 3082, zoneMapId = 1411, x = 42.8, y = 69.3, class = "HUNTER", race = { "Troll" }, note = "Hunter: turn in Etched Tablet to Jen'shan." }, -- class
        { action = "ACCEPT", questId = 3083, zoneMapId = 1411, x = 42.1, y = 68.3, class = "ROGUE", race = { "Troll" }, note = "Rogue: accept Encrypted Tablet from Gornek." }, -- class
        { action = "TURNIN", questId = 3083, zoneMapId = 1411, x = 41.3, y = 68.0, class = "ROGUE", race = { "Troll" }, note = "Rogue: turn in Encrypted Tablet to Rwag." }, -- class
        { action = "ACCEPT", questId = 3084, zoneMapId = 1411, x = 42.1, y = 68.3, class = "SHAMAN", race = { "Troll" }, note = "Shaman: accept Rune-Inscribed Tablet from Gornek." }, -- class
        { action = "TURNIN", questId = 3084, zoneMapId = 1411, x = 42.4, y = 69.0, class = "SHAMAN", race = { "Troll" }, note = "Shaman: turn in Rune-Inscribed Tablet to Shikrik." }, -- class
        { action = "ACCEPT", questId = 3085, zoneMapId = 1411, x = 42.1, y = 68.3, class = "PRIEST", race = { "Troll" }, note = "Priest: accept Hallowed Tablet from Gornek." }, -- class
        { action = "TURNIN", questId = 3085, zoneMapId = 1411, x = 42.4, y = 68.8, class = "PRIEST", race = { "Troll" }, note = "Priest: turn in Hallowed Tablet to Ken'jai." }, -- class
        { action = "ACCEPT", questId = 3086, zoneMapId = 1411, x = 42.1, y = 68.3, class = "MAGE", race = { "Troll" }, note = "Mage: accept Glyphic Tablet from Gornek." }, -- class
        { action = "TURNIN", questId = 3086, zoneMapId = 1411, x = 42.5, y = 69.0, class = "MAGE", race = { "Troll" }, note = "Mage: turn in Glyphic Tablet to Mai'ah." }, -- class
        { action = "ACCEPT", questId = 3087, zoneMapId = 1411, x = 42.1, y = 68.3, class = "HUNTER", race = { "Orc" }, note = "Hunter: accept Etched Parchment from Gornek." }, -- class
        { action = "TURNIN", questId = 3087, zoneMapId = 1411, x = 42.8, y = 69.3, class = "HUNTER", race = { "Orc" }, note = "Hunter: turn in Etched Parchment to Jen'shan." }, -- class
        { action = "ACCEPT", questId = 3088, zoneMapId = 1411, x = 42.1, y = 68.3, class = "ROGUE", race = { "Orc" }, note = "Rogue: accept Encrypted Parchment from Gornek." }, -- class
        { action = "TURNIN", questId = 3088, zoneMapId = 1411, x = 41.3, y = 68.0, class = "ROGUE", race = { "Orc" }, note = "Rogue: turn in Encrypted Parchment to Rwag." }, -- class
        { action = "ACCEPT", questId = 3089, zoneMapId = 1411, x = 42.1, y = 68.3, class = "SHAMAN", race = { "Orc" }, note = "Shaman: accept Rune-Inscribed Parchment from Gornek." }, -- class
        { action = "TURNIN", questId = 3089, zoneMapId = 1411, x = 42.4, y = 69.0, class = "SHAMAN", race = { "Orc" }, note = "Shaman: turn in Rune-Inscribed Parchment to Shikrik." }, -- class
        { action = "ACCEPT", questId = 3090, zoneMapId = 1411, x = 42.1, y = 68.3, class = "WARLOCK", note = "Warlock: accept Tainted Parchment from Gornek." }, -- class
        { action = "TURNIN", questId = 3090, zoneMapId = 1411, x = 40.6, y = 68.5, class = "WARLOCK", note = "Warlock: turn in Tainted Parchment to Nartok." }, -- class
        { action = "TURNIN", questId = 804, zoneMapId = 1411, x = 42.1, y = 68.4, note = "Turn in Sarkoth (Part 2)." },
        { action = "ACCEPT", questId = 789, zoneMapId = 1411, x = 42.1, y = 68.4, note = "Accept Sting of the Scorpid." },
        { action = "ACCEPT", questId = 4402, zoneMapId = 1411, x = 42.6, y = 67.3, note = "Accept Galgar's Cactus Apple Surprise." },
        { action = "ACCEPT", questId = 792, zoneMapId = 1411, x = 42.8, y = 69.1, note = "Accept Vile Familiars from Zuretha Fargaze." },
        { action = "ACCEPT", questId = 1485, zoneMapId = 1411, x = 42.6, y = 69.0, class = "WARLOCK", note = "Warlock: accept Vile Familiars from Ruzan." }, -- class
        { action = "COMPLETE", questId = 1485, zoneMapId = 1411, x = 44.4, y = 55.5, class = "WARLOCK", note = "Warlock: Vile Familiars: Collect Vile Familiar Head from Vile Familiar." }, -- class
        { action = "TURNIN", questId = 1485, zoneMapId = 1411, x = 42.6, y = 69.0, class = "WARLOCK", note = "Warlock: turn in Vile Familiars to Ruzan." }, -- class
        { action = "ACCEPT", questId = 792, zoneMapId = 1411, x = 42.9, y = 69.2, class = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "DRUID" }, note = "Warrior/Paladin/Hunter/Rogue/Priest/Shaman/Mage/Druid: accept Vile Familiars from Zureetha Fargaze." }, -- class
        { action = "COMPLETE", questId = 792, zoneMapId = 1411, x = 44.4, y = 55.5, class = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "DRUID" }, note = "Warrior/Paladin/Hunter/Rogue/Priest/Shaman/Mage/Druid: Vile Familiars: Kill Vile Familiar." }, -- class
        { action = "TURNIN", questId = 792, zoneMapId = 1411, x = 42.9, y = 69.2, class = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "DRUID" }, note = "Warrior/Paladin/Hunter/Rogue/Priest/Shaman/Mage/Druid: turn in Vile Familiars to Zureetha Fargaze." }, -- class
        { action = "ACCEPT", questId = 1499, zoneMapId = 1411, x = 42.6, y = 69.0, class = "WARLOCK", note = "Warlock: accept Vile Familiars from Ruzan." }, -- class
        { action = "TURNIN", questId = 1499, zoneMapId = 1411, x = 42.9, y = 69.2, class = "WARLOCK", note = "Warlock: turn in Vile Familiars to Zureetha Fargaze." }, -- class
        { action = "COMPLETE", questId = 789, zoneMapId = 1411, x = 46.5, y = 62.0, note = "Collect 10 Scorpid Worker Tails and 10 Cactus Apples." },
        { action = "COMPLETE", questId = 4402, zoneMapId = 1411, x = 46.5, y = 62.0, note = "Finish gathering 10 Cactus Apples." },
        { action = "COMPLETE", questId = 792, zoneMapId = 1411, x = 45.2, y = 56.5, note = "Defeat 12 Vile Familiars outside the Burning Blade Coven." },
        { action = "TURNIN", questId = 4402, zoneMapId = 1411, x = 42.6, y = 67.3, note = "Return to Galgar." },
        { action = "TURNIN", questId = 789, zoneMapId = 1411, x = 42.1, y = 68.4, note = "Turn in Sting of the Scorpid to Gornek." },
        { action = "TURNIN", questId = 792, zoneMapId = 1411, x = 42.8, y = 69.1, note = "Turn in Vile Familiars to Zuretha Fargaze." },
        { action = "ACCEPT", questId = 1516, zoneMapId = 1411, x = 42.4, y = 69.2, class = "SHAMAN", note = "Shaman: accept Call of Earth from Canaga Earthcaller." }, -- class
        { action = "COMPLETE", questId = 1516, zoneMapId = 1411, x = 44.0, y = 53.9, class = "SHAMAN", note = "Shaman: Call of Earth: Collect Felstalker Hoof from Felstalker." }, -- class
        { action = "TURNIN", questId = 1516, zoneMapId = 1411, x = 42.4, y = 69.2, class = "SHAMAN", note = "Shaman: turn in Call of Earth to Canaga Earthcaller." }, -- class
        { action = "ACCEPT", questId = 1517, zoneMapId = 1411, x = 42.4, y = 69.2, class = "SHAMAN", note = "Shaman: accept Call of Earth from Canaga Earthcaller." }, -- class
        { action = "TURNIN", questId = 1517, zoneMapId = 1411, x = 44.0, y = 76.2, class = "SHAMAN", note = "Shaman: turn in Call of Earth to Minor Manifestation of Earth." }, -- class
        { action = "ACCEPT", questId = 1518, zoneMapId = 1411, x = 44.0, y = 76.2, class = "SHAMAN", note = "Shaman: accept Call of Earth from Minor Manifestation of Earth." }, -- class
        { action = "TURNIN", questId = 1518, zoneMapId = 1411, x = 42.4, y = 69.2, class = "SHAMAN", note = "Shaman: turn in Call of Earth to Canaga Earthcaller." }, -- class
        { action = "ACCEPT", questId = 794, zoneMapId = 1411, x = 42.8, y = 69.1, note = "Accept Burning Blade Medallion." },
        { action = "ACCEPT", questId = 5441, zoneMapId = 1411, x = 44.6, y = 68.7, note = "Accept Lazy Peons from Foreman Thazz'ril." },
        { action = "COMPLETE", questId = 5441, zoneMapId = 1411, x = 45.8, y = 64.5, note = "Use Foreman's Blackjack on 5 sleeping Lazy Peons." },
        { action = "COMPLETE", questId = 794, zoneMapId = 1411, x = 42.7, y = 52.9, note = "Enter the Burning Blade Coven and defeat Yarrog Baneshadow for the medallion." },
        { action = "TURNIN", questId = 5441, zoneMapId = 1411, x = 44.6, y = 68.7, note = "Return to Foreman Thazz'ril." },
        { action = "TURNIN", questId = 794, zoneMapId = 1411, x = 42.8, y = 69.1, note = "Turn in Burning Blade Medallion to Zuretha Fargaze." },
        { action = "ACCEPT", questId = 805, zoneMapId = 1411, x = 42.8, y = 69.1, note = "Accept Report to Sen'jin Village." },
        { action = "ACCEPT", questId = 5649, zoneMapId = 1411, x = 42.4, y = 68.8, class = "PRIEST", race = { "Troll" }, note = "Priest: accept In Favor of Spirituality from Ken'jai." }, -- class
        { action = "TURNIN", questId = 5649, zoneMapId = 1411, x = 54.3, y = 42.9, class = "PRIEST", race = { "Troll" }, note = "Priest: turn in In Favor of Spirituality to Tai'jin." }, -- class
        { action = "ACCEPT", questId = 2161, zoneMapId = 1411, x = 52.1, y = 68.3, note = "Follow the road east out of the valley and accept A Peon's Burden from Ukor." },
        { action = "TURNIN", questId = 805, zoneMapId = 1411, x = 55.9, y = 74.7, note = "Speak with Master Gadrin in Sen'jin Village." },
        { action = "ACCEPT", questId = 808, zoneMapId = 1411, x = 55.9, y = 74.7, note = "Accept Minshina's Skull." },
        { action = "ACCEPT", questId = 823, zoneMapId = 1411, x = 55.9, y = 74.7, note = "Accept Report to Orgnil." },
        { action = "ACCEPT", questId = 817, zoneMapId = 1411, x = 55.9, y = 73.9, note = "Accept Practical Prey from Vel'rin Fang." },
        { action = "TURNIN", questId = 823, zoneMapId = 1411, x = 52.2, y = 43.2, note = "Travel north to Razor Hill and speak with Orgnil Soulscar." },
        { action = "ACCEPT", questId = 5648, zoneMapId = 1411, x = 54.3, y = 42.9, class = "PRIEST", race = { "Troll" }, note = "Priest: accept Garments of Spirituality from Tai'jin." }, -- class
        { action = "COMPLETE", questId = 5648, zoneMapId = 1411, x = 53.1, y = 46.5, class = "PRIEST", race = { "Troll" }, note = "Priest: Garments of Spirituality: Heal and fortify Grunt Kor'ja." }, -- class
        { action = "TURNIN", questId = 5648, zoneMapId = 1411, x = 54.3, y = 42.9, class = "PRIEST", race = { "Troll" }, note = "Priest: turn in Garments of Spirituality to Tai'jin." }, -- class
        { action = "TURNIN", questId = 2161, zoneMapId = 1411, x = 51.5, y = 41.6, note = "Set your Hearthstone at Innkeeper Grosk." },
        { action = "ACCEPT", questId = 784, zoneMapId = 1411, x = 51.9, y = 43.5, note = "Accept Vanquish the Betrayers from Gar'Thok." },
        { action = "ACCEPT", questId = 837, zoneMapId = 1411, x = 51.9, y = 43.5, note = "Accept Encroachment." },
        { action = "COMPLETE", questId = 784, zoneMapId = 1411, x = 58.2, y = 55.4, note = "Assault Tiragarde Keep and defeat Lieutenant Benedict (loot his key for the chest upstairs)." },
        { action = "COMPLETE", questId = 817, zoneMapId = 1411, x = 62.5, y = 76.5, note = "Swim to the Echo Isles and collect 4 Durotar Tiger Fur." },
        { action = "COMPLETE", questId = 808, zoneMapId = 1411, x = 67.5, y = 87.8, note = "Retrieve Minshina's Skull from the ritual circle on the southernmost island." },
        { action = "TURNIN", questId = 817, zoneMapId = 1411, x = 55.9, y = 73.9, note = "Return to Vel'rin Fang in Sen'jin Village." },
        { action = "TURNIN", questId = 808, zoneMapId = 1411, x = 55.9, y = 74.7, note = "Return Minshina's Skull to Master Gadrin." },
        { action = "COMPLETE", questId = 837, zoneMapId = 1411, x = 46.5, y = 48.2, note = "Clear Razormane Quilboars west of Razor Hill." },
        { action = "TURNIN", questId = 784, zoneMapId = 1411, x = 51.9, y = 43.5, note = "Turn in Vanquish the Betrayers to Gar'Thok." },
        { action = "TURNIN", questId = 837, zoneMapId = 1411, x = 51.9, y = 43.5, note = "Turn in Encroachment before heading west into The Barrens." },
        { action = "ACCEPT", questId = 1506, zoneMapId = 1411, x = 54.4, y = 41.3, class = "WARLOCK", note = "Warlock: accept Gan'rul's Summons from Ophek." }, -- class
        { action = "TURNIN", questId = 1506, zoneMapId = 1454, x = 48.2, y = 45.3, class = "WARLOCK", note = "Warlock: turn in Gan'rul's Summons to Gan'rul Bloodeye." }, -- class
        { action = "ACCEPT", questId = 1859, zoneMapId = 1411, x = 52.0, y = 43.7, class = "ROGUE", race = { "Orc" }, note = "Rogue: accept Therzok from Kaplak." }, -- class
        { action = "TURNIN", questId = 1859, zoneMapId = 1454, x = 42.7, y = 53.5, class = "ROGUE", race = { "Orc" }, note = "Rogue: turn in Therzok to Therzok." }, -- class
        { action = "ACCEPT", questId = 1883, zoneMapId = 1454, x = 39.2, y = 86.3, class = "MAGE", race = { "Troll" }, note = "Mage: accept Speak with Un'thuwa from Uthel'nay." }, -- class
        { action = "TURNIN", questId = 1883, zoneMapId = 1411, x = 56.3, y = 75.1, class = "MAGE", race = { "Troll" }, note = "Mage: turn in Speak with Un'thuwa to Un'Thuwa." }, -- class
        { action = "ACCEPT", questId = 5652, zoneMapId = 1454, x = 35.6, y = 87.8, class = "PRIEST", race = { "Troll" }, note = "Priest: accept Hex of Weakness from Ur'kyo." }, -- class
        { action = "TURNIN", questId = 5652, zoneMapId = 1454, x = 35.6, y = 87.8, class = "PRIEST", race = { "Troll" }, note = "Priest: turn in Hex of Weakness to Ur'kyo." }, -- class
        { action = "ACCEPT", questId = 5655, zoneMapId = 1411, x = 54.3, y = 42.9, class = "PRIEST", race = { "Troll" }, note = "Priest: accept Hex of Weakness from Tai'jin." }, -- class
        { action = "TURNIN", questId = 5655, zoneMapId = 1454, x = 35.6, y = 87.8, class = "PRIEST", race = { "Troll" }, note = "Priest: turn in Hex of Weakness to Ur'kyo." }, -- class
        { action = "ACCEPT", questId = 5657, zoneMapId = 1411, x = 42.4, y = 68.8, class = "PRIEST", race = { "Troll" }, note = "Priest: accept Hex of Weakness from Ken'jai." }, -- class
        { action = "TURNIN", questId = 5657, zoneMapId = 1454, x = 35.6, y = 87.8, class = "PRIEST", race = { "Troll" }, note = "Priest: turn in Hex of Weakness to Ur'kyo." }, -- class
        { action = "ACCEPT", questId = 6062, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: accept Taming the Beast from Thotar." }, -- class
        { action = "COMPLETE", questId = 6062, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6062, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: turn in Taming the Beast to Thotar." }, -- class
        { action = "ACCEPT", questId = 6068, zoneMapId = 1411, x = 42.8, y = 69.3, class = "HUNTER", note = "Hunter: accept The Hunter's Path from Jen'shan." }, -- class
        { action = "TURNIN", questId = 6068, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: turn in The Hunter's Path to Thotar." }, -- class
        { action = "ACCEPT", questId = 6069, zoneMapId = 1454, x = 68.0, y = 17.8, class = "HUNTER", note = "Hunter: accept The Hunter's Path from Sian'dur." }, -- class
        { action = "TURNIN", questId = 6069, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: turn in The Hunter's Path to Thotar." }, -- class
        { action = "ACCEPT", questId = 6070, zoneMapId = 1454, x = 68.0, y = 17.8, class = "HUNTER", note = "Hunter: accept The Hunter's Path from Sian'dur." }, -- class
        { action = "TURNIN", questId = 6070, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: turn in The Hunter's Path to Thotar." }, -- class
        { action = "ACCEPT", questId = 1501, zoneMapId = 1454, x = 48.2, y = 45.3, class = "WARLOCK", note = "Warlock: accept Creature of the Void from Gan'rul Bloodeye." }, -- class
        { action = "COMPLETE", questId = 1501, zoneMapId = 1411, x = 51.6, y = 9.8, class = "WARLOCK", note = "Warlock: Creature of the Void: Collect Tablet of Verga from Burning Blade Stash." }, -- class
        { action = "TURNIN", questId = 1501, zoneMapId = 1454, x = 48.2, y = 45.3, class = "WARLOCK", note = "Warlock: turn in Creature of the Void to Gan'rul Bloodeye." }, -- class
        { action = "ACCEPT", questId = 1884, zoneMapId = 1411, x = 56.3, y = 75.1, class = "MAGE", race = { "Troll" }, note = "Mage: accept Ju-Ju Heaps from Un'Thuwa." }, -- class
        { action = "COMPLETE", questId = 1884, zoneMapId = 1411, x = 67.8, y = 84.3, class = "MAGE", race = { "Troll" }, note = "Mage: Ju-Ju Heaps: Ju-Ju Heaps Destroyed." }, -- class
        { action = "TURNIN", questId = 1884, zoneMapId = 1411, x = 56.3, y = 75.1, class = "MAGE", race = { "Troll" }, note = "Mage: turn in Ju-Ju Heaps to Un'Thuwa." }, -- class
        { action = "ACCEPT", questId = 6083, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: accept Taming the Beast from Thotar." }, -- class
        { action = "COMPLETE", questId = 6083, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6083, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: turn in Taming the Beast to Thotar." }, -- class
        { action = "ACCEPT", questId = 1504, zoneMapId = 1454, x = 48.2, y = 45.3, class = "WARLOCK", note = "Warlock: accept The Binding from Gan'rul Bloodeye." }, -- class
        { action = "COMPLETE", questId = 1504, zoneMapId = 1454, x = 48.2, y = 45.3, class = "WARLOCK", note = "Warlock: The Binding: Kill Summoned Voidwalker." }, -- class
        { action = "TURNIN", questId = 1504, zoneMapId = 1454, x = 48.2, y = 45.3, class = "WARLOCK", note = "Warlock: turn in The Binding to Gan'rul Bloodeye." }, -- class
        { action = "ACCEPT", questId = 6082, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: accept Taming the Beast from Thotar." }, -- class
        { action = "COMPLETE", questId = 6082, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6082, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: turn in Taming the Beast to Thotar." }, -- class
        { action = "ACCEPT", questId = 6081, zoneMapId = 1411, x = 51.9, y = 43.5, class = "HUNTER", note = "Hunter: accept Training the Beast from Thotar." }, -- class
        { action = "TURNIN", questId = 6081, zoneMapId = 1454, x = 66.0, y = 18.5, class = "HUNTER", note = "Hunter: turn in Training the Beast to Ormak Grimshot." }, -- class
    }
})
