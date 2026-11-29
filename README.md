# Fantasy Glass: AetherGuide

A modular, translucent glassmorphic questing and leveling guide engine for **World of Warcraft: Forever** (`Interface: 16001`), built to pair seamlessly with **Fantasy Glass UI**.

## Features
* **Free Starter Zones (Levels 1–12):** Bundled starter routes for Alliance (*Zephras Isle — High Order*, *Elwynn Forest*, *Dun Morogh*, *Teldrassil*) and Horde (*Zephras Isle — Windshaper*, *Durotar*, *Mulgore*, *Tirisfal Glades*), chaining cleanly into external modules via `nextGuideId`.
* **Zone Auto-Suggest & Character Progress:** Detects when you enter a zone with a matching guide (`ZONE_CHANGED_NEW_AREA`), remembers per-character step progress across every guide, and calculates overall route completion percentage.
* **Step Drawer, Quest Map Pins & Audio Chimes:** Expandable upcoming-steps preview list with click-to-jump, world map pin overlays (`WorldMapFrame`) for the active route, and subtle completion chimes.
* **Smart Quest Automation & Auto-Gossip:** Auto-advances `ACCEPT`, `COMPLETE`, and `TURNIN` steps via `C_QuestLog`, sets user waypoints via `C_Map` and `C_SuperTrack`, selects matching gossip options, and auto-accepts/completes matching quests (hold `Shift` to pause).
* **In-Game Route Recorder & `AG1:` Import/Export:** Record live questing sessions (`/ag rec ...`), manage saved imports, and export as compact `AG1:` strings or `RegisterGuide` Lua tables.
* **Glass Theme Customizer & Fantasy Glass UI Sync:** Customize opacity, scale, border tints, sound chimes, and compact mode, or sync automatically with Fantasy Glass UI (`AetherGuide:SyncExternalGlassTheme`).

## Fantasy Glass UI Theme Sync
AetherGuide automatically checks for an active **Fantasy Glass UI** theme on login and exposes `AetherGuide:SyncExternalGlassTheme(opts)` so your UI add-on can push live opacity, scale, and border tint updates anytime.

## v1.7.0 Power-User & Authoring Tools
* **Smart Skip & Utility Badges:** Skip optional or blocked steps with `Skip` (`/ag skip`) and get automatic reminders for quest items and Hearthstone binds/uses.
* **Frame Lock & Layout Profiles:** Lock the tracker position (`/ag lock`) and switch between *Minimalist Glass*, *Full Quest HUD*, and *High-Contrast Glass* presets.
* **Bulk `AG1:` Importer & Live Step Inspector:** Paste multi-line `AG1:` route packs in one shot or open `/ag inspect` / `/ag validate` to check live coordinates and audit registered guides.
