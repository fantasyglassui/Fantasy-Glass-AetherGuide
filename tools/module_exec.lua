-- Embedded module execution (9.0, 9056): every module chunk AetherGuide
-- ships (Modules/*.lua: the reference data folders AetherGuide_NPC,
-- AetherGuide_Terrain01-08 and the rest) and, given a content folder, every
-- chunk of AetherGuide_Content, run the way the game runs them: the engine
-- loaded against the stand-in client (tests/uistub.lua), a module's
-- dependencies loaded first (Engine:LoadModule), under each client the test
-- fixtures describe (tests/fixtures/cases.lua: secret values or not, the
-- talent system or none, no text to speech) and once with every game
-- function answering nothing (tests/compat_fixture.lua installs the client's
-- own shape with each function a stand-in that returns nothing).
--
-- It reports, per client: each module (loaded or the error), and the game
-- interface the chunks use that isn't there:
--   read while running   a global a chunk read that was nil at that moment
--                        (found by watching the globals while chunks run)
--   named in the code    a global a chunk's code (functions too, run or not)
--                        reads that is nil once everything has loaded
--                        (found in the compiled chunk: GETGLOBAL)
-- Each client runs in its own lua5.1 process, as a new game session.
--
-- Run from the repo root:
--   lua5.1 tools/module_exec.lua                       report for every client
--   lua5.1 tools/module_exec.lua --content DIR         with an AetherGuide_Content folder
--   lua5.1 tools/module_exec.lua --write FILE          also put the report in FILE
--                                                      (between its 9056 marks)
--   lua5.1 tools/module_exec.lua --case ID             one client, as raw lines
-- Exit code 1 when a module fails to load or a chunk reads a missing global.
local ME = {}

ME.CASES = { "stand-in client", "forever_secret_values", "no_secret_values", "trait_talents",
    "no_talent_system", "no_tts", "every function answers nothing" }

---------------------------------------------------------------------------
-- Globals a compiled chunk reads and writes (Lua 5.1 bytecode, string.dump)
---------------------------------------------------------------------------
local OP_GETGLOBAL, OP_SETGLOBAL = 5, 7

-- { reads = { [name] = first line }, writes = { [name] = true } } for a function and all it holds.
function ME.Globals(fn)
    local s = string.dump(fn)
    assert(s:sub(1, 4) == "\27Lua" and s:byte(5) == 0x51, "not Lua 5.1 bytecode")
    local little = s:byte(7) == 1
    local sizeInt, sizeT, sizeNum = s:byte(8), s:byte(9), s:byte(11)
    local pos = 13
    local function uint(n)
        local v, mul = 0, 1
        for i = 0, n - 1 do
            local b = little and s:byte(pos + i) or s:byte(pos + n - 1 - i)
            v = v + b * mul
            mul = mul * 256
        end
        pos = pos + n
        return v
    end
    local function str()
        local n = uint(sizeT)
        if n == 0 then return nil end
        local v = s:sub(pos, pos + n - 2)
        pos = pos + n
        return v
    end
    local out = { reads = {}, writes = {} }
    local function fun()
        str()                                -- source
        uint(sizeInt); uint(sizeInt)         -- lines defined
        pos = pos + 4                        -- upvalues, params, vararg, stack
        local ncode = uint(sizeInt)
        local codeAt = pos
        pos = pos + 4 * ncode
        local k = {}
        for i = 0, uint(sizeInt) - 1 do
            local t = s:byte(pos); pos = pos + 1
            if t == 1 then pos = pos + 1
            elseif t == 3 then pos = pos + sizeNum
            elseif t == 4 then k[i] = str() end
        end
        for _ = 1, uint(sizeInt) do fun() end
        local nlines = uint(sizeInt)
        local linesAt = pos
        pos = pos + nlines * sizeInt
        for _ = 1, uint(sizeInt) do str(); uint(sizeInt); uint(sizeInt) end
        for _ = 1, uint(sizeInt) do str() end
        local after = pos
        for pc = 0, ncode - 1 do
            local a, b, c, d = s:byte(codeAt + 4 * pc, codeAt + 4 * pc + 3)
            local u = little and (a + b * 256 + c * 65536 + d * 16777216) or (d + c * 256 + b * 65536 + a * 16777216)
            local op = u % 64
            if op == OP_GETGLOBAL or op == OP_SETGLOBAL then
                local name = k[math.floor(u / 16384)]
                if name then
                    if op == OP_SETGLOBAL then out.writes[name] = true
                    elseif not out.reads[name] then
                        local line = 0
                        if pc < nlines then pos = linesAt + pc * sizeInt; line = uint(sizeInt) end
                        out.reads[name] = line
                    end
                end
            end
        end
        pos = after
    end
    fun()
    return out
end

---------------------------------------------------------------------------
-- One client, in this process
---------------------------------------------------------------------------
local function ContentFiles(dir)
    local files = {}
    for line in io.lines(dir .. "/AetherGuide_Content.toc") do
        line = line:gsub("\r", "")
        if line ~= "" and not line:find("^#") then files[#files + 1] = dir .. "/" .. line end
    end
    return files
end

-- Runs one client. Returns { modules = { {name, ok, why, chunks, bytes, deps} },
-- dynamic = { {global, module, where} }, static = { {global, module, where, count} },
-- errors = { text } }. opts: { case, content, extra = function(Engine) (tests add modules) }.
function ME.Run(opts)
    opts = opts or {}
    dofile("tests/harness.lua")
    local UI = dofile("tests/uistub.lua")
    UI.installFull()
    local realPrint = print
    print = function() end
    local Engine = UI.loadAddon(UI.tocFiles())
    if opts.content and opts.content ~= "" then
        for _, f in ipairs(ContentFiles(opts.content)) do
            local chunk = assert(loadfile(f))
            local ok, err = pcall(chunk, "AetherGuide_Content", {})
            if not ok then UI.errors[#UI.errors + 1] = f .. ": " .. tostring(err) end
        end
    end
    if opts.extra then opts.extra(Engine) end
    local result = { modules = {}, dynamic = {}, static = {}, errors = {} }

    -- What each module's code names, before anything runs (loading lets the text go).
    local named, writes = {}, {}
    for _, name in ipairs(Engine.moduleOrder) do
        local m = Engine.modules[name]
        for _, c in ipairs(m.chunks or {}) do
            local fn = loadstring(c[2], "@" .. name .. "/" .. c[1])
            if fn then
                local g = ME.Globals(fn)
                for gname, line in pairs(g.reads) do
                    local e = named[gname]
                    if not e then named[gname] = { module = name, where = c[1] .. ":" .. line, count = 1 }
                    else e.count = e.count + 1 end
                end
                for gname in pairs(g.writes) do writes[gname] = true end
            end
        end
        local bytes = m.sourceBytes or 0
        result.modules[#result.modules + 1] = { name = name, chunks = #(m.chunks or {}), bytes = bytes, deps = table.concat(m.deps or {}, " ") }
    end

    -- The client this run stands for.
    local Cases = dofile("tests/fixtures/cases.lua")
    local case = opts.case or ME.CASES[1]
    if Cases.byId[case] then
        Cases.byId[case].apply({ player = {} }, Engine)
    elseif case == "every function answers nothing" then
        local Compat = dofile("tests/compat_fixture.lua")
        Compat.install(Engine.Resilience.CompatShape())
    end

    -- Watch the globals while chunks run: a read of a missing one from a chunk is noted.
    local seen = {}
    local old = getmetatable(_G)
    setmetatable(_G, { __index = function(_, k)
        local info = debug.getinfo(2, "Sl")
        local src = info and info.source or ""
        local mod, chunk = src:match("^@([%w_]+)/(.+)$")
        if mod and Engine.modules[mod] and not seen[mod .. "\0" .. tostring(k)] then
            seen[mod .. "\0" .. tostring(k)] = true
            result.dynamic[#result.dynamic + 1] = { global = tostring(k), module = mod, where = chunk .. ":" .. tostring(info.currentline) }
        end
        return nil
    end })

    UI.login()
    for _, rec in ipairs(result.modules) do
        local ok, why = Engine:LoadModule(rec.name)
        rec.ok, rec.why = ok and true or false, why
    end
    setmetatable(_G, old)
    print = realPrint

    for gname, e in pairs(named) do
        if rawget(_G, gname) == nil and not writes[gname] then
            result.static[#result.static + 1] = { global = gname, module = e.module, where = e.where, count = e.count }
        end
    end
    table.sort(result.static, function(a, b) return a.global < b.global end)
    table.sort(result.dynamic, function(a, b) return a.global .. a.module < b.global .. b.module end)
    for _, e in ipairs(UI.errors) do result.errors[#result.errors + 1] = e end
    local guides, steps = 0, 0
    for _, g in pairs(Engine:GetAllGuides()) do guides = guides + 1; steps = steps + #(g.steps or {}) end
    result.guides, result.steps = guides, steps
    return result
end

local function Clean(s) return (tostring(s or ""):gsub("[\t\n\r]", " ")) end

-- The run as lines a parent process reads back.
function ME.Lines(r)
    local out = {}
    for _, m in ipairs(r.modules) do
        out[#out + 1] = table.concat({ "MODULE", m.name, m.ok and "ok" or "failed", m.chunks, m.bytes, Clean(m.why), m.deps }, "\t")
    end
    for _, d in ipairs(r.dynamic) do out[#out + 1] = table.concat({ "READ", d.global, d.module, d.where }, "\t") end
    for _, d in ipairs(r.static) do out[#out + 1] = table.concat({ "NAMED", d.global, d.module, d.where, d.count }, "\t") end
    for _, e in ipairs(r.errors) do out[#out + 1] = "ERROR\t" .. Clean(e) end
    out[#out + 1] = ("GUIDES\t%d\t%d"):format(r.guides, r.steps)
    return out
end

function ME.Parse(text)
    local r = { modules = {}, dynamic = {}, static = {}, errors = {} }
    for line in text:gmatch("[^\n]+") do
        local f = {}
        for part in (line .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = part end
        if f[1] == "MODULE" then
            r.modules[#r.modules + 1] = { name = f[2], ok = f[3] == "ok", chunks = tonumber(f[4]), bytes = tonumber(f[5]), why = f[6] ~= "" and f[6] or nil, deps = f[7] }
        elseif f[1] == "READ" then r.dynamic[#r.dynamic + 1] = { global = f[2], module = f[3], where = f[4] }
        elseif f[1] == "NAMED" then r.static[#r.static + 1] = { global = f[2], module = f[3], where = f[4], count = tonumber(f[5]) }
        elseif f[1] == "ERROR" then r.errors[#r.errors + 1] = f[2]
        elseif f[1] == "GUIDES" then r.guides, r.steps = tonumber(f[2]), tonumber(f[3])
        end
    end
    return r
end

-- Every client, each in its own process. Returns { [case] = result }.
function ME.RunAll(content)
    local all = {}
    for _, case in ipairs(ME.CASES) do
        local cmd = ("lua5.1 tools/module_exec.lua --case %q"):format(case)
        if content and content ~= "" then cmd = cmd .. (" --content %q"):format(content) end
        local p = io.popen(cmd .. " 2>&1")
        local text = p:read("*a")
        p:close()
        local r = ME.Parse(text)
        if #r.modules == 0 then r.errors[#r.errors + 1] = "the run didn't report: " .. text:sub(1, 300) end
        all[case] = r
    end
    return all
end

---------------------------------------------------------------------------
-- The report (markdown)
---------------------------------------------------------------------------
local function Commas(n)
    local s = tostring(math.floor(n or 0))
    while true do
        local k
        s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
        if k == 0 then return s end
    end
end

function ME.Problems(all)
    local n = 0
    for _, r in pairs(all) do
        n = n + #r.dynamic + #r.errors
        for _, m in ipairs(r.modules) do if not m.ok then n = n + 1 end end
    end
    return n
end

function ME.Report(all, content, date)
    local base = all[ME.CASES[1]]
    local lines = {
        "## 9056 Embedded module execution",
        "",
        ("Made by `lua5.1 tools/module_exec.lua%s --write docs/9.0-CERTIFICATION-EVIDENCE.md` on %s; tests/module_exec_test.lua runs the same for the engine's own modules."):format(
            content and " --content <AetherGuide_Content>" or "", date or os.date("%Y-%m-%d")),
        "Each client is a separate lua5.1 process: the engine loaded against tests/uistub.lua, " ..
            (content and "the content folder's files after it (as the game loads AetherGuide_Content), " or "") ..
            "a login, then every module loaded with Engine:LoadModule (dependencies first).",
        "",
        "| Client | Modules loaded | Chunks | Source | Missing globals read while running | Lua errors |",
        "|---|---|---|---|---|---|",
    }
    for _, case in ipairs(ME.CASES) do
        local r = all[case]
        local ok, chunks, bytes = 0, 0, 0
        for _, m in ipairs(r.modules) do
            if m.ok then ok = ok + 1 end
            chunks = chunks + (m.chunks or 0); bytes = bytes + (m.bytes or 0)
        end
        lines[#lines + 1] = ("| %s | %d of %d | %s | %s KB | %d | %d |"):format(case, ok, #r.modules, Commas(chunks), Commas(bytes / 1024), #r.dynamic, #r.errors)
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = ("Guides registered once every module loaded (stand-in client): %s guides, %s steps."):format(Commas(base.guides), Commas(base.steps))
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Modules (stand-in client):"
    lines[#lines + 1] = ""
    lines[#lines + 1] = "| Module | Needs | Chunks | Source | Result |"
    lines[#lines + 1] = "|---|---|---|---|---|"
    for _, m in ipairs(base.modules) do
        lines[#lines + 1] = ("| %s | %s | %d | %s KB | %s |"):format(m.name, m.deps ~= "" and m.deps or "-", m.chunks or 0, Commas((m.bytes or 0) / 1024),
            m.ok and "loaded" or ("failed: " .. tostring(m.why)))
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Unresolved game interface:"
    lines[#lines + 1] = ""
    local any = false
    for _, case in ipairs(ME.CASES) do
        for _, d in ipairs(all[case].dynamic) do
            any = true
            lines[#lines + 1] = ("- read while running (%s): `%s` in %s/%s"):format(case, d.global, d.module, d.where)
        end
        for _, m in ipairs(all[case].modules) do
            if not m.ok then any = true; lines[#lines + 1] = ("- %s failed (%s): %s"):format(m.name, case, tostring(m.why)) end
        end
        for _, e in ipairs(all[case].errors) do
            any = true
            lines[#lines + 1] = ("- Lua error (%s): %s"):format(case, e)
        end
    end
    for _, d in ipairs(base.static) do
        any = true
        lines[#lines + 1] = ("- named in the code, not in the stand-in client: `%s` (%d chunk%s, first %s/%s)"):format(d.global, d.count, d.count == 1 and "" or "s", d.module, d.where)
    end
    if not any then
        lines[#lines + 1] = "- none: no module failed, no Lua error, no chunk read a missing global under any client, and every global the chunks' code names (functions included) exists in the stand-in client."
    end
    lines[#lines + 1] = ""
    return table.concat(lines, "\n")
end

-- Put text between "<!-- id:begin -->" and "<!-- id:end -->" in a file (made if missing).
function ME.WriteSection(path, id, text)
    local fh = io.open(path, "r")
    local doc = fh and fh:read("*a") or ""
    if fh then fh:close() end
    local b, e = "<!-- " .. id .. ":begin -->", "<!-- " .. id .. ":end -->"
    local block = b .. "\n" .. text .. "\n" .. e
    local i = doc:find(b, 1, true)
    local j = doc:find(e, 1, true)
    if i and j then doc = doc:sub(1, i - 1) .. block .. doc:sub(j + #e)
    else doc = doc .. (doc ~= "" and "\n" or "") .. block .. "\n" end
    fh = assert(io.open(path, "w"))
    fh:write(doc)
    fh:close()
end

---------------------------------------------------------------------------
-- Command line
---------------------------------------------------------------------------
if MODULE_EXEC_LIBRARY then return ME end
local args = { ... }
local opt = {}
local i = 1
while i <= #args do
    local a = args[i]
    if a == "--case" or a == "--content" or a == "--write" then opt[a:sub(3)] = args[i + 1]; i = i + 2
    else i = i + 1 end
end
if opt.case then
    local r = ME.Run({ case = opt.case, content = opt.content })
    io.write(table.concat(ME.Lines(r), "\n"), "\n")
    return
end
local all = ME.RunAll(opt.content)
local text = ME.Report(all, opt.content)
io.write(text, "\n")
if opt.write then ME.WriteSection(opt.write, "9056", text) end
os.exit(ME.Problems(all) == 0 and 0 or 1)
