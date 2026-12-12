-- 4.5 performance pass, whole add-on: what runs every frame after you log
-- in, and the timers that replaced every-frame OnUpdate scripts.
-- Run from the repo root: lua5.1 tests/perf_load_test.lua
dofile("tests/harness.lua")                       -- the WoW API stand-ins only
local UI = dofile("tests/uistub.lua")
UI.installFull()

-- Remember who starts each ticker and how often it runs.
local tickers = {}
local realTicker = C_Timer.NewTicker
C_Timer.NewTicker = function(sec, fn, n)
    local info = debug.getinfo(2, "S")
    local src = info and info.short_src or "?"
    if src:find("Development.lua", 1, true) then -- Engine.Every: the caller one level up
        info = debug.getinfo(3, "S"); src = info and info.short_src or src
    end
    local t = realTicker(sec, fn, n)
    tickers[#tickers + 1] = { src = (src:gsub("^%./", "")), sec = sec, t = t }
    return t
end
local frames = {}
local realCreate = CreateFrame
CreateFrame = function(...)
    local f = realCreate(...)
    -- The file that asked for the frame (AetherGuide:EventFrame makes it in Foundation.lua for them).
    local level, info = 2, debug.getinfo(2, "S")
    while info and info.short_src:find("Foundation.lua", 1, true) do level = level + 1; info = debug.getinfo(level, "S") end
    f.src = info and info.short_src:gsub("^%./", "") or "?"
    frames[#frames + 1] = f
    return f
end

local Engine = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, m) if a ~= b then error((m or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function live(src, sec)
    local n = 0
    for _, t in ipairs(tickers) do
        if t.src == src and t.sec == sec and not t.t.cancelled then n = n + 1 end
    end
    return n
end
print("Performance: the whole add-on")

test("logging in raises no error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

test("only the navigation scheduler runs every frame after login", function()
    -- Background jobs started at login (E:AddJob) run until they finish, then
    -- their frame hides; let them finish first, then nothing else may be left.
    for _ = 1, 5000 do
        if #Engine:JobsPending() == 0 then break end
        Engine:RunJobsOnce(0.016)
    end
    eq(#Engine:JobsPending(), 0, "background jobs finish")
    Engine:RunJobsOnce(0.016) -- an empty run hides the job frame
    local every = {}
    for _, f in ipairs(frames) do
        if f.scripts.OnUpdate and UI.shown(f) then every[#every + 1] = f.src end
    end
    table.sort(every)
    eq(table.concat(every, ", "), "Development.lua", "OnUpdate scripts")
end)

test("crowd detours, pace and splits saves, zone crowds use timers", function()
    eq(live("Detours.lua", Engine.Detours and Engine.Detours.SCAN or 5), 1, "detours every 5 s")
    eq(live("Pace.lua", 60), 1, "pace saved every minute")
    eq(live("Splits.lua", 60), 1, "splits saved every minute")
    eq(live("ZoneCrowds.lua", 10), 1, "zone crowds every 10 s")
end)

test("turning zone crowds off stops its timer, on starts one", function()
    Engine:SetSetting("zoneCrowds", false)
    eq(live("ZoneCrowds.lua", 10), 0, "off")
    Engine:SetSetting("zoneCrowds", true)
    eq(live("ZoneCrowds.lua", 10), 1, "on")
    Engine:SetSetting("zoneCrowds", true)
    eq(live("ZoneCrowds.lua", 10), 1, "on twice is still one timer")
end)

test("the timers still do their work", function()
    local saved, ticked = 0, 0
    local P, S = Engine.Pace, Engine.Splits
    local realSave, realTick = P.SaveSession, S.Tick
    P.SaveSession = function() saved = saved + 1 end
    S.Tick = function() ticked = ticked + 1 end
    UI.runTimers(1)
    P.SaveSession, S.Tick = realSave, realTick
    assert(saved >= 1, "pace saved")
    assert(ticked >= 1, "splits saved")
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
