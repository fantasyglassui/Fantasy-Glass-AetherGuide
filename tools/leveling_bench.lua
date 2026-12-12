-- Leveling campaign benchmark (8.0, 8154 and 8160): plays route files with
-- the engine's simulator (tests/simulate.lua: stuck steps, turn-ins done)
-- and the leveling lab (LevelingLab.lua: quest experience, levels reached,
-- time by the route planner's time model) and prints one table, every
-- route under identical assumptions.
--
-- Usage, from the engine repo root:
--   lua5.1 tools/leveling_bench.lua [--xp <xp table>] [--kills <ratio>] [--parts] <route files...>
--
--   --xp     a quest XP table to read as text: QuestieDB's
--            support/Forever/QuestXP/xpDB-classic.lua ("[id] = {level, xp}")
--            or a pack's RouteData.lua (questXP = { [id] = { level, xp } }).
--            Nothing in it is run. Without it only the packs' own RouteData
--            (if one of the files is a RouteData.lua) gives quest XP.
--   --kills  monsters on the way, as a share of the quests' XP (default 1:
--            the route planner's assumption). 0 counts quests only.
--   --parts  a line for every part (guide) of each route too.
-- With no route files it plays the free starter routes.
-- The table: route, steps played, stuck steps (the engine's play), turn-ins
-- done, start and end level (quest XP plus the assumptions above), the
-- share of hand-ins with known XP, level gaps (pickups above the level the
-- quests reach), hours of route and of level-up stops, and the total.
-- Unknown quest XP counts as nothing: never made up.

local args = { ... }
local files, xpFile, kills, showParts = {}, nil, 1, false
local i = 1
while i <= #args do
    local a = args[i]
    if a == "--xp" then xpFile = args[i + 1]; i = i + 1
    elseif a == "--kills" then kills = tonumber(args[i + 1]) or 1; i = i + 1
    elseif a == "--parts" then showParts = true
    else files[#files + 1] = a end
    i = i + 1
end

-- Quest XP read from text: "[id] = {level, xp}" or "[id] = { level, xp }".
local function ReadXP(path)
    local out, n = {}, 0
    local f = path and io.open(path, "r")
    if not f then return out, 0 end
    local text = f:read("*a")
    f:close()
    local body = text:match("questXP%s*=%s*(%b{})") or text
    for q, lvl, xp in body:gmatch("%[(%d+)%]%s*=%s*{%s*(%d+)%s*,%s*(%d+)") do
        q, lvl, xp = tonumber(q), tonumber(lvl), tonumber(xp)
        if lvl > 0 and xp > 0 then out[q] = { lvl, xp }; n = n + 1 end
    end
    return out, n
end

print = function() end -- the add-on's own chat lines stay out of the table
local results = {}
local xp, nxp = ReadXP(xpFile)
if xpFile and nxp == 0 then io.stderr:write("no quest XP found in " .. xpFile .. "\n") end

-- The simulator's hooks: keep its own lines quiet, hear each route it plays.
SIM_OUT = function() end
SIM_NO_EXIT = true
SIM_AFTER_PLAY = function(r)
    local E = AetherGuide
    local Lab = E.LevelingLab
    local RD = E.RouteData
    for q, v in pairs(xp) do if not RD.questXP[q] then RD.questXP[q] = v end end
    Lab:Forget()
    local ctx = Lab:Context({ level = math.max(1, tonumber(r.first.minLevel) or 1), xp = 0, killRatio = kills })
    ctx.minutes = Lab.MapMinutes
    local run = Lab.NewRun(ctx)
    local s = Lab.PlayAll(run, Lab.Chain(r.first))
    results[#results + 1] = { id = r.first.id .. r.label, sim = r, s = s }
end

local engineFiles = { "GuideMapDimensions.lua", "Pace.lua", "ClassTime.lua", "QuestRate.lua", "QuestXP.lua", "RouteData.lua", "DataLayer.lua", "LevelingLab.lua" }
SIM_EXTRA_FILES = engineFiles
-- Quest levels: the engine's quest names add-on (read by the engine itself).
SIM_EXTRA_FILES[#SIM_EXTRA_FILES + 1] = "AetherGuide_QuestNames/QuestNames.lua"

local sim = assert(loadfile("tests/simulate.lua"))
local summary = sim(unpack(files))

local function H(m) return ("%.1f"):format((m or 0) / 60) end
io.write(("Leveling benchmark: quest XP for %d quests%s, monsters on the way %d%% of quest XP, one same-level kill a minute for level-up stops.\n")
    :format(nxp + (function() local n = 0; for _ in pairs(AetherGuide.RouteData.questXP) do n = n + 1 end; return n - nxp end)(),
        xpFile and (" from " .. xpFile) or "", math.floor(kills * 100 + 0.5)))
io.write("Hours are the route planner's time model: for comparing routes, not a promise.\n\n")
io.write(("%-48s %6s %5s %11s %7s %6s %4s %6s %6s %6s\n"):format("route", "steps", "stuck", "turn-ins", "levels", "known", "gaps", "route", "grind", "total"))
table.sort(results, function(a, b) return a.id < b.id end)
for _, r in ipairs(results) do
    local s, m = r.s, r.sim
    io.write(("%-48s %6d %5d %5d/%-5d %3d-%-3d %5d%% %4d %6s %6s %6s\n"):format(r.id:sub(1, 48), m.moves, m.stuck, m.got, m.want,
        s.startLevel, s.endLevel, math.floor(s.knownShare * 100 + 0.5), #s.gaps, H(s.routeMinutes), H(s.grindMinutes), H(s.minutes)))
    if showParts then
        for _, p in ipairs(s.parts) do
            io.write(("    %-44s %3d-%-3d %4d stuck %6s h\n"):format(tostring(p.title):sub(1, 44), p.startLevel, p.endLevel or p.startLevel,
                p.stuck, H(p.minutes + p.grindMinutes)))
        end
    end
end
local errors = summary and summary.errors or 0
io.write(("\n%d routes, %d stuck steps, %d Lua errors\n"):format(#results, summary and summary.stuck or 0, errors))
os.exit(errors == 0 and 0 or 1)
