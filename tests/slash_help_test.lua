-- /ag help (SlashHelp.lua): every command, grouped by topic and short, with
-- the same wording style everywhere.
-- Run from the repo root: lua5.1 tests/slash_help_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()
local Help = Engine.SlashHelp

local passed, failed = 0, 0
local realPrint = print
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; realPrint("  ok   " .. name)
    else failed = failed + 1; realPrint("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
realPrint("AetherGuide: /ag help")

local function Capture(fn)
    local out = {}
    print = function(...) local t = {}; for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end; out[#out + 1] = table.concat(t, " ") end
    local ok, err = pcall(fn)
    print = realPrint
    assert(ok, err)
    return out
end

local inTopic, hiddenWord = {}, {}
for _, t in ipairs(Help.TOPICS) do
    for _, w in ipairs(t.words) do
        assert(not inTopic[w], w .. " is in two topics")
        inTopic[w] = t.id
        if t.hidden then hiddenWord[w] = true end
    end
end

test("every command a player can type is in a topic", function()
    local missing = {}
    for w, cmd in pairs(Engine.slashCommands) do
        if not cmd.hidden and not inTopic[w] then missing[#missing + 1] = w end
    end
    for _, w in ipairs(Engine.Housekeeping and Engine.Housekeeping.BUILT_IN or {}) do
        if not inTopic[w] then missing[#missing + 1] = w end
    end
    table.sort(missing)
    assert(#missing == 0, "add these to a topic in SlashHelp.lua: " .. table.concat(missing, ", "))
end)

test("every command a topic names exists and has a line", function()
    for w in pairs(inTopic) do
        local line = Help:Line(w)
        assert(line and line ~= "", "/ag " .. w .. " has no help line (or doesn't exist)")
    end
end)

test("help lines are short, start small and don't end in a full stop", function()
    local proper = { Forever = true }
    for w in pairs(inTopic) do
        local line = Help:Line(w)
        local first = line:match("^(%a+)")
        assert(not line:find("^/ag " .. w .. "[ :]"), "/ag " .. w .. " repeats its own name first: " .. line)
        assert(not (first and first:match("^%u") and not proper[first]), "/ag " .. w .. " starts with a capital: " .. line)
        assert(not line:find("%.$") or line:find("%.%.%.$"), "/ag " .. w .. " ends with a full stop: " .. line)
        assert(#line <= 160, "/ag " .. w .. " is too long: " .. line)
    end
end)

test("/ag help is one line per topic and names every command", function()
    local out = Capture(function() SlashCmdList.AETHERGUIDE("help") end)
    assert(#out <= #Help.TOPICS + 2, #out .. " lines")
    local all = table.concat(out, "\n")
    for w in pairs(inTopic) do
        if not hiddenWord[w] then
            assert(all:find("[ ,:]" .. w .. "[,\n]") or all:find("[ ,:]" .. w .. "$"), w .. " missing from /ag help")
        end
    end
    assert(all:find("help routemaker", 1, true), "points at the route-maker tools")
end)

test("route-maker tools: left out of /ag help and all, listed by /ag help routemaker", function()
    local over = table.concat(Capture(function() SlashCmdList.AETHERGUIDE("help") end), "\n")
    local all = table.concat(Capture(function() SlashCmdList.AETHERGUIDE("help all") end), "\n")
    local rm = table.concat(Capture(function() SlashCmdList.AETHERGUIDE("help routemaker") end), "\n")
    for _, w in ipairs({ "routeopt", "markdiscovery", "referencepoint", "validate", "experimental" }) do
        assert(not over:find("[ ,:]" .. w .. "[,\n]") and not over:find("[ ,:]" .. w .. "$"), w .. " in /ag help")
        assert(not all:find("/ag " .. w .. ":", 1, true), w .. " in /ag help all")
        assert(rm:find("/ag " .. w, 1, true), w .. " missing from /ag help routemaker")
    end
    local one = Capture(function() SlashCmdList.AETHERGUIDE("help experimental") end)
    assert(#one == 1 and one[1]:find("experimental", 1, true), "a single command still answers")
    for _, t in ipairs(Help:Topics()) do assert(t.id ~= "more" or not t.words[1] or not hiddenWord[t.words[1]], "not under More") end
end)

test("/ag help <topic>, <command> and all", function()
    local q = table.concat(Capture(function() SlashCmdList.AETHERGUIDE("help quests") end), "\n")
    assert(q:find("/ag bank", 1, true) and q:find("/ag smart", 1, true), q)
    local one = Capture(function() SlashCmdList.AETHERGUIDE("help skip") end)
    assert(#one == 1 and one[1]:find("skip the step", 1, true), table.concat(one, "\n"))
    local all = Capture(function() SlashCmdList.AETHERGUIDE("help all") end)
    assert(#all > 150, "everything: " .. #all)
    local none = Capture(function() SlashCmdList.AETHERGUIDE("help zzqq") end)
    assert(none[1]:find("zzqq", 1, true), none[1])
end)

test("an unknown command shows the topics", function()
    local out = Capture(function() SlashCmdList.AETHERGUIDE("qqqqqqqq") end)
    assert(table.concat(out, "\n"):find("Your guide", 1, true), table.concat(out, "\n"))
end)

test("a pack's command no topic names still shows, under More", function()
    Engine:RegisterSlash("zzpackthing", function() end, "a pack's own command")
    local t = Help:Topics()
    assert(t[#t].id == "more" and t[#t].words[1] == "zzpackthing", "under More")
    Engine.slashCommands.zzpackthing = nil
end)

test("/ag rewards plan reaches the reward plan; /ag rewards alone is still the switch", function()
    local before = AetherGuideDB.autoPickReward
    local out = Capture(function() SlashCmdList.AETHERGUIDE("rewards plan") end)
    assert(AetherGuideDB.autoPickReward == before, "plan doesn't flip the switch")
    assert(table.concat(out, "\n"):find("reward", 1, true), table.concat(out, "\n"))
    Capture(function() SlashCmdList.AETHERGUIDE("rewards") end)
    assert(AetherGuideDB.autoPickReward ~= before, "the switch")
end)

test("no Lua errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

realPrint(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
