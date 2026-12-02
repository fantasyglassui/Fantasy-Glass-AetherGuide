-- AetherGuide_Starter/Horde_Tirisfal.lua
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end

AetherGuide:RegisterGuide({
    id = "starter_horde_tirisfal_1_12",
    title = "Tirisfal Glades (1-12)",
    category = "Starter Zones (Free)",
    faction = "Horde",
    minLevel = 1,
    maxLevel = 12,
    nextGuideId = "campaign_horde_silverpine_12_20",
    steps = {
        { action = "ACCEPT", questId = 363, zoneMapId = 1420, x = 30.2, y = 71.7, note = "Accept Rude Awakening from Undertaker Mordo in Deathknell." },
        { action = "TURNIN", questId = 363, zoneMapId = 1420, x = 30.8, y = 66.2, note = "Speak with Shadow Priest Sarvis inside the chapel." },
        { action = "ACCEPT", questId = 1470, zoneMapId = 1420, x = 31.0, y = 66.4, class = "WARLOCK", note = "Warlock: accept Piercing the Veil from Venya Marthand." }, -- class
        { action = "COMPLETE", questId = 1470, zoneMapId = 1420, x = 33.0, y = 61.7, class = "WARLOCK", note = "Warlock: Piercing the Veil: Collect Rattlecage Skull from Rattlecage Skeleton." }, -- class
        { action = "TURNIN", questId = 1470, zoneMapId = 1420, x = 31.0, y = 66.4, class = "WARLOCK", note = "Warlock: turn in Piercing the Veil to Venya Marthand." }, -- class
        { action = "ACCEPT", questId = 364, zoneMapId = 1420, x = 30.8, y = 66.2, note = "Accept The Mindless Ones." },
        { action = "COMPLETE", questId = 364, zoneMapId = 1420, x = 32.5, y = 64.5, note = "Slay 8 Mindless Zombies and 8 Wretched Zombies." },
        { action = "TURNIN", questId = 364, zoneMapId = 1420, x = 30.8, y = 66.2, note = "Return to Shadow Priest Sarvis." },
        { action = "ACCEPT", questId = 3095, zoneMapId = 1420, x = 30.8, y = 66.2, class = "WARRIOR", note = "Warrior: accept Simple Scroll from Shadow Priest Sarvis." }, -- class
        { action = "TURNIN", questId = 3095, zoneMapId = 1420, x = 32.7, y = 65.6, class = "WARRIOR", note = "Warrior: turn in Simple Scroll to Dannal Stern." }, -- class
        { action = "ACCEPT", questId = 3096, zoneMapId = 1420, x = 30.8, y = 66.2, class = "ROGUE", note = "Rogue: accept Encrypted Scroll from Shadow Priest Sarvis." }, -- class
        { action = "TURNIN", questId = 3096, zoneMapId = 1420, x = 32.5, y = 65.7, class = "ROGUE", note = "Rogue: turn in Encrypted Scroll to David Trias." }, -- class
        { action = "ACCEPT", questId = 3097, zoneMapId = 1420, x = 30.8, y = 66.2, class = "PRIEST", note = "Priest: accept Hallowed Scroll from Shadow Priest Sarvis." }, -- class
        { action = "TURNIN", questId = 3097, zoneMapId = 1420, x = 31.1, y = 66.0, class = "PRIEST", note = "Priest: turn in Hallowed Scroll to Dark Cleric Duesten." }, -- class
        { action = "ACCEPT", questId = 3098, zoneMapId = 1420, x = 30.8, y = 66.2, class = "MAGE", note = "Mage: accept Glyphic Scroll from Shadow Priest Sarvis." }, -- class
        { action = "TURNIN", questId = 3098, zoneMapId = 1420, x = 30.9, y = 66.1, class = "MAGE", note = "Mage: turn in Glyphic Scroll to Isabella." }, -- class
        { action = "ACCEPT", questId = 3099, zoneMapId = 1420, x = 30.8, y = 66.2, class = "WARLOCK", note = "Warlock: accept Tainted Scroll from Shadow Priest Sarvis." }, -- class
        { action = "TURNIN", questId = 3099, zoneMapId = 1420, x = 30.9, y = 66.3, class = "WARLOCK", note = "Warlock: turn in Tainted Scroll to Maximillion." }, -- class
        { action = "ACCEPT", questId = 376, zoneMapId = 1420, x = 30.9, y = 66.1, note = "Accept The Damned from Novice Elreth." },
        { action = "ACCEPT", questId = 3901, zoneMapId = 1420, x = 30.8, y = 66.2, note = "Accept Rattling the Rattlecages from Shadow Priest Sarvis." },
        { action = "COMPLETE", questId = 376, zoneMapId = 1420, x = 33.8, y = 61.5, note = "Gather 6 Scavenger Paws and 6 Duskbat Wings." },
        { action = "COMPLETE", questId = 3901, zoneMapId = 1420, x = 33.8, y = 61.5, note = "Slay 12 Rattlecage Skeletons." },
        { action = "TURNIN", questId = 376, zoneMapId = 1420, x = 30.9, y = 66.1, note = "Return to Novice Elreth." },
        { action = "TURNIN", questId = 3901, zoneMapId = 1420, x = 30.8, y = 66.2, note = "Return to Shadow Priest Sarvis." },
        { action = "ACCEPT", questId = 6395, zoneMapId = 1420, x = 30.9, y = 66.1, note = "Accept Marla's Last Wish." },
        { action = "ACCEPT", questId = 380, zoneMapId = 1420, x = 32.2, y = 66.0, note = "Accept Night Web's Hollow from Executor Arren." },
        { action = "COMPLETE", questId = 380, zoneMapId = 1420, x = 27.5, y = 58.5, note = "Slay Young Night Web Spiders and Night Web Spiders northwest of Deathknell." },
        { action = "COMPLETE", questId = 6395, zoneMapId = 1420, x = 36.6, y = 61.6, note = "Defeat Samuel Fipps for his remains, then bury them at Marla's Grave (31.1, 65.1)." },
        { action = "TURNIN", questId = 6395, zoneMapId = 1420, x = 30.9, y = 66.1, note = "Return to Novice Elreth." },
        { action = "TURNIN", questId = 380, zoneMapId = 1420, x = 32.2, y = 66.0, note = "Return to Executor Arren." },
        { action = "ACCEPT", questId = 381, zoneMapId = 1420, x = 32.2, y = 66.0, note = "Accept The Scarlet Crusade." },
        { action = "COMPLETE", questId = 381, zoneMapId = 1420, x = 36.8, y = 67.5, note = "Collect 12 Scarlet Armbands from Scarlet Initiates and Converts." },
        { action = "TURNIN", questId = 381, zoneMapId = 1420, x = 32.2, y = 66.0, note = "Return to Executor Arren." },
        { action = "ACCEPT", questId = 382, zoneMapId = 1420, x = 32.2, y = 66.0, note = "Accept The Red Messenger." },
        { action = "COMPLETE", questId = 382, zoneMapId = 1420, x = 36.5, y = 68.8, note = "Defeat Meven Korgal at the Scarlet camp to loot the Scarlet Crusade Documents." },
        { action = "TURNIN", questId = 382, zoneMapId = 1420, x = 32.2, y = 66.0, note = "Return to Executor Arren." },
        { action = "ACCEPT", questId = 383, zoneMapId = 1420, x = 32.2, y = 66.0, note = "Accept Vital Intelligence." },
        { action = "ACCEPT", questId = 5651, zoneMapId = 1420, x = 31.1, y = 66.0, class = "PRIEST", note = "Priest: accept In Favor of Darkness from Dark Cleric Duesten." }, -- class
        { action = "TURNIN", questId = 5651, zoneMapId = 1420, x = 61.6, y = 52.2, class = "PRIEST", note = "Priest: turn in In Favor of Darkness to Dark Cleric Beryl." }, -- class
        { action = "ACCEPT", questId = 8, zoneMapId = 1420, x = 38.2, y = 56.8, note = "Follow the road east out of Deathknell and accept A Rogue's Deal." },
        { action = "TURNIN", questId = 383, zoneMapId = 1420, x = 60.6, y = 51.8, note = "Travel east to Brill and report to Executor Zygand." },
        { action = "TURNIN", questId = 8, zoneMapId = 1420, x = 61.7, y = 52.0, note = "Set your Hearthstone and turn in A Rogue's Deal at Gallows' End Tavern." },
        { action = "ACCEPT", questId = 5650, zoneMapId = 1420, x = 61.6, y = 52.2, class = "PRIEST", note = "Priest: accept Garments of Darkness from Dark Cleric Beryl." }, -- class
        { action = "COMPLETE", questId = 5650, zoneMapId = 1420, x = 59.2, y = 46.5, class = "PRIEST", note = "Priest: Garments of Darkness: Heal and fortify Deathguard Kel." }, -- class
        { action = "TURNIN", questId = 5650, zoneMapId = 1420, x = 61.6, y = 52.2, class = "PRIEST", note = "Priest: turn in Garments of Darkness to Dark Cleric Beryl." }, -- class
        { action = "ACCEPT", questId = 427, zoneMapId = 1420, x = 60.6, y = 51.8, note = "Accept At War With The Scarlet Crusade from Executor Zygand." },
        { action = "ACCEPT", questId = 367, zoneMapId = 1420, x = 59.5, y = 52.4, note = "Accept A New Plague from Apothecary Johaan." },
        { action = "ACCEPT", questId = 404, zoneMapId = 1420, x = 58.2, y = 51.5, note = "Accept A Putrid Task from Deathguard Dillinger." },
        { action = "COMPLETE", questId = 404, zoneMapId = 1420, x = 54.5, y = 52.5, note = "Collect 7 Putrid Claws from Rotting Dead and Ravaged Corpses west of Brill." },
        { action = "COMPLETE", questId = 367, zoneMapId = 1420, x = 54.5, y = 52.5, note = "Collect 5 Decrepit Darkhound Blood." },
        { action = "COMPLETE", questId = 427, zoneMapId = 1420, x = 32.5, y = 48.5, note = "Slay 10 Scarlet Warriors west of Brill." },
        { action = "TURNIN", questId = 404, zoneMapId = 1420, x = 60.9, y = 52.0, note = "Return to Deathguard Dillinger." },
        { action = "TURNIN", questId = 367, zoneMapId = 1420, x = 59.5, y = 52.4, note = "Return to Apothecary Johaan." },
        { action = "TURNIN", questId = 427, zoneMapId = 1420, x = 60.6, y = 51.8, note = "Return to Executor Zygand before heading south into Silverpine Forest." },
        { action = "ACCEPT", questId = 1478, zoneMapId = 1420, x = 61.6, y = 52.7, class = "WARLOCK", note = "Warlock: accept Halgar's Summons from Ageron Kargal." }, -- class
        { action = "TURNIN", questId = 1478, zoneMapId = 1458, x = 85.1, y = 26.0, class = "WARLOCK", note = "Warlock: turn in Halgar's Summons to Carendin Halgar." }, -- class
        { action = "ACCEPT", questId = 1818, zoneMapId = 1420, x = 61.9, y = 52.5, class = "WARRIOR", note = "Warrior: accept Speak with Dillinger from Austil de Mon." }, -- class
        { action = "TURNIN", questId = 1818, zoneMapId = 1420, x = 58.2, y = 51.5, class = "WARRIOR", note = "Warrior: turn in Speak with Dillinger to Deathguard Dillinger." }, -- class
        { action = "ACCEPT", questId = 1881, zoneMapId = 1420, x = 62.0, y = 52.5, class = "MAGE", note = "Mage: accept Speak with Anastasia from Cain Firesong." }, -- class
        { action = "TURNIN", questId = 1881, zoneMapId = 1458, x = 85.1, y = 10.0, class = "MAGE", note = "Mage: turn in Speak with Anastasia to Anastasia Hartwell." }, -- class
        { action = "ACCEPT", questId = 1885, zoneMapId = 1420, x = 61.8, y = 52.0, class = "ROGUE", note = "Rogue: accept Mennet Carkad from Marion Call." }, -- class
        { action = "TURNIN", questId = 1885, zoneMapId = 1458, x = 83.5, y = 69.1, class = "ROGUE", note = "Rogue: turn in Mennet Carkad to Mennet Carkad." }, -- class
        { action = "ACCEPT", questId = 5658, zoneMapId = 1458, x = 49.1, y = 14.6, class = "PRIEST", note = "Priest: accept Touch of Weakness from Father Lankester." }, -- class
        { action = "TURNIN", questId = 5658, zoneMapId = 1458, x = 49.3, y = 17.1, class = "PRIEST", note = "Priest: turn in Touch of Weakness to Aelthalyste." }, -- class
        { action = "ACCEPT", questId = 5663, zoneMapId = 1420, x = 61.6, y = 52.2, class = "PRIEST", note = "Priest: accept Touch of Weakness from Dark Cleric Beryl." }, -- class
        { action = "TURNIN", questId = 5663, zoneMapId = 1458, x = 49.3, y = 17.1, class = "PRIEST", note = "Priest: turn in Touch of Weakness to Aelthalyste." }, -- class
        { action = "ACCEPT", questId = 1473, zoneMapId = 1458, x = 85.1, y = 26.0, class = "WARLOCK", note = "Warlock: accept Creature of the Void from Carendin Halgar." }, -- class
        { action = "COMPLETE", questId = 1473, zoneMapId = 1420, x = 51.1, y = 67.6, class = "WARLOCK", note = "Warlock: Creature of the Void: Collect Egalin's Grimoire from Perrine's Chest." }, -- class
        { action = "TURNIN", questId = 1473, zoneMapId = 1458, x = 85.1, y = 26.0, class = "WARLOCK", note = "Warlock: turn in Creature of the Void to Carendin Halgar." }, -- class
        { action = "ACCEPT", questId = 1819, zoneMapId = 1420, x = 58.2, y = 51.5, class = "WARRIOR", note = "Warrior: accept Ulag the Cleaver from Deathguard Dillinger." }, -- class
        { action = "COMPLETE", questId = 1819, zoneMapId = 1420, x = 58.2, y = 51.5, class = "WARRIOR", note = "Warrior: Ulag the Cleaver: Kill Ulag the Cleaver." }, -- class
        { action = "TURNIN", questId = 1819, zoneMapId = 1420, x = 58.2, y = 51.5, class = "WARRIOR", note = "Warrior: turn in Ulag the Cleaver to Deathguard Dillinger." }, -- class
        { action = "ACCEPT", questId = 1882, zoneMapId = 1458, x = 85.1, y = 10.0, class = "MAGE", note = "Mage: accept The Balnir Farmstead from Anastasia Hartwell." }, -- class
        { action = "COMPLETE", questId = 1882, zoneMapId = 1420, x = 77.5, y = 61.9, class = "MAGE", note = "Mage: The Balnir Farmstead: Collect Balnir Snapdragons from Balnir Snapdragons." }, -- class
        { action = "TURNIN", questId = 1882, zoneMapId = 1458, x = 85.1, y = 10.0, class = "MAGE", note = "Mage: turn in The Balnir Farmstead to Anastasia Hartwell." }, -- class
        { action = "ACCEPT", questId = 1471, zoneMapId = 1458, x = 85.1, y = 26.0, class = "WARLOCK", note = "Warlock: accept The Binding from Carendin Halgar." }, -- class
        { action = "COMPLETE", questId = 1471, zoneMapId = 1458, x = 85.1, y = 26.0, class = "WARLOCK", note = "Warlock: The Binding: Kill Summoned Voidwalker." }, -- class
        { action = "TURNIN", questId = 1471, zoneMapId = 1458, x = 85.1, y = 26.0, class = "WARLOCK", note = "Warlock: turn in The Binding to Carendin Halgar." }, -- class
        { action = "ACCEPT", questId = 1820, zoneMapId = 1420, x = 58.2, y = 51.5, class = "WARRIOR", note = "Warrior: accept Speak with Coleman from Deathguard Dillinger." }, -- class
        { action = "TURNIN", questId = 1820, zoneMapId = 1420, x = 61.7, y = 52.3, class = "WARRIOR", note = "Warrior: turn in Speak with Coleman to Coleman Farthing." }, -- class
        { action = "ACCEPT", questId = 1821, zoneMapId = 1420, x = 61.7, y = 52.3, class = "WARRIOR", note = "Warrior: accept Agamand Heirlooms from Coleman Farthing." }, -- class
        { action = "COMPLETE", questId = 1821, objective = "Agamand Family Axe", objectiveType = "item", objectiveSlot = 1, zoneMapId = 1420, x = 51.7, y = 25.7, class = "WARRIOR", note = "Warrior: Agamand Heirlooms: Collect Agamand Family Axe from Agamand Weapon Rack." }, -- class
        { action = "COMPLETE", questId = 1821, objective = "Agamand Family Dagger", objectiveType = "item", objectiveSlot = 2, zoneMapId = 1420, x = 51.9, y = 27.1, class = "WARRIOR", note = "Warrior: Agamand Heirlooms: Collect Agamand Family Dagger from Agamand Weapon Rack." }, -- class
        { action = "COMPLETE", questId = 1821, objective = "Agamand Family Mace", objectiveType = "item", objectiveSlot = 3, zoneMapId = 1420, x = 52.7, y = 27.0, class = "WARRIOR", note = "Warrior: Agamand Heirlooms: Collect Agamand Family Mace from Agamand Weapon Rack." }, -- class
        { action = "COMPLETE", questId = 1821, zoneMapId = 1420, x = 52.7, y = 25.9, class = "WARRIOR", note = "Warrior: Agamand Heirlooms: Collect Agamand Family Sword from Agamand Weapon Rack." }, -- class
        { action = "TURNIN", questId = 1821, zoneMapId = 1420, x = 61.7, y = 52.3, class = "WARRIOR", note = "Warrior: turn in Agamand Heirlooms to Coleman Farthing." }, -- class
        { action = "ACCEPT", questId = 1822, zoneMapId = 1420, x = 61.7, y = 52.3, class = "WARRIOR", note = "Warrior: accept Heirloom Weapon from Coleman Farthing." }, -- class
        { action = "TURNIN", questId = 1822, zoneMapId = 1420, x = 61.7, y = 52.3, class = "WARRIOR", note = "Warrior: turn in Heirloom Weapon to Coleman Farthing." }, -- class
    }
})
