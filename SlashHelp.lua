-- AetherGuide/SlashHelp.lua
-- /ag help (4.5 audit): every command, grouped by topic and short.
--   /ag help            one line per topic with its commands
--   /ag help <topic>    each command of the topic with what it does
--   /ag help <command>  what one command does
--   /ag help all        every topic in full
--   /ag help <words>    anything else searches the help center (ProductHelp.lua)
-- The tracker's own commands (UI.lua: config, skip, lock...) aren't
-- registered with RegisterSlash, so their lines are here. A command a pack
-- registers that no topic names goes under "More", so nothing is left out.
-- The route-maker tools (5.0) are a topic of their own that /ag help and
-- /ag help all leave out: /ag help routemaker lists them.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Help = {}
Engine.SlashHelp = Help

-- The tracker's own commands (handled in UI.lua's /ag), with their lines.
Help.BUILTIN = {
    config = "open the settings in the dashboard (or /ag settings)",
    import = "load a route someone shared with you as text",
    export = "the route you're on as text, to share",
    skip = "skip the step you're on",
    unskip = "bring back the step you skipped last",
    lock = "lock the tracker so it can't be moved, or unlock it",
    minimap = "show or hide the minimap button",
    fgui = "use your Fantasy Glass UI colours, or AetherGuide's own",
    inspect = "the step you're on in detail, for route makers",
    validate = "check every loaded route for mistakes, for route makers",
    bug = "a bug report to copy and send",
    discord = "the link to AetherGuide's Discord, ready to copy",
    auto = "take and hand in route quests for you, on or off",
    smart = "closest task first, or strict step-by-step order",
    travel = "flights, boats and your Hearthstone when they're quicker (on, off)",
    gear = "upgrade tips and the equip prompt, on or off (/ag gear reset asks again about items you turned down)",
    reset = "put the tracker and minimap button back (/ag reset tracker, arrow, minimap, windows; check, layout and undo for windows that overlap)",
    rec = "record your own route: /ag rec start, mark, stop, edit, load, clear (on or off)",
    help = "this list; /ag help <topic> or <command> for more, /ag help all for everything",
}

-- Topics, in the order they're listed, each with its commands.
Help.TOPICS = {
    { id = "guide", label = "Your guide", words = { "start", "skip", "unskip", "pause", "restart", "path", "why", "history",
        "order", "find", "guidecheck", "checkpoints", "alt", "summary", "closer", "bind", "caves", "nextcraft", "shoplist", "profession", "specs", "pairs", "gatherroute", "fishing", "farm", "goldhour", "vendors", "recipe", "goldplan", "dungeonplan", "at60", "me", "upgrades", "weaponmaster", "notices", "search", "timeline", "remind", "goals", "mystep", "upcoming", "pinstep", "steps", "chain", "now", "panel", "eta", "back", "note", "mark", "marks", "speak",
        "notelang", "picture", "returnactivity", "repeatstage", "report", "rate", "slow", "review", "campaign", "packs",
        "fix", "files", "notebook", "resume", "focus", "know", "suggestions", "rules", "workspace",
        "next", "blockers", "continue", "mycampaign", "simulate", "decide", "explain", "chapters", "flow" } },
    { id = "quests", label = "Quests and leveling", words = { "auto", "announce", "smart", "rewards", "prefer", "bank", "tidy",
        "xprate", "zonetips", "grind", "killspot", "rested", "inn", "goal", "pace", "splits", "talents", "talentscan", "spec", "classtips",
        "training", "classprogress", "rotation", "macros", "weapons", "extras", "writs", "crates",
        "links", "radar", "hidden", "questrewards", "recover", "combos", "story",
        "quest", "clashes", "questrep", "lab", "academy" } },
    { id = "travel", label = "Map and travel", words = { "travel", "arrow", "gps", "map", "sure", "journey", "return", "nearby", "trip", "travels", "flights", "boat", "pin", "pins", "detour",
        "errands", "lore", "secrets", "unexplored", "atlas", "mastery", "journal", "expedition", "scenic", "town", "depart",
        "places", "regions", "passport", "terrain", "directory", "resources", "discover", "worldfeats", "route" } },
    { id = "safety", label = "Safety and hardcore", words = { "safe", "risk", "danger", "hcskip", "escape", "closecalls", "deaths",
        "challenges", "selffound", "readiness", "escapeprep", "survival", "hcjournal", "hazards", "saferoute",
        "riskreward", "mydanger", "combat" } },
    { id = "gear", label = "Gear and gold", words = { "gear", "bags", "bagplan", "trash", "shop", "spend", "money", "loot",
        "prices", "ah", "stock", "want", "wishlist", "dungeongear", "dungeonset", "routegold", "farms", "farmrecord",
        "wealth", "sellplan", "expenses", "invest", "goldgoal", "oppcost", "farmroutes", "pricecal", "market", "inventory" } },
    { id = "professions", label = "Professions", words = { "professions", "recipes", "recipeplan", "recipevendors",
        "saverecipes", "mats", "materials", "materialprice", "craftprices", "craftqueue", "crafts", "cooldowns", "nodes", "workshop", "tree", "project", "reserve", "makeorbuy",
        "ways", "collection", "unlocks", "investment" } },
    { id = "dungeons", label = "Dungeons and raids", words = { "dungeonroute", "dungeonprogress", "bosses", "bosscard", "phase",
        "tanktips", "master", "prerun", "briefing", "checklist", "dungeonatlas", "encounter", "afterrun", "lootnotes", "observedloot", "resetdungeon", "runs", "medals", "role", "raidcheck",
        "ready", "resets", "attunements", "signup", "council", "endgame", "plans", "reps", "preraid", "consumables", "instance", "raidjournal" } },
    { id = "group", label = "Group and guild", words = { "party", "duo", "sendstep", "groupsync", "lfg", "ghelp", "mentor", "tip", "tips",
        "friends", "gboard", "grace", "gevent", "gpush", "sharing" } },
    { id = "events", label = "PvP, events and rares", words = { "honor", "plan", "rank", "events", "eventhistory", "rares",
        "raretimes", "rarewatch", "worldbosses", "luck", "collectioncheck", "tame", "collect" } },
    { id = "characters", label = "Your characters", words = { "dashboard", "glass", "alts", "session", "week", "milestones", "race",
        "activities", "adventure", "activity", "forecast", "records", "brief", "today", "screenshots", "character",
        "chronicle", "memories", "feats", "card", "legacy", "calendar" } },
    { id = "routes", label = "Make and share routes", words = { "import", "export", "share", "edit", "compare", "rec", "tryroute", "versions", "studio" } },
    { id = "routemaker", label = "Route-maker tools", hidden = true, words = { "experimental", "routeopt",
        "routeverify", "markdiscovery", "referencepoint", "inspect", "validate" } },
    { id = "settings", label = "Settings and help", words = { "help", "config", "settings", "display", "tracker", "undo", "lite", "theme", "see",
        "sound", "cues", "keys", "streamer", "lock", "minimap", "fgui", "reset", "tour", "faq", "welcome", "news",
        "changes", "credits", "translate", "discord", "bug", "version", "features", "setup", "extensions", "compat", "perf", "combatcheck", "conflicts", "safemode", "repair", "savedata", "selftest",
        "wipe" } },
}
Help.MORE = { id = "more", label = "More" }

-- The help line for a command, or nil when it doesn't exist (or is a
-- route maker's hidden tool).
function Help:Line(word)
    local cmd = Engine.slashCommands and Engine.slashCommands[word]
    if cmd then
        if cmd.hidden then return nil end
        return cmd.help and L[cmd.help] or ""
    end
    local b = self.BUILTIN[word]
    return b and L[b] or nil
end

-- Topics with the commands that exist, plus "More" for any command no topic
-- names. Each: { id, label, words, hidden }. Hidden topics (the route-maker
-- tools) only come back with withHidden; their commands never go under More.
function Help:Topics(withHidden)
    local out, named = {}, {}
    for _, t in ipairs(self.TOPICS) do
        local words = {}
        for _, w in ipairs(t.words) do
            if not named[w] and self:Line(w) then words[#words + 1] = w; named[w] = true end
        end
        if #words > 0 and (withHidden or not t.hidden) then
            out[#out + 1] = { id = t.id, label = t.label, words = words, hidden = t.hidden }
        end
    end
    local more = {}
    for w, cmd in pairs(Engine.slashCommands or {}) do
        if not named[w] and not cmd.hidden then more[#more + 1] = w end
    end
    table.sort(more)
    if #more > 0 then out[#out + 1] = { id = self.MORE.id, label = self.MORE.label, words = more } end
    return out
end

local function Gold(s) return Engine:ThemeText("|cffffd966" .. s .. "|r") end
local function Head(s) return Engine:ThemeText("|cff66d9ff" .. s .. "|r") end

-- The overview: one line per topic. Returns the lines.
function Help:OverviewLines()
    local lines = { Head(L["AetherGuide commands"]) .. " " .. L["(type /ag and the word; /ag help <topic> says what each does):"] }
    for _, t in ipairs(self:Topics()) do
        lines[#lines + 1] = "  " .. Gold(L[t.label] .. " (" .. t.id .. ")") .. ": " .. table.concat(t.words, ", ")
    end
    lines[#lines + 1] = "  " .. L["Making routes? /ag help routemaker lists the route-maker tools."]
    return lines
end

function Help:TopicLines(t)
    local lines = { Head(L[t.label]) }
    for _, w in ipairs(t.words) do
        local line = self:Line(w)
        lines[#lines + 1] = "  " .. Gold("/ag " .. w) .. (line ~= "" and (": " .. line) or "")
    end
    return lines
end

function Help:Find(id)
    id = (id or ""):lower()
    for _, t in ipairs(self:Topics(true)) do
        if t.id == id or L[t.label]:lower() == id or t.label:lower() == id then return t end
    end
end

-- What /ag help <rest> prints, as lines.
function Help:Lines(rest)
    local q = ((rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("^/ag%s+", ""))
    if q == "" then return self:OverviewLines() end
    if q == "all" then
        local lines = {}
        for _, t in ipairs(self:Topics()) do
            for _, l in ipairs(self:TopicLines(t)) do lines[#lines + 1] = l end
        end
        return lines
    end
    local t = self:Find(q)
    if t then return self:TopicLines(t) end
    local line = self:Line(q)
    if line then return { Gold("/ag " .. q) .. (line ~= "" and (": " .. line) or "") } end
    -- 8.2 (8245): words that aren't a command or a topic search the help center.
    local PH = Engine.ProductHelp
    local found = PH and PH.SearchLines and PH:SearchLines(q) or {}
    if #found > 0 then return found end
    local lines = { (L["no command or topic called \"%s\"."]):format(q) }
    for _, l in ipairs(self:OverviewLines()) do lines[#lines + 1] = l end
    return lines
end

function Help:Print(rest)
    for _, line in ipairs(self:Lines(rest)) do AetherGuide.Out(line) end
end

function Help:Overview() self:Print("") end

Engine:RegisterSlash("help", function(rest) Help:Print(rest) end, Help.BUILTIN.help)
