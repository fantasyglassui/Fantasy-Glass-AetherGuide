-- AetherGuide_Starter/Skyborne_ZephrasIsle.lua
if not AetherGuide or AetherGuide.API_VERSION ~= 1 then return end

local Engine = AetherGuide

Engine:RegisterGuide({
    id = "starter_skyborne_zephras_alliance_1_12",
    title = "Zephras Isle - High Order Skyborne (1-12)",
    category = "Starter Zones (Free)",
    faction = "Alliance",
    minLevel = 1,
    maxLevel = 12,
    nextGuideId = "campaign_alliance_westfall_12_20",
    steps = {
        { action = "ACCEPT", questId = 94414, zoneMapId = 2521, x = 42.8, y = 23.4, note = "Speak with Halaan Hawk-Eye on the raised tower platform in Thendal Village and accept The Anchors of Zephras (#94414)." },
        { action = "COMPLETE", questId = 94414, zoneMapId = 2521, x = 42.8, y = 23.4, note = "Borrow Halaan Hawk-Eye's gift on the Thendal Village tower platform to view the ancient anchor pylon (#94414)." },
        { action = "TURNIN", questId = 94414, zoneMapId = 2521, x = 42.8, y = 23.4, note = "Turn in The Anchors of Zephras (#94414) to Halaan Hawk-Eye on the Thendal Village tower platform." },
        { action = "ACCEPT", questId = 92840, zoneMapId = 2521, x = 52.0, y = 48.0, note = "Accept Catching Wind (#92840) from Elaadrin Evengale." },
        { action = "COMPLETE", questId = 92840, zoneMapId = 2521, x = 47.0, y = 70.0, note = "Survey Windstone Formations at the Overlook Standing Stones using Index Esoteria (#92840)." },
        { action = "TURNIN", questId = 92840, zoneMapId = 2521, x = 52.0, y = 48.0, note = "Return Catching Wind (#92840) to Elaadrin Evengale." },
        { action = "ACCEPT", questId = 93835, zoneMapId = 2521, x = 65.4, y = 50.5, note = "Accept Confront Lorthuna (#93835) near the portal at (65.4, 50.5)." },
        { action = "COMPLETE", questId = 93835, zoneMapId = 2521, x = 65.4, y = 50.5, note = "Defeat Lorthuna before interacting with the portal cogwheel (#93835)." },
        { action = "TURNIN", questId = 93835, zoneMapId = 2521, x = 66.6, y = 79.9, note = "Turn in Confront Lorthuna (#93835) toward Valanaar." },
        { action = "ACCEPT", questId = 94369, zoneMapId = 2521, x = 66.6, y = 79.9, note = "Accept The Fate of Zephras (#94369) from Elaadrin Evengale (66.6, 79.9)." },
        { action = "TURNIN", questId = 94369, zoneMapId = 2521, x = 66.2, y = 76.5, note = "Speak with Talaanis Shadowsong in Valanaar (66.2, 76.5) to complete The Fate of Zephras (#94369)." },
        { action = "ACCEPT", questId = 94946, zoneMapId = 2521, x = 66.2, y = 76.5, note = "Accept The Magical City of Dalaran (#94946) in Valanaar and board the skycutter." },
    },
})

Engine:RegisterGuide({
    id = "starter_skyborne_zephras_horde_1_12",
    title = "Zephras Isle - Skyshaper Skyborne (1-12)",
    category = "Starter Zones (Free)",
    faction = "Horde",
    minLevel = 1,
    maxLevel = 12,
    nextGuideId = "campaign_horde_barrens_12_20",
    steps = {
        { action = "ACCEPT", questId = 94414, zoneMapId = 2521, x = 42.8, y = 23.4, note = "Skyshaper: Speak with Halaan Hawk-Eye on the raised tower platform in Thendal Village and accept The Anchors of Zephras (#94414)." },
        { action = "COMPLETE", questId = 94414, zoneMapId = 2521, x = 42.8, y = 23.4, note = "Skyshaper: Borrow Halaan Hawk-Eye's gift on the Thendal Village tower platform to view the ancient anchor pylon (#94414)." },
        { action = "TURNIN", questId = 94414, zoneMapId = 2521, x = 42.8, y = 23.4, note = "Skyshaper: Turn in The Anchors of Zephras (#94414) to Halaan Hawk-Eye on the Thendal Village tower platform." },
        { action = "ACCEPT", questId = 92514, zoneMapId = 2521, x = 45.7, y = 45.5, note = "Skyshaper: Accept Welcome to Shen'dar Village (#92514) from Constable Aonda (45.7, 45.5)." },
        { action = "COMPLETE", questId = 92514, zoneMapId = 2521, x = 46.0, y = 46.0, note = "Skyshaper: Speak with Illaya Amberwind and Coriella Calmbreeze in Shen'dar Village (#92514)." },
        { action = "TURNIN", questId = 92514, zoneMapId = 2521, x = 45.7, y = 45.5, note = "Skyshaper: Turn in Welcome to Shen'dar Village (#92514) to Constable Aonda." },
        { action = "ACCEPT", questId = 94411, zoneMapId = 2521, x = 46.5, y = 47.0, note = "Skyshaper: Accept Meddlesome Mages (#94411) in Shen'dar Village." },
        { action = "COMPLETE", questId = 94411, zoneMapId = 2521, x = 49.0, y = 52.0, note = "Skyshaper: Complete Meddlesome Mages (#94411) across Zephras Isle." },
        { action = "TURNIN", questId = 94411, zoneMapId = 2521, x = 46.5, y = 47.0, note = "Skyshaper: Turn in Meddlesome Mages (#94411)." },
        { action = "ACCEPT", questId = 93746, zoneMapId = 2521, x = 50.0, y = 55.0, note = "Skyshaper: Accept A Firm Response (#93746) from Ayessa Dawnsinger on Zephras Isle." },
        { action = "COMPLETE", questId = 93746, zoneMapId = 2521, x = 54.0, y = 58.0, note = "Skyshaper: Face Belthaan Brightwish on the road toward the Shrine of Akir (#93746)." },
        { action = "TURNIN", questId = 93746, zoneMapId = 2521, x = 50.0, y = 55.0, note = "Skyshaper: Return A Firm Response (#93746) to Ayessa Dawnsinger and continue south to Valanaar's skyship." },
    },
})
