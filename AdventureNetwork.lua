-- AetherGuide/AdventureNetwork.lua
-- 8.0 phase 01, the adventure dependency network (8003).
--
-- One map of what needs what, ahead of you: the quests your route takes
-- next and your goals, linked to what they need first (a level, a quest
-- done before, profession skill, a reputation standing) and where a goal's
-- item comes from. The quest graph (QuestGraph.lua) maps quests to quests;
-- this adds levels, skills, reputation and gear, and counts what each
-- missing thing holds back, so the one that opens the most comes first.
--
-- The links come from the add-on's own data: the route's steps (minLevel,
-- profession and minSkill, repGoal), the quest reference (quests needed
-- first, levels), the dungeon loot reference (where an item drops), the
-- Endgame pack's pre-raid list (a standing an item needs), and the shared
-- entity records (DataLayer.lua) when a source knows a quest's needs.
-- Nothing is guessed: a link no data gives isn't drawn.
--   /ag goals needs          what holds back the most, and what each goal needs
-- The Adventure Director gets one idea from it: a quest off your route that
-- opens several of the quests ahead ("What opens the most").
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local AN = {}
E.AdventureNetwork = AN

AN.LOOK = 40          -- route steps ahead read
AN.DEPTH = 4          -- needs of needs, this deep
AN.MAX_NODES = 200    -- things one map holds
AN.CACHE = 30         -- seconds a map is kept
AN.SHOW = 6           -- lines /ag goals needs shows

local function P(v) return E.Plain(v) end
local function Clock() return (GetTime and GetTime()) or os.clock() end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end

---------------------------------------------------------------------------
-- The map (pure)
---------------------------------------------------------------------------
-- A node: { key, kind = "quest"|"level"|"skill"|"rep"|"source"|"goal",
--   label, met = true|false|nil (nil: can't tell), confidence = 0..1 or nil }.
-- look.needs(node) returns the nodes it needs (each with the same fields).
-- roots: the things ahead (quests to take, goals). Returns
-- { nodes = { key = node }, order, edges = { { from, to } }, roots, cut }.
-- An edge from A to B means A needs B. Pure.
function AN.Build(roots, look, depth, maxNodes)
    depth, maxNodes = depth or AN.DEPTH, maxNodes or AN.MAX_NODES
    local nodes, order, edges, seenEdge, cut = {}, {}, {}, {}, false
    local function Add(n)
        if nodes[n.key] then return nodes[n.key], false end
        if #order >= maxNodes then cut = true; return nil, false end
        nodes[n.key] = n
        order[#order + 1] = n
        return n, true
    end
    local frontier, rootKeys = {}, {}
    for _, r in ipairs(roots or {}) do
        local n, new = Add(r)
        if n and new then frontier[#frontier + 1] = n; rootKeys[#rootKeys + 1] = n.key end
    end
    for _ = 1, depth do
        local nextList = {}
        for _, n in ipairs(frontier) do
            local ok, needs = pcall(look.needs, n)
            for _, m in ipairs(ok and type(needs) == "table" and needs or {}) do
                if type(m) == "table" and m.key and m.key ~= n.key then
                    local have, new = Add(m)
                    if have then
                        local ek = n.key .. ">" .. have.key
                        if not seenEdge[ek] then
                            seenEdge[ek] = true
                            edges[#edges + 1] = { from = n.key, to = have.key }
                        end
                        if new then nextList[#nextList + 1] = have end
                    end
                end
            end
        end
        frontier = nextList
        if #frontier == 0 then break end
    end
    return { nodes = nodes, order = order, edges = edges, roots = rootKeys, cut = cut }
end

-- What each missing thing holds back: { { node, holds = { root nodes }, ready } },
-- the one holding back the most first. ready: everything it needs is met
-- (you can do it now). Roots that are missing themselves aren't counted
-- as holding back only themselves. Pure.
function AN.Unlocks(graph)
    local needs = {}
    for _, e in ipairs(graph.edges) do
        needs[e.from] = needs[e.from] or {}
        table.insert(needs[e.from], e.to)
    end
    local holds = {}
    for _, rk in ipairs(graph.roots) do
        -- Everything this root needs, all the way down, once.
        local seen, stack = { [rk] = true }, { rk }
        while #stack > 0 do
            local k = table.remove(stack)
            for _, to in ipairs(needs[k] or {}) do
                if not seen[to] then
                    seen[to] = true
                    stack[#stack + 1] = to
                    local n = graph.nodes[to]
                    if n and n.met == false then
                        holds[to] = holds[to] or {}
                        table.insert(holds[to], graph.nodes[rk])
                    end
                end
            end
        end
    end
    local out = {}
    for key, list in pairs(holds) do
        local ready = true
        for _, to in ipairs(needs[key] or {}) do
            local m = graph.nodes[to]
            if m and m.met == false then ready = false end
        end
        out[#out + 1] = { node = graph.nodes[key], holds = list, ready = ready }
    end
    table.sort(out, function(a, b)
        if #a.holds ~= #b.holds then return #a.holds > #b.holds end
        if a.ready ~= b.ready then return a.ready end
        return a.node.key < b.node.key
    end)
    return out
end

-- What one node needs, straight from the map: { nodes }. Pure.
function AN.NeedsOf(graph, key)
    local out = {}
    for _, e in ipairs(graph.edges) do
        if e.from == key and graph.nodes[e.to] then out[#out + 1] = graph.nodes[e.to] end
    end
    return out
end

---------------------------------------------------------------------------
-- Nodes (pure given the facts)
---------------------------------------------------------------------------
-- f = { level, done(q), title(q), questMin(q) -> min level, ref(q) -> { pre },
--   entity(q) -> record or nil, skill(name) -> rank, skillCap(name) -> most your rank allows,
--   rep(factionId) -> standing,
--   repName(factionId), sources(item) -> { { text } }, preraid(item) -> { rep } ,
--   itemName(id) }
function AN.QuestNode(q, f)
    return { key = "quest:" .. q, kind = "quest", id = q, label = f.title(q), met = f.done(q) and true or false }
end

function AN.LevelNode(n, f)
    return { key = "level:" .. n, kind = "level", id = n, label = (L["Level %d"]):format(n), met = (f.level or 1) >= n }
end

function AN.SkillNode(name, rank, f)
    local have = f.skill and tonumber(f.skill(name))
    return { key = "skill:" .. tostring(name) .. ":" .. rank, kind = "skill", id = name, rank = rank,
        label = ("%s %d"):format(L[name] or name, rank), met = have ~= nil and have >= rank or false }
end

AN.STANDINGS = { L["Hated"], L["Hostile"], L["Unfriendly"], L["Neutral"], L["Friendly"], L["Honored"], L["Revered"], L["Exalted"] }
function AN.RepNode(fid, standing, f)
    local have = f.rep and tonumber(f.rep(fid))
    local name = f.repName and f.repName(fid) or ("#" .. tostring(fid))
    return { key = "rep:" .. fid .. ":" .. standing, kind = "rep", id = fid, standing = standing,
        label = ("%s: %s"):format(tostring(name), tostring(AN.STANDINGS[standing] or standing)),
        met = have ~= nil and have >= standing or false }
end

-- The needs of one node. Pure given f.
function AN.Needs(n, f)
    local out = {}
    if n.kind == "quest" and not n.met then
        local q = n.id
        local min = f.questMin and tonumber(f.questMin(q))
        local ent = f.entity and f.entity(q)
        local conf = ent and tonumber(ent.confidence) or nil
        if not min and ent and tonumber(ent.minLevel) then min = tonumber(ent.minLevel) end
        if min and min > 1 then
            local lv = AN.LevelNode(min, f)
            lv.confidence = conf
            out[#out + 1] = lv
        end
        local pre, seen = {}, {}
        local ref = f.ref and f.ref(q)
        for _, p in ipairs(ref and ref.pre or {}) do if not seen[p] then seen[p] = true; pre[#pre + 1] = p end end
        if ent and type(ent.pre) == "table" then
            for _, p in ipairs(ent.pre) do p = tonumber(p); if p and not seen[p] then seen[p] = true; pre[#pre + 1] = p end end
        end
        for _, p in ipairs(pre) do out[#out + 1] = AN.QuestNode(p, f) end
        if ent and type(ent.skill) == "table" and ent.skill.name and tonumber(ent.skill.rank) then
            out[#out + 1] = AN.SkillNode(ent.skill.name, tonumber(ent.skill.rank), f)
        end
        if ent and type(ent.rep) == "table" and tonumber(ent.rep.factionId) and tonumber(ent.rep.standing) then
            out[#out + 1] = AN.RepNode(tonumber(ent.rep.factionId), tonumber(ent.rep.standing), f)
        end
    end
    for _, m in ipairs(n.extra or {}) do out[#out + 1] = m end
    return out
end

-- The things ahead: the route's next pickups (with a step's own skill and
-- reputation needs) and your goals. steps = { { step, idx } }. Pure given f.
function AN.Roots(steps, goals, f)
    local roots, seen = {}, {}
    for _, s in ipairs(steps or {}) do
        local st = s.step
        local q = tonumber(st.questId)
        local extra = {}
        local need = tonumber(st.minSkill)
        if st.profession and need then
            local name = type(st.profession) == "table" and st.profession[1] or st.profession
            extra[#extra + 1] = AN.SkillNode(name, need, f)
        end
        local rg = type(st.repGoal) == "table" and st.repGoal
        if rg and tonumber(rg.factionId) and tonumber(rg.standing) then
            extra[#extra + 1] = AN.RepNode(tonumber(rg.factionId), tonumber(rg.standing), f)
        end
        if q and st.action == "ACCEPT" and not seen[q] and not f.done(q) then
            seen[q] = true
            local n = AN.QuestNode(q, f)
            n.root, n.idx, n.extra = true, s.idx, #extra > 0 and extra or nil
            roots[#roots + 1] = n
        elseif #extra > 0 then
            local key = "step:" .. tostring(s.idx)
            roots[#roots + 1] = { key = key, kind = "step", idx = s.idx, root = true, met = false,
                label = (L["Step %d"]):format(s.idx), extra = extra }
        end
    end
    for i, g in ipairs(goals or {}) do
        if type(g) == "table" then
            local n = { key = "goal:" .. i, kind = "goal", root = true, goal = g, met = false, extra = {} }
            -- A level or skill goal is its own target; what it can need is
            -- the next rank from a trainer (your rank stops short of it).
            if g.kind == "skill" and g.what and tonumber(g.target) then
                local cap = f.skillCap and tonumber(f.skillCap(g.what))
                if cap and cap < tonumber(g.target) then
                    n.extra[1] = { key = "rank:" .. tostring(g.what) .. ":" .. cap, kind = "rank", id = g.what, met = false,
                        label = (L["The next %s rank (yours stops at %d)"]):format(L[g.what] or g.what, cap) }
                end
            elseif g.kind == "item" and tonumber(g.what) then
                local id = tonumber(g.what)
                for j, src in ipairs(f.sources and f.sources(id) or {}) do
                    if j > 2 then break end
                    n.extra[#n.extra + 1] = { key = "source:" .. id .. ":" .. j, kind = "source", label = tostring(src.text), met = nil }
                end
                local pr = f.preraid and f.preraid(id)
                local rep = type(pr) == "table" and type(pr.rep) == "table" and pr.rep
                if rep and tonumber(rep.factionId or rep[1]) and tonumber(rep.standing or rep[2]) then
                    n.extra[#n.extra + 1] = AN.RepNode(tonumber(rep.factionId or rep[1]), tonumber(rep.standing or rep[2]), f)
                end
            end
            if #n.extra > 0 then roots[#roots + 1] = n end
        end
    end
    return roots
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function RepStanding(fid)
    local RP = E.RepProgress
    local r = RP and RP.Read and RP.Read(fid)
    return r and r.standing, r and r.name
end

function AN:Facts()
    local QI = E.QuestIntel
    local DD = E.DungeonData
    local B = E.Branches
    return {
        level = Level(),
        done = function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end,
        title = function(q) return E.QuestTitle and E:QuestTitle(q) or ("#" .. tostring(q)) end,
        questMin = function(q) if not E.QuestLevel then return nil end local _, min = E:QuestLevel(q); return min end,
        ref = function(q) return QI and QI.Ref and QI.Ref(q) or nil end,
        entity = function(q) if not E.Entity then return nil end local ok, r = pcall(E.Entity, E, "quest", q); return ok and r or nil end,
        skill = function(name) return B and B.GetProfessionSkill and B:GetProfessionSkill(name) or nil end,
        skillCap = function(name) return B and B.GetProfessionCap and B:GetProfessionCap(name) or nil end,
        rep = function(fid) return (RepStanding(fid)) end,
        repName = function(fid) return select(2, RepStanding(fid)) or ("#" .. tostring(fid)) end,
        sources = function(id)
            if not (DD and DD.Sources and DD.SourceText) then return {} end
            local out = {}
            for _, s in ipairs(DD:Sources(id)) do
                local ok, text = pcall(DD.SourceText, DD, s)
                if ok and text then out[#out + 1] = { text = (L["drops from %s"]):format(text) } end
            end
            return out
        end,
        preraid = function(id)
            local data = E.PackData and E:PackData("preraid")
            return type(data) == "table" and data[id] or nil
        end,
    }
end

function AN:StepsAhead()
    local _, idx, guide = E:GetActiveStep()
    if not (guide and idx) then return {} end
    local out = {}
    for i = idx, math.min(#(guide.steps or {}), idx + AN.LOOK * 2) do
        if #out >= AN.LOOK then break end
        local s = guide.steps[i]
        if E:IsStepApplicable(s) then out[#out + 1] = { step = s, idx = i } end
    end
    return out
end

local cache
function AN:Forget() cache = nil end
function AN:Graph(fresh)
    if not fresh and cache and Clock() - cache.at < AN.CACHE then return cache.graph, cache.unlocks end
    local f = self:Facts()
    local G = E.Goals
    local goals = G and G.List and G.List() or {}
    local roots = AN.Roots(self:StepsAhead(), goals, f)
    local graph = AN.Build(roots, { needs = function(n) return AN.Needs(n, f) end })
    local unlocks = AN.Unlocks(graph)
    cache = { at = Clock(), graph = graph, unlocks = unlocks }
    return graph, unlocks
end
E:RegisterCallback("STEP_CHANGED", function() AN:Forget() end)
E:OnGameEvent("PLAYER_LEVEL_UP", "AdventureNetwork", function() AN:Forget() end)
E:OnGameEvent("QUEST_TURNED_IN", "AdventureNetwork", function() AN:Forget() end)

local function RootName(n)
    if n.kind == "goal" then
        local G = E.Goals
        return (L["Goal: %s"]):format(G and G.Name and tostring(G.Name(n.goal)) or "?")
    end
    return tostring(n.label)
end
AN.RootName = RootName

local function Names(list, max)
    local t = {}
    for i, n in ipairs(list) do
        if i > max then t[#t + 1] = (L["%d more"]):format(#list - max); break end
        t[#t + 1] = RootName(n)
    end
    return table.concat(t, ", ")
end

-- The words for one missing thing: "Level 24 holds back 3: A, B, C".
-- onRoute(q): the route takes that quest itself. Pure.
function AN.UnlockLine(i, u, onRoute)
    local n = u.node
    local text = (L["%d. %s holds back %d: %s"]):format(i, tostring(n.label), #u.holds, Names(u.holds, 3))
    if n.kind == "quest" and onRoute and onRoute(n.id) then text = text .. " " .. L["(your route does it)"]
    elseif n.kind == "quest" and u.ready then text = text .. " " .. L["(you can do it now)"] end
    if n.confidence and E.ConfidenceLevel and E:ConfidenceLevel(n.confidence) ~= "verified" then
        text = text .. " (" .. E:ConfidenceLabel(n.confidence):lower() .. ")"
    end
    return text
end

function AN:ShowNeeds()
    local graph, unlocks = self:Graph(true)
    if #graph.roots == 0 then
        return E:Print(L["Nothing ahead to map: pick a guide or set a goal (/ag goals level 40)."])
    end
    if #unlocks == 0 then
        E:Print(L["Nothing you know of holds back what's ahead of you."])
    else
        E:Print(L["What holds back the most of what's ahead:"])
        local AD = E.AdventureDirector
        local _, _, guide = E:GetActiveStep()
        local at = guide and AD and AD.AcceptIndex and AD.AcceptIndex(guide) or {}
        local function onRoute(q) return at[q] ~= nil end
        for i = 1, math.min(AN.SHOW, #unlocks) do AetherGuide.Out("  " .. AN.UnlockLine(i, unlocks[i], onRoute)) end
    end
    local any = false
    for _, key in ipairs(graph.roots) do
        local n = graph.nodes[key]
        if n.kind == "goal" then
            local parts = {}
            for _, m in ipairs(AN.NeedsOf(graph, key)) do
                local state = m.met == true and L["done"] or m.met == false and L["to do"] or nil
                parts[#parts + 1] = state and ("%s (%s)"):format(tostring(m.label), state) or tostring(m.label)
            end
            if #parts > 0 then
                if not any then E:Print(L["Your goals need:"]); any = true end
                AetherGuide.Out("  " .. RootName(n) .. ": " .. table.concat(parts, "; "))
            end
        end
    end
    if graph.cut then AetherGuide.Out("  " .. E:ThemeText("|cff99aabb") .. L["Only the nearest part is shown."] .. "|r") end
end

local G = E.Goals
if G and G.subcommands then
    G.subcommands.needs = function() AN:ShowNeeds() end
end

-- The Director's idea: a quest off your route you can do now that opens
-- two or more of the quests ahead.
AN.MIN_HOLDS = 2
if E.RegisterOpportunitySource then
    E:RegisterOpportunitySource("unlocks", function()
        local _, unlocks = AN:Graph()
        local AD = E.AdventureDirector
        local _, _, guide = E:GetActiveStep()
        local onRoute = guide and AD and AD.AcceptIndex and AD.AcceptIndex(guide) or {}
        for _, u in ipairs(unlocks or {}) do
            local n = u.node
            if n.kind == "quest" and u.ready and #u.holds >= AN.MIN_HOLDS and not onRoute[n.id] then
                return { {
                    id = "unlock:" .. tostring(n.id), kind = "quest", questId = n.id,
                    title = (L["Do first: %s"]):format(tostring(n.label)),
                    why = (L["It opens %d quests ahead of you: %s."]):format(#u.holds, Names(u.holds, 3)),
                    minutes = 20, difficulty = 1, reward = 0.6, relevance = 0.85, verified = n.confidence == nil or n.confidence >= 0.8,
                    command = "/ag quest " .. tostring(n.id),
                } }
            end
        end
        return {}
    end)
end
