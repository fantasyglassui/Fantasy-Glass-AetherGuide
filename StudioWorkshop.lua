-- AetherGuide/StudioWorkshop.lua
-- Route studio for authors (8.0 phase 13), second part (StudioChecks.lua has
-- the shared checks, the score and your rules). All under /ag studio:
--   What changed (8122)   changes [<route> to <route> | version <n>]: two
--                         versions compared by what they mean for a player:
--                         steps moved, quests taken in another order, places
--                         moved, notes reworded or rewritten, who a step is
--                         for, what it waits for.
--   Fixes (8123)          fixes: changes the checks propose, each with where
--                         it comes from. You apply them one at a time to the
--                         draft in the editor (apply <n>) or skip them; the
--                         editor's Undo takes one back, and nothing is kept
--                         until you press Save.
--   Search and replace (8125) replace <old> => <new> (or quest <id> => <id>):
--                         across all your routes, shown first, checked so no
--                         route breaks, and undo takes the last one back.
--   Impact (8126)         impact [step <n> | quest <id>]: what waits for that
--                         step or quest in this route, what would break
--                         without it, and the other routes that use it.
--   Before and after (8127) regress [like changes]: both versions played
--                         through as each test player: steps reached, quests
--                         handed in and walking, with the checks' findings.
--   Route order (8128)    optimize: shorter orders for quest hubs, checked
--                         against what each step waits for; accept or reject
--                         each.
--   Reference conflicts (8129) conflicts [route | all]: where our sources
--                         disagree about what a route names.
--   Author dashboard (8130) board: each of your routes with its score, what
--                         to fix, conflicts and whether it's ready to publish.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP, SC = E.StudioPro, E.StudioChecks
if not (SP and SC) then return end
local Clean, Trim, Color, List = SP.Clean, SP.Trim, SP.Color, SP.List
local function Say(text) return SP.Say(text) end

local SW = {}
E.StudioWorkshop = SW

SW.MAX_SHOWN = 40          -- proposals, plans and rows shown at once
SW.SCAN_GUIDES = 600       -- routes scanned for a quest when nothing faster is there
SW.MAX_SCENARIOS = 8       -- test players in the before and after check
SW.MAX_BOARD = 40          -- routes on the author dashboard
SW.BOARD_AGE = 300         -- seconds the dashboard's home line is kept

local function GS() return E.GuideStudio end
local function Editor() return E.RouteEditor end

---------------------------------------------------------------------------
-- Shared bits
---------------------------------------------------------------------------
-- Problems a route has, counted by kind: { kind = n }. Fast (no playing
-- through) unless full.
function SW.IssueCounts(guide, full)
    local G = GS()
    local out = {}
    if not (G and G.RouteIssues) then return out end
    for _, p in ipairs(G.RouteIssues(guide, not full)) do out[p.kind] = (out[p.kind] or 0) + 1 end
    return out
end

-- Does `after` have a kind of problem more often than `before`? Returns the
-- first such kind, or nil.
function SW.Worse(before, after)
    for k, n in pairs(after) do
        if n > (before[k] or 0) then return k end
    end
    return nil
end

-- The editor's undo list gets the steps as they are (so its Undo takes the
-- next change back). Steps are replaced, not changed in place, for that.
local function Remember(ED)
    if not (ED and ED.work) then return end
    if ED.undoOf ~= ED.work then ED.undoOf, ED.undoStack = ED.work, {} end
    local copy = {}
    for i, st in ipairs(ED.work.steps) do copy[i] = st end
    table.insert(ED.undoStack, { steps = copy, sel = ED.sel })
    while #ED.undoStack > (ED.UNDO_MAX or 30) do table.remove(ED.undoStack, 1) end
end
SW.Remember = Remember

local function Refresh(ED)
    ED.dirty = true
    if ED.Refresh then pcall(ED.Refresh) end
end

-- The route a change goes into: the editor's draft. One of your routes not
-- in the editor is opened there first. A route that isn't yours (a pack's)
-- gets a copy of your own (9.0, 9031): the change goes into the copy, the
-- route and your progress in it are left alone. Returns the draft and
-- whether it is a new copy.
function SW.Draft(target)
    local ED = Editor()
    if not ED then return nil, L["The route editor isn't loaded."] end
    if type(target) == "table" and ED.work == target then return target end
    local g, isDraft
    if type(target) == "table" then g = E:GetGuide(target.id) else g, isDraft = SP.FindRoute(target) end
    if not g then return nil, L["That route isn't loaded."] end
    if isDraft then return g end
    if ED.work and (ED.work == g or ED.originalId == g.id or ED.copyOf == g.id) then return ED.work end
    if not SP.IsOwn(g.id) then
        if not ED.CopyOf then return nil, L["Only your own routes can be changed here. Copy it first with /ag edit."] end
        local work, err = ED:CopyOf(g)
        if not work then return nil, err end
        local ok, why = SP.OpenDraft(work, nil)
        if not ok then return nil, why end
        ED.copyOf = g.id
        return ED.work, true
    end
    local ok, err = SP.OpenDraft(E:CopyRouteData(g), g.id)
    if not ok then return nil, err end
    ED.dirty = false
    return ED.work
end

local function FixText(fix)
    local parts = {}
    local keys = {}
    for k in pairs(fix) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = fix[k]
        if v == false then v = L["(none)"]
        elseif type(v) == "table" then
            local t = {}
            for _, x in ipairs(v) do t[#t + 1] = tostring(x) end
            v = table.concat(t, ", ")
        elseif type(v) == "number" then v = (v % 1 == 0) and tostring(v) or ("%.1f"):format(v) end
        parts[#parts + 1] = ("%s %s"):format(k, Clean(v))
    end
    return table.concat(parts, ", ")
end
SW.FixText = FixText

---------------------------------------------------------------------------
-- 8122 What changed, by meaning
---------------------------------------------------------------------------
local function Words(s)
    local out, n = {}, 0
    for w in tostring(s or ""):lower():gsub("[%p]", " "):gmatch("%S+") do
        if not out[w] then out[w] = true; n = n + 1 end
    end
    return out, n
end
local function Normal(s) return (tostring(s or ""):lower():gsub("[%p%s]+", " "):gsub("^ ", ""):gsub(" $", "")) end

-- How a note changed: nil (not at all, or only spacing and punctuation),
-- "added", "removed", "reworded" (most words kept) or "rewritten". Pure.
function SW.NoteChange(a, b)
    a, b = a or "", b or ""
    if Normal(a) == Normal(b) then return nil end
    if a == "" then return "added" end
    if b == "" then return "removed" end
    local wa, na = Words(a)
    local wb, nb = Words(b)
    local both = 0
    for w in pairs(wa) do if wb[w] then both = both + 1 end end
    local all = na + nb - both
    if all > 0 and both / all >= 0.5 then return "reworded" end
    return "rewritten"
end

-- Longest common order of two lists (by value). Returns a set of the
-- values in it. Pure.
local function CommonOrder(a, b)
    local n, m = #a, #b
    local keep = {}
    if n == 0 or m == 0 or n * m > 250000 then return keep end
    local T = {}
    for i = n + 1, 1, -1 do
        T[i] = {}
        for j = m + 1, 1, -1 do
            if i > n or j > m then T[i][j] = 0
            elseif a[i] == b[j] then T[i][j] = T[i + 1][j + 1] + 1
            else T[i][j] = math.max(T[i + 1][j], T[i][j + 1]) end
        end
    end
    local i, j = 1, 1
    while i <= n and j <= m do
        if a[i] == b[j] then keep[a[i]] = true; i, j = i + 1, j + 1
        elseif T[i + 1][j] >= T[i][j + 1] then i = i + 1
        else j = j + 1 end
    end
    return keep
end

local function QuestOrder(g)
    local order, seen, all = {}, {}, {}
    for _, s in ipairs(g.steps or {}) do
        local q = tonumber(s.questId) or 0
        if q > 0 then
            all[q] = true
            if s.action == "ACCEPT" and not seen[q] then seen[q] = true; order[#order + 1] = q end
        end
    end
    return order, all
end

local function SetOf(list)
    local out = {}
    for _, x in ipairs(List(list)) do out[x] = true end
    return out
end

-- 9.0 (9032): what a field means, not how it is written. Text is trimmed
-- and compared without case, numbers to 1/1000, a list as the set of what
-- it holds (so { "MAGE" } and "MAGE" are the same), a table field by field.
-- Returns a canonical string (nil for nothing). Pure.
local function Canon(v, depth)
    depth = depth or 0
    local t = type(v)
    if v == nil or v == false then return nil end -- false and absent mean the same
    if t == "string" then
        local s = v:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "):lower()
        return s ~= "" and ("s:" .. s) or nil
    elseif t == "number" then
        if v ~= v then return nil end
        return (("n:%.3f"):format(v):gsub("%.?0+$", ""))
    elseif t == "boolean" then return v and "b:1" or "b:0"
    elseif t == "table" then
        if depth > 4 then return "t" end
        local parts, n = {}, 0
        for _ in pairs(v) do n = n + 1 end
        if n == #v then -- a list: what it holds, in any order
            for _, x in ipairs(v) do local c = Canon(x, depth + 1); if c then parts[#parts + 1] = c end end
            table.sort(parts)
            local out, last = {}, nil
            for _, c in ipairs(parts) do if c ~= last then out[#out + 1] = c; last = c end end
            if #out == 1 then return out[1] end
            return #out > 0 and ("[" .. table.concat(out, ",") .. "]") or nil
        end
        for k, x in pairs(v) do
            local c = Canon(x, depth + 1)
            if c then parts[#parts + 1] = tostring(k) .. "=" .. c end
        end
        table.sort(parts)
        return #parts > 0 and ("{" .. table.concat(parts, ",") .. "}") or nil
    end
    return nil
end
SW.Canon = Canon

-- A value as a player reads it. Pure apart from L.
local function Shown(v)
    if v == nil then return L["(none)"] end
    if type(v) == "boolean" then return v and L["yes"] or L["no"] end
    if type(v) == "table" then
        local out = {}
        for _, x in ipairs(v) do out[#out + 1] = Clean(tostring(x)) end
        if #out == 0 then
            for k, x in pairs(v) do if type(x) ~= "table" then out[#out + 1] = Clean(tostring(k) .. " " .. tostring(x)) end end
            table.sort(out)
        end
        return table.concat(out, ", ")
    end
    if type(v) == "number" then return (v % 1 == 0) and tostring(v) or ("%.1f"):format(v) end
    return Clean(v)
end
SW.Shown = Shown

-- Fields that decide whether a step is for this player or can be done now
-- (besides who it's for, its path and what it waits for), and fields that
-- say what the step asks for. Each with the words players see. Any other
-- field a feature registered as a step condition (Registry.lua) counts as
-- a condition too.
SW.CONDITION_FIELDS = {
    minLevel = L["level needed"], elite = L["elite"], groupSize = L["group size"], profession = L["profession"],
    rep = L["reputation"], skillName = L["skill"], skillTarget = L["skill level"], minSkill = L["skill level"],
    stageTarget = L["skill level"], wing = L["dungeon wing"], oneTime = L["once only"],
}
SW.OBJECTIVE_FIELDS = {
    objective = L["objective"], objectiveSlot = L["objective"], objectiveType = L["objective"], itemId = L["item"],
    item = L["item"], count = L["how many"], bossIndex = L["boss"], object = L["object"], objectName = L["object"],
    factionId = L["faction"], standing = L["standing"], eventQuests = L["event quests"],
}
local NOT_CONDITIONS = { questId = true, choice = true, pre = true, class = true, race = true, faction = true }

local function ConditionFields()
    local out = {}
    for k, label in pairs(SW.CONDITION_FIELDS) do out[k] = label end
    for k in pairs(E.stepConditions or {}) do
        if not NOT_CONDITIONS[k] and not out[k] and not SW.OBJECTIVE_FIELDS[k] then out[k] = k end
    end
    return out
end

local function SortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

-- Who a step is for, as a set per field, without case: "alliance|mage|".
local function WhoCanon(s)
    local parts = {}
    for _, f in ipairs({ "faction", "class", "race" }) do parts[#parts + 1] = f .. "=" .. tostring(Canon(s[f])) end
    return table.concat(parts, ";")
end

-- The step "the same step" means when only its objective changed: its type
-- and quest. Pure.
local function BaseKey(s)
    local q = tonumber(s.questId) or 0
    if q <= 0 then return nil end
    return ("%s:q%d"):format(tostring(s.action), q)
end

-- What changed between two versions, by what it means for a player:
-- { { kind, text, a, b } } and counts by kind. Kinds: moved, added, removed,
-- place, map, reworded, rewritten, note, who, path, waits, condition,
-- objective, optional, warning, questEarlier, questLater, questNew,
-- questGone, route. A change in how something is written only (spacing,
-- case, field order, a list in another order, map percent or 0-1, 40 or
-- 40.0) is no change. Pure apart from names and map sizes.
function SW.Meaning(ga, gb)
    local G = GS()
    local A, B = ga.steps or {}, gb.steps or {}
    local rows = G.Diff(ga, gb)
    local items, counts = {}, {}
    local function item(kind, text, a, b)
        items[#items + 1] = { kind = kind, text = text, a = a, b = b }
        counts[kind] = (counts[kind] or 0) + 1
    end
    -- A step gone in one place and added in another is a move; one gone and
    -- one added for the same quest and step type is that step with another
    -- objective.
    local goneByKey, goneByBase, pairsList, added = {}, {}, {}, {}
    for _, r in ipairs(rows) do
        if r.kind == "gone" then
            local k = G.StepKey(A[r.a])
            goneByKey[k] = goneByKey[k] or {}
            table.insert(goneByKey[k], r)
            local base = BaseKey(A[r.a])
            if base then goneByBase[base] = goneByBase[base] or {}; table.insert(goneByBase[base], r) end
        end
    end
    local unpaired = {}
    for _, r in ipairs(rows) do
        if r.kind == "added" then
            local list = goneByKey[G.StepKey(B[r.b])]
            local g = list and table.remove(list, 1)
            if g then
                g.moved = true
                pairsList[#pairsList + 1] = { a = g.a, b = r.b, moved = true }
            else
                unpaired[#unpaired + 1] = r
            end
        elseif r.kind == "same" or r.kind == "changed" then
            pairsList[#pairsList + 1] = { a = r.a, b = r.b }
        end
    end
    for _, r in ipairs(unpaired) do
        local base = BaseKey(B[r.b])
        local g
        for _, cand in ipairs(base and goneByBase[base] or {}) do
            if not cand.moved and not cand.paired then g = cand; break end
        end
        if g then
            g.paired = true
            pairsList[#pairsList + 1] = { a = g.a, b = r.b }
        else
            added[#added + 1] = r.b
        end
    end
    for _, r in ipairs(rows) do
        if r.kind == "gone" and not r.moved and not r.paired then
            item("removed", L["Step %d (%s) is gone."]:format(r.a, SP.Describe(A[r.a])), r.a, nil)
        end
    end
    for _, b in ipairs(added) do item("added", L["New step %d: %s."]:format(b, SP.Describe(B[b])), nil, b) end
    table.sort(pairsList, function(x, y) return x.b < y.b end)
    local conditionFields = ConditionFields()
    local conditionKeys, objectiveKeys = SortedKeys(conditionFields), SortedKeys(SW.OBJECTIVE_FIELDS)
    for _, p in ipairs(pairsList) do
        local a, b = A[p.a], B[p.b]
        local name = SP.Describe(b)
        if p.moved then item("moved", L["Step %d (%s) moved to step %d."]:format(p.a, name, p.b), p.a, p.b) end
        -- Place
        local ma = SP.Place(a)
        local mb = SP.Place(b)
        if ma and mb and ma ~= mb then
            item("map", L["Step %d (%s) is on another map now."]:format(p.b, name), p.a, p.b)
        elseif ma and mb then
            local d, yards = SC.Leg(a, b)
            local far = yards and d > 10 or (not yards and d > 1)
            if d and far then item("place", L["Step %d (%s) moved %s."]:format(p.b, name, SC.LengthText(d, yards)), p.a, p.b) end
        elseif ma ~= mb then
            item("place", mb and L["Step %d (%s) has a place now."]:format(p.b, name) or L["Step %d (%s) has no place now."]:format(p.b, name), p.a, p.b)
        end
        -- Note
        local nc = SW.NoteChange(a.note, b.note)
        if nc == "reworded" then item("reworded", L["Step %d's note was reworded; it says about the same."]:format(p.b), p.a, p.b)
        elseif nc == "rewritten" then item("rewritten", L["Step %d's note says something new: %s"]:format(p.b, Clean(b.note)), p.a, p.b)
        elseif nc == "added" then item("note", L["Step %d has a note now: %s"]:format(p.b, Clean(b.note)), p.a, p.b)
        elseif nc == "removed" then item("note", L["Step %d's note was taken off."]:format(p.b), p.a, p.b) end
        -- Who it's for (side, class, race) and its path
        if WhoCanon(a) ~= WhoCanon(b) then
            local wb = G.WhoTag({ faction = b.faction, class = b.class, race = b.race }, gb)
            item("who", wb and L["Step %d is only for %s now."]:format(p.b, Clean(wb))
                or L["Step %d is for everyone now."]:format(p.b), p.a, p.b)
        end
        if Canon(a.choice) ~= Canon(b.choice) then
            local wb = b.choice ~= nil and G.WhoTag({ choice = b.choice }, gb) or nil
            item("path", wb and L["Step %d is only on the path %s now."]:format(p.b, Clean(wb))
                or L["Step %d is on every path now."]:format(p.b), p.a, p.b)
        end
        -- What it waits for and can't be done with
        local pa, pb = SetOf(a.pre), SetOf(b.pre)
        for _, q in ipairs(SortedKeys(pb)) do if not pa[q] then item("waits", L["Step %d waits for %s now."]:format(p.b, SP.QuestName(q)), p.a, p.b) end end
        for _, q in ipairs(SortedKeys(pa)) do if not pb[q] then item("waits", L["Step %d no longer waits for %s."]:format(p.b, SP.QuestName(q)), p.a, p.b) end end
        -- How many of them it needs: all, or some ("1 of 2").
        local function Need(s)
            local n, of = tonumber(s.preNeed), #List(s.pre)
            if not n or n >= of then return "all", of end
            return n, of
        end
        local na = Need(a)
        local nb, ofb = Need(b)
        if na ~= nb and ofb > 0 then
            item("waits", nb == "all" and L["Step %d needs all the quests it waits for now."]:format(p.b)
                or L["Step %d needs only %d of the %d quests it waits for now."]:format(p.b, nb, ofb), p.a, p.b)
        end
        local xa, xb = SetOf(a.excl), SetOf(b.excl)
        for _, q in ipairs(SortedKeys(xb)) do if not xa[q] then item("waits", L["Step %d can't be done once you have %s now."]:format(p.b, SP.QuestName(q)), p.a, p.b) end end
        for _, q in ipairs(SortedKeys(xa)) do if not xb[q] then item("waits", L["Step %d can be done with %s again."]:format(p.b, SP.QuestName(q)), p.a, p.b) end end
        -- Conditions and objectives
        local said = {}
        for _, k in ipairs(conditionKeys) do
            local label = conditionFields[k]
            if Canon(a[k]) ~= Canon(b[k]) and not said[label] then
                said[label] = true
                item("condition", L["Step %d's %s changed: %s, was %s."]:format(p.b, label, Shown(b[k]), Shown(a[k])), p.a, p.b)
            end
        end
        said = {}
        for _, k in ipairs(objectiveKeys) do
            local label = SW.OBJECTIVE_FIELDS[k]
            if Canon(a[k]) ~= Canon(b[k]) and not said[label] then
                said[label] = true
                item("objective", L["Step %d's %s changed: %s, was %s."]:format(p.b, label, Shown(b[k]), Shown(a[k])), p.a, p.b)
            end
        end
        if tostring(a.action) ~= tostring(b.action) then
            item("objective", L["Step %d is a %s step now, was %s."]:format(p.b, Clean(E.RouteEditor and E.RouteEditor.ActionName(b.action) or b.action),
                Clean(E.RouteEditor and E.RouteEditor.ActionName(a.action) or a.action)), p.a, p.b)
        end
        if (a.optional and true or false) ~= (b.optional and true or false) then
            item("optional", b.optional and L["Step %d is optional now."]:format(p.b) or L["Step %d isn't optional any more."]:format(p.b), p.a, p.b)
        end
        if Canon(a.warn) ~= Canon(b.warn) then item("warning", L["Step %d's warning changed."]:format(p.b), p.a, p.b) end
    end
    -- Quests: new, gone, and taken in another order.
    local oa, alla = QuestOrder(ga)
    local ob, allb = QuestOrder(gb)
    for _, q in ipairs(SortedKeys(allb)) do if not alla[q] then item("questNew", L["%s is new in the route."]:format(SP.QuestName(q))) end end
    for _, q in ipairs(SortedKeys(alla)) do if not allb[q] then item("questGone", L["%s isn't in the route any more."]:format(SP.QuestName(q))) end end
    local ca, cb = {}, {}
    for _, q in ipairs(oa) do if allb[q] then ca[#ca + 1] = q end end
    for _, q in ipairs(ob) do if alla[q] then cb[#cb + 1] = q end end
    local keep = CommonOrder(ca, cb)
    local posA, posB = {}, {}
    for i, q in ipairs(ca) do posA[q] = i end
    for i, q in ipairs(cb) do posB[q] = i end
    for _, q in ipairs(cb) do
        if posA[q] and not keep[q] then
            if posB[q] < posA[q] then item("questEarlier", L["%s is taken earlier now (%d. instead of %d.)."]:format(SP.QuestName(q), posB[q], posA[q]))
            else item("questLater", L["%s is taken later now (%d. instead of %d.)."]:format(SP.QuestName(q), posB[q], posA[q])) end
        end
    end
    for _, rc in ipairs(SP.RouteChanges and SP.RouteChanges(ga, gb) or {}) do
        item("route", L["The route's %s: %s, was %s."]:format(rc.what, Clean(rc.to ~= "" and rc.to or L["(none)"]), Clean(rc.from ~= "" and rc.from or L["(none)"])))
    end
    return items, counts
end

SW.MEANING_GROUPS = {
    { L["Route"], { route = true } },
    { L["Steps"], { moved = true, added = true, removed = true } },
    { L["Quests"], { questNew = true, questGone = true, questEarlier = true, questLater = true } },
    { L["Places"], { place = true, map = true } },
    { L["Instructions"], { reworded = true, rewritten = true, note = true, warning = true } },
    { L["Requirements"], { who = true, path = true, waits = true, condition = true, optional = true } },
    { L["Objectives"], { objective = true } },
}

function SW.MeaningLines(ga, gb)
    local items = SW.Meaning(ga, gb)
    local lines = { Color("ffd966", L["%s compared with %s"]:format(Clean(ga.title or ga.id), Clean(gb.title or gb.id))),
        L["%d changes that matter to a player."]:format(#items), " " }
    for _, grp in ipairs(SW.MEANING_GROUPS) do
        local some = {}
        for _, it in ipairs(items) do if grp[2][it.kind] then some[#some + 1] = it end end
        if #some > 0 then
            lines[#lines + 1] = Color("ffd966", ("%s (%d)"):format(grp[1], #some))
            for _, it in ipairs(some) do lines[#lines + 1] = "  " .. it.text end
        end
    end
    if #items == 0 then lines[#lines + 1] = L["Nothing a player would notice changed."] end
    return lines, items
end

---------------------------------------------------------------------------
-- 8123 Fixes the checks propose
---------------------------------------------------------------------------
local function ProposalKey(f) return ("%s:%d:%s"):format(tostring(f.check), f.idx or 0, FixText(f.fix)) end

-- The fixes the checks propose for a route: { { idx, text, evidence, fix,
-- check, key } }, those you skipped left out. Pure apart from the checks.
function SW.Proposals(guide, skipped, ctx)
    local out = {}
    for _, f in ipairs(E:CheckGuide(guide, ctx or {})) do
        if type(f.fix) == "table" and f.idx and guide.steps[f.idx] and next(f.fix) then
            local key = ProposalKey(f)
            if not (skipped and skipped[key]) then
                out[#out + 1] = { idx = f.idx, text = f.text, evidence = f.evidence or f.rule, fix = f.fix, check = f.check, key = key }
            end
        end
    end
    return out
end

-- Apply one proposal to the draft: the step is replaced by a changed copy
-- when the route still reads back and has no new problem. Returns true, or
-- false and why.
function SW.ApplyFix(guide, p)
    local s = guide.steps[p.idx]
    if not s then return false, L["That step isn't there any more."] end
    local copy = E:CopyRouteData(s)
    SC.SetFields(copy, p.fix)
    local trial = E:CopyRouteData(guide)
    trial.steps[p.idx] = copy
    local ok, err = E:ValidateRouteData(trial)
    if not ok then return false, L["The change would break it: %s"]:format(Clean(err)) end
    local worse = SW.Worse(SW.IssueCounts(guide), SW.IssueCounts(trial))
    if worse then return false, L["That change would add a problem to the route, so it wasn't made."] end
    local ED = Editor()
    if ED and ED.work == guide then Remember(ED) end
    guide.steps[p.idx] = copy
    if ED and ED.work == guide then Refresh(ED) end
    return true
end

SW.fixes = nil -- { guide, list, skipped }

-- Is draft a new copy of guide (a route that isn't yours)?
local function CopyNote(draft, guide)
    local ED = Editor()
    return ED and ED.work == draft and draft ~= guide and ED.copyOf ~= nil and ED.copyOf == guide.id
end

function SW.FixLines(guide, list)
    local lines = { Color("ffd966", Clean(guide.title or guide.id)), L["%d proposed fixes. Each one is only made when you apply it."]:format(#list), " " }
    for n, p in ipairs(list) do
        if n > SW.MAX_SHOWN then lines[#lines + 1] = L["...and %d more."]:format(#list - SW.MAX_SHOWN); break end
        lines[#lines + 1] = ("%d. %s"):format(n, Clean(p.text))
        lines[#lines + 1] = "     " .. Color("99ff99", L["Change: %s"]:format(FixText(p.fix)))
        if p.evidence then lines[#lines + 1] = "     " .. Color("999999", L["From: %s"]:format(Clean(p.evidence))) end
    end
    if #list == 0 then lines[#lines + 1] = L["The checks have no fixes to propose."] end
    return lines
end

function SW:FixesCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "undo" then
        -- The last fix taken back: the editor's undo, then the list again.
        local ED = Editor()
        local st = SW.fixes
        if not (ED and st and ED.work and ED.work == st.guide) then return Say(L["There's no fix to take back."]) end
        local ok, why = ED:Undo()
        if not ok then return Say(why) end
        if ED.Refresh then pcall(ED.Refresh) end
        st.list = SW.Proposals(st.guide, st.skipped)
        return Say(L["the last change to the draft is taken back. %d fixes left."]:format(#st.list))
    end
    if word == "apply" or word == "skip" then
        local st = SW.fixes
        local n = tonumber(arg)
        local p = st and n and st.list[n]
        if not p then return Say(L["There's no fix with that number. /ag studio fixes lists them."]) end
        if word == "skip" then
            st.skipped[p.key] = true
            st.list = SW.Proposals(st.guide, st.skipped)
            return Say(L["skipped. %d fixes left."]:format(#st.list))
        end
        local draft, err = SW.Draft(st.guide)
        if not draft then return Say(err) end
        if CopyNote(draft, st.guide) then Say(L["%s isn't yours, so the fix goes into your own copy of it, %s. The route itself is left as it is."]:format(Clean(st.guide.title or st.guide.id), Clean(draft.id))) end
        -- Worked out again on the draft: the step may have changed since.
        local found
        for _, q in ipairs(SW.Proposals(draft, st.skipped)) do if q.key == p.key then found = q end end
        if not found then return Say(L["That fix isn't needed any more."]) end
        local ok, why = SW.ApplyFix(draft, found)
        if not ok then return Say(why) end
        st.guide = draft
        st.list = SW.Proposals(draft, st.skipped)
        return Say(L["step %d changed in the draft (%s). Press Save to keep it; Undo in the editor takes it back. %d fixes left."]:format(found.idx, FixText(found.fix), #st.list))
    end
    local g = SP.FindRoute(rest)
    if not g then return Say(L["That route isn't loaded."]) end
    local skipped = (SW.fixes and SW.fixes.guide and SW.fixes.guide.id == g.id) and SW.fixes.skipped or {}
    local list = SW.Proposals(g, skipped)
    SW.fixes = { guide = g, list = list, skipped = skipped }
    SP.Show("AetherGuideStudioFixes", L["Proposed fixes"], { SW.FixLines(g, list) })
    if #list > 0 then Say(L["/ag studio fixes apply <n> makes one in the draft, skip <n> leaves it out, undo takes the last one back."]) end
    return list
end

---------------------------------------------------------------------------
-- 8125 Search and replace across your routes
---------------------------------------------------------------------------
-- "quest <id> => <id>" puts one quest in place of another everywhere it is
-- named (the steps and what they wait for). Batch edit gets it too.
do
    local parse, apply = SP.ParseChange, SP.ApplyChange
    if parse and apply and not SP.questReplaceHooked then
        SP.questReplaceHooked = true
        function SP.ParseChange(text)
            local a, b = Trim(text):match("^[Qq][Uu][Ee][Ss][Tt]%s+(%d+)%s*=>%s*(%d+)$")
            if a then
                a, b = tonumber(a), tonumber(b)
                if a == b or b <= 0 then return nil, L["Give two different quest IDs."] end
                return { kind = "quest", from = a, to = b }
            end
            return parse(text)
        end
        function SP.ApplyChange(guide, change)
            if change.kind ~= "quest" then return apply(guide, change) end
            local g = E:CopyRouteData(guide)
            local n = 0
            for _, s in ipairs(g.steps or {}) do
                if tonumber(s.questId) == change.from then s.questId = change.to; n = n + 1 end
                for _, k in ipairs({ "pre", "excl" }) do
                    if type(s[k]) == "table" then
                        for i, q in ipairs(s[k]) do if q == change.from then s[k][i] = change.to; n = n + 1 end end
                    end
                end
            end
            return g, n
        end
    end
end

-- Advanced author tools are shipped as three fixed, private Lua chunks.
-- Only literal source below is compiled. Imported text and command arguments
-- are passed to the resulting functions as data. Publish a group only after
-- every method is available, and release the source once it succeeds.
local function Defer(label, names, source)
    local function resolve(key, ...)
        if source then
            local compile = assert(loadstring or load, "DYNAMIC_COMPILER_UNAVAILABLE")
            local chunk = assert(compile(source, "@StudioWorkshop/" .. label))
            local methods = chunk(E, L, SP, SC, SW, Clean, Trim, Color, List, Say, GS, Editor, Remember, Refresh, SetOf)
            for _, name in ipairs(names) do assert(type(methods[name]) == "function", name) end
            for _, name in ipairs(names) do SW[name] = methods[name] end
            source = nil
        end
        return SW[key](...)
    end
    for _, name in ipairs(names) do
        local key = name
        SW[key] = function(...) return resolve(key, ...) end
    end
end
SW.order = nil

Defer("impact", { "ReplacePlan", "ReplaceLines", "ReplaceApply", "ReplaceUndo", "ReplaceCommand", "RoutesUsing", "Impact", "ImpactLines", "ImpactCommand" }, [===[
local E, L, SP, SC, SW, Clean, Trim, Color, List, Say, GS, Editor, Remember, Refresh, SetOf = ...
local Methods = {}
-- Is quest q known to the add-on's data or the game?
local function KnownQuest(q)
    if E.GuideQuestReference and E.GuideQuestReference[q] then return true end
    local t = E.QuestTitle and E:QuestTitle(q)
    return type(t) == "string" and t ~= ""
end

-- What a replace would do across your routes: the batch edit's plan (each
-- route checked: it must read back and get no new problem) with examples.
-- Returns rows, change, or nil and why.
function Methods.ReplacePlan(arg)
    local change, err = SP.ParseChange(arg:match("^[Qq][Uu][Ee][Ss][Tt]%s") and arg or ("replace " .. arg))
    if not change then return nil, err end
    if change.kind ~= "replace" and change.kind ~= "quest" then return nil, L["/ag studio replace <old words> => <new words>, or quest <id> => <id>"] end
    local ids = SP.OwnIds()
    if #ids == 0 then return nil, L["You have no routes of your own yet."] end
    local rows = SP.BatchPlan(ids, change)
    if change.kind == "quest" and not KnownQuest(change.to) then
        for _, r in ipairs(rows) do
            if r.ok then r.ok, r.why = false, L["Quest %d isn't in the quest data and the game doesn't know it."]:format(change.to) end
        end
    end
    -- Examples: the steps that change, before and after.
    for _, r in ipairs(rows) do
        local g = E:GetGuide(r.id)
        if r.ok and g and r.guide then
            r.examples = {}
            for i, s in ipairs(g.steps or {}) do
                local t = r.guide.steps[i]
                if t and #r.examples < 3 then
                    if change.kind == "replace" and (s.note or "") ~= (t.note or "") then
                        r.examples[#r.examples + 1] = L["step %d: %s  >  %s"]:format(i, Clean(s.note), Clean(t.note or ""))
                    elseif change.kind == "quest" and (s.questId ~= t.questId or SP.List(s.pre)[1] ~= SP.List(t.pre)[1]) then
                        r.examples[#r.examples + 1] = L["step %d: %s  >  %s"]:format(i, SP.Describe(s), SP.Describe(t))
                    end
                end
            end
        end
    end
    return rows, change
end

function Methods.ReplaceLines(rows, applied)
    local lines = SP.BatchLines(rows, applied)
    local out = {}
    for _, l in ipairs(lines) do out[#out + 1] = l end
    if not applied then
        out[#out + 1] = " "
        for _, r in ipairs(rows) do
            for _, ex in ipairs(r.examples or {}) do out[#out + 1] = Color("999999", ("%s, %s"):format(Clean(r.title), ex)) end
        end
    end
    return out
end

-- Replace across your routes: saved with the batch edit's undo and audit
-- trail (StudioPro.lua, 9033). Returns how many routes changed.
function Methods.ReplaceApply(rows, what) return SP.ApplyRows(rows, what, "replace") end

-- Take the last replace (or batch edit) back. Returns restored, left.
function Methods.ReplaceUndo() return SP.Rollback() end

function Methods:ReplaceCommand(rest)
    local arg = Trim(rest)
    local low = arg:lower()
    if low == "undo" then
        local done, left = SW.ReplaceUndo()
        if not done then return Say(L["There's no replace to take back."]) end
        Say(L["%d routes are back as they were."]:format(done))
        if left > 0 then Say(L["%d routes were changed again since, so they were left alone (/ag versions has their earlier versions)."]:format(left)) end
        return
    end
    local apply = low:match("^apply%s") ~= nil
    if apply then arg = Trim(arg:sub(6)) end
    if arg == "" then
        return Say(L["/ag studio replace <old words> => <new words>, or quest <id> => <id>, shows what would change; replace apply ... does it; replace undo takes it back."])
    end
    local rows, change = SW.ReplacePlan(arg)
    if not rows then return Say(change) end
    if apply then
        local n = SW.ReplaceApply(rows, arg)
        SP.Show("AetherGuideStudioReplace", L["Search and replace: done"], { SW.ReplaceLines(rows, true) })
        Say(L["%d routes changed. /ag studio replace undo takes it back."]:format(n))
        return rows
    end
    local lines, ok = SP.BatchLines(rows)
    SP.Show("AetherGuideStudioReplace", L["Search and replace: preview"], { SW.ReplaceLines(rows) })
    Say(L["%d routes would change. /ag studio replace apply %s does it."]:format(ok, arg))
    return rows
end

---------------------------------------------------------------------------
-- 8126 Impact: what depends on a step or quest
---------------------------------------------------------------------------
-- Routes that name quest q: { { id, title, steps = { i, ... } } }. From the
-- data layer when it has a list (E:GuidesUsing), else a scan of the loaded
-- routes (at most SW.SCAN_GUIDES).
function Methods.RoutesUsing(q, skipId)
    local out = {}
    if E.GuidesUsing then
        local ok, res = pcall(E.GuidesUsing, E, "quest", q)
        if ok and type(res) == "table" then
            for k, v in pairs(res) do
                local id = type(v) == "string" and v or (type(v) == "table" and (v.id or v.guideId)) or (type(k) == "string" and k) or nil
                local steps = type(v) == "table" and (v.steps or (v.idx and { v.idx })) or {}
                local g = id and E:GetGuide(id)
                if g and id ~= skipId then out[#out + 1] = { id = id, title = g.title or id, steps = steps } end
            end
            table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
            return out, true
        end
    end
    local ids = {}
    for id in pairs(E:GetAllGuides() or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    for n, id in ipairs(ids) do
        if n > SW.SCAN_GUIDES then break end
        local g = E:GetGuide(id)
        if id ~= skipId and g and type(g.steps) == "table" then
            local steps = {}
            for i, s in ipairs(g.steps) do
                if tonumber(s.questId) == q or SetOf(s.pre)[q] then steps[#steps + 1] = i end
            end
            if #steps > 0 then out[#out + 1] = { id = id, title = g.title or id, steps = steps } end
        end
    end
    return out, false
end

-- A step that does nothing in its place: the route keeps its numbering.
local function Blank(s)
    return { action = "TRAVEL", questId = 0, zoneMapId = s.zoneMapId, x = s.x, y = s.y, coordUnit = s.coordUnit, note = "" }
end

-- What depends on step i, or on quest q (what = { step = i } or { quest = q }):
-- { quest, steps (its steps here), waiting (steps here that wait for it),
--   breaks (what would go wrong without it), routes (other routes naming
--   the quest), leadsHere (routes that go on into this one), published }.
function Methods.Impact(guide, what)
    local steps = guide.steps or {}
    local res = { steps = {}, waiting = {}, breaks = {}, routes = {}, leadsHere = {} }
    local q = what.quest and tonumber(what.quest)
    if what.step then
        local s = steps[what.step]
        if not s then return nil, L["There's no step %d."]:format(tonumber(what.step) or 0) end
        q = tonumber(s.questId) or 0
        if q <= 0 then q = nil end
    end
    res.quest = q
    local trial = E:CopyRouteData(guide)
    for i, s in ipairs(steps) do
        local mine = (what.step and i == what.step) or (q and not what.step and tonumber(s.questId) == q)
        if q and tonumber(s.questId) == q then res.steps[#res.steps + 1] = i end
        if mine then trial.steps[i] = Blank(s) end
        if q and SetOf(s.pre)[q] then res.waiting[#res.waiting + 1] = i end
    end
    local G = GS()
    if G and G.RouteIssues then
        local before = {}
        for _, p in ipairs(G.RouteIssues(guide, true)) do before[p.text] = true end
        for _, p in ipairs(G.RouteIssues(trial, true)) do
            if not before[p.text] then res.breaks[#res.breaks + 1] = p.text end
        end
    end
    if q then res.routes, res.fromData = SW.RoutesUsing(q, guide.id) end
    for id, g in pairs(E:GetAllGuides() or {}) do
        if g.nextGuideId == guide.id and id ~= guide.id then res.leadsHere[#res.leadsHere + 1] = id end
    end
    table.sort(res.leadsHere)
    local pub = SP.Published()[guide.id]
    res.published = type(pub) == "table" and tonumber(pub.revision) or nil
    return res
end

local function Nums(list)
    local t = {}
    for _, n in ipairs(list) do t[#t + 1] = tostring(n) end
    return table.concat(t, ", ")
end

function Methods.ImpactLines(guide, what, res)
    local head = what.step and L["Step %d of %s"]:format(what.step, Clean(guide.title or guide.id))
        or L["%s in %s"]:format(SP.QuestName(res.quest), Clean(guide.title or guide.id))
    local lines = { Color("ffd966", head), " " }
    if res.quest then
        lines[#lines + 1] = L["%s: steps %s here."]:format(SP.QuestName(res.quest), Nums(res.steps))
        lines[#lines + 1] = #res.waiting > 0 and L["Steps that wait for it: %s."]:format(Nums(res.waiting)) or L["No step waits for it."]
    end
    if #res.breaks > 0 then
        lines[#lines + 1] = Color("ff7777", what.step and L["Without this step:"] or L["Without this quest:"])
        for _, t in ipairs(res.breaks) do lines[#lines + 1] = "  " .. Color("ff7777", t) end
    else
        lines[#lines + 1] = Color("66ff99", L["Nothing else in this route breaks without it."])
    end
    if res.quest then
        lines[#lines + 1] = " "
        lines[#lines + 1] = L["Other routes with this quest: %d"]:format(#res.routes)
        for k, r in ipairs(res.routes) do
            if k > 15 then lines[#lines + 1] = L["...and %d more."]:format(#res.routes - 15); break end
            lines[#lines + 1] = "  " .. (#r.steps > 0 and L["%s (steps %s)"]:format(Clean(r.title), Nums(r.steps)) or Clean(r.title))
        end
    end
    if #res.leadsHere > 0 then lines[#lines + 1] = L["Routes that go on into this one: %s"]:format(Clean(table.concat(res.leadsHere, ", "))) end
    if res.published then lines[#lines + 1] = L["Published as revision %d: people with that text keep it until you publish again."]:format(res.published) end
    return lines
end

function Methods:ImpactCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    local what, routeArg
    if word == "quest" then
        local q, r = arg:match("^(%d+)%s*(.-)$")
        if not q then return Say(L["/ag studio impact [step <n> || quest <id>] [route]"]) end
        what, routeArg = { quest = tonumber(q) }, r
    elseif word == "step" then
        local n, r = arg:match("^(%d+)%s*(.-)$")
        if not n then return Say(L["/ag studio impact [step <n> || quest <id>] [route]"]) end
        what, routeArg = { step = tonumber(n) }, r
    else
        routeArg = rest
    end
    local g, isDraft = SP.FindRoute(routeArg)
    if not g then return Say(L["That route isn't loaded."]) end
    if not what then
        local ED = Editor()
        local idx = isDraft and ED and ED.sel
        if not idx then
            local _, i, cur = E:GetActiveStep()
            if cur == g then idx = i end
        end
        if not idx then return Say(L["/ag studio impact [step <n> || quest <id>] [route]"]) end
        what = { step = idx }
    end
    local res, err = SW.Impact(g, what)
    if not res then return Say(err) end
    SP.Show("AetherGuideStudioImpact", L["What depends on it"], { SW.ImpactLines(g, what, res) })
    return res
end


return Methods
]===])

Defer("simulation", { "Play", "Players", "Regress", "RegressLines", "OrderPlans", "AcceptOrder", "OrderLines", "OptimizeCommand" }, [===[
local E, L, SP, SC, SW, Clean, Trim, Color, List, Say, GS, Editor, Remember, Refresh, SetOf = ...
local Methods = {}
---------------------------------------------------------------------------
-- 8127 Before and after: both versions played through
---------------------------------------------------------------------------
-- Play a route through as one test player, with the test run's rules (the
-- same as /ag tryroute and the scenarios). Returns { reached, quests,
-- length, yards, total, keys, handed }: steps reached, quests handed in, the
-- walking between steps on the same map (yards when every map's size is
-- known), and (9.0, 9035) which steps were reached (by what makes two steps
-- the same step, GuideStudio's StepKey: a list) and which quests were
-- handed in (a sorted list). Pure apart from the quest data.
function Methods.Play(guide, sc)
    local G = GS()
    local sim = G.NewSim(E:CopyRouteData(guide), { faction = sc and sc.faction, class = sc and sc.class, race = sc and sc.race })
    if sc and SP.ApplyScenario then SP.ApplyScenario(sim, sc) end
    local res = { reached = 0, quests = 0, length = 0, yards = true, total = #(guide.steps or {}), keys = {}, handed = {} }
    local handed, prev = {}, nil
    local guard = 0
    while sim.idx and guard <= res.total do
        guard = guard + 1
        local i = sim.idx
        local s = sim.guide.steps[i]
        res.reached = res.reached + 1
        res.keys[#res.keys + 1] = G.StepKey(s)
        local q = tonumber(s.questId) or 0
        if s.action == "TURNIN" and q > 0 and not handed[q] and (sim.taken[q] or sim.done[q]) then
            handed[q] = true
            res.quests = res.quests + 1
            res.handed[#res.handed + 1] = q
        end
        if SP.Place(s) then
            local d, yards
            if prev then d, yards = SC.Leg(prev, s) end
            if d then
                res.length = res.length + d
                if not yards then res.yards = false end
            end
            prev = s
        end
        local after = G.SimNext(sim)
        if after and after <= i then break end
    end
    table.sort(res.handed)
    return res
end

-- The test players (9.0, 9035): your saved scenarios, else players made
-- from the two versions alone, never from who you are, so the check gives
-- the same answer for anyone who runs it: each side the routes are for,
-- then (on the first side) each class and race they name, then each path
-- after the first. Same order every time.
function Methods.Players(ga, gb)
    local saved = SP.Scenarios and SP.Scenarios() or {}
    local out = {}
    if #saved > 0 then
        for i = 1, math.min(#saved, SW.MAX_SCENARIOS) do out[#out + 1] = saved[i] end
        return out
    end
    local G = GS()
    local sides, seenSide = {}, {}
    for _, g in ipairs({ gb, ga }) do
        local f = g.faction
        if (f == "Alliance" or f == "Horde") and not seenSide[f] then seenSide[f] = true; sides[#sides + 1] = f end
    end
    if #sides == 0 then sides = { "Alliance", "Horde" } end
    local seen = {}
    local function add(sc)
        local k = ("%s:%s:%s:%s"):format(tostring(sc.faction), tostring(sc.class), tostring(sc.race), tostring(sc.paths[1]))
        if seen[k] or #out >= SW.MAX_SCENARIOS then return end
        seen[k] = true
        local label = G.WhoTag({ faction = sc.faction, class = sc.class, race = sc.race }) or L["Anyone"]
        if sc.paths[1] then
            local _, _, o = G.FindOption(gb, sc.paths[1])
            if not o then _, _, o = G.FindOption(ga, sc.paths[1]) end
            label = L["%s, path %s"]:format(label, tostring(o and o.text or sc.paths[1]))
        end
        sc.name = label
        out[#out + 1] = sc
    end
    for _, side in ipairs(sides) do add({ faction = side, done = {}, paths = {} }) end
    local base = sides[1]
    for _, g in ipairs({ gb, ga }) do
        for _, st in ipairs(g.steps or {}) do
            for _, c in ipairs(List(st.class)) do add({ faction = base, class = c, done = {}, paths = {} }) end
            for _, r in ipairs(List(st.race)) do add({ faction = base, race = r, done = {}, paths = {} }) end
        end
    end
    for _, g in ipairs({ gb, ga }) do
        for _, c in ipairs(g.choices or {}) do
            for i = 2, #(c.options or {}) do add({ faction = base, done = {}, paths = { c.options[i].id } }) end
        end
    end
    return out
end

-- Steps in a that b has fewer of (by StepKey, counted). Pure.
local function Fewer(a, b)
    local nb = {}
    for _, k in ipairs(b) do nb[k] = (nb[k] or 0) + 1 end
    local out = {}
    for _, k in ipairs(a) do
        if (nb[k] or 0) > 0 then nb[k] = nb[k] - 1 else out[#out + 1] = k end
    end
    return out
end
local function Missing(a, b)
    local inB = {}
    for _, q in ipairs(b) do inB[q] = true end
    local out = {}
    for _, q in ipairs(a) do if not inB[q] then out[#out + 1] = q end end
    return out
end

-- Both versions side by side: { players = { { name, before, after, lost,
-- gained, lostSteps, gainedSteps } }, before/after = { unreachable,
-- stalled, score, blockers }, checks = { { label, before, after } },
-- changed = { { player, kind, text } }, digest, worse = bool }. lost and
-- gained are quests a player no longer hands in or hands in now; lostSteps
-- and gainedSteps the steps they no longer reach or reach now. The digest
-- is the outcome as one text: the same versions give the same digest on
-- any computer, for any character (9.0, 9035).
function Methods.Regress(ga, gb, players)
    local G = GS()
    local res = { players = {}, checks = {}, changed = {}, worse = false }
    local stepName = {}
    for _, g in ipairs({ ga, gb }) do
        for _, st in ipairs(g.steps or {}) do
            local k = G.StepKey(st)
            if not stepName[k] then stepName[k] = SP.Describe(st) end
        end
    end
    local digest = {}
    for _, sc in ipairs(players or SW.Players(ga, gb)) do
        local a, b = SW.Play(ga, sc), SW.Play(gb, sc)
        local p = { name = sc.name, before = a, after = b, lost = Missing(a.handed, b.handed), gained = Missing(b.handed, a.handed),
            lostSteps = Fewer(a.keys, b.keys), gainedSteps = Fewer(b.keys, a.keys) }
        res.players[#res.players + 1] = p
        if b.reached < a.reached or b.quests < a.quests or #p.lost > 0 then res.worse = true end
        for _, q in ipairs(p.lost) do
            res.changed[#res.changed + 1] = { player = sc.name, kind = "questLost", text = L["%s no longer hands in %s."]:format(Clean(sc.name), SP.QuestName(q)) }
        end
        for _, q in ipairs(p.gained) do
            res.changed[#res.changed + 1] = { player = sc.name, kind = "questGained", text = L["%s hands in %s now."]:format(Clean(sc.name), SP.QuestName(q)) }
        end
        for _, k in ipairs(p.lostSteps) do
            res.changed[#res.changed + 1] = { player = sc.name, kind = "stepLost", text = L["%s no longer gets the step %s."]:format(Clean(sc.name), stepName[k] or k) }
        end
        for _, k in ipairs(p.gainedSteps) do
            res.changed[#res.changed + 1] = { player = sc.name, kind = "stepGained", text = L["%s gets the step %s now."]:format(Clean(sc.name), stepName[k] or k) }
        end
        digest[#digest + 1] = ("%s|%d>%d|%d>%d|%s>%s|%s>%s"):format(tostring(sc.name), a.reached, b.reached, a.quests, b.quests,
            table.concat(a.handed, ","), table.concat(b.handed, ","), table.concat(a.keys, ","), table.concat(b.keys, ","))
    end
    local function side(g)
        local sim = G.Simulate(g)
        local findings = E:CheckGuide(g, {})
        local blockers = 0
        for _, f in ipairs(findings) do if f.severity >= 3 then blockers = blockers + 1 end end
        return { unreachable = #sim.unreachable, stalled = #sim.stalled, score = E:GuideScore(g, findings), blockers = blockers, findings = findings }
    end
    res.before, res.after = side(ga), side(gb)
    if res.after.unreachable > res.before.unreachable or res.after.stalled > res.before.stalled or res.after.blockers > res.before.blockers then
        res.worse = true
    end
    local count = function(list)
        local t = {}
        for _, f in ipairs(list) do t[f.check] = (t[f.check] or 0) + 1 end
        return t
    end
    local ca, cb = count(res.before.findings), count(res.after.findings)
    for _, c in ipairs(E:GuideChecks()) do
        if (ca[c.id] or 0) ~= (cb[c.id] or 0) then
            res.checks[#res.checks + 1] = { label = c.label, before = ca[c.id] or 0, after = cb[c.id] or 0 }
            digest[#digest + 1] = ("check %s %d>%d"):format(tostring(c.id), ca[c.id] or 0, cb[c.id] or 0)
        end
    end
    digest[#digest + 1] = ("route %d>%d %d>%d %d>%d %s>%s"):format(res.before.unreachable, res.after.unreachable, res.before.stalled,
        res.after.stalled, res.before.blockers, res.after.blockers, tostring(res.before.score), tostring(res.after.score))
    res.digest = table.concat(digest, "\n")
    return res
end

local function Arrow(a, b, fmt, more)
    local text = fmt(a) .. " > " .. fmt(b)
    if a == b then return text end
    local better = (b > a) == (more ~= false)
    return Color(better and "66ff99" or "ff7777", text)
end

function Methods.RegressLines(ga, gb, res)
    res = res or SW.Regress(ga, gb)
    local lines = {
        Color("ffd966", L["%s, then %s"]:format(Clean(ga.title or ga.id), Clean(gb.title or gb.id))),
        res.worse and Color("ff7777", L["The new version is worse for someone: see below."]) or Color("66ff99", L["Nobody loses steps or quests in the new version."]),
        " ",
    }
    local n = tostring
    local function len(p) return SC.LengthText(p.length, p.yards) end
    if #(res.changed or {}) > 0 then
        lines[#lines + 1] = Color("ffd966", L["What turns out differently (%d)"]:format(#res.changed))
        for i, c in ipairs(res.changed) do
            if i > SW.MAX_SHOWN then lines[#lines + 1] = "  " .. L["...and %d more."]:format(#res.changed - SW.MAX_SHOWN); break end
            local bad = c.kind == "questLost" or c.kind == "stepLost"
            lines[#lines + 1] = "  " .. Color(bad and "ff7777" or "66ff99", c.text)
        end
        lines[#lines + 1] = " "
    elseif res.changed then
        lines[#lines + 1] = L["Every test player gets the same steps and quests in both versions."]
        lines[#lines + 1] = " "
    end
    for _, p in ipairs(res.players) do
        lines[#lines + 1] = Color("ffd966", Clean(p.name))
        lines[#lines + 1] = "  " .. L["Steps reached: %s"]:format(Arrow(p.before.reached, p.after.reached, n))
        lines[#lines + 1] = "  " .. L["Quests handed in: %s"]:format(Arrow(p.before.quests, p.after.quests, n))
        lines[#lines + 1] = "  " .. L["Walking on the same map: %s"]:format(Arrow(p.before.length, p.after.length,
            function(v) return len({ length = v, yards = p.before.yards and p.after.yards }) end, false))
    end
    lines[#lines + 1] = " "
    lines[#lines + 1] = L["Steps no one reaches: %s"]:format(Arrow(res.before.unreachable, res.after.unreachable, n, false))
    lines[#lines + 1] = L["Steps skipped on some paths: %s"]:format(Arrow(res.before.stalled, res.after.stalled, n, false))
    lines[#lines + 1] = L["Things that stop publishing: %s"]:format(Arrow(res.before.blockers, res.after.blockers, n, false))
    lines[#lines + 1] = L["Score: %s"]:format(Arrow(res.before.score, res.after.score, n))
    for _, c in ipairs(res.checks) do
        lines[#lines + 1] = "  " .. L["%s: %s"]:format(Clean(c.label), Arrow(c.before, c.after, n, false))
    end
    lines[#lines + 1] = " "
    lines[#lines + 1] = Color("999999", L["Walking is straight lines between steps; flights, boats and the quest work aren't in it."])
    return lines
end

---------------------------------------------------------------------------
-- 8128 Route order: shorter orders to accept or reject
---------------------------------------------------------------------------
-- Shorter orders for a route, each checked: the route must read back and
-- get no new problem. { { first, last, order, saving, yards, ok, why } }.
function Methods.OrderPlans(guide)
    local out = {}
    local before = SW.IssueCounts(guide)
    for _, p in ipairs(SC.HubPlans(guide)) do
        local trial = E:CopyRouteData(guide)
        for k, idx in ipairs(p.order) do trial.steps[p.first + k - 1] = E:CopyRouteData(guide.steps[idx]) end
        local ok, err = E:ValidateRouteData(trial)
        p.ok = ok and true or false
        if not ok then p.why = L["The change would break it: %s"]:format(Clean(err))
        elseif SW.Worse(before, SW.IssueCounts(trial)) then p.ok, p.why = false, L["That order would add a problem to the route."] end
        local sig = {}
        for i = p.first, p.last do sig[#sig + 1] = E:StepContentFingerprint(guide.steps[i]) end
        p.sig = table.concat(sig, ",")
        out[#out + 1] = p
    end
    return out
end

-- Put the steps of plan p in its order, in the draft. Returns true, or
-- false and why.
function Methods.AcceptOrder(guide, p)
    local sig = {}
    for i = p.first, p.last do
        if not guide.steps[i] then return false, L["The steps changed since: look again with /ag studio optimize."] end
        sig[#sig + 1] = E:StepContentFingerprint(guide.steps[i])
    end
    if table.concat(sig, ",") ~= p.sig then return false, L["The steps changed since: look again with /ag studio optimize."] end
    if not p.ok then return false, p.why end
    local ED = Editor()
    if ED and ED.work == guide then Remember(ED) end
    local old = {}
    for i = p.first, p.last do old[i] = guide.steps[i] end
    for k, idx in ipairs(p.order) do guide.steps[p.first + k - 1] = old[idx] end
    if ED and ED.work == guide then Refresh(ED) end
    return true
end


function Methods.OrderLines(guide, st)
    local lines = { Color("ffd966", Clean(guide.title or guide.id)),
        L["%d shorter orders. Each one changes the draft only when you accept it."]:format(#st.plans), " " }
    for n, p in ipairs(st.plans) do
        if n > SW.MAX_SHOWN then break end
        local order = {}
        for _, i in ipairs(p.order) do order[#order + 1] = tostring(i) end
        local text = L["%d. Steps %d-%d in the order %s: about %s less."]:format(n, p.first, p.last, table.concat(order, ", "), SC.LengthText(p.saving, p.yards))
        local state = st.state[n]
        if state == "accepted" then lines[#lines + 1] = Color("66ff99", text .. " " .. L["(accepted)"])
        elseif state == "rejected" then lines[#lines + 1] = Color("999999", text .. " " .. L["(rejected)"])
        elseif not p.ok then lines[#lines + 1] = Color("ff7777", text .. " " .. Clean(p.why))
        else lines[#lines + 1] = text end
    end
    if #st.plans == 0 then lines[#lines + 1] = L["No shorter orders found: the quest hubs are in a good order already."] end
    lines[#lines + 1] = " "
    lines[#lines + 1] = Color("999999", L["Straight lines between the steps' places: check terrain and quest order yourself."])
    return lines
end

function Methods:OptimizeCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    local st = SW.order
    if word == "accept" or word == "reject" then
        local n = tonumber(arg)
        local p = st and n and st.plans[n]
        if not p then return Say(L["There's no order with that number. /ag studio optimize lists them."]) end
        if st.state[n] then return Say(L["You've decided on that one already."]) end
        if word == "reject" then st.state[n] = "rejected"; return Say(L["rejected."]) end
        local draft, err = SW.Draft(st.guide)
        if not draft then return Say(err) end
        local ok, why = SW.AcceptOrder(draft, p)
        if not ok then return Say(why) end
        st.state[n], st.guide = "accepted", draft
        return Say(L["steps %d-%d reordered in the draft. Press Save to keep it; Undo in the editor takes it back."]:format(p.first, p.last))
    end
    local g = SP.FindRoute(rest)
    if not g then return Say(L["That route isn't loaded."]) end
    SW.order = { guide = g, plans = SW.OrderPlans(g), state = {} }
    SP.Show("AetherGuideStudioOptimize", L["Shorter route orders"], { SW.OrderLines(g, SW.order) })
    if #SW.order.plans > 0 then Say(L["/ag studio optimize accept <n> or reject <n>."]) end
    return SW.order
end


return Methods
]===])

Defer("board", { "Conflicts", "ConflictLines", "ConflictsCommand", "BoardRow", "Board", "BoardLines" }, [===[
local E, L, SP, SC, SW, Clean, Trim, Color, List, Say, GS, Editor, Remember, Refresh, SetOf = ...
local Methods = {}
---------------------------------------------------------------------------
-- 8129 Reference conflicts
---------------------------------------------------------------------------
local KIND_NAMES = { quest = L["Quest"], npc = L["NPC"], item = L["Item"], spell = L["Spell"], object = L["Object"], place = L["Place"],
    zone = L["Zone"], recipe = L["Recipe"], faction = L["Faction"] }

local function Value(v)
    if type(v) == "number" then return v % 1 == 0 and tostring(v) or ("%.1f"):format(v) end
    if type(v) == "table" then
        local t = {}
        for _, x in ipairs(v) do t[#t + 1] = tostring(x) end
        return table.concat(t, ", ")
    end
    return Clean(v)
end

-- What our sources disagree about in these routes: { { kind, id, name,
-- routes = { titles }, fields = { { field, values = { { source, value,
-- trust } } } } } }. With E:EntityConflicts (the data layer's own list),
-- "all" lists every conflict it knows.
function Methods.Conflicts(guides, all)
    local out = {}
    if not E.Entity or #E:EntitySources() == 0 then return out, false end
    local wanted = {}
    if all and E.EntityConflicts then
        local ok, list = pcall(E.EntityConflicts, E)
        if ok and type(list) == "table" then
            for _, c in ipairs(list) do
                if type(c) == "table" and c.kind and c.id then wanted[#wanted + 1] = { kind = c.kind, id = c.id, routes = {} } end
            end
        end
    end
    local byKey = {}
    for _, w in ipairs(wanted) do byKey[w.kind .. ":" .. tostring(w.id)] = w end
    for _, g in ipairs(guides) do
        for _, en in ipairs(SC.Entities(g)) do
            local k = en.kind .. ":" .. en.id
            local w = byKey[k]
            if not w then w = { kind = en.kind, id = en.id, routes = {} }; byKey[k] = w; wanted[#wanted + 1] = w end
            w.routes[#w.routes + 1] = Clean(g.title or g.id)
        end
    end
    for _, w in ipairs(wanted) do
        local r = E:Entity(w.kind, w.id)
        if r and next(r.conflicts) then
            local item = { kind = w.kind, id = w.id, name = r.name, routes = w.routes, fields = {}, confidence = r.confidence }
            local fields = {}
            for f in pairs(r.conflicts) do fields[#fields + 1] = f end
            table.sort(fields)
            for _, f in ipairs(fields) do
                local values = {}
                for _, v in ipairs(r.sources[f] or {}) do values[#values + 1] = { source = v.source, value = v.value, trust = v.trust } end
                table.sort(values, function(a, b) return a.trust > b.trust end)
                item.fields[#item.fields + 1] = { field = f, values = values }
            end
            out[#out + 1] = item
        end
    end
    return out, true
end

function Methods.ConflictLines(list, any)
    local lines = {}
    if not any then
        return { L["No reference data sources are loaded, so there is nothing to compare."] }
    end
    lines[#lines + 1] = L["%d records where our sources disagree."]:format(#list)
    lines[#lines + 1] = Color("999999", L["The value from the most trusted source is used. Check in game which one is right."])
    lines[#lines + 1] = " "
    for k, c in ipairs(list) do
        if k > SW.MAX_SHOWN then lines[#lines + 1] = L["...and %d more."]:format(#list - SW.MAX_SHOWN); break end
        lines[#lines + 1] = Color("ffd966", ("%s %s %s (%s)"):format(KIND_NAMES[c.kind] or c.kind, tostring(c.id), c.name and Clean(c.name) or "", E:ConfidenceLabel(c.confidence)))
        for _, f in ipairs(c.fields) do
            local says = {}
            for _, v in ipairs(f.values) do says[#says + 1] = L["%s says %s"]:format(Clean(v.source), Value(v.value)) end
            lines[#lines + 1] = "  " .. ("%s: %s"):format(f.field, table.concat(says, "; "))
        end
        if #c.routes > 0 then lines[#lines + 1] = "  " .. Color("999999", L["In: %s"]:format(table.concat(c.routes, ", "))) end
    end
    return lines
end

function Methods:ConflictsCommand(rest)
    local arg = Trim(rest)
    local guides = {}
    local all = arg:lower() == "all"
    if all then
        for _, id in ipairs(SP.OwnIds()) do guides[#guides + 1] = E:GetGuide(id) end
        local ED = Editor()
        if ED and ED.work then guides[#guides + 1] = ED.work end
    else
        local g = SP.FindRoute(arg)
        if not g then return Say(L["That route isn't loaded."]) end
        guides[1] = g
    end
    local list, any = SW.Conflicts(guides, all)
    SP.Show("AetherGuideStudioConflicts", L["Reference conflicts"], { SW.ConflictLines(list, any) })
    return list
end

---------------------------------------------------------------------------
-- 8130 Author dashboard
---------------------------------------------------------------------------
-- One row per route: { id, title, score, errors, warnings, notes,
-- conflicts, ready, blockers, revision, changed, draft }.
function Methods.BoardRow(g, draft, light)
    local findings = E:CheckGuide(g, {})
    local row = { id = g.id, title = g.title or g.id, score = E:GuideScore(g, findings), errors = 0, warnings = 0, notes = 0, conflicts = 0, draft = draft }
    for _, f in ipairs(findings) do
        if f.check == "studio.conflicts" then row.conflicts = row.conflicts + 1 end
        if f.severity >= 3 then row.errors = row.errors + 1 elseif f.severity == 2 then row.warnings = row.warnings + 1 else row.notes = row.notes + 1 end
    end
    if SP.PublishCheck and not light then
        local blockers = SP.PublishCheck(g)
        row.blockers = #blockers
        row.ready = #blockers == 0
    else
        -- light: from the quick checks only (the home page's line).
        row.blockers, row.ready = row.errors, row.errors == 0
    end
    local pub = SP.Published()[g.id]
    if type(pub) == "table" then
        row.revision = tonumber(pub.revision)
        local hash = SP.ContentHash and SP.ContentHash(g)
        row.changed = hash ~= nil and hash ~= pub.hash
    end
    return row
end

function Methods.Board(light)
    local rows = {}
    local ED = Editor()
    local seen = {}
    if ED and ED.work and ED.dirty then
        rows[#rows + 1] = SW.BoardRow(ED.work, true, light)
        seen[ED.originalId or ED.work.id] = true
    end
    for _, id in ipairs(SP.OwnIds()) do
        if #rows >= SW.MAX_BOARD then break end
        local g = E:GetGuide(id)
        if g and not seen[id] then rows[#rows + 1] = SW.BoardRow(g, false, light) end
    end
    table.sort(rows, function(a, b)
        if (a.draft and true or false) ~= (b.draft and true or false) then return a.draft and true or false end
        if a.ready ~= b.ready then return not a.ready end
        if a.score ~= b.score then return a.score < b.score end
        return tostring(a.title) < tostring(b.title)
    end)
    local sum = { routes = #rows, ready = 0, work = 0 }
    for _, r in ipairs(rows) do
        if r.ready and r.errors == 0 then sum.ready = sum.ready + 1 else sum.work = sum.work + 1 end
    end
    return rows, sum
end

function Methods.BoardLines(rows, sum)
    if not rows then rows, sum = SW.Board() end
    local lines = { Color("ffd966", L["Your routes"]),
        L["%d routes: %d ready to publish, %d need work."]:format(sum.routes, sum.ready, sum.work), " " }
    for _, r in ipairs(rows) do
        local color = r.errors > 0 and "ff7777" or (r.warnings > 0 and "ffd966" or "66ff99")
        local title = r.draft and L["%s (not saved)"]:format(Clean(r.title)) or Clean(r.title)
        lines[#lines + 1] = Color(color, L["%s: score %d"]:format(title, r.score))
        lines[#lines + 1] = "  " .. L["%d to fix, %d warnings, %d notes, %d reference conflicts"]:format(r.errors, r.warnings, r.notes, r.conflicts)
        local pub
        if r.ready then pub = L["Ready to publish."] else pub = L["Not ready: %d things stop publishing."]:format(r.blockers or 0) end
        if r.revision then
            pub = pub .. " " .. (r.changed and L["Revision %d published, changed since."]:format(r.revision) or L["Revision %d published."]:format(r.revision))
        end
        lines[#lines + 1] = "  " .. pub
    end
    if #rows == 0 then lines[#lines + 1] = L["You have no routes of your own yet. /ag edit starts one."] end
    lines[#lines + 1] = " "
    lines[#lines + 1] = Color("999999", L["/ag studio score <route> shows why; fixes proposes changes; publish shares it."])
    return lines
end

return Methods
]===])


-- The home page's Route studio panel gets a line for the dashboard.
do
    local items = SP.Items
    if items and not SP.boardHooked then
        SP.boardHooked = true
        function SP.Items()
            local out = items()
            if #SP.OwnIds() == 0 then return out end
            local now = SP.Now()
            local c = SW.boardSummary
            if not c or now - c.at > SW.BOARD_AGE then
                local ok, _, sum = pcall(SW.Board, true)
                c = { at = now, sum = ok and sum or nil }
                SW.boardSummary = c
            end
            if c.sum then
                table.insert(out, 1, { icon = SP.ICON, text = L["Your routes: %d ready, %d need work"]:format(c.sum.ready, c.sum.work),
                    tip = function() return L["Author dashboard"], { { text = L["Click to see each route's score and what to fix."], color = "muted" } } end,
                    click = function() SW.boardSummary = nil; SW:BoardCommand() end })
            end
            return out
        end
    end
end

function SW:BoardCommand()
    local rows, sum = SW.Board()
    SP.Show("AetherGuideStudioBoard", L["Author dashboard"], { SW.BoardLines(rows, sum) })
    return rows, sum
end

---------------------------------------------------------------------------
-- /ag studio: the new words
---------------------------------------------------------------------------
local HELP = {
    L["/ag studio board: your routes, their scores and what's ready to publish"],
    L["/ag studio score [route]: the route's score and what costs it points"],
    L["/ag studio rules: your rules for every route (add, remove, off, on, apply)"],
    L["/ag studio fixes [route]: fixes the checks propose (apply <n>, skip <n>, undo)"],
    L["/ag studio changes [<route> to <route> || version <n>]: what changed for a player"],
    L["/ag studio regress [like changes]: both versions played through"],
    L["/ag studio replace <old> => <new>: across all your routes (apply, undo)"],
    L["/ag studio impact [step <n> || quest <id>]: what depends on it"],
    L["/ag studio optimize [route]: shorter quest hub orders (accept <n>, reject <n>)"],
    L["/ag studio conflicts [route || all]: where our sources disagree"],
}
for _, h in ipairs(HELP) do SP.HELP[#SP.HELP + 1] = h end

local function Pair(arg)
    local a, b = SP.DiffPair(arg)
    if not a then Say(b) end
    return a, b
end

SW.WORDS = {
    score = function(arg)
        local g, isDraft = SP.FindRoute(arg)
        if not g then return Say(L["That route isn't loaded."]) end
        -- Your own routes are also played through every way (pack routes are big).
        local res = E:GuideScoreBreakdown(g, { full = isDraft or SP.IsOwn(g.id), loadNPC = true })
        return SP.Show("AetherGuideStudioScore", L["Route score"], { SC.ScoreLines(g, res) })
    end,
    rules = function(arg) return SC:RulesCommand(arg) end,
    rule = function(arg) return SC:RulesCommand(arg) end,
    fixes = function(arg) return SW:FixesCommand(arg) end,
    fix = function(arg) return SW:FixesCommand(arg) end,
    changes = function(arg)
        local a, b = Pair(arg)
        if a then return SP.Show("AetherGuideStudioChanges", L["What changed"], { (SW.MeaningLines(a, b)) }) end
    end,
    regress = function(arg)
        local a, b = Pair(arg)
        if a then return SP.Show("AetherGuideStudioRegress", L["Before and after"], { SW.RegressLines(a, b) }) end
    end,
    replace = function(arg) return SW:ReplaceCommand(arg) end,
    impact = function(arg) return SW:ImpactCommand(arg) end,
    optimize = function(arg) return SW:OptimizeCommand(arg) end,
    conflicts = function(arg) return SW:ConflictsCommand(arg) end,
    board = function() return SW:BoardCommand() end,
    dashboard = function() return SW:BoardCommand() end,
}

do
    local command = SP.Command
    if command and not SP.workshopHooked then
        SP.workshopHooked = true
        function SP:Command(rest)
            local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
            local fn = SW.WORDS[(word or ""):lower()]
            if fn then return fn(arg) end
            return command(self, rest)
        end
    end
end
