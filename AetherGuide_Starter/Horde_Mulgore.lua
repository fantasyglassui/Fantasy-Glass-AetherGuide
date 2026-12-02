-- AetherGuide_Starter/Horde_Mulgore.lua
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end

AetherGuide:RegisterGuide({
    id = "starter_horde_mulgore_1_12",
    title = "Mulgore (1-12)",
    category = "Starter Zones (Free)",
    faction = "Horde",
    minLevel = 1,
    maxLevel = 12,
    nextGuideId = "campaign_horde_barrens_12_20",
    steps = {
        { action = "ACCEPT", questId = 747, zoneMapId = 1412, x = 44.9, y = 77.1, note = "Accept The Hunt Begins from Grull Hawkwind in Camp Narache." },
        { action = "COMPLETE", questId = 747, zoneMapId = 1412, x = 46.8, y = 81.2, note = "Hunt Plainstriders for 7 Plainstrider Meat and 7 Feathers." },
        { action = "TURNIN", questId = 747, zoneMapId = 1412, x = 44.9, y = 77.1, note = "Return to Grull Hawkwind." },
        { action = "ACCEPT", questId = 3091, zoneMapId = 1412, x = 44.5, y = 77.5, class = "WARRIOR", note = "Warrior: accept Simple Note from Grull Hawkwind." }, -- class
        { action = "TURNIN", questId = 3091, zoneMapId = 1412, x = 43.8, y = 76.7, class = "WARRIOR", note = "Warrior: turn in Simple Note to Harutt Thunderhorn." }, -- class
        { action = "ACCEPT", questId = 3092, zoneMapId = 1412, x = 44.5, y = 77.5, class = "HUNTER", note = "Hunter: accept Etched Note from Grull Hawkwind." }, -- class
        { action = "TURNIN", questId = 3092, zoneMapId = 1412, x = 44.0, y = 76.3, class = "HUNTER", note = "Hunter: turn in Etched Note to Lanka Farshot." }, -- class
        { action = "ACCEPT", questId = 3093, zoneMapId = 1412, x = 44.5, y = 77.5, class = "SHAMAN", note = "Shaman: accept Rune-Inscribed Note from Grull Hawkwind." }, -- class
        { action = "TURNIN", questId = 3093, zoneMapId = 1412, x = 44.6, y = 76.6, class = "SHAMAN", note = "Shaman: turn in Rune-Inscribed Note to Meela Dawnstrider." }, -- class
        { action = "ACCEPT", questId = 3094, zoneMapId = 1412, x = 44.5, y = 77.5, class = "DRUID", note = "Druid: accept Verdant Note from Grull Hawkwind." }, -- class
        { action = "TURNIN", questId = 3094, zoneMapId = 1412, x = 44.6, y = 76.5, class = "DRUID", note = "Druid: turn in Verdant Note to Gart Mistrunner." }, -- class
        { action = "ACCEPT", questId = 750, zoneMapId = 1412, x = 44.9, y = 77.1, note = "Accept The Hunt Continues." },
        { action = "ACCEPT", questId = 752, zoneMapId = 1412, x = 44.2, y = 76.1, note = "Accept A Humble Task from Chief Hawkwind." },
        { action = "TURNIN", questId = 752, zoneMapId = 1412, x = 50.0, y = 81.1, note = "Speak with Greatmother Hawkwind at the southeast well." },
        { action = "ACCEPT", questId = 753, zoneMapId = 1412, x = 50.0, y = 81.1, note = "Accept A Humble Task (Part 2)." },
        { action = "COMPLETE", questId = 753, zoneMapId = 1412, x = 50.2, y = 81.4, note = "Loot the Water Pitcher from the well." },
        { action = "TURNIN", questId = 753, zoneMapId = 1412, x = 44.2, y = 76.1, note = "Return the water pitcher to Chief Hawkwind." },
        { action = "ACCEPT", questId = 755, zoneMapId = 1412, x = 44.2, y = 76.1, note = "Accept Rites of the Earthmother." },
        { action = "COMPLETE", questId = 750, zoneMapId = 1412, x = 46.5, y = 85.0, note = "Hunt Mountain Cougars for 10 Mountain Cougar Pelts." },
        { action = "TURNIN", questId = 750, zoneMapId = 1412, x = 44.9, y = 77.1, note = "Return to Grull Hawkwind." },
        { action = "TURNIN", questId = 755, zoneMapId = 1412, x = 42.5, y = 90.1, note = "Speak with Seer Graytongue south of Red Cloud Mesa." },
        { action = "ACCEPT", questId = 757, zoneMapId = 1412, x = 42.6, y = 92.2, note = "Accept Rite of Strength." },
        { action = "COMPLETE", questId = 757, zoneMapId = 1412, x = 52.5, y = 72.5, note = "Defeat Bristleback Quilboars at Brambleblade Ravine for 12 Bristleback Belts." },
        { action = "TURNIN", questId = 757, zoneMapId = 1412, x = 44.2, y = 76.1, note = "Return to Chief Hawkwind in Camp Narache." },
        { action = "ACCEPT", questId = 763, zoneMapId = 1412, x = 44.2, y = 76.1, note = "Accept Rites of the Earthmother (Part 2)." },
        { action = "ACCEPT", questId = 1519, zoneMapId = 1412, x = 44.4, y = 76.8, class = "SHAMAN", note = "Shaman: accept Call of Earth from Seer Ravenfeather." }, -- class
        { action = "COMPLETE", questId = 1519, zoneMapId = 1412, x = 59.4, y = 78.0, class = "SHAMAN", note = "Shaman: Call of Earth: Collect Ritual Salve from Bristleback Shaman." }, -- class
        { action = "TURNIN", questId = 1519, zoneMapId = 1412, x = 44.4, y = 76.8, class = "SHAMAN", note = "Shaman: turn in Call of Earth to Seer Ravenfeather." }, -- class
        { action = "ACCEPT", questId = 1520, zoneMapId = 1412, x = 44.4, y = 76.8, class = "SHAMAN", note = "Shaman: accept Call of Earth from Seer Ravenfeather." }, -- class
        { action = "TURNIN", questId = 1520, zoneMapId = 1412, x = 52.0, y = 80.4, class = "SHAMAN", note = "Shaman: turn in Call of Earth to Minor Manifestation of Earth." }, -- class
        { action = "ACCEPT", questId = 1521, zoneMapId = 1412, x = 52.0, y = 80.4, class = "SHAMAN", note = "Shaman: accept Call of Earth from Minor Manifestation of Earth." }, -- class
        { action = "TURNIN", questId = 1521, zoneMapId = 1412, x = 44.4, y = 76.8, class = "SHAMAN", note = "Shaman: turn in Call of Earth to Seer Ravenfeather." }, -- class
        { action = "ACCEPT", questId = 1656, zoneMapId = 1412, x = 38.5, y = 81.5, note = "Accept A Task Unfinished from Antur Fallow along the road northwest." },
        { action = "TURNIN", questId = 763, zoneMapId = 1412, x = 46.7, y = 63.4, note = "Follow the road north to Bloodhoof Village and speak with Baine Bloodhoof." },
        { action = "TURNIN", questId = 1656, zoneMapId = 1412, x = 45.9, y = 64.2, note = "Set your Hearthstone at Innkeeper Kauth." },
        { action = "ACCEPT", questId = 767, zoneMapId = 1412, x = 47.4, y = 60.2, note = "Accept Rite of Vision." },
        { action = "ACCEPT", questId = 746, zoneMapId = 1412, x = 47.5, y = 61.6, note = "Accept Dwarven Digging from Baine Bloodhoof." },
        { action = "ACCEPT", questId = 743, zoneMapId = 1412, x = 46.5, y = 64.9, note = "Accept Dangers of the Windfury from Ruul Eagletalon." },
        { action = "TURNIN", questId = 767, zoneMapId = 1412, x = 46.9, y = 61.2, note = "Speak with Zarlman Two-Moons in Bloodhoof Village." },
        { action = "ACCEPT", questId = 771, zoneMapId = 1412, x = 47.8, y = 57.5, note = "Accept Rite of Vision (Part 2)." },
        { action = "COMPLETE", questId = 771, zoneMapId = 1412, x = 51.2, y = 64.5, note = "Gather 2 Ambercorn from beneath trees and 2 Well Stones near wells." },
        { action = "TURNIN", questId = 771, zoneMapId = 1412, x = 47.8, y = 57.5, note = "Return to Zarlman Two-Moons and drink the Water of Vision." },
        { action = "COMPLETE", questId = 743, zoneMapId = 1412, x = 64.5, y = 70.2, note = "Slay Windfury Harpies southeast of Bloodhoof Village for 8 Bronze Feathers." },
        { action = "COMPLETE", questId = 746, zoneMapId = 1412, x = 33.5, y = 70.5, note = "Collect 5 Prospector's Picks from Bael'dun Digsite and break them at the forge." },
        { action = "TURNIN", questId = 743, zoneMapId = 1412, x = 47.4, y = 62.0, note = "Return to Ruul Eagletalon." },
        { action = "TURNIN", questId = 746, zoneMapId = 1412, x = 47.5, y = 61.6, note = "Return to Baine Bloodhoof before heading east into The Barrens." },
        { action = "ACCEPT", questId = 5926, zoneMapId = 1412, x = 47.5, y = 63.0, class = "DRUID", note = "Druid: accept Heeding the Call from Gennia Runetotem." }, -- class
        { action = "TURNIN", questId = 5926, zoneMapId = 1456, x = 76.5, y = 27.2, class = "DRUID", note = "Druid: turn in Heeding the Call to Turak Runetotem." }, -- class
        { action = "ACCEPT", questId = 5927, zoneMapId = 1412, x = 44.6, y = 76.5, class = "DRUID", note = "Druid: accept Heeding the Call from Gart Mistrunner." }, -- class
        { action = "TURNIN", questId = 5927, zoneMapId = 1456, x = 76.5, y = 27.2, class = "DRUID", note = "Druid: turn in Heeding the Call to Turak Runetotem." }, -- class
        { action = "ACCEPT", questId = 5928, zoneMapId = 1456, x = 45.8, y = 64.7, class = "DRUID", note = "Druid: accept Heeding the Call from Innkeeper Pala." }, -- class
        { action = "TURNIN", questId = 5928, zoneMapId = 1456, x = 76.5, y = 27.2, class = "DRUID", note = "Druid: turn in Heeding the Call to Turak Runetotem." }, -- class
        { action = "ACCEPT", questId = 6061, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: accept Taming the Beast from Yaw Sharpmane." }, -- class
        { action = "COMPLETE", questId = 6061, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6061, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: turn in Taming the Beast to Yaw Sharpmane." }, -- class
        { action = "ACCEPT", questId = 6065, zoneMapId = 1456, x = 58.5, y = 88.3, class = "HUNTER", note = "Hunter: accept The Hunter's Path from Kary Thunderhorn." }, -- class
        { action = "TURNIN", questId = 6065, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: turn in The Hunter's Path to Yaw Sharpmane." }, -- class
        { action = "ACCEPT", questId = 6066, zoneMapId = 1412, x = 44.0, y = 76.3, class = "HUNTER", note = "Hunter: accept The Hunter's Path from Lanka Farshot." }, -- class
        { action = "TURNIN", questId = 6066, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: turn in The Hunter's Path to Yaw Sharpmane." }, -- class
        { action = "ACCEPT", questId = 6087, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: accept Taming the Beast from Yaw Sharpmane." }, -- class
        { action = "COMPLETE", questId = 6087, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6087, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: turn in Taming the Beast to Yaw Sharpmane." }, -- class
        { action = "ACCEPT", questId = 6088, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: accept Taming the Beast from Yaw Sharpmane." }, -- class
        { action = "COMPLETE", questId = 6088, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: Taming the Beast: use the Taming Rod on the beast named in your quest log (it lives nearby), then come back." }, -- class
        { action = "TURNIN", questId = 6088, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: turn in Taming the Beast to Yaw Sharpmane." }, -- class
        { action = "ACCEPT", questId = 6089, zoneMapId = 1412, x = 46.9, y = 59.6, class = "HUNTER", note = "Hunter: accept Training the Beast from Yaw Sharpmane." }, -- class
        { action = "TURNIN", questId = 6089, zoneMapId = 1456, x = 57.3, y = 89.8, class = "HUNTER", note = "Hunter: turn in Training the Beast to Holt Thunderhorn." }, -- class
    }
})
