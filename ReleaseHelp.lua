-- AetherGuide/ReleaseHelp.lua (9.0, work order 32): what ships with each
-- release to help players with it. Data only; CommunityContent.lua reads it.
--
--   E.KnownIssues      confirmed problems and safe workarounds (9297).
--                      Each issue: id, title, since (the first release it
--                      applies to), fixed (the release that fixed it, if
--                      any), workaround (steps), and optionally builds (Lua
--                      patterns for AetherGuide:BuildId()) and capability
--                      with when = "missing" | "has" (Foundation.lua's
--                      capabilities: the issue applies only to clients
--                      without or with it). /ag changes issues.
--   E.MigrationCards   what changed in a release, with manual recovery
--                      steps (9300). Each card: id, version, title, changed,
--                      steps, and optionally builds and ifMissing (shown
--                      only when this game client lacks a capability).
--                      /ag changes migrate.
-- Add a line here only for a problem that was confirmed. Text is English;
-- it is shown through the translations (L[...]).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end

E.KnownIssues = {
    list = 1, -- goes up each time this list changes
    release = "9.0.0",
    issues = {
        { id = "combat-log-closed", since = "8.0.0", capability = "combatLog", when = "missing",
          title = "Features that read the combat log don't run: this game client closes the combat log to add-ons.",
          workaround = {
              "Nothing to do: the rest of AetherGuide runs as usual.",
              "/ag features lists what this game client can't do.",
          } },
        { id = "hidden-values", since = "8.0.0", capability = "secretValues", when = "has",
          title = "Values the game hides from add-ons are left out instead of shown.",
          workaround = {
              "Nothing to do: AetherGuide leaves a hidden value out rather than guess it.",
          } },
    },
}

E.MigrationCards = {
    { id = "savedata-preview", version = "9.0.0",
      title = "Saved data upgrades are tried on a copy first",
      changed = "AetherGuide upgrades your saved data only after a copy upgraded cleanly, and leaves data from a newer AetherGuide as it is.",
      steps = {
          "/ag savedata preview shows what the upgrade changes.",
          "If it says your data is from a newer AetherGuide, install that version again before you play.",
          "If something still looks wrong, /ag repair checks your saved data and puts back what's broken.",
      } },
    { id = "client-features", version = "9.0.0", ifMissing = true,
      title = "Features this game client can't run are turned off by themselves",
      changed = "A feature that needs something this game client doesn't have is turned off; everything else runs.",
      steps = {
          "/ag features lists what is off and why.",
          "A feature turned off after repeated errors comes back with /ag features on <name>.",
      } },
    { id = "publish-coords", version = "9.0.0",
      title = "Publishing checks coordinate units",
      changed = "/ag studio publish stops when a step's position mixes up percent (0-100) and 0-1 values.",
      steps = {
          "/ag studio publish names the step.",
          "Open the route with /ag edit, give that step's x and y as percent (0-100), then publish again.",
      } },
    { id = "update-undo", version = "9.0.0",
      title = "Community route updates can be taken back",
      changed = "/ag studio update keeps the copy it replaced.",
      steps = {
          "/ag studio update undo puts your old copy back.",
          "Earlier copies are also in /ag versions.",
      } },
    { id = "community-ids", version = "9.0.0",
      title = "Shared routes keep their own ids",
      changed = "A shared route whose id is taken by AetherGuide's own guides or by another author's route is kept under its own id (community:<author>:<id>).",
      steps = {
          "Your copy and the official guide stay as they were.",
          "/ag studio community lists your shared routes, the new copy with them.",
      } },
}
