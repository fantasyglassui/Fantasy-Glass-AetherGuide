-- AetherGuide/GuideCatalog.lua
-- Guides the menu can list before their add-on loads. The Endgame pack's are
-- here (it loads when you pick one); the campaign's come from its own catalog
-- (AetherGuide_Campaign/Manifest.lua, CampaignCatalog.guides), so they always
-- match the campaign you have. Entries show only when their add-on is installed.
local E=AetherGuide
E.GuideCatalog={}
E.EndgameCatalog={}
-- Share the invariant fields, just as the adaptive catalogue does.
local meta={}
local function add(id,title,faction,minLevel)
    local key=faction..minLevel
    if not meta[key] then
        meta[key]={__index={category="Endgame pack",faction=faction,minLevel=minLevel,
            maxLevel=60,addon="AetherGuide_Endgame",unloaded=true}}
    end
    E.GuideCatalog[id]=setmetatable({id=id,title=title},meta[key])
    E.EndgameCatalog[id]=true
end
add("endgame_alliance_onyxia","Onyxia's Lair attunement","Alliance",48)
add("endgame_alliance_molten_core","Molten Core attunement","Alliance",55)
add("endgame_alliance_blackwing_lair","Blackwing Lair attunement","Alliance",55)
add("endgame_alliance_gear","Pre-raid gear quests","Alliance",60)
add("endgame_alliance_rep_argent_dawn","Argent Dawn reputation","Alliance",55)
add("endgame_alliance_rep_timbermaw_hold","Timbermaw Hold reputation","Alliance",55)
add("endgame_alliance_rep_cenarion_circle","Cenarion Circle reputation","Alliance",55)
add("endgame_alliance_rep_thorium_brotherhood","Thorium Brotherhood reputation","Alliance",55)
add("endgame_alliance_rep_hydraxian_waterlords","Hydraxian Waterlords reputation","Alliance",55)
add("endgame_alliance_hyjal_60","Mount Hyjal at 60","Alliance",58)
add("endgame_alliance_raid_prep","Raid prep checklist","Alliance",58)
add("endgame_horde_onyxia","Onyxia's Lair attunement","Horde",55)
add("endgame_horde_molten_core","Molten Core attunement","Horde",55)
add("endgame_horde_blackwing_lair","Blackwing Lair attunement","Horde",55)
add("endgame_horde_gear","Pre-raid gear quests","Horde",60)
add("endgame_horde_rep_argent_dawn","Argent Dawn reputation","Horde",55)
add("endgame_horde_rep_timbermaw_hold","Timbermaw Hold reputation","Horde",55)
add("endgame_horde_rep_cenarion_circle","Cenarion Circle reputation","Horde",55)
add("endgame_horde_rep_thorium_brotherhood","Thorium Brotherhood reputation","Horde",55)
add("endgame_horde_rep_hydraxian_waterlords","Hydraxian Waterlords reputation","Horde",55)
add("endgame_horde_hyjal_60","Mount Hyjal at 60","Horde",58)
add("endgame_horde_raid_prep","Raid prep checklist","Horde",58)
add("endgame_alliance_scholomance_key","Scholomance key","Alliance",50)
add("endgame_alliance_ubrs_key","Upper Blackrock Spire key","Alliance",57)
add("endgame_alliance_heads","Onyxia and Nefarian heads","Alliance",60)
add("endgame_alliance_rep_zandalar_tribe","Zandalar Tribe and Zul'Gurub","Alliance",60)
add("endgame_alliance_war_effort","Ahn'Qiraj war effort","Alliance",1)
add("endgame_alliance_fresh_60","Fresh 60: your first two weeks","Alliance",60)
add("endgame_horde_scholomance_key","Scholomance key","Horde",50)
add("endgame_horde_ubrs_key","Upper Blackrock Spire key","Horde",57)
add("endgame_horde_heads","Onyxia and Nefarian heads","Horde",60)
add("endgame_horde_rep_zandalar_tribe","Zandalar Tribe and Zul'Gurub","Horde",60)
add("endgame_horde_war_effort","Ahn'Qiraj war effort","Horde",1)
add("endgame_horde_fresh_60","Fresh 60: your first two weeks","Horde",60)
add("endgame_raid_onyxia_s_lair","Onyxia's Lair raid walkthrough","Both",60)
add("endgame_raid_molten_core","Molten Core raid walkthrough","Both",60)
add("endgame_raid_blackwing_lair","Blackwing Lair raid walkthrough","Both",60)
add("endgame_raid_zul_gurub","Zul'Gurub raid walkthrough","Both",60)
add("endgame_raid_ruins_of_ahn_qiraj","Ruins of Ahn'Qiraj raid walkthrough","Both",60)
add("endgame_raid_temple_of_ahn_qiraj","Temple of Ahn'Qiraj raid walkthrough","Both",60)
add("endgame_raid_naxxramas","Naxxramas raid walkthrough","Both",60)
add("endgame_world_bosses","World bosses","Both",60)
add("endgame_both_dire_maul_keys","Dire Maul keys","Both",55)
add("endgame_both_mallet_of_zul_farrak","Mallet of Zul'Farrak","Both",45)
add("endgame_both_tier_sets","Tier set collector","Both",60)
