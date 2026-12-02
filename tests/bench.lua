-- How much work the engine does while you play: plays every route like
-- tests/simulate.lua does and, between steps, runs the once-a-second ticker
-- a few times while you walk to the step and while you stand there. Counts
-- the game API calls the engine makes, the memory it allocates and the time
-- it takes. Not a pass/fail test (CI runs tests/*_test.lua); run it by hand
-- before and after a change that touches what runs often.
--
-- Usage, from the repo root:
--   lua5.1 tests/bench.lua                         (the free starter routes)
--   lua5.1 tests/bench.lua path/to/Alliance_Campaign_12_60.lua ...

-- Frame clock: GetTime() is the same within one frame, like in the game.
local clock = 0
function GetTime() return clock end
local tick
C_Timer = {
    NewTicker = function(_, fn) tick = fn; return { Cancel = function() end } end,
    After = function() end,
}

local H = dofile("tests/harness.lua")()
local Engine, fire, player = H.Engine, H.fire, H.player
geterrorhandler = function() return function(msg) io.stderr:write(tostring(msg), "\n") end end
print = function() end

local files = { ... }
if #files == 0 then
    for line in io.lines("AetherGuide_Starter/AetherGuide_Starter.toc") do
        if line:match("%.lua$") then files[#files + 1] = "AetherGuide_Starter/" .. line end
    end
end
for _, f in ipairs(files) do assert(loadfile(f))("AetherGuide_Bench", {}) end
assert(tick, "the engine didn't start its ticker")

-- Count calls into the stand-in game API.
local calls = {}
local function counted(tbl, name, label)
    local real = tbl[name]
    tbl[name] = function(...)
        calls[label] = (calls[label] or 0) + 1
        return real(...)
    end
end
counted(C_Map, "GetPlayerMapPosition", "C_Map.GetPlayerMapPosition")
counted(C_Map, "GetWorldPosFromMapPos", "C_Map.GetWorldPosFromMapPos")
counted(C_Map, "GetBestMapForUnit", "C_Map.GetBestMapForUnit")
counted(_G, "UnitClass", "UnitClass")
counted(C_QuestLog, "IsOnQuest", "C_QuestLog.IsOnQuest")
local evals = 0
local realEval = Engine.EvaluateProgress
Engine.EvaluateProgress = function(...) evals = evals + 1; return realEval(...) end

local onQuest, readyQuests, completedQuests, items = H.onQuest, H.readyQuests, H.completedQuests, H.items
local function reset(faction)
    for _, t in ipairs({ completedQuests, onQuest, readyQuests, H.objectives }) do
        for k in pairs(t) do t[k] = nil end
    end
    Engine.completedQuests = {}
    player.class, player.race, player.faction, player.level = "WARRIOR", faction == "Horde" and "Orc" or "Human", faction, 1
    Engine.knownLevel = nil
    AetherGuideCharDB.guideProgress, AetherGuideCharDB.skippedSteps = {}, {}
end

local function act(step)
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

local function ticks(n)
    for _ = 1, n do clock = clock + 1; tick() end
end

local pointed, starts = {}, {}
for _, g in pairs(Engine:GetAllGuides()) do if g.nextGuideId then pointed[g.nextGuideId] = true end end
for id, g in pairs(Engine:GetAllGuides()) do if not pointed[id] then starts[#starts + 1] = g end end
table.sort(starts, function(a, b) return a.id < b.id end)

local WALK_TICKS, STAND_TICKS = 3, 3
collectgarbage("collect")
collectgarbage("stop")
local mem0, t0, moves = collectgarbage("count"), os.clock(), 0
for _, first in ipairs(starts) do
    reset(first.faction == "Horde" and "Horde" or "Alliance")
    player.level = math.max(1, tonumber(first.minLevel) or 1)
    Engine:SelectGuide(first.id)
    local seen, guard = {}, 0
    while guard < 20000 do
        guard = guard + 1
        local step, idx, guide = Engine:GetActiveStep()
        if not guide or not step then break end
        local key = guide.id .. "#" .. idx
        seen[key] = (seen[key] or 0) + 1
        if seen[key] > 2 then
            Engine:SkipStep()
            seen[key] = -1000
        else
            -- Walk there (the ticker runs while you move), arrive, stand still.
            if step.zoneMapId and step.x then
                local fx, fy = player.x, player.y
                local tx, ty = step.x / 100, step.y / 100
                if player.map ~= step.zoneMapId then fx, fy = tx, ty end
                player.map = step.zoneMapId
                for k = 1, WALK_TICKS do
                    player.x, player.y = fx + (tx - fx) * k / WALK_TICKS, fy + (ty - fy) * k / WALK_TICKS
                    ticks(1)
                end
            end
            act(step)
            ticks(STAND_TICKS)
            moves = moves + 1
        end
    end
end
local elapsed, mem = os.clock() - t0, collectgarbage("count") - mem0
collectgarbage("restart")

io.write(("%d routes, %d steps played, %d ticks, %d evaluations\n"):format(#starts, moves, clock, evals))
io.write(("time %.3f s, allocated %.0f KB\n"):format(elapsed, mem))
local names = {}
for k in pairs(calls) do names[#names + 1] = k end
table.sort(names)
for _, k in ipairs(names) do io.write(("  %-30s %9d\n"):format(k, calls[k])) end
