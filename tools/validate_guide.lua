-- Checks guide files outside the game, with the same rules the game uses
-- (RouteCodec.lua and GuideFormat.lua; see docs/GUIDE-FORMAT.md).
--
--   lua5.1 tools/validate_guide.lua MyGuide.lua [more.lua ...] [--errors-only]
--   lua5.1 tools/validate_guide.lua --ag2 MyGuide.lua [more.lua ...]
--   lua5.1 tools/validate_guide.lua --from-ag2 routes.txt [more.txt ...]
--
-- 9.0 (9039), the round trip for authoring tools outside the game:
--   --ag2       prints each guide without an error as the share text the
--               game reads (/ag import), one line each (the report goes to
--               stderr).
--   --from-ag2  reads share text (one AG2:... line per route: what
--               /ag studio publish, the editor's Share and --ag2 give) and
--               prints a guide file for each, which --ag2 turns back into
--               the same text. Nothing is lost on the way: every field, the
--               steps' stable ids and every number exactly.
--
-- Each file is run in a closed box: it sees a stand-in AetherGuide whose
-- RegisterGuide keeps the guide for checking (every other AetherGuide call
-- does nothing), and the plain string, table and math libraries. It can't
-- read or write files or run programs. Prints every problem per guide and
-- exits with 0 when no guide has an error, 1 when one has, 2 on bad usage
-- or a file that doesn't load.
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\][^/\\]*$") or "."

local files, errorsOnly, mode = {}, false, "check"
for _, a in ipairs(arg or {}) do
    if a == "--errors-only" then errorsOnly = true
    elseif a == "--ag2" then mode = "ag2"
    elseif a == "--from-ag2" then mode = "from"
    else files[#files + 1] = a end
end
if #files == 0 then
    io.stderr:write("usage: lua5.1 tools/validate_guide.lua <guide.lua> [more.lua ...] [--errors-only]\n"
        .. "       lua5.1 tools/validate_guide.lua --ag2 <guide.lua> [more.lua ...]\n"
        .. "       lua5.1 tools/validate_guide.lua --from-ag2 <routes.txt> [more.txt ...]\n")
    os.exit(2)
end
-- The report goes to stdout normally; with --ag2 stdout is only the share text.
local function say(line)
    if mode == "ag2" then io.stderr:write(line, "\n") else print(line) end
end

-- The engine's own checks, loaded against a small stand-in.
local E = { L = setmetatable({}, { __index = function(_, k) return k end }) }
AetherGuide = E
for _, f in ipairs({ "RouteCodec.lua", "GuideFormat.lua" }) do
    local chunk, err = loadfile(here .. "/" .. f)
    if not chunk then io.stderr:write("can't load " .. f .. ": " .. tostring(err) .. "\n"); os.exit(2) end
    chunk("AetherGuide", {})
end
local GF = assert(E.GuideFormat, "GuideFormat.lua didn't load")
AetherGuide = nil

-- What a guide file sees.
local function Box(found)
    local stand = setmetatable({ API_VERSION = 1, L = E.L }, { __index = function() return function() end end })
    function stand:RegisterGuide(g) found[#found + 1] = g; return true end
    local env = { AetherGuide = stand, string = string, table = table, math = math, pairs = pairs, ipairs = ipairs,
        type = type, tostring = tostring, tonumber = tonumber, select = select, unpack = unpack, next = next,
        setmetatable = setmetatable, rawget = rawget, rawset = rawset, assert = assert, error = error, pcall = pcall }
    return env
end

local exit = 0
-- Share text in, guide files out.
if mode == "from" then
    local n = 0
    for _, path in ipairs(files) do
        local f = io.open(path, "rb")
        if not f then io.stderr:write(path .. ": can't be read\n"); os.exit(2) end
        local body = f:read("*a"); f:close()
        local lineNo = 0
        for line in (body .. "\n"):gmatch("([^\n]*)\n") do
            lineNo = lineNo + 1
            line = line:gsub("\r$", "")
            if line:match("^%s*AG2:") then
                local g, err = E:ParseGuideString(line)
                local lua = g and E:ExportGuideToLua(g)
                if not lua then
                    io.stderr:write(("%s:%d: not a route: %s\n"):format(path, lineNo, tostring(err))); exit = 1
                else
                    n = n + 1
                    io.write(n > 1 and "\n" or "", "-- ", tostring(g.id), " (from ", path, ")\n", lua, "\n")
                end
            elseif line:match("%S") then
                io.stderr:write(("%s:%d: not share text (AG2:...), left out\n"):format(path, lineNo))
            end
        end
    end
    if n == 0 and exit == 0 then io.stderr:write("no share text (AG2:...) found\n"); exit = 1 end
    os.exit(exit)
end
for _, path in ipairs(files) do
    local chunk, err = loadfile(path)
    if not chunk then
        say(("%s: doesn't load: %s"):format(path, tostring(err))); exit = 2
    else
        local found = {}
        setfenv(chunk, Box(found))
        local ok, runErr = pcall(chunk, "AetherGuide", {})
        if not ok then
            say(("%s: stopped with an error: %s"):format(path, tostring(runErr))); exit = 2
        elseif #found == 0 then
            say(("%s: no AetherGuide:RegisterGuide({ ... }) in this file"):format(path))
            if exit == 0 then exit = 1 end
        end
        for _, g in ipairs(found) do
            local report = GF.Validate(g)
            say(("%s: %s: %d errors, %d warnings, %d notes"):format(path, tostring(type(g) == "table" and g.id or "?"),
                report.errors, report.warnings, report.notes))
            for i, line in ipairs(GF.Lines(report)) do
                if not errorsOnly or report.problems[i].severity == 3 then say("  " .. line) end
            end
            if not report.ok and exit == 0 then exit = 1 end
            if mode == "ag2" and report.ok then
                local text, err = E:ExportGuideToString(g)
                if text then io.write(text, "\n")
                else say(("%s: %s: can't be written as share text: %s"):format(path, tostring(g.id), tostring(err))); exit = 1 end
            end
        end
    end
end
os.exit(exit)
