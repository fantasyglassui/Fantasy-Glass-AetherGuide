-- Translations, the stricter checks (4.5 audit): every L["..."] or L['...']
-- in any add-on folder is in English; no language file lists a string twice;
-- no English string is left that nothing uses any more; and translations keep
-- every escape code (textures, links, line breaks, numbered format codes) and
-- use only escape codes the game knows.
-- Run from the repo root: lua5.1 tests/locales_audit_test.lua
AetherGuide = { keepAllLocales = true }
local CODES = { "deDE", "frFR", "esES", "esMX", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }
local ALL = { "enUS" }
for _, c in ipairs(CODES) do ALL[#ALL + 1] = c end
local files = { "Locales.lua", "Locales/enUS.lua" }
for _, c in ipairs(CODES) do files[#files + 1] = "Locales/" .. c .. ".lua" end
files[#files + 1] = "Changes.lua"

local H = dofile("tests/harness.lua")(files)
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide translation audit")

local base = Engine.locales.enUS

-- English strings only the campaign and paid packs use (they look them up
-- through Engine.L, from the private repo), so no engine code names them.
local USED_BY_PACKS = {
    "%s's inn in %s", "%s's inn",
    "Short session: %s in. Stop after \"%s\" at %s, in about %s.",
    "new session started.",
    "no inn stop found ahead on this route yet. Keep going and check again.",
    "sessions are now %d minutes.",
    "short sessions are off. /ag short on turns them on.",
    "short sessions are off.", "short sessions are on.",
    "that's a good place to stop: %s is close. The arrow points there; log out inside to come back rested. /ag short new starts the next session.",
    "Short sessions",
    "Play in pieces of about an hour, each ending near an inn so you log out rested. The tracker says where this session stops. /ag short 45 changes the length.",
    "short sessions: where this one stops; /ag short <minutes>, new, off, on",
    "Short sessions are part of the campaign now. The old Short sessions pack is turned off; you can delete its AetherGuide_ShortSessions folder.",
}

local function ReadFile(path)
    local fh = assert(io.open(path, "rb"))
    local s = fh:read("*a")
    fh:close()
    return s
end

local function Lines(cmd)
    local out = {}
    local p = io.popen(cmd)
    if p then
        for line in p:lines() do out[#out + 1] = line end
        p:close()
    end
    return out
end

-- Every string literal in Lua source, with "a" .. "b" joined (settings
-- tooltips are often split over lines). Comments are skipped.
local StringLiterals
function StringLiterals(src)
    local out, i, n = {}, 1, #src
    local lastEnd
    local function add(value, s, e)
        if lastEnd and src:sub(lastEnd + 1, s - 1):match("^%s*%.%.%s*$") and #out > 0 then
            out[#out + 1] = out[#out] .. value
        end
        out[#out + 1] = value
        lastEnd = e
    end
    while true do
        local s = src:find("[%-\"'%[]", i)
        if not s then break end
        local c = src:sub(s, s)
        if c == "-" then
            if src:sub(s, s + 1) == "--" then
                local eqs = src:match("^%[(=*)%[", s + 2)
                if eqs then
                    local _, e = src:find("]" .. eqs .. "]", s + 2, true)
                    i = (e or n) + 1
                else
                    local e = src:find("\n", s, true)
                    i = (e or n) + 1
                end
            else
                i = s + 1
            end
        elseif c == "[" then
            local eqs = src:match("^%[(=*)%[", s)
            if eqs then
                local open = s + #eqs + 2
                local e1, e2 = src:find("]" .. eqs .. "]", open, true)
                local body = src:sub(open, (e1 or n + 1) - 1):gsub("^\r?\n", "")
                add(body, s, e2 or n)
                -- v11 ships some code as Lua source in a long string, compiled
                -- when first used (StudioWorkshop.lua's Defer chunks, content
                -- modules): a body that compiles is code, and its strings are used.
                if loadstring(body) then
                    for _, inner in ipairs(StringLiterals(body)) do out[#out + 1] = inner end
                end
                i = (e2 or n) + 1
            else
                i = s + 1
            end
        else
            local j = s + 1
            while j <= n do
                local d = src:sub(j, j)
                if d == "\\" then j = j + 2
                elseif d == c or d == "\n" then break
                else j = j + 1 end
            end
            local fn = loadstring("return " .. src:sub(s, j))
            local ok, value = false, nil
            if fn then ok, value = pcall(fn) end
            if ok and type(value) == "string" then add(value, s, j) end
            i = j + 1
        end
    end
    return out
end

-- Every L["..."] / L['...'] key in a file.
local function LiteralKeys(src)
    local out, i = {}, 1
    while true do
        local s, _, q = src:find("%f[%w_]L%[([\"'])", i)
        if not s then break end
        local j = s + 3
        while true do
            local c = src:sub(j, j)
            if c == "\\" then j = j + 2
            elseif c == q or c == "" or c == "\n" then break
            else j = j + 1 end
        end
        local fn = loadstring("return " .. src:sub(s + 2, j))
        local ok, value = false, nil
        if fn then ok, value = pcall(fn) end
        assert(ok and type(value) == "string", "can't read the key at " .. src:sub(s, j))
        out[#out + 1] = value
        i = j + 1
    end
    return out
end

-- The key of each entry line in a language file, with its line number.
local function FileKeys(path)
    local out, n = {}, 0
    for line in io.lines(path) do
        n = n + 1
        local lit = line:match('^%s*%[(".-[^\\]")%]%s*=') or line:match('^%s*%[("")%]%s*=')
        if lit then
            local fn = loadstring("return " .. lit)
            if fn then out[#out + 1] = { key = fn(), line = n } end
        end
    end
    return out
end

-- The Lua files the game loads: every file every TOC lists (but the
-- language files themselves).
local function TocSources()
    local tocs = Lines("git ls-files '*.toc' 2>/dev/null")
    if #tocs == 0 then tocs = { "AetherGuide.toc" } end
    local out = {}
    for _, toc in ipairs(tocs) do
        local dir = toc:match("^(.*)/[^/]+$")
        for line in io.lines(toc) do
            line = line:gsub("\r", "")
            if line:match("%.lua$") and not line:match("^#") and not line:match("^Locales") then
                out[#out + 1] = dir and (dir .. "/" .. line) or line
            end
        end
    end
    return out
end

test("every L[...] key in every add-on folder is in the English base", function()
    local n = 0
    for _, f in ipairs(TocSources()) do
        for _, key in ipairs(LiteralKeys(ReadFile(f))) do
            n = n + 1
            assert(base[key], ("%s uses L[%q], which isn't in Locales/enUS.lua"):format(f, key))
        end
    end
    assert(n > 1000, "only " .. n .. " L[...] keys found")
end)

test("the /ag changes lines are in the English base", function()
    for _, v in ipairs(Engine.Changes.VERSIONS) do
        for _, line in ipairs(v[2]) do
            assert(base[line], ("/ag changes %s: %q isn't in Locales/enUS.lua"):format(v[1], line))
        end
    end
end)

test("no language file lists a string twice", function()
    for _, code in ipairs(ALL) do
        local seen = {}
        local entries = FileKeys("Locales/" .. code .. ".lua")
        assert(#entries > 250, code .. ": only " .. #entries .. " entries read")
        for _, e in ipairs(entries) do
            assert(not seen[e.key], ("Locales/%s.lua lists %q twice (lines %d and %d)"):format(code, e.key, seen[e.key] or 0, e.line))
            seen[e.key] = e.line
        end
    end
end)

test("every English string is still used somewhere", function()
    local used = {}
    for _, f in ipairs(Lines("git ls-files '*.lua' 2>/dev/null")) do
        if not f:match("^Locales/") and not f:match("^tests/") then
            for _, s in ipairs(StringLiterals(ReadFile(f))) do used[s] = true end
        end
    end
    assert(next(used), "no source files read (needs git)")
    for _, s in ipairs(USED_BY_PACKS) do used[s] = true end
    -- Built at runtime: day names plus "s" (AuctionPrices.lua) and the first
    -- word of each layout name (DashboardSettings.lua's layout buttons).
    for day in ReadFile("AuctionPrices.lua"):match("AP%.DAYS = (%b{})"):gmatch('"(%a+)"') do used[day .. "s"] = true end
    for name in ReadFile("DashboardSettings.lua"):match("S%.PROFILES = (%b{})"):gmatch('name = "([^"]+)"') do
        used[name:match("^%S+")] = true
    end
    local unused = {}
    for key in pairs(base) do
        if not used[key] then unused[#unused + 1] = key end
    end
    table.sort(unused)
    assert(#unused == 0, "English strings nothing uses (remove them from every language file): "
        .. table.concat(unused, " | "))
end)

-- What's left of a string once every escape code the game knows is taken out.
local function StripEscapes(s, code)
    s = s:gsub("||", "")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("|T[^|]*|t", ""):gsub("|A[^|]*|a", "")
    s = s:gsub("|H[^|]*|h", ""):gsub("|h", "")
    s = s:gsub("|n", "")
    s = s:gsub("|4[^:;|]*:[^;|]*;", "")
    if code == "koKR" then s = s:gsub("|1[^;|]*;[^;|]*;", "") end
    return s
end
local function Count(s, pat)
    local n = 0
    for _ in s:gmatch(pat) do n = n + 1 end
    return n
end
local function Numbered(s)
    local out = {}
    for spec in s:gmatch("%%%d+%$[%-%+#%d%.]*%a") do out[#out + 1] = spec end
    table.sort(out)
    return table.concat(out, " ")
end

test("every | in a string is an escape code the game knows", function()
    for _, code in ipairs(ALL) do
        for key, text in pairs(Engine.locales[code]) do
            assert(not StripEscapes(key, "enUS"):find("|", 1, true),
                ("English %q has a lone |; write || for a | the player sees"):format(key))
            if type(text) == "string" then
                assert(not StripEscapes(text, code):find("|", 1, true),
                    ("%s: a lone | or a broken escape in %q"):format(code, text))
            end
        end
    end
end)

test("translations keep textures, links, line breaks and numbered format codes", function()
    for _, code in ipairs(CODES) do
        for key, text in pairs(Engine.locales[code]) do
            eq(Count(text, "|T[^|]*|t"), Count(key, "|T[^|]*|t"), code .. " textures in " .. key)
            eq(Count(text, "|H"), Count(key, "|H"), code .. " links in " .. key)
            eq(Count(text, "|n"), Count(key, "|n"), code .. " |n line breaks in " .. key)
            eq(Count(text, "\n"), Count(key, "\n"), code .. " line breaks in " .. key)
            eq(Numbered(text), Numbered(key), code .. " numbered format codes in " .. key)
        end
    end
end)

test("Korean particle codes are |1A;B; with a choice on each side", function()
    for _, text in pairs(Engine.locales.koKR) do
        for rest in text:gmatch("|1([^|]*)") do
            assert(rest:match("^[^;]+;[^;]+;"), "bad |1 code in " .. text)
        end
    end
    for _, code in ipairs(ALL) do
        if code ~= "koKR" then
            for key, text in pairs(Engine.locales[code]) do
                assert(not (type(text) == "string" and text:find("|1", 1, true)), code .. " has a Korean |1 code in " .. key)
            end
        end
    end
end)

-- The game's default fonts: Friz Quadrata (Latin clients) has the Windows-1252
-- letters and marks; the Russian client's Friz adds Cyrillic. Anything else
-- (arrows, ticks, stars, emoji) shows as a blank there.
local CP1252 = {}
for _, c in ipairs({ 0x20AC, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039,
    0x0152, 0x017D, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A,
    0x0153, 0x017E, 0x0178 }) do CP1252[c] = true end
local function CodePoints(s)
    local out = {}
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local b = { ch:byte(1, -1) }
        local cp = b[1]
        if #b == 2 then cp = (b[1] % 32) * 64 + b[2] % 64
        elseif #b == 3 then cp = (b[1] % 16) * 4096 + (b[2] % 64) * 64 + b[3] % 64
        elseif #b == 4 then cp = (b[1] % 8) * 262144 + (b[2] % 64) * 4096 + (b[3] % 64) * 64 + b[4] % 64 end
        out[#out + 1] = cp
    end
    return out
end
local function FontHas(code, cp)
    if cp < 0x80 or (cp >= 0xA0 and cp <= 0xFF) or CP1252[cp] then return true end
    if code == "ruRU" then return (cp >= 0x0400 and cp <= 0x045F) or cp == 0x0490 or cp == 0x0491 or cp == 0x2116 end
    if code == "koKR" or code == "zhCN" or code == "zhTW" then return cp <= 0xFFFF end
    return false
end

test("every letter and mark is in the client's default font", function()
    for _, code in ipairs(ALL) do
        for key, text in pairs(Engine.locales[code]) do
            local s = type(text) == "string" and text or key
            for _, cp in ipairs(CodePoints(s)) do
                assert(FontHas(code, cp), ("%s: U+%04X isn't in the game's font, in %q"):format(code, cp, s))
            end
        end
    end
end)

H.done()
