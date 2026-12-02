-- Start-anywhere simulator: for each route chain, makes pretend characters
-- part-way through it (quests before that point turned in, with a few
-- missed and one stray done far ahead, quests in progress in the log, level
-- to match), asks AetherGuide where to start, takes the offer and plays the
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
local totalStuck, picks, close = 0, 0, 0
for _, first in ipairs(starts) do
    local faction = first.faction == "Horde" and "Horde" or "Alliance"
    -- The chain, flattened into (guide, idx) positions.
    local chain, seenG, g = {}, {}, first
    while g and not seenG[g.id] do
        seenG[g.id] = true
        for i = 1, #g.steps do chain[#chain + 1] = { guide = g, idx = i } end
        g = g.nextGuideId and Engine:GetGuide(g.nextGuideId)
    end
    for _, cut in ipairs(CUTS) do
        local at = chain[math.max(1, math.floor(#chain * cut))]
        newCharacter(faction, 1)
        -- History: route turn-ins before the cut, every 7th missed; one stray done ahead.
        local turnins, accepted = 0, {}
        for p = 1, #chain do
            local pos = chain[p]
            local s = pos.guide.steps[pos.idx]
            if p < math.floor(#chain * cut) and Engine:IsStepApplicable(s) then
                if s.action == "ACCEPT" and s.questId then accepted[s.questId] = true end
                if s.action == "TURNIN" and s.questId then
                    turnins = turnins + 1
                    accepted[s.questId] = nil
                    if turnins % 7 ~= 0 then completedQuests[s.questId] = true end
                end
            end
        end
        for q in pairs(accepted) do if not completedQuests[q] then onQuest[q] = true end end
        for p = math.floor(#chain * cut) + 40, #chain do
            local s = chain[p].guide.steps[chain[p].idx]
            if s.action == "TURNIN" and s.questId and Engine:IsStepApplicable(s) then completedQuests[s.questId] = true; break end
        end
        Engine.completedQuests = {}
        for q in pairs(completedQuests) do Engine.completedQuests[q] = true end
        player.level = math.floor(SA:ExpectedLevel(at.guide, at.idx))
        player.map = at.guide.steps[at.idx].zoneMapId or player.map
        fire("PLAYER_LOGIN")

        local s = SA:Suggest()
        picks = picks + 1
        local sameGuide = s and s.guide.id == at.guide.id
        local off = sameGuide and (s.idx - at.idx) or nil
        if sameGuide and math.abs(off) <= 25 then close = close + 1 end
        out(("%-40s %3d%%: at %s #%d (level %d) -> %s #%s%s\n"):format(first.id, cut * 100, at.guide.id, at.idx,
            player.level, s and s.guide.id or "none", s and s.idx or "-",
            off and (" (%+d steps)"):format(off) or ""))
        if s then SA:Apply(s) end
        local moves, stuck = playToEnd()
        totalStuck = totalStuck + stuck
        out(("    played %d steps to the end, %d stuck, level %d\n"):format(moves, stuck, player.level))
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

out(("\n%d starts, %d picked the same guide within 25 steps, %d stuck, %d Lua errors\n"):format(picks, close, totalStuck, #errors))
for i = 1, math.min(5, #errors) do out("  error: " .. errors[i] .. "\n") end
os.exit(#errors == 0 and 0 or 1)
