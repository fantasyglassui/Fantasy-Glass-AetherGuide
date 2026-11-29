-- AetherGuide_Starter/Alliance_Elwynn.lua
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end

AetherGuide:RegisterGuide({
    id = "starter_alliance_elwynn_1_12",
    title = "Elwynn Forest (1-12)",
    category = "Starter Zones (Free)",
    faction = "Alliance",
    minLevel = 1,
    maxLevel = 12,
    nextGuideId = "campaign_alliance_westfall_12_20",
    steps = {
        { action = "ACCEPT", questId = 783, zoneMapId = 1429, x = 48.1, y = 42.9, note = "Accept A Threat Within from Deputy Willem outside Northshire Abbey." },
        { action = "TURNIN", questId = 783, zoneMapId = 1429, x = 48.9, y = 41.6, note = "Turn in to Marshal McBride inside Northshire Abbey." },
        { action = "ACCEPT", questId = 1598, zoneMapId = 1429, x = 49.9, y = 42.6, class = "WARLOCK", note = "Warlock: accept The Stolen Tome from Drusilla La Salle." }, -- class
        { action = "COMPLETE", questId = 1598, zoneMapId = 1429, x = 56.7, y = 44.0, class = "WARLOCK", note = "Warlock: The Stolen Tome: Collect Powers of the Void from Stolen Books." }, -- class
        { action = "TURNIN", questId = 1598, zoneMapId = 1429, x = 49.9, y = 42.6, class = "WARLOCK", note = "Warlock: turn in The Stolen Tome to Drusilla La Salle." }, -- class
        { action = "ACCEPT", questId = 7, zoneMapId = 1429, x = 48.9, y = 41.6, note = "Accept Kobold Camp Cleanup from Marshal McBride." },
        { action = "ACCEPT", questId = 5261, zoneMapId = 1429, x = 48.1, y = 42.9, note = "Accept Eagan Peltskinner outside the abbey." },
        { action = "TURNIN", questId = 5261, zoneMapId = 1429, x = 48.9, y = 40.1, note = "Speak with Eagan Peltskinner by the north wall." },
        { action = "ACCEPT", questId = 33, zoneMapId = 1429, x = 48.9, y = 40.1, note = "Accept Wolves Across the Border." },
        { action = "COMPLETE", questId = 7, zoneMapId = 1429, x = 50.4, y = 37.8, note = "Slay Kobold Vermin and gather Tough Wolf Meat north of the abbey." },
        { action = "COMPLETE", questId = 33, zoneMapId = 1429, x = 46.5, y = 37.5, note = "Finish collecting 8 Tough Wolf Meat from Timber Wolves." },
        { action = "TURNIN", questId = 33, zoneMapId = 1429, x = 48.9, y = 40.1, note = "Return to Eagan Peltskinner." },
        { action = "TURNIN", questId = 7, zoneMapId = 1429, x = 48.9, y = 41.6, note = "Turn in Kobold Camp Cleanup to Marshal McBride." },
        { action = "ACCEPT", questId = 3100, zoneMapId = 1429, x = 48.9, y = 41.6, class = "WARRIOR", note = "Warrior: accept Simple Letter from Marshal McBride." }, -- class
        { action = "TURNIN", questId = 3100, zoneMapId = 1429, x = 50.2, y = 42.3, class = "WARRIOR", note = "Warrior: turn in Simple Letter to Llane Beshere." }, -- class
        { action = "ACCEPT", questId = 3101, zoneMapId = 1429, x = 48.9, y = 41.6, class = "PALADIN", note = "Paladin: accept Consecrated Letter from Marshal McBride." }, -- class
        { action = "TURNIN", questId = 3101, zoneMapId = 1429, x = 50.4, y = 42.1, class = "PALADIN", note = "Paladin: turn in Consecrated Letter to Brother Sammuel." }, -- class
        { action = "ACCEPT", questId = 3102, zoneMapId = 1429, x = 48.9, y = 41.6, class = "ROGUE", note = "Rogue: accept Encrypted Letter from Marshal McBride." }, -- class
        { action = "TURNIN", questId = 3102, zoneMapId = 1429, x = 50.3, y = 39.9, class = "ROGUE", note = "Rogue: turn in Encrypted Letter to Jorik Kerridan." }, -- class
        { action = "ACCEPT", questId = 3103, zoneMapId = 1429, x = 48.9, y = 41.6, class = "PRIEST", note = "Priest: accept Hallowed Letter from Marshal McBride." }, -- class
        { action = "TURNIN", questId = 3103, zoneMapId = 1429, x = 49.8, y = 39.5, class = "PRIEST", note = "Priest: turn in Hallowed Letter to Priestess Anetta." }, -- class
        { action = "ACCEPT", questId = 3104, zoneMapId = 1429, x = 48.9, y = 41.6, class = "MAGE", note = "Mage: accept Glyphic Letter from Marshal McBride." }, -- class
        { action = "TURNIN", questId = 3104, zoneMapId = 1429, x = 49.7, y = 39.4, class = "MAGE", note = "Mage: turn in Glyphic Letter to Khelden Bremen." }, -- class
        { action = "ACCEPT", questId = 3105, zoneMapId = 1429, x = 48.9, y = 41.6, class = "WARLOCK", note = "Warlock: accept Tainted Letter from Marshal McBride." }, -- class
        { action = "TURNIN", questId = 3105, zoneMapId = 1429, x = 49.9, y = 42.6, class = "WARLOCK", note = "Warlock: turn in Tainted Letter to Drusilla La Salle." }, -- class
        { action = "ACCEPT", questId = 15, zoneMapId = 1429, x = 48.9, y = 41.6, note = "Accept Investigate Echo Ridge." },
        { action = "ACCEPT", questId = 18, zoneMapId = 1429, x = 48.1, y = 42.9, note = "Accept Brotherhood of Thieves from Deputy Willem." },
        { action = "COMPLETE", questId = 15, zoneMapId = 1429, x = 47.6, y = 32.0, note = "Clear Kobold Workers inside and outside Echo Ridge Mine." },
        { action = "COMPLETE", questId = 18, zoneMapId = 1429, x = 54.5, y = 49.2, note = "Eliminate Defias Thugs in the vineyard to the southeast." },
        { action = "TURNIN", questId = 18, zoneMapId = 1429, x = 48.1, y = 42.9, note = "Turn in Brotherhood of Thieves to Deputy Willem." },
        { action = "ACCEPT", questId = 6, zoneMapId = 1429, x = 48.1, y = 42.9, note = "Accept Bounty on Garrick Padfoot." },
        { action = "TURNIN", questId = 15, zoneMapId = 1429, x = 48.9, y = 41.6, note = "Turn in Investigate Echo Ridge to Marshal McBride." },
        { action = "ACCEPT", questId = 21, zoneMapId = 1429, x = 48.9, y = 41.6, note = "Accept Skirmish at Echo Ridge." },
        { action = "COMPLETE", questId = 21, zoneMapId = 1429, x = 49.5, y = 31.2, note = "Defeat Kobold Laborers in Echo Ridge Mine." },
        { action = "COMPLETE", questId = 6, zoneMapId = 1429, x = 57.5, y = 48.2, note = "Defeat Garrick Padfoot at the shack behind the vineyard." },
        { action = "TURNIN", questId = 6, zoneMapId = 1429, x = 48.1, y = 42.9, note = "Turn in Garrick's Head to Deputy Willem." },
        { action = "TURNIN", questId = 21, zoneMapId = 1429, x = 48.9, y = 41.6, note = "Turn in Skirmish at Echo Ridge." },
        { action = "ACCEPT", questId = 54, zoneMapId = 1429, x = 48.9, y = 41.6, note = "Accept Report to Goldshire." },
        { action = "ACCEPT", questId = 2158, zoneMapId = 1429, x = 45.6, y = 47.7, note = "Accept Rest and Relaxation from Falkhaan Isenstrider along the road south." },
        { action = "TURNIN", questId = 54, zoneMapId = 1429, x = 42.1, y = 65.9, note = "Speak with Marshal Dughan in Goldshire." },
        { action = "ACCEPT", questId = 62, zoneMapId = 1429, x = 42.1, y = 65.9, note = "Accept The Fargodeep Mine." },
        { action = "TURNIN", questId = 2158, zoneMapId = 1429, x = 43.8, y = 65.8, note = "Set your Hearthstone at Innkeeper Farley in Lion's Pride Inn." },
        { action = "ACCEPT", questId = 60, zoneMapId = 1429, x = 43.3, y = 65.7, note = "Accept Kobold Candles from William Pestle." },
        { action = "ACCEPT", questId = 47, zoneMapId = 1429, x = 42.2, y = 67.2, note = "Accept Gold Dust Exchange from Remy Two Times." },
        { action = "ACCEPT", questId = 85, zoneMapId = 1429, x = 34.5, y = 84.3, note = "Head southwest to Stonefield Farm and accept Lost Necklace." },
        { action = "TURNIN", questId = 85, zoneMapId = 1429, x = 43.1, y = 89.6, note = "Visit Billy Maclure at the adjacent Maclure Vineyards." },
        { action = "ACCEPT", questId = 88, zoneMapId = 1429, x = 43.2, y = 85.7, note = "Accept Princess Must Die! from Ma Stonefield." },
        { action = "COMPLETE", questId = 62, zoneMapId = 1429, x = 38.1, y = 81.6, note = "Scout through Fargodeep Mine while collecting Large Candles and Gold Dust." },
        { action = "COMPLETE", questId = 60, zoneMapId = 1429, x = 39.5, y = 82.2, note = "Finish gathering 8 Large Candles from Kobolds." },
        { action = "COMPLETE", questId = 47, zoneMapId = 1429, x = 39.5, y = 82.2, note = "Finish gathering 10 Gold Dust." },
        { action = "TURNIN", questId = 62, zoneMapId = 1429, x = 42.1, y = 65.9, note = "Return to Marshal Dughan in Goldshire." },
        { action = "ACCEPT", questId = 76, zoneMapId = 1429, x = 42.1, y = 65.9, note = "Accept The Jasperlode Mine." },
        { action = "TURNIN", questId = 60, zoneMapId = 1429, x = 43.3, y = 65.7, note = "Turn in Kobold Candles to William Pestle." },
        { action = "TURNIN", questId = 47, zoneMapId = 1429, x = 42.2, y = 67.2, note = "Turn in Gold Dust Exchange to Remy Two Times." },
        { action = "COMPLETE", questId = 76, zoneMapId = 1429, x = 61.8, y = 54.0, note = "Travel east to Jasperlode Mine and scout the interior." },
        { action = "ACCEPT", questId = 5623, zoneMapId = 1429, x = 49.8, y = 39.5, class = "PRIEST", note = "Priest: accept In Favor of the Light from Priestess Anetta." }, -- class
        { action = "TURNIN", questId = 5623, zoneMapId = 1429, x = 43.3, y = 65.7, class = "PRIEST", note = "Priest: turn in In Favor of the Light to Priestess Josetta." }, -- class
        { action = "COMPLETE", questId = 88, zoneMapId = 1429, x = 69.8, y = 79.4, note = "Defeat Princess and her Porcine Entourage at Brackwell Pumpkin Patch." },
        { action = "ACCEPT", questId = 35, zoneMapId = 1429, x = 74.0, y = 72.2, note = "Speak with Guard Thomas at the Eastvale bridge." },
        { action = "TURNIN", questId = 35, zoneMapId = 1429, x = 81.4, y = 66.1, note = "Report to Guard Rolf at the river crossing." },
        { action = "ACCEPT", questId = 37, zoneMapId = 1429, x = 81.4, y = 66.1, note = "Accept Find the Lost Guards." },
        { action = "TURNIN", questId = 37, zoneMapId = 1429, x = 72.7, y = 60.3, note = "Examine the remains north of Stone Cairn Lake." },
        { action = "ACCEPT", questId = 45, zoneMapId = 1429, x = 72.7, y = 60.3, note = "Accept Discover Rolf's Fate." },
        { action = "TURNIN", questId = 45, zoneMapId = 1429, x = 79.8, y = 55.5, note = "Investigate the murloc camp at the east shore of Stone Cairn Lake." },
        { action = "ACCEPT", questId = 71, zoneMapId = 1429, x = 79.8, y = 55.5, note = "Accept Report to Thomas." },
        { action = "TURNIN", questId = 71, zoneMapId = 1429, x = 74.0, y = 72.2, note = "Return to Guard Thomas." },
        { action = "ACCEPT", questId = 39, zoneMapId = 1429, x = 74.0, y = 72.2, note = "Accept Deliver Thomas' Report." },
        { action = "TURNIN", questId = 88, zoneMapId = 1429, x = 34.6, y = 84.5, note = "Turn in Brass Collar to Ma Stonefield." },
        { action = "TURNIN", questId = 76, zoneMapId = 1429, x = 42.1, y = 65.9, note = "Turn in The Jasperlode Mine to Marshal Dughan." },
        { action = "ACCEPT", questId = 5624, zoneMapId = 1429, x = 43.3, y = 65.7, class = "PRIEST", note = "Priest: accept Garments of the Light from Priestess Josetta." }, -- class
        { action = "COMPLETE", questId = 5624, zoneMapId = 1429, x = 48.1, y = 68.0, class = "PRIEST", note = "Priest: Garments of the Light: Heal and fortify Guard Roberts." }, -- class
        { action = "TURNIN", questId = 5624, zoneMapId = 1429, x = 43.3, y = 65.7, class = "PRIEST", note = "Priest: turn in Garments of the Light to Priestess Josetta." }, -- class
        { action = "TURNIN", questId = 39, zoneMapId = 1429, x = 42.1, y = 65.9, note = "Turn in Thomas' Report and accept Elmore's Task." },
        { action = "ACCEPT", questId = 109, zoneMapId = 1429, x = 42.1, y = 65.9, note = "Accept Report to Gryan Stoutmantle to prepare for Westfall." },
        { action = "ACCEPT", questId = 1638, zoneMapId = 1429, x = 41.1, y = 65.8, class = "WARRIOR", note = "Warrior: accept A Warrior's Training from Lyria Du Lac." }, -- class
        { action = "TURNIN", questId = 1638, zoneMapId = 1453, x = 77.1, y = 53.3, class = "WARRIOR", note = "Warrior: turn in A Warrior's Training to Harry Burlguard." }, -- class
        { action = "ACCEPT", questId = 1685, zoneMapId = 1429, x = 44.5, y = 66.3, class = "WARLOCK", note = "Warlock: accept Gakin's Summons from Remen Marcot." }, -- class
        { action = "TURNIN", questId = 1685, zoneMapId = 1453, x = 39.2, y = 85.2, class = "WARLOCK", note = "Warlock: turn in Gakin's Summons to Gakin the Darkbinder." }, -- class
        { action = "ACCEPT", questId = 1688, zoneMapId = 1453, x = 39.2, y = 85.2, class = "WARLOCK", note = "Warlock: accept Surena Caledon from Gakin the Darkbinder." }, -- class
        { action = "COMPLETE", questId = 1688, zoneMapId = 1429, x = 71.0, y = 80.8, class = "WARLOCK", note = "Warlock: Surena Caledon: Collect Surena's Choker from Surena Caledon." }, -- class
        { action = "TURNIN", questId = 1688, zoneMapId = 1453, x = 39.2, y = 85.2, class = "WARLOCK", note = "Warlock: turn in Surena Caledon to Gakin the Darkbinder." }, -- class
        { action = "ACCEPT", questId = 1860, zoneMapId = 1429, x = 43.2, y = 66.2, class = "MAGE", note = "Mage: accept Speak with Jennea from Zaldimar Wefhellt." }, -- class
        { action = "TURNIN", questId = 1860, zoneMapId = 1453, x = 49.6, y = 85.8, class = "MAGE", note = "Mage: turn in Speak with Jennea to Jennea Cannon." }, -- class
        { action = "ACCEPT", questId = 2205, zoneMapId = 1429, x = 43.9, y = 65.9, class = "ROGUE", note = "Rogue: accept Seek out SI: 7 from Keryn Sylvius." }, -- class
        { action = "TURNIN", questId = 2205, zoneMapId = 1453, x = 78.3, y = 70.7, class = "ROGUE", note = "Rogue: turn in Seek out SI: 7 to Master Mathias Shaw." }, -- class
        { action = "ACCEPT", questId = 5637, zoneMapId = 1429, x = 43.3, y = 65.7, class = "PRIEST", note = "Priest: accept Desperate Prayer from Priestess Josetta." }, -- class
        { action = "TURNIN", questId = 5637, zoneMapId = 1453, x = 49.5, y = 44.6, class = "PRIEST", note = "Priest: turn in Desperate Prayer to High Priestess Laurena." }, -- class
        { action = "ACCEPT", questId = 5638, zoneMapId = 1453, x = 35.7, y = 63.2, class = "PRIEST", note = "Priest: accept Desperate Prayer from Nara Meideros." }, -- class
        { action = "TURNIN", questId = 5638, zoneMapId = 1453, x = 49.5, y = 44.6, class = "PRIEST", note = "Priest: turn in Desperate Prayer to High Priestess Laurena." }, -- class
        { action = "ACCEPT", questId = 2998, zoneMapId = 1429, x = 41.1, y = 66.0, class = "PALADIN", note = "Paladin: accept Tome of Divinity from Brother Wilhelm." }, -- class
        { action = "TURNIN", questId = 2998, zoneMapId = 1453, x = 50.5, y = 47.5, class = "PALADIN", note = "Paladin: turn in Tome of Divinity to Duthorian Rall." }, -- class
        { action = "ACCEPT", questId = 1639, zoneMapId = 1453, x = 77.1, y = 53.3, class = "WARRIOR", note = "Warrior: accept Bartleby the Drunk from Harry Burlguard." }, -- class
        { action = "TURNIN", questId = 1639, zoneMapId = 1453, x = 76.8, y = 52.5, class = "WARRIOR", note = "Warrior: turn in Bartleby the Drunk to Bartleby." }, -- class
        { action = "ACCEPT", questId = 1689, zoneMapId = 1453, x = 39.2, y = 85.2, class = "WARLOCK", note = "Warlock: accept The Binding from Gakin the Darkbinder." }, -- class
        { action = "COMPLETE", questId = 1689, zoneMapId = 1453, x = 39.2, y = 85.2, class = "WARLOCK", note = "Warlock: The Binding: Kill Summoned Voidwalker." }, -- class
        { action = "TURNIN", questId = 1689, zoneMapId = 1453, x = 39.2, y = 85.2, class = "WARLOCK", note = "Warlock: turn in The Binding to Gakin the Darkbinder." }, -- class
        { action = "ACCEPT", questId = 1861, zoneMapId = 1453, x = 49.6, y = 85.8, class = "MAGE", note = "Mage: accept Mirror Lake from Jennea Cannon." }, -- class
        { action = "COMPLETE", questId = 1861, zoneMapId = 1453, x = 49.6, y = 85.8, class = "MAGE", note = "Mage: Mirror Lake: Collect Mirror Lake Water Sample." }, -- class
        { action = "TURNIN", questId = 1861, zoneMapId = 1453, x = 49.6, y = 85.8, class = "MAGE", note = "Mage: turn in Mirror Lake to Jennea Cannon." }, -- class
        { action = "ACCEPT", questId = 2206, zoneMapId = 1453, x = 78.3, y = 70.7, class = "ROGUE", note = "Rogue: accept Snatch and Grab from Master Mathias Shaw." }, -- class
        { action = "COMPLETE", questId = 2206, zoneMapId = 1429, x = 48.1, y = 87.0, class = "ROGUE", note = "Rogue: Snatch and Grab: Collect Defias Shipping Schedule from Defias Dockmaster." }, -- class
        { action = "TURNIN", questId = 2206, zoneMapId = 1453, x = 78.3, y = 70.7, class = "ROGUE", note = "Rogue: turn in Snatch and Grab to Master Mathias Shaw." }, -- class
        { action = "ACCEPT", questId = 1640, zoneMapId = 1453, x = 76.8, y = 52.5, class = "WARRIOR", note = "Warrior: accept Beat Bartleby from Bartleby." }, -- class
        { action = "COMPLETE", questId = 1640, zoneMapId = 1453, x = 76.8, y = 52.5, class = "WARRIOR", note = "Warrior: Beat Bartleby: Do the task in your quest log, then come back." }, -- class
        { action = "TURNIN", questId = 1640, zoneMapId = 1453, x = 76.8, y = 52.5, class = "WARRIOR", note = "Warrior: turn in Beat Bartleby to Bartleby." }, -- class
        { action = "ACCEPT", questId = 1665, zoneMapId = 1453, x = 76.8, y = 52.5, class = "WARRIOR", note = "Warrior: accept Bartleby's Mug from Bartleby." }, -- class
        { action = "TURNIN", questId = 1665, zoneMapId = 1453, x = 77.1, y = 53.3, class = "WARRIOR", note = "Warrior: turn in Bartleby's Mug to Harry Burlguard." }, -- class
        { action = "ACCEPT", questId = 1666, zoneMapId = 1453, x = 77.1, y = 53.3, class = "WARRIOR", note = "Warrior: accept Marshal Haggard from Harry Burlguard." }, -- class
        { action = "TURNIN", questId = 1666, zoneMapId = 1429, x = 84.6, y = 69.4, class = "WARRIOR", note = "Warrior: turn in Marshal Haggard to Marshal Haggard." }, -- class
        { action = "ACCEPT", questId = 1667, zoneMapId = 1429, x = 84.6, y = 69.4, class = "WARRIOR", note = "Warrior: accept Dead-tooth Jack from Marshal Haggard." }, -- class
        { action = "COMPLETE", questId = 1667, zoneMapId = 1429, x = 89.3, y = 78.9, class = "WARRIOR", note = "Warrior: Dead-tooth Jack: Collect Marshal Haggard's Badge from Dead-tooth's Strongbox." }, -- class
        { action = "TURNIN", questId = 1667, zoneMapId = 1429, x = 84.6, y = 69.4, class = "WARRIOR", note = "Warrior: turn in Dead-tooth Jack to Marshal Haggard." }, -- class
    }
})
