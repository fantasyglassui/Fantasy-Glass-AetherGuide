-- AetherGuide/StudioChecks.lua
-- Route studio for authors (8.0 phase 13), first part: one set of guide
-- checks for everything that judges a route.
--   Shared checks         the studio's own checks (route order and paths from
--                         GuideStudio, the reference check from StudioPublish,
--                         the quest data from GuideQuality, the hub order from
--                         GuideOptimization) are registered with the 8.0 data
--                         layer (E:RegisterGuideCheck), so the score, the fix
--                         proposals, the author dashboard and the before and
--                         after check all run the same ones.
--   Quality score (8124)  E:GuideScoreBreakdown(guide): the overall score from
--                         E:GuideScore, one per area (clarity, dependencies,
--                         route efficiency, references, your rules) and one per
--                         check. /ag studio score [route].
--   Your rules (8121)     /ag studio rules: rules you write once for every
--                         route ("a vendor stop before a long trip", "warn on
--                         elites below level 20", ...). The checks use them,
--                         and routes the studio makes (templates, quest
--                         chains) get them applied. Saved per account,
--                         at most SC.MAX_RULES.
-- The rest (what changed, fixes, search and replace, impact, the before and
-- after check, route order, reference conflicts and the dashboard) is in
-- StudioWorkshop.lua.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = E.StudioPro
if not (SP and E.RegisterGuideCheck) then return end
local Clean, Trim, List = SP.Clean, SP.Trim, SP.List

local SC = {}
E.StudioChecks = SC

SC.MAX_RULES = 30         -- rules kept per account
SC.MAX_FINDINGS = 40      -- findings one check gives for one route
SC.LONG_NOTE = 220        -- a note longer than this is hard to read while playing
SC.HUB_SAVING = 40        -- yards a hub reorder must save to be worth saying
SC.HUB_SAVING_UNITS = 3   -- the same in map units, for maps we have no size for
SC.LEVEL_GAP = 2          -- a quest this far above the route's levels is flagged
SC.PLACE_GAP = 3          -- map units between a step and the quest data's spot

local function GS() return E.GuideStudio end
local function Q() return E.GuideQuality end

---------------------------------------------------------------------------
-- Distances: yards when the map's size is known, map units otherwise.
---------------------------------------------------------------------------
-- The length of the walk from step a to step b on the same map: number and
-- whether it is in yards (true) or map units (false). nil between maps or
-- for steps with no place. Pure apart from the map sizes.
function SC.Leg(a, b)
    local ma, xa, ya = SP.Place(a)
    local mb, xb, yb = SP.Place(b)
    if not ma or not mb or ma ~= mb then return nil end
    local dim = E.GuideMapDimensions and E.GuideMapDimensions[ma]
    if dim then
        return math.sqrt(((xa - xb) / 100 * dim[1]) ^ 2 + ((ya - yb) / 100 * dim[2]) ^ 2), true
    end
    return math.sqrt((xa - xb) ^ 2 + (ya - yb) ^ 2), false
end

-- "120 yards" or "12 map units".
function SC.LengthText(n, yards)
    if yards then return L["%d yards"]:format(math.floor(n + 0.5)) end
    return L["%d map units"]:format(math.floor(n + 0.5))
end

---------------------------------------------------------------------------
-- Areas: what part of the score a check counts in.
---------------------------------------------------------------------------
SC.AREAS = { "clarity", "dependencies", "efficiency", "references", "rules" }
SC.AREA_NAMES = { clarity = L["Clarity"], dependencies = L["Quest order"], efficiency = L["Route length"],
    references = L["References"], rules = L["Your rules"] }

local function add(out, f)
    if #out < SC.MAX_FINDINGS then out[#out + 1] = f end
end

local function Register(id, fn, info)
    E:RegisterGuideCheck(id, fn, info)
end
SC.Register = Register

---------------------------------------------------------------------------
-- Route order and paths (GuideStudio's route check)
---------------------------------------------------------------------------
SC.ROUTE_SEVERITY = { self = 3, cycle = 3, later = 3, endless = 3, nextLoop = 3, never = 2, stalled = 2,
    branch = 2, unknown = 2, empty = 2, emptyPath = 1 }

Register("studio.route", function(guide, ctx)
    local G = GS()
    local out = {}
    if not (G and G.RouteIssues) then return out end
    -- The quest each prerequisite problem is about, for the fix.
    local quests = {}
    for _, p in ipairs(G.PreIssues(guide)) do
        local k = p.kind .. ":" .. tostring(p.step)
        quests[k] = quests[k] or {}
        table.insert(quests[k], p.quest)
    end
    local steps = guide.steps or {}
    -- Playing every way through only when asked (ctx.full): it's slow on big routes.
    for _, p in ipairs(G.RouteIssues(guide, not ctx.full)) do
        local f = { idx = p.step > 0 and p.step or nil, severity = SC.ROUTE_SEVERITY[p.kind] or 2, text = p.text,
            kind = p.kind, evidence = L["The route's own steps."] }
        local list = quests[p.kind .. ":" .. tostring(p.step)]
        local q = list and table.remove(list, 1)
        local s = f.idx and steps[f.idx]
        -- A prerequisite nothing knows, or the step's own quest: take it off the step.
        if q and s and type(s.pre) == "table" and (p.kind == "unknown" or p.kind == "self") then
            local keep = {}
            for _, x in ipairs(s.pre) do if x ~= q then keep[#keep + 1] = x end end
            f.fix = { pre = #keep > 0 and keep or false }
            f.evidence = p.kind == "unknown" and L["Neither the route nor the quest data knows that quest."]
                or L["A step can't wait for its own quest."]
        end
        add(out, f)
    end
    return out
end, { label = L["Route order and paths"], weight = 1.5, area = "dependencies" })

---------------------------------------------------------------------------
-- References (StudioPublish's reference check)
---------------------------------------------------------------------------
Register("studio.refs", function(guide, ctx)
    local out = {}
    if not SP.Inspect then return out end
    local res = SP.Inspect(guide, { loadNPC = ctx.loadNPC })
    for _, m in ipairs(res.missing) do
        add(out, { idx = (m.step or 0) > 0 and m.step or nil, severity = (m.kind == "map" or m.kind == "route") and 3 or 2,
            text = m.text, evidence = L["The add-on's data and the game."] })
    end
    -- Of what can't be checked here, only a place at the map's corner is
    -- about the route itself (the rest waits for data or the game's cache).
    for _, m in ipairs(res.unconfirmed) do
        if m.kind == "map" then add(out, { idx = (m.step or 0) > 0 and m.step or nil, severity = 1, text = m.text }) end
    end
    return out
end, { label = L["What the route names"], weight = 1, area = "references" })

---------------------------------------------------------------------------
-- Clarity: steps a player can follow without guessing
---------------------------------------------------------------------------
local QUEST_ACTIONS = { ACCEPT = true, COMPLETE = true, TURNIN = true }
local NO_PLACE_OK = { HEARTH = true, GRIND = true, FLY = true, EQUIP = true, CHECKLIST = true, SKILL_TARGET = true,
    LEARN_RECIPE = true, ENCHANT = true, CRAFT = true, EVENT_WAIT = true, REPUTATION = true }

Register("studio.clarity", function(guide)
    local out = {}
    for i, s in ipairs(guide.steps or {}) do
        local q = tonumber(s.questId) or 0
        local hasNote = (type(s.note) == "string" and s.note ~= "") or s.noteTpl ~= nil
        if QUEST_ACTIONS[s.action] and q <= 0 then
            add(out, { idx = i, severity = 3, text = L["Step %d is a quest step without a quest ID."]:format(i) })
        end
        if not SP.Place(s) and not s.gameWaypoint and not NO_PLACE_OK[s.action] then
            add(out, { idx = i, severity = 2, text = L["Step %d has no place, so the arrow can't point anywhere."]:format(i) })
        end
        if type(s.note) == "string" and #s.note > SC.LONG_NOTE then
            add(out, { idx = i, severity = 1, text = L["Step %d has a long note: it's hard to read while playing."]:format(i) })
        end
        if q <= 0 and not hasNote and not s.itemId and not s.skillName and (s.action == "TRAVEL" or s.action == "COMPLETE" or s.action == "BUY") then
            add(out, { idx = i, severity = 1, text = L["Step %d says what to do but not why: add a note."]:format(i) })
        end
    end
    return out
end, { label = L["Clear steps"], weight = 1, area = "clarity" })

---------------------------------------------------------------------------
-- Quest data (GuideQuality's reference): side, level, taken twice
---------------------------------------------------------------------------
local function Reference(q)
    local G = Q()
    return G and G.Reference and G:Reference(q) or nil
end
local SIDES = { A = "Alliance", H = "Horde" }

-- Two steps that one player could both meet.
local function SameWho(a, b)
    for _, f in ipairs({ "faction", "class", "race", "choice" }) do
        if a[f] ~= nil or b[f] ~= nil then return false end
    end
    return true
end

Register("studio.data", function(guide)
    local out = {}
    local seen = {}
    for i, s in ipairs(guide.steps or {}) do
        local q = tonumber(s.questId) or 0
        local ref = q > 0 and Reference(q)
        if ref and s.action == "ACCEPT" then
            -- QuestieDB settles the side where it gives the quest one (from
            -- its races or its givers; 9.0 line 04). Where QuestieDB hasn't
            -- got the quest, or gives it to both sides, the reference's side
            -- against the route's own source is a place the data disagree,
            -- to confirm in game.
            local G = Q()
            local qdb, asked = nil, false
            if G and G.Questie then qdb, asked = G:Questie(q, true) end
            local side = SIDES[(qdb and qdb.side) or ref.side or ""]
            if side and s.faction == nil then
                if guide.faction == "Both" then
                    add(out, { idx = i, severity = 1, text = L["Step %d: the quest data lists %s for one side only."]:format(i, SP.QuestName(q)),
                        evidence = L["The add-on's quest data."], fix = { faction = side } })
                elseif guide.faction and guide.faction ~= side then
                    local disputed = asked and not (qdb and qdb.side)
                    add(out, { idx = i, severity = disputed and 2 or 3, confirm = disputed or nil,
                        text = L["Step %d: the quest data lists %s for the other side."]:format(i, SP.QuestName(q)),
                        evidence = L["The add-on's quest data."] })
                end
            end
            local top = tonumber(guide.maxLevel)
            if ref.level and top and ref.level > top + SC.LEVEL_GAP then
                add(out, { idx = i, severity = 2, text = L["Step %d: %s is level %d, above this route's levels."]:format(i, SP.QuestName(q), ref.level),
                    evidence = L["The add-on's quest data."] })
            end
        end
        if q > 0 and (s.action == "ACCEPT" or s.action == "TURNIN") then
            local k = s.action .. ":" .. q
            local before = seen[k]
            if before and SameWho(guide.steps[before], s) then
                add(out, { idx = i, severity = 2, text = L["Step %d does what step %d already did (%s)."]:format(i, before, SP.QuestName(q)) })
            end
            seen[k] = seen[k] or i
        end
    end
    return out
end, { label = L["Quest data"], weight = 1, area = "dependencies" })

---------------------------------------------------------------------------
-- Places: a step far from where the quest data puts its NPC
---------------------------------------------------------------------------
-- The spot the data knows for a step: { map, x, y, name, source } or nil.
-- The quest point data first, then an NPC record from the data layer.
function SC.KnownSpot(s)
    local q = tonumber(s.questId) or 0
    local p = q > 0 and E.GuidePointReference and E.GuidePointReference[q .. ":" .. tostring(s.action)]
    if type(p) == "table" and tonumber(p[1]) and tonumber(p[2]) and tonumber(p[3]) then
        return { map = p[1], x = p[2], y = p[3], name = p[5], source = L["The add-on's quest point data"] }
    end
    local npc = tonumber(s.npcId)
    if npc and E.Entity then
        local r = E:Entity("npc", npc)
        if r and tonumber(r.map) and tonumber(r.x) and tonumber(r.y) and r.verified and not (r.conflicts.x or r.conflicts.y or r.conflicts.map) then
            return { map = r.map, x = r.x, y = r.y, name = r.name, source = L["Reference data (%s)"]:format(E:ConfidenceLabel(r.confidence)) }
        end
    end
end

Register("studio.place", function(guide)
    local out = {}
    for i, s in ipairs(guide.steps or {}) do
        local spot = (s.action == "ACCEPT" or s.action == "TURNIN") and SC.KnownSpot(s)
        if spot then
            local m, x, y = SP.Place(s)
            local scale = s.coordUnit == "normalized" and 0.01 or 1
            local who = spot.name and Clean(spot.name) or L["the quest giver"]
            if m and m == spot.map then
                local d = math.sqrt((x - spot.x) ^ 2 + (y - spot.y) ^ 2)
                if d > SC.PLACE_GAP then
                    add(out, { idx = i, severity = 2, text = L["Step %d is %d map units from where the data puts %s."]:format(i, math.floor(d + 0.5), who),
                        evidence = spot.source, fix = { x = spot.x * scale, y = spot.y * scale } })
                end
            elseif not m and not s.gameWaypoint then
                add(out, { idx = i, severity = 1, text = L["Step %d has no place; the data puts %s on map %d."]:format(i, who, spot.map),
                    evidence = spot.source, fix = { zoneMapId = spot.map, x = spot.x * scale, y = spot.y * scale } })
            end
        end
    end
    return out
end, { label = L["Places"], weight = 1, area = "references" })

---------------------------------------------------------------------------
-- Route length: quest hubs taken in a longer order than needed
-- (GuideOptimization's search, on the route's own map spots)
---------------------------------------------------------------------------
local HUB_FIELDS = { action = true, questId = true, zoneMapId = true, x = true, y = true, coordUnit = true, note = true,
    noteTpl = true, stepId = true, minLevel = true, radius = true, npcId = true, npcName = true }

local function HubStep(s)
    if not (s and (s.action == "ACCEPT" or s.action == "TURNIN") and (tonumber(s.questId) or 0) > 0) then return false end
    if s.optional or not SP.Place(s) then return false end
    for k, v in pairs(s) do if not HUB_FIELDS[k] and v ~= nil then return false end end
    return true
end

-- A point for GuideOptimization's search: yards when the map's size is
-- known, else map units (the same for every point of one map).
local function Point(s)
    local m, x, y = SP.Place(s)
    if not m then return nil end
    local dim = E.GuideMapDimensions and E.GuideMapDimensions[m]
    if dim then return { map = m, x = x / 100 * dim[1], y = y / 100 * dim[2], yards = true } end
    return { map = m, x = x, y = y, yards = false }
end

-- Shorter orders for the route's quest hubs: { { first, last, order,
-- saving, yards } }. A hub is a run of 2-6 pick-ups (or hand-ins) on one
-- map with nothing else on the steps; the steps before and after it stay
-- where they are. Pure apart from the map sizes.
function SC.HubPlans(guide)
    local O = E.GuideOptimization
    local out = {}
    if not (O and O.Optimize) then return out end
    local steps = guide.steps or {}
    local i = 2
    while i < #steps do
        local a = steps[i]
        if HubStep(a) then
            local p = Point(a)
            local entries, seen = {}, {}
            local j = i
            while j <= math.min(#steps - 1, i + 5) do
                local s = steps[j]
                local q = Point(s)
                if not HubStep(s) or s.action ~= a.action or not q or q.map ~= p.map or seen[s.questId] then break end
                seen[s.questId] = true
                entries[#entries + 1] = { index = j, point = q, quest = s.questId }
                j = j + 1
            end
            local entry, exit = Point(steps[i - 1]), Point(steps[entries[#entries].index + 1])
            if #entries >= 2 and entry and exit then
                local plan = O:Optimize(entries, entry, exit)
                local need = p.yards and SC.HUB_SAVING or SC.HUB_SAVING_UNITS
                if plan and plan.saving >= need then
                    out[#out + 1] = { first = plan.first, last = plan.last, order = plan.order, saving = plan.saving, yards = p.yards }
                end
            end
            i = math.max(i + 1, j)
        else
            i = i + 1
        end
    end
    return out
end

Register("studio.length", function(guide)
    local out = {}
    for _, p in ipairs(SC.HubPlans(guide)) do
        local order = {}
        for _, n in ipairs(p.order) do order[#order + 1] = tostring(n) end
        add(out, { idx = p.first, severity = 1, plan = p,
            text = L["Steps %d-%d are shorter in the order %s (about %s less)."]:format(p.first, p.last, table.concat(order, ", "), SC.LengthText(p.saving, p.yards)),
            evidence = L["Straight lines between the steps' places."] })
    end
    -- Back and forth: a map left for one or two steps and come back to.
    local steps = guide.steps or {}
    local runs = {}
    local last
    for i, s in ipairs(steps) do
        local m = SP.Place(s)
        if m then
            if not last or last.map ~= m then last = { map = m, first = i, last = i }; runs[#runs + 1] = last
            else last.last = i end
        end
    end
    for k = 2, #runs - 1 do
        local r = runs[k]
        if runs[k - 1].map == runs[k + 1].map and r.last - r.first <= 1 and steps[runs[k + 1].first].action ~= "HEARTH" then
            add(out, { idx = r.first, severity = 1,
                text = L["Steps %d-%d leave the map for a moment and come back: could they go with the others there?"]:format(r.first, r.last) })
        end
    end
    return out
end, { label = L["Route length"], weight = 0.5, area = "efficiency" })

---------------------------------------------------------------------------
-- Reference conflicts (the data layer's entities)
---------------------------------------------------------------------------
-- The entities a route names: { { kind, id, step } }, each once.
function SC.Entities(guide)
    local out, seen = {}, {}
    local function one(kind, id, i)
        id = tonumber(id)
        if not id or id <= 0 then return end
        local k = kind .. ":" .. id
        if seen[k] then return end
        seen[k] = true
        out[#out + 1] = { kind = kind, id = id, step = i }
    end
    for i, s in ipairs(guide.steps or {}) do
        one("quest", s.questId, i)
        one("npc", s.npcId, i)
        one("item", s.itemId, i)
    end
    return out
end

Register("studio.conflicts", function(guide)
    local out = {}
    if not E.Entity or #E:EntitySources() == 0 then return out end
    for _, en in ipairs(SC.Entities(guide)) do
        local r = E:Entity(en.kind, en.id)
        if r and next(r.conflicts) then
            local fields = {}
            for f in pairs(r.conflicts) do fields[#fields + 1] = f end
            table.sort(fields)
            add(out, { idx = en.step, severity = 1, conflict = { kind = en.kind, id = en.id },
                text = L["Step %d: our sources disagree about %s (%s)."]:format(en.step, Clean(r.name or (en.kind .. " " .. en.id)), table.concat(fields, ", ")),
                evidence = L["/ag studio conflicts lists what each source says."] })
        end
    end
    return out
end, { label = L["Reference conflicts"], weight = 0.5, area = "references" })

---------------------------------------------------------------------------
-- 8121 Your rules
---------------------------------------------------------------------------
-- Each kind: what the value is, a check, and (some) a change routes the
-- studio makes get.
SC.RULES = {
    vendor = { value = "steps", default = 10, label = L["A vendor stop in the %d steps before a long trip"] },
    elite = { value = "level", default = 20, label = L["Warn on elite quests below level %d"] },
    notes = { label = L["Every step has a note"] },
    walk = { value = "length", default = 800, label = L["Warn on a walk longer than %d yards between two steps"] },
    word = { value = "text", label = L["Notes never say \"%s\""] },
    levels = { value = "levels", default = 2, label = L["Quests at most %d levels above the route"] },
}
SC.RULE_ORDER = { "vendor", "elite", "notes", "walk", "word", "levels" }
local TRIP = { FLY = true, HEARTH = true }
local VENDOR_WORDS = { "vendor", "repair", "restock", "sell" }

function SC.Rules()
    local s = SP.Store()
    if type(s.rules) ~= "table" then s.rules = {} end
    for i = #s.rules, 1, -1 do
        local r = s.rules[i]
        if type(r) ~= "table" or not SC.RULES[r.kind] then table.remove(s.rules, i) end
    end
    return s.rules
end

function SC.RuleText(r)
    local def = SC.RULES[r.kind]
    if not def then return tostring(r.kind) end
    local text = def.value and def.label:format(def.value == "text" and Clean(r.value) or (tonumber(r.value) or def.default)) or def.label
    if r.off then text = text .. " " .. L["(off)"] end
    return text
end

-- "vendor 8", "elite 20", "notes", "walk 600", "word click", "levels 3".
-- Returns the rule or nil and why. Pure.
function SC.ParseRule(text)
    local kind, arg = Trim(text):match("^(%S+)%s*(.-)$")
    kind = (kind or ""):lower()
    local def = SC.RULES[kind]
    if not def then return nil, L["Rules: vendor <steps>, elite <level>, notes, walk <length>, word <text>, levels <n>."] end
    local r = { kind = kind }
    if def.value == "text" then
        arg = Trim(arg):gsub("[|\r\n]", " ")
        if arg == "" then return nil, L["Give the word."] end
        r.value = arg:sub(1, 40)
    elseif def.value then
        local n = arg == "" and def.default or tonumber(arg)
        if not n or n < 0 or n > 100000 then return nil, L["Give a number."] end
        r.value = n
    end
    return r
end

function SC.AddRule(r)
    local list = SC.Rules()
    for _, x in ipairs(list) do
        if x.kind == r.kind and x.value == r.value then return false, L["You have that rule already."] end
    end
    if #list >= SC.MAX_RULES then return false, L["You have %d rules, the most kept."]:format(SC.MAX_RULES) end
    list[#list + 1] = r
    return true
end

local function NoteSays(s, words)
    local n = type(s.note) == "string" and s.note:lower() or ""
    for _, w in ipairs(words) do if n:find(w, 1, true) then return true end end
    return false
end

-- A step's level for the elite rule: its own, the quest data's, the route's.
local function StepLevel(s, guide)
    local lvl = tonumber(s.minLevel) or tonumber(s.level)
    if not lvl and (tonumber(s.questId) or 0) > 0 then
        local ref = Reference(s.questId)
        lvl = ref and ref.level
        if not lvl and E.QuestLevel then lvl = E:QuestLevel(s.questId) end
    end
    return lvl or tonumber(guide.minLevel)
end
local function Elite(s) return s.elite == true or (tonumber(s.groupSize) or 1) > 1 end

-- What one rule finds in a route.
function SC.RuleFindings(r, guide)
    local out = {}
    local steps = guide.steps or {}
    if r.kind == "vendor" then
        local n = tonumber(r.value) or 10
        for i, s in ipairs(steps) do
            if TRIP[s.action] and not NoteSays(s, VENDOR_WORDS) then
                local ok = false
                for j = math.max(1, i - n), i - 1 do
                    if steps[j].action == "BUY" or NoteSays(steps[j], VENDOR_WORDS) then ok = true; break end
                end
                if not ok then
                    out[#out + 1] = { idx = i, severity = 2, text = L["Step %d starts a long trip with no vendor stop in the %d steps before."]:format(i, n),
                        fix = { note = SC.VendorNote(s) } }
                end
            end
        end
    elseif r.kind == "elite" then
        local lvl = tonumber(r.value) or 20
        for i, s in ipairs(steps) do
            local at = StepLevel(s, guide)
            if Elite(s) and at and at < lvl and not s.warn then
                out[#out + 1] = { idx = i, severity = 2, text = L["Step %d is an elite quest at level %d, below %d."]:format(i, at, lvl),
                    fix = { warn = L["Elite: bring a group."] } }
            end
        end
    elseif r.kind == "notes" then
        for i, s in ipairs(steps) do
            if not ((type(s.note) == "string" and s.note ~= "") or s.noteTpl) then
                out[#out + 1] = { idx = i, severity = 1, text = L["Step %d has no note."]:format(i) }
            end
        end
    elseif r.kind == "walk" then
        local most = tonumber(r.value) or 800
        for i = 2, #steps do
            local d, yards = SC.Leg(steps[i - 1], steps[i])
            if d and yards and d > most then
                out[#out + 1] = { idx = i, severity = 1, text = L["Step %d is a walk of %s from the step before."]:format(i, SC.LengthText(d, true)) }
            end
        end
    elseif r.kind == "word" then
        local w = tostring(r.value or ""):lower()
        for i, s in ipairs(steps) do
            if w ~= "" and type(s.note) == "string" and s.note:lower():find(w, 1, true) then
                out[#out + 1] = { idx = i, severity = 1, text = L["Step %d's note says \"%s\"."]:format(i, Clean(r.value)) }
            end
        end
    elseif r.kind == "levels" then
        local gap, top = tonumber(r.value) or 2, tonumber(guide.maxLevel)
        for i, s in ipairs(steps) do
            local q = tonumber(s.questId) or 0
            local ref = s.action == "ACCEPT" and q > 0 and Reference(q)
            if ref and ref.level and top and ref.level > top + gap then
                out[#out + 1] = { idx = i, severity = 2, text = L["Step %d: %s is level %d, above this route's levels."]:format(i, SP.QuestName(q), ref.level),
                    evidence = L["The add-on's quest data."] }
            end
        end
    end
    for _, f in ipairs(out) do f.rule = SC.RuleText(r) end
    return out
end

function SC.VendorNote(s)
    local first = L["Sell, repair and restock first."]
    local note = type(s.note) == "string" and s.note or ""
    if note:find(first, 1, true) then return note end
    return note ~= "" and (first .. " " .. note) or first
end

Register("studio.rules", function(guide, ctx)
    local out = {}
    for _, r in ipairs(ctx.rules or SC.Rules()) do
        if not r.off then
            for _, f in ipairs(SC.RuleFindings(r, guide)) do add(out, f) end
        end
    end
    return out
end, { label = L["Your rules"], weight = 1, area = "rules" })

-- Put a fix's fields on a step: false takes a field off.
function SC.SetFields(s, fix)
    for k, v in pairs(fix) do
        if v == false then s[k] = nil else s[k] = v end
    end
end

-- Apply your rules to a route the studio makes: what a rule can add (a
-- vendor reminder on a trip, a warning on an elite quest) is added; nothing
-- is moved or taken away. Returns the changes as text. Also for other
-- route makers: E:ApplyGuideRules(guide).
function SC.Apply(guide, rules)
    local changes = {}
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return changes end
    for _, r in ipairs(rules or SC.Rules()) do
        if not r.off then
            for _, f in ipairs(SC.RuleFindings(r, guide)) do
                local s = f.idx and guide.steps[f.idx]
                if s and f.fix then
                    SC.SetFields(s, f.fix)
                    changes[#changes + 1] = L["Step %d: %s"]:format(f.idx, SC.RuleText(r))
                end
            end
        end
    end
    return changes
end
function E:ApplyGuideRules(guide, rules) return SC.Apply(guide, rules) end

-- Routes the studio makes get your rules.
do
    local fromTemplate = SP.FromTemplate
    if fromTemplate and not SP.rulesHooked then
        SP.rulesHooked = true
        function SP.FromTemplate(...)
            local g, err = fromTemplate(...)
            if type(g) == "table" then SC.Apply(g) end
            return g, err
        end
        local addChain = SP.AddChain
        function SP.AddChain(guide, q)
            local added, err = addChain(guide, q)
            if added then SC.Apply(guide) end
            return added, err
        end
    end
end

function SC:RulesCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    local list = SC.Rules()
    if word == "add" then
        local r, err = SC.ParseRule(arg)
        if not r then return SP.Say(err) end
        local ok, why = SC.AddRule(r)
        if not ok then return SP.Say(why) end
        return SP.Say(L["rule added: %s."]:format(SC.RuleText(r)))
    elseif word == "remove" or word == "delete" or word == "off" or word == "on" then
        local n = tonumber(arg)
        local r = n and list[n]
        if not r then return SP.Say(L["There's no rule with that number."]) end
        if word == "off" then r.off = true
        elseif word == "on" then r.off = nil
        else table.remove(list, n) end
        return SP.Say(L["rules: %d."]:format(#list))
    elseif word == "apply" then
        local g, isDraft = SP.FindRoute(arg)
        if not (g and isDraft) then return SP.Say(L["Open a route in the editor first (/ag edit): rules are applied to the draft."]) end
        local changes = SC.Apply(g)
        local ED = E.RouteEditor
        if #changes > 0 and ED then ED.dirty = true; if ED.Refresh then pcall(ED.Refresh) end end
        if #changes == 0 then return SP.Say(L["your rules have nothing to add to this route."]) end
        SP.Say(L["added to the draft (press Save to keep it):"])
        for i, c in ipairs(changes) do
            if i > 10 then AetherGuide.Out("  " .. L["...and %d more."]:format(#changes - 10)); break end
            AetherGuide.Out("  " .. c)
        end
        return
    end
    if #list == 0 then
        SP.Say(L["no rules yet."])
    else
        SP.Say(L["your rules (the checks use them, and routes the studio makes get them):"])
        for i, r in ipairs(list) do AetherGuide.Out(("  %d. %s"):format(i, SC.RuleText(r))) end
    end
    SP.Say(L["/ag studio rules add <rule>, remove <n>, off <n>, on <n>, apply. Rules: vendor <steps>, elite <level>, notes, walk <length>, word <text>, levels <n>."])
end

---------------------------------------------------------------------------
-- 8124 Quality score
---------------------------------------------------------------------------
local function CheckInfo(id)
    local Leg = E.DataLayer
    local c = Leg and Leg.checks and Leg.checks[id]
    return c and c.info or {}
end
SC.CheckInfo = CheckInfo

-- The route's score, one per area and one per check:
-- { score, findings, areas = { { id, name, score, count } },
--   checks = { { id, label, area, score, count, worst } } }.
-- ctx as for E:CheckGuide (full also plays every way through the route).
function E:GuideScoreBreakdown(guide, ctx, findings)
    findings = findings or self:CheckGuide(guide, ctx)
    local res = { score = self:GuideScore(guide, findings), findings = findings, areas = {}, checks = {} }
    local byCheck, byArea = {}, {}
    for _, f in ipairs(findings) do
        byCheck[f.check] = byCheck[f.check] or {}
        table.insert(byCheck[f.check], f)
        local area = CheckInfo(f.check).area or "clarity"
        byArea[area] = byArea[area] or {}
        table.insert(byArea[area], f)
    end
    for _, c in ipairs(self:GuideChecks()) do
        local list = byCheck[c.id] or {}
        local worst = 0
        for _, f in ipairs(list) do worst = math.max(worst, f.severity) end
        res.checks[#res.checks + 1] = { id = c.id, label = c.label, area = CheckInfo(c.id).area or "clarity",
            score = self:GuideScore(guide, list), count = #list, worst = worst }
    end
    for _, a in ipairs(SC.AREAS) do
        local list = byArea[a] or {}
        res.areas[#res.areas + 1] = { id = a, name = SC.AREA_NAMES[a], score = self:GuideScore(guide, list), count = #list }
    end
    return res
end

SC.SEVERITY_COLOR = { "999999", "ffd966", "ff7777" }

function SC.ScoreLines(guide, res)
    res = res or E:GuideScoreBreakdown(guide)
    local lines = {
        SP.Color("ffd966", Clean(guide.title or guide.id)),
        L["Score: %d of 100"]:format(res.score),
        " ",
    }
    for _, a in ipairs(res.areas) do
        if a.count > 0 or a.id ~= "rules" then
            lines[#lines + 1] = L["%s: %d (%d things to look at)"]:format(a.name, a.score, a.count)
        end
    end
    lines[#lines + 1] = " "
    for _, c in ipairs(res.checks) do
        if c.count > 0 then
            lines[#lines + 1] = SP.Color(SC.SEVERITY_COLOR[c.worst] or "999999", L["%s: %d (%d)"]:format(Clean(c.label), c.score, c.count))
        end
    end
    lines[#lines + 1] = " "
    for k, f in ipairs(res.findings) do
        if k > 60 then lines[#lines + 1] = L["...and %d more."]:format(#res.findings - 60); break end
        lines[#lines + 1] = SP.Color(SC.SEVERITY_COLOR[f.severity] or "999999", Clean(f.text))
    end
    if #res.findings == 0 then lines[#lines + 1] = L["Nothing to look at."] end
    return lines
end
