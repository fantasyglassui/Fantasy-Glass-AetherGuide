-- Start-anywhere simulator: for each route chain, makes pretend characters
-- part-way through it (quests before that point turned in, with a few
-- missed and one stray done far ahead, quests in progress in the log, level
-- to match). Places and distances count only the steps that character plays
-- (its class and race, the first option of each route choice), asks AetherGuide where to start, takes the offer and plays the
-- rest of the route like tests/simulate.lua. Reports how close the pick was
-- and anything that got stuck. Any Lua error fails the run.
--
-- Usage, from the repo root:
--   lua5.1 tests/simulate_start.lua                     (the free starter routes)
--   lua5.1 tests/simulate_start.lua path/to/Alliance_Campaign_12_60.lua ...
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua",
    "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua" })
local Engine, fire, player = H.Engine, H.fire, H.player
local onQuest, completedQuests, readyQuests, items = H.onQuest, H.completedQuests, H.readyQuests, H.items
local SA = Engine.StartAnywhere

local errors = {}
geterrorhandler = function() return function(msg) errors[#errors + 1] = tostring(msg) end end
print = function() end
local out = io.write

local files = { ... }
local starterOnly = #files == 0
if starterOnly then
    for line in io.lines("AetherGuide_Starter/AetherGuide_Starter.toc") do
        if line:match("%.lua$") then files[#files + 1] = "AetherGuide_Starter/" .. line end
    end
end
for _, f in ipairs(files) do assert(loadfile(f))("AetherGuide_Sim", {}) end

local RACE = { Alliance = "Human", Horde = "Orc" }

local function newCharacter(faction, level)
    for _, t in ipairs({ completedQuests, onQuest, readyQuests }) do for k in pairs(t) do t[k] = nil end end
    player.class, player.race, player.faction, player.level = "WARRIOR", RACE[faction] or "Human", faction, level
    AetherGuideCharDB = nil
    Engine.knownLevel = nil
    SA.askedThisSession = false
    fire("ADDON_LOADED", "AetherGuide")
    Engine.completedQuests = {}
    for q in pairs(completedQuests) do Engine.completedQuests[q] = true end
end

local function act(step)
    if step.zoneMapId and step.x then
        player.map, player.x, player.y = step.zoneMapId, step.x / 100, step.y / 100
    end
    local q, a = step.questId, step.action
    if tonumber(step.minLevel) and player.level < step.minLevel then player.level = step.minLevel end
    if a == "ACCEPT" then onQuest[q] = true
    elseif a == "COMPLETE" then if onQuest[q] then readyQuests[q] = true end
    elseif a == "TURNIN" then
        if onQuest[q] then onQuest[q], readyQuests[q], completedQuests[q] = nil, nil, true end
        fire("QUEST_TURNED_IN", q)
    elseif a == "GRIND" then
        player.level = math.max(player.level, tonumber(step.level) or player.level)
        fire("PLAYER_LEVEL_UP", player.level)
    elseif a == "TRAIN" then fire("TRAINER_CLOSED")
    elseif a == "FLY" then fire("TAXIMAP_OPENED")
    elseif a == "HEARTH" then
        if step.hearth == "SET" then fire("HEARTHSTONE_BOUND") else fire("UNIT_SPELLCAST_SUCCEEDED", "player", "", 8690) end
    elseif a == "BUY" and step.itemId then items[step.itemId] = tonumber(step.count) or 1
    end
    Engine:EvaluateProgress()
end

-- skipEvery: skip the pickup of every quest whose id divides by it (to check
-- that the route keeps up when quests and their follow-ups are dropped).
local function playToEnd(skipEvery)
    local seen, stuck, moves, guard, skips = {}, 0, 0, 0, 0
    while guard < 20000 do
        guard = guard + 1
        local step, idx, guide = Engine:GetActiveStep()
        if not guide or not step then break end
        local key = guide.id .. "#" .. idx .. (step.virtual and "v" or "")
        seen[key] = (seen[key] or 0) + 1
        if seen[key] > 2 then
            stuck = stuck + 1
            if os.getenv("SIM_VERBOSE") then out(("    stuck: %s #%d %s %s\n"):format(guide.id, idx, step.action, tostring(step.questId or ""))) end
            Engine:SkipStep()
            seen[key] = -1000
        elseif skipEvery and step.action == "ACCEPT" and step.questId and step.questId % skipEvery == 0 then
            Engine:SkipStep()
            skips = skips + 1
        else
            act(step)
            moves = moves + 1
        end
    end
    return moves, stuck, skips
end

-- Route chains: guides no other guide's nextGuideId points to, and what follows.
local pointed = {}
for _, g in pairs(Engine:GetAllGuides()) do if g.nextGuideId then pointed[g.nextGuideId] = true end end
local starts = {}
for id, g in pairs(Engine:GetAllGuides()) do
    if not pointed[id] and not id:match("^test_") then starts[#starts + 1] = g end
end
table.sort(starts, function(a, b) return a.id < b.id end)

local CUTS = { 0.15, 0.4, 0.65, 0.9 }
local totalStuck = 0
local tally = { first = { picks = 0, close = 0 }, last = { picks = 0, close = 0 } }

-- The last option of each route choice in the chain, or nil if it has none.
local function lastOptions(guides)
    local paths
    for _, gd in ipairs(guides) do
        for _, group in ipairs(gd.choices or {}) do
            local opts = group.options or {}
            if #opts > 1 then
                paths = paths or {}
                paths[gd.id] = paths[gd.id] or {}
                paths[gd.id][group.group] = opts[#opts].id
            end
        end
    end
    return paths
end

-- One pretend character cut of the way along the chain. paths: the route
-- choices it took ({ [guideId] = { [group] = optionId } }), or nil for the
-- first option of each. Either way AetherGuide isn't told: it starts with no
-- saved choices, as on a fresh install.
local function startAt(first, full, faction, cut, paths)
        newCharacter(faction, 1)
                AetherGuideCharDB.routeChoices = paths
        -- Only the steps this character would play count as places on the
        -- route: not another class's or race's, and not a route choice it
        -- didn't take. Cuts, distances and "far ahead" are all measured in
        -- these steps.
        local chain, pos = {}, {}
        for _, p in ipairs(full) do
            if Engine:IsStepApplicable(p.guide.steps[p.idx]) then
                chain[#chain + 1] = p
                pos[p.guide.id .. "#" .. p.idx] = #chain
            end
        end
        if #chain == 0 then return end -- nothing on this chain for this character
        local cutAt = math.max(1, math.floor(#chain * cut))
        local at = chain[cutAt]
        -- History: route turn-ins before the cut, every 7th missed; quests
        -- picked up and not handed in are in the log, ready to hand in when
        -- all their objectives on the route come before the cut; one stray
        -- quest done far ahead.
        local turnins, accepted, lastObjective = 0, {}, {}
        for p = 1, #chain do
            local st = chain[p].guide.steps[chain[p].idx]
            if st.action == "COMPLETE" and st.questId then lastObjective[st.questId] = p end
        end
        for p = 1, cutAt - 1 do
            local st = chain[p].guide.steps[chain[p].idx]
            if st.action == "ACCEPT" and st.questId then accepted[st.questId] = true end
            if st.action == "TURNIN" and st.questId then
                turnins = turnins + 1
                accepted[st.questId] = nil
                if turnins % 7 ~= 0 then completedQuests[st.questId] = true end
            end
        end
        for q in pairs(accepted) do
            if not completedQuests[q] then
                onQuest[q] = true
                if lastObjective[q] and lastObjective[q] < cutAt then readyQuests[q] = true end
            end
        end
        for p = cutAt + 40, #chain do
            local st = chain[p].guide.steps[chain[p].idx]
            if st.action == "TURNIN" and st.questId then completedQuests[st.questId] = true; break end
        end
        Engine.completedQuests = {}
        for q in pairs(completedQuests) do Engine.completedQuests[q] = true end
        -- Level to match: the guide's range spread over the steps this
        -- character plays, and at least any level the route grinds to or
        -- asks for before this point (worked out here, not by StartAnywhere,
        -- so a wrong guess there shows up as a miss).
        do
            local gd = at.guide
            local lo, hi = tonumber(gd.minLevel) or 1, tonumber(gd.maxLevel) or 60
            local before, total = 0, 0
            local lvl = lo
            for i, st in ipairs(gd.steps) do
                if pos[gd.id .. "#" .. i] then
                    total = total + 1
                    if i < at.idx then
                        before = before + 1
                        if st.action == "GRIND" and tonumber(st.level) then lvl = math.max(lvl, tonumber(st.level)) end
                        if st.action == "ACCEPT" and tonumber(st.minLevel) then lvl = math.max(lvl, tonumber(st.minLevel)) end
                    end
                end
            end
            lvl = math.max(lvl, lo + (hi - lo) * before / math.max(1, total - 1))
            player.level = math.floor(math.min(lvl, hi))
        end
        player.map = at.guide.steps[at.idx].zoneMapId or player.map
        AetherGuideCharDB.routeChoices = nil
        fire("PLAYER_LOGIN")

        local s = SA:Suggest()
        local t = tally[paths and "last" or "first"]
        t.picks = t.picks + 1
        -- The same guide, on the path this character took.
        local sameGuide = s and s.guide.id == at.guide.id
        for group, id in pairs(sameGuide and paths and paths[s.guide.id] or {}) do
            if not (s.choices and s.choices[group] == id) then sameGuide = false end
        end
        -- How far off, in steps this character plays (a pick on a step that
        -- doesn't apply counts from the next one that does).
        local off
        if sameGuide then
            local k = s.idx
            while k <= #s.guide.steps and not pos[s.guide.id .. "#" .. k] do k = k + 1 end
            off = (pos[s.guide.id .. "#" .. k] or #chain + 1) - cutAt
        end
        if sameGuide and math.abs(off) <= 25 then t.close = t.close + 1 end
        out(("%-40s %3d%%%s: at %s #%d (level %d) -> %s #%s%s\n"):format(first.id, cut * 100,
            paths and " other path" or "", at.guide.id, at.idx,
            player.level, s and s.guide.id or "none", s and s.idx or "-",
            off and (" (%+d steps)"):format(off) or ""))
        if s then SA:Apply(s) end
        local moves, stuck = playToEnd()
        totalStuck = totalStuck + stuck
        out(("    played %d steps to the end, %d stuck, level %d\n"):format(moves, stuck, player.level))
end

for _, first in ipairs(starts) do
    local faction = first.faction == "Horde" and "Horde" or "Alliance"
    -- The chain, flattened into (guide, idx) positions.
    local full, guides, seenG, g = {}, {}, {}, first
    while g and not seenG[g.id] do
        seenG[g.id] = true
        guides[#guides + 1] = g
        for i = 1, #g.steps do full[#full + 1] = { guide = g, idx = i } end
        g = g.nextGuideId and Engine:GetGuide(g.nextGuideId)
    end
    for _, cut in ipairs(CUTS) do startAt(first, full, faction, cut, nil) end
    -- The same again for a character that took the last option of every
    -- route choice, without telling AetherGuide.
    local paths = lastOptions(guides)
    if paths then
        for _, cut in ipairs(CUTS) do startAt(first, full, faction, cut, paths) end
    end
end

-- Each chain from its start, skipping some quests on the way.
for _, first in ipairs(starts) do
    local faction = first.faction == "Horde" and "Horde" or "Alliance"
    newCharacter(faction, math.max(1, tonumber(first.minLevel) or 1))
    fire("PLAYER_LOGIN")
    AetherGuideCharDB.skippedSteps, AetherGuideCharDB.guideProgress = {}, {}
    Engine:SelectGuide(first.id)
    local moves, stuck, skips = playToEnd(9)
    local dropped = 0
    for _, list in pairs(AetherGuideCharDB.skippedSteps) do for _ in pairs(list) do dropped = dropped + 1 end end
    totalStuck = totalStuck + stuck
    out(("%-40s skipping quests: %d skipped, %d steps dropped in all, %d played, %d stuck, level %d\n"):format(
        first.id, skips, dropped, moves, stuck, player.level))
end

out(("\n%d starts, %d picked the same guide within 25 steps, %d stuck, %d Lua errors\n"):format(
    tally.first.picks, tally.first.close, totalStuck, #errors))
if tally.last.picks > 0 then
    out(("%d starts on the other route choices, %d picked the same guide and path within 25 steps\n"):format(
        tally.last.picks, tally.last.close))
end
for i = 1, math.min(5, #errors) do out("  error: " .. errors[i] .. "\n") end
os.exit(#errors == 0 and 0 or 1)
