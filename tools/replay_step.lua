-- Replays a failed step offline (9.0, 9104): each exported step report
-- ("AGR1 ..." from /ag report export) carries a small fixture of what decided
-- the step (level, class, race, side, the quests it names and their state).
-- This runs the engine's eligibility rules on it, with no game at all, and
-- says whether it gets what the game got.
--
--   lua5.1 tools/replay_step.lua export.txt [step id]
--
-- Exits 0 when every replay agrees, 1 when one doesn't, 2 on bad usage.
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\][^/\\]*$") or "."
local GR = dofile(here .. "/tools/reliability_stub.lua")(here)

local file, only = arg and arg[1], arg and arg[2]
if not file then io.stderr:write("usage: lua5.1 tools/replay_step.lua <export.txt> [step id]\n"); os.exit(2) end
local h = io.open(file, "rb")
if not h then io.stderr:write("can't read " .. file .. "\n"); os.exit(2) end
local entries = GR.Parse(h:read("*a"))
h:close()

local bad, n = 0, 0
for _, e in ipairs(entries) do
    local fx = e.fixture
    if type(fx) == "table" and (not only or fx.sid == only) then
        n = n + 1
        local agrees, r = GR.ReplayAgrees(fx)
        local ex = fx.expect or {}
        print(("%s %s: applies %s, %s%s (the game saw: applies %s, %s)"):format(tostring(fx.guide), tostring(fx.sid),
            tostring(r.applicable), tostring(r.availability), r.why and (" because " .. r.why) or "",
            tostring(ex.applicable), tostring(ex.availability)))
        if not agrees then bad = bad + 1; print("  DIFFERS") end
    end
end
print(("%d replayed, %d differ"):format(n, bad))
os.exit(bad == 0 and 0 or 1)
