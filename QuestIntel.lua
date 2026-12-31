-- AetherGuide/QuestIntel.lua
-- Quest intelligence (6.0), the shared part and three features:
--   * Quest relationship explorer (6009): what a quest needs first, what it
--     opens and the chain it's in, from the quest reference
--     (GuideQuestReference: level|faction|quests needed first) and the
--     route's own links. /ag links [quest]. QuestChains.lua's chain map falls
--     back on the reference when no pack or route knows the chain.
--   * Quest opportunity radar (6012): quests you can take right now from
--     quest givers near you (the NPC reference: who starts what, and where),
--     on one list: /ag radar, a row on the dashboard's home and a line on the
--     side panel.
--   * Hidden quest discovery (6010): the ones of those your route doesn't
--     use, with why they may be worth it (a reward upgrade, quests it opens,
--     right level, near your next steps). /ag hidden, and a line under the
--     step when one is close.
-- Nothing here is recorded: the lists come from the add-on's data and the
-- game's own quest state. The NPC data loads only when one of these is used.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QI = {}
E.QuestIntel = QI

QI.SHOW = 8            -- quests a list shows in chat
QI.CACHE_SECONDS = 5   -- the radar is worked out at most this often
QI.MAX_CHAIN = 40
QI.IGNORE_CAP = 200

E:RegisterSetting({
    key = "questRadar", section = "quests", default = true,
    label = L["Quests near you"],
    tooltip = L["List the quests you can take now from quest givers near you, on the dashboard and the side panel. /ag radar lists them."],
})
E:RegisterSetting({
    key = "questRadarRange", section = "quests", default = 400,
    label = L["Quests near you: how far"],
    tooltip = L["How far from you a quest giver can be to count as near."],
    choices = { { value = 200, label = L["200 yards"] }, { value = 400, label = L["400 yards"] },
                { value = 800, label = L["800 yards"] }, { value = 0, label = L["The whole map"] } },
})
E:RegisterSetting({
    key = "hiddenQuests", section = "quests", default = true,
    label = L["Quests your route leaves out"],
    tooltip = L["Under the step, point out a quest near you that your route doesn't use when its reward is an upgrade or it opens more quests. /ag hidden lists them all and why."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end

local function PlayerLevel()
    return math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0)
end
local function PlayerSide()
    local f = Plain(UnitFactionGroup and UnitFactionGroup("player"))
    return f == "Horde" and "H" or f == "Alliance" and "A" or nil
end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function OnQuest(q)
    return C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) and true or false
end
function QI.Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end

---------------------------------------------------------------------------
-- The quest reference (pure)
---------------------------------------------------------------------------

-- { level, side ("A", "H" or nil for both), pre = { quest ids needed first } } or nil.
function QI.Ref(q, ref)
    local raw
    if not ref and E.QuestReferenceValue then raw=E.QuestReferenceValue(tonumber(q))
    else
        ref=ref or E.GuideQuestReference
        raw=ref and ref[tonumber(q) or 0]
    end
    if type(raw) ~= "string" then return nil end
    local level, side, pre = raw:match("^(%d*)|([^|]*)|(.*)$")
    if not level then return nil end
    local out = { level = tonumber(level), side = (side == "A" or side == "H") and side or nil, pre = {} }
    for p in pre:gmatch("%d+") do out.pre[#out.pre + 1] = tonumber(p) end
    return out
end

-- A single prerequisite query for the tracker. Reject impossible matches
-- without allocating a decoded record for each pickup. Let Ref handle
-- exact tokens, signed IDs, and extension-supplied references.
local builtInRef = QI.Ref
function QI.Requires(q, prior, token)
    if QI.Ref == builtInRef and E.QuestReferenceValue and token then
        local raw = E.QuestReferenceValue(tonumber(q))
        if type(raw) ~= "string" or not raw:find(token, 1, true) then return false end
    end
    local entry = QI.Ref and QI.Ref(q)
    if entry and entry.pre then
        for _, p in ipairs(entry.pre) do if p == prior then return true end end
    end
    return false
end

-- Every quest's followers: { [quest] = { quests that need it first } }. Pure.
function QI.BuildOpens(ref)
    local out = {}
    for q, raw in pairs(ref or {}) do
        if type(raw) == "string" then
            local pre = raw:match("^[^|]*|[^|]*|(.*)$")
            for p in (pre or ""):gmatch("%d+") do
                p = tonumber(p)
                out[p] = out[p] or {}
                table.insert(out[p], q)
            end
        end
    end
    for _, list in pairs(out) do table.sort(list) end
    return out
end

local opens, opensFrom
function QI:Opens(q)
    local ref = E.GuideQuestReference
    if not opens or opensFrom ~= ref then opens, opensFrom = QI.BuildOpens(ref), ref end
    return opens[tonumber(q) or 0] or {}
end

-- A chain from the reference alone: back through single prerequisites to
-- the start, then on while exactly one quest follows. { quests } or nil.
function QI:ReferenceChain(q, ref)
    q = tonumber(q)
    if not q or not QI.Ref(q, ref) then return nil end
    local back, seen = {}, { [q] = true }
    local cur = q
    for _ = 1, QI.MAX_CHAIN do
        local r = QI.Ref(cur, ref)
        if not r or #r.pre ~= 1 or seen[r.pre[1]] or not QI.Ref(r.pre[1], ref) then break end
        cur = r.pre[1]
        seen[cur] = true
        table.insert(back, 1, cur)
    end
    local list = back
    list[#list + 1] = q
    cur = q
    local all = ref and QI.BuildOpens(ref)
    while #list < QI.MAX_CHAIN do
        local nx
        if all then nx = all[cur] or {} else nx = self:Opens(cur) end
        if #nx ~= 1 or seen[nx[1]] then break end
        cur = nx[1]
        seen[cur] = true
        list[#list + 1] = cur
    end
    if #list < 2 then return nil end
    return { quests = list, fromReference = true }
end

---------------------------------------------------------------------------
-- How quests link (6009)
---------------------------------------------------------------------------

-- The route's own links for a quest: its pickup's `pre`, and the pickups
-- that need it. Returns needs, opens (lists of ids).
function QI.RouteLinks(guide, q)
    local needs, opensList = {}, {}
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return needs, opensList end
    for _, s in ipairs(guide.steps) do
        if s.action == "ACCEPT" and type(s.pre) == "table" then
            if tonumber(s.questId) == q then
                for _, p in ipairs(s.pre) do needs[#needs + 1] = tonumber(p) end
            else
                for _, p in ipairs(s.pre) do
                    if tonumber(p) == q then opensList[#opensList + 1] = tonumber(s.questId); break end
                end
            end
        end
    end
    return needs, opensList
end

local function Merge(a, b)
    local out, seen = {}, {}
    for _, list in ipairs({ a, b }) do
        for _, v in ipairs(list) do
            if v and not seen[v] then seen[v] = true; out[#out + 1] = v end
        end
    end
    return out
end

-- Everything known about how a quest links: { id, ref, needs, opens, chain, part }.
function QI:Links(q, guide)
    q = tonumber(q)
    if not q then return nil end
    guide = guide or E:GetActiveGuide()
    local ref = QI.Ref(q)
    local rNeeds, rOpens = QI.RouteLinks(guide, q)
    local out = { id = q, ref = ref, needs = Merge(ref and ref.pre or {}, rNeeds), opens = Merge(self:Opens(q), rOpens) }
    local QC = E.QuestChains
    out.chain = QC and QC.ChainFor and QC:ChainFor(q, guide) or self:ReferenceChain(q)
    for i, c in ipairs(out.chain and out.chain.quests or {}) do
        if tonumber(c) == q then out.part = i; break end
    end
    return out
end

local function StateWord(q)
    if Done(q) then return L["done"] end
    if OnQuest(q) then return L["in your quest log"] end
    return L["not done"]
end

local function NameList(ids, max, withState)
    local names = {}
    for i, q in ipairs(ids) do
        if i > max then names[#names + 1] = (L["%d more"]):format(#ids - max); break end
        names[#names + 1] = QI.Title(q) .. (withState and (" (" .. StateWord(q) .. ")") or "")
    end
    return table.concat(names, ", ")
end

-- The lines /ag links says.
function QI:LinkLines(q)
    local info = self:Links(q)
    if not info then return {} end
    local lines = {}
    local head = QI.Title(q)
    local lvl, min = E:QuestLevel(q)
    min = min or (info.ref and info.ref.level)
    local side = info.ref and info.ref.side
    local bits = {}
    if lvl then bits[#bits + 1] = (L["level %d"]):format(lvl) end
    if min and min > 0 then bits[#bits + 1] = (L["from level %d"]):format(min) end
    if side then bits[#bits + 1] = side == "A" and L["Alliance"] or L["Horde"] end
    bits[#bits + 1] = StateWord(q)
    lines[#lines + 1] = head .. ": " .. table.concat(bits, ", ")
    if not Done(q) and not OnQuest(q) then
        local ok, why = QI.Eligibility(q, QI.Context())
        lines[#lines + 1] = ok and L["You can take it now."] or (L["You can't take it now: %s"]):format(why)
    end
    if #info.needs > 0 then
        lines[#lines + 1] = (L["Needs first: %s"]):format(NameList(info.needs, 6, true))
    else
        lines[#lines + 1] = L["Needs no other quest first."]
    end
    if #info.opens > 0 then
        lines[#lines + 1] = (L["Opens: %s"]):format(NameList(info.opens, 6, true))
    else
        lines[#lines + 1] = L["Opens no other quest that we know of."]
    end
    local chain = info.chain
    if chain and #chain.quests >= 2 then
        local done = 0
        for _, c in ipairs(chain.quests) do if Done(c) then done = done + 1 end end
        lines[#lines + 1] = (L["Chain: quest %d of %d, %d done. /ag chain %d shows it."])
            :format(info.part or 0, #chain.quests, done, q)
    end
    local _, idx = E:GetRouteQuestStep(q, "ACCEPT")
    if idx then lines[#lines + 1] = (L["Your route picks it up at step %d."]):format(idx)
    elseif not Done(q) then lines[#lines + 1] = L["Your route doesn't pick it up."] end
    return lines
end

---------------------------------------------------------------------------
-- Finding a quest from what you type: an id, a link or a name
---------------------------------------------------------------------------
function QI.FindQuest(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local id = tonumber(text:match("|Hquest:(%d+)")) or tonumber(text:match("^#?(%d+)$"))
    if id then return id end
    local want = text:lower()
    local Tidy = E.QuestLogTidy
    for _, e in ipairs(Tidy and Tidy.LogQuests and Tidy:LogQuests() or {}) do
        if type(e.title) == "string" and e.title:lower() == want then return tonumber(e.questID) end
    end
    if E.QuestTitle then E:QuestTitle(1) end -- loads the shipped names
    local best
    for q, name in pairs(E.questNames or {}) do
        local n = type(name) == "string" and name:lower()
        if n == want then
            if not best or q < best then best = q end
        end
    end
    if best then return best end
    for q, name in pairs(E.questNames or {}) do
        local n = type(name) == "string" and name:lower()
        if n and n:find(want, 1, true) and (not best or q < best) then best = q end
    end
    return best
end

local function StepQuest()
    local step = E.GetActiveStep and E:GetActiveStep()
    return step and tonumber(step.questId)
end
QI.StepQuest = StepQuest

E:RegisterSlash("links", function(rest)
    local q = QI.FindQuest(rest) or StepQuest()
    if not q then return Say(L["Name a quest: /ag links <quest name or id>."]) end
    for _, line in ipairs(QI:LinkLines(q)) do Say(line) end
end, L["how a quest links: what it needs first, what it opens and its chain"])

---------------------------------------------------------------------------
-- Quest givers (the NPC reference, indexed a little at a time)
---------------------------------------------------------------------------

-- Adds one NPC to the index if it starts quests. acc = { givers = { [quest]
-- = { npc ids } }, byMap = { [map] = { { npc, x, y, side, quests } } } }. Pure.
function QI.AddGiver(acc, id, n)
    local starts = type(n) == "table" and n.questStarts
    if type(starts) ~= "table" or #starts == 0 then return end
    for _, q in ipairs(starts) do
        q = tonumber(q)
        if q then
            acc.givers[q] = acc.givers[q] or {}
            table.insert(acc.givers[q], id)
        end
    end
    local side = n.friendlyToFaction
    for m, x, y in tostring(n.spawns or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
        m = tonumber(m)
        acc.byMap[m] = acc.byMap[m] or {}
        table.insert(acc.byMap[m], { npc = id, x = tonumber(x), y = tonumber(y), side = side, quests = starts })
    end
    acc.count = (acc.count or 0) + 1
end

function QI.NewIndex() return { givers = {}, byMap = {}, count = 0 } end

QI.index = nil
QI.CHUNK = 400

-- Starts reading the NPC data in the background; true once it's ready.
function QI:Ready(load)
    if self.index then return true end
    if self.indexing or self.noData or not load then return false end
    local R = E.ReferenceWorld
    if not (R and R.Data) then self.noData = true; return false end
    self.indexing = true
    local acc, npcs, key = QI.NewIndex(), nil, nil
    E:AddJob("questIntelGivers", function()
        if not npcs then
            npcs = R:Data("npcs")
            if type(npcs) ~= "table" then
                QI.indexing = false
                QI.noData = true
                return true
            end
            return false
        end
        for _ = 1, QI.CHUNK do
            local id, n = next(npcs, key)
            if id == nil then
                QI.index, QI.indexing = acc, false
                QI.cache = nil
                E:FireEvent("QUEST_GIVERS_READY")
                return true
            end
            key = id
            QI.AddGiver(acc, id, n)
        end
        return false
    end, { noCombat = true, owner = "QuestIntel" })
    return false
end

-- May the NPC data load now? want = "force" (a command asked), true (the
-- dashboard or side panel is showing it: not in low-resource mode) or false
-- (only use it if it's already there: the line under the step).
local function MayLoad(want)
    if want == "force" then return true end
    return want == true and not (E.IsLowResource and E:IsLowResource())
end

-- Who starts a quest: { { npc, name, map, x, y } }, the spawn nearest your
-- map first.
function QI:Givers(q, map)
    if not self.index then return {} end
    local R = E.ReferenceWorld
    local out = {}
    for _, id in ipairs(self.index.givers[tonumber(q) or 0] or {}) do
        local n = R and R.npcs and R.npcs[id]
        local spot
        for m, x, y in tostring(n and n.spawns or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
            m = tonumber(m)
            if not spot or (m == map and spot.map ~= map) then spot = { map = m, x = tonumber(x), y = tonumber(y) } end
        end
        out[#out + 1] = { npc = id, name = n and n.name or ("#" .. id), map = spot and spot.map, x = spot and spot.x, y = spot and spot.y }
    end
    table.sort(out, function(a, b)
        local am, bm = a.map == map, b.map == map
        if am ~= bm then return am end
        return a.npc < b.npc
    end)
    return out
end

---------------------------------------------------------------------------
-- Where things are
---------------------------------------------------------------------------
local function WorldPos(map, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos) then return nil end
    local v = CreateVector2D and CreateVector2D(x / 100, y / 100) or { x = x / 100, y = y / 100 }
    local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, map, v)
    if not ok or not world then return nil end
    local wx, wy = Plain(world.x), Plain(world.y)
    if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
    return cont, wx, wy
end
QI.WorldPos = WorldPos

-- Yards between two map points (0-100) on the same continent, or nil.
function QI.Between(m1, x1, y1, m2, x2, y2)
    local c1, a, b = WorldPos(m1, x1, y1)
    local c2, c, d = WorldPos(m2, x2, y2)
    if not a or not c or c1 ~= c2 then return nil end
    return math.sqrt((a - c) ^ 2 + (b - d) ^ 2)
end

-- Your map and spot (0-100), or nil.
function QI.Here()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local map = tonumber(Plain(C_Map.GetBestMapForUnit("player")))
    local p = map and C_Map.GetPlayerMapPosition(map, "player")
    if not p then return nil end
    local x, y = p.x, p.y
    if p.GetXY then x, y = p:GetXY() end
    x, y = Plain(x), Plain(y)
    if type(x) ~= "number" or type(y) ~= "number" or x < 0 or x > 1 or y < 0 or y > 1 or (x == 0 and y == 0) then return nil end
    return map, x * 100, y * 100
end

function QI.MapName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local name = info and Plain(info.name)
    return type(name) == "string" and name or (L["Map %d"]):format(tonumber(map) or 0)
end

function QI.Arrow(map, x, y)
    if map and x and y then E:SetWaypoint({ zoneMapId = map, x = x, y = y }, true) end
end

---------------------------------------------------------------------------
-- Quests you can take (6012)
---------------------------------------------------------------------------

-- Pickups the loaded guides know, by quest: { [quest] = { ACCEPT steps } }.
-- The packs mark a class quest with class, a race quest with race and a
-- profession quest with profession (and minSkill), and quests that rule each
-- other out with excl, so these say who can take a quest the reference
-- alone can't (6.0 final #9). Pure.
function QI.BuildPickups(guides)
    local out = {}
    for _, g in pairs(guides or {}) do
        if type(g) == "table" and type(g.steps) == "table" then
            for _, s in ipairs(g.steps) do
                local q = type(s) == "table" and s.action == "ACCEPT" and tonumber(s.questId)
                if q then
                    out[q] = out[q] or {}
                    table.insert(out[q], s)
                end
            end
        end
    end
    return out
end

local pickups, pickupsAt
function QI:Pickups()
    local rev = E.registryRevision
    if not pickups or pickupsAt ~= rev then
        pickups, pickupsAt = QI.BuildPickups(E.GetAllGuides and E:GetAllGuides() or {}), rev
    end
    return pickups
end
-- The pickups if they're up to date, without building them (10.1.2).
function QI:PickupsIfFresh()
    return pickups and pickupsAt == E.registryRevision and pickups or nil
end

local function Matches(ctx, filter, value)
    if filter == nil then return true end
    if value == nil then return true end -- not known here: don't rule it out
    if ctx.matches then return ctx.matches(filter, value) end
    if type(filter) == "table" then
        for _, v in ipairs(filter) do if v == value then return true end end
        return false
    end
    return filter == value
end

-- Whether one pickup step is open to you: nil, or why not (text). Pure on ctx.
function QI.PickupBlock(step, ctx)
    if not Matches(ctx, step.class, ctx.class) then return L["It's for another class."] end
    if not Matches(ctx, step.race, ctx.race) then return L["It's for another race."] end
    if not Matches(ctx, step.faction, ctx.faction) then return L["It's for the other faction."] end
    if step.profession ~= nil and ctx.hasProfession and not ctx.hasProfession(step.profession, step.minSkill) then
        return L["It needs a profession you don't have, or a higher skill."]
    end
    if type(step.pre) == "table" and #step.pre > 0 then
        local need, have = tonumber(step.preNeed) or #step.pre, 0
        for _, p in ipairs(step.pre) do if ctx.done(tonumber(p) or p) then have = have + 1 end end
        if have < need then return L["It needs a quest you haven't done first."] end
    end
    return nil
end

-- Can you take the quest now? ctx = { level, side, done(q), onQuest(q),
-- questLevel(q) -> level, minLevel, and for the guides' pickups: pickups,
-- class, race, faction, matches(filter, value), hasProfession(name, skill) }.
-- Returns ok, quest level or why not (text). Pure.
function QI.Eligibility(q, ctx)
    if ctx.done(q) then return false, L["You've already done this quest."] end
    if ctx.onQuest(q) then return false, L["You already have this quest."] end
    -- 8.1 (8038): closed for good by an either-or quest you did or took.
    if ctx.closed and ctx.closed(q) then return false, L["You've done or taken a quest that rules it out."] end
    local ref = QI.Ref(q, ctx.ref)
    if ref and ref.side and ctx.side and ref.side ~= ctx.side then return false, L["It's for the other faction."] end
    local lvl, min = ctx.questLevel(q)
    min = min or (ref and ref.level)
    if not lvl and not min then return false, L["We don't know enough about it to say whether you can take it."] end
    if min and min > ctx.level then return false, (L["It needs level %d."]):format(min) end
    for _, p in ipairs(ref and ref.pre or {}) do
        if not ctx.done(p) then return false, L["It needs a quest you haven't done first."] end
    end
    local steps = ctx.pickups and ctx.pickups[tonumber(q) or 0]
    if steps and #steps > 0 then
        -- A quest that rules this one out, anywhere it's picked up.
        for _, s in ipairs(steps) do
            for _, x in ipairs(type(s.excl) == "table" and s.excl or {}) do
                x = tonumber(x) or x
                if ctx.done(x) or ctx.onQuest(x) then return false, L["You've done or taken a quest that rules it out."] end
            end
        end
        -- Open if any of the guides' pickups is open to you.
        local why
        for _, s in ipairs(steps) do
            local block = QI.PickupBlock(s, ctx)
            if not block then why = nil; break end
            why = why or block
        end
        if why then return false, why end
    end
    return true, lvl or min
end

function QI.Available(q, ctx)
    local ok, lvl = QI.Eligibility(q, ctx)
    if not ok then return false end
    return true, lvl
end

local function Friendly(npcSide, side)
    return type(npcSide) == "string" and side ~= nil and npcSide:find(side, 1, true) ~= nil
end

-- Quests you can take from givers on this map: { { quest, npc, map, x, y,
-- yards, level } }, nearest first. range in yards (0 or nil: the whole map).
-- yardsTo(map, x, y) gives the distance from you. Pure on its inputs.
function QI.Radar(index, map, ctx, range, yardsTo)
    local out, best = {}, {}
    if not (index and map) then return out end
    for _, g in ipairs(index.byMap[map] or {}) do
        if Friendly(g.side, ctx.side) then
            local d = yardsTo(map, g.x, g.y)
            if d and (not range or range <= 0 or d <= range) then
                for _, q in ipairs(g.quests) do
                    q = tonumber(q)
                    local prev = best[q]
                    if not prev or d < prev.yards then
                        local ok, lvl = QI.Available(q, ctx)
                        if ok then
                            local row = { quest = q, npc = g.npc, map = map, x = g.x, y = g.y, yards = d, level = lvl }
                            if prev then
                                for i, r in ipairs(out) do if r == prev then out[i] = row; break end end
                            else
                                out[#out + 1] = row
                            end
                            best[q] = row
                        end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.yards ~= b.yards then return a.yards < b.yards end
        return a.quest < b.quest
    end)
    return out
end

function QI.Context()
    local C = E.StepChecks or {}
    local class, race, faction
    if C.PlayerIdentity then class, race, faction = C.PlayerIdentity() end
    local B = E.Branches
    return { level = PlayerLevel(), side = PlayerSide(), done = Done, onQuest = OnQuest,
             questLevel = function(q) return E:QuestLevel(q) end,
             pickups = QI:Pickups(), class = Plain(class), race = Plain(race), faction = Plain(faction),
             matches = C.MatchesFilter,
             hasProfession = B and B.HasProfession and function(p, skill) return B:HasProfession(p, skill) end or nil,
             closed = E.QuestMastery and E.QuestMastery.Closed or nil }
end

-- The radar now (cached a few seconds). want: see MayLoad. Returns rows, or
-- nil while the data isn't there.
function QI:Nearby(want)
    if not self:Ready(MayLoad(want)) then return nil end
    local now = GetTime and GetTime() or 0
    local c = self.cache
    if c and now - c.at < QI.CACHE_SECONDS and want ~= "force" then return c.rows end
    local map, x, y = QI.Here()
    if not map then self.cache = { at = now, rows = {} }; return {} end
    local ctx = QI.Context()
    local range = tonumber(E:GetSetting("questRadarRange")) or 400
    local rows = QI.Radar(self.index, map, ctx, range, function(m, gx, gy) return QI.Between(map, x, y, m, gx, gy) end)
    self.cache = { at = now, rows = rows }
    return rows
end

E:RegisterCallback("QUEST_GIVERS_READY", function() if E.SidePanel and E.SidePanel.Refresh then E.SidePanel:Refresh() end end)
local function Forget() QI.cache = nil end
E:RegisterCallback("GUIDE_REGISTERED", Forget)
E:OnGameEvent("QUEST_ACCEPTED", "QuestIntel", Forget)
E:OnGameEvent("QUEST_TURNED_IN", "QuestIntel", Forget)
E:OnGameEvent("PLAYER_LEVEL_UP", "QuestIntel", Forget)
E:RegisterCallback("ROUTE_CACHES_STALE", function(reason) if reason ~= "step" then Forget() end end)

local function RowText(r)
    local name = QI.Title(r.quest)
    local R = E.ReferenceWorld
    local n = R and R.npcs and R.npcs[r.npc]
    local who = n and n.name or "?"
    local lvl = r.level and ("[" .. r.level .. "] ") or ""
    return ("%s%s: %s, %d yd (%.0f, %.0f)"):format(lvl, name, who, math.floor((r.yards or 0) + 0.5), r.x, r.y)
end
QI.RowText = RowText

local function Loading() Say(L["Reading the quest giver data. Try again in a moment."]) end

local function ListRows(rows, head, empty, word)
    if not rows then return Loading() end
    if #rows == 0 then return Say(empty) end
    Say(head)
    for i = 1, math.min(#rows, QI.SHOW) do
        local r = rows[i]
        AetherGuide.Out(("  %d. %s"):format(i, RowText(r)) .. (r.why and #r.why > 0 and ("  " .. E:ThemeText("|cff99aabb") .. table.concat(r.why, "; ") .. "|r") or ""))
    end
    if #rows > QI.SHOW then AetherGuide.Out("  " .. (L["... and %d more."]):format(#rows - QI.SHOW)) end
    Say((L["/ag %s 2 points the arrow to the second one."]):format(word))
end

E:RegisterSlash("radar", function(rest)
    if not E:GetSetting("questRadar") then return Say(L["Quests near you is off. Turn it on in the dashboard's settings, under Quests."]) end
    local rows = QI:Nearby("force")
    local n = tonumber((rest or ""):match("%d+"))
    if n and rows and rows[n] then
        local r = rows[n]
        QI.Arrow(r.map, r.x, r.y)
        return Say((L["The arrow points to %s."]):format(RowText(r)))
    end
    ListRows(rows, L["Quests you can take near you:"], L["No quest you can take near you that we know of."], "radar")
end, L["quests you can take now from quest givers near you; /ag radar 2 points the arrow to one"])

---------------------------------------------------------------------------
-- Quests the route leaves out (6010)
---------------------------------------------------------------------------
local routeSets = setmetatable({}, { __mode = "k" })
-- The quests a guide uses: { [quest] = true }.
function QI.RouteQuests(guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return {} end
    local c = routeSets[guide]
    if c and c.n == #guide.steps then return c.set end
    local set = {}
    for _, s in ipairs(guide.steps) do
        local q = tonumber(s.questId)
        if q then set[q] = true end
    end
    routeSets[guide] = { n = #guide.steps, set = set }
    return set
end

local function Ignored()
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return {} end
    if type(cdb.hiddenQuestsIgnored) ~= "table" then cdb.hiddenQuestsIgnored = {} end
    return cdb.hiddenQuestsIgnored
end

-- Why a quest may be worth it: facts = { upgrade = "slot text" or nil,
-- opens = count, level = quest level, playerLevel, grey = bool, nearRoute =
-- bool }. Returns the reasons (strings) and a score. Pure.
function QI.Reasons(facts)
    local why, score = {}, 0
    if facts.upgrade then why[#why + 1] = (L["its reward is an upgrade for your %s"]):format(facts.upgrade); score = score + 3 end
    if (facts.opens or 0) == 1 then why[#why + 1] = L["it opens another quest"]; score = score + 2
    elseif (facts.opens or 0) > 1 then why[#why + 1] = (L["it opens %d more quests"]):format(facts.opens); score = score + 2 end
    if facts.level and facts.playerLevel and not facts.grey and facts.level >= facts.playerLevel - 2 then
        why[#why + 1] = L["it's at your level"]; score = score + 1
    end
    if facts.nearRoute then why[#why + 1] = L["the quest giver is near your next steps"]; score = score + 1 end
    return why, score
end

-- Is the spot within range of one of the next steps of the route?
local function NearRoute(guide, idx, map, x, y, range)
    if not (guide and idx) then return false end
    for i = idx, math.min(#guide.steps, idx + 10) do
        local s = guide.steps[i]
        if tonumber(s.zoneMapId) == map and s.x and s.y then
            local d = QI.Between(map, x, y, map, s.x, s.y)
            if d and d <= range then return true end
        end
    end
    return false
end

-- Radar rows the route doesn't use, with why: rows gain .why and .score;
-- grey quests and ones you hid are left out.
function QI:Hidden(rows, guide, idx)
    local out = {}
    if not rows then return nil end
    local used = QI.RouteQuests(guide)
    local ignored, level = Ignored(), PlayerLevel()
    local Tidy = E.QuestLogTidy
    local range = tonumber(E:GetSetting("questRadarRange")) or 400
    if range <= 0 then range = 400 end
    for _, r in ipairs(rows) do
        if not used[r.quest] and not ignored[r.quest] then
            local grey = r.level and Tidy and Tidy.IsGrey and Tidy:IsGrey(r.level, level) or false
            if not grey then
                local F = E.QuestForecast
                local upgrade = F and F.UpgradeSlot and F:UpgradeSlot(r.quest)
                local why, score = QI.Reasons({ upgrade = upgrade, opens = #self:Opens(r.quest), level = r.level,
                    playerLevel = level, grey = grey, nearRoute = NearRoute(guide, idx, r.map, r.x, r.y, range) })
                local row = {}
                for k, v in pairs(r) do row[k] = v end
                row.why, row.score, row.strong = why, score, (upgrade ~= nil) or #self:Opens(r.quest) > 0
                out[#out + 1] = row
            end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return (a.yards or 0) < (b.yards or 0)
    end)
    return out
end

function QI:HiddenNow(want)
    local _, idx, guide = E:GetActiveStep()
    return self:Hidden(self:Nearby(want), guide, idx)
end

E:RegisterSlash("hidden", function(rest)
    rest = rest or ""
    if rest:match("^%s*clear") then
        if AetherGuideCharDB then AetherGuideCharDB.hiddenQuestsIgnored = {} end
        return Say(L["Quests you hid from this list are back."])
    end
    local rows = QI:HiddenNow("force")
    local hideN = tonumber(rest:match("^%s*hide%s+(%d+)"))
    if hideN then
        local r = rows and rows[hideN]
        if not r then return Say(L["No quest with that number on the list."]) end
        local ign = Ignored()
        local n = 0
        for _ in pairs(ign) do n = n + 1 end
        if n >= QI.IGNORE_CAP then return Say(L["Your hidden list is full. /ag hidden clear empties it."]) end
        ign[r.quest] = true
        return Say((L["%s won't be suggested again. /ag hidden clear brings it back."]):format(QI.Title(r.quest)))
    end
    local n = tonumber(rest:match("%d+"))
    if n and rows and rows[n] then
        local r = rows[n]
        QI.Arrow(r.map, r.x, r.y)
        return Say((L["The arrow points to %s."]):format(RowText(r)))
    end
    ListRows(rows, L["Quests near you that your route doesn't use:"], L["No quest near you that your route leaves out."], "hidden")
    if rows and #rows > 0 then Say(L["/ag hidden hide 2 stops suggesting the second one."]) end
end, L["quests near you that your route doesn't use, and why they may be worth it"])

-- Under the step: the best one close by, when it has a strong reason.
E:RegisterNoteLine("hiddenQuest", function(step, guide, idx)
    if not (E:GetSetting("hiddenQuests") and E:GetSetting("questRadar")) then return nil end
    local list = QI:Hidden(QI:Nearby(false), guide, idx)
    local best = list and list[1]
    if not (best and best.strong) then return nil end
    return E:ColorText("muted", (L["Nearby, not on your route: %s (%s). /ag hidden"]):format(QI.Title(best.quest), best.why[1]))
end, 74)

---------------------------------------------------------------------------
-- On the dashboard's home and the side panel
---------------------------------------------------------------------------
QI.CHIPS = 6
function QI.Items()
    if not E:GetSetting("questRadar") then return {} end
    local rows = QI:Nearby(true)
    if not rows then return {} end
    local _, idx, guide = E:GetActiveStep()
    local used = QI.RouteQuests(guide)
    local out = {}
    for i = 1, math.min(#rows, QI.CHIPS) do
        local r = rows[i]
        out[#out + 1] = {
            text = QI.Title(r.quest),
            icon = "Interface\\GossipFrame\\AvailableQuestIcon",
            tip = function()
                local lines = { { text = RowText(r), color = "muted" } }
                if not used[r.quest] then
                    lines[#lines + 1] = { text = L["Not on your route."], color = "gold" }
                    local hidden = QI:Hidden({ r }, guide, idx)
                    for _, w in ipairs(hidden and hidden[1] and hidden[1].why or {}) do lines[#lines + 1] = { text = w } end
                end
                lines[#lines + 1] = { text = L["Click: point the arrow to the quest giver."], color = "muted" }
                return QI.Title(r.quest), lines
            end,
            click = function() QI.Arrow(r.map, r.x, r.y) end,
        }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "questRadar", order = 52, head = L["Quests near you"], items = QI.Items })
end

-- For the side panel: how many you can take nearby, or nil.
function QI:SideCount()
    if not E:GetSetting("questRadar") then return nil end
    local rows = self:Nearby(true)
    return rows and #rows or nil
end
