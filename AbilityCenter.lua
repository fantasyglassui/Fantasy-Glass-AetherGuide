-- AetherGuide/AbilityCenter.lua
-- 7.0 phase 04, abilities and talents:
--
--   * Ability knowledge center (7034): /ag character abilities, the
--     abilities you know (from your spellbook), each with its rank and what
--     the add-on's data says about it: the class tips (/ag classtips), the
--     talent builds' reasons, the Hardcore escapes guide and the class
--     guide's steps. /ag character abilities <name> shows one, with the
--     game's own description and the ranks your trainer still has (learned
--     from your class trainer's list, like the training prices).
--   * Talent build comparison (7035): /ag character talents, the reference
--     builds of your class guide side by side: role, points by tree, how far
--     your points already match, talents the game lacks, and the strengths
--     and cautions the class tips give each build. /ag character talents
--     <build> <build> lists what one takes that the other doesn't.
-- Knowledge providers "ability" and "talent" (universal search), and the
-- "training" opportunity source (training waiting, talent points to spend).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AC = {}
E.AbilityCenter = AC

AC.PER_LEVEL = 16      -- trainer spell names kept per level
AC.KEEP_FOR = 10       -- seconds the spellbook read is kept
AC.USES = 6            -- documented uses shown for one ability

local function P(v) return E.Plain(v) end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function ClassFile() local c = UnitClass and select(2, UnitClass("player")); return P(c) end
local function CH() return E.CharacterHub end
local function Lower(s) return tostring(s or ""):lower() end

---------------------------------------------------------------------------
-- Your spellbook
---------------------------------------------------------------------------
local function RankOf(text)
    if type(text) ~= "string" then return nil end
    return tonumber(text:match("(%d+)"))
end

-- { { name, rank, id, tab } }, one per name (its highest rank), by name.
local known
function AC:Known()
    local now = P(GetTime and GetTime()) or 0
    if known and now - known.at < AC.KEEP_FOR then return known.list end
    local byName, list = {}, {}
    if GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName then
        local book = BOOKTYPE_SPELL or "spell"
        for tab = 1, tonumber(P(GetNumSpellTabs())) or 0 do
            local tabName, _, offset, count = GetSpellTabInfo(tab)
            tabName, offset, count = P(tabName), tonumber(P(offset)) or 0, tonumber(P(count)) or 0
            for i = offset + 1, offset + count do
                local ok, name, sub = pcall(GetSpellBookItemName, i, book)
                name = ok and P(name) or nil
                if type(name) == "string" and name ~= "" then
                    local rank = RankOf(P(sub)) or 0
                    local id
                    if GetSpellBookItemInfo then
                        local ok2, _, sid = pcall(GetSpellBookItemInfo, i, book)
                        id = ok2 and tonumber(P(sid)) or nil
                    end
                    local cur = byName[name]
                    if not cur then
                        cur = { name = name, rank = rank, id = id, tab = tabName }
                        byName[name] = cur
                        list[#list + 1] = cur
                    elseif rank > cur.rank then
                        cur.rank, cur.id = rank, id or cur.id
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    known = { at = now, list = list, byName = byName }
    return list
end

function AC:Find(name)
    local low = Lower(name)
    for _, a in ipairs(self:Known()) do if Lower(a.name) == low then return a end end
    for _, a in ipairs(self:Known()) do if Lower(a.name):find(low, 1, true) then return a end end
end

E:OnGameEvent("LEARNED_SPELL_IN_TAB", "AbilityCenter", function() known = nil end)
E:OnGameEvent("SPELLS_CHANGED", "AbilityCenter", function() known = nil end)

---------------------------------------------------------------------------
-- Trainer spell names (learned from your class trainer's list)
---------------------------------------------------------------------------
local function TrainerBook(class)
    local G = E.Guidance
    local all = G and G.Learned and G:Learned("trainingSpells") or {}
    class = class or ClassFile()
    if not class then return {} end
    all[class] = type(all[class]) == "table" and all[class] or {}
    return all[class]
end
AC.TrainerBook = TrainerBook

-- rows = { { name, sub, level } }: names by level, each once, capped. Pure on book.
function AC.RecordTrainer(book, rows)
    local byLevel = {}
    for _, r in ipairs(rows) do
        if r.level and r.level > 0 and type(r.name) == "string" and r.name ~= "" then
            local label = r.sub and r.sub ~= "" and (r.name .. " (" .. r.sub .. ")") or r.name
            byLevel[r.level] = byLevel[r.level] or {}
            local list, seen = byLevel[r.level], false
            for _, x in ipairs(list) do if x == label then seen = true end end
            if not seen and #list < AC.PER_LEVEL then list[#list + 1] = label end
        end
    end
    local n = 0
    for level, list in pairs(byLevel) do table.sort(list); book[level] = list; n = n + 1 end
    return n
end

function AC:ReadTrainer()
    if not (GetNumTrainerServices and GetTrainerServiceInfo and GetTrainerServiceLevelReq) then return 0 end
    if IsTradeskillTrainer and IsTradeskillTrainer() then return 0 end
    local rows = {}
    for i = 1, tonumber(P(GetNumTrainerServices())) or 0 do
        local name, sub, category = GetTrainerServiceInfo(i)
        category = P(category)
        if category == "available" or category == "unavailable" then
            rows[#rows + 1] = { name = P(name), sub = P(sub), level = tonumber(P(GetTrainerServiceLevelReq(i))) }
        end
    end
    return AC.RecordTrainer(TrainerBook(), rows)
end

E:OnGameEvent("TRAINER_SHOW", "AbilityCenter", function() AC:ReadTrainer() end)
E:OnGameEvent("TRAINER_UPDATE", "AbilityCenter", function() AC:ReadTrainer() end)

-- Spell names your trainer lists for a level.
function AC:TrainerNames(level)
    local list = TrainerBook()[tonumber(level)]
    return type(list) == "table" and list or {}
end

-- Later ranks of an ability on your trainer's list: { { level, label } }. Pure on book.
function AC.LaterRanks(book, name, level)
    local out = {}
    local low = Lower(name)
    for lvl, list in pairs(book or {}) do
        if lvl > (level or 0) then
            for _, label in ipairs(list) do
                local base = Lower(label):gsub("%s*%(.-%)$", "")
                if base == low then out[#out + 1] = { level = lvl, label = label } end
            end
        end
    end
    table.sort(out, function(a, b) return a.level < b.level end)
    return out
end

---------------------------------------------------------------------------
-- What the add-on's data says about an ability
---------------------------------------------------------------------------
-- docs = { advice = guide.advice, builds = talentBuilds, escapes = { { name,
-- level } }, notes = { text } }. Returns { { kind, text } }. Pure.
function AC.Uses(name, docs, max)
    local out, seen = {}, {}
    local low = Lower(name)
    if low == "" then return out end
    max = max or AC.USES
    local function Add(kind, text)
        if #out >= max or type(text) ~= "string" or seen[text] then return end
        seen[text] = true
        out[#out + 1] = { kind = kind, text = text }
    end
    docs = docs or {}
    for _, e in ipairs(docs.escapes or {}) do
        if Lower(e.name) == low then
            Add("escape", e.level and (L["An escape in the Hardcore escapes guide, from level %d."]):format(e.level)
                or L["An escape in the Hardcore escapes guide."])
        end
    end
    local CA = E.ClassAdvice
    if type(docs.advice) == "table" then
        for key, list in pairs(docs.advice) do
            for _, a in ipairs(type(list) == "table" and list or {}) do
                local text = type(a) == "table" and a.text or a
                if type(text) == "string" and Lower(text):find(low, 1, true) then
                    Add("tip", CA and CA.Format and CA.Format({ kind = type(a) == "table" and a.kind or "play", text = text }, true) or text)
                end
            end
        end
    end
    for _, b in ipairs(docs.builds or {}) do
        for key, why in pairs(type(b.why) == "table" and b.why or {}) do
            if type(why) == "string" and (Lower(why):find(low, 1, true) or Lower(key):find(low, 1, true)) then
                Add("talent", ("%s, %s: %s"):format(tostring(b.name or b.id), tostring(key), E:PackText(why)))
            end
        end
    end
    for _, text in ipairs(docs.notes or {}) do
        if Lower(text):find(low, 1, true) then Add("guide", text) end
    end
    return out
end

function AC:Docs()
    local docs = { escapes = {}, notes = {} }
    local TO = E.TalentOrder
    local g = TO and TO.ClassGuide and TO:ClassGuide()
    if g then
        docs.advice, docs.builds = g.advice, g.talentBuilds
        local n = 0
        for _, s in ipairs(g.steps or {}) do
            if type(s.note) == "string" and s.note ~= "" then
                docs.notes[#docs.notes + 1] = E:PackText(s.note)
                n = n + 1
                if n >= 400 then break end
            end
        end
    end
    local EH = E.EscapeHints
    local list = EH and EH.List and EH:List()
    for _, e in ipairs(type(list) == "table" and list or {}) do
        local id = type(e) == "table" and tonumber(e.spellId)
        local name = id and GetSpellInfo and P(GetSpellInfo(id))
        if type(name) ~= "string" and type(e) == "table" and type(e.name) == "string" then name = e.name end
        if type(name) == "string" then docs.escapes[#docs.escapes + 1] = { name = name, level = tonumber(e.level) } end
    end
    return docs
end

function AC:Description(a)
    if not (a and a.id) then return nil end
    local text
    if C_Spell and C_Spell.GetSpellDescription then text = P(C_Spell.GetSpellDescription(a.id)) end
    if not text and GetSpellDescription then text = P(GetSpellDescription(a.id)) end
    if type(text) ~= "string" or text == "" then return nil end
    return (text:gsub("\r?\n.*$", ""))
end

local KIND = { escape = L["Escape"], tip = L["Class tip"], talent = L["Talent build"], guide = L["Class guide"] }

function AC:AbilityLines(name)
    local a = self:Find(name)
    local out = {}
    local title = a and a.name or name
    out[#out + 1] = CH().Head(title) .. (a and a.rank > 0 and (" " .. (L["rank %d"]):format(a.rank)) or "")
    if not a then out[#out + 1] = "  " .. L["You don't know this ability yet."] end
    local desc = self:Description(a)
    if desc then out[#out + 1] = "  " .. desc end
    local uses = AC.Uses(title, self:Docs())
    if #uses == 0 then out[#out + 1] = "  " .. L["The add-on's class data says nothing more about it."] end
    for _, u in ipairs(uses) do out[#out + 1] = ("  %s: %s"):format(KIND[u.kind] or u.kind, u.text) end
    for _, r in ipairs(AC.LaterRanks(TrainerBook(), title, Level())) do
        out[#out + 1] = "  " .. (L["Your trainer teaches %s at level %d."]):format(r.label, r.level)
    end
    return out
end

function AC:ListLines()
    local out = {}
    local list = self:Known()
    local docs = self:Docs()
    local byTab, tabs = {}, {}
    for _, a in ipairs(list) do
        local t = a.tab or "?"
        if not byTab[t] then byTab[t] = {}; tabs[#tabs + 1] = t end
        table.insert(byTab[t], a)
    end
    out[#out + 1] = (L["%d abilities known. A number in brackets: what the add-on's class data says about it (/ag character abilities <name>)."]):format(#list)
    for _, t in ipairs(tabs) do
        out[#out + 1] = CH().Head(t)
        local parts = {}
        for _, a in ipairs(byTab[t]) do
            local n = #AC.Uses(a.name, docs, 9)
            parts[#parts + 1] = a.name .. (a.rank > 0 and (" " .. a.rank) or "") .. (n > 0 and (" [" .. n .. "]") or "")
            if #parts == 4 then out[#out + 1] = "  " .. table.concat(parts, ", "); parts = {} end
        end
        if #parts > 0 then out[#out + 1] = "  " .. table.concat(parts, ", ") end
    end
    local level, upcoming = Level(), {}
    for lvl, names in pairs(TrainerBook()) do
        if lvl > level and lvl <= level + 6 then upcoming[#upcoming + 1] = { lvl, names } end
    end
    table.sort(upcoming, function(a, b) return a[1] < b[1] end)
    if #upcoming > 0 then
        out[#out + 1] = CH().Head(L["Coming from your trainer"])
        for _, u in ipairs(upcoming) do
            out[#out + 1] = ("  %s: %s"):format((L["level %d"]):format(u[1]), table.concat(u[2], ", "))
        end
    elseif level < 60 then
        out[#out + 1] = L["Open your class trainer once to see what comes next."]
    end
    return out
end

---------------------------------------------------------------------------
-- 7035 Talent build comparison
---------------------------------------------------------------------------
-- One build against the game's talents (map from TalentOrder:Locate) and
-- the class advice. Pure.
function AC.CompareBuild(b, map, advice)
    local r = { id = b.id, name = b.name or b.id, desc = b.desc, role = b.role, points = 0, trees = {}, treeOrder = {},
        followed = 0, missing = 0, reasons = 0, strengths = {}, cautions = {} }
    local want, missSeen = {}, {}
    for _, key in ipairs(b.picks or {}) do
        r.points = r.points + 1
        local tree = tostring(key):match("^(.-):") or "?"
        if not r.trees[tree] then r.trees[tree] = 0; r.treeOrder[#r.treeOrder + 1] = tree end
        r.trees[tree] = r.trees[tree] + 1
        local t = map and map[key]
        if t then
            local w = (want[key] or 0) + 1
            want[key] = w
            if (t.rank or 0) >= w then r.followed = r.followed + 1 end
        elseif map and not missSeen[key] then
            missSeen[key] = true
            r.missing = r.missing + 1
        end
    end
    table.sort(r.treeOrder, function(x, y) return r.trees[x] > r.trees[y] end)
    for _ in pairs(type(b.why) == "table" and b.why or {}) do r.reasons = r.reasons + 1 end
    for _, a in ipairs(type(advice) == "table" and type(advice[b.id]) == "table" and advice[b.id] or {}) do
        local text = type(a) == "table" and a.text or a
        local kind = type(a) == "table" and a.kind or "play"
        if type(text) == "string" then
            if kind == "skip" or kind == "group" then r.cautions[#r.cautions + 1] = text else r.strengths[#r.strengths + 1] = text end
        end
    end
    return r
end

-- Talents one build takes and the other doesn't (by points): { a = { {key, n} }, b = {...} }. Pure.
function AC.Differences(a, b)
    local function Count(build)
        local c = {}
        for _, key in ipairs(build.picks or {}) do c[key] = (c[key] or 0) + 1 end
        return c
    end
    local ca, cb = Count(a), Count(b)
    local out = { a = {}, b = {} }
    for key, n in pairs(ca) do if n > (cb[key] or 0) then out.a[#out.a + 1] = { key = key, n = n - (cb[key] or 0) } end end
    for key, n in pairs(cb) do if n > (ca[key] or 0) then out.b[#out.b + 1] = { key = key, n = n - (ca[key] or 0) } end end
    local function S(x, y) if x.n ~= y.n then return x.n > y.n end return x.key < y.key end
    table.sort(out.a, S); table.sort(out.b, S)
    return out
end

local function FindBuild(builds, want)
    local w = Lower(want)
    for _, b in ipairs(builds) do if Lower(b.id) == w or Lower(b.name) == w then return b end end
    for _, b in ipairs(builds) do if Lower(b.name):find(w, 1, true) then return b end end
end

function AC:TalentLines(arg)
    local TO = E.TalentOrder
    local builds, g = TO and TO:Builds()
    if not builds then return { L["The talent builds for your class come with the Dungeons and classes pack."] } end
    local map = TO:Locate(TO:Spec(true))
    local advice = g and g.advice
    local spec = TO:Spec(true)
    local out = {}
    local a1, a2 = tostring(arg or ""):match("^%s*(%S+)%s+(%S+)")
    if a1 then
        local A, B = FindBuild(builds, a1), FindBuild(builds, a2)
        if not (A and B) then return { (L["Builds: %s."]):format(TO.BuildList(builds, spec)) } end
        local d = AC.Differences(A, B)
        local function Part(list, build)
            out[#out + 1] = CH().Head((L["Only in %s"]):format(build.name or build.id))
            if #list == 0 then out[#out + 1] = "  " .. L["Nothing: the other build takes all of these."] end
            for i = 1, math.min(10, #list) do
                local why = type(build.why) == "table" and build.why[list[i].key]
                out[#out + 1] = ("  %s x%d%s"):format(list[i].key, list[i].n, why and (" - " .. E:PackText(why)) or "")
            end
        end
        Part(d.a, A); Part(d.b, B)
        return out
    end
    out[#out + 1] = L["The reference builds of your class guide, side by side:"]
    for _, b in ipairs(builds) do
        local r = AC.CompareBuild(b, map, advice)
        local head = r.name .. (spec and spec.id == b.id and (" " .. L["[yours]"]) or "")
        local role = TO.RoleText and TO.RoleText(b)
        out[#out + 1] = CH().Head(head) .. (role and (" - " .. role) or "")
        if r.desc then out[#out + 1] = "  " .. E:PackText(r.desc) end
        local trees = {}
        for _, t in ipairs(r.treeOrder) do trees[#trees + 1] = ("%s %d"):format(t, r.trees[t]) end
        out[#out + 1] = "  " .. (L["%d points: %s"]):format(r.points, table.concat(trees, ", "))
        out[#out + 1] = "  " .. (L["Your points match %d of them; %d talents have a reason given."]):format(r.followed, r.reasons)
        if r.missing > 0 then out[#out + 1] = "  " .. (L["%d of its talents aren't in the game here and are skipped."]):format(r.missing) end
        for i = 1, math.min(2, #r.strengths) do out[#out + 1] = "  " .. L["Strength:"] .. " " .. E:PackText(r.strengths[i]) end
        for i = 1, math.min(2, #r.cautions) do out[#out + 1] = "  " .. L["Watch out:"] .. " " .. E:PackText(r.cautions[i]) end
    end
    if #builds > 1 then
        out[#out + 1] = (L["/ag character talents %s %s lists what one takes and the other doesn't. /ag spec <name> picks one."]):format(builds[1].id, builds[2].id)
    end
    return out
end

---------------------------------------------------------------------------
-- /ag character abilities, talents
---------------------------------------------------------------------------
local function OnHub()
    local C = CH()
    if not C then return end
    C:Add("abilities", function(arg)
        local TO = E.TalentOrder
        if TO and TO.Builds then TO:Builds() end -- the class guide (tips, reasons) loads with its pack
        if arg ~= "" then return C.Show("Abilities", L["Ability"], AC:AbilityLines(arg)) end
        C.Show("Abilities", L["Your abilities"], AC:ListLines())
    end, L["the abilities you know and what the add-on's class data says about each (/ag character abilities [name])"], L["Abilities"])
    C:Add("talents", function(arg)
        C.Show("TalentCompare", L["Talent builds compared"], AC:TalentLines(arg))
    end, L["your class's reference talent builds side by side (/ag character talents [build] [build])"], L["Talent builds"])
end
OnHub()

---------------------------------------------------------------------------
-- Knowledge: abilities and talents
---------------------------------------------------------------------------
E:RegisterKnowledgeProvider("ability", {
    search = function(query, limit)
        local out, seen = {}, {}
        for _, a in ipairs(AC:Known()) do
            if #out >= (limit or 20) then break end
            if Lower(a.name):find(query, 1, true) then
                seen[Lower(a.name)] = true
                out[#out + 1] = { kind = "ability", id = a.name, title = a.name,
                    detail = a.rank > 0 and (L["rank %d"]):format(a.rank) or nil, command = "/ag character abilities " .. a.name }
            end
        end
        for lvl, list in pairs(TrainerBook()) do
            for _, label in ipairs(list) do
                local base = label:gsub("%s*%(.-%)$", "")
                if #out < (limit or 20) and not seen[Lower(base)] and Lower(base):find(query, 1, true) then
                    seen[Lower(base)] = true
                    out[#out + 1] = { kind = "ability", id = base, title = base,
                        detail = (L["from your trainer at level %d"]):format(lvl), command = "/ag character abilities " .. base }
                end
            end
        end
        return out
    end,
    inspect = function(id) return AC:AbilityLines(id) end,
})

-- Talents: the game's talents, and every build's picks.
function AC:TalentIndex()
    local TO = E.TalentOrder
    local out = {}
    if not TO then return out end
    local builds = TO:Builds(true) or {}
    local map = TO:Locate(TO:Spec(true))
    for key, t in pairs(map) do out[key] = { key = key, name = t.name, tree = t.tree, rank = t.rank, maxRank = t.maxRank, builds = {} } end
    for _, b in ipairs(builds) do
        local n = {}
        for i, key in ipairs(b.picks or {}) do
            if not out[key] then
                out[key] = { key = key, name = tostring(key):match(":%s*(.+)$") or key, tree = tostring(key):match("^(.-):"), builds = {} }
            end
            n[key] = n[key] or { build = b, points = 0, first = i }
            n[key].points = n[key].points + 1
        end
        for key, x in pairs(n) do table.insert(out[key].builds, x) end
    end
    return out
end

function AC:TalentInspect(key)
    local t = self:TalentIndex()[key]
    if not t then return { L["No such talent in your class's data."] } end
    local out = { CH().Head(("%s (%s)"):format(t.name, tostring(t.tree or "?"))) }
    if t.maxRank then out[#out + 1] = "  " .. (L["You have %d of %d ranks."]):format(t.rank or 0, t.maxRank)
    else out[#out + 1] = "  " .. L["Not in the game's talent window here: builds skip it."] end
    for _, x in ipairs(t.builds) do
        local why = type(x.build.why) == "table" and x.build.why[key]
        out[#out + 1] = "  " .. (L["%s: %d points, first at pick %d"]):format(tostring(x.build.name or x.build.id), x.points, x.first)
            .. (why and (" - " .. E:PackText(why)) or "")
    end
    if #t.builds == 0 then out[#out + 1] = "  " .. L["No reference build takes it."] end
    return out
end

E:RegisterKnowledgeProvider("talent", {
    search = function(query, limit)
        local out = {}
        for key, t in pairs(AC:TalentIndex()) do
            if #out >= (limit or 20) then break end
            if Lower(t.name):find(query, 1, true) then
                out[#out + 1] = { kind = "talent", id = key, title = t.name,
                    detail = (L["%s tree, in %d builds"]):format(tostring(t.tree or "?"), #t.builds), command = "/ag character talents" }
            end
        end
        return out
    end,
    inspect = function(id) return AC:TalentInspect(id) end,
})

---------------------------------------------------------------------------
-- Opportunities: training and talent points
---------------------------------------------------------------------------
-- facts = { level, money, trainAt, trainCost, unspent, nextTalent }. Pure.
function AC.TrainingOpportunities(f)
    local out = {}
    if f.trainAt and f.trainAt <= f.level then
        local afford = not f.trainCost or (f.money or 0) >= f.trainCost
        out[#out + 1] = { id = "training:" .. f.trainAt, kind = "training", title = L["Train your new spells"],
            why = f.trainCost and (L["About %s at your class trainer (prices from your last visit)."]):format(f.moneyText or tostring(f.trainCost)) or nil,
            minutes = 10, difficulty = 1, reward = afford and 0.7 or 0.3, relevance = 0.8, verified = true, command = "/ag training" }
    end
    if (f.unspent or 0) > 0 then
        out[#out + 1] = { id = "talents:" .. f.level, kind = "talent", title = (L["Spend %d talent points"]):format(f.unspent),
            why = f.nextTalent and (L["Your build's next talent: %s."]):format(f.nextTalent) or nil,
            minutes = 2, difficulty = 1, reward = 0.6, relevance = 0.8, verified = true, command = "/ag spec" }
    end
    return out
end

-- 8.0: its own id; it used to share "training" with the Adventure Director's
-- trainer idea, and whichever loaded last hid the other (and the talents).
E:RegisterOpportunitySource("abilities", function(ctx)
    local level = tonumber(ctx and ctx.level) or Level()
    local f = { level = level, money = tonumber(P(GetMoney and GetMoney())) or 0 }
    local TC = E.TrainingCost
    if TC and TC.Next then
        local at, cost = TC:Next(level - 1)
        f.trainAt, f.trainCost = at, cost
        if cost and E.Guidance and E.Guidance.Money then f.moneyText = E.Guidance.Money(cost) end
    end
    local T = E.Talents
    f.unspent = T and T.Unspent and T:Unspent() or 0
    local TO = E.TalentOrder
    local u = TO and TO.Upcoming and TO:Upcoming(1, true)[1]
    if u then f.nextTalent = u.name end
    return AC.TrainingOpportunities(f)
end)
