-- The guide format round-trip fuzzer (9.0, 9286): generates valid and
-- malformed guides and share text from a seed, a bounded number of them,
-- and checks that the guide format's parsers stay safe:
--   * GuideFormat.Validate never raises, whatever it's given, and says ok
--     only for a guide that also exports;
--   * every guide it says ok writes out as share text (AG2:...) and as a
--     guide file, and both read back to exactly the same share text;
--   * every malformed guide is refused (it never says ok for one), and
--     every damaged or random share text is refused or read back as a
--     guide that passes, never raising an error.
--
--   lua5.1 tools/fuzz_guides.lua [--count N] [--seed S] [--verbose]
--
-- N is at most 5000 cases (default 400), each guide at most 40 steps and
-- each string at most 300 bytes, so a run is quick and the same seed gives
-- the same cases. Prints one line per failure and a summary; exits 0 when
-- nothing failed, 1 when something did, 2 on bad usage. Used as a library
-- (tests/developer_kit_test.lua): local F = dofile("tools/fuzz_guides.lua")
-- then F.Run(E, { count = 200, seed = 7 }).
local Fuzz = { MAX_COUNT = 5000, MAX_STEPS = 40, MAX_STRING = 300 }

-- A small deterministic generator (a linear congruential one), the same on every Lua.
function Fuzz.Random(seed)
    local state = (tonumber(seed) or 1) % 2147483647
    if state <= 0 then state = state + 2147483646 end
    local r = {}
    function r.next() state = (state * 16807) % 2147483647; return state end
    function r.int(lo, hi) return lo + r.next() % (hi - lo + 1) end
    function r.pick(list) return list[r.int(1, #list)] end
    function r.chance(p) return r.next() % 1000 < p * 1000 end
    function r.text(min, max, raw)
        local n, out = r.int(min, math.min(max, Fuzz.MAX_STRING)), {}
        for i = 1, n do out[i] = string.char(raw and r.int(0, 255) or r.int(32, 126)) end
        return table.concat(out)
    end
    return r
end

local ACTIONS = { "ACCEPT", "COMPLETE", "TURNIN", "TRAVEL", "FLY", "HEARTH", "TRAIN", "CHECKLIST", "ACQUIRE", "EQUIP", "BUY", "GRIND" }

-- One valid step for action a. Pure.
local function Step(r, a, i)
    local s = { action = a, zoneMapId = r.int(1400, 1460), x = r.int(0, 1000) / 10, y = r.int(0, 1000) / 10 }
    if a == "ACCEPT" or a == "COMPLETE" or a == "TURNIN" then s.questId = r.int(1, 30000); s.note = "Quest " .. s.questId .. ": " .. r.text(0, 40) end
    if a == "ACQUIRE" or a == "EQUIP" or a == "BUY" then s.itemId = r.int(1, 300000); s.count = r.int(1, 20) end
    if a == "GRIND" then s.level = r.int(1, 60) end
    if r.chance(0.3) then s.note = r.text(0, 80) end
    if r.chance(0.2) then s.optional = r.chance(0.5) end
    if r.chance(0.2) then s.stepId = "s" .. i .. "_" .. r.int(1, 999) end
    if r.chance(0.1) then s.x_custom = { r.int(1, 9), r.text(0, 10) } end
    if r.chance(0.1) then s.class = r.pick({ "WARRIOR", "MAGE", { "PRIEST", "DRUID" } }) end
    return s
end

-- A valid guide. Pure.
function Fuzz.ValidGuide(r, n)
    local g = { id = "fuzz_" .. n .. "_" .. r.int(1, 99999), title = "Fuzz " .. r.text(1, 30), faction = r.pick({ "Alliance", "Horde", "Both" }),
        minLevel = r.int(1, 30), steps = {} }
    g.maxLevel = g.minLevel + r.int(0, 30)
    for i = 1, r.int(1, Fuzz.MAX_STEPS) do g.steps[i] = Step(r, r.pick(ACTIONS), i) end
    if r.chance(0.2) then g.category = r.text(1, 20) end
    if r.chance(0.1) then g.x_meta = { note = r.text(0, 50), list = { 1, 2.5, "three", true } } end
    return g
end

-- Ways to break a valid guide so the format must refuse it.
Fuzz.BREAKS = {
    function(g, r) g.id = r.pick({ 5, "", "bad|id", "a\nb" }) end,
    function(g) g.title = nil end,
    function(g, r) g.steps = r.pick({ {}, "steps", { [2] = { action = "TRAVEL", zoneMapId = 1, x = 1, y = 1 } } }) end,
    function(g, r) g.faction = r.pick({ "Neutral", 3, true }) end,
    function(g, r) g.minLevel = r.pick({ 0, 300, 1.5, -1, "10" }) end,
    function(g, r) g.steps[r.int(1, #g.steps)].action = r.pick({ "DANCE", 7, "accept" }) end,
    function(g, r) local s = g.steps[r.int(1, #g.steps)]; s.x = r.pick({ 101, -1, 0 / 0, math.huge, "50" }) end,
    function(g, r) local s = g.steps[r.int(1, #g.steps)]; s.action = "ACCEPT"; s.questId = r.pick({ 0, -5, 1.25, "12", 2 ^ 40 }) end,
    function(g, r) g.steps[r.int(1, #g.steps)] = r.pick({ "step", 42, false }) end,
    function(g, r) local s = g.steps[r.int(1, #g.steps)]; s.pre = r.pick({ { 0 }, { "q" }, 5 }) end,
    function(g, r) local s = g.steps[r.int(1, #g.steps)]; s.note = r.pick({ 5, {}, true }) end,
    -- Data the field rules don't look at, but that can't be written out.
    function(g) g.x_self = g end,
    function(g) g.x_fn = function() end end,
    function(g) g.steps[1].x_nan = 0 / 0 end,
    function(g) g.x_keys = { [true] = 1 } end,
    function(g) local deep = {}; local t = deep; for _ = 1, 40 do t.next = {}; t = t.next end; g.x_deep = deep end,
}

-- Share text that is damaged or random.
function Fuzz.BadText(r, good)
    local k = r.int(1, 6)
    if k == 1 then return r.text(0, 200, true) end
    if k == 2 then return "AG2:" .. r.text(0, 120) end
    if k == 3 and good then return good:sub(1, r.int(1, math.max(1, #good - 1))) end
    if k == 4 and good then
        local i = r.int(14, math.max(14, #good))
        return good:sub(1, i - 1) .. string.char(r.int(32, 126)) .. good:sub(i + 1)
    end
    if k == 5 then return "AG2:00000000:m1:s2:ids" .. r.int(1, 9) .. ":" .. r.text(0, 20) end
    return "AG2:" .. ("%08x"):format(r.int(0, 2147483646)) .. ":" .. r.text(0, 60, true)
end

-- Reads a guide file's text (what ExportGuideToLua writes) in a closed box.
local function ReadLua(text)
    local chunk = loadstring(text)
    if not chunk then return nil end
    local found
    setfenv(chunk, { AetherGuide = { RegisterGuide = function(_, g) found = g end } })
    local ok = pcall(chunk)
    return ok and found or nil
end

-- Runs the cases against E (an AetherGuide with RouteCodec.lua and
-- GuideFormat.lua loaded). Returns { cases, valid, refused, texts, failures = { text } }.
function Fuzz.Run(E, opts)
    opts = opts or {}
    local count = math.max(1, math.min(Fuzz.MAX_COUNT, tonumber(opts.count) or 400))
    local r = Fuzz.Random(opts.seed or 1)
    local GF = E.GuideFormat
    local res = { cases = 0, valid = 0, refused = 0, texts = 0, failures = {} }
    local function fail(n, what) res.failures[#res.failures + 1] = ("case %d: %s"):format(n, what) end
    for n = 1, count do
        res.cases = res.cases + 1
        local g = Fuzz.ValidGuide(r, n)
        local broken = r.chance(0.5)
        local how
        if broken then how = r.int(1, #Fuzz.BREAKS); Fuzz.BREAKS[how](g, r) end
        local ok, report = pcall(GF.Validate, g)
        if not ok then fail(n, "Validate raised: " .. tostring(report))
        elseif broken then
            if report.ok then fail(n, "break " .. how .. " passed the check") else res.refused = res.refused + 1 end
        elseif not report.ok then
            fail(n, "a valid guide was refused: " .. tostring(report.problems[1] and report.problems[1].text))
        else
            res.valid = res.valid + 1
            local text, err = E:ExportGuideToString(g)
            if not text then fail(n, "passed the check but didn't export: " .. tostring(err))
            else
                local back, perr = E:ParseGuideString(text)
                local again = back and E:ExportGuideToString(back)
                if again ~= text then fail(n, "share text didn't read back the same: " .. tostring(perr)) end
                local lua = E:ExportGuideToLua(g)
                local fromLua = lua and ReadLua(lua)
                if not fromLua or E:ExportGuideToString(fromLua) ~= text then fail(n, "the guide file didn't read back the same") end
                -- Damaged copies of good text: refused, or read as a guide that passes.
                for _ = 1, 2 do
                    res.texts = res.texts + 1
                    local bad = Fuzz.BadText(r, text)
                    local ok2, g2 = pcall(E.ParseGuideString, E, bad)
                    if not ok2 then fail(n, "ParseGuideString raised: " .. tostring(g2))
                    elseif g2 and bad ~= text then
                        local rep = GF.Validate(g2)
                        if not rep.ok then fail(n, "damaged text read as a guide that doesn't pass") end
                    end
                end
            end
        end
        res.texts = res.texts + 1
        local ok3, g3 = pcall(E.ParseGuideString, E, Fuzz.BadText(r, nil))
        if not ok3 then fail(n, "ParseGuideString raised on random text: " .. tostring(g3)) end
        local ok4, junk = pcall(GF.Validate, r.pick({ nil, 5, "guide", true, function() end }))
        if not ok4 or junk.ok then fail(n, "Validate took junk") end
    end
    return res
end

-- The format's two files loaded against a stand-in, as validate_guide.lua does.
function Fuzz.Engine(root)
    root = root or "."
    local E = { L = setmetatable({}, { __index = function(_, k) return k end }) }
    local saved = AetherGuide
    AetherGuide = E
    for _, f in ipairs({ "RouteCodec.lua", "GuideFormat.lua" }) do assert(loadfile(root .. "/" .. f))("AetherGuide", {}) end
    AetherGuide = saved
    return E
end

local function Main()
    local count, seed, verbose = 400, 1, false
    local i = 1
    while arg[i] do
        local a = arg[i]
        if a == "--count" then count = tonumber(arg[i + 1]); i = i + 1
        elseif a == "--seed" then seed = tonumber(arg[i + 1]); i = i + 1
        elseif a == "--verbose" then verbose = true
        else io.stderr:write("usage: lua5.1 tools/fuzz_guides.lua [--count N] [--seed S] [--verbose]\n"); os.exit(2) end
        i = i + 1
    end
    if not count or not seed then io.stderr:write("--count and --seed take numbers\n"); os.exit(2) end
    local root = (arg[0] or ""):match("^(.*)[/\\]tools[/\\][^/\\]*$") or "."
    local res = Fuzz.Run(Fuzz.Engine(root), { count = count, seed = seed })
    for _, f in ipairs(res.failures) do print(f) end
    print(("%d cases (seed %d): %d valid guides round-tripped, %d malformed refused, %d share texts tried, %d failures")
        :format(res.cases, seed, res.valid, res.refused, res.texts, #res.failures))
    if verbose then print("breaks: " .. #Fuzz.BREAKS) end
    os.exit(#res.failures == 0 and 0 or 1)
end

if arg and (arg[0] or ""):match("fuzz_guides%.lua$") then Main() end
return Fuzz
