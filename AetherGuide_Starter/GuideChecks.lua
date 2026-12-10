-- Which guides passed the quest data check and which were played through.
-- Built by the campaign repo's tools/site_catalog.py; don't edit.
if not (AetherGuide and AetherGuide.RegisterGuideChecks) then return end
AetherGuide:RegisterGuideChecks({
    "skyborne_alliance_journey",
    "skyborne_horde_journey",
    "starter_alliance_dunmorogh_1_12",
    "starter_alliance_elwynn_1_12",
    "starter_alliance_teldrassil_1_12",
    "starter_horde_durotar_1_12",
    "starter_horde_mulgore_1_12",
    "starter_horde_tirisfal_1_12",
    "starter_skyborne_zephras_alliance_1_12",
    "starter_skyborne_zephras_horde_1_12",
}, {
})
