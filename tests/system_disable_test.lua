-- 9.0 9052: turning a system off (ProductSystems.lua) stops its optional
-- processing and keeps your data. With the whole add-on loaded:
--   * every game-event owner and timer that a system's own files register
--     is part of that system (or named below with why it stays on), so
--     turning the system off really stops it;
--   * with each system off, its game events reach none of its owners and its
--     timers don't run;
--   * turning a system off and on again leaves the saved data as it was.
-- Run from the repo root: lua5.1 tests/system_disable_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()

-- Which file registers each event owner, timer and command.
local src = { owners = {}, tasks = {}, words = {} }
local function Caller()
    for i = 3, 12 do
        local info = debug.getinfo(i, "S")
        if not info then return "?" end
        local s = info.short_src:gsub("^%./", "")
        if not (s:find("system_disable_test", 1, true) or s:find("Foundation.lua", 1, true) or s:find("Development.lua", 1, true)
            or s:find("Registry.lua", 1, true) or s:find("Core.lua", 1, true)) then return s end
    end
    return "?"
end
local hooked = false
local function Hook()
    local E = AetherGuide
    if hooked or not (E and E.OnGameEvent and E.RegisterNavigationTask and E.RegisterSlash and E.EventFrame) then return end
    hooked = true
    local oge, rnt, rs, ef = E.OnGameEvent, E.RegisterNavigationTask, E.RegisterSlash, E.EventFrame
    E.OnGameEvent = function(self, ev, owner, ...) src.owners[tostring(owner)] = src.owners[tostring(owner)] or Caller(); return oge(self, ev, owner, ...) end
    E.EventFrame = function(self, owner, ...) src.owners[tostring(owner)] = src.owners[tostring(owner)] or Caller(); return ef(self, owner, ...) end
    E.RegisterNavigationTask = function(self, id, ...) src.tasks[id] = src.tasks[id] or Caller(); return rnt(self, id, ...) end
    E.RegisterSlash = function(self, w, ...) src.words[w] = src.words[w] or Caller(); return rs(self, w, ...) end
end
function geterrorhandler() return function(msg) UI.errors[#UI.errors + 1] = tostring(msg) end end
local NS = {}
for _, file in ipairs(UI.tocFiles()) do
    local chunk = assert(loadfile((file:gsub("\\", "/"))))
    local ok, err = pcall(chunk, "AetherGuide", NS)
    if not ok then UI.errors[#UI.errors + 1] = file .. ": " .. tostring(err) end
    Hook()
end
local E = AetherGuide
UI.login()
local PS = E.ProductSystems

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: turning systems off")

-- Owners and timers in a system's files that stay on, and why.
local STAYS = {
    QuestIntel = "the quest data the guide itself reads (where you are, quest levels)",
    Walkthrough = "dungeon walkthroughs are guides: switching to one is the guide itself",
    WalkthroughWing = "the walkthrough's own step tracking",
    HardcoreCompanion = "danger warnings are never turned off",
    RecoveryRoute = "the way back to your corpse is a danger aid",
    adventureGps = "it also points the arrow back to the route",
    Helpers = "the buy step's helper only notes whether the auction house is open",
}

test("every event owner and timer of a system's own files is part of that system", function()
    local fileSystem = {}
    for _, s in ipairs(PS.SYSTEMS) do
        for _, w in ipairs(s.words or {}) do
            local f = src.words[w]
            if f then fileSystem[f] = fileSystem[f] or {}; fileSystem[f][s.id] = true end
        end
    end
    local ownerOf, taskOf = {}, {}
    for _, s in ipairs(PS.SYSTEMS) do
        for _, o in ipairs(s.owners or {}) do ownerOf[o] = s.id end
        for _, t in ipairs(s.tasks or {}) do taskOf[t] = s.id end
    end
    local function One(set)
        local n, id = 0, nil
        for k in pairs(set or {}) do n = n + 1; id = k end
        return n == 1 and id or nil
    end
    local missing = {}
    for o, f in pairs(src.owners) do
        local sys = One(fileSystem[f])
        if sys and not ownerOf[o] and not STAYS[o] then missing[#missing + 1] = ("owner %s (%s) belongs to %s"):format(o, f, sys) end
    end
    for t, f in pairs(src.tasks) do
        local sys = One(fileSystem[f])
        if sys and not taskOf[t] and not STAYS[t] then missing[#missing + 1] = ("timer %s (%s) belongs to %s"):format(t, f, sys) end
    end
    table.sort(missing)
    assert(#missing == 0, table.concat(missing, "; "))
end)

-- Saved data as one sorted text, without the system choices themselves.
local function Dump(v, seen, depth)
    if type(v) ~= "table" then return tostring(v) end
    if depth > 12 then return "{...}" end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do
        if not (depth == 0 and (k == "product" or k == "productUsage")) then
            out[#out + 1] = tostring(k) .. "=" .. Dump(v[k], seen, depth + 1)
        end
    end
    return "{" .. table.concat(out, ",") .. "}"
end
local function Saved() return Dump(AetherGuideDB, {}, 0) .. "|" .. Dump(AetherGuideCharDB, {}, 0) end

-- Every system: off, its events go to none of its owners, its timers wait, nothing saved changes; on again.
local runs = {}
local noteRun = AetherGuide.NoteRun
AetherGuide.NoteRun = function(who) runs[who] = true; return noteRun(who) end
local taskRuns = {}

test("with a system off its events reach none of its owners and its timers wait; your data stays", function()
    PS:AllOn()
    local owners = E:GameEventOwners()
    local problems = {}
    for _, s in ipairs(PS.SYSTEMS) do
        local before = Saved()
        PS:Set(s.id, false)
        if Saved() ~= before then problems[#problems + 1] = s.id .. ": turning it off changed saved data" end
        runs = {}
        local fired = {}
        for _, o in ipairs(s.owners or {}) do
            for _, ev in ipairs(owners[o] or {}) do
                if not fired[ev] then fired[ev] = true; pcall(UI.fire, ev, "player") end
            end
        end
        for _, o in ipairs(s.owners or {}) do
            if runs[o] then problems[#problems + 1] = s.id .. ": " .. o .. " still ran" end
        end
        for _, t in ipairs(s.tasks or {}) do
            if E.pausedNavigationTasks[t] ~= s.id then problems[#problems + 1] = s.id .. ": timer " .. t .. " not paused" end
        end
        local off = Saved()
        PS:Set(s.id, true)
        if Saved() ~= off then problems[#problems + 1] = s.id .. ": turning it on changed saved data" end
        for _, o in ipairs(s.owners or {}) do
            local d = E.disabledFeatures[o]
            if type(d) == "table" and d.chosen then problems[#problems + 1] = s.id .. ": " .. o .. " still off" end
        end
    end
    assert(#problems == 0, table.concat(problems, "; "))
end)

test("the newly listed owners are off with their system", function()
    PS:AllOn()
    for owner, sys in pairs({ AuctionPrices = "gold", Mastery = "travel", Pace = "leveling", QuestRate = "leveling",
        AdventurePlanning = "director" }) do
        PS:Set(sys, false)
        local d = E.disabledFeatures[owner]
        assert(type(d) == "table" and d.chosen and d.system == sys, owner .. " off with " .. sys)
        PS:Set(sys, true)
        assert(E.disabledFeatures[owner] == nil, owner .. " back")
    end
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
