-- AetherGuide/GuideCatalog.lua
-- Guides the menu can list before their add-on loads. The Endgame pack's are
-- here (it loads when you pick one); the campaign's come from its own catalog
-- (AetherGuide_Campaign/Manifest.lua, CampaignCatalog.guides), so they always
-- match the campaign you have. Entries show only when their add-on is installed.
local E=AetherGuide
E.GuideCatalog={}
E.EndgameCatalog={}
E.GuideCatalog["endgame_alliance_onyxia"]={id="endgame_alliance_onyxia",title="Onyxia's Lair attunement",category="Endgame pack",faction="Alliance",minLevel=48,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_onyxia"]=true
E.GuideCatalog["endgame_alliance_molten_core"]={id="endgame_alliance_molten_core",title="Molten Core attunement",category="Endgame pack",faction="Alliance",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_molten_core"]=true
E.GuideCatalog["endgame_alliance_blackwing_lair"]={id="endgame_alliance_blackwing_lair",title="Blackwing Lair attunement",category="Endgame pack",faction="Alliance",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_blackwing_lair"]=true
E.GuideCatalog["endgame_alliance_gear"]={id="endgame_alliance_gear",title="Pre-raid gear quests",category="Endgame pack",faction="Alliance",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_gear"]=true
E.GuideCatalog["endgame_alliance_rep_argent_dawn"]={id="endgame_alliance_rep_argent_dawn",title="Argent Dawn reputation",category="Endgame pack",faction="Alliance",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_rep_argent_dawn"]=true
E.GuideCatalog["endgame_alliance_rep_timbermaw_hold"]={id="endgame_alliance_rep_timbermaw_hold",title="Timbermaw Hold reputation",category="Endgame pack",faction="Alliance",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_rep_timbermaw_hold"]=true
E.GuideCatalog["endgame_alliance_rep_cenarion_circle"]={id="endgame_alliance_rep_cenarion_circle",title="Cenarion Circle reputation",category="Endgame pack",faction="Alliance",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_rep_cenarion_circle"]=true
E.GuideCatalog["endgame_alliance_rep_thorium_brotherhood"]={id="endgame_alliance_rep_thorium_brotherhood",title="Thorium Brotherhood reputation",category="Endgame pack",faction="Alliance",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_rep_thorium_brotherhood"]=true
E.GuideCatalog["endgame_alliance_rep_hydraxian_waterlords"]={id="endgame_alliance_rep_hydraxian_waterlords",title="Hydraxian Waterlords reputation",category="Endgame pack",faction="Alliance",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_rep_hydraxian_waterlords"]=true
E.GuideCatalog["endgame_alliance_hyjal_60"]={id="endgame_alliance_hyjal_60",title="Mount Hyjal at 60",category="Endgame pack",faction="Alliance",minLevel=58,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_hyjal_60"]=true
E.GuideCatalog["endgame_alliance_raid_prep"]={id="endgame_alliance_raid_prep",title="Raid prep checklist",category="Endgame pack",faction="Alliance",minLevel=58,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_raid_prep"]=true
E.GuideCatalog["endgame_horde_onyxia"]={id="endgame_horde_onyxia",title="Onyxia's Lair attunement",category="Endgame pack",faction="Horde",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_onyxia"]=true
E.GuideCatalog["endgame_horde_molten_core"]={id="endgame_horde_molten_core",title="Molten Core attunement",category="Endgame pack",faction="Horde",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_molten_core"]=true
E.GuideCatalog["endgame_horde_blackwing_lair"]={id="endgame_horde_blackwing_lair",title="Blackwing Lair attunement",category="Endgame pack",faction="Horde",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_blackwing_lair"]=true
E.GuideCatalog["endgame_horde_gear"]={id="endgame_horde_gear",title="Pre-raid gear quests",category="Endgame pack",faction="Horde",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_gear"]=true
E.GuideCatalog["endgame_horde_rep_argent_dawn"]={id="endgame_horde_rep_argent_dawn",title="Argent Dawn reputation",category="Endgame pack",faction="Horde",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_rep_argent_dawn"]=true
E.GuideCatalog["endgame_horde_rep_timbermaw_hold"]={id="endgame_horde_rep_timbermaw_hold",title="Timbermaw Hold reputation",category="Endgame pack",faction="Horde",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_rep_timbermaw_hold"]=true
E.GuideCatalog["endgame_horde_rep_cenarion_circle"]={id="endgame_horde_rep_cenarion_circle",title="Cenarion Circle reputation",category="Endgame pack",faction="Horde",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_rep_cenarion_circle"]=true
E.GuideCatalog["endgame_horde_rep_thorium_brotherhood"]={id="endgame_horde_rep_thorium_brotherhood",title="Thorium Brotherhood reputation",category="Endgame pack",faction="Horde",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_rep_thorium_brotherhood"]=true
E.GuideCatalog["endgame_horde_rep_hydraxian_waterlords"]={id="endgame_horde_rep_hydraxian_waterlords",title="Hydraxian Waterlords reputation",category="Endgame pack",faction="Horde",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_rep_hydraxian_waterlords"]=true
E.GuideCatalog["endgame_horde_hyjal_60"]={id="endgame_horde_hyjal_60",title="Mount Hyjal at 60",category="Endgame pack",faction="Horde",minLevel=58,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_hyjal_60"]=true
E.GuideCatalog["endgame_horde_raid_prep"]={id="endgame_horde_raid_prep",title="Raid prep checklist",category="Endgame pack",faction="Horde",minLevel=58,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_raid_prep"]=true
-- 4.0: the Endgame pack's new guides (1.2.0) and the Scholomance key (1.1.0).
E.GuideCatalog["endgame_alliance_scholomance_key"]={id="endgame_alliance_scholomance_key",title="Scholomance key",category="Endgame pack",faction="Alliance",minLevel=50,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_scholomance_key"]=true
E.GuideCatalog["endgame_alliance_ubrs_key"]={id="endgame_alliance_ubrs_key",title="Upper Blackrock Spire key",category="Endgame pack",faction="Alliance",minLevel=57,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_ubrs_key"]=true
E.GuideCatalog["endgame_alliance_heads"]={id="endgame_alliance_heads",title="Onyxia and Nefarian heads",category="Endgame pack",faction="Alliance",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_heads"]=true
E.GuideCatalog["endgame_alliance_rep_zandalar_tribe"]={id="endgame_alliance_rep_zandalar_tribe",title="Zandalar Tribe and Zul'Gurub",category="Endgame pack",faction="Alliance",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_rep_zandalar_tribe"]=true
E.GuideCatalog["endgame_alliance_war_effort"]={id="endgame_alliance_war_effort",title="Ahn'Qiraj war effort",category="Endgame pack",faction="Alliance",minLevel=1,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_war_effort"]=true
E.GuideCatalog["endgame_alliance_fresh_60"]={id="endgame_alliance_fresh_60",title="Fresh 60: your first two weeks",category="Endgame pack",faction="Alliance",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_alliance_fresh_60"]=true
E.GuideCatalog["endgame_horde_scholomance_key"]={id="endgame_horde_scholomance_key",title="Scholomance key",category="Endgame pack",faction="Horde",minLevel=50,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_scholomance_key"]=true
E.GuideCatalog["endgame_horde_ubrs_key"]={id="endgame_horde_ubrs_key",title="Upper Blackrock Spire key",category="Endgame pack",faction="Horde",minLevel=57,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_ubrs_key"]=true
E.GuideCatalog["endgame_horde_heads"]={id="endgame_horde_heads",title="Onyxia and Nefarian heads",category="Endgame pack",faction="Horde",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_heads"]=true
E.GuideCatalog["endgame_horde_rep_zandalar_tribe"]={id="endgame_horde_rep_zandalar_tribe",title="Zandalar Tribe and Zul'Gurub",category="Endgame pack",faction="Horde",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_rep_zandalar_tribe"]=true
E.GuideCatalog["endgame_horde_war_effort"]={id="endgame_horde_war_effort",title="Ahn'Qiraj war effort",category="Endgame pack",faction="Horde",minLevel=1,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_war_effort"]=true
E.GuideCatalog["endgame_horde_fresh_60"]={id="endgame_horde_fresh_60",title="Fresh 60: your first two weeks",category="Endgame pack",faction="Horde",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_fresh_60"]=true
E.GuideCatalog["endgame_raid_onyxia_s_lair"]={id="endgame_raid_onyxia_s_lair",title="Onyxia's Lair raid walkthrough",category="Endgame pack",faction="Both",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_raid_onyxia_s_lair"]=true
E.GuideCatalog["endgame_raid_molten_core"]={id="endgame_raid_molten_core",title="Molten Core raid walkthrough",category="Endgame pack",faction="Both",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_raid_molten_core"]=true
E.GuideCatalog["endgame_raid_blackwing_lair"]={id="endgame_raid_blackwing_lair",title="Blackwing Lair raid walkthrough",category="Endgame pack",faction="Both",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_raid_blackwing_lair"]=true
E.GuideCatalog["endgame_raid_zul_gurub"]={id="endgame_raid_zul_gurub",title="Zul'Gurub raid walkthrough",category="Endgame pack",faction="Both",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_raid_zul_gurub"]=true
E.GuideCatalog["endgame_raid_ruins_of_ahn_qiraj"]={id="endgame_raid_ruins_of_ahn_qiraj",title="Ruins of Ahn'Qiraj raid walkthrough",category="Endgame pack",faction="Both",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_raid_ruins_of_ahn_qiraj"]=true
E.GuideCatalog["endgame_raid_temple_of_ahn_qiraj"]={id="endgame_raid_temple_of_ahn_qiraj",title="Temple of Ahn'Qiraj raid walkthrough",category="Endgame pack",faction="Both",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_raid_temple_of_ahn_qiraj"]=true
E.GuideCatalog["endgame_raid_naxxramas"]={id="endgame_raid_naxxramas",title="Naxxramas raid walkthrough",category="Endgame pack",faction="Both",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_raid_naxxramas"]=true
E.GuideCatalog["endgame_world_bosses"]={id="endgame_world_bosses",title="World bosses",category="Endgame pack",faction="Both",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_world_bosses"]=true
E.GuideCatalog["endgame_both_dire_maul_keys"]={id="endgame_both_dire_maul_keys",title="Dire Maul keys",category="Endgame pack",faction="Both",minLevel=55,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_both_dire_maul_keys"]=true
E.GuideCatalog["endgame_both_mallet_of_zul_farrak"]={id="endgame_both_mallet_of_zul_farrak",title="Mallet of Zul'Farrak",category="Endgame pack",faction="Both",minLevel=45,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_both_mallet_of_zul_farrak"]=true
E.GuideCatalog["endgame_both_tier_sets"]={id="endgame_both_tier_sets",title="Tier set collector",category="Endgame pack",faction="Both",minLevel=60,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_both_tier_sets"]=true
