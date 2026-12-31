-- AetherGuide/HistoryBounds.lua (6.0 final #30): every history the add-on
-- keeps in its saved variables has a size limit and an age limit, checked
-- here in one place.
--
-- Each feature already cuts its own history as it writes. This is the net
-- under them: one table of rules (RULES) that says, for every saved history
-- table, how many entries it may hold and how old they may be, and a pruner
-- that applies them
--   * at login (a piece a frame, behind the first frame, so it costs nothing
--     you can feel), which also shrinks history that grew past today's limits
--     in an older version, and
--   * when you log out.
-- Everything else the add-on saves is listed in EXEMPT with the reason it
-- stays small (a setting, your own work, or a table keyed by something the
-- game has a fixed number of). tests/history_bounds_test.lua fails when a
-- saved key is in neither list, so a new history can't be added unbounded.
--
-- Nothing here is shown to the player; the sizes are for /ag savedata's
-- cousin in the tests and for support (HB:Sizes()).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local HB = {}
E.HistoryBounds = HB

local DAY = 86400
HB.MAX_AGE_DAYS = 730         -- entries with a date older than this go (two years)

-- kind "list":    an array; `cap` entries kept, `newest` says which end is newest.
-- kind "map":     key -> entry; `cap` keys kept, the entry with the oldest `age` field goes first
--                 (without one, the smallest key).
-- kind "keyDays": key = a day number (yyyymmdd); the `cap` newest keys kept.
-- kind "each":    key -> { path = list }: every child's list is cut to `cap` and at most `maxChildren` children stay.
-- `path` goes inside the saved table ("travelLog.routes"). `src` ("Module.FIELD") is the
-- feature's own limit: the rule must not be looser than it (the test checks).
-- `age` names the entry field holding a time() stamp, so old entries go too.
HB.RULES = {
    -- Per character
    { scope = "char", path = "raidVisits", kind = "list", cap = 8, newest = "first", src = "JourneyGoals.VISITS" },
    { scope = "char", path = "abandonLog", kind = "list", cap = 20, newest = "last", src = "QuestRecovery.CAP" },
    { scope = "char", path = "closeCalls", kind = "list", cap = 20, newest = "first", src = "HardcoreCompanion.KEEP" },
    { scope = "char", path = "discoveryLog", kind = "list", cap = 300, newest = "last", src = "Discovery.MAX" },
    { scope = "char", path = "loreLog", kind = "list", cap = 200, newest = "last", src = "Lore.MAX" },
    { scope = "char", path = "loreVisits", kind = "map", cap = 500, age = "at", src = "StoryPlaces.KEEP" },
    { scope = "char", path = "passport.stamps", kind = "list", cap = 600, newest = "last", src = "Passport.MAX" },
    -- 9.0 (9228): the keys of finds and stamps that left the journal or the passport, so the
    -- same place isn't new again (one key each, the smallest keys go first past the cap).
    { scope = "char", path = "passport.seen", kind = "map", cap = 2000, src = "Passport.SEEN_MAX" },
    { scope = "char", path = "discoverySeen", kind = "map", cap = 3000, src = "Discovery.SEEN_MAX" },
    { scope = "char", path = "notices", kind = "list", cap = 50, newest = "last", src = "Personal.KEEP_NOTICES" },
    { scope = "char", path = "screenshotLog", kind = "list", cap = 300, newest = "last", age = "t", src = "ScreenshotJournal.MAX" },
    { scope = "char", path = "pvpWeeks", kind = "list", cap = 26, newest = "last", src = "PvPRank.KEEP" },
    { scope = "char", path = "dungeonRuns", kind = "list", cap = 50, newest = "first", src = "RunHistory.KEEP" },
    -- 9.0 (feature 9): your answer to each dungeon nudge, one small entry a dungeon.
    { scope = "char", path = "dungeonNudges", kind = "map", cap = 40, age = "at", src = "DungeonNudge.KEEP" },
    { scope = "char", path = "farmSessions", kind = "list", cap = 10, newest = "first", age = "at", src = "Economy.KEEP_SESSIONS" },
    { scope = "char", path = "fishSessions", kind = "list", cap = 20, newest = "first", age = "at", src = "FishingIntel.KEEP" },
    { scope = "char", path = "recentGuides", kind = "list", cap = 5, newest = "first", src = "GuideLists.RECENT" },
    { scope = "char", path = "guideTrail", kind = "list", cap = 20, newest = "first", age = "at", src = "AdventurePlanning.TRAIL" },
    { scope = "char", path = "stepHistory", kind = "list", cap = 20, newest = "first", src = "StepHistory.SIZE" },
    -- 9.0: the zone stays whose shopping list the tracker has shown (ZoneShop.lua).
    { scope = "char", path = "zoneShopSeen", kind = "list", cap = 40, newest = "last", src = "ZoneShop.KEEP" },
    { scope = "char", path = "slowSteps", kind = "list", cap = 200, newest = "first", age = "at" },
    { scope = "char", path = "survivalHistory.events", kind = "list", cap = 150, newest = "last", age = "at", src = "SurvivalHistory.KEEP" },
    { scope = "char", path = "survivalHistory.zones", kind = "map", cap = 400 },
    { scope = "char", path = "travelLog.routes", kind = "list", cap = 200, newest = "last", age = "at", src = "TravelHistory.MAX_ROUTES" },
    { scope = "char", path = "travelLog.zones", kind = "map", cap = 150, age = "last", src = "TravelHistory.MAX_ZONES" },
    { scope = "char", path = "spending", kind = "list", cap = 90, newest = "last", src = "Spending.KEEP_DAYS" },
    { scope = "char", path = "investments.list", kind = "list", cap = 300, newest = "last", src = "Spending.KEEP_TRADES" },
    { scope = "char", path = "investments.seen", kind = "map", cap = 1000 },
    { scope = "char", path = "wealthLog", kind = "list", cap = 120, newest = "last", src = "Wealth.KEEP_DAYS" },
    { scope = "char", path = "profLedger", kind = "each", child = "log", cap = 100, maxChildren = 40, src = "ProfessionLedger.KEEP" },
    { scope = "char", path = "dangerCalibration.seenList", kind = "list", cap = 600, newest = "last", src = "DangerCalibration.KEEP_SEEN",
        after = function(parent, removed)
            for _, k in ipairs(removed) do
                if type(parent.seen) == "table" then parent.seen[k] = nil end
                if type(parent.held) == "table" then parent.held[k] = nil end
            end
        end },
    -- 9.0 (9219): dangerCalibration.held, the quests held out to check a learned change, goes with them.
    { scope = "char", path = "dangerCalibration.gaps", kind = "list", cap = 30, newest = "last", src = "DangerCalibration.KEEP_GAPS" },
    { scope = "char", path = "adventureLog.events", kind = "list", cap = 300, newest = "last", src = "ActivityLog.KEEP_EVENTS" },
    { scope = "char", path = "adventureLog.days", kind = "keyDays", cap = 400, src = "ActivityLog.KEEP_DAYS" },
    { scope = "char", path = "recFeedback.scores", kind = "map", cap = 200, src = "RecFeedback.CAP" },
    { scope = "char", path = "recFeedback.dismissed", kind = "map", cap = 200, src = "RecFeedback.CAP" },
    { scope = "char", path = "chronicle.entries", kind = "list", cap = 500, newest = "last", age = "at", src = "Chronicle.KEEP" },
    { scope = "char", path = "chronicle.zones", kind = "map", cap = 400, src = "Chronicle.KEEP_ZONES" },
    { scope = "char", path = "chronicle.dungeons", kind = "map", cap = 100, src = "Chronicle.KEEP_DUNGEONS" },
    { scope = "char", path = "memoryBook", kind = "list", cap = 100, newest = "last", src = "MemoryBook.KEEP" },
    { scope = "char", path = "feats.list", kind = "list", cap = 50, newest = "last", src = "Feats.KEEP" },
    { scope = "char", path = "feats.campaigns", kind = "list", cap = 20, newest = "last", src = "Feats.KEEP_CAMPAIGNS" },
    { scope = "char", path = "checkpoints", kind = "each", cap = 10, maxChildren = 200, src = "GuideEngine.MAX_CHECKPOINTS", whole = true },
    { scope = "char", path = "gearJournalLog", kind = "list", cap = 200, newest = "last", src = "GearJournal.MAX" },
    { scope = "char", path = "powerLog", kind = "list", cap = 120, newest = "last", src = "CharacterGrowth.KEEP_POWER" },
    { scope = "char", path = "portfolio.list", kind = "list", cap = 200, newest = "last", src = "CharacterGrowth.KEEP_PORTFOLIO" },
    { scope = "char", path = "craftLog.items", kind = "map", cap = 200, src = "MarketIntel.LOG_MAX" },
    { scope = "char", path = "raidKillLog", kind = "map", cap = 20, age = "at", src = "RaidJournal.RAIDS" },
    { scope = "char", path = "adventureLearned.events", kind = "list", cap = 30, newest = "last", age = "at", src = "AdventureLearning.KEEP_EVENTS" },
    { scope = "char", path = "adventureLearned.rates", kind = "map", cap = 30, age = "at", src = "AdventureLearning.KEEP_RATES" },
    -- Account wide
    { scope = "account", path = "townTransfers", kind = "list", cap = 64, newest = "last", src = "ConnectedTrip.TRANSFERS" },
    { scope = "account", path = "deathReports", kind = "list", cap = 10, newest = "first", src = "DeathReport.KEEP" },
    { scope = "account", path = "reports", kind = "list", cap = 200, newest = "last", src = "StepReport.MAX" },
    -- 10.0 (10-108): the pace log's last steps timed one by one (three small fields each).
    { scope = "account", path = "paceSteps", kind = "list", cap = 2000, newest = "last", src = "PaceLog.STEPS_MAX" },
    -- 9.0 (9046): escort walks you recorded (Escorts.lua), one per escort quest.
    { scope = "account", path = "escortWalks", kind = "map", cap = 50, age = "at", src = "Escorts.MAX_WALKS" },
    -- 10.0 (10-307): stack sizes the game told, so the bag warning needn't guess (item -> size).
    { scope = "account", path = "itemStacks", kind = "map", cap = 300, src = "ZoneBags.STACK_KEEP" },
    { scope = "account", path = "legacy.chars", kind = "map", cap = 60, age = "last", src = "Legacy.KEEP_CHARS" },
    -- 8.0 route intelligence (RouteKnowledge.lua): learned leg times (200 legs) and your own routes
    -- (100), the newest RouteKnowledge.SAMPLES times each, for the account (the feature drops the
    -- oldest legs and routes itself as it writes); contested places per character.
    { scope = "account", path = "routeTimes", kind = "each", child = "s", cap = 5, maxChildren = 200, src = "RouteKnowledge.SAMPLES" },
    { scope = "account", path = "routeJourneys", kind = "each", child = "s", cap = 5, maxChildren = 100, src = "RouteKnowledge.SAMPLES" },
    { scope = "char", path = "routeBusy", kind = "map", cap = 60, age = "at", src = "RouteKnowledge.MAX_SPOTS" },
    { scope = "account", path = "legacy.past", kind = "list", cap = 100, newest = "last", src = "Legacy.KEEP_PAST" },
    { scope = "account", path = "deathSkips", kind = "list", cap = 200, newest = "last", src = "DeathSkip.KEEP" },
    -- 8.0: guide drafts made by the generator (GuideGenerator.lua), newest first.
    { scope = "account", path = "guideDrafts.list", kind = "list", cap = 15, newest = "first", age = "at", src = "GuideGen.MAX_DRAFTS" },
    { scope = "account", path = "extensionChoices", kind = "map", cap = 64, src = "Extensions.MAX_CHOICES" },
    -- 8.0 phase 24: where you met NPCs (off by default), your data notes and the data's history
    -- (dataHistory.sigs is one text per kind, at most DataIntel.SIG_CAP entities in all).
    { scope = "account", path = "dataSightings", kind = "map", cap = 400, age = "at", src = "DataSources.SEEN_CAP" },
    { scope = "account", path = "dataCorrections", kind = "list", cap = 50, newest = "last", age = "at", src = "DataIntel.CORRECTIONS_CAP" },
    -- 9.0 (9045): /ag perf live, one sample per measured login (perfLive.left is how many are still to come).
    { scope = "account", path = "perfLive.samples", kind = "list", cap = 20, newest = "last", age = "at", src = "Performance.LIVE_CAP" },
    { scope = "account", path = "logisticsTransfers", kind = "list", cap = 40, newest = "last", age = "at", src = "Logistics.MAX_TRANSFERS" },
    { scope = "account", path = "dataHistory.versions", kind = "list", cap = 12, newest = "last", age = "at", src = "DataIntel.HISTORY_VERSIONS" },
    -- 8.1 Class Academy: the lessons each character finished (ClassAcademy.lua).
    { scope = "char", path = "classAcademy.done", kind = "map", cap = 200, age = "at", src = "ClassAcademy.KEEP_DONE" },
    { scope = "account", path = "dataHistory.changes", kind = "list", cap = 300, newest = "last", age = "at", src = "DataIntel.HISTORY_CHANGES" },
    -- 8.1 Hardcore guardian: dangerous fights (off by default), your retreat spots and zone notes,
    -- and the survival milestones a character has reached (one flag per milestone).
    { scope = "account", path = "hcIncidents", kind = "list", cap = 200, newest = "last", age = "at", src = "HardcoreIncidents.KEEP" },
    { scope = "account", path = "hcRetreats", kind = "list", cap = 60, newest = "last", src = "HardcorePanel.KEEP" },
    { scope = "account", path = "hcZoneNotes", kind = "map", cap = 100, age = "at", src = "HardcorePanel.NOTES" },
    -- 9.0 (9220): each guide's safety evidence as you last had it, to flag a revision that loses some.
    { scope = "account", path = "hcGuideSafety", kind = "map", cap = 40, age = "at", src = "HardcoreGuardian.SAFETY_GUIDES" },
    { scope = "char", path = "hcMilestones.got", kind = "map", cap = 60 },
    -- 8.1 professions: limited-stock recipes seen at vendors (off by default), a few visits each,
    -- and crafting orders you type in (open and handed over).
    { scope = "account", path = "recipeStock", kind = "each", child = "visits", cap = 20, maxChildren = 150, src = "RecipeHunt.MAX_VISITS" },
    { scope = "account", path = "repHistory", kind = "each", child = "log", cap = 200, maxChildren = 30, src = "RepHistory.KEEP" },
    { scope = "account", path = "gatherObs", kind = "map", cap = 120, age = "last", src = "GatheringIntel.MAX_MAPS" },
    { scope = "account", path = "gatherRoutes", kind = "list", cap = 10, newest = "first", age = "at", src = "GatheringIntel.MAX_ROUTES" },
    -- The workshop owns its order limit. Generic history pruning cannot
    -- determine whether a customer's materials or reservations are settled.
    -- 8.1 phase 10: the encounter journal (off by default) and the bosses you marked as learned.
    { scope = "char", path = "encounterObservations", kind = "map", cap = 150, age = "at", src = "InstanceMastery.JOURNAL_MAX" },
    { scope = "char", path = "encounterStudied", kind = "map", cap = 300, age = "at", src = "InstanceMastery.STUDIED_MAX" },
    -- 9.0 (9138): travel unlocks you marked done yourself (RouteAnalysis.lua).
    { scope = "char", path = "travelUnlocks", kind = "map", cap = 50, age = "at", src = "RouteAnalysis.UNLOCK_KEEP" },
    -- 8.2 phase 25: how often you use each part of AetherGuide (off by default), one count per part.
    { scope = "account", path = "productUsage.systems", kind = "map", cap = 32, age = "last", src = "ProductSystems.MAX_SYSTEMS" },
    -- 8.3 trading desk (TradingDesk.lua): the items you watch and your price alerts, one entry per
    -- item each; tradeDesk.fees holds two numbers you set.
    { scope = "account", path = "tradeDesk.watch", kind = "map", cap = 60, age = "at", src = "TradingDesk.MAX_WATCH" },
    { scope = "account", path = "tradeDesk.alerts", kind = "map", cap = 60, age = "at", src = "TradingDesk.MAX_ALERTS" },
    -- 9.0 accounting (Accounting.lua): your answers to unmatched trades and your outlier decisions.
    { scope = "account", path = "tradeDesk.resolved", kind = "map", cap = 100, age = "at", src = "Accounting.MAX_RESOLVED" },
    { scope = "account", path = "tradeDesk.review", kind = "map", cap = 100, age = "at", src = "Accounting.MAX_REVIEW" },
    -- 8.3 challenge rules: the runs going (each journal capped by ChallengeRules.JOURNAL) and the finished ones.
    { scope = "char", path = "challengeRuns.runs", kind = "list", cap = 3, newest = "last", src = "ChallengeRules.MAX_RUNS" },
    { scope = "char", path = "challengeRuns.history", kind = "list", cap = 30, newest = "first", src = "ChallengeRules.KEEP_HISTORY" },
    { scope = "account", path = "challengeRecords", kind = "map", cap = 40, src = "ChallengeRules.KEEP_RECORDS" },
    { scope = "account", path = "challengeDefs", kind = "list", cap = 20, newest = "last", src = "ChallengeRules.KEEP_DEFS" },
    -- 8.2 phase 05: the combat journal (off by default): this character's fights, and what you
    -- learned about each enemy for the account (a few spells and counts each).
    { scope = "char", path = "combatFights", kind = "list", cap = 50, newest = "last", age = "at", src = "CombatJournal.KEEP_FIGHTS" },
    { scope = "account", path = "combatEnemies", kind = "map", cap = 300, age = "at", src = "CombatJournal.KEEP_ENEMIES" },
    -- 8.2 collections: what each character has (off by default), one record per character,
    -- each at most Completionist.MAX_KEYS collectibles.
    { scope = "account", path = "collectAtlas", kind = "map", cap = 50, age = "at", src = "Completionist.MAX_CHARS" },
    -- 9.0 (9240): what the data claimed about each collectible at the last version you checked
    -- (the changes waiting for your review beside it are cut to Completionist.REVIEW_MAX as written).
    { scope = "account", path = "collectClaims.c", kind = "map", cap = 1000, src = "Completionist.CLAIMS_MAX" },
    -- 9.0 route checkpoints (off by default): the last hand-in on each path of a route, by quest.
    { scope = "char", path = "campaignCheckpoints", kind = "each", child = "list", cap = 12, maxChildren = 40, src = "CampaignContinuity.CHECKPOINTS" },
    -- 9.0 (9280): settings rollback points, the newest SettingsShare.MAX_POINTS.
    { scope = "account", path = "settingsPoints", kind = "list", cap = 5, newest = "last", src = "SettingsShare.MAX_POINTS" },
    -- 9.0 travel tips on Today (TimePlan.lua): the tips shown or hidden, one time each.
    { scope = "char", path = "timePlanSeen", kind = "map", cap = 60, src = "TimePlan.SEEN_MAX" },
}

-- Saved keys that are not histories, with why they stay small. A setting
-- (anything registered with RegisterSetting) is exempt without being listed.
local S, U, K = "state", "yours", "keyed"
HB.EXEMPT = {
    walkthroughRuns = K, -- One current run per walkthrough, keyed by authored boss index.
    companionDisplay = U, -- Fixed display fields and one prior copy for account or character.
    longPlans = U, -- One commitment, two cycles, outing, private supplies and rank samples.
    supplyDispatch = U, -- One opt-in, locally matched supply transfer.
    journeyGoals = U, -- Up to 24 explicit goals, including completed goals. The player chooses which to retire.
    studioDrafts = U, -- Eight private working drafts and bounded release copies.
    townPlan = S, -- One editable itinerary, up to eight stops and 24 unit values.
    tripAtlas = S, tripStanding = S, tripSeats = S, tripRunNote = S, -- One character, bounded plans, no roster history.
    tripIncoming = S, -- Current character's bounded, manually marked auction receipts.
    connectedTrip = S, tripSavings = S, tripFunds = S, -- One paused chapter and bounded local goals.
    campaignField = S, -- Opt-in per-character observations, capped in CampaignField.lua.
    campaignRepair = S, -- Current recovery target and saved rejoin context.
    campaignZoneScope = S, -- Last reviewed zone, bounded aggregate only.
    levelingPlan = U, -- Named preferences belong to this character.
    craftOrders = U, -- Player-owned open orders survive history cleanup.
    -- Progress and place: one entry per guide the character has opened. SavedData.lua lets go of the
    -- ones no installed pack has, half a year after the last visit.
    activeGuideId = S, stepIndex = S, guideProgress = S, skippedSteps = S, routeChoices = S, pathProgress = S,
    paused = S, pinnedStep = S, resumePoint = S, lastSeen = S, lastSession = S, lastWeek = S, trip = S, travel = S,
    walkthroughReturn = S, safeMode = S, startOffer = S, townTrainedLevel = S, talentSpec = S, eventReminderDay = S,
    dismissedZonePrompts = S, gearDismissed = S, hiddenQuestsIgnored = S, masteredZones = S, profMilestonesSaid = S, worldFeats = S,
    dungeonAfter = S, dungeonRole = S, dungeonRunNow = S, raidRole = S, farmSession = S, fishSession = S, paceLogLast = S,
    goalLevel = S, rewardPlan = S, shopTargets = S, referenceTransport = S, routeRecording = S, endgame = S,
    campaignXPCheckpoints = S, adaptive = S, adventure = S, challenges = S, craftProjects = S, craftReserves = S, knownRecipes = S,
    moneyTrend = S, paceLog = S, splits = S, trainerCosts = S, dropLuck = S, milestones = S, reminders = S,
    goals = U, mySteps = U, ownSettings = S, ownSettingsOn = S, collectGoals = U,
    evidence = S, -- 9.0 (9109): observations read to mark them for checking again; each part is capped where it is kept
    -- 7.0: things the player makes, each capped by its feature (sets 8, profiles 6,
    -- dungeon plan 20, studio batch/templates/scenarios/published/rules 50/20/20/15/30, the
    -- audit trail of changes across routes 30 (StudioPro.MAX_AUDIT) and the last batch edit or
    -- search and replace, one undo),
    -- and level times per character (60 each, kept by CharacterGrowth).
    gearSets = U, prepProfiles = U, dungeonPlanList = U, studioPro = U, altProgress = K,
    dashWorkspaces = U,
    anniversaryDay = S,
    placeNotesSeen = K, -- one flag per zone map whose history note was shown: bounded by the number of maps
    glossarySeen = K, -- 8.0: times each glossary word was explained, one number per word in StepExperience.GLOSSARY
    myCampaign = U,
    dashHidden = S, dashLength = S, dashMoney = S, dashPanels = S, dashSeenVersions = S, dashTags = S,
    -- Account state, look and first-run flags
    -- Remastered has two schema stamps, one objective, two choice flags,
    -- one stop flag and a rolling window of up to 32 character-local IDs.
    remasterSchema = S, rewardConsent = S, rewardReviewPending = S,
    journeyCheckpoint = S, journeyStopped = S, journeyReceipts = S,
    arrowPoint = S, arrowScale = S, arrowSize = S, autoInteract = S, autoPickReward = S, autoSuggestZone = S, autoWaypoint = S,
    bagSlots = S, bagWarnFree = S, compact = S, developmentSaveSchema = S, favoriteGuides = U, firstRun = S, focusSaved = S,
    focusStep = S, focusUntil = S, gamepadOffered = S, gearAdvisor = S, glass = S, guidance = S, guideLikes = U,
    guideMenuAllFactions = S, hidden = S, keyPreset = S, lastTipDay = S, lastTrim = S, leftHandedApplied = S, liteOff = S,
    locked = S, look363 = S, lookVersion = S, minimapAngle = S, noteLocale = S, panels = S, point = S, rareWatch = S,
    rewardRuleList = U, seenNews = S, sessionOpen = S, showMinimap = S, showStepList = S, size = S, smartOrder = S,
    smartTipShown = S, smartTravel = S, soundChoices = S, soundEnabled = S, stepPreviewCount = S, tourSeen = S, xpToLevel = S,
    glassTourSeen = S, -- 10.0 (10-201): the Modern Glass tour was shown on this account (one flag)
    communityTipsMuted = U, guildOfficerRanks = U,
    noticeRuleList = U, trackerProfileSets = U, trackerProfileBase = S, onboarding = S,
    -- Your own work: never pruned
    importedGuides = U, recordedGuides = U, myPins = U, notebook = U, stepNotes = U, guideVersions = U, caveImports = U,
    -- Keyed by something the game has a fixed number of (a class, a realm, a quest, an item, a map, a dungeon,
    -- a guide), one small record each, so the table is as big as the game's list at most.
    auctionPrices = K, blockedActions = K, barTouches = K, challengeBest = K, characters = K, classPace = K, communityTips = K,
    conflictsSeen = K, craftRecipes = K, crateFills = K, fishing = K, flightTimes = K, gatherHeat = K, grindRates = K,
    guideRatings = K, guildData = K, guildDungeonTimes = K, paceLogOrder = K, profChars = K, profCooldowns = K,
    profPrices = K, profReagents = K, profStock = K, quarantine = K, questLearn = K, questRate = K, questXPRewards = K, questVerification = K,
    rareSightings = K, routeProfit = K, splitBests = K, stepFeedback = K, storyCache = K, vendorPrices = K, vendorStock = K,
    worldBossLog = K, zoneCrowdLog = K,
    -- 8.0 leveling lab: one small summary (six numbers) per character level, at most 60.
    xpSources = K,
    -- 8.1 equipment lab: your own scoring profiles, at most GearProfiles.MAX (6), one weight per stat.
    gearProfiles = U,
    -- 8.1: where you put the emergency panel.
    hcPanelPos = S,
    -- 8.1 Class Academy: your own talent plan, at most TalentPlanner.MAX_PLAN (51) points.
    talentPlan = U,
    -- 8.2 interface: your workflows (Workflows.MAX 12 of 10 steps), your accessibility profiles
    -- (AccessProfiles.MAX 8), your own home rows (DashWidgets.MAX 6), and the tool suggestions you
    -- hid (one flag per suggestion, ToolFinder.RULES, at most ToolFinder.MAX_DISMISSED).
    agWorkflows = U, accessProfiles = U, dashWidgets = U, toolHintsDismissed = K,
    -- 8.2 phase 25: the parts of AetherGuide you turned off, the activities you picked, skipped
    -- suggestions and the last version you played: each keyed by a fixed list (ProductSystems.lua).
    product = S,
    -- 8.3 group tools: the quests and materials you picked to share, at most
    -- GroupPlans.MAX_QUESTS (8) and GroupPlans.MAX_MATS (15); 9.0 (9251) adds the snapshot
    -- fields you picked, one flag per field of GroupShare.FIELDS (5).
    groupAdventure = U,
    -- 8.2 wardrobe: the looks you wish for, at most Wardrobe.MAX_GOALS (10).
    wardrobeGoals = U,
    -- 9.0 interface (9263-9268): your pinned commands (DashboardSettings.PIN_MAX 8 words), each
    -- workspace's compact panels (DashboardPanels: one flag per panel, at most Workspaces.MAX + 1
    -- workspaces), the one layout reset you can undo (Windows.lua: the window places it changed)
    -- and the settings from before the first-run setup (ProductExperience: one value per setting).
    pinnedCommands = U, dashDensity = U, layoutUndo = S, onboardingUndo = S,
    -- 9.0 (9160): the max-level checklist items you ticked by hand, one flag per item of
    -- CampaignContinuity.TransitionPlan (a fixed list).
    maxLevelChecklist = U,
    -- 9.0 (9294): your review verdicts on shared routes, four parts each, at most
    -- CommunityContent.MAX_REVIEWS (40) routes; /ag studio community rubric clear.
    communityReviews = U,
    -- 9.0 (9206): the price your trainer asked for a talent reset, the last one only.
    respecSeen = S,
    -- 9.0 (9217): your changes to the Hardcore preparation rules, at most HardcoreGuardian.MAX_EDITS (16).
    hcPrepRules = U,
    -- 9.0 (9238): the collectibles you said you have, at most Collections.MAX_CONFIRMED (200).
    collectConfirmed = U,
    -- 9.0 (9241-9249): endgame planning you entered: quests marked done by hand
    -- (EndgameActivities.MAX_CONFIRMED 200), reminders (MAX_REMINDERS 20), rewards noted as
    -- waiting (MAX_REWARDS 30), planned activities (MAX_PLAN 12) and the group sizes you want.
    endgameActivities = U,
}

---------------------------------------------------------------------------
-- 9.0 personal data (9274-9276, 9279): what each history is for, how much
-- room it takes, deleting one kind, how long dated records are kept, and
-- the inventory of everything kept.
---------------------------------------------------------------------------
-- The kind of each history, by the first part of its path. "yours" holds
-- things you made or set up (open orders, retreat spots, rules, rollback
-- points): never deleted from here.
HB.CATEGORY_OF = {
    discoveryLog = "exploration", discoverySeen = "exploration", passport = "exploration", loreLog = "exploration",
    loreVisits = "exploration", screenshotLog = "exploration", chronicle = "exploration", memoryBook = "exploration",
    feats = "exploration", collectAtlas = "exploration",
    travelLog = "travel", routeTimes = "travel", routeJourneys = "travel", routeBusy = "travel", travelUnlocks = "travel", gatherObs = "travel", gatherRoutes = "travel",
    escortWalks = "travel",
    closeCalls = "combat", survivalHistory = "combat", dangerCalibration = "combat", combatFights = "combat", combatEnemies = "combat",
    deathReports = "combat", deathSkips = "combat", hcIncidents = "combat", hcMilestones = "combat", encounterObservations = "combat",
    raidVisits = "combat", raidKillLog = "combat", dungeonRuns = "combat", pvpWeeks = "combat",
    spending = "economy", investments = "economy", wealthLog = "economy", profLedger = "economy", craftLog = "economy",
    recipeStock = "economy", farmSessions = "economy", fishSessions = "economy", logisticsTransfers = "economy",
    abandonLog = "activity", notices = "activity", adventureLog = "activity", recFeedback = "activity", adventureLearned = "activity",
    productUsage = "activity", powerLog = "activity", portfolio = "activity", gearJournalLog = "activity", repHistory = "activity",
    classAcademy = "activity", encounterStudied = "activity", legacy = "activity", challengeRecords = "activity",
    timePlanSeen = "activity", paceSteps = "guides",
    recentGuides = "guides", guideTrail = "guides", stepHistory = "guides", slowSteps = "guides", reports = "guides", guideDrafts = "guides",
    recentGuides = "guides", guideTrail = "guides", stepHistory = "guides", dungeonNudges = "guides", slowSteps = "guides", reports = "guides", guideDrafts = "guides",
    recentGuides = "guides", guideTrail = "guides", stepHistory = "guides", zoneShopSeen = "guides", slowSteps = "guides", reports = "guides", guideDrafts = "guides",
    dataSightings = "data", dataCorrections = "data", dataHistory = "data", perfLive = "data", itemStacks = "data",
    checkpoints = "yours", craftOrders = "yours", hcRetreats = "yours", hcZoneNotes = "yours", challengeRuns = "yours",
    townTransfers = "yours", challengeDefs = "yours", tradeDesk = "yours", extensionChoices = "yours", settingsPoints = "yours",
    hcGuideSafety = "guides", campaignCheckpoints = "guides", collectClaims = "data", collectConfirmed = "yours",
}
HB.CATEGORIES = { "exploration", "travel", "combat", "economy", "activity", "guides", "data", "yours" }
HB.CATEGORY_LABEL = {
    exploration = L["Exploration and story"], travel = L["Travel and routes"], combat = L["Fights, danger and dungeons"],
    economy = L["Money, trade and crafting"], activity = L["Activity and suggestions"], guides = L["Guide history"],
    data = L["Data notes and measurements"], yours = L["Things you set up"],
}
HB.DELETABLE = { exploration = true, travel = true, combat = true, economy = true, activity = true, guides = true, data = true }

-- The setting that turns a history on, when one does (they start off).
HB.GATES = {
    discoveryLog = "discoveryJournal", discoverySeen = "discoveryJournal", passport = "explorationPassport", travelLog = "travelHistory",
    combatFights = "combatJournal", combatEnemies = "combatJournal", screenshotLog = "screenshotJournal", hcIncidents = "recordIncidents",
    hcMilestones = "survivalMilestones", wealthLog = "wealthHistory", productUsage = "usageInsights", gatherObs = "gatherObservations",
    gatherRoutes = "gatherObservations", collectAtlas = "rememberCollections", loreVisits = "storyPlaceVisits", adventureLog = "adventureLogging",
    chronicle = "chronicleKeep", loreLog = "loreJournal", spending = "recordSpending", investments = "recordTrades",
    recipeStock = "recipeStockWatch", encounterObservations = "encounterJournal", survivalHistory = "keepSurvivalHistory",
    routeTimes = "routeLearning", routeJourneys = "routeLearning", routeBusy = "routeCongestion",
    escortWalks = "escortPathRecord", campaignCheckpoints = "branchCheckpoints",
}
-- How to take a copy of a kind of data with you.
HB.EXPORTS = { exploration = "/ag journal export", settings = "/ag settings export", progress = "/ag savedata progress export" }

function HB.CategoryOf(rule) return HB.CATEGORY_OF[tostring(rule.path):match("^[^.]+")] or "activity" end

-- About how many bytes a value takes in the saved variables file. Pure.
function HB.Size(v, depth)
    local t = type(v)
    if t == "string" then return #v + 3 end
    if t == "number" then return #tostring(v) + 1 end
    if t == "boolean" then return v and 5 or 6 end
    if t ~= "table" then return 4 end
    depth = (depth or 0) + 1
    if depth > 12 then return 4 end
    local n = 4
    for k, x in pairs(v) do n = n + HB.Size(k, depth) + HB.Size(x, depth) + 6 end
    return n
end

local function Resolve0(root, path)
    local t, parent, last = root, nil, nil
    for part in tostring(path):gmatch("[^.]+") do
        if type(t) ~= "table" then return nil end
        parent, last, t = t, part, t[part]
    end
    return t, parent, last
end

-- 9274: { [category] = { entries, bytes, paths = { [path] = { entries, bytes, scope } } } } and the totals.
function HB:Budget(db, cdb)
    db, cdb = db or AetherGuideDB, cdb or AetherGuideCharDB
    local out, total = {}, { entries = 0, bytes = 0 }
    local sizes = self:Sizes(db, cdb)
    for _, rule in ipairs(self.RULES) do
        local root = rule.scope == "char" and cdb or db
        local t = type(root) == "table" and Resolve0(root, rule.path) or nil
        local cat = HB.CategoryOf(rule)
        local c = out[cat] or { entries = 0, bytes = 0, paths = {} }
        out[cat] = c
        local n, b = sizes[rule.path] or 0, type(t) == "table" and HB.Size(t) or 0
        c.paths[rule.path] = { entries = n, bytes = b, scope = rule.scope }
        c.entries, c.bytes = c.entries + n, c.bytes + b
        total.entries, total.bytes = total.entries + n, total.bytes + b
    end
    return out, total
end

local function KB(b) return b >= 1024 and ("%.1f KB"):format(b / 1024) or ("%d bytes"):format(b) end
HB.KB = KB

function HB:BudgetLines()
    local by, total = self:Budget()
    local lines = { (L["Histories: %d records, about %s in all."]):format(total.entries, KB(total.bytes)) }
    for _, cat in ipairs(HB.CATEGORIES) do
        local c = by[cat]
        if c and c.entries > 0 then
            local top, tb = nil, -1
            for path, p in pairs(c.paths) do if p.bytes > tb then top, tb = path, p.bytes end end
            lines[#lines + 1] = (L["%s: %d records, about %s (largest: %s)."]):format(HB.CATEGORY_LABEL[cat], c.entries, KB(c.bytes), top)
        end
    end
    return lines
end

-- 9275: delete one kind of history (never "yours", never guide progress or
-- settings: only the paths of that kind's rules). Returns records removed,
-- or nil and why.
function HB:DeleteCategory(cat, db, cdb)
    if not HB.DELETABLE[cat] then return nil, "kept" end
    db, cdb = db or AetherGuideDB, cdb or AetherGuideCharDB
    local removed = 0
    local sizes = self:Sizes(db, cdb)
    for _, rule in ipairs(self.RULES) do
        if HB.CategoryOf(rule) == cat then
            local root = rule.scope == "char" and cdb or db
            local t, parent, last = Resolve0(type(root) == "table" and root or {}, rule.path)
            if type(t) == "table" and parent then
                removed = removed + (sizes[rule.path] or 0)
                parent[last] = nil
            end
        end
    end
    E:FireEvent("HISTORY_DELETED", cat)
    return removed
end

-- "explor", "Exploration" -> the category id. Pure.
function HB.FindCategory(text)
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    for _, cat in ipairs(HB.CATEGORIES) do
        if cat == text or cat:sub(1, #text) == text then return cat end
    end
    for _, cat in ipairs(HB.CATEGORIES) do
        if HB.CATEGORY_LABEL[cat]:lower():find(text, 1, true) then return cat end
    end
    return nil
end

-- 9276: how long dated records are kept. A shorter window prunes dated
-- records sooner; records without a date, and everything listed in EXEMPT,
-- are kept by their size limits alone.
HB.KEEP_CHOICES = { 30, 90, 180, 365, 730 }
E:RegisterSetting({
    key = "historyKeepDays", section = "other", default = 730,
    label = L["Keep dated history for"],
    tooltip = L["Records with a date older than this are removed at login and logout. Guide progress, settings and things you made are never removed. /ag savedata keep explains."],
    choices = {
        { value = 30, label = L["30 days"] }, { value = 90, label = L["90 days"] }, { value = 180, label = L["Half a year"] },
        { value = 365, label = L["A year"] }, { value = 730, label = L["Two years"] },
    },
})

function HB.KeepDays()
    local d = tonumber(E:GetSetting("historyKeepDays"))
    for _, c in ipairs(HB.KEEP_CHOICES) do if c == d then return d end end
    return HB.MAX_AGE_DAYS
end

-- Map entries whose `age` field is older than maxAge go. Pure on the map.
function HB.CutMapAge(map, age, now, maxAge)
    if type(map) ~= "table" or not age then return 0 end
    local oldest = now - maxAge
    local gone = 0
    for k, v in pairs(map) do
        local t = type(v) == "table" and tonumber(v[age]) or nil
        if t and t > 0 and t < oldest then map[k] = nil; gone = gone + 1 end
    end
    return gone
end

function HB.ExemptionLines()
    local counts = { state = 0, yours = 0, keyed = 0 }
    for _, why in pairs(HB.EXEMPT) do counts[why] = (counts[why] or 0) + 1 end
    return {
        (L["Dated history is kept for %d days."]):format(HB.KeepDays()),
        (L["Never removed by age: guide progress and other state (%d kinds), things you made (%d kinds, such as imported guides, pins and notes)."]):format(counts.state, counts.yours),
        (L["Kept by the game's own limits: %d kinds with one record per quest, item, zone or character."]):format(counts.keyed),
        L["Records without a date stay until their size limit."],
    }
end

-- 9279: everything AetherGuide keeps, kind by kind: { { id, label, where,
-- entries, bytes, gates = { { key, label, default, on } }, export, deletable } }.
HB.WHERE = {
    account = L["AetherGuideDB: this account, in the WTF/Account/<account>/SavedVariables folder"],
    char = L["AetherGuideCharDB: this character, in the WTF/Account/<account>/<realm>/<character>/SavedVariables folder"],
}

function HB:Inventory()
    local by = self:Budget()
    local defs = {}
    for _, def in ipairs(E.settingDefs or {}) do defs[def.key] = def end
    local rows = {}
    rows[#rows + 1] = { id = "settings", label = L["Settings"], where = { HB.WHERE.account }, gates = {}, export = HB.EXPORTS.settings,
        note = L["Your choices in the settings and the tracker's look. Kept until you change them."] }
    rows[#rows + 1] = { id = "progress", label = L["Guide progress"], where = { HB.WHERE.char }, gates = {}, export = HB.EXPORTS.progress,
        note = L["The guide each character is on and its place in every guide. Never removed by age."] }
    for _, cat in ipairs(HB.CATEGORIES) do
        local c = by[cat]
        local row = { id = cat, label = HB.CATEGORY_LABEL[cat], where = {}, gates = {}, entries = c and c.entries or 0,
            bytes = c and c.bytes or 0, export = HB.EXPORTS[cat], deletable = HB.DELETABLE[cat] == true, paths = {} }
        local scopes, seenGate = {}, {}
        for _, rule in ipairs(self.RULES) do
            if HB.CategoryOf(rule) == cat then
                scopes[rule.scope] = true
                row.paths[#row.paths + 1] = rule.path
                local g = HB.GATES[tostring(rule.path):match("^[^.]+")]
                if g and defs[g] and not seenGate[g] then
                    seenGate[g] = true
                    row.gates[#row.gates + 1] = { key = g, label = defs[g].label and L[defs[g].label] or g, default = defs[g].default, on = E:GetSetting(g) == true }
                end
            end
        end
        if scopes.account then row.where[#row.where + 1] = HB.WHERE.account end
        if scopes.char then row.where[#row.where + 1] = HB.WHERE.char end
        rows[#rows + 1] = row
    end
    return rows
end

function HB:InventoryLines()
    local out = { L["What AetherGuide keeps on this computer. Nothing is sent anywhere unless you copy it out yourself."] }
    for _, r in ipairs(self:Inventory()) do
        local head = r.label
        if r.entries then head = (L["%s: %d records, about %s"]):format(r.label, r.entries, KB(r.bytes or 0)) end
        out[#out + 1] = head .. "."
        if r.note then out[#out + 1] = "  " .. r.note end
        for _, w in ipairs(r.where) do out[#out + 1] = "  " .. (L["Kept in %s."]):format(w) end
        if #r.gates > 0 then
            local bits = {}
            for _, g in ipairs(r.gates) do
                bits[#bits + 1] = (L["%s (starts %s, now %s)"]):format(g.label, g.default and L["on"] or L["off"], g.on and L["on"] or L["off"])
            end
            out[#out + 1] = "  " .. (L["Recorded only with: %s."]):format(table.concat(bits, ", "))
        elseif r.paths then
            out[#out + 1] = "  " .. L["Kept as you use the features that make it."]
        end
        if r.export then out[#out + 1] = "  " .. (L["Take a copy: %s."]):format(r.export) end
        if r.deletable then out[#out + 1] = "  " .. (L["Delete it: /ag savedata delete %s."]):format(r.id) end
    end
    return out
end

---------------------------------------------------------------------------
-- Pruning
---------------------------------------------------------------------------
local function Now() return (time and time()) or os.time() end

local function Resolve(root, path)
    local t, parent, last = root, nil, nil
    for part in tostring(path):gmatch("[^.]+") do
        if type(t) ~= "table" then return nil end
        parent, last, t = t, part, t[part]
    end
    return t, parent, last
end

local function CountKeys(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

-- Cut a list to cap entries (newest kept) and drop entries older than maxAge.
-- Returns how many went, and the entries removed.
function HB.CutList(list, cap, newest, age, now, maxAge)
    local removed = {}
    if type(list) ~= "table" then return 0, removed end
    if age then
        local oldest = (now or Now()) - (maxAge or HB.KeepDays() * DAY)
        for i = #list, 1, -1 do
            local e = list[i]
            local t = type(e) == "table" and tonumber(e[age]) or nil
            if t and t > 0 and t < oldest then removed[#removed + 1] = list[i]; table.remove(list, i) end
        end
    end
    local first = newest == "first"
    while #list > cap do
        local e
        if first then e = table.remove(list) else e = table.remove(list, 1) end
        removed[#removed + 1] = e
    end
    return #removed, removed
end

function HB.CutMap(map, cap, age)
    if type(map) ~= "table" then return 0 end
    local n = CountKeys(map)
    if n <= cap then return 0 end
    local keys = {}
    for k, v in pairs(map) do
        keys[#keys + 1] = { k = k, t = (age and type(v) == "table" and tonumber(v[age])) or 0 }
    end
    table.sort(keys, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return tostring(a.k) < tostring(b.k)
    end)
    local gone = 0
    for i = 1, n - cap do map[keys[i].k] = nil; gone = gone + 1 end
    return gone
end

function HB.CutKeyDays(map, cap)
    if type(map) ~= "table" then return 0 end
    local keys = {}
    for k in pairs(map) do keys[#keys + 1] = k end
    if #keys <= cap then return 0 end
    table.sort(keys, function(a, b) return tonumber(a) < tonumber(b) end)
    local gone = 0
    for i = 1, #keys - cap do map[keys[i]] = nil; gone = gone + 1 end
    return gone
end

-- Apply one rule to the saved tables. Returns the number of entries removed.
function HB:Apply(rule, db, cdb, now)
    local root = rule.scope == "char" and cdb or db
    if type(root) ~= "table" then return 0 end
    local t, parent, last = Resolve(root, rule.path)
    if type(t) ~= "table" then
        -- Something that is not a table where a history belongs: leave it for DataRepair.
        return 0
    end
    if rule.kind == "list" then
        local n, removed = HB.CutList(t, rule.cap, rule.newest, rule.age, now)
        if n > 0 and rule.after then rule.after(parent, removed) end
        return n
    elseif rule.kind == "map" then
        local gone = 0
        -- A shorter window you chose (9276) ages out dated map entries too.
        if rule.age and HB.KeepDays() < HB.MAX_AGE_DAYS then gone = HB.CutMapAge(t, rule.age, now or Now(), HB.KeepDays() * DAY) end
        return gone + HB.CutMap(t, rule.cap, rule.age)
    elseif rule.kind == "keyDays" then
        return HB.CutKeyDays(t, rule.cap)
    elseif rule.kind == "each" then
        local gone = HB.CutMap(t, rule.maxChildren or 200, nil)
        for _, child in pairs(t) do
            if rule.whole then
                if type(child) == "table" then gone = gone + (HB.CutList(child, rule.cap, rule.newest or "last")) end
            elseif type(child) == "table" and type(child[rule.child]) == "table" then
                gone = gone + (HB.CutList(child[rule.child], rule.cap, rule.newest or "last"))
            end
        end
        return gone
    end
    return 0
end

-- Every rule at once. Returns total removed and { [path] = removed }.
function HB:PruneAll(db, cdb, now)
    db, cdb = db or AetherGuideDB, cdb or AetherGuideCharDB
    now = now or Now()
    local total, per = 0, {}
    for _, rule in ipairs(self.RULES) do
        local ok, n = pcall(self.Apply, self, rule, db, cdb, now)
        if ok and n and n > 0 then total = total + n; per[rule.path] = n
        elseif not ok and E.ReportError then E:ReportError("history bounds " .. rule.path, n) end
    end
    return total, per
end

-- How many entries every history holds now: { [path] = n }.
function HB:Sizes(db, cdb)
    db, cdb = db or AetherGuideDB, cdb or AetherGuideCharDB
    local out = {}
    for _, rule in ipairs(self.RULES) do
        local root = rule.scope == "char" and cdb or db
        local t = type(root) == "table" and Resolve(root, rule.path)
        if type(t) == "table" then
            if rule.kind == "each" then
                local n = 0
                for _, child in pairs(t) do
                    local l = rule.whole and child or (type(child) == "table" and child[rule.child])
                    if type(l) == "table" then n = n + CountKeys(l) end
                end
                out[rule.path] = n
            else
                out[rule.path] = CountKeys(t)
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- When it runs
---------------------------------------------------------------------------
-- At login, HB.RULES_PER_STEP rules a step behind the first frame (the
-- staged jobs of Foundation.lua), so the work stays small a frame and is
-- still done within about a second however many histories there are;
-- without jobs, all at once. And at logout.
HB.RULES_PER_STEP = 2
E:RegisterCallback("ENGINE_READY", function()
    local i = 0
    local queued = E.AddJob and E:AddJob("historyBounds", function()
        for _ = 1, HB.RULES_PER_STEP do
            i = i + 1
            local rule = HB.RULES[i]
            if rule then
                local ok, n = pcall(HB.Apply, HB, rule, AetherGuideDB, AetherGuideCharDB, Now())
                if not ok and E.ReportError then E:ReportError("history bounds " .. rule.path, n) end
            end
            if i >= #HB.RULES then return true end
        end
        return false
    end, { owner = "HistoryBounds" })
    if not queued then HB:PruneAll() end
end)

local events = AetherGuide:EventFrame("HistoryBounds")
AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
events:SetScript("OnEvent", function() HB:PruneAll() end)
