-- AetherGuide_Starter: the starter routes are plain files in AetherGuide.toc; this only names them
-- as a module, for /ag packs and old-folder checks (tools/build_modules.py).
local E = AetherGuide
if not (E and E.RegisterModule) then return end
E:RegisterModule({ name = "AetherGuide_Starter", title = "Fantasy Glass: AetherGuide - Starter Zones (1-12)", loadOnDemand = false, meta = { ["X-AetherGuide-Build"] = "@project-version@", ["X-Part-Of"] = "AetherGuide", Version = "@project-version@" } })
