-- 6.0 final #30: every saved history is bounded (HistoryBounds.lua): sizes
-- capped, old entries gone, history that grew in an older version cut at
-- login, and a simulation of months of play that stays small.
-- Run from the repo root: lua5.1 tests/history_bounds_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()
local HB = E.HistoryBounds
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name) else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
print("AetherGuide history bounds")
local DAY = 86400
local NOW = os.time({ year = 2026, month = 12, day = 10, hour = 12 })

local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

test("the module installed and found no errors on login", function()
    assert(HB, "HistoryBounds loaded")
    eq(#UI.errors, 0, "errors: " .. table.concat(UI.errors, "; "))
end)

test("every rule is as tight as the feature's own limit", function()
    for _, r in ipairs(HB.RULES) do
        if r.src then
            local mod, field = r.src:match("^(%w+)%.([%w_]+)$")
            local m = E[mod]
            assert(type(m) == "table", r.path .. ": no module " .. mod)
            assert(tonumber(m[field]), r.path .. ": " .. r.src .. " is not a number")
            eq(r.cap, m[field], r.path .. " against " .. r.src)
        end
    end
end)

test("every saved key is a history with a rule, or is listed with its reason", function()
    local settings = {}
    for _, d in ipairs(E.settingDefs or {}) do settings[d.key] = true end
    local ruled = {}
    for _, r in ipairs(HB.RULES) do ruled[r.path:match("^[^.]+")] = true end
    local missing, seen = {}, {}
    local p = assert(io.popen("git ls-files '*.lua' | grep -v '^tests/\\|^tools/\\|^Locales\\|^worker/\\|^site\\|^AetherGuide_\\|^Modules/'"))
    for file in p:lines() do
        local f = io.open(file); local text = f:read("*a"); f:close()
        for kind, key in text:gmatch("AetherGuide(C?h?a?r?)DB%.([%a_][%w_]*)") do
            if (kind == "" or kind == "Char") and not seen[kind .. key] then
                seen[kind .. key] = true
                if not (settings[key] or ruled[key] or HB.EXEMPT[key]) then missing[#missing + 1] = (kind == "Char" and "char " or "account ") .. key .. " (" .. file .. ")" end
            end
        end
    end
    p:close()
    if #missing > 0 then error("saved keys with no history rule and no exemption: " .. table.concat(missing, ", ")) end
    -- Nothing is both a rule and an exemption.
    for key in pairs(HB.EXEMPT) do assert(not ruled[key], key .. " is both ruled and exempt") end
end)

test("lists keep the newest end, whichever end that is", function()
    local last = { 1, 2, 3, 4, 5, 6 }
    eq(HB.CutList(last, 4, "last"), 2, "removed"); eq(last[1], 3, "oldest first: the front goes"); eq(last[4], 6, "newest kept")
    local first = { 6, 5, 4, 3, 2, 1 }
    HB.CutList(first, 4, "first"); eq(first[1], 6, "newest first: the back goes"); eq(first[4], 3, "kept")
end)

test("entries older than the age limit go", function()
    local list = { { at = NOW - 800 * DAY }, { at = NOW - 10 * DAY }, { at = NOW - 900 * DAY }, { text = "no date" } }
    local n = HB.CutList(list, 100, "last", "at", NOW)
    eq(n, 2, "two old ones"); eq(#list, 2, "left")
    eq(list[1].at, NOW - 10 * DAY, "recent kept"); eq(list[2].text, "no date", "no date: kept")
end)

test("maps and day tables keep the newest", function()
    local m = {}
    for i = 1, 10 do m["z" .. i] = { last = i } end
    eq(HB.CutMap(m, 4, "last"), 6, "removed"); eq(count(m), 4, "left"); assert(m.z10 and m.z7 and not m.z6, "newest kept")
    local days = {}
    for d = 1, 30 do days[20260100 + d] = { q = d } end
    eq(HB.CutKeyDays(days, 10), 20, "removed"); assert(days[20260130] and days[20260121] and not days[20260120], "newest days kept")
end)

test("the seen list and its lookup stay in step when the list is cut", function()
    local cdb = { dangerCalibration = { seenList = {}, seen = {} } }
    for i = 1, 650 do cdb.dangerCalibration.seenList[i] = i; cdb.dangerCalibration.seen[i] = true end
    HB:PruneAll({}, cdb, NOW)
    eq(#cdb.dangerCalibration.seenList, 600, "list")
    eq(count(cdb.dangerCalibration.seen), 600, "lookup follows")
end)

-- A character and an account that played for years in an older version.
local function bloated()
    local db, cdb = {}, {}
    for _, r in ipairs(HB.RULES) do
        local root = r.scope == "char" and cdb or db
        local t, key = root, nil
        local parts = {}
        for part in r.path:gmatch("[^.]+") do parts[#parts + 1] = part end
        for i = 1, #parts - 1 do t[parts[i]] = t[parts[i]] or {}; t = t[parts[i]] end
        key = parts[#parts]
        local big = {}
        local n = r.cap * 8
        if r.kind == "list" then
            for i = 1, n do
                local e = { at = NOW - (n - i) * 3600, t = NOW - (n - i) * 3600, i = i }
                if r.newest == "first" then big[n - i + 1] = e else big[i] = e end
            end
        elseif r.kind == "map" then
            for i = 1, n do big["k" .. i] = { last = i } end
        elseif r.kind == "keyDays" then
            for i = 1, n do big[20200101 + i] = { q = 1 } end
        elseif r.kind == "each" then
            for i = 1, (r.maxChildren or 200) * 2 do
                local list = {}
                for j = 1, r.cap * 3 do list[j] = j end
                big["c" .. i] = r.whole and list or { [r.child] = list }
            end
        end
        t[key] = big
    end
    return db, cdb
end

test("history grown in an older version is cut down to its limits", function()
    local db, cdb = bloated()
    local before = HB:Sizes(db, cdb)
    for _, r in ipairs(HB.RULES) do assert((before[r.path] or 0) > r.cap or r.kind == "each", r.path .. " starts oversized") end
    local total = HB:PruneAll(db, cdb, NOW)
    assert(total > 0, "removed something")
    local after = HB:Sizes(db, cdb)
    for _, r in ipairs(HB.RULES) do
        local limit = r.cap
        if r.kind == "each" then limit = r.cap * (r.maxChildren or 200) end
        if r.age and r.kind == "list" then limit = r.cap end
        assert((after[r.path] or 0) <= limit, ("%s: %d left, limit %d"):format(r.path, after[r.path] or 0, limit))
    end
    -- Run again: nothing more to remove.
    eq((HB:PruneAll(db, cdb, NOW)), 0, "a second pass removes nothing")
end)

test("logging in prunes in the background, and logging out prunes", function()
    local db, cdb = bloated()
    AetherGuideDB, AetherGuideCharDB = db, cdb
    E:FireEvent("ENGINE_READY")
    local frames = 0
    while #E:JobsPending() > 0 and frames < 200 do
        local busy = false
        for _, j in ipairs(E:JobsPending()) do if j.name == "historyBounds" then busy = true end end
        if not busy then break end
        frames = frames + 1; E:RunJobsOnce(0.016)
    end
    assert(frames > 1 and frames <= 60, "pruned a piece a frame: " .. frames .. " frames")
    local sizes = HB:Sizes(db, cdb)
    eq(sizes.notices, 50, "notices"); eq(sizes.stepHistory, 20, "step history")
    local db2, cdb2 = bloated()
    AetherGuideDB, AetherGuideCharDB = db2, cdb2
    UI.fire("PLAYER_LOGOUT")
    eq(HB:Sizes(db2, cdb2).notices, 50, "logout prunes")
end)

-- Months of play: every history grows every day the way its feature writes it
-- (real feature code where it has a pure writer), a login now and then, and the
-- total number of entries must stop growing.
test("two years of daily play keep the saved histories small", function()
    local db, cdb = {}, {}
    cdb.wealthLog, cdb.spending, cdb.investments = {}, {}, { list = {}, seen = {} }
    cdb.travelLog = { zones = {}, routes = {}, since = NOW }
    local day0 = NOW - 730 * DAY
    local peak, firstYearEnd = 0, 0
    local function total()
        local n = 0
        for _, v in pairs(HB:Sizes(db, cdb)) do n = n + v end
        return n
    end
    local W, SP, TH = E.Wealth, E.Spending, E.TravelHistory
    for d = 0, 729 do
        local now = day0 + d * DAY
        local dayKey = 20240101 + d
        W.Note(cdb.wealthLog, dayKey, 1000 + d, 500 + d)                     -- real writers
        SP.Add(cdb.spending, dayKey, "spend", "repair", 100 + d)
        SP.Note(cdb.investments, { t = now, k = "buy", name = "Item " .. d, n = 1, c = 10 })
        TH.AddRoute(cdb.travelLog, { at = now, from = "A" .. d, to = "B", how = "fly", secs = 30 })
        -- The rest grow the way their features add: by the entry, oldest or newest end.
        for _, r in ipairs(HB.RULES) do
            if r.kind == "list" and not r.after and r.path ~= "wealthLog" and r.path ~= "spending" and r.path ~= "investments.list" and r.path ~= "travelLog.routes" then
                local root = r.scope == "char" and cdb or db
                local t = root
                local parts = {}
                for part in r.path:gmatch("[^.]+") do parts[#parts + 1] = part end
                for i = 1, #parts - 1 do t[parts[i]] = t[parts[i]] or {}; t = t[parts[i]] end
                local list = t[parts[#parts]] or {}
                t[parts[#parts]] = list
                for k = 1, 5 do
                    local e = { at = now + k, t = now + k }
                    if r.newest == "first" then table.insert(list, 1, e) else list[#list + 1] = e end
                end
            elseif r.kind == "map" then
                local root = r.scope == "char" and cdb or db
                local t = root
                local parts = {}
                for part in r.path:gmatch("[^.]+") do parts[#parts + 1] = part end
                for i = 1, #parts - 1 do t[parts[i]] = t[parts[i]] or {}; t = t[parts[i]] end
                t[parts[#parts]] = t[parts[#parts]] or {}
                t[parts[#parts]]["m" .. d] = { last = now }
            elseif r.kind == "keyDays" then
                local log = cdb.adventureLog or {}; cdb.adventureLog = log
                log.days = log.days or {}
                log.days[dayKey] = { q = 1 }
            end
        end
        if d % 30 == 0 then                      -- a login a month
            HB:PruneAll(db, cdb, now)
            peak = math.max(peak, total())
            if d == 360 then firstYearEnd = total() end
        end
    end
    HB:PruneAll(db, cdb, NOW)
    local final = total()
    local limit = 0
    for _, r in ipairs(HB.RULES) do limit = limit + r.cap * (r.kind == "each" and (r.maxChildren or 200) or 1) end
    assert(final <= limit, ("%d entries after two years, limit %d"):format(final, limit))
    assert(final <= firstYearEnd * 1.2 + 50, ("still growing: %d after a year, %d after two"):format(firstYearEnd, final))
    -- The features' own writers kept their lists inside the same limits with no help from the pruner.
    eq(#cdb.wealthLog, E.Wealth.KEEP_DAYS, "wealth days"); eq(#cdb.spending, E.Spending.KEEP_DAYS, "spending days")
    eq(#cdb.investments.list, E.Spending.KEEP_TRADES, "trades"); eq(#cdb.travelLog.routes, E.TravelHistory.MAX_ROUTES, "routes")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
