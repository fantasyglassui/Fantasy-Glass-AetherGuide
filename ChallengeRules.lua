-- AetherGuide/ChallengeRules.lua
-- 8.3 Aether Journey Challenges: your own challenge rules, on top of the
-- challenges (Challenges.lua: self-found, no deaths, level times, zone
-- challenges) and your feats (Feats.lua: goals counted from what the add-on
-- knows). Nothing here stops you doing anything: you pick the rules, the
-- add-on notes what it could see, and you decide what counts.
--
--   * Rules (8211, 8218): no auction house, self-found, no trading, no mail
--     from players, no flight paths, no hearthstone, no mount, no boats or
--     portals, solo, no dungeons, no deaths, no quests. Each rule says how
--     much the add-on can see of it: "watched" (it notices when it happens),
--     or "on your honour" (it can't see it at all).
--       /ag challenges rules                      the list
--       /ag challenges new Long walk = noflights nohearth; level 30; finds 40
--   * Campaigns made for you (8212, 8216, 8217, 8218): a theme and the rules
--     you pick give milestones from where you are now:
--       /ag challenges make level|zone|profession|explore|travel [rules]
--     and a version of a route that fits your rules (flights and hearthstone
--     become walks, group steps go when you're solo, ...):
--       /ag studio gen challenge <rules> [route]
--   * Progress (8213): milestones are feat goals (the counters /ag feats
--     counters lists), checked as you play. /ag challenges status.
--   * Journal (8214): what the add-on saw that broke a rule, with level,
--     zone and time; you can add what it couldn't see (/ag challenges slip).
--     It never says a run was clean for certain, only that nothing was seen.
--   * Scorecard (8215): /ag challenges card [n] sums up a run.
--   * Sharing (8219): /ag challenges share <n> gives a checked text string;
--     /ag challenges import <text> reads one back (rules and goals only).
--   * History and records (8220): finished and given-up runs are kept
--     (KEEP_HISTORY per character) with your best result for each set of
--     rules on any character (KEEP_RECORDS). /ag challenges history, records.
-- Only runs you start are watched; everything stays on your computer.
-- Saved: AetherGuideCharDB.challengeRuns { runs, history },
-- AetherGuideDB.challengeRecords (best per set of rules), AetherGuideDB.challengeDefs
-- (challenge definitions you kept from friends).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CR = {}
E.ChallengeRules = CR

CR.MAX_RUNS = 3          -- running at once
CR.KEEP_HISTORY = 30     -- finished runs kept per character
CR.KEEP_RECORDS = 40     -- sets of rules with a personal record (account)
CR.KEEP_DEFS = 20        -- kept challenge definitions (account)
CR.JOURNAL = 50          -- journal entries kept per run (more are counted)
CR.HISTORY_JOURNAL = 10  -- journal entries a finished run keeps
CR.MAX_GOALS = 12
CR.MAX_RULES = 12
CR.NAME = 40
CR.SLIP_TEXT = 80
CR.SHARE_MAX = 2000      -- longest share text read
CR.DEDUPE = 20           -- seconds: the same rule seen again this soon is one slip
CR.POLL = 2              -- seconds between looks at flights, mounts, group, instance
CR.CHECK = 30            -- seconds between milestone checks
CR.HEARTH_SPELL = 8690
CR.PREFIX = "AGCH1"

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function Level() return tonumber(P(UnitLevel and UnitLevel("player"))) or 1 end
local function Say(text) E:Print(text) end
local function Copy(title, text)
    if E.OpenCopyText then E.OpenCopyText(title, text) else Say(text) end
end
local function ZoneName(map)
    local DJ = E.Discovery
    return map and ((DJ and DJ.ZoneName and DJ.ZoneName(map)) or ("#" .. tostring(map))) or nil
end
local function CurrentZone()
    local DJ = E.Discovery
    return DJ and DJ.CurrentZone and DJ:CurrentZone() or nil
end
local function Clean(text, max)
    local FT = E.Feats
    if FT and FT.Clean then return FT.Clean(text, max) end
    if text == nil then return nil end
    text = tostring(text):gsub("|", "/"):gsub("[%c=;]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
    return text ~= "" and text:sub(1, max or CR.NAME) or nil
end

---------------------------------------------------------------------------
-- 8211 / 8218 The rules
---------------------------------------------------------------------------
-- how: "watched" (the add-on notices it), "partly" (notices some of it),
-- "honour" (can't see it). covers: other rules it includes. travel: a
-- transport rule (8218).
CR.RULES = {
    noah = { label = L["No auction house"], how = "watched",
        seen = L["buying, bidding or selling on the auction house"] },
    notrade = { label = L["No trading with other players"], how = "watched", seen = L["a finished trade"] },
    nomail = { label = L["No items or money mailed by other players"], how = "watched",
        seen = L["taking items or money another player mailed you"] },
    selffound = { label = L["Self-found: no auction house, trades or mail from players"], how = "watched",
        covers = { "noah", "notrade", "nomail" }, seen = L["the auction house, trades and mail from players"] },
    noflights = { label = L["No flight paths"], how = "watched", travel = true, seen = L["being on a flight"] },
    nohearth = { label = L["No hearthstone"], how = "partly", travel = true,
        seen = L["using your hearthstone (other ways home aren't seen)"] },
    nomount = { label = L["No mount"], how = "watched", travel = true, seen = L["riding a mount"] },
    noboats = { label = L["No boats, zeppelins or portals"], how = "honour", travel = true },
    solo = { label = L["Solo: no groups"], how = "watched", seen = L["being in a group"] },
    nodungeons = { label = L["No dungeons or raids"], how = "watched", seen = L["going into a dungeon or raid"] },
    nodeaths = { label = L["No deaths"], how = "watched", seen = L["dying"] },
    noquests = { label = L["No quests handed in"], how = "watched", seen = L["handing in a quest"] },
}
CR.RULE_ORDER = { "noah", "selffound", "notrade", "nomail", "noflights", "nohearth", "nomount", "noboats",
    "solo", "nodungeons", "nodeaths", "noquests" }
CR.HOW = { watched = L["watched"], partly = L["partly watched"], honour = L["on your honour"] }

-- Rule words from text ("noflights, nohearth"): sorted ids, or nil and why.
-- Unknown words are refused so a typo can't silently drop a rule. Pure.
function CR.ParseRules(text)
    local out, seen = {}, {}
    for w in tostring(text or ""):lower():gmatch("[%w]+") do
        if not CR.RULES[w] then return nil, "rule", w end
        if not seen[w] then seen[w] = true; out[#out + 1] = w end
    end
    if #out > CR.MAX_RULES then return nil, "rules" end
    table.sort(out)
    return out
end

-- Every rule a set includes, covers followed: { id = true }. Pure.
function CR.Expand(rules)
    local set = {}
    for _, id in ipairs(rules or {}) do
        local r = CR.RULES[id]
        if r then
            set[id] = true
            for _, c in ipairs(r.covers or {}) do set[c] = true end
        end
    end
    return set
end

function CR.RuleText(id)
    local r = CR.RULES[id]
    if not r then return tostring(id) end
    return ("%s (%s)"):format(r.label, CR.HOW[r.how] or r.how)
end

-- The key a set of rules is remembered by in your records: "nohearth+noflights". Pure.
function CR.RecordKey(rules)
    local list = {}
    for _, id in ipairs(rules or {}) do list[#list + 1] = id end
    table.sort(list)
    return #list > 0 and table.concat(list, "+") or "none"
end

---------------------------------------------------------------------------
-- Definitions: name, rules, goals (feat goals), theme. Pure.
---------------------------------------------------------------------------
-- A definition from text: "<name> = <rule> <rule> [; <goal>; <goal>]".
function CR.Parse(text)
    local name, body = tostring(text or ""):match("^%s*(.-)%s*=%s*(.-)%s*$")
    name = Clean(name, CR.NAME)
    if not name then return nil, "name" end
    local parts = {}
    for p in (body .. ";"):gmatch("([^;]*);") do parts[#parts + 1] = p end
    local rules, why, word = CR.ParseRules(table.remove(parts, 1))
    if not rules then return nil, why, word end
    local goals = {}
    local FT = E.Feats
    for _, p in ipairs(parts) do
        if p:match("%S") then
            if not (FT and FT.ParseGoal) then return nil, "goal" end
            local g, gwhy = FT.ParseGoal(p)
            if not g then return nil, gwhy end
            goals[#goals + 1] = g
        end
    end
    return CR.Validate({ name = name, rules = rules, goals = goals, theme = "custom" })
end

-- Check a definition and return a clean copy (only known fields), or nil and why.
function CR.Validate(def)
    if type(def) ~= "table" then return nil, "text" end
    local name = Clean(def.name, CR.NAME)
    if not name then return nil, "name" end
    if type(def.rules) ~= "table" or #def.rules > CR.MAX_RULES then return nil, "rules" end
    local rules, seen = {}, {}
    for _, id in ipairs(def.rules) do
        if type(id) ~= "string" or not CR.RULES[id] then return nil, "rule", tostring(id) end
        if not seen[id] then seen[id] = true; rules[#rules + 1] = id end
    end
    table.sort(rules)
    local goals = {}
    if def.goals ~= nil and type(def.goals) ~= "table" then return nil, "goal" end
    if #(def.goals or {}) > CR.MAX_GOALS then return nil, "goals" end
    local FT = E.Feats
    for _, g in ipairs(def.goals or {}) do
        -- Goals go back through the feats' own reader, so only what it accepts survives.
        if type(g) ~= "table" or not (FT and FT.GoalText and FT.ParseGoal) then return nil, "goal" end
        local ok, text = pcall(FT.GoalText, g)
        local clean = ok and FT.ParseGoal(text)
        if not clean then return nil, "goal" end
        goals[#goals + 1] = clean
    end
    if #rules == 0 and #goals == 0 then return nil, "empty" end
    local theme = type(def.theme) == "string" and def.theme:match("^%a+$") and def.theme:sub(1, 12) or "custom"
    return { name = name, rules = rules, goals = goals, theme = theme }
end

---------------------------------------------------------------------------
-- 8219 Sharing: "AGCH1:<checksum>:<typed text>" (RouteCodec's format)
---------------------------------------------------------------------------
function CR.Export(def)
    local clean, why = CR.Validate(def)
    if not clean then return nil, why end
    local SC = E.ShareCodec
    if not SC then return nil, "codec" end
    local goals = {}
    for _, g in ipairs(clean.goals) do goals[#goals + 1] = E.Feats.GoalText(g) end
    local body = SC.encode({ v = 1, name = clean.name, rules = clean.rules, goals = goals, theme = clean.theme })
    return CR.PREFIX .. ":" .. SC.checksum(body) .. ":" .. body
end

-- A shared string back to a definition, checked: or nil and why.
function CR.Import(text)
    text = tostring(text or "")
    if #text > CR.SHARE_MAX then return nil, "long" end
    text = text:match("^%s*(.-)%s*$")
    local sum, body = text:match("^" .. CR.PREFIX .. ":(%x%x%x%x%x%x%x%x):(.+)$")
    if not sum then return nil, "text" end
    local SC = E.ShareCodec
    if not SC or SC.checksum(body) ~= sum:lower() then return nil, "damaged" end
    local ok, t = pcall(SC.decode, body)
    if not ok or type(t) ~= "table" or t.v ~= 1 then return nil, "damaged" end
    if type(t.goals) ~= "table" then return nil, "goal" end
    local goals = {}
    local FT = E.Feats
    for i, g in ipairs(t.goals) do
        if i > CR.MAX_GOALS then return nil, "goals" end
        if type(g) ~= "string" or not (FT and FT.ParseGoal) then return nil, "goal" end
        local parsed = FT.ParseGoal(g)
        if not parsed then return nil, "goal" end
        goals[#goals + 1] = parsed
    end
    return CR.Validate({ name = t.name, rules = t.rules, goals = goals, theme = t.theme })
end

---------------------------------------------------------------------------
-- 8212 / 8216 / 8217 / 8218 Campaigns made for you. Pure on facts.
-- facts = { level, map, zone, parts = Mastery parts, profs = { { name, skill } },
--   read = the feats reader }
---------------------------------------------------------------------------
CR.THEMES = { "level", "zone", "profession", "explore", "travel" }
CR.THEME_RULES = {           -- rules a theme starts with when you name none
    level = {}, zone = {}, profession = { "noah" }, explore = { "noquests", "noflights" },
    travel = { "noflights", "nohearth" },
}
CR.PROF_STEP = 75            -- profession milestones: the next rank's top
CR.PROF_CAP = 300

local function Got(read, c) return read and read.get and read.get(c) or 0 end

CR.MAKERS = {
    level = function(f, set)
        local lvl = f.level or 1
        if lvl >= 60 then return nil, "done" end
        local to = math.min(60, (math.floor(lvl / 10) + 1) * 10)
        local goals = { { c = "level", target = to } }
        if not set.noquests then goals[#goals + 1] = { c = "quests", target = 30 } end
        if set.noquests then goals[#goals + 1] = { c = "finds", target = math.min(300, Got(f.read, "finds") + 15) } end
        return (L["Onward to level %d"]):format(to), goals
    end,
    zone = function(f, set)
        if not f.map then return nil, "zone" end
        local goals, parts = {}, f.parts or {}
        local function part(c, p) if p and (p.total or 0) > 0 and p.done < p.total then goals[#goals + 1] = { c = c, what = f.map, target = p.total } end end
        if not set.noquests then part("zonequests", parts.quests) end
        part("zoneareas", parts.explore)
        part("zonerares", parts.rares)
        if #goals == 0 then return nil, "done" end
        return (L["All of %s"]):format(f.zone or "?"), goals
    end,
    -- 8216: profession progression, the next rank of each profession you have.
    profession = function(f)
        local goals = {}
        for _, p in ipairs(f.profs or {}) do
            local skill = tonumber(p.skill) or 0
            if #goals < 4 and p.name and skill < CR.PROF_CAP then
                local to = math.min(CR.PROF_CAP, (math.floor(skill / CR.PROF_STEP) + 1) * CR.PROF_STEP)
                goals[#goals + 1] = { c = "skill", what = p.name, target = to }
            end
        end
        if #goals == 0 then return nil, (#(f.profs or {}) == 0) and "profs" or "done" end
        return L["Crafter's road"], goals
    end,
    -- 8217: discovery: finds, the areas of your zone, a zone mastered, rares.
    explore = function(f)
        local finds = Got(f.read, "finds")
        local goals = {}
        if finds < 300 then goals[#goals + 1] = { c = "finds", target = math.min(300, finds + 25) } end
        local area = f.parts and f.parts.explore
        if f.map and area and (area.total or 0) > 0 and area.done < area.total then
            goals[#goals + 1] = { c = "zoneareas", what = f.map, target = area.total }
        end
        goals[#goals + 1] = { c = "mastered", target = Got(f.read, "mastered") + 1 }
        goals[#goals + 1] = { c = "rares", target = Got(f.read, "rares") + 3 }
        return L["Wanderer"], goals
    end,
    -- 8218: travel the slow way for five levels and see what you find.
    travel = function(f)
        local lvl = f.level or 1
        local goals = {}
        if lvl < 60 then goals[#goals + 1] = { c = "level", target = math.min(60, lvl + 5) } end
        local finds = Got(f.read, "finds")
        if finds < 300 then goals[#goals + 1] = { c = "finds", target = math.min(300, finds + 10) } end
        if #goals == 0 then return nil, "done" end
        return L["The long road"], goals
    end,
}

-- A definition for a theme and rules (nil: the theme's own). Or nil and why.
function CR.Generate(theme, rules, facts)
    local make = CR.MAKERS[theme]
    if not make then return nil, "theme" end
    facts = facts or {}
    if rules == nil or #rules == 0 then rules = CR.THEME_RULES[theme] or {} end
    local name, goals = make(facts, CR.Expand(rules))
    if not name then return nil, goals end
    return CR.Validate({ name = name, rules = rules, goals = goals, theme = theme })
end

---------------------------------------------------------------------------
-- Runs (pure on read): a definition being played
---------------------------------------------------------------------------
-- read = the feats reader { now, deaths, get(c, what) }.
function CR.NewRun(def, read, level)
    local FT = E.Feats
    local now = read and read.now or 0
    local run = { name = def.name, rules = {}, goals = {}, theme = def.theme, started = now,
        startLevel = level or 1, journal = {}, slips = {}, more = 0, status = "on" }
    for _, id in ipairs(def.rules or {}) do run.rules[#run.rules + 1] = id end
    for _, g in ipairs(def.goals or {}) do
        local copy = { c = g.c, what = g.what, target = g.target, nodeaths = g.nodeaths }
        if FT and FT.Start and read then FT.Start(copy, read, now) end
        run.goals[#run.goals + 1] = copy
    end
    return run
end

function CR.DefOf(run)
    return { name = run.name, rules = run.rules, goals = run.goals, theme = run.theme }
end

-- 8214: note a slip. entry = { rule, why, at, level, zone, by = "seen"/"you" }.
-- The same rule seen again within DEDUPE seconds is the same slip. Returns
-- true when it was noted.
function CR.Note(run, entry)
    if type(run) ~= "table" or run.status ~= "on" or type(entry) ~= "table" then return false end
    local at = tonumber(entry.at) or 0
    if entry.by ~= "you" then
        run.lastSeen = run.lastSeen or {}
        local last = run.lastSeen[entry.rule]
        if last and at - last < CR.DEDUPE then return false end
        run.lastSeen[entry.rule] = at
    end
    run.slips[entry.rule] = (run.slips[entry.rule] or 0) + 1
    local j = run.journal
    if #j >= CR.JOURNAL then table.remove(j, 1); run.more = (run.more or 0) + 1 end
    j[#j + 1] = { rule = entry.rule, why = entry.why and tostring(entry.why):sub(1, CR.SLIP_TEXT) or nil,
        at = at, level = entry.level, zone = entry.zone, by = entry.by or "seen" }
    return true
end

-- Which of a run's rules a thing that happened (kind) breaks: the rule id or nil.
function CR.Breaks(run, kind)
    if type(run) ~= "table" or run.status ~= "on" then return nil end
    for _, id in ipairs(run.rules or {}) do
        if id == kind then return id end
        for _, c in ipairs((CR.RULES[id] or {}).covers or {}) do if c == kind then return id end end
    end
    return nil
end

-- 8213: check the milestones. Returns done, total, and "done" when all are.
function CR.Progress(run, read)
    local FT = E.Feats
    local done = 0
    for _, g in ipairs(run.goals or {}) do
        if not (g.done or g.failed) and FT and FT.Judge then
            local r = FT.Judge(g, read)
            if r == "done" then g.done = read.now or 0 elseif r == "failed" then g.failed = read.now or 0 end
        end
        if g.done then done = done + 1 end
    end
    local total = #(run.goals or {})
    return done, total, (total > 0 and done >= total) and "done" or nil
end

local function SlipCount(run)
    local n = 0
    for _, c in pairs(run.slips or {}) do n = n + (tonumber(c) or 0) end
    return n
end
CR.SlipCount = SlipCount

-- 8215: the scorecard for a run (running or finished). Pure on read.
function CR.Card(run, read, level)
    local FT = E.Feats
    local card = { name = run.name, theme = run.theme, result = run.status, rules = {}, goals = {},
        done = 0, total = #(run.goals or {}), slips = SlipCount(run), seenSlips = 0, yourSlips = 0,
        startLevel = run.startLevel or 1, endLevel = run.endLevel or level or run.startLevel or 1,
        started = run.started, ended = run.ended, more = run.more or 0 }
    for _, e in ipairs(run.journal or {}) do
        if e.by == "you" then card.yourSlips = card.yourSlips + 1 else card.seenSlips = card.seenSlips + 1 end
    end
    for _, id in ipairs(run.rules or {}) do
        local r = CR.RULES[id] or {}
        card.rules[#card.rules + 1] = { id = id, label = r.label or id, how = r.how, slips = (run.slips or {})[id] or 0 }
    end
    for _, g in ipairs(run.goals or {}) do
        if g.done then card.done = card.done + 1 end
        local text = (FT and FT.ProgressText and read) and FT.ProgressText(g, read) or (FT and FT.GoalText(g)) or "?"
        card.goals[#card.goals + 1] = { text = text, done = g.done and true or false, failed = g.failed and true or false }
    end
    card.history = run.goalsText  -- finished runs keep their goal lines as text
    if card.history then
        card.goals = {}
        for _, t in ipairs(run.goalsText) do card.goals[#card.goals + 1] = { text = t.text, done = t.done, failed = t.failed } end
        card.done, card.total = run.goalsDone or card.done, run.goalsTotal or card.total
    end
    return card
end

local function Span(a, b)
    if not (a and b) or b < a then return nil end
    local s = b - a
    if s >= 86400 then return (L["%d days"]):format(math.floor(s / 86400)) end
    return ("%dh %02dm"):format(math.floor(s / 3600), math.floor(s % 3600 / 60))
end

CR.RESULT = { on = L["running"], done = L["finished"], given = L["given up"] }

function CR.CardLines(card)
    local out = {}
    out[#out + 1] = (L["%s - %s"]):format(card.name, CR.RESULT[card.result] or tostring(card.result))
    out[#out + 1] = (L["Levels %d to %d"]):format(card.startLevel, card.endLevel)
        .. ((card.started and Span(card.started, card.ended or Now())) and (", " .. Span(card.started, card.ended or Now())) or "")
    if card.total > 0 then
        out[#out + 1] = (L["Milestones: %d of %d"]):format(card.done, card.total)
        for _, g in ipairs(card.goals) do
            out[#out + 1] = "  " .. (g.done and "[x] " or g.failed and "[-] " or "[ ] ") .. g.text
        end
    end
    if #card.rules > 0 then
        out[#out + 1] = L["Rules:"]
        for _, r in ipairs(card.rules) do
            local state
            if r.slips > 0 then state = (L["%d noted"]):format(r.slips)
            elseif r.how == "honour" then state = L["on your honour"]
            else state = L["nothing seen"] end
            out[#out + 1] = ("  %s: %s"):format(r.label, state)
        end
        if card.slips == 0 then
            out[#out + 1] = L["No slips were seen. The add-on can't see everything, so that's what it saw, not proof."]
        else
            out[#out + 1] = (L["%d slips noted: %d seen by the add-on, %d you added."]):format(card.slips, card.seenSlips, card.yourSlips)
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8220 History and personal records. Pure on the tables given.
---------------------------------------------------------------------------
-- A finished run as kept in the history: small, no live goal state.
function CR.Archive(run, read, level, result, now)
    local FT = E.Feats
    run.status, run.ended, run.endLevel = result, now, level
    local done, lines = 0, {}
    for _, g in ipairs(run.goals or {}) do
        if g.done then done = done + 1 end
        local text = (FT and FT.ProgressText and read) and FT.ProgressText(g, read) or (FT and FT.GoalText(g)) or "?"
        lines[#lines + 1] = { text = text, done = g.done and true or nil, failed = g.failed and true or nil }
    end
    local journal = {}
    for i = math.max(1, #run.journal - CR.HISTORY_JOURNAL + 1), #run.journal do journal[#journal + 1] = run.journal[i] end
    local goals = {}
    for _, g in ipairs(run.goals or {}) do goals[#goals + 1] = { c = g.c, what = g.what, target = g.target, nodeaths = g.nodeaths } end
    return { name = run.name, theme = run.theme, rules = run.rules, goals = goals, status = result,
        started = run.started, ended = now, at = now, startLevel = run.startLevel, endLevel = level,
        goalsText = lines, goalsDone = done, goalsTotal = #lines, slips = run.slips, journal = journal,
        more = (run.more or 0) + math.max(0, #run.journal - #journal) }
end

-- Update the account's records with a finished run. Returns the lines to say.
-- A record is kept per set of rules: runs, clean runs, finished runs, the
-- most levels gained with nothing seen, the most milestones.
function CR.Record(records, entry, who)
    local key = CR.RecordKey(entry.rules)
    local r = records[key]
    if type(r) ~= "table" then r = { runs = 0, clean = 0, finished = 0 }; records[key] = r end
    r.runs, r.at = r.runs + 1, entry.ended or entry.at or 0
    local clean = SlipCount(entry) == 0
    if clean then r.clean = r.clean + 1 end
    if entry.status == "done" then r.finished = r.finished + 1 end
    local news = {}
    local gained = math.max(0, (entry.endLevel or 0) - (entry.startLevel or 0))
    if clean and gained > 0 and gained > (r.levels or 0) then
        if r.levels then news[#news + 1] = (L["New record: %d levels with nothing seen breaking these rules."]):format(gained) end
        r.levels, r.levelsBy = gained, who
    end
    if (entry.goalsDone or 0) > (r.goals or 0) then
        if r.goals then news[#news + 1] = (L["New record: %d milestones in one run."]):format(entry.goalsDone) end
        r.goals, r.goalsBy = entry.goalsDone, who
    end
    -- Keep the map to its size: the oldest records go first.
    local n, oldest, oldestKey = 0, nil, nil
    for k, v in pairs(records) do
        n = n + 1
        if k ~= key and (not oldest or (tonumber(v.at) or 0) < oldest) then oldest, oldestKey = tonumber(v.at) or 0, k end
    end
    if n > CR.KEEP_RECORDS and oldestKey then records[oldestKey] = nil end
    return news
end

function CR.RecordLines(records)
    local keys = {}
    for k in pairs(records or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do
        local r = records[k]
        local names = {}
        for id in tostring(k):gmatch("[^+]+") do names[#names + 1] = (CR.RULES[id] or {}).label or id end
        local line = ("%s: " .. L["%d runs, %d finished, %d with nothing seen"]):format(table.concat(names, ", "),
            r.runs or 0, r.finished or 0, r.clean or 0)
        if r.levels then line = line .. "; " .. (L["best %d levels clean"]):format(r.levels) .. (r.levelsBy and (" (" .. r.levelsBy .. ")") or "") end
        if r.goals then line = line .. "; " .. (L["best %d milestones"]):format(r.goals) end
        out[#out + 1] = line
    end
    return out
end

---------------------------------------------------------------------------
-- Saved tables
---------------------------------------------------------------------------
function CR.Store()
    if type(AetherGuideCharDB) ~= "table" then return { runs = {}, history = {} } end
    local s = AetherGuideCharDB.challengeRuns
    if type(s) ~= "table" then s = {}; AetherGuideCharDB.challengeRuns = s end
    s.runs = type(s.runs) == "table" and s.runs or {}
    s.history = type(s.history) == "table" and s.history or {}
    return s
end
local function Peek()
    local s = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.challengeRuns
    return type(s) == "table" and type(s.runs) == "table" and s.runs or {}
end
function CR.Records()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.challengeRecords) ~= "table" then AetherGuideDB.challengeRecords = {} end
    return AetherGuideDB.challengeRecords
end
function CR.Defs()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.challengeDefs) ~= "table" then AetherGuideDB.challengeDefs = {} end
    return AetherGuideDB.challengeDefs
end

local function Running()
    local out = {}
    for _, r in ipairs(Peek()) do if r.status == "on" then out[#out + 1] = r end end
    return out
end
CR.Running = Running

-- Does any running run include this rule (covers followed)?
function CR.Wants(kind)
    for _, r in ipairs(Running()) do if CR.Breaks(r, kind) then return true end end
    return false
end

local function Reader()
    local FT = E.Feats
    if FT and FT.Reader then return FT.Reader() end
    return { now = Now(), deaths = 0, get = function() return nil end }
end

local function Who()
    local name = UnitName and P(UnitName("player"))
    return type(name) == "string" and name or nil
end

local function Chronicle(text) if E.ChronicleAdd then E:ChronicleAdd("challenge", text) end end

-- End a run: into the history, records updated. result = "done" or "given".
function CR.End(i, result)
    local s = CR.Store()
    local run = s.runs[i]
    if not run then return nil end
    local read = Reader()
    local entry = CR.Archive(run, read, Level(), result, read.now)
    table.remove(s.runs, i)
    table.insert(s.history, 1, entry)
    while #s.history > CR.KEEP_HISTORY do table.remove(s.history) end
    local news = CR.Record(CR.Records(), entry, Who())
    if result == "done" then Chronicle((L["Challenge finished: %s"]):format(entry.name)) end
    return entry, news
end

function CR.Start(def)
    local s = CR.Store()
    if #Running() >= CR.MAX_RUNS then return nil, "full" end
    local run = CR.NewRun(def, Reader(), Level())
    s.runs[#s.runs + 1] = run
    -- Drop anything not running past the cap (runs end into the history).
    for i = #s.runs, 1, -1 do if #s.runs > CR.MAX_RUNS and s.runs[i].status ~= "on" then table.remove(s.runs, i) end end
    CR.Listen()
    return run
end

---------------------------------------------------------------------------
-- Watching (8214): only what a running challenge asks for
---------------------------------------------------------------------------
CR.state = {}

function CR.Observe(kind, why)
    local any = false
    local zone = ZoneName(CurrentZone())
    for _, run in ipairs(Running()) do
        local rule = CR.Breaks(run, kind)
        if rule and CR.Note(run, { rule = rule, why = why, at = Now(), level = Level(), zone = zone, by = "seen" }) then
            any = true
            Say((L["Challenge %s: %s. It's in the challenge's journal (/ag challenges journal)."]):format(run.name, why or CR.RULES[rule].label))
        end
    end
    return any
end

local function Bool(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok then return nil end
    v = P(v)
    return v and v ~= 0 and true or false
end

local function InGroup()
    if IsInGroup then return Bool(IsInGroup) end
    local party = GetNumPartyMembers and tonumber(P(GetNumPartyMembers())) or 0
    local raid = GetNumRaidMembers and tonumber(P(GetNumRaidMembers())) or 0
    return party + raid > 0
end

local function InInstance()
    if not IsInInstance then return nil end
    local ok, inside, kind = pcall(IsInInstance)
    if not ok then return nil end
    kind = P(kind)
    return P(inside) and (kind == "party" or kind == "raid") or false
end

-- What the polled things are now: { taxi, mount, group, instance }.
function CR.Look()
    return { taxi = Bool(UnitOnTaxi, "player"), mount = Bool(IsMounted), group = InGroup(), instance = InInstance() }
end

-- Changes from was to now that break a rule: { { kind, why } }. Pure.
CR.POLLED = {
    { key = "taxi", kind = "noflights", why = L["took a flight"] },
    { key = "mount", kind = "nomount", why = L["rode a mount"] },
    { key = "group", kind = "solo", why = L["joined a group"] },
    { key = "instance", kind = "nodungeons", why = L["went into a dungeon or raid"] },
}
function CR.Changes(was, now)
    local out = {}
    for _, p in ipairs(CR.POLLED) do
        if now[p.key] and not (was or {})[p.key] then out[#out + 1] = { kind = p.kind, why = p.why } end
    end
    return out
end

function CR.Poll()
    local now = CR.Look()
    for _, c in ipairs(CR.Changes(CR.state.last, now)) do CR.Observe(c.kind, c.why) end
    CR.state.last = now
end

local function NeedsPoll()
    for _, run in ipairs(Running()) do
        for _, p in ipairs(CR.POLLED) do if CR.Breaks(run, p.kind) then return true end end
    end
    return false
end

-- The auction house, trades and mail go through Challenges.lua's hooks.
function CR.Listen()
    local Ch = E.Challenges
    if Ch and Ch.HookActions and (CR.Wants("noah") or CR.Wants("nomail") or CR.Wants("notrade")) then Ch:HookActions() end
end

local Ch = E.Challenges
if Ch then
    Ch.OnSeen = function(kind, why) CR.Observe(kind, why) end
    Ch.SUB = Ch.SUB or {}
    Ch.EXTRA = Ch.EXTRA or {}
end

E:OnGameEvent("PLAYER_DEAD", "ChallengeRules", function()
    if CR.Wants("nodeaths") then CR.Observe("nodeaths", L["died"]) end
    CR.dirty = true
end)
E:OnGameEvent("QUEST_TURNED_IN", "ChallengeRules", function()
    if CR.Wants("noquests") then CR.Observe("noquests", L["handed in a quest"]) end
    CR.dirty = true
end)
E:OnGameEvent("UNIT_SPELLCAST_SUCCEEDED", "ChallengeRules", function(_, unit, _, spell)
    if unit == "player" and tonumber(P(spell)) == CR.HEARTH_SPELL and CR.Wants("nohearth") then
        CR.Observe("nohearth", L["used your hearthstone"])
    end
end)
E:OnGameEvent("AUCTION_HOUSE_SHOW", "ChallengeRules", function()
    if CR.Wants("noah") then Say(L["Your challenge says no auction house: buying or selling here will be noted."]) end
end)
E:OnGameEvent("PLAYER_LOGIN", "ChallengeRules", function() CR.Listen(); CR.state.last = nil end)
for _, ev in ipairs({ "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED" }) do
    E:OnGameEvent(ev, "ChallengeRules", function() CR.dirty = true end)
end
E:RegisterCallback("DISCOVERY_ADDED", function() CR.dirty = true end)

-- Milestones: when all of a run's are done, it's finished.
function CR.Check(quiet)
    local s = CR.Store()
    local read = Reader()
    local news = {}
    for i = #s.runs, 1, -1 do
        local run = s.runs[i]
        if run.status == "on" then
            local before = 0
            for _, g in ipairs(run.goals) do if g.done then before = before + 1 end end
            local done, total, state = CR.Progress(run, read)
            if state == "done" then
                local entry, recs = CR.End(i, "done")
                news[#news + 1] = (L["Challenge finished: %s. All %d milestones done."]):format(entry.name, total)
                for _, r in ipairs(recs or {}) do news[#news + 1] = r end
            elseif done > before then
                news[#news + 1] = (L["Challenge %s: %d of %d milestones done."]):format(run.name, done, total)
            end
        end
    end
    if not quiet then for _, t in ipairs(news) do Say(t) end end
    return news
end

CR.since = 0
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("challengeRules", CR.POLL, function() return #Peek() > 0 end, function()
        local ok, err = pcall(function()
            if NeedsPoll() then CR.Poll() end
            CR.since = CR.since + CR.POLL
            if CR.dirty or CR.since >= CR.CHECK then
                CR.dirty, CR.since = false, 0
                CR.Check()
            end
        end)
        if not ok and E.ReportError then E:ReportError("challenge rules", err) end
    end)
end

---------------------------------------------------------------------------
-- Under the step: what your rules mean for it (8218 and friends)
---------------------------------------------------------------------------
function CR.StepLine(step, set)
    if type(step) ~= "table" then return nil end
    local a = step.action
    if a == "FLY" and set.noflights then return L["Your challenge: no flights. Walk or ride there instead."] end
    if a == "HEARTH" and set.nohearth then return L["Your challenge: no hearthstone. Travel there the long way."] end
    if a == "BUY" and set.noah then return L["Your challenge: no auction house. Buy it from a vendor, make it or find it."] end
    local group = step.dungeon or a == "INSTANCE" or a == "BOSS" or (tonumber(step.groupSize) or 1) > 1
    if group and set.nodungeons and (step.dungeon or a == "INSTANCE" or a == "BOSS") then
        return L["Your challenge: no dungeons. Skip this step."]
    end
    if group and set.solo then return L["Your challenge: solo. Skip this group step, or come back later and try it alone."] end
    if (a == "ACCEPT" or a == "TURNIN") and set.noquests then return L["Your challenge: no quests. Skip this step."] end
    return nil
end

E:RegisterNoteLine("challengeRules", function(step)
    local running = Running()
    if #running == 0 then return nil end
    local rules = {}
    for _, r in ipairs(running) do for _, id in ipairs(r.rules) do rules[#rules + 1] = id end end
    local set = CR.Expand(rules)
    -- Self-found already has its own line for buy steps.
    local Chs = E.Challenges
    local sf = Chs and Chs.SelfFound and Chs:SelfFound()
    if sf and not sf.broken and step and step.action == "BUY" then return nil end
    local text = CR.StepLine(step, set)
    return text and (E:ThemeText("|cffffd966") .. text .. "|r") or nil
end, 6)

---------------------------------------------------------------------------
-- 8212 A route that fits your rules: /ag studio gen challenge <rules> [route]
---------------------------------------------------------------------------
-- Returns steps and counts { walks, dropped, notes } from a route's steps for
-- a set of rules, or nil and why. Pure but for GEN.Closure / CopyStep.
function CR.AdaptSteps(g, set)
    local GEN = E.GuideGen
    if type(g) ~= "table" or type(g.steps) ~= "table" then return nil, "route" end
    if g.kind == "walkthrough" and (set.solo or set.nodungeons) then return nil, "walkthrough" end
    local drop = {}
    local function groupStep(s)
        return s.dungeon or s.action == "INSTANCE" or s.action == "BOSS" or (tonumber(s.groupSize) or 1) > 1
    end
    for _, s in ipairs(g.steps) do
        local q = tonumber(s.questId)
        if q and q > 0 then
            if (set.solo and groupStep(s)) or (set.nodungeons and (s.dungeon or s.action == "INSTANCE")) then drop[q] = true end
        end
    end
    if GEN and GEN.Closure then GEN.Closure(g, drop) end
    local steps, c = {}, { walks = 0, dropped = 0, notes = 0 }
    for _, s in ipairs(g.steps) do
        local q = tonumber(s.questId)
        local out = GEN and GEN.CopyStep and GEN.CopyStep(s, g, { choice = true, bossIndex = true }) or E:CopyRouteData(s)
        local skip = (q and drop[q])
            or (set.solo and groupStep(s))
            or (set.nodungeons and (s.dungeon or s.action == "INSTANCE" or s.action == "BOSS"))
            or (set.noquests and (s.action == "ACCEPT" or s.action == "COMPLETE" or s.action == "TURNIN"))
        if skip then
            c.dropped = c.dropped + 1
        elseif (s.action == "FLY" and set.noflights) or (s.action == "HEARTH" and set.nohearth) then
            out.action = "TRAVEL"
            out.drafted = true
            out.hearth = nil
            out.note = s.action == "FLY" and L["No flights: walk or ride here."] or L["No hearthstone: travel here the long way."]
            if set.nomount then out.note = out.note .. " " .. L["No mount either: on foot."] end
            c.walks = c.walks + 1
            steps[#steps + 1] = out
        else
            if s.action == "BUY" and set.noah then
                out.note = (out.note and (out.note .. " ") or "") .. L["Not from the auction house."]
                c.notes = c.notes + 1
            end
            steps[#steps + 1] = out
        end
    end
    return steps, c
end

function CR.RouteVariant(g, rules)
    local GEN = E.GuideGen
    if not (GEN and GEN.NewDraft) then return nil, L["Drafts can't be made here."] end
    local set = CR.Expand(rules)
    local base = g
    -- No deaths: start from the Hardcore version (danger data), then fit the rest.
    if set.nodeaths and GEN.Hardcore then
        local h = GEN.Hardcore(g)
        if h then base = { id = g.id, title = g.title, steps = h.steps, kind = g.kind, faction = g.faction,
            minLevel = g.minLevel, maxLevel = g.maxLevel, choices = g.choices, bosses = g.bosses, dungeon = g.dungeon } end
    end
    local steps, c = CR.AdaptSteps(base, set)
    if not steps then
        return nil, c == "walkthrough" and L["That's a dungeon walkthrough: it can't fit solo or no-dungeon rules."] or L["That route isn't loaded."]
    end
    local names = {}
    for _, id in ipairs(rules) do names[#names + 1] = CR.RULES[id].label end
    local note = (L["Fitted to your rules (%s): %d trips made the long way, %d steps left out, %d buy steps marked."]):format(
        table.concat(names, ", "), c.walks, c.dropped, c.notes)
    local honour = {}
    for _, id in ipairs(rules) do if CR.RULES[id].how == "honour" then honour[#honour + 1] = CR.RULES[id].label end end
    if #honour > 0 then note = note .. " " .. (L["Not checked in the route: %s."]):format(table.concat(honour, ", ")) end
    local extra = { choices = g.choices and E:CopyRouteData(g.choices) or nil }
    if g.kind == "walkthrough" then extra.kind, extra.bosses, extra.dungeon = "walkthrough", E:CopyRouteData(g.bosses or {}), g.dungeon end
    return GEN.NewDraft(steps, { kind = "challenge", title = ("%s (%s)"):format(tostring(g.title or g.id):gsub("|", "/"), L["challenge"]),
        side = g.faction, sources = { g }, note = note, minLevel = g.minLevel, maxLevel = g.maxLevel, extra = extra })
end

local GEN = E.GuideGen
if GEN and GEN.RegisterKind then
    GEN.RegisterKind("challenge", function(arg)
        local rules, rest = {}, {}
        for w in tostring(arg or ""):gmatch("%S+") do
            if CR.RULES[w:lower()] and #rest == 0 then rules[#rules + 1] = w:lower() else rest[#rest + 1] = w end
        end
        if #rules == 0 then return nil, L["Name the rules first: /ag studio gen challenge noflights nohearth [route]. /ag challenges rules lists them."] end
        table.sort(rules)
        local SP = E.StudioPro
        local name = table.concat(rest, " ")
        local g = SP and SP.FindRoute and name ~= "" and SP.FindRoute(name) or E:GetActiveGuide()
        if not g then return nil, L["That route isn't loaded."] end
        if GEN.Unreviewed(g) then return nil, L["Review the draft first: a variant of an unreviewed draft would be a guess on a guess."] end
        return CR.RouteVariant(g, rules)
    end, L["/ag studio gen challenge <rules> [route]: a version of a route that fits your challenge rules"])
end

---------------------------------------------------------------------------
-- /ag challenges words
---------------------------------------------------------------------------
CR.WHY = {
    name = L["Give it a name first: /ag challenges new Long walk = noflights nohearth; level 30."],
    rule = L["That isn't a rule. /ag challenges rules lists them."],
    rules = L["That's too many rules for one challenge."],
    empty = L["A challenge needs at least one rule or one milestone."],
    goals = L["A challenge holds twelve milestones at most."],
    goal = L["A milestone is a feat goal, like level 30 or finds 50 (/ag feats counters lists them)."],
    target = L["A milestone ends with a number, like level 30."],
    counter = L["Count one of the words /ag feats counters lists."],
    what = L["Say which profession: skill herbalism 150."],
    zone = L["That needs a zone, and yours can't be read here."],
    cap = L["That's more than can ever be counted for it."],
    theme = L["Pick a theme: level, zone, profession, explore or travel."],
    done = L["There's nothing left to do for that here."],
    profs = L["You have no professions to make a campaign from yet."],
    text = L["That isn't a shared challenge."],
    damaged = L["That challenge text is damaged: ask for it again."],
    long = L["That text is too long to be a challenge."],
    full = L["You have three challenges going: finish or give one up first."],
}
local function Why(why, word)
    local text = CR.WHY[why] or tostring(why)
    if why == "rule" and word then text = ("%s (%s)"):format(text, tostring(word)) end
    return text
end

local function Facts()
    local map = CurrentZone()
    local f = { level = Level(), map = map, zone = ZoneName(map), read = Reader(), profs = {} }
    local MA = E.Mastery
    if map and MA and MA.Parts then
        local ok, parts = pcall(MA.Parts, MA, map)
        f.parts = ok and parts or nil
    end
    local seen = {}
    local function add(name)
        if type(name) ~= "string" or name == "" then return end
        name = name:sub(1, 1):upper() .. name:sub(2):lower():gsub(" (%a)", function(a) return " " .. a:upper() end)
        if seen[name] then return end
        seen[name] = true
        local B = E.Branches
        local skill = B and B.GetProfessionSkill and B:GetProfessionSkill(name)
        if tonumber(skill) then f.profs[#f.profs + 1] = { name = name, skill = tonumber(skill) } end
    end
    local PMX = E.ProfMastery
    local mine = PMX and PMX.Mine and PMX.Mine() or {}
    for _, name in ipairs(mine) do add(name) end
    if #mine == 0 and E.Branches and E.Branches.ReadProfessions then
        local ok, list = pcall(E.Branches.ReadProfessions, E.Branches)
        if ok and type(list) == "table" then
            local names = {}
            for name in pairs(list) do names[#names + 1] = name end
            table.sort(names)
            for _, name in ipairs(names) do add(name) end
        end
    end
    return f
end
CR.Facts = Facts

local function StartDef(def)
    local run, why = CR.Start(def)
    if not run then Say(Why(why)); return end
    Say((L["Challenge started: %s."]):format(run.name))
    local read = Reader()
    for _, id in ipairs(run.rules) do AetherGuide.Out("  " .. CR.RuleText(id)) end
    for _, g in ipairs(run.goals) do AetherGuide.Out("  [ ] " .. E.Feats.ProgressText(g, read)) end
    AetherGuide.Out("  " .. L["Only what the add-on can see is noted; the rest is on your honour."])
end

local function RunAt(n)
    local running = Running()
    return running[tonumber(n) or 1], tonumber(n) or 1
end

local function IndexInStore(run)
    for i, r in ipairs(CR.Store().runs) do if r == run then return i end end
end

function CR.StatusLines()
    local read = Reader()
    local out = {}
    for i, run in ipairs(Running()) do
        local done, total = CR.Progress(run, read)
        local slips = SlipCount(run)
        out[#out + 1] = ("%d. %s: %s, %s"):format(i, run.name,
            total > 0 and (L["%d of %d milestones"]):format(done, total) or L["rules only"],
            slips == 0 and L["nothing seen breaking the rules"] or (L["%d slips noted"]):format(slips))
        for _, g in ipairs(run.goals) do
            out[#out + 1] = "    " .. (g.done and "[x] " or g.failed and "[-] " or "[ ] ") .. E.Feats.ProgressText(g, read)
        end
    end
    return out
end

local function Journal(arg)
    local run = RunAt(arg)
    local entries, title
    if run then entries, title = run.journal, run.name
    else
        local h = CR.Store().history[1]
        if not h then Say(L["No challenge running. /ag challenges make or new starts one."]); return end
        entries, title = h.journal or {}, h.name
    end
    Say((L["Journal of %s:"]):format(title))
    if #entries == 0 then AetherGuide.Out("  " .. L["Nothing noted. The add-on can't see everything, so that's what it saw, not proof."]) end
    for _, e in ipairs(entries) do
        local when = date and date("%d %b %H:%M", e.at or 0) or tostring(e.at)
        local who = e.by == "you" and L["you noted"] or L["seen"]
        AetherGuide.Out(("  %s, %s %d%s: %s - %s (%s)"):format(when, L["level"], e.level or 0, e.zone and (", " .. e.zone) or "",
            (CR.RULES[e.rule] or {}).label or tostring(e.rule), e.why or "", who))
    end
    if (run and run.more or 0) > 0 then AetherGuide.Out("  " .. (L["(%d older entries counted, not kept)"]):format(run.more)) end
end

-- "history 2" / "h 2": a finished run; "2": a running one; "": the first
-- running one, or the last finished.
local function Pick(arg)
    arg = tostring(arg or ""):lower()
    local h = arg:match("^h%a*%s*(%d*)$")
    if h then return CR.Store().history[tonumber(h) or 1] end
    if arg:match("^%d+$") then return (RunAt(arg)) end
    return (RunAt(1)) or CR.Store().history[1]
end
CR.Pick = Pick

local function Card(arg)
    local run = Pick(arg)
    if not run then Say(L["No challenge to sum up yet."]); return end
    local lines = CR.CardLines(CR.Card(run, Reader(), Level()))
    Copy(L["Challenge scorecard"], table.concat(lines, "\n"))
end

local SUB = {}
SUB.rules = function()
    Say(L["Challenge rules (watched: the add-on notices; on your honour: it can't see it):"])
    for _, id in ipairs(CR.RULE_ORDER) do AetherGuide.Out(("  %s - %s"):format(id, CR.RuleText(id))) end
    AetherGuide.Out("  " .. L["Make one: /ag challenges new Long walk = noflights nohearth; level 30; finds 40"])
    AetherGuide.Out("  " .. L["Or let the add-on make one: /ag challenges make level, zone, profession, explore or travel, then rules if you like."])
end
SUB.new = function(arg)
    local def, why, word = CR.Parse(arg)
    if not def then Say(Why(why, word)); return end
    StartDef(def)
end
SUB.make = function(arg)
    local theme, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    theme = (theme or ""):lower()
    local rules, why, word = CR.ParseRules(rest)
    if not rules then Say(Why(why, word)); return end
    local def
    def, why = CR.Generate(theme, rules, Facts())
    if not def then Say(Why(why)); return end
    StartDef(def)
end
SUB.status = function()
    local lines = CR.StatusLines()
    if #lines == 0 then Say(L["No challenge running. /ag challenges make or new starts one."]); return end
    Say(L["Your challenges running:"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end
SUB.journal = Journal
SUB.slip = function(arg)
    local n, rule, text = tostring(arg or ""):match("^(%d+)%s+(%a+)%s*(.-)$")
    local run = n and RunAt(n)
    if not (run and rule and CR.Breaks(run, rule:lower())) then
        Say(L["Try: /ag challenges slip <n> <rule> [what happened], for a rule of that challenge."]); return
    end
    CR.Note(run, { rule = CR.Breaks(run, rule:lower()), why = Clean(text, CR.SLIP_TEXT) or L["you noted it"], at = Now(),
        level = Level(), zone = ZoneName(CurrentZone()), by = "you" })
    Say(L["Noted in the journal."])
end
SUB.card = Card
SUB.finish = function(arg)
    local run = RunAt(arg)
    local i = run and IndexInStore(run)
    if not i then Say(L["No running challenge with that number. /ag challenges status lists them."]); return end
    CR.Progress(run, Reader())
    local entry, news = CR.End(i, "done")
    Say((L["Challenge finished: %s."]):format(entry.name))
    for _, l in ipairs(news or {}) do Say(l) end
    for _, l in ipairs(CR.CardLines(CR.Card(entry, nil, entry.endLevel))) do AetherGuide.Out("  " .. l) end
end
SUB.giveup = function(arg)
    local run = RunAt(arg)
    local i = run and IndexInStore(run)
    if not i then Say(L["No running challenge with that number. /ag challenges status lists them."]); return end
    local entry = CR.End(i, "given")
    Say((L["Challenge given up: %s. It's kept in your history."]):format(entry.name))
end
SUB.history = function()
    local h = CR.Store().history
    if #h == 0 then Say(L["No finished challenges yet."]); return end
    Say(L["Your finished challenges (newest first):"])
    for i, e in ipairs(h) do
        AetherGuide.Out(("  %d. %s - %s, %s, %s"):format(i, e.name, CR.RESULT[e.status] or tostring(e.status),
            (L["levels %d to %d"]):format(e.startLevel or 0, e.endLevel or 0),
            e.goalsTotal and e.goalsTotal > 0 and (L["%d of %d milestones"]):format(e.goalsDone or 0, e.goalsTotal) or L["rules only"]))
    end
    AetherGuide.Out("  " .. L["/ag challenges card history <n> shows one in full."])
end
SUB.records = function()
    local lines = CR.RecordLines(CR.Records())
    if #lines == 0 then Say(L["No records yet: finish or give up a challenge and it counts."]); return end
    Say(L["Your records, by set of rules (all characters):"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end
SUB.share = function(arg)
    local run = Pick(arg)
    if not run then Say(L["No challenge with that number. /ag challenges status lists them."]); return end
    local text, why = CR.Export(CR.DefOf(run))
    if not text then Say(Why(why)); return end
    Copy(L["Your challenge, to share"], text)
end
SUB.import = function(arg)
    local def, why, word = CR.Import(arg)
    if not def then Say(Why(why, word)); return end
    local defs = CR.Defs()
    defs[#defs + 1] = { name = def.name, text = CR.Export(def), at = Now() }
    while #defs > CR.KEEP_DEFS do table.remove(defs, 1) end
    Say((L["Challenge read: %s. It's kept in your list (/ag challenges saved); /ag challenges play %d starts it."]):format(def.name, #defs))
    for _, id in ipairs(def.rules) do AetherGuide.Out("  " .. CR.RuleText(id)) end
    for _, g in ipairs(def.goals) do AetherGuide.Out("  " .. E.Feats.GoalText(g)) end
end
SUB.saved = function()
    local defs = CR.Defs()
    if #defs == 0 then Say(L["No kept challenges. /ag challenges import <text> adds one a friend shared."]); return end
    Say(L["Challenges you kept:"])
    for i, d in ipairs(defs) do AetherGuide.Out(("  %d. %s"):format(i, tostring(d.name))) end
end
SUB.play = function(arg)
    local d = CR.Defs()[tonumber(arg) or 0]
    local def = d and CR.Import(d.text)
    if not def then Say(L["No kept challenge with that number. /ag challenges saved lists them."]); return end
    StartDef(def)
end

CR.SUB = SUB
if Ch then
    for word, fn in pairs(SUB) do
        Ch.SUB[word] = function(rest)
            local ok, err = pcall(fn, rest)
            if not ok and E.ReportError then E:ReportError("challenge rules", err) end
        end
    end
    Ch.EXTRA[#Ch.EXTRA + 1] = function()
        local out = {}
        local lines = CR.StatusLines()
        if #lines > 0 then
            out[#out + 1] = L["Your own challenges:"]
            for _, l in ipairs(lines) do out[#out + 1] = "  " .. l end
        end
        out[#out + 1] = L["Your own rules: /ag challenges rules, make, new, status, journal, card, history, records, share, import."]
        return out
    end
end

---------------------------------------------------------------------------
-- Home (order 99)
---------------------------------------------------------------------------
function CR.HomeItems()
    local out = {}
    local running = Running()
    if #running == 0 then return out end
    local read = Reader()
    for _, run in ipairs(running) do
        local done, total = CR.Progress(run, read)
        out[#out + 1] = {
            text = ("%s %s"):format(run.name, total > 0 and ("%d/%d"):format(done, total) or ""),
            tip = function() return run.name, CR.CardLines(CR.Card(run, read, Level())) end,
            click = function() SUB.status() end,
        }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "challengeRules", order = 99, head = L["Your challenge"], items = function() return CR.HomeItems() end })
end
