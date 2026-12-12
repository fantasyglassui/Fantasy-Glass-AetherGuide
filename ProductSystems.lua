-- AetherGuide/ProductSystems.lua
-- 8.2 phase 25 (Aether Product Experience): the big parts of AetherGuide as
-- systems you can turn off and on (8242), and which ones you use (8247).
--
--   Systems     AetherGuide's tools grouped into a dozen systems a player
--               recognises (quest helpers, dungeons and raids, professions,
--               gold, travel and exploring, ...). The guide itself, the
--               tracker, the arrow, settings and help are never a system:
--               they can't be turned off here.
--   Off         turning a system off takes away, cleanly and at once:
--                 * its /ag commands (they say it's off and how to turn it on)
--                 * its rows on the dashboard's home
--                 * its lines under the step (never the danger lines)
--                 * its timers (Development.lua's navigation tasks)
--                 * its game events (Foundation.lua's feature isolation:
--                   E.disabledFeatures, marked as your choice, not an error)
--                 * its suggestions in the Adventure Director
--                 * its activity center pages
--               Turning it on gives everything back. Nothing is unloaded or
--               lost: saved data stays as it was.
--   Usage       with "Notice which tools you use" on (off by default), each
--               time you use a system's command or page adds one to its count.
--               Only a count and the last time, one per system, on this
--               computer (AetherGuideDB.productUsage). /ag setup usage shows
--               what you use and what you never tried; clear forgets it.
-- The choices are account wide: AetherGuideDB.product.off = { system = true }.
-- Coordinates with ProductHelp.lua (help and tours for each system) and
-- ProductExperience.lua (the setup, /ag setup and the home row).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local PS = {}
E.ProductSystems = PS

PS.MAX_COUNT = 1000000   -- one system's count stops here
PS.MAX_SYSTEMS = 32      -- systems at most (the saved usage map's cap)
PS.RARE_DAYS = 21        -- used, but not for this many days: "not lately"
PS.NEW_DAYS = 7          -- usage needs this many days before "never used" means much

-- Activities the setup asks about (ProductExperience.lua), each with the
-- systems that serve it.
PS.ACTIVITIES = {
    { id = "questing", label = "Questing and leveling", systems = { "quests", "director", "leveling" } },
    { id = "dungeons", label = "Dungeons and raids", systems = { "dungeons", "character" } },
    { id = "professions", label = "Professions and crafting", systems = { "professions" } },
    { id = "gold", label = "Making gold", systems = { "gold" } },
    { id = "exploring", label = "Exploring the world", systems = { "travel" } },
    { id = "collecting", label = "Rares, events and collections", systems = { "events" } },
    { id = "group", label = "Playing with friends and guild", systems = { "group" } },
    { id = "story", label = "Stories and memories", systems = { "story" } },
    { id = "hardcore", label = "Hardcore and staying alive", systems = { "safety" } },
    { id = "routes", label = "Making my own routes", systems = { "studio" } },
}

-- The systems. words: /ag commands; homes: dashboard home rows; notes: lines
-- under the step; tasks: timers; owners: game-event owners; opps: Adventure
-- Director sources; pages: activity center pages. main: the command that
-- opens it. advanced: more than a new player needs at first.
PS.SYSTEMS = {
    { id = "director", label = "Adventure Director", blurb = "What's worth doing now, ranked, with why.",
      main = "next", topic = "guide",
      words = { "next", "blockers", "calendar", "continue", "decide", "forecast" },
      homes = { "director" }, notes = { "adventureDirector" },
      owners = { "AdventureDirector", "AdventureDirectorSlow", "AdventurePlanning" }, opps = { "blockers", "continuity" } },
    { id = "quests", label = "Quest helpers", blurb = "Quest cards, quests near you, quests to do together and help when a quest goes wrong.",
      main = "radar", topic = "quests",
      words = { "quest", "radar", "combos", "clashes", "questrep", "recover", "story", "hidden", "questrewards", "links" },
      homes = { "questRadar", "questProgress" },
      notes = { "questCombos", "questConflicts", "questRep", "questStory", "rewardForecast", "hiddenQuest", "questChain" },
      owners = { "QuestCombos", "QuestConflicts", "QuestForecast", "QuestStories", "QuestJourney", "QuestRewardChains" },
      opps = { "radar", "questRadar", "hidden", "questMissed", "questRewardChains", "handin" } },
    { id = "leveling", label = "Leveling lab", blurb = "Your pace, rested experience, split times and where your experience comes from.",
      main = "lab", topic = "quests",
      words = { "lab", "xprate", "pace", "splits", "rested" },
      homes = { "levelingLab" }, notes = { "pace", "restedPlan", "questXpRate", "adventurePace" },
      owners = { "LevelingLab", "XPSources", "Splits", "RestedPlan", "Pace", "QuestRate" }, opps = { "levelingZone" } },
    { id = "travel", label = "Travel and exploring", blurb = "Turn-by-turn directions, the atlas, places, a passport and where to explore next.",
      main = "discover", topic = "travel",
      words = { "gps", "journey", "discover", "places", "atlas", "passport", "regions", "expedition", "scenic",
          "unexplored", "travels", "lore", "secrets", "town", "depart", "mastery", "directory", "worldfeats" },
      homes = { "journey", "explore", "places", "trip", "travels", "world", "zoneStories" },
      notes = { "departure", "zoneStory" },
      tasks = { "passport", "travelHistory", "townVisit", "zoneStories", "discoverySecrets" },
      owners = { "Atlas", "Mastery", "Discovery", "Places", "Regions", "Lore", "TownVisit", "WorldFeats", "ZoneStories", "Itinerary" },
      opps = { "zoneStories", "worldFeats", "worldDiscovery", "expedition", "town", "zoneCompletion" } },
    { id = "safety", label = "Safety and Hardcore", blurb = "Readiness, hazards, survival history and the Hardcore guardian.",
      main = "risk", topic = "safety", warn = true,
      words = { "risk", "survival", "hazards", "readiness", "escapeprep", "hcjournal", "saferoute", "riskreward",
          "mydanger", "closecalls" },
      homes = { "hardcore", "hardcoreGuardian" },
      -- Never the danger lines (E.CRITICAL_NOTE_LINES: guardianPrep, riskReward...): they stay.
      notes = { "guardianChains", "readinessCheck", "escapePrep" },
      tasks = { "hardcorePanel" },
      owners = { "HardcoreGuardian", "HardcoreIncidents", "HardcorePanel", "HardcoreReadiness", "SurvivalHistory" } },
    { id = "professions", label = "Professions", blurb = "The workshop, recipe trees, crafting projects, materials and cooldowns.",
      main = "workshop", topic = "professions",
      words = { "workshop", "recipes", "recipeplan", "mats", "materials", "craftqueue", "crafts", "cooldowns", "tree",
          "project", "reserve", "makeorbuy", "ways", "collection", "unlocks", "nextcraft", "recipevendors" },
      homes = { "projects" },
      notes = { "profMaterials", "craftQueue", "craftProject", "professionPlan", "makeOrBuy", "profStock", "profCost",
          "recipeSources", "profAlts" },
      tasks = { "craftProjects", "professionTrainers" },
      owners = { "CraftProjects", "CraftProfit", "ProfessionCooldowns", "ProfessionMarket",
          "ProfessionReminders", "ProfessionAlts", "RecipeHunt", "RecipeCollection", "MaterialPlanner" },
      opps = { "recipeHunt", "rareRecipes", "nextcraft", "project", "cooldowns", "unlocks", "market.crafts" },
      pages = { "workshop" } },
    { id = "gold", label = "Gold and market", blurb = "Your wealth, prices and how sure they are, farms and gold goals.",
      main = "market", topic = "gear",
      words = { "market", "wealth", "ah", "prices", "goldplan", "goldgoal", "farms", "farmroutes", "sellplan",
          "expenses", "invest", "oppcost", "routegold", "goldhour", "pricecal" },
      homes = { "wealth", "goldOpportunities" },
      notes = { "auctionFlips", "routeProfit", "farmOpportunity" },
      owners = { "MarketIntel", "AuctionPrices", "Wealth", "Spending", "MoneyTrend", "GoldPlanner", "RouteProfit", "Economy" },
      opps = { "farm", "market.farms", "market.sell", "market.trade" } },
    { id = "dungeons", label = "Dungeons and raids", blurb = "Everything about an instance, briefings, boss cards, raid readiness and journals.",
      main = "instance", topic = "dungeons",
      words = { "instance", "raidjournal", "briefing", "checklist", "dungeonatlas", "prerun", "bosses", "bosscard",
          "encounter", "afterrun", "raidcheck", "ready", "attunements", "preraid", "signup", "council", "dungeonplan" },
      homes = { "dungeon", "instanceMastery" },
      notes = { "dungeonBriefing", "dungeonAfter", "raidTactics", "raidChecklist", "dungeonWishlist", "roleCards" },
      tasks = { "dungeonSync", "dungeonFloorYou" },
      owners = { "InstanceMastery", "RaidJournal", "RaidChecklist", "DungeonSync", "DungeonPrep", "DungeonGear",
          "PreRun", "LootCouncil", "RunHistory" },
      opps = { "dungeonPlan", "dungeonLoot" },
      pages = { "instance", "immastery", "imjournal", "imlearn", "imloot", "imquests", "imraidprep", "imroles",
          "imroutes", "imsupplies", "imtree", "briefing", "checklist", "raidj", "dplan", "dstats" } },
    { id = "character", label = "Class and character", blurb = "The class academy, your character's growth, training and talents.",
      main = "academy", topic = "quests",
      words = { "academy", "character", "classtips", "training", "rotation", "macros", "classprogress" },
      homes = { "character", "classAcademy" },
      notes = { "classTime", "spellRanks", "weaponSkills", "trainingForecast" },
      tasks = { "characterPower", "characterPortfolio" },
      owners = { "CharacterGrowth", "CharacterGrowthPortfolio", "AbilityCenter", "SpellRanks", "TrainingCost" },
      opps = { "classAcademy", "abilities", "training" } },
    { id = "group", label = "Group and guild", blurb = "Party help, group sync, guild boards, races and events.",
      main = "party", topic = "group",
      words = { "party", "groupsync", "lfg", "ghelp", "mentor", "friends", "gboard", "grace", "gevent", "gpush", "tips", "tip" },
      notes = { "party", "partyLoot", "partySplit", "groupSize", "guildNearby", "mentor", "groupFinder", "escortReady" },
      tasks = { "groupBar" },
      owners = { "Party", "PartyLoot", "GuildBoard", "GuildEvents", "GuildRace", "FriendProgress" } },
    { id = "events", label = "Rares, events and collections", blurb = "Rares, world bosses, world events, PvP rank and your collections.",
      main = "collect", topic = "events",
      words = { "rares", "raretimes", "rarewatch", "worldbosses", "luck", "collect", "collectioncheck", "events",
          "eventhistory", "honor", "rank", "tame" },
      homes = { "collections" },
      notes = { "worldBoss" },
      owners = { "Rares", "RareWatch", "RareAlerts", "WorldBosses", "EventCountdown", "PvPRank", "DropLuck" },
      opps = { "rares", "collections", "worldEvents", "events" },
      pages = { "collect", "collectgoals", "collectmounts", "collectpets", "collectrare" } },
    { id = "story", label = "Your story", blurb = "Your chronicle, memory book, feats, records and screenshots.",
      main = "chronicle", topic = "characters",
      words = { "chronicle", "memories", "feats", "card", "legacy", "records", "screenshots" },
      homes = { "chronicle", "feats", "memories", "screenshots" },
      notes = { "memoryBook", "feats" },
      tasks = { "memoryBook", "feats", "chronicleReplay", "adventureRecords" },
      owners = { "Chronicle", "Feats", "Legacy", "ScreenshotJournal" },
      opps = { "feats" } },
    { id = "studio", label = "Route making", blurb = "The route editor, the studio, test runs, drafts and community routes.",
      main = "studio", topic = "routes", advanced = true,
      words = { "studio", "edit", "compare", "tryroute", "versions" },
      homes = { "studio", "studioPro", "guideDrafts", "communityGuides" },
      notes = { "routeRecording" },
      owners = { "GuideStudio" } },
}

-- Never part of a system: what keeps the guide working and the way back here.
PS.KEEP_WORDS = { help = true, setup = true, config = true, settings = true, features = true, tour = true,
    dashboard = true, know = true, start = true, skip = true, explain = true, faq = true, bug = true, version = true }

---------------------------------------------------------------------------
-- Lookups
---------------------------------------------------------------------------
local byId, wordSystem, homeSystem, noteSystem, taskSystem, ownerSystem, oppSystem, pageSystem = {}, {}, {}, {}, {}, {}, {}, {}
local function Index()
    for _, s in ipairs(PS.SYSTEMS) do
        byId[s.id] = s
        for _, w in ipairs(s.words or {}) do wordSystem[w] = s.id end
        for _, h in ipairs(s.homes or {}) do homeSystem[h] = s.id end
        for _, n in ipairs(s.notes or {}) do noteSystem[n] = s.id end
        for _, t in ipairs(s.tasks or {}) do taskSystem[t] = s.id end
        for _, o in ipairs(s.owners or {}) do ownerSystem[o] = s.id end
        for _, o in ipairs(s.opps or {}) do oppSystem[o] = s.id end
        for _, p in ipairs(s.pages or {}) do pageSystem[p] = s.id end
    end
end
Index()
PS.byId = byId

function PS:Get(id) return byId[id] end
function PS:ForWord(word) return wordSystem[tostring(word or ""):lower()] end
function PS:ForHome(id) return homeSystem[id] end
function PS:ForNote(id) return noteSystem[id] end
function PS:ForPage(page) return pageSystem[tostring(page or ""):match("^[^:]+") or ""] end
function PS:ForOpportunity(source) return oppSystem[source] end

-- A system by id, its label or a word of it ("dungeons", "Dungeons and raids", "instance").
function PS:Find(text)
    local q = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if q == "" then return nil end
    if byId[q] then return byId[q] end
    for _, s in ipairs(self.SYSTEMS) do
        if s.label:lower() == q or L[s.label]:lower() == q then return s end
    end
    if wordSystem[q] then return byId[wordSystem[q]] end
    for _, s in ipairs(self.SYSTEMS) do
        if L[s.label]:lower():find(q, 1, true) then return s end
    end
    return nil
end

---------------------------------------------------------------------------
-- Saved choices: AetherGuideDB.product.off = { id = true }
---------------------------------------------------------------------------
function PS:Data()
    if type(AetherGuideDB) ~= "table" then self.mem = self.mem or { off = {} }; return self.mem end
    local d = AetherGuideDB.product
    if type(d) ~= "table" then d = {}; AetherGuideDB.product = d end
    if type(d.off) ~= "table" then d.off = {} end
    return d
end

function PS:IsOn(id)
    if not byId[id] then return true end
    return self:Data().off[id] ~= true
end
function PS:IsOff(id) return not self:IsOn(id) end

-- The systems that are on and off, in catalogue order.
function PS:OnList()
    local on, off = {}, {}
    for _, s in ipairs(self.SYSTEMS) do
        if self:IsOn(s.id) then on[#on + 1] = s else off[#off + 1] = s end
    end
    return on, off
end

---------------------------------------------------------------------------
-- Applying the choices
---------------------------------------------------------------------------
PS.offNotes, PS.offHomes, PS.offOpps = {}, {}, {}

local function Say(text) E:Print(text) end

function PS:SayOff(id)
    local s = byId[id]
    if not s then return end
    Say((L["%s is turned off. /ag setup on %s turns it back on."]):format(L[s.label], s.id))
end

-- Session marks: a system you used since login (tours check them; not saved).
PS.sessionUsed = {}
PS.sessionWords = {}

-- A command or page of a system was used.
function PS:NoteUse(id)
    if not (id and byId[id]) then return end
    self.sessionUsed[id] = true
    if E:GetSetting("usageInsights") ~= true then return end
    local u = self:Usage()
    local now = (time and time()) or os.time()
    local rec = u.systems[id]
    if type(rec) ~= "table" then
        local n = 0
        for _ in pairs(u.systems) do n = n + 1 end
        if n >= self.MAX_SYSTEMS then return end
        rec = { n = 0 }
        u.systems[id] = rec
    end
    rec.n = math.min(self.MAX_COUNT, (tonumber(rec.n) or 0) + 1)
    rec.last = now
end

local function WrapWord(word, cmd)
    if cmd.psWrapped then return end
    cmd.psWrapped = true
    local fn0 = cmd.fn
    cmd.fn = function(rest, ...)
        local id = wordSystem[word]
        if id and PS:IsOff(id) then return PS:SayOff(id) end
        PS.sessionWords[word] = true
        PS:NoteUse(id)
        return fn0(rest, ...)
    end
end

local function WrapNote(p)
    if p.psWrapped or type(p.fn) ~= "function" then return end
    p.psWrapped = true
    local fn0 = p.fn
    p.fn = function(...)
        if PS.offNotes[p.id] then return nil end
        return fn0(...)
    end
end

local function WrapShared()
    local D = E.Dashboard
    if D and D.HomeSections and not D.psWrapped then
        D.psWrapped = true
        local home0 = D.HomeSections
        D.HomeSections = function(...)
            local out = home0(...)
            if not next(PS.offHomes) then return out end
            local kept = {}
            for _, sec in ipairs(out) do
                if not (sec.def and PS.offHomes[sec.def.id]) then kept[#kept + 1] = sec end
            end
            return kept
        end
    end
    if E.Opportunities and not PS.oppWrapped then
        PS.oppWrapped = true
        local opp0 = E.Opportunities
        function E:Opportunities(ctx, ...)
            local out = opp0(self, ctx, ...)
            if type(out) ~= "table" or not next(PS.offOpps) then return out end
            for i = #out, 1, -1 do
                local o = out[i]
                if type(o) == "table" and PS.offOpps[o.source] then table.remove(out, i) end
            end
            return out
        end
    end
    local A = E.Adaptive
    if A and A.Open and not A.psWrapped then
        A.psWrapped = true
        local open0 = A.Open
        function A:Open(page, ...)
            local id = PS:ForPage(page)
            if id then
                if PS:IsOff(id) then return open0(self, "psoff:" .. id) end
                PS:NoteUse(id)
            end
            return open0(self, page, ...)
        end
    end
end

-- Make every part of every system follow the saved choices. Safe to call
-- often: each part is wrapped once, and only the "off" sets change.
function PS:Apply()
    WrapShared()
    for word, cmd in pairs(E.slashCommands or {}) do
        if wordSystem[word] and type(cmd) == "table" and type(cmd.fn) == "function" then WrapWord(word, cmd) end
    end
    for _, p in ipairs(E.noteProviders or {}) do
        if noteSystem[p.id] then WrapNote(p) end
    end
    local notes, homes, opps = {}, {}, {}
    E.pausedNavigationTasks = E.pausedNavigationTasks or {}
    local paused = E.pausedNavigationTasks
    E.disabledFeatures = E.disabledFeatures or {}
    for _, s in ipairs(self.SYSTEMS) do
        local off = self:IsOff(s.id)
        for _, n in ipairs(s.notes or {}) do if off then notes[n] = true end end
        for _, h in ipairs(s.homes or {}) do if off then homes[h] = true end end
        for _, o in ipairs(s.opps or {}) do if off then opps[o] = true end end
        for _, t in ipairs(s.tasks or {}) do
            if off then paused[t] = s.id elseif paused[t] == s.id then paused[t] = nil end
        end
        for _, owner in ipairs(s.owners or {}) do
            local cur = E.disabledFeatures[owner]
            if off then
                if not cur then E.disabledFeatures[owner] = { chosen = true, system = s.id } end
            elseif type(cur) == "table" and cur.chosen then
                E.disabledFeatures[owner] = nil
            end
        end
    end
    local function Same(a, b)
        for k in pairs(a) do if not b[k] then return false end end
        for k in pairs(b) do if not a[k] then return false end end
        return true
    end
    local changed = not (Same(notes, self.offNotes) and Same(homes, self.offHomes) and Same(opps, self.offOpps))
    self.offNotes, self.offHomes, self.offOpps = notes, homes, opps
    if not changed then return end
    if E.MarkNoteLinesDirty then pcall(E.MarkNoteLinesDirty) end
    if E.RedrawTracker then pcall(E.RedrawTracker) end
    local D = E.Dashboard
    if D and D.IsShown and D.RefreshHome then
        local ok, shown = pcall(D.IsShown, D)
        if ok and shown then pcall(D.RefreshHome, D) end
    end
end

-- Turn a system off or on. Returns true when it changed.
function PS:Set(id, on)
    local s = byId[id]
    if not s then return false end
    local d = self:Data()
    local was = d.off[id] ~= true
    if on then d.off[id] = nil else d.off[id] = true end
    self:Apply()
    if was ~= (on and true or false) then
        E:FireEvent("PRODUCT_SYSTEM_CHANGED", id, on and true or false)
        return true
    end
    return false
end

-- Turn several on at once: on = { id = true }; every other system goes off.
function PS:SetOnly(on)
    local d = self:Data()
    for _, s in ipairs(self.SYSTEMS) do
        if on[s.id] then d.off[s.id] = nil else d.off[s.id] = true end
    end
    self:Apply()
    E:FireEvent("PRODUCT_SYSTEM_CHANGED")
end

function PS:AllOn()
    local d = self:Data()
    for k in pairs(d.off) do d.off[k] = nil end
    self:Apply()
    E:FireEvent("PRODUCT_SYSTEM_CHANGED")
end

---------------------------------------------------------------------------
-- Usage (8247): off by default, a count and a time per system
---------------------------------------------------------------------------
E:RegisterSetting({ key = "usageInsights", section = "other", default = false,
    label = L["Notice which tools you use"],
    tooltip = L["Counts how often you use each part of AetherGuide, so /ag setup usage can show what you use and what you never tried. Only a number per part, kept on this computer."],
    onChange = function(v)
        if v then
            local u = PS:Usage()
            u.since = u.since or ((time and time()) or os.time())
        end
    end })

function PS:Usage()
    if type(AetherGuideDB) ~= "table" then self.memUsage = self.memUsage or { systems = {} }; return self.memUsage end
    local u = AetherGuideDB.productUsage
    if type(u) ~= "table" then u = {}; AetherGuideDB.productUsage = u end
    if type(u.systems) ~= "table" then u.systems = {} end
    return u
end

function PS:ClearUsage()
    if type(AetherGuideDB) == "table" then AetherGuideDB.productUsage = nil end
    self.memUsage = nil
    if E:GetSetting("usageInsights") == true then self:Usage().since = (time and time()) or os.time() end
end

-- What you use: { tracking, days, used = { { system, n, last } } (most first),
-- unused = { systems on that you never used }, lately = { used, but not for
-- RARE_DAYS days }, early = true while it's too soon to call anything unused }. Pure on now.
function PS:Insights(now)
    now = now or (time and time()) or os.time()
    local tracking = E:GetSetting("usageInsights") == true
    local u = self:Usage()
    local out = { tracking = tracking, used = {}, unused = {}, lately = {} }
    local since = tonumber(u.since)
    out.days = since and math.floor((now - since) / 86400) or 0
    out.early = out.days < self.NEW_DAYS
    for _, s in ipairs(self.SYSTEMS) do
        local rec = u.systems[s.id]
        local n = type(rec) == "table" and tonumber(rec.n) or 0
        if n > 0 then
            out.used[#out.used + 1] = { system = s, n = n, last = tonumber(rec.last) }
            if rec.last and now - rec.last > self.RARE_DAYS * 86400 then out.lately[#out.lately + 1] = s end
        elseif self:IsOn(s.id) then
            out.unused[#out.unused + 1] = s
        end
    end
    table.sort(out.used, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.system.id < b.system.id
    end)
    return out
end

-- How often a system is used, 0..1 against the most used one (0 without tracking).
function PS:UseWeight(id)
    local u = self:Usage()
    local top = 0
    for _, rec in pairs(u.systems) do if type(rec) == "table" then top = math.max(top, tonumber(rec.n) or 0) end end
    local rec = u.systems[id]
    if top <= 0 or type(rec) ~= "table" then return 0 end
    return math.min(1, (tonumber(rec.n) or 0) / top)
end

---------------------------------------------------------------------------
-- A page for a system that's off, and the activity center's systems page
---------------------------------------------------------------------------
E.ActivityPages = E.ActivityPages or {}
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Dim(text) return E:ThemeText("|cff99aabb") .. text .. "|r" end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end

E.ActivityPages.psoff = function(page, rows, open)
    local id = page:match("^psoff:(.+)$")
    local s = byId[id or ""]
    Row(rows, L["‹ Your AetherGuide"], function() open("product") end)
    if not s then return end
    Row(rows, Head((L["%s is turned off"]):format(L[s.label])), nil, L[s.blurb])
    Row(rows, "  " .. L["Turn it on"], function() PS:Set(s.id, true); open("product:tools") end)
end

-- Rows for every system with a switch (the tools page and the setup).
-- suggested: { id = true } marks the ones the setup suggests.
function PS:Rows(rows, open, back, suggested)
    for _, s in ipairs(self.SYSTEMS) do
        local id, on = s.id, self:IsOn(s.id)
        local mark = on and (E:ThemeText("|cff66dd66") .. "[" .. L["on"] .. "]|r ") or (Dim("[" .. L["off"] .. "]") .. " ")
        local extra = suggested and suggested[id] and ("  " .. Dim(L["suggested for you"])) or ""
        Row(rows, mark .. L[s.label] .. extra, function()
            if on and s.warn then Say(L["The danger lines under the step and the danger alerts stay on: they're part of the guide."]) end
            PS:Set(id, not on)
            open(back)
        end, L[s.blurb])
    end
end

-- On load and when the engine is ready (commands packs add come in late).
PS:Apply()
E:RegisterCallback("ENGINE_READY", function() PS:Apply() end)
E:RegisterCallback("PACK_REGISTERED", function() PS:Apply() end)
