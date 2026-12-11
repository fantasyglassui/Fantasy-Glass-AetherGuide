# Dependency map

Made by `python3 tools/depgraph.py`; don't edit by hand. What one file of the add-on uses from another, through the AetherGuide table.

- 311 files, 593 names defined, 1560 links between files.
- Missing names: 9 (0 not looked at yet).
- Used while loading before they're defined: 0 (0 not looked at yet).
- Functions defined in two files: 2 (0 not looked at yet).
- Loops: 5 groups of files that use each other.
- Unused names: 44.

## Missing names

Used but defined by no file. Each is either guarded (`if Engine.X then`) or a bug.

- `CampaignCatalog`: CampaignLoader.lua, FileCheck.lua, Recovery.lua, SavedData.lua and more
- `DungeonExtras`: DungeonData.lua
- `DungeonFloors`: EngineeringAudit.lua
- `DungeonLootByEncounterName`: DungeonLoot.lua
- `DungeonLootOtherSources`: DungeonLoot.lua
- `DungeonLootReference`: DungeonLoot.lua
- `holdFocus`: Branches.lua, Core.lua
- `moduleTransaction`: Foundation.lua
- `route`: RoutePreview.lua

## Used while loading, defined later

Read outside any function in a file that loads before the one that defines it, so it's nil at that moment.

None.

## Defined in two files

The file loaded later replaces the first file's function for everyone.

- `ExportGuideToLua`: Importer.lua, RouteCodec.lua
- `ExportGuideToString`: Importer.lua, RouteCodec.lua

## Loops

Files that use each other in a circle. Not an error at run time, but each loop makes the files harder to change on their own.

- 78 files: Core.lua, CampaignLoader.lua, Calibration.lua, Development.lua, Icons.lua, Theme.lua, ArrowWindow.lua, Travel.lua ...
- 3 files: ProfessionData.lua, ProfessionAlts.lua, ProfessionMarket.lua
- 2 files: RouteEditor.lua, RoutePreview.lua
- 2 files: BugButton.lua, Feedback.lua
- 2 files: StepReport.lua, ErrorCatch.lua

## Unused names

Defined but used by nothing in the add-on, the tests or the campaign: dead code, or a hook kept for packs.

`ApplyGuidePurpose`, `ApplyMinimapVisibility`, `BackToPickedUpQuest`, `CheckModules`, `ConfirmHardcoreAdvance`, `EndgameRewardCandidates`, `FeatureFailed`, `GameEventOwners`, `GetSettingDef`, `HardcoreRisk`, `HasService`, `IsCampaignAddon`, `IsFantasyGlassLinked`, `IsPickedStep`, `LayoutRoundGlass`, `LeftoverFolders`, `LoadCampaignAtLogin`, `LoadDemandModules`, `NeedsCampaignForResume`, `NoteUnheldPassed`, `OpenDungeonFloor`, `QuestVerification`, `RefreshTimeLeft`, `RefreshTrackerChips`, `RegisterLocale`, `RestoreChoiceProgress`, `RewardCandidates`, `RollbackSubscriptions`, `RoundArtSuffix`, `RouteChoiceKey`, `RouteValidation`, `SettingChoiceIndex`, `SettingValueOK`, `SharedGlass`, `ValidateRouteData`, `ValidateWaypoint`, `Versions`, `WantsToTurnIn`, `disabledFeatures`, `headerBands`, `packData`, `pendingGroupButtons`, `questNames`, `services`
