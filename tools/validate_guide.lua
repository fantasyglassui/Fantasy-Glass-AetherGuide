-- Checks guide files outside the game, with the same rules the game uses
-- (RouteCodec.lua and GuideFormat.lua; see docs/GUIDE-FORMAT.md).
--
--   lua5.1 tools/validate_guide.lua MyGuide.lua [more.lua ...] [--errors-only]
--
-- Each file is run in a closed box: it sees a stand-in AetherGuide whose
-- RegisterGuide keeps the guide for checking (every other AetherGuide call
-- does nothing), and the plain string, table and math libraries. It can't
-- read or write files or run programs. Prints every problem per guide and
-- exits with 0 when no guide has an error, 1 when one has, 2 on bad usage
-- or a file that doesn't load.
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\][^/\\]*$") or "."

local files, errorsOnly = {}, false
for _, a in ipairs(arg or {}) do
    if a == "--errors-only" then errorsOnly = true else files[#files + 1] = a end
end
if #files == 0 then
    io.stderr:write("usage: lua5.1 tools/validate_guide.lua <guide.lua> [more.lua ...] [--errors-only]\n")
    os.exit(2)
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
for _, path in ipairs(files) do
    local chunk, err = loadfile(path)
    if not chunk then
        print(("%s: doesn't load: %s"):format(path, tostring(err))); exit = 2
    else
        local found = {}
        setfenv(chunk, Box(found))
        local ok, runErr = pcall(chunk, "AetherGuide", {})
        if not ok then
            print(("%s: stopped with an error: %s"):format(path, tostring(runErr))); exit = 2
        elseif #found == 0 then
            print(("%s: no AetherGuide:RegisterGuide({ ... }) in this file"):format(path))
            if exit == 0 then exit = 1 end
        end
        for _, g in ipairs(found) do
            local report = GF.Validate(g)
            print(("%s: %s: %d errors, %d warnings, %d notes"):format(path, tostring(type(g) == "table" and g.id or "?"),
                report.errors, report.warnings, report.notes))
            for i, line in ipairs(GF.Lines(report)) do
                if not errorsOnly or report.problems[i].severity == 3 then print("  " .. line) end
            end
            if not report.ok and exit == 0 then exit = 1 end
        end
    end
end
os.exit(exit)
