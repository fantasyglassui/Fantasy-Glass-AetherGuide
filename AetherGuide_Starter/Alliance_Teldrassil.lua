-- AetherGuide_Starter/Alliance_Teldrassil.lua
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end

AetherGuide:RegisterGuide({
    id = "starter_alliance_teldrassil_1_12",
    title = "Teldrassil (1-12)",
    category = "Starter Zones (Free)",
    faction = "Alliance",
    minLevel = 1,
    maxLevel = 12,
    nextGuideId = "campaign_alliance_westfall_12_20",
    steps = {
        { action = "ACCEPT", questId = 456, zoneMapId = 1438, x = 58.7, y = 44.2, note = "Accept The Balance of Nature from Conservator Ilthalaine in Shadowglen." },
        { action = "COMPLETE", questId = 456, zoneMapId = 1438, x = 60.5, y = 43.2, note = "Slay Young Nightsabers and Young Thistle Boars." },
        { action = "TURNIN", questId = 456, zoneMapId = 1438, x = 58.7, y = 44.2, note = "Return to Conservator Ilthalaine." },
        { action = "ACCEPT", questId = 3116, zoneMapId = 1438, x = 58.7, y = 44.3, class = "WARRIOR", note = "Warrior: accept Simple Sigil from Conservator Ilthalaine." }, -- class
        { action = "TURNIN", questId = 3116, zoneMapId = 1438, x = 59.6, y = 38.4, class = "WARRIOR", note = "Warrior: turn in Simple Sigil to Alyissia." }, -- class
        { action = "ACCEPT", questId = 3117, zoneMapId = 1438, x = 58.7, y = 44.3, class = "HUNTER", note = "Hunter: accept Etched Sigil from Conservator Ilthalaine." }, -- class
        { action = "TURNIN", questId = 3117, zoneMapId = 1438, x = 58.7, y = 40.5, class = "HUNTER", note = "Hunter: turn in Etched Sigil to Ayanna Everstride." }, -- class
        { action = "ACCEPT", questId = 3118, zoneMapId = 1438, x = 58.7, y = 44.3, class = "ROGUE", note = "Rogue: accept Encrypted Sigil from Conservator Ilthalaine." }, -- class
        { action = "TURNIN", questId = 3118, zoneMapId = 1438, x = 59.6, y = 38.7, class = "ROGUE", note = "Rogue: turn in Encrypted Sigil to Frahun Shadewhisper." }, -- class
        { action = "ACCEPT", questId = 3119, zoneMapId = 1438, x = 58.7, y = 44.3, class = "PRIEST", note = "Priest: accept Hallowed Sigil from Conservator Ilthalaine." }, -- class
        { action = "TURNIN", questId = 3119, zoneMapId = 1438, x = 59.2, y = 40.4, class = "PRIEST", note = "Priest: turn in Hallowed Sigil to Shanda." }, -- class
        { action = "ACCEPT", questId = 3120, zoneMapId = 1438, x = 58.7, y = 44.3, class = "DRUID", note = "Druid: accept Verdant Sigil from Conservator Ilthalaine." }, -- class
        { action = "TURNIN", questId = 3120, zoneMapId = 1438, x = 58.6, y = 40.3, class = "DRUID", note = "Druid: turn in Verdant Sigil to Mardant Strongoak." }, -- class
        { action = "ACCEPT", questId = 457, zoneMapId = 1438, x = 58.7, y = 44.2, note = "Accept The Balance of Nature (Part 2)." },
        { action = "ACCEPT", questId = 458, zoneMapId = 1438, x = 59.9, y = 42.5, note = "Accept The Woodland Protector from Melithar Staghelm." },
        { action = "TURNIN", questId = 458, zoneMapId = 1438, x = 57.7, y = 45.1, note = "Speak with Tarindrella southwest of Aldrassil." },
        { action = "ACCEPT", questId = 459, zoneMapId = 1438, x = 57.7, y = 45.1, note = "Accept The Woodland Protector (Part 2)." },
        { action = "COMPLETE", questId = 459, zoneMapId = 1438, x = 56.2, y = 41.5, note = "Defeat Grell and Grellkin for 8 Fel Moss." },
        { action = "TURNIN", questId = 459, zoneMapId = 1438, x = 57.7, y = 45.1, note = "Return to Tarindrella." },
        { action = "COMPLETE", questId = 457, zoneMapId = 1438, x = 61.2, y = 39.8, note = "Slay Mangy Nightsabers and Thistle Boars." },
        { action = "TURNIN", questId = 457, zoneMapId = 1438, x = 58.7, y = 44.2, note = "Return to Conservator Ilthalaine." },
        { action = "ACCEPT", questId = 916, zoneMapId = 1438, x = 57.8, y = 41.6, note = "Accept Webwood Venom from Gilshalan Windwalker." },
        { action = "COMPLETE", questId = 916, zoneMapId = 1438, x = 56.8, y = 32.5, note = "Collect 10 Webwood Venom Sacs from spiders in the northern cave." },
        { action = "TURNIN", questId = 916, zoneMapId = 1438, x = 57.8, y = 41.6, note = "Return to Gilshalan Windwalker." },
        { action = "ACCEPT", questId = 917, zoneMapId = 1438, x = 57.8, y = 41.6, note = "Accept Webwood Egg." },
        { action = "COMPLETE", questId = 917, zoneMapId = 1438, x = 56.7, y = 26.8, note = "Loot a Webwood Egg from the back of Shadowthread Cave." },
        { action = "TURNIN", questId = 917, zoneMapId = 1438, x = 57.8, y = 41.6, note = "Return the egg to Gilshalan Windwalker." },
        { action = "ACCEPT", questId = 920, zoneMapId = 1438, x = 57.8, y = 41.6, note = "Accept Tenaron's Summons." },
        { action = "TURNIN", questId = 920, zoneMapId = 1438, x = 59.1, y = 39.4, note = "Climb the ramp in Aldrassil to Tenaron Stormgrip." },
        { action = "ACCEPT", questId = 921, zoneMapId = 1438, x = 59.1, y = 39.4, note = "Accept Crown of the Earth." },
        { action = "COMPLETE", questId = 921, zoneMapId = 1438, x = 59.9, y = 33.0, note = "Fill the Crystal Phial at the Shadowglen Moonwell." },
        { action = "TURNIN", questId = 921, zoneMapId = 1438, x = 59.1, y = 39.4, note = "Return to Tenaron Stormgrip." },
        { action = "ACCEPT", questId = 928, zoneMapId = 1438, x = 59.1, y = 39.4, note = "Accept Crown of the Earth (Part 2)." },
        { action = "ACCEPT", questId = 2159, zoneMapId = 1438, x = 61.2, y = 47.6, note = "Accept Dolanaar Delivery from Porthannius along the road south." },
        { action = "TURNIN", questId = 2159, zoneMapId = 1438, x = 55.6, y = 59.8, note = "Deliver the package to Innkeeper Keldamyr in Dolanaar." },
        { action = "TURNIN", questId = 928, zoneMapId = 1438, x = 56.1, y = 61.7, note = "Speak with Corithras Moonrage in Dolanaar." },
        { action = "ACCEPT", questId = 929, zoneMapId = 1438, x = 56.1, y = 61.7, note = "Accept Crown of the Earth (Part 3)." },
        { action = "ACCEPT", questId = 997, zoneMapId = 1438, x = 56.1, y = 57.8, note = "Accept Denalan's Earth from Syral Bladeleaf." },
        { action = "ACCEPT", questId = 475, zoneMapId = 1438, x = 55.9, y = 57.3, note = "Accept A Troubling Breeze from Athridas Bearmantle." },
        { action = "TURNIN", questId = 997, zoneMapId = 1438, x = 60.9, y = 68.5, note = "Head southeast to Lake Al'Ameth and speak with Denalan." },
        { action = "ACCEPT", questId = 918, zoneMapId = 1438, x = 60.9, y = 68.5, note = "Accept Timberling Seeds." },
        { action = "ACCEPT", questId = 919, zoneMapId = 1438, x = 60.9, y = 68.5, note = "Accept Timberling Sprouts." },
        { action = "COMPLETE", questId = 918, zoneMapId = 1438, x = 58.5, y = 69.5, note = "Gather 8 Timberling Seeds and 12 Timberling Sprouts around Lake Al'Ameth." },
        { action = "COMPLETE", questId = 919, zoneMapId = 1438, x = 58.5, y = 69.5, note = "Finish gathering Timberling Sprouts." },
        { action = "TURNIN", questId = 918, zoneMapId = 1438, x = 60.9, y = 68.5, note = "Return to Denalan." },
        { action = "TURNIN", questId = 919, zoneMapId = 1438, x = 60.9, y = 68.5, note = "Turn in Timberling Sprouts." },
        { action = "COMPLETE", questId = 929, zoneMapId = 1438, x = 63.4, y = 58.1, note = "Fill the Jade Phial at the Starbreeze Village Moonwell." },
        { action = "ACCEPT", questId = 5622, zoneMapId = 1438, x = 59.2, y = 40.4, class = "PRIEST", note = "Priest: accept In Favor of Elune from Shanda." }, -- class
        { action = "TURNIN", questId = 5622, zoneMapId = 1438, x = 55.6, y = 56.8, class = "PRIEST", note = "Priest: turn in In Favor of Elune to Laurna Morninglight." }, -- class
        { action = "TURNIN", questId = 475, zoneMapId = 1438, x = 66.2, y = 58.5, note = "Speak with Gaerolas Cloudwhisper on the upper floor in Starbreeze Village." },
        { action = "TURNIN", questId = 929, zoneMapId = 1438, x = 56.1, y = 61.7, note = "Return to Corithras Moonrage in Dolanaar." },
        { action = "ACCEPT", questId = 5621, zoneMapId = 1438, x = 55.6, y = 56.8, class = "PRIEST", note = "Priest: accept Garments of the Moon from Laurna Morninglight." }, -- class
        { action = "COMPLETE", questId = 5621, zoneMapId = 1438, x = 57.2, y = 63.5, class = "PRIEST", note = "Priest: Garments of the Moon: Heal and fortify Sentinel Shaya." }, -- class
        { action = "TURNIN", questId = 5621, zoneMapId = 1438, x = 55.6, y = 56.8, class = "PRIEST", note = "Priest: turn in Garments of the Moon to Laurna Morninglight." }, -- class
        { action = "TRAVEL", questId = 0, optional = true, zoneMapId = 1438, x = 55.5, y = 92.2, note = "Travel south to Rut'theran Village, take the boat to Auberdine (Darkshore), and head south toward Westfall." },
        { action = "ACCEPT", questId = 1684, zoneMapId = 1438, x = 56.2, y = 59.2, class = "WARRIOR", note = "Warrior: accept Elanaria from Kyra Windblade." }, -- class
        { action = "TURNIN", questId = 1684, zoneMapId = 1457, x = 57.3, y = 34.6, class = "WARRIOR", note = "Warrior: turn in Elanaria to Elanaria." }, -- class
        { action = "ACCEPT", questId = 2241, zoneMapId = 1438, x = 56.4, y = 60.1, class = "ROGUE", note = "Rogue: accept The Apple Falls from Jannok Breezesong." }, -- class
        { action = "TURNIN", questId = 2241, zoneMapId = 1457, x = 37.0, y = 21.9, class = "ROGUE", note = "Rogue: turn in The Apple Falls to Syurna." }, -- class
        { action = "ACCEPT", questId = 5629, zoneMapId = 1438, x = 55.6, y = 56.8, class = "PRIEST", note = "Priest: accept Returning Home from Laurna Morninglight." }, -- class
        { action = "TURNIN", questId = 5629, zoneMapId = 1457, x = 39.5, y = 81.2, class = "PRIEST", note = "Priest: turn in Returning Home to Priestess Alathea." }, -- class
        { action = "ACCEPT", questId = 5923, zoneMapId = 1438, x = 56.0, y = 61.6, class = "DRUID", note = "Druid: accept Heeding the Call from Kal." }, -- class
        { action = "TURNIN", questId = 5923, zoneMapId = 1457, x = 35.4, y = 8.4, class = "DRUID", note = "Druid: turn in Heeding the Call to Mathrengyl Bearwalker." }, -- class
        { action = "ACCEPT", questId = 5924, zoneMapId = 1457, x = 33.5, y = 8.3, class = "DRUID", note = "Druid: accept Heeding the Call from Fylerian Nightwing." }, -- class
        { action = "TURNIN", questId = 5924, zoneMapId = 1457, x = 35.4, y = 8.4, class = "DRUID", note = "Druid: turn in Heeding the Call to Mathrengyl Bearwalker." }, -- class
        { action = "ACCEPT", questId = 5925, zoneMapId = 1457, x = 34.8, y = 7.4, class = "DRUID", note = "Druid: accept Heeding the Call from Denatharion." }, -- class
        { action = "TURNIN", questId = 5925, zoneMapId = 1457, x = 35.4, y = 8.4, class = "DRUID", note = "Druid: turn in Heeding the Call to Mathrengyl Bearwalker." }, -- class
        { action = "ACCEPT", questId = 6063, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: accept Taming the Beast from Dazalar." }, -- class
        { action = "COMPLETE", questId = 6063, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6063, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: turn in Taming the Beast to Dazalar." }, -- class
        { action = "ACCEPT", questId = 6071, zoneMapId = 1457, x = 40.4, y = 8.6, class = "HUNTER", note = "Hunter: accept The Hunter's Path from Jocaste." }, -- class
        { action = "TURNIN", questId = 6071, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: turn in The Hunter's Path to Dazalar." }, -- class
        { action = "ACCEPT", questId = 6072, zoneMapId = 1438, x = 58.7, y = 40.5, class = "HUNTER", note = "Hunter: accept The Hunter's Path from Ayanna Everstride." }, -- class
        { action = "TURNIN", questId = 6072, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: turn in The Hunter's Path to Dazalar." }, -- class
        { action = "ACCEPT", questId = 6073, zoneMapId = 1457, x = 42.2, y = 7.3, class = "HUNTER", note = "Hunter: accept The Hunter's Path from Dorion." }, -- class
        { action = "TURNIN", questId = 6073, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: turn in The Hunter's Path to Dazalar." }, -- class
        { action = "ACCEPT", questId = 1683, zoneMapId = 1457, x = 57.3, y = 34.6, class = "WARRIOR", note = "Warrior: accept Vorlus Vilehoof from Elanaria." }, -- class
        { action = "COMPLETE", questId = 1683, zoneMapId = 1438, x = 47.2, y = 63.6, class = "WARRIOR", note = "Warrior: Vorlus Vilehoof: Collect Horn of Vorlus from Vorlus Vilehoof." }, -- class
        { action = "TURNIN", questId = 1683, zoneMapId = 1457, x = 57.3, y = 34.6, class = "WARRIOR", note = "Warrior: turn in Vorlus Vilehoof to Elanaria." }, -- class
        { action = "ACCEPT", questId = 2242, zoneMapId = 1457, x = 37.0, y = 21.9, class = "ROGUE", note = "Rogue: accept Destiny Calls from Syurna." }, -- class
        { action = "COMPLETE", questId = 2242, zoneMapId = 1457, x = 37.0, y = 21.9, class = "ROGUE", note = "Rogue: Destiny Calls: Collect Sethir's Journal." }, -- class
        { action = "TURNIN", questId = 2242, zoneMapId = 1457, x = 37.0, y = 21.9, class = "ROGUE", note = "Rogue: turn in Destiny Calls to Syurna." }, -- class
        { action = "ACCEPT", questId = 5627, zoneMapId = 1457, x = 39.5, y = 81.2, class = "PRIEST", note = "Priest: accept Stars of Elune from Priestess Alathea." }, -- class
        { action = "TURNIN", questId = 5627, zoneMapId = 1457, x = 39.5, y = 81.2, class = "PRIEST", note = "Priest: turn in Stars of Elune to Priestess Alathea." }, -- class
        { action = "ACCEPT", questId = 6101, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: accept Taming the Beast from Dazalar." }, -- class
        { action = "COMPLETE", questId = 6101, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6101, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: turn in Taming the Beast to Dazalar." }, -- class
        { action = "ACCEPT", questId = 6102, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: accept Taming the Beast from Dazalar." }, -- class
        { action = "COMPLETE", questId = 6102, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6102, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: turn in Taming the Beast to Dazalar." }, -- class
        { action = "ACCEPT", questId = 6103, zoneMapId = 1438, x = 56.7, y = 59.5, class = "HUNTER", note = "Hunter: accept Training the Beast from Dazalar." }, -- class
        { action = "TURNIN", questId = 6103, zoneMapId = 1457, x = 40.4, y = 8.6, class = "HUNTER", note = "Hunter: turn in Training the Beast to Jocaste." }, -- class
    }
})
