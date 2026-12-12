-- The external tool interchange format (9.0, 9290): guides and evidence as
-- versioned JSON documents an offline application can read and write,
-- described by the schemas in docs/schemas/ (docs/API.md, "Interchange").
--
--   lua5.1 tools/interchange.lua guide <guide.lua | routes.txt> [more ...]
--       prints { "format": "aetherguide.guide", "version": 1, "guides": [...] }
--       from guide files or share text (AG2:... lines). Only guides that pass
--       the guide format's check go in; problems go to stderr.
--   lua5.1 tools/interchange.lua to-ag2 <guides.json>
--       reads such a document (from any tool) and prints each guide as the
--       share text the game reads (/ag import), one line each. A guide that
--       fails the check is left out and named on stderr.
--   lua5.1 tools/interchange.lua evidence <export.txt> [more ...]
--       prints { "format": "aetherguide.evidence", "version": 1, "reports":
--       [...] } from step report exports (/ag report export, "AGR1 ..." lines).
--
-- A guide goes guide file -> JSON -> share text without changing: every
-- field, the steps' stable ids and every number exactly. Tables that mix
-- list items and named fields aren't part of the format (no guide uses
-- them). Reads the files named only; exits 0, 1 when something was left
-- out, 2 on bad usage or an unreadable file.
local IX = { FORMAT_GUIDE = "aetherguide.guide", FORMAT_EVIDENCE = "aetherguide.evidence", VERSION = 1 }
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\][^/\\]*$") or "."

---------------------------------------------------------------------------
-- JSON, both ways (enough for these documents)
---------------------------------------------------------------------------
local function IsList(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n > 0 and n == #t
end

local ESC = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function Str(s) return '"' .. s:gsub('[%c"\\]', function(c) return ESC[c] or ("\\u%04x"):format(c:byte()) end) .. '"' end

-- loose: a table keyed by numbers that isn't a list (a quest id -> state
-- map) is written with its keys as text; without it that's an error, so a
-- guide never comes back different.
function IX.Encode(v, indent, depth, loose)
    depth = depth or 0
    local t = type(v)
    if t == "string" then return Str(v) end
    if t == "boolean" then return v and "true" or "false" end
    if t == "number" then
        assert(v == v and v ~= math.huge and v ~= -math.huge, "a number that isn't finite")
        if v % 1 == 0 and math.abs(v) < 2 ^ 53 then return ("%d"):format(v) end
        local s = ("%.17g"):format(v)
        for p = 15, 17 do local short = ("%." .. p .. "g"):format(v); if tonumber(short) == v then s = short; break end end
        return s
    end
    if t ~= "table" then error("can't write a " .. t) end
    assert(depth < 32, "nested too deep")
    local pad = indent and ("\n" .. string.rep(" ", (depth + 1) * indent)) or ""
    local close = indent and ("\n" .. string.rep(" ", depth * indent)) or ""
    local parts = {}
    if IsList(v) then
        for i = 1, #v do parts[i] = pad .. IX.Encode(v[i], indent, depth + 1, loose) end
        return "[" .. table.concat(parts, ",") .. close .. "]"
    end
    local keys, named = {}, {}
    for k in pairs(v) do
        assert(type(k) == "string" or (loose and type(k) == "number"), "a table that mixes list items and named fields")
        local name = type(k) == "number" and IX.Encode(k) or k
        assert(named[name] == nil, "two keys with the same name")
        named[name] = k
        keys[#keys + 1] = name
    end
    table.sort(keys)
    for i, k in ipairs(keys) do parts[i] = pad .. Str(k) .. (indent and ": " or ":") .. IX.Encode(v[named[k]], indent, depth + 1, loose) end
    if #parts == 0 then return "{}" end
    return "{" .. table.concat(parts, ",") .. close .. "}"
end

function IX.Decode(text)
    local pos = 1
    local function ws() pos = text:find("[^ \t\r\n]", pos) or (#text + 1) end
    local function err(what) error(("JSON: %s at byte %d"):format(what, pos), 0) end
    local value
    local function utf8(cp)
        if cp < 0x80 then return string.char(cp) end
        if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
        return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
    end
    local function str()
        pos = pos + 1
        local out = {}
        while true do
            local c = text:sub(pos, pos)
            if c == "" then err("unfinished text") end
            if c == '"' then pos = pos + 1; return table.concat(out) end
            if c == "\\" then
                local e = text:sub(pos + 1, pos + 1)
                local map = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
                if map[e] then out[#out + 1] = map[e]; pos = pos + 2
                elseif e == "u" then
                    local h = text:sub(pos + 2, pos + 5)
                    if not h:match("^%x%x%x%x$") then err("bad \\u") end
                    out[#out + 1] = utf8(tonumber(h, 16)); pos = pos + 6
                else err("bad escape") end
            else out[#out + 1] = c; pos = pos + 1 end
        end
    end
    function value(depth)
        if depth > 40 then err("nested too deep") end
        ws()
        local c = text:sub(pos, pos)
        if c == "{" then
            pos = pos + 1; local t = {}
            ws()
            if text:sub(pos, pos) == "}" then pos = pos + 1; return t end
            while true do
                ws()
                if text:sub(pos, pos) ~= '"' then err("a name was expected") end
                local k = str(); ws()
                if text:sub(pos, pos) ~= ":" then err("':' was expected") end
                pos = pos + 1
                t[k] = value(depth + 1); ws()
                local d = text:sub(pos, pos); pos = pos + 1
                if d == "}" then return t end
                if d ~= "," then err("',' or '}' was expected") end
            end
        elseif c == "[" then
            pos = pos + 1; local t = {}
            ws()
            if text:sub(pos, pos) == "]" then pos = pos + 1; return t end
            while true do
                t[#t + 1] = value(depth + 1); ws()
                local d = text:sub(pos, pos); pos = pos + 1
                if d == "]" then return t end
                if d ~= "," then err("',' or ']' was expected") end
            end
        elseif c == '"' then return str()
        elseif text:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif text:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif text:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else
            local num = text:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
            if not num or num == "" or not tonumber(num) then err("a value was expected") end
            pos = pos + #num
            return tonumber(num)
        end
    end
    local v = value(0)
    ws()
    if pos <= #text then err("text after the document") end
    return v
end

---------------------------------------------------------------------------
-- The documents
---------------------------------------------------------------------------
function IX.GuideDocument(guides) return { format = IX.FORMAT_GUIDE, version = IX.VERSION, guides = guides } end

-- The guides of a document, or nil and why. Pure.
function IX.ReadGuideDocument(doc)
    if type(doc) ~= "table" or doc.format ~= IX.FORMAT_GUIDE then return nil, "not an AetherGuide guide document (format)" end
    if doc.version ~= IX.VERSION then return nil, ("version %s; this tool reads version %d"):format(tostring(doc.version), IX.VERSION) end
    if type(doc.guides) ~= "table" then return nil, "no guides list" end
    return doc.guides
end

IX.EVIDENCE_FIELDS = { guide = "string", step = "number", sid = "string", reason = "string", build = "string", version = "string",
    map = "number", x = "number", y = "number", level = "number", class = "string", race = "string", faction = "string",
    questId = "number", action = "string", sev = "number", day = "string", why = "string", note = "string", fix = "table", fixture = "table" }

-- One parsed report (GuideReliability's GR.Parse) as a document entry: known
-- fields only, with their kinds. Pure.
function IX.EvidenceEntry(e)
    local out = {}
    for k, kind in pairs(IX.EVIDENCE_FIELDS) do
        local v = e[k]
        if kind == "number" then v = tonumber(v) end
        if v ~= nil and type(v) == kind then out[k] = v end
    end
    return out
end

function IX.EvidenceDocument(reports) return { format = IX.FORMAT_EVIDENCE, version = IX.VERSION, reports = reports } end

---------------------------------------------------------------------------
-- The command line
---------------------------------------------------------------------------
local function Engine()
    local E = { L = setmetatable({}, { __index = function(_, k) return k end }) }
    local saved = AetherGuide
    AetherGuide = E
    for _, f in ipairs({ "RouteCodec.lua", "GuideFormat.lua" }) do
        local chunk, err = loadfile(here .. "/" .. f)
        if not chunk then io.stderr:write("can't load " .. f .. ": " .. tostring(err) .. "\n"); os.exit(2) end
        chunk("AetherGuide", {})
    end
    AetherGuide = saved
    return E
end

local function Read(path)
    local f = io.open(path, "rb")
    if not f then io.stderr:write(path .. ": can't be read\n"); os.exit(2) end
    local body = f:read("*a"); f:close()
    return body
end

-- Guides from a guide file (run in a closed box) or from share text.
local function GuidesFrom(E, path, body)
    local found = {}
    if body:match("^%s*AG2:") or body:match("\nAG2:") then
        for line in (body .. "\n"):gmatch("([^\n]*)\n") do
            line = line:gsub("\r$", "")
            if line:match("^%s*AG2:") then
                local g, err = E:ParseGuideString(line)
                if g then found[#found + 1] = g else io.stderr:write(path .. ": not a route: " .. tostring(err) .. "\n") end
            end
        end
        return found
    end
    local chunk, err = loadstring(body, "@" .. path)
    if not chunk then io.stderr:write(path .. ": doesn't load: " .. tostring(err) .. "\n"); os.exit(2) end
    local stand = setmetatable({ API_VERSION = 1, L = E.L }, { __index = function() return function() end end })
    function stand:RegisterGuide(g) found[#found + 1] = g; return true end
    setfenv(chunk, { AetherGuide = stand, string = string, table = table, math = math, pairs = pairs, ipairs = ipairs,
        type = type, tostring = tostring, tonumber = tonumber, select = select, unpack = unpack, next = next })
    local ok, runErr = pcall(chunk, "AetherGuide", {})
    if not ok then io.stderr:write(path .. ": stopped with an error: " .. tostring(runErr) .. "\n"); os.exit(2) end
    return found
end

local function Main()
    local mode = arg[1]
    local files = {}
    for i = 2, #arg do files[#files + 1] = arg[i] end
    if not (mode == "guide" or mode == "to-ag2" or mode == "evidence") or #files == 0 then
        io.stderr:write("usage: lua5.1 tools/interchange.lua guide <guide.lua|routes.txt> [...]\n"
            .. "       lua5.1 tools/interchange.lua to-ag2 <guides.json>\n"
            .. "       lua5.1 tools/interchange.lua evidence <export.txt> [...]\n")
        os.exit(2)
    end
    local exit = 0
    if mode == "evidence" then
        local GR = dofile(here .. "/tools/reliability_stub.lua")(here)
        local reports = {}
        for _, path in ipairs(files) do
            for _, e in ipairs(GR.Parse(Read(path))) do reports[#reports + 1] = IX.EvidenceEntry(e) end
        end
        print(IX.Encode(IX.EvidenceDocument(reports), 1, 0, true))
        os.exit(0)
    end
    local E = Engine()
    if mode == "guide" then
        local out = {}
        for _, path in ipairs(files) do
            for _, g in ipairs(GuidesFrom(E, path, Read(path))) do
                local report = E.GuideFormat.Validate(g)
                if report.ok then
                    local copy = E:CopyRouteData(g)
                    local ok, text = pcall(IX.Encode, copy)
                    if ok then out[#out + 1] = copy
                    else io.stderr:write(("%s: %s: left out: %s\n"):format(path, tostring(g.id), tostring(text))); exit = 1 end
                else
                    io.stderr:write(("%s: %s: left out, %d errors\n"):format(path, tostring(type(g) == "table" and g.id), report.errors)); exit = 1
                end
            end
        end
        print(IX.Encode(IX.GuideDocument(out), 1))
        os.exit(exit)
    end
    local ok, doc = pcall(IX.Decode, Read(files[1]))
    if not ok then io.stderr:write(files[1] .. ": " .. tostring(doc) .. "\n"); os.exit(2) end
    local guides, why = IX.ReadGuideDocument(doc)
    if not guides then io.stderr:write(files[1] .. ": " .. why .. "\n"); os.exit(2) end
    for _, g in ipairs(guides) do
        local text, err = E:ExportGuideToString(g)
        if text then io.write(text, "\n")
        else io.stderr:write(("%s: left out: %s\n"):format(tostring(type(g) == "table" and g.id), tostring(err))); exit = 1 end
    end
    os.exit(exit)
end

if arg and (arg[0] or ""):match("interchange%.lua$") then Main() end
return IX
