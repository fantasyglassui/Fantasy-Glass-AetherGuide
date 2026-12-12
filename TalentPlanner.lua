-- AetherGuide/TalentPlanner.lua
-- 8.1 phase 18, Aether Class Academy (ClassAcademy.lua), the talent part:
--
--   * Talent progression simulator (8174): /ag academy sim [build|plan]
--     [level], what a build (from your class guide) or your own plan gives
--     you by a level: points in each tree, the talents and their ranks, and
--     the level each new point lands. It starts from the talents you have
--     when they fit the build, or from a fresh reset when they don't. It
--     only reads the game's talent window: nothing is learned or spent.
--   * Talent prerequisite validator (8175): /ag academy check [build|plan],
--     what in a build can't be followed in this game: talents it doesn't
--     have, more ranks than a talent has, a row taken before the tree has
--     the points it needs, a talent taken before the one its arrow comes
--     from is full, more than 51 points, an unfinished plan, and points you
--     already spent elsewhere. The guide checks (/ag studio quality) run it
--     on your class guide's builds too.
--   * Your own plan: /ag academy plan [from <build> | add <talent> [ranks]
--     | undo | clear], kept for this character (at most 51 points).
--   * Specialization transition guide (8176): /ag academy switch <build>,
--     what changing to another build means: the role it plays, the talents
--     you'd reset, its first picks, the new abilities for your bars (its
--     rotation card at your level) and its class tips, as a checklist.
--
-- The talent rules used here: one point a level from 10 up to the game's
-- own level cap (GetMaxPlayerLevel), a row needs 5 more points in its
-- tree, an arrow needs its source talent at full rank. Talent names, ranks, rows and arrows come from
-- the game (GetTalentInfo, GetTalentPrereqs). Add-ons can't spend talent
-- points, and this file never tries to.
--
-- Saved: AetherGuideCharDB.talentPlan = { from = build id, picks = { "<Tree>:
-- <Talent>", ... } }, at most MAX_PLAN picks.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local CA = E.ClassAcademy
if not CA then return end

local TP = {}
E.TalentPlanner = TP

TP.MAX_POINTS = 51   -- used only when the game doesn't say its level cap
-- Points by the level cap of this game.
function TP.MaxPoints()
    local cap = GetMaxPlayerLevel and tonumber(E.Plain(GetMaxPlayerLevel()))
    if cap and cap >= 10 then return cap - (TP.FIRST_LEVEL or 10) + 1 end
    return TP.MAX_POINTS
end
TP.FIRST_LEVEL = 10  -- the first point
TP.PER_ROW = 5       -- points in a tree for each row
TP.MAX_PLAN = 51     -- picks in your own plan
TP.SHOW_STEPS = 24   -- new points listed in a preview
TP.SHOW_FINDINGS = 10

local function P(v) return E.Plain(v) end
local function Lower(s) return tostring(s or ""):lower() end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- Points to spend at a level, and the level a point (1st, 2nd...) comes at. Pure.
function TP.PointsAt(level)
    return math.max(0, math.min(TP.MaxPoints(), (tonumber(level) or 1) - TP.FIRST_LEVEL + 1))
end
function TP.LevelOf(point) return TP.FIRST_LEVEL - 1 + point end

---------------------------------------------------------------------------
-- The game's talent trees (read only)
---------------------------------------------------------------------------
local function TabName(tab)
    local a, b = GetTalentTabInfo(tab)
    a, b = P(a), P(b)
    if type(a) == "number" and type(b) == "string" then return b end
    return type(a) == "string" and a or nil
end

-- { tabs = { { name, talents = { t } } }, byKey = { ["Tree: Name"] = t } }, t =
-- { key, name, tree, tab, index, tier, column, rank, maxRank, prereqs = { keys } }.
-- 9.0 (9048): WoW: Forever's talent window is on the newer talent system
-- (C_Traits nodes), where GetTalentInfo gives nothing. The same tree from
-- its nodes: which tree a node is in comes from the class guide's builds
-- ("<Tree>: <Talent>"; a node no build names is left out, as it can't be
-- placed), its row from the order of the rows in that tree (top first) and
-- its arrows from the node's edges. talents = TalentOrder.TraitTalents().
-- Pure on its inputs.
function TP.ReadTraitTree(talents, builds)
    local tree = { tabs = {}, byKey = {}, traits = true }
    local treeOf = {}
    for _, b in ipairs(builds or {}) do
        for _, key in ipairs(b.picks or {}) do
            local tname, name = tostring(key):match("^(.-): (.+)$")
            if tname and not treeOf[name] then treeOf[name] = tname end
        end
    end
    local tabAt, byNode, rows = {}, {}, {}
    for _, t in ipairs(talents or {}) do
        local tname = treeOf[t.name]
        if tname and t.nodeID and not byNode[t.nodeID] then
            local tab = tabAt[tname]
            if not tab then
                tab = { name = tname, talents = {} }
                tree.tabs[#tree.tabs + 1] = tab
                tabAt[tname] = tab
                tab.index = #tree.tabs
                rows[tname] = {}
            end
            local x = { key = tname .. ": " .. t.name, name = t.name, tree = tname, tab = tab.index, index = t.nodeID,
                nodeID = t.nodeID, y = tonumber(t.y) or 0, column = tonumber(t.x) or 0, rank = tonumber(t.rank) or 0,
                maxRank = tonumber(t.maxRank) or 1, prereqs = {}, edges = t.edges }
            tab.talents[#tab.talents + 1] = x
            tree.byKey[x.key] = x
            byNode[t.nodeID] = x
            rows[tname][x.y] = true
        end
    end
    for tname, ys in pairs(rows) do
        local list = {}
        for y in pairs(ys) do list[#list + 1] = y end
        table.sort(list)
        local tierOf = {}
        for i, y in ipairs(list) do tierOf[y] = i end
        for _, x in ipairs(tabAt[tname].talents) do x.tier = tierOf[x.y] end
    end
    for _, x in pairs(byNode) do
        for _, target in ipairs(x.edges or {}) do
            local to = byNode[target]
            if to then to.prereqs[#to.prereqs + 1] = x.key end
        end
        x.edges = nil
    end
    for _, tab in ipairs(tree.tabs) do
        table.sort(tab.talents, function(a, b)
            if a.tier ~= b.tier then return a.tier < b.tier end
            return a.column < b.column
        end)
    end
    return tree
end

function TP.ReadTree()
    local tree = { tabs = {}, byKey = {} }
    local classic = GetNumTalentTabs and GetTalentTabInfo and GetNumTalents and GetTalentInfo
        and (tonumber(P(GetNumTalentTabs())) or 0) > 0
    if not classic then
        local TO = E.TalentOrder
        if TO and TO.TraitTalents then
            local builds = TO.Builds and TO:Builds(true) or {}
            return TP.ReadTraitTree(TO.TraitTalents(), builds)
        end
        return tree
    end
    for tab = 1, tonumber(P(GetNumTalentTabs())) or 0 do
        local tname = TabName(tab)
        if tname then
            local t = { name = tname, talents = {} }
            tree.tabs[#tree.tabs + 1] = t
            local at = {}
            for i = 1, tonumber(P(GetNumTalents(tab))) or 0 do
                local name, _, tier, column, rank, maxRank = GetTalentInfo(tab, i)
                name = P(name)
                if type(name) == "string" and name ~= "" then
                    local x = { key = tname .. ": " .. name, name = name, tree = tname, tab = tab, index = i,
                        tier = tonumber(P(tier)) or 1, column = tonumber(P(column)) or 1,
                        rank = tonumber(P(rank)) or 0, maxRank = tonumber(P(maxRank)) or 1, prereqs = {} }
                    t.talents[#t.talents + 1] = x
                    tree.byKey[x.key] = x
                    at[x.tier .. ":" .. x.column] = x
                    if GetTalentPrereqs then
                        local r = { pcall(GetTalentPrereqs, tab, i) }
                        if r[1] then
                            for j = 2, #r, 3 do
                                local pt, pc = tonumber(P(r[j])), tonumber(P(r[j + 1]))
                                if pt and pc then x.prereqAt = x.prereqAt or {}; x.prereqAt[#x.prereqAt + 1] = pt .. ":" .. pc end
                            end
                        end
                    end
                end
            end
            for _, x in ipairs(t.talents) do
                for _, pos in ipairs(x.prereqAt or {}) do
                    if at[pos] then x.prereqs[#x.prereqs + 1] = at[pos].key end
                end
                x.prereqAt = nil
            end
        end
    end
    return tree
end

-- The ranks you have now: { [key] = rank }, and the total.
function TP.Ranks(tree)
    local out, n = {}, 0
    for key, t in pairs(tree.byKey) do
        if t.rank > 0 then out[key] = t.rank; n = n + t.rank end
    end
    return out, n
end

---------------------------------------------------------------------------
-- Simulation (8174). Pure.
---------------------------------------------------------------------------
-- Follow picks in order. opts = { start = { [key] = rank } (default none),
-- budget = new points to spend (default no limit) }. A pick you already have
-- (by the start ranks) is passed over; a pick that breaks a rule is left out
-- and noted. Returns { ranks, spent = { [tree] = n }, steps = { { pick, key,
-- name, tree, rank, maxRank, point } }, issues = { { pick, key, kind, need } },
-- used, total, left = picks not reached for want of points }.
function TP.Simulate(tree, picks, opts)
    opts = opts or {}
    local ranks, spent, total = {}, {}, 0
    for key, r in pairs(opts.start or {}) do
        ranks[key] = r
        local t = tree.byKey[key]
        if t then spent[t.tree] = (spent[t.tree] or 0) + r end
        total = total + r
    end
    local budget = tonumber(opts.budget) or math.huge
    local res = { ranks = ranks, spent = spent, steps = {}, issues = {}, used = 0, left = 0 }
    local want = {}
    for i, key in ipairs(picks or {}) do
        want[key] = (want[key] or 0) + 1
        local t = tree.byKey[key]
        local have = (opts.start or {})[key] or 0
        if not t then
            res.issues[#res.issues + 1] = { pick = i, key = key, kind = "missing" }
        elseif want[key] <= have then
            -- Already yours.
        elseif want[key] > t.maxRank then
            res.issues[#res.issues + 1] = { pick = i, key = key, kind = "rank", need = t.maxRank }
        elseif (spent[t.tree] or 0) < (t.tier - 1) * TP.PER_ROW then
            res.issues[#res.issues + 1] = { pick = i, key = key, kind = "row", need = (t.tier - 1) * TP.PER_ROW, have = spent[t.tree] or 0 }
        else
            local missing
            for _, pk in ipairs(t.prereqs or {}) do
                local p = tree.byKey[pk]
                if p and (ranks[pk] or 0) < p.maxRank then missing = pk; break end
            end
            if missing then
                res.issues[#res.issues + 1] = { pick = i, key = key, kind = "arrow", need = missing }
            elseif res.used >= budget then
                res.left = res.left + 1
            else
                ranks[key] = (ranks[key] or 0) + 1
                spent[t.tree] = (spent[t.tree] or 0) + 1
                res.used = res.used + 1
                total = total + 1
                res.steps[#res.steps + 1] = { pick = i, key = key, name = t.name, tree = t.tree, rank = ranks[key], maxRank = t.maxRank, point = total }
            end
        end
    end
    res.total = total
    return res
end

-- Do your points fit a plan? Every rank you have is one the plan takes. Pure.
-- Returns true, or false and the off-plan points { { key, n } }.
function TP.Fits(current, picks)
    local want = {}
    for _, key in ipairs(picks or {}) do want[key] = (want[key] or 0) + 1 end
    local off = {}
    for key, r in pairs(current or {}) do
        if r > (want[key] or 0) then off[#off + 1] = { key = key, n = r - (want[key] or 0) } end
    end
    table.sort(off, function(a, b) return a.key < b.key end)
    return #off == 0, off
end

---------------------------------------------------------------------------
-- Validation (8175). Pure.
---------------------------------------------------------------------------
-- Findings for a list of picks: { severity 1 note | 2 warning | 3 error, kind, text, pick }.
-- opts = { current = your ranks (optional), level = your level (optional) }.
function TP.Validate(tree, picks, opts)
    opts = opts or {}
    local out = {}
    local function Add(sev, kind, text, pick) out[#out + 1] = { severity = sev, kind = kind, text = text, pick = pick } end
    if not next(tree.byKey) then
        Add(1, "notree", L["The game hasn't given the talent trees yet; try again in a moment."])
        return out
    end
    local sim = TP.Simulate(tree, picks)
    local missingSeen = {}
    for _, x in ipairs(sim.issues) do
        local name = tostring(x.key)
        if x.kind == "missing" then
            if not missingSeen[x.key] then
                missingSeen[x.key] = true
                Add(2, "missing", (L["%s isn't in this game's talent window: it's skipped."]):format(name), x.pick)
            end
        elseif x.kind == "rank" then
            Add(3, "rank", (L["Point %d: %s has only %d ranks."]):format(x.pick, name, x.need), x.pick)
        elseif x.kind == "row" then
            Add(3, "row", (L["Point %d: %s needs %d points in its tree first, and there are %d by then."]):format(x.pick, name, x.need, x.have), x.pick)
        elseif x.kind == "arrow" then
            Add(3, "arrow", (L["Point %d: %s needs %s at full rank first."]):format(x.pick, name, tostring(x.need)), x.pick)
        end
    end
    local n = #(picks or {})
    if n > TP.MaxPoints() then
        Add(3, "over", (L["%d points: only %d can be spent."]):format(n, TP.MaxPoints()))
    elseif n < TP.MaxPoints() then
        Add(1, "short", (L["Unfinished: %d of %d points planned."]):format(n, TP.MaxPoints()))
    end
    if opts.level and n < TP.PointsAt(opts.level) then
        Add(2, "level", (L["It plans %d points; at level %d you have %d."]):format(n, opts.level, TP.PointsAt(opts.level)))
    end
    if opts.current then
        local fits, off = TP.Fits(opts.current, picks)
        if not fits then
            local parts, total = {}, 0
            for i, o in ipairs(off) do
                total = total + o.n
                if i <= 4 then parts[#parts + 1] = ("%s x%d"):format(o.key, o.n) end
            end
            Add(2, "off", (L["You have %d points it doesn't take (%s): following it means a talent reset at your trainer."]):format(total, table.concat(parts, ", ")))
        end
    end
    table.sort(out, function(a, b)
        if a.severity ~= b.severity then return a.severity > b.severity end
        return (a.pick or 0) < (b.pick or 0)
    end)
    return out
end

---------------------------------------------------------------------------
-- Builds and your plan
---------------------------------------------------------------------------
local function DB()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    local t = AetherGuideCharDB.talentPlan
    if type(t) ~= "table" then t = { picks = {} }; AetherGuideCharDB.talentPlan = t end
    if type(t.picks) ~= "table" then t.picks = {} end
    return t
end

function TP:Plan()
    local db = DB()
    return db and #db.picks > 0 and db or nil
end

-- A build by id or name, or your plan ("plan"); with nothing named, your
-- plan if you have one, else your spec. Returns { name, id, picks, build }.
function TP:Target(word, noLoad)
    word = Lower(Trim(word))
    local plan = self:Plan()
    if word == "plan" or word == "mine" or (word == "" and plan) then
        if not plan then return nil end
        return { name = L["Your plan"], id = "plan", picks = plan.picks }
    end
    local TO = E.TalentOrder
    local builds = TO and TO.Builds and TO:Builds(noLoad)
    if not builds then return nil end
    local b
    if word == "" then b = TO:Spec(true)
    else
        for _, x in ipairs(builds) do if Lower(x.id) == word or Lower(x.name) == word then b = x end end
        if not b then for _, x in ipairs(builds) do if Lower(x.name):find(word, 1, true) then b = x; break end end end
    end
    return b and { name = b.name or b.id, id = b.id, picks = b.picks or {}, build = b } or nil
end

-- Find a talent in the tree by name ("Ice Shards") or key ("Frost: Ice Shards").
function TP.FindTalent(tree, word)
    local w = Lower(Trim(word))
    if w == "" then return nil end
    for key, t in pairs(tree.byKey) do if Lower(key) == w or Lower(t.name) == w then return t end end
    local best
    for _, t in pairs(tree.byKey) do
        if Lower(t.name):find(w, 1, true) and (not best or t.key < best.key) then best = t end
    end
    return best
end

-- Add ranks of a talent to a plan's picks (pure on picks). Returns how many were added.
function TP.AddPicks(picks, key, n, maxRank)
    local have = 0
    for _, k in ipairs(picks) do if k == key then have = have + 1 end end
    local added = 0
    for _ = 1, n do
        if #picks >= TP.MAX_PLAN or (maxRank and have + added >= maxRank) then break end
        picks[#picks + 1] = key
        added = added + 1
    end
    return added
end

---------------------------------------------------------------------------
-- What players see
---------------------------------------------------------------------------
local function FindingLines(findings, out)
    if #findings == 0 then out[#out + 1] = "  " .. L["Nothing wrong: it can be followed as planned."]; return end
    local word = { [3] = L["Can't be followed:"], [2] = L["Watch out:"], [1] = L["Note:"] }
    for i = 1, math.min(TP.SHOW_FINDINGS, #findings) do
        local f = findings[i]
        for j, line in ipairs(CA.Wrap(word[f.severity] .. " " .. f.text)) do out[#out + 1] = (j == 1 and "  " or "    ") .. line end
    end
    if #findings > TP.SHOW_FINDINGS then out[#out + 1] = "  " .. (L["and %d more."]):format(#findings - TP.SHOW_FINDINGS) end
end

function TP:CheckLines(word)
    local tree = TP.ReadTree()
    local current = TP.Ranks(tree)
    local level = CA.Level()
    local targets = {}
    if Trim(word) == "" or Lower(word) == "all" then
        local TO = E.TalentOrder
        for _, b in ipairs(TO and TO.Builds and TO:Builds() or {}) do targets[#targets + 1] = { name = b.name or b.id, id = b.id, picks = b.picks or {} } end
        local plan = self:Plan()
        if plan then targets[#targets + 1] = { name = L["Your plan"], id = "plan", picks = plan.picks } end
    else
        local t = self:Target(word)
        if t then targets[1] = t end
    end
    if #targets == 0 then
        return { L["Nothing to check: your class guide's builds come with the Dungeons and classes pack, or make your own with /ag academy plan."] }
    end
    local out = { L["Checked against this game's talent window (rows, ranks and arrows)."] }
    for _, t in ipairs(targets) do
        out[#out + 1] = CA.Head(t.name) .. " " .. (L["(%d points)"]):format(#t.picks)
        FindingLines(TP.Validate(tree, t.picks, { current = current, level = level }), out)
    end
    return out
end

-- The pack's class cards say which talents are abilities.
local function IsAbility(cd, name)
    local rec = cd and cd.spells and cd.spells[name]
    return rec and rec[3] and true or false
end

function TP:SimLines(arg)
    local words = {}
    for w in tostring(arg or ""):gmatch("%S+") do words[#words + 1] = w end
    local target = tonumber(words[#words])
    if target then table.remove(words) end
    local t = self:Target(table.concat(words, " "))
    if not t then
        return { L["Name a build or your plan: /ag academy sim <build> [level]. Builds come with the Dungeons and classes pack; /ag academy plan makes your own."] }
    end
    local level = CA.Level()
    target = math.max(TP.FIRST_LEVEL, math.min(60, target or 60))
    local tree = TP.ReadTree()
    if not next(tree.byKey) then return { L["The game hasn't given the talent trees yet; try again in a moment."] } end
    local current, spent = TP.Ranks(tree)
    local fits = TP.Fits(current, t.picks)
    local sim
    if fits then sim = TP.Simulate(tree, t.picks, { start = current, budget = math.max(0, TP.PointsAt(target) - spent) })
    else sim = TP.Simulate(tree, t.picks, { budget = TP.PointsAt(target) }) end
    local out = { CA.Head((L["%s at level %d"]):format(t.name, target)) .. " " .. L["(a preview: nothing changes)"] }
    out[#out + 1] = "  " .. (fits and L["From the talents you have now."]
        or L["Your points don't fit this build, so this starts from a fresh reset."])
    local trees = {}
    for _, tab in ipairs(tree.tabs) do trees[#trees + 1] = ("%s %d"):format(tab.name, sim.spent[tab.name] or 0) end
    out[#out + 1] = "  " .. (L["Points: %s (%d of %d)."]):format(table.concat(trees, ", "), sim.total, TP.PointsAt(target))
    local cd = CA.ClassData(false)
    if #sim.steps > 0 then
        out[#out + 1] = CA.Head(L["Point by point"])
        for i = 1, math.min(TP.SHOW_STEPS, #sim.steps) do
            local s = sim.steps[i]
            local lv = TP.LevelOf(s.point)
            local text = (L["Level %d: %s %d/%d"]):format(lv, s.name, s.rank, s.maxRank)
            if s.rank == 1 and IsAbility(cd, s.name) then text = text .. " " .. L["(a new ability)"] end
            if lv <= level and fits then text = text .. " " .. L["(you can take it now)"] end
            out[#out + 1] = "  " .. text
        end
        if #sim.steps > TP.SHOW_STEPS then out[#out + 1] = "  " .. (L["and %d more."]):format(#sim.steps - TP.SHOW_STEPS) end
    elseif fits then
        out[#out + 1] = "  " .. L["No new points by then: you're already there."]
    end
    out[#out + 1] = CA.Head(L["By then you'd have"])
    local have = {}
    for _, tab in ipairs(tree.tabs) do
        for _, x in ipairs(tab.talents) do
            local r = sim.ranks[x.key]
            if r and r > 0 then have[#have + 1] = ("%s %d/%d"):format(x.name, r, x.maxRank) end
        end
    end
    for _, line in ipairs(CA.Wrap(#have > 0 and table.concat(have, ", ") or L["no talents yet"])) do out[#out + 1] = "  " .. line end
    if #sim.issues > 0 then
        out[#out + 1] = "  " .. (L["%d picks can't be taken here: /ag academy check %s says why."]):format(#sim.issues, t.id)
    end
    out[#out + 1] = L["Add-ons can't spend talent points: take them on your talent window (N)."]
    return out
end

function TP:PlanLines(arg)
    local word, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = Lower(word)
    local db = DB()
    if not db then return { L["Your plan can't be kept right now."] } end
    local tree = TP.ReadTree()
    if word == "clear" then
        db.picks, db.from = {}, nil
        return { L["Your plan is empty again."] }
    elseif word == "undo" then
        local last = table.remove(db.picks)
        return { last and (L["Took back: %s."]):format(last) or L["Your plan is empty."] }
    elseif word == "from" then
        local t = self:Target(rest)
        if not (t and t.build) then return { L["Name one of your class guide's builds: /ag academy plan from <build>."] } end
        db.picks, db.from = {}, t.id
        for i = 1, math.min(TP.MAX_PLAN, #t.picks) do db.picks[i] = t.picks[i] end
        return { (L["Your plan now starts as a copy of %s (%d points). Change it with /ag academy plan add and undo."]):format(t.name, #db.picks) }
    elseif word == "add" then
        local n = tonumber(rest:match("(%d+)%s*$"))
        local name = n and rest:gsub("%s*%d+%s*$", "") or rest
        local t = TP.FindTalent(tree, name)
        if not t then return { (L["No talent called %s in your talent window."]):format(name) } end
        local added = TP.AddPicks(db.picks, t.key, n or 1, t.maxRank)
        if added == 0 then
            return { #db.picks >= TP.MAX_PLAN and (L["A plan holds at most %d points."]):format(TP.MAX_PLAN)
                or (L["%s is already at its %d ranks in your plan."]):format(t.name, t.maxRank) }
        end
        local out = { (L["Added %s x%d (point %d of your plan)."]):format(t.key, added, #db.picks) }
        local f = TP.Validate(tree, db.picks)
        for _, x in ipairs(f) do
            if x.severity == 3 and x.pick and x.pick > #db.picks - added then out[#out + 1] = L["Can't be followed:"] .. " " .. x.text end
        end
        return out
    end
    local out = {}
    if #db.picks == 0 then
        out[#out + 1] = L["You have no plan yet. /ag academy plan from <build> copies a build; /ag academy plan add <talent> [ranks] adds points one talent at a time."]
        return out
    end
    out[#out + 1] = CA.Head(L["Your plan"]) .. " " .. (L["(%d points)"]):format(#db.picks)
        .. (db.from and (" " .. (L["from %s"]):format(db.from)) or "")
    local runs, cur = {}, nil
    for i, key in ipairs(db.picks) do
        if cur and cur.key == key then cur.to = i; cur.n = cur.n + 1
        else cur = { key = key, from = i, to = i, n = 1 }; runs[#runs + 1] = cur end
    end
    local parts = {}
    for _, r in ipairs(runs) do parts[#parts + 1] = ("%d. %s x%d"):format(r.from, r.key, r.n) end
    for _, line in ipairs(CA.Wrap(table.concat(parts, ", "))) do out[#out + 1] = "  " .. line end
    out[#out + 1] = CA.Link(L["Check it: /ag academy check plan"], "check plan")
    out[#out + 1] = CA.Link(L["Preview it: /ag academy sim plan"], "sim plan")
    return out
end

---------------------------------------------------------------------------
-- 8176 Spec change
---------------------------------------------------------------------------
-- The roles of a build ({ "tank", ... }). Pure.
local function RolesOf(b)
    local out = {}
    for word in Lower(b and b.role):gmatch("%a+") do if CA.ROLES[word] then out[#out + 1] = word end end
    return out
end

local function RoleText(b)
    local roles = RolesOf(b)
    local words = {}
    for _, r in ipairs(roles) do words[#words + 1] = Lower(L[CA.ROLE_WORDS[r]]) end
    return #words > 0 and table.concat(words, L[" or "]) or nil
end

-- What changes between two builds' rotation cards at a level: the new
-- abilities and the ones you'd stop using. Pure but for ClassCards.Pick.
function TP.CardChange(cd, fromSpec, toSpec, level)
    local CC = E.ClassCards
    if not (cd and CC and CC.Pick) then return nil end
    level = math.max(20, tonumber(level) or 1)
    local a = fromSpec and CC.Pick(cd, fromSpec, level)
    local b = CC.Pick(cd, toSpec, level)
    if not (b and b.spec == toSpec) then return nil end
    local inA = {}
    for _, n in ipairs(a and a.spells or {}) do inA[n] = true end
    local inB, new, dropped = {}, {}, {}
    for _, n in ipairs(b.spells or {}) do inB[n] = true; if not inA[n] then new[#new + 1] = n end end
    for _, n in ipairs(a and a.spells or {}) do if not inB[n] then dropped[#dropped + 1] = n end end
    return { card = b, new = new, dropped = dropped }
end

function TP:SwitchLines(word)
    local TO = E.TalentOrder
    local builds, g = nil, nil
    if TO and TO.Builds then builds, g = TO:Builds() end
    if not builds then return { L["Your class's builds come with the Dungeons and classes pack."] } end
    local to = Trim(word) ~= "" and self:Target(word)
    to = to and to.build
    local from = TO:Spec(true)
    if not to then
        local out = { L["Which build? /ag academy switch <build>:"] }
        for _, b in ipairs(builds) do
            if not (from and b.id == from.id) then
                local r = RoleText(b)
                out[#out + 1] = CA.Link(("  %s (%s)%s"):format(b.name or b.id, b.id, r and (" - " .. r) or ""), "switch " .. b.id)
            end
        end
        return out
    end
    local out = { CA.Head((L["Changing to %s"]):format(to.name or to.id)) }
    if from and from.id == to.id then out[#out + 1] = "  " .. L["It's already your spec. Here is what it asks of you."] end
    if to.desc then for _, line in ipairs(CA.Wrap(E:PackText(to.desc))) do out[#out + 1] = "  " .. line end end
    local rFrom, rTo = RoleText(from), RoleText(to)
    if rTo then
        if rFrom and rFrom ~= rTo then
            out[#out + 1] = "  " .. (L["Your role changes: from %s to %s."]):format(rFrom, rTo)
            local role = RolesOf(to)[1]
            if role then out[#out + 1] = CA.Link("  " .. (L["What a %s does: /ag academy role %s"]):format(rTo, role), "role " .. role) end
        else
            out[#out + 1] = "  " .. (L["Role: %s."]):format(rTo)
        end
    end
    -- Talents.
    local tree = TP.ReadTree()
    local current, spent = TP.Ranks(tree)
    out[#out + 1] = CA.Head(L["Talents"])
    if spent == 0 then
        out[#out + 1] = "  " .. L["You haven't spent any points yet: nothing to reset."]
    else
        local fits, off = TP.Fits(current, to.picks)
        if fits then
            out[#out + 1] = "  " .. L["Every point you have fits it: no reset needed."]
        else
            local total = 0
            for _, o in ipairs(off) do total = total + o.n end
            out[#out + 1] = "  " .. (L["%d of your %d points aren't in it. Your class trainer can reset your talents, for a fee that grows each time."]):format(total, spent)
        end
    end
    local sim = TP.Simulate(tree, to.picks, { budget = TP.PointsAt(CA.Level()) })
    if #sim.steps > 0 then
        local parts, last = {}, nil
        for _, s in ipairs(sim.steps) do
            if last and last.key == s.key then last.n = s.rank
            else last = { key = s.key, name = s.name, n = s.rank }; parts[#parts + 1] = last end
        end
        local names = {}
        for i = 1, math.min(8, #parts) do names[#names + 1] = ("%s %d"):format(parts[i].name, parts[i].n) end
        for i, line in ipairs(CA.Wrap((L["At your level it takes: %s."]):format(table.concat(names, ", ")))) do out[#out + 1] = (i == 1 and "  " or "    ") .. line end
    end
    out[#out + 1] = CA.Link("  " .. (L["Check it: /ag academy check %s"]):format(to.id), "check " .. to.id)
    -- Abilities.
    local cd = CA.ClassData(true)
    local change = TP.CardChange(cd, from and from.id, to.id, CA.Level())
    if change then
        out[#out + 1] = CA.Head(L["Your action bars"])
        if #change.new > 0 then
            local parts = {}
            for _, n in ipairs(change.new) do parts[#parts + 1] = CA.SpellStatus(n, cd) or n end
            for i, line in ipairs(CA.Wrap((L["New on its rotation card: %s."]):format(table.concat(parts, ", ")))) do out[#out + 1] = (i == 1 and "  " or "    ") .. line end
        end
        if #change.dropped > 0 then
            for i, line in ipairs(CA.Wrap((L["Used less: %s."]):format(table.concat(change.dropped, ", ")))) do out[#out + 1] = (i == 1 and "  " or "    ") .. line end
        end
        out[#out + 1] = "  " .. (L["/ag rotation %s shows its card; /ag macros its macros."]):format(to.id)
    end
    -- Tips.
    local Adv = E.ClassAdvice
    if Adv and Adv.Lines and g and g.advice then
        local tips = Adv.Lines(g.advice, to.id, 3)
        if #tips > 0 then out[#out + 1] = CA.Head(L["Class tips for it"]) end
        for _, a in ipairs(tips) do
            local text = Adv.Format and Adv.Format(a, true) or E:PackText(a.text)
            for i, line in ipairs(CA.Wrap(text)) do out[#out + 1] = (i == 1 and "  " or "    ") .. line end
        end
    end
    out[#out + 1] = CA.Head(L["Checklist"])
    local n = 0
    local function Step(text) n = n + 1; out[#out + 1] = ("  %d. %s"):format(n, text) end
    if spent > 0 and not TP.Fits(current, to.picks) then Step(L["Reset your talents at your class trainer."]) end
    Step((L["Pick the build: /ag spec %s (the talent window then marks its talents)."]):format(to.id))
    if change and #change.new > 0 then Step(L["Put the new abilities on your bars."]) end
    if rTo and rFrom ~= rTo then Step(L["Set your dungeon role: /ag role."]) end
    Step(L["Read its lessons: /ag academy."])
    return out
end

---------------------------------------------------------------------------
-- /ag academy sim, check, plan, switch; the guide check
---------------------------------------------------------------------------
CA:AddPart("sim", function(arg)
    CA.Show("AcademySim", L["Talent preview"], TP:SimLines(arg))
end, L["preview a build or your plan at a level, without changing anything (/ag academy sim [build||plan] [level])"], L["Talent preview"])
CA:AddPart("check", function(arg)
    CA.Show("AcademyCheck", L["Build check"], TP:CheckLines(arg))
end, L["what in a build can't be followed in this game (/ag academy check [build||plan])"], L["Build check"])
CA:AddPart("plan", function(arg)
    CA.Show("AcademyPlan", L["Your talent plan"], TP:PlanLines(arg))
end, L["your own talent plan (/ag academy plan [from <build>||add <talent> [ranks]||undo||clear])"], L["Your talent plan"])
CA:AddPart("switch", function(arg)
    CA.Show("AcademySwitch", L["Changing spec"], TP:SwitchLines(arg))
end, L["what changing to another build takes (/ag academy switch <build>)"], L["Changing spec"])

---------------------------------------------------------------------------
-- 9.0 (9206) Talent reset cost planner: what a reset would take for a build
-- or your plan, at the price your own trainer asked last (the game shows it
-- in the reset dialog; no price is written here, as none is documented for
-- WoW: Forever). It reads only: talents are never reset or spent.
---------------------------------------------------------------------------
-- o = { current = { [key] = rank }, picks, level, seen = { cost, at } or
-- nil, money, reserve }. { needed, off = { { key, n } }, offPoints, spent,
-- respend, cost, costKnown, short, belowReserve, assumptions = { kind } }. Pure.
function TP.RespecPlan(o)
    local current = o.current or {}
    local spent = 0
    for _, r in pairs(current) do spent = spent + r end
    local fits, off = TP.Fits(current, o.picks or {})
    local offPoints = 0
    for _, x in ipairs(off) do offPoints = offPoints + x.n end
    local res = { needed = not fits, off = off, offPoints = offPoints, spent = spent, assumptions = {} }
    res.respend = math.min(#(o.picks or {}), TP.PointsAt(o.level or 1))
    local seen = type(o.seen) == "table" and tonumber(o.seen.cost) or nil
    if seen then
        res.cost, res.costKnown, res.seenAt = seen, true, tonumber(o.seen.at)
        res.assumptions[#res.assumptions + 1] = "lastseen"
        local money = tonumber(o.money)
        if res.needed and money then
            if money < seen then res.short = seen - money end
            local reserve = tonumber(o.reserve)
            if reserve and money - seen < reserve then res.belowReserve = reserve - (money - seen) end
        end
    else
        res.assumptions[#res.assumptions + 1] = "unknown"
    end
    res.assumptions[#res.assumptions + 1] = "noauto"
    return res
end

local function RespecSeen()
    local t = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.respecSeen
    return type(t) == "table" and t or nil
end

-- The price the game asked when you opened the reset dialog.
E:OnGameEvent("CONFIRM_TALENT_WIPE", "TalentPlanner", function(_, cost)
    cost = tonumber(P(cost))
    if cost and cost >= 0 and type(AetherGuideCharDB) == "table" then
        AetherGuideCharDB.respecSeen = { cost = cost, at = (time and time()) or os.time() }
    end
end)

TP.RESPEC_ASSUME = {
    lastseen = L["The price is the one your trainer asked last time; it may have changed since."],
    unknown = L["No price known: the game shows it when you ask your class trainer to reset (you can still say no)."],
    noauto = L["AetherGuide never resets or spends talents: you do it at the trainer and in the talent window."],
}

function TP:RespecLines(word)
    local target = self:Target(word)
    if not target then return { L["Which build? /ag academy respec [build||plan]. /ag spec lists the builds."] } end
    local tree = TP.ReadTree()
    local current = TP.Ranks(tree)
    local money = tonumber(P(GetMoney and GetMoney())) or nil
    local ACC = E.Accounting
    local plan = TP.RespecPlan({ current = current, picks = target.picks, level = CA.Level(), seen = RespecSeen(), money = money,
        reserve = ACC and ACC.Reserve and ACC.Reserve() or nil })
    local Money = (ACC and ACC.Money) or function(c) return tostring(c) .. "c" end
    local out = { CA.Head((L["Resetting for %s"]):format(target.name)) }
    if not plan.needed then
        out[#out + 1] = (L["No reset needed: your %d points all fit it. Spend the rest as it says."]):format(plan.spent)
    else
        out[#out + 1] = (L["A reset clears all %d points you spent; %d of them are on talents it doesn't take:"]):format(plan.spent, plan.offPoints)
        for i, x in ipairs(plan.off) do
            if i > 6 then out[#out + 1] = "  " .. (L["... and %d more."]):format(#plan.off - 6); break end
            out[#out + 1] = ("  %s x%d"):format(x.key, x.n)
        end
        out[#out + 1] = (L["Then spend %d points again as it says (/ag academy sim %s)."]):format(plan.respend, target.id)
        if plan.costKnown then
            out[#out + 1] = (L["Cost: %s, the price you saw on %s."]):format(Money(plan.cost), (E.Dates and E.Dates.Date and E.Dates:Date(plan.seenAt)) or "?")
            if plan.short then out[#out + 1] = (L["You're %s short."]):format(Money(plan.short)) end
            if plan.belowReserve then out[#out + 1] = (L["It takes you %s under your gold reserve."]):format(Money(plan.belowReserve)) end
        end
    end
    for _, a in ipairs(plan.assumptions) do
        if plan.needed or a == "noauto" then out[#out + 1] = TP.RESPEC_ASSUME[a] end
    end
    return out
end

CA:AddPart("respec", function(arg)
    CA.Show("AcademyRespec", L["Talent reset"], TP:RespecLines(arg))
end, L["what a talent reset would take and cost, without changing anything (/ag academy respec [build||plan])"], L["Talent reset"])

-- The guide checks: your class guide's builds against your talent window.
-- Other classes' guides can't be checked here (the game only shows yours).
E:RegisterGuideCheck("talentBuilds", function(guide)
    local out = {}
    if not (type(guide) == "table" and guide.kind == "class" and type(guide.talentBuilds) == "table") then return out end
    if tostring(guide.class or ""):upper() ~= CA.ClassFile() then return out end
    local tree = TP.ReadTree()
    if not next(tree.byKey) then return out end
    for _, b in ipairs(guide.talentBuilds) do
        for _, f in ipairs(TP.Validate(tree, b.picks or {})) do
            if f.severity >= 2 then
                out[#out + 1] = { severity = f.severity, text = ("%s: %s"):format(tostring(b.name or b.id), f.text),
                    evidence = L["your talent window"] }
            end
        end
    end
    return out
end, { label = L["Talent builds"], weight = 1 })
