-- AetherGuide/Feats.lua
-- 7.0 Aether Living World: your own feats and challenge campaigns. Builds
-- on the challenges (Challenges.lua): they stay as they are; these are the
-- goals you make up yourself, counted from what the add-on already knows.
--
--   * Custom achievement designer (7077): a feat is a name, a count and a
--     target, optionally "with no deaths":
--       /ag feats new Explorer = finds 50
--       /ag feats new Iron will = level 30 nodeaths
--       /ag feats new Herbalist = skill herbalism 150
--     /ag feats counters lists what can be counted, with where you are now.
--     /ag feats share <n> gives it as text for a friend; /ag feats import
--     <text> adds one a friend shared.
--   * Adventure challenge campaigns (7078): a themed set of feats, done
--     together. Themes made from the data for where you are:
--       zone      every quest, area, rare and story of your zone
--       stories   the next three story chains
--       level     the next ten levels and 30 quests, with no deaths
--       explorer  25 more finds in your discovery journal and one more zone mastered
--       dungeons  three more dungeons run with no deaths
--     or your own: /ag feats campaign new <name>, then
--     /ag feats campaign add <n> <counter> [what] <target> [nodeaths].
-- Checked as you play (a feat with no deaths breaks when you die); a line
-- in chat when one is done, and it goes in your chronicle when that's on.
-- Open feats near done are offered to the Adventure Director. Kept per
-- character in AetherGuideCharDB.feats: FT.KEEP feats and FT.KEEP_CAMPAIGNS
-- campaigns, the oldest finished ones go first.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local FT = {}
E.Feats = FT

FT.KEEP = 50
FT.KEEP_CAMPAIGNS = 20
FT.MAX_RUNNING = 3        -- campaigns going at once
FT.NAME = 40
FT.CHECK = 30             -- seconds between checks

E:RegisterSetting({
    key = "featsLine", section = "display", default = true,
    label = L["Feats and campaigns under the step"],
    tooltip = L["A line under the step with the campaign you're closest to finishing. Only shows once you've started one with /ag feats."],
})

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function Level() return tonumber(P(UnitLevel and UnitLevel("player"))) or 1 end
local function Count(t) local n = 0; for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end; return n end
local function CDB(key) return type(AetherGuideCharDB) == "table" and AetherGuideCharDB[key] or nil end
local function Money(c) return E.Alts and E.Alts.FormatMoney and E.Alts.FormatMoney(c) or tostring(c) end

---------------------------------------------------------------------------
-- What can be counted. get(what) returns a number now (or nil: can't tell).
-- since: progress counts from when the feat was made. scale: the target is
-- typed in other units (gold). zone: `what` is a map. cap: most it can reach.
---------------------------------------------------------------------------
local function MasteryPart(map, part)
    local MA = E.Mastery
    if not (MA and map) then return nil end
    local ok, parts = pcall(MA.Parts, MA, tonumber(map))
    local p = ok and parts and parts[part]
    return p and p.done or nil, p and p.total or nil
end

FT.COUNTERS = {
    level = { label = L["your level"], get = function() return Level() end, cap = 60 },
    quests = { label = L["quests handed in"], since = true,
        get = function() return Count(E.completedQuests) end },
    gold = { label = L["gold you hold"], scale = 10000,
        get = function() return tonumber(P(GetMoney and GetMoney())) end },
    skill = { label = L["a profession's skill"], needs = true,
        get = function(what) local B = E.Branches; return B and B.GetProfessionSkill and B:GetProfessionSkill(what) or nil end },
    finds = { label = L["finds in your discovery journal"], cap = 300,
        get = function() local l = CDB("discoveryLog"); return type(l) == "table" and #l or 0 end },
    rares = { label = L["rares killed (discovery journal)"],
        get = function()
            local n = 0
            for _, d in ipairs(type(CDB("discoveryLog")) == "table" and CDB("discoveryLog") or {}) do
                if d.kind == "rare" and d.killed then n = n + 1 end
            end
            return n
        end },
    stories = { label = L["story chains finished"],
        get = function() local ZS = E.ZoneStories; return ZS and (ZS:Totals()) or nil end },
    mastered = { label = L["zones mastered"],
        get = function() return Count(CDB("masteredZones")) end },
    dungeons = { label = L["dungeons run with no deaths"],
        get = function() local c = CDB("challenges"); return type(c) == "table" and Count(c.deathless) or 0 end },
    memories = { label = L["memories in your memory book"], cap = 100,
        get = function() local l = CDB("memoryBook"); return type(l) == "table" and #l or 0 end },
    zonequests = { label = L["quests of a zone"], zone = true, get = function(map) return MasteryPart(map, "quests") end,
        total = function(map) return select(2, MasteryPart(map, "quests")) end },
    zoneareas = { label = L["areas of a zone"], zone = true, get = function(map) return MasteryPart(map, "explore") end,
        total = function(map) return select(2, MasteryPart(map, "explore")) end },
    zonerares = { label = L["rares of a zone"], zone = true, get = function(map) return MasteryPart(map, "rares") end,
        total = function(map) return select(2, MasteryPart(map, "rares")) end },
    zonestories = { label = L["story chains of a zone"], zone = true,
        get = function(map) local ZS = E.ZoneStories; local z = ZS and ZS:Zone(tonumber(map)); return z and z.done or nil end,
        total = function(map) local ZS = E.ZoneStories; local z = ZS and ZS:Zone(tonumber(map)); return z and z.total or nil end },
}
FT.ORDER = { "level", "quests", "gold", "skill", "finds", "rares", "stories", "mastered", "dungeons", "memories",
    "zonequests", "zoneareas", "zonerares", "zonestories" }

local function Deaths()
    local c = CDB("challenges")
    return type(c) == "table" and tonumber(c.deaths) or 0
end

---------------------------------------------------------------------------
-- Feats (pure parts first)
---------------------------------------------------------------------------
function FT.Clean(text, max)
    if text == nil then return nil end
    text = tostring(text):gsub("|", "/"):gsub("[%c=;]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
    if text == "" then return nil end
    return text:sub(1, max or FT.NAME)
end

-- "<counter> [what] <target> [nodeaths]" -> { c, what, target, nodeaths }
-- or nil and why. Pure.
function FT.ParseGoal(text)
    local words = {}
    for w in tostring(text or ""):gmatch("%S+") do words[#words + 1] = w end
    local nodeaths = false
    if words[#words] and words[#words]:lower() == "nodeaths" then nodeaths = true; table.remove(words) end
    local target = tonumber(words[#words] or "")
    if not target or target <= 0 then return nil, "target" end
    table.remove(words)
    local c = (table.remove(words, 1) or ""):lower()
    local what
    local cname, map = c:match("^(%a+)@(%d+)$")
    if cname then c, what = cname, tonumber(map) end
    local def = FT.COUNTERS[c]
    if not def then return nil, "counter" end
    if def.needs then
        what = table.concat(words, " "):gsub("_", " ")
        if what == "" then return nil, "what" end
        what = what:sub(1, 1):upper() .. what:sub(2):lower():gsub(" (%a)", function(a) return " " .. a:upper() end)
    elseif def.zone and not what then
        return nil, "zone"
    end
    if def.cap and target > def.cap then return nil, "cap" end
    return { c = c, what = what, target = target, nodeaths = nodeaths }
end

-- "<name> = <goal>" -> a feat or nil and why. Pure apart from FT.ParseGoal.
function FT.Parse(text)
    local name, goal = tostring(text or ""):match("^%s*(.-)%s*=%s*(.-)%s*$")
    name = FT.Clean(name)
    if not name then return nil, "name" end
    local g, why = FT.ParseGoal(goal)
    if not g then return nil, why end
    g.name = name
    return g
end

-- The goal as typed: "skill Herbalism 150 nodeaths". Pure.
function FT.GoalText(g)
    local c = g.c
    if FT.COUNTERS[c] and FT.COUNTERS[c].zone and g.what then c = c .. "@" .. tostring(g.what) end
    local bits = { c }
    if g.what and not (FT.COUNTERS[g.c] and FT.COUNTERS[g.c].zone) then bits[#bits + 1] = tostring(g.what):gsub(" ", "_") end
    bits[#bits + 1] = tostring(g.target)
    if g.nodeaths then bits[#bits + 1] = "nodeaths" end
    return table.concat(bits, " ")
end

-- Start a goal: note where you are now. read = { get(c, what), deaths }.
function FT.Start(g, read, now)
    local def = FT.COUNTERS[g.c]
    g.made = g.made or now
    if def and def.since then g.base = read.get(g.c, g.what) or 0 end
    if g.nodeaths then g.d0 = read.deaths or 0 end
    return g
end

-- Where a goal stands: have, need (in the counter's units). Pure on read.
function FT.Progress(g, read)
    local def = FT.COUNTERS[g.c]
    if not def then return nil end
    local v = read.get(g.c, g.what)
    if v == nil then return nil, g.target end
    if def.since then v = v - (g.base or 0) end
    local need = g.target * (def.scale or 1)
    return math.max(0, v), need
end

-- "done", "failed" or nil. Pure on read.
function FT.Judge(g, read)
    if g.done or g.failed then return nil end
    if g.nodeaths and (read.deaths or 0) > (g.d0 or 0) then return "failed" end
    local have, need = FT.Progress(g, read)
    if have and need and have >= need then return "done" end
    return nil
end

-- "finds 12/50" in words. Pure apart from L.
function FT.ProgressText(g, read)
    local def = FT.COUNTERS[g.c] or {}
    local have, need = FT.Progress(g, read)
    local label = def.label or g.c
    if g.what and def.needs then label = tostring(g.what) end
    if g.what and def.zone then
        local DJ = E.Discovery
        label = ("%s (%s)"):format(label, DJ and DJ.ZoneName(g.what) or ("#" .. tostring(g.what)))
    end
    local text
    if g.c == "gold" then
        text = ("%s %s/%s"):format(label, Money(have or 0), Money(need or 0))
    else
        text = ("%s %s/%s"):format(label, have and tostring(math.floor(have)) or "?", tostring(math.floor(need or 0)))
    end
    if g.nodeaths then text = text .. ", " .. L["no deaths"] end
    return text
end

-- Keep a list to its size: the oldest finished go first. Pure on the list.
function FT.Trim(list, cap)
    local i = 1
    while #list > cap and i <= #list do
        if list[i].done or list[i].failed then table.remove(list, i) else i = i + 1 end
    end
    while #list > cap do table.remove(list, 1) end
end

---------------------------------------------------------------------------
-- Campaigns (pure: facts in, a campaign out)
---------------------------------------------------------------------------
-- facts = { level, map, zone, parts = Mastery parts, story = { done, total },
--   read = the reader (for counts now) }.
FT.THEMES = { "zone", "stories", "level", "explorer", "dungeons" }
FT.TEMPLATES = {
    zone = function(f)
        if not f.map then return nil, "zone" end
        local objs = {}
        local function part(c, p) if p and p.total > 0 and p.done < p.total then objs[#objs + 1] = { c = c, what = f.map, target = p.total } end end
        local parts = f.parts or {}
        part("zonequests", parts.quests); part("zoneareas", parts.explore); part("zonerares", parts.rares)
        part("zonestories", f.story)
        if #objs == 0 then return nil, "done" end
        return { name = (L["All of %s"]):format(f.zone or "?"), theme = "zone", objs = objs }
    end,
    stories = function(f)
        local all = f.storiesAll
        if not (all and all.total > 0) then return nil, "data" end
        if all.done >= all.total then return nil, "done" end
        return { name = L["Storyteller"], theme = "stories",
            objs = { { c = "stories", target = math.min(all.total, all.done + 3) } } }
    end,
    level = function(f)
        local lvl = f.level or 1
        if lvl >= 60 then return nil, "done" end
        local to = math.min(60, (math.floor(lvl / 10) + 1) * 10)
        return { name = (L["Onward to level %d"]):format(to), theme = "level",
            objs = { { c = "level", target = to, nodeaths = true }, { c = "quests", target = 30 } } }
    end,
    explorer = function(f)
        local finds = f.read.get("finds") or 0
        if finds + 25 > FT.COUNTERS.finds.cap then return nil, "done" end
        return { name = L["Explorer"], theme = "explorer",
            objs = { { c = "finds", target = finds + 25 }, { c = "mastered", target = (f.read.get("mastered") or 0) + 1 } } }
    end,
    dungeons = function(f)
        return { name = L["Dungeon delver"], theme = "dungeons",
            objs = { { c = "dungeons", target = (f.read.get("dungeons") or 0) + 3 } } }
    end,
}

function FT.MakeCampaign(theme, facts, now)
    local make = FT.TEMPLATES[theme]
    if not make then return nil, "theme" end
    local c, why = make(facts)
    if not c then return nil, why end
    c.made = now
    for _, o in ipairs(c.objs) do FT.Start(o, facts.read, now) end
    return c
end

-- A campaign's objectives done, how many, and "done"/"failed"/nil. Pure on read.
function FT.CampaignState(c, read)
    local done = 0
    for _, o in ipairs(c.objs or {}) do
        if not o.done and not o.failed then
            local r = FT.Judge(o, read)
            if r == "done" then o.done = read.now or 0 elseif r == "failed" then o.failed = read.now or 0 end
        end
        if o.done then done = done + 1 end
        if o.failed and not c.failed and not c.done then return done, "failed" end
    end
    if #(c.objs or {}) > 0 and done >= #c.objs and not c.done then return done, "done" end
    return done, nil
end

---------------------------------------------------------------------------
-- Live
---------------------------------------------------------------------------
function FT.Store()
    if type(AetherGuideCharDB) ~= "table" then return { list = {}, campaigns = {} } end
    local s = AetherGuideCharDB.feats
    if type(s) ~= "table" then s = {}; AetherGuideCharDB.feats = s end
    s.list = type(s.list) == "table" and s.list or {}
    s.campaigns = type(s.campaigns) == "table" and s.campaigns or {}
    return s
end
local function Peek()
    local s = CDB("feats")
    return type(s) == "table" and type(s.list) == "table" and s.list or {}, type(s) == "table" and type(s.campaigns) == "table" and s.campaigns or {}
end

function FT.Reader()
    return { now = Now(), deaths = Deaths(), get = function(c, what)
        local def = FT.COUNTERS[c]
        if not def then return nil end
        local ok, v = pcall(def.get, what)
        return ok and tonumber(v) or nil
    end }
end

function FT:Open()
    local list, camps = Peek()
    local n = 0
    for _, f in ipairs(list) do if not (f.done or f.failed) then n = n + 1 end end
    for _, c in ipairs(camps) do if not (c.done or c.failed) then n = n + 1 end end
    return n
end

local function Chronicle(kind, text) if E.ChronicleAdd then E:ChronicleAdd(kind, text) end end

function FT:Check(quiet)
    local list, camps = Peek()
    local read = FT.Reader()
    local news = {}
    for _, f in ipairs(list) do
        local r = FT.Judge(f, read)
        if r == "done" then
            f.done = read.now
            news[#news + 1] = (L["Feat done: %s."]):format(f.name)
            Chronicle("feat", (L["Feat done: %s"]):format(f.name))
        elseif r == "failed" then
            f.failed = read.now
            news[#news + 1] = (L["Feat broken: %s (you died)."]):format(f.name)
        end
    end
    for _, c in ipairs(camps) do
        if not (c.done or c.failed) then
            local before = 0
            for _, o in ipairs(c.objs) do if o.done then before = before + 1 end end
            local done, r = FT.CampaignState(c, read)
            if r == "done" then
                c.done = read.now
                news[#news + 1] = (L["Campaign finished: %s. All %d done."]):format(c.name, #c.objs)
                Chronicle("campaign", (L["Campaign finished: %s"]):format(c.name))
            elseif r == "failed" then
                c.failed = read.now
                news[#news + 1] = (L["Campaign broken: %s (you died)."]):format(c.name)
            elseif done > before then
                news[#news + 1] = (L["Campaign %s: %d of %d done."]):format(c.name, done, #c.objs)
            end
        end
    end
    if not quiet then for _, t in ipairs(news) do E:Print(t) end end
    return news
end

FT.dirty = false
local function Dirty() FT.dirty = true end
for _, ev in ipairs({ "QUEST_TURNED_IN", "PLAYER_LEVEL_UP", "PLAYER_DEAD", "SKILL_LINES_CHANGED" }) do
    E:OnGameEvent(ev, "Feats", Dirty)
end
E:RegisterCallback("DISCOVERY_ADDED", Dirty)
FT.since = 0
E:RegisterNavigationTask("feats", 3, function() return CDB("feats") ~= nil end, function()
    FT.since = FT.since + 3
    if FT:Open() == 0 then return end
    if not FT.dirty and FT.since < FT.CHECK then return end
    FT.dirty, FT.since = false, 0
    local ok, err = pcall(FT.Check, FT)
    if not ok and E.ReportError then E:ReportError("feats", err) end
end)

---------------------------------------------------------------------------
-- Sharing (pure)
---------------------------------------------------------------------------
-- "AGFEAT1:Explorer=finds 50"; "AGCAMP1:All of Elwynn;zonequests@1429 40;zoneareas@1429 12"
function FT.ShareFeat(f) return ("AGFEAT1:%s=%s"):format(f.name, FT.GoalText(f)) end
function FT.ShareCampaign(c)
    local bits = { "AGCAMP1:" .. c.name }
    for _, o in ipairs(c.objs) do bits[#bits + 1] = FT.GoalText(o) end
    return table.concat(bits, ";")
end

-- Read a shared string: "feat", def or "campaign", def; nil and why.
function FT.Import(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    local body = text:match("^AGFEAT1:(.+)$")
    if body then
        local f, why = FT.Parse(body)
        if not f then return nil, why end
        return "feat", f
    end
    body = text:match("^AGCAMP1:(.+)$")
    if body then
        local parts = {}
        for p in body:gmatch("[^;]+") do parts[#parts + 1] = p end
        local name = FT.Clean(table.remove(parts, 1))
        if not name or #parts == 0 or #parts > 12 then return nil, "campaign" end
        local objs = {}
        for _, p in ipairs(parts) do
            local g, why = FT.ParseGoal(p)
            if not g then return nil, why end
            objs[#objs + 1] = g
        end
        return "campaign", { name = name, theme = "shared", objs = objs }
    end
    return nil, "text"
end

---------------------------------------------------------------------------
-- /ag feats
---------------------------------------------------------------------------
FT.WHY = {
    name = L["Give it a name first: /ag feats new Explorer = finds 50."],
    target = L["End with a number: /ag feats new Explorer = finds 50."],
    counter = L["Count one of the words /ag feats counters lists."],
    what = L["Say which profession: /ag feats new Herbalist = skill herbalism 150."],
    zone = L["That count needs a zone; a zone campaign sets it for you (/ag feats campaign start zone)."],
    cap = L["That's more than can ever be counted for it."],
    theme = L["Pick a theme: zone, stories, level, explorer or dungeons."],
    done = L["There's nothing left to do for that here."],
    data = L["Nothing is known to count for that yet."],
    text = L["That isn't a shared feat or campaign."],
    campaign = L["That campaign text is broken."],
}

local function Lines()
    local list, camps = Peek()
    local read = FT.Reader()
    local out = {}
    for i, f in ipairs(list) do
        local state = f.done and (" - " .. L["done"]) or f.failed and (" - " .. L["broken"]) or ""
        out[#out + 1] = ("%d. %s: %s%s"):format(i, f.name, FT.ProgressText(f, read), state)
    end
    local cl = {}
    for i, c in ipairs(camps) do
        local done = 0
        for _, o in ipairs(c.objs) do if o.done then done = done + 1 end end
        local state = c.done and L["finished"] or c.failed and L["broken"] or (L["%d of %d done"]):format(done, #c.objs)
        cl[#cl + 1] = ("%d. %s (%s)"):format(i, c.name, state)
        if not (c.done or c.failed) then
            for _, o in ipairs(c.objs) do
                cl[#cl + 1] = "    " .. (o.done and "[x] " or "[ ] ") .. FT.ProgressText(o, read)
            end
        end
    end
    return out, cl
end

local function Copy(title, text)
    if E.OpenCopyText then E.OpenCopyText(title, text) else E:Print(text) end
end

local function Campaign(arg)
    local word, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    local s = FT.Store()
    local running = 0
    for _, c in ipairs(s.campaigns) do if not (c.done or c.failed) then running = running + 1 end end
    if word == "start" or word == "new" then
        if running >= FT.MAX_RUNNING then E:Print(L["You have three campaigns going: finish or drop one first."]); return end
        local c, why
        if word == "new" then
            local name = FT.Clean(rest)
            if not name then E:Print(L["Try: /ag feats campaign new My summer."]); return end
            c = { name = name, theme = "custom", objs = {}, made = Now() }
        else
            local theme, name = rest:match("^(%S*)%s*(.-)$")
            local DJ, MA, ZS = E.Discovery, E.Mastery, E.ZoneStories
            local map = DJ and DJ:CurrentZone()
            local facts = { level = Level(), map = map, zone = map and DJ.ZoneName(map), read = FT.Reader() }
            if map and MA then local ok, parts = pcall(MA.Parts, MA, map); facts.parts = ok and parts or nil end
            local z = map and ZS and ZS:Zone(map)
            if z then facts.story = { done = z.done, total = z.total } end
            if ZS then
                local done, total = ZS:Totals()
                facts.storiesAll = { done = done, total = total }
            end
            c, why = FT.MakeCampaign((theme or ""):lower(), facts, Now())
            if not c then E:Print(FT.WHY[why] or tostring(why)); return end
            if FT.Clean(name) then c.name = FT.Clean(name) end
            c.d0 = Deaths()
        end
        s.campaigns[#s.campaigns + 1] = c
        FT.Trim(s.campaigns, FT.KEEP_CAMPAIGNS)
        E:Print((L["Campaign started: %s."]):format(c.name))
        for _, o in ipairs(c.objs) do AetherGuide.Out("  [ ] " .. FT.ProgressText(o, FT.Reader())) end
        if #c.objs == 0 then AetherGuide.Out("  " .. L["Add to it: /ag feats campaign add <n> <counter> [what] <target> [nodeaths]."]) end
        return
    elseif word == "add" then
        local n, goal = rest:match("^(%d+)%s+(.+)$")
        local c = n and s.campaigns[tonumber(n)]
        if not (c and not c.done and not c.failed) then E:Print(L["No running campaign with that number. /ag feats campaign lists them."]); return end
        if #c.objs >= 12 then E:Print(L["A campaign holds twelve at most."]); return end
        local g, why = FT.ParseGoal(goal)
        if not g then E:Print(FT.WHY[why] or tostring(why)); return end
        FT.Start(g, FT.Reader(), Now())
        c.objs[#c.objs + 1] = g
        E:Print((L["Added to %s: %s."]):format(c.name, FT.ProgressText(g, FT.Reader())))
        return
    elseif word == "drop" then
        local n = tonumber(rest)
        local c = n and s.campaigns[n]
        if not c then E:Print(L["No campaign with that number. /ag feats campaign lists them."]); return end
        table.remove(s.campaigns, n)
        E:Print((L["Campaign dropped: %s."]):format(c.name))
        return
    elseif word == "share" then
        local c = s.campaigns[tonumber(rest) or 0]
        if not (c and #c.objs > 0) then E:Print(L["No campaign with that number. /ag feats campaign lists them."]); return end
        Copy(L["Your campaign, to share"], FT.ShareCampaign(c))
        return
    end
    local _, cl = Lines()
    if #cl > 0 then
        E:Print(L["Your campaigns:"])
        for _, l in ipairs(cl) do AetherGuide.Out("  " .. l) end
    end
    E:Print(L["Start one in the zone you're in: /ag feats campaign start zone, stories, level, explorer or dungeons (and a name if you like), or your own with /ag feats campaign new <name>."])
end

function FT.Command(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "new" then
        local f, why = FT.Parse(arg)
        if not f then E:Print(FT.WHY[why] or tostring(why)); return end
        local s = FT.Store()
        FT.Start(f, FT.Reader(), Now())
        s.list[#s.list + 1] = f
        FT.Trim(s.list, FT.KEEP)
        E:Print((L["Feat made: %s (%s)."]):format(f.name, FT.ProgressText(f, FT.Reader())))
        FT:Check()
        return
    elseif word == "counters" then
        E:Print(L["What a feat can count (where you are now):"])
        local read = FT.Reader()
        for _, c in ipairs(FT.ORDER) do
            local def = FT.COUNTERS[c]
            local v = not (def.needs or def.zone) and read.get(c) or nil
            if c == "gold" and v then v = Money(v) end
            AetherGuide.Out(("  %s: %s%s"):format(c, def.label, v and (" (" .. tostring(v) .. ")") or ""))
        end
        AetherGuide.Out("  " .. L["Add nodeaths at the end to make it count only if you don't die before it's done."])
        return
    elseif word == "campaign" or word == "campaigns" then
        return Campaign(arg)
    elseif word == "drop" or word == "share" then
        local s = FT.Store()
        local n = tonumber(arg)
        local f = n and s.list[n]
        if not f then E:Print(L["No feat with that number. /ag feats lists them."]); return end
        if word == "share" then return Copy(L["Your feat, to share"], FT.ShareFeat(f)) end
        table.remove(s.list, n)
        E:Print((L["Feat dropped: %s."]):format(f.name))
        return
    elseif word == "import" then
        local kind, def = FT.Import(arg)
        if not kind then E:Print(FT.WHY[def] or tostring(def)); return end
        local s = FT.Store()
        local read = FT.Reader()
        if kind == "feat" then
            FT.Start(def, read, Now())
            s.list[#s.list + 1] = def
            FT.Trim(s.list, FT.KEEP)
            E:Print((L["Feat made: %s (%s)."]):format(def.name, FT.ProgressText(def, read)))
        else
            def.made, def.d0 = Now(), Deaths()
            for _, o in ipairs(def.objs) do FT.Start(o, read, def.made) end
            s.campaigns[#s.campaigns + 1] = def
            FT.Trim(s.campaigns, FT.KEEP_CAMPAIGNS)
            E:Print((L["Campaign started: %s."]):format(def.name))
        end
        return
    elseif word == "clear" then
        local s = FT.Store()
        for _, l in ipairs({ s.list, s.campaigns }) do
            for i = #l, 1, -1 do if l[i].done or l[i].failed then table.remove(l, i) end end
        end
        E:Print(L["Finished feats and campaigns cleared."])
        return
    elseif word ~= "" then
        E:Print(L["Try: /ag feats new <name> = <counter> <target>, counters, drop <n>, share <n>, import <text>, clear, or /ag feats campaign."])
        return
    end
    FT:Check()
    local fl, cl = Lines()
    if #fl == 0 and #cl == 0 then
        E:Print(L["No feats yet. Make one: /ag feats new Explorer = finds 50 (/ag feats counters lists what can count), or start a campaign: /ag feats campaign."])
        return
    end
    if #fl > 0 then E:Print(L["Your feats:"]); for _, l in ipairs(fl) do AetherGuide.Out("  " .. l) end end
    if #cl > 0 then E:Print(L["Your campaigns:"]); for _, l in ipairs(cl) do AetherGuide.Out("  " .. l) end end
end

E:RegisterSlash("feats", FT.Command, L["your own feats and challenge campaigns (/ag feats new, /ag feats campaign)"])

---------------------------------------------------------------------------
-- Under the step, the Adventure Director, search, the dashboard
---------------------------------------------------------------------------
-- The running campaign closest to done: campaign, done count.
function FT:Closest()
    local _, camps = Peek()
    local best, bestDone, bestShare
    for _, c in ipairs(camps) do
        if not (c.done or c.failed) and #c.objs > 0 then
            local done = 0
            for _, o in ipairs(c.objs) do if o.done then done = done + 1 end end
            local share = done / #c.objs
            if not bestShare or share > bestShare then best, bestDone, bestShare = c, done, share end
        end
    end
    return best, bestDone
end

E:RegisterNoteLine("feats", function()
    if E:GetSetting("featsLine") == false then return nil end
    local c, done = FT:Closest()
    if not c then return nil end
    return E:ThemeText("|cffffd966") .. (L["Campaign: %s, %d of %d done"]):format(c.name, done, #c.objs) .. "|r"
end, 7)

if E.RegisterOpportunitySource then
    E:RegisterOpportunitySource("feats", function()
        local out = {}
        local list, camps = Peek()
        local read = FT.Reader()
        local function offer(g, name, id)
            if g.done or g.failed then return end
            local have, need = FT.Progress(g, read)
            if not (have and need and need > 0) then return end
            local share = have / need
            if share < 0.5 then return end
            out[#out + 1] = { id = id, kind = "feat", title = (L["Feat: %s (%s)"]):format(name, FT.ProgressText(g, read)),
                why = L["Your own goal, more than half done"], reward = 0.3 + 0.4 * share, relevance = 0.6, minutes = 30,
                verified = true, command = "/ag feats" }
        end
        for i, f in ipairs(list) do offer(f, f.name, "feat:" .. i .. ":" .. f.name) end
        for i, c in ipairs(camps) do
            if not (c.done or c.failed) then
                for j, o in ipairs(c.objs) do offer(o, c.name, "campaign:" .. i .. ":" .. j) end
            end
        end
        return out
    end)
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("feat", {
        search = function(query, limit)
            local out = {}
            local list, camps = Peek()
            local read = FT.Reader()
            for _, f in ipairs(list) do
                if #out < (limit or 10) and f.name:lower():find(query, 1, true) then
                    out[#out + 1] = { id = f.name, title = f.name, detail = FT.ProgressText(f, read), command = "/ag feats" }
                end
            end
            for _, c in ipairs(camps) do
                if #out < (limit or 10) and c.name:lower():find(query, 1, true) then
                    out[#out + 1] = { id = c.name, title = c.name, detail = L["Campaign"], command = "/ag feats campaign" }
                end
            end
            return out
        end,
    })
end

function FT.HomeItems()
    local list, camps = Peek()
    if #list == 0 and #camps == 0 then return {} end
    local read = FT.Reader()
    local out = {}
    for _, c in ipairs(camps) do
        if #out >= 4 then break end
        if not (c.done or c.failed) then
            local done = 0
            for _, o in ipairs(c.objs) do if o.done then done = done + 1 end end
            out[#out + 1] = { text = ("%s %d/%d"):format(c.name, done, #c.objs),
                tip = function()
                    local lines = {}
                    for _, o in ipairs(c.objs) do lines[#lines + 1] = (o.done and "[x] " or "[ ] ") .. FT.ProgressText(o, read) end
                    return c.name, lines
                end, click = function() FT.Command("campaign") end }
        end
    end
    for _, f in ipairs(list) do
        if #out >= 6 then break end
        if not (f.done or f.failed) then
            out[#out + 1] = { text = f.name, tip = function() return f.name, { FT.ProgressText(f, read) } end, click = function() FT.Command("") end }
        end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "feats", order = 79, head = L["Your feats"], items = function() return FT.HomeItems() end })
end
