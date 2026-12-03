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
E.GuideCatalog["endgame_horde_hyjal_60"]={id="endgame_horde_hyjal_60",title="Mount Hyjal at 60",category="Endgame pack",faction="Horde",minLevel=58,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_hyjal_60"]=true
E.GuideCatalog["endgame_horde_raid_prep"]={id="endgame_horde_raid_prep",title="Raid prep checklist",category="Endgame pack",faction="Horde",minLevel=58,maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}
E.EndgameCatalog["endgame_horde_raid_prep"]=true
