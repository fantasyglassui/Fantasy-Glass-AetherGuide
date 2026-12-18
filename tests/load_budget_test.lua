-- 10.0 (10-703): a memory and load budget per feature group. The add-on is
-- loaded as the game loads it (tools/load_profile.lua, best of three) and
-- each group's files are added up against tests/load_budget.txt; a group
-- more than 10% over its budget fails with its name. Also 10-702: each
-- language file loads only for its own language (the TOC's
-- AllowLoadTextLocale), so a client compiles English and its own language
-- and not the other eight.
-- Record new budgets after a change meant to cost more (and say why in the
-- commit): AG_BUDGET_WRITE=1 lua5.1 tests/load_budget_test.lua
-- Run from the repo root: lua5.1 tests/load_budget_test.lua
local MARGIN = 0.10
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: memory and load budget per feature group (10-703)")

local PATH = "tests/load_budget.txt"
local function ReadBudgets()
    local groups, header = {}, {}
    for line in io.lines(PATH) do
        if line:match("^#") or line:match("^%s*$") then
            header[#header + 1] = line
        else
            local name, kb, units, rest = line:match("^(%S+)%s+(%S+)%s+(%S+)%s*(.*)$")
            assert(name, PATH .. ": can't read the line: " .. line)
            local pats = {}
            for p in rest:gmatch("%S+") do pats[#pats + 1] = p end
            groups[#groups + 1] = { name = name, kb = tonumber(kb), units = tonumber(units), patterns = pats, rest = rest }
        end
    end
    return groups, header
end
local groups, header = ReadBudgets()

local function GroupOf(file)
    for _, g in ipairs(groups) do
        for _, p in ipairs(g.patterns) do if file:find(p) then return g end end
    end
    for _, g in ipairs(groups) do if #g.patterns == 0 then return g end end
end

arg = { "--lib" }
dofile("tools/load_profile.lua")
local prof = Profile(3)
local sum = {}
for _, g in ipairs(groups) do sum[g.name] = { kb = 0, ms = 0, files = 0 } end
for _, f in ipairs(prof.order) do
    local g = assert(GroupOf(f), f .. " is in no group (add an \"other\" line)")
    local s = sum[g.name]
    s.kb, s.ms, s.files = s.kb + prof.kb[f], s.ms + prof.ms[f], s.files + 1
end
-- Load time as a share of all files' load time (per cent): machine speed and
-- a busy machine move every file alike, a group that grows moves its share.
local allMs = 0
for _, f in ipairs(prof.order) do allMs = allMs + prof.ms[f] end
local function Share(s) return s.ms / allMs * 100 end

if os.getenv("AG_BUDGET_WRITE") then
    local out = {}
    for _, l in ipairs(header) do out[#out + 1] = l end
    for _, g in ipairs(groups) do
        local s = sum[g.name]
        out[#out + 1] = ("%-16s %-7d %-7.2f %s"):format(g.name, math.ceil(s.kb), math.ceil(Share(s) * 100) / 100, g.rest):gsub("%s+$", "")
    end
    local f = assert(io.open(PATH, "w"))
    f:write(table.concat(out, "\n") .. "\n")
    f:close()
    print("wrote " .. PATH)
    os.exit(0)
end

test("the add-on loads without an error", function()
    eq(prof.errors, 0, "errors")
    assert(allMs > 0, "measured")
end)

test("every group has files and a budget", function()
    for _, g in ipairs(groups) do
        assert(g.kb and g.units, g.name .. ": a budget for kb and units")
        assert(sum[g.name].files > 0, g.name .. ": no file matches its patterns")
    end
end)

for _, g in ipairs(groups) do
    local s = sum[g.name]
    test(("%s: %.0f KB of %d, %.2f%% of the load time of %.2f (%d files)"):format(g.name, s.kb, g.kb, Share(s), g.units, s.files), function()
        if s.kb > g.kb * (1 + MARGIN) then
            error(("%s keeps %.0f KB, over its budget of %d KB (+10%%)"):format(g.name, s.kb, g.kb))
        end
        -- (a quarter of a point more for the small groups: timing is never exact)
        if Share(s) > g.units * (1 + MARGIN) + 0.25 then
            error(("%s takes %.2f%% of the load time, over its budget of %.2f%% (+10%%)"):format(g.name, Share(s), g.units))
        end
    end)
end

test("10-702: each language file loads only for its own language", function()
    local UI = dofile("tests/uistub.lua")
    local toc = assert(io.open("AetherGuide.toc")):read("*a")
    for _, code in ipairs({ "deDE", "frFR", "esES", "esMX", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }) do
        assert(toc:find("\nLocales/" .. code .. ".lua [AllowLoadTextLocale " .. code .. "]\n", 1, true), code .. " gated in the TOC")
    end
    assert(toc:find("\nLocales/enUS.lua\n", 1, true), "English always")
    local function Locales(code)
        local out = {}
        for line in io.lines("AetherGuide.toc") do
            local file, ok = UI.tocLine(line, code)
            if ok and file:match("^Locales/") then out[#out + 1] = file end
        end
        return table.concat(out, " ")
    end
    eq(Locales("enUS"), "Locales/enUS.lua", "an English client")
    eq(Locales("deDE"), "Locales/enUS.lua Locales/deDE.lua", "a German client")
    eq(Locales("ruRU"), "Locales/enUS.lua Locales/ruRU.lua", "a Russian client")
    for _, f in ipairs(prof.order) do assert(f == "Locales/enUS.lua" or not f:match("^Locales/"), "loaded for English: " .. f) end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
