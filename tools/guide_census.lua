-- Guide registration and validation over everything shipped (9.0, 9057).
-- Loads the engine against the stand-in client (tests/uistub.lua), then the
-- content folder's files after it (as the game loads AetherGuide_Content and
-- as tests/content_folder_test.lua does), logs in, loads every module, and
-- for every registered guide records:
--   registration   Engine:ValidateRouteData (the check a guide passes to count)
--   findings       GuideGen.Validate (9020): the semantic checks and the guide
--                  checks (DataLayer's, with 9105-9108's contradictions,
--                  quantities, coordinate units and hand-off); an error is
--                  fatal (it would block publishing), a warning advisory, and
--                  a place where our reference data disagree (QuestieDB has
--                  no record to settle it) "to confirm in game" (9.0 line 04)
-- With --manifest, the content's guide manifest (tools/build_content.py
-- writes guide-manifest-<version>.json next to the folder) is compared with
-- what registered: every guide it lists, with the same number of steps.
--
-- Run from the repo root:
--   lua5.1 tools/guide_census.lua [--content DIR] [--manifest FILE] [--write FILE] [--tsv FILE]
-- --write puts the report in FILE between its 9057 marks; --tsv writes one
-- line per finding (guide, step, severity, check, text).
local GC = {}

local function ContentFiles(dir)
    local files = {}
    for line in io.lines(dir .. "/AetherGuide_Content.toc") do
        line = line:gsub("\r", "")
        if line ~= "" and not line:find("^#") then files[#files + 1] = dir .. "/" .. line end
    end
    return files
end

-- Runs the census. opts: { content, extra = function(Engine) }. Returns
-- { guides = { [id] = { steps, module, valid, why, fatal, advisory } },
--   codes = { [severity .. ":" .. code] = { count, guides, example } },
--   modules = { {name, ok, why} }, errors = { text } }.
function GC.Run(opts)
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
    UI.login()
    -- Which module brought each guide: guides registered while it loads.
    local from = {}
    for id in pairs(Engine:GetAllGuides()) do from[id] = "AetherGuide (login)" end
    local res = { guides = {}, codes = {}, modules = {}, errors = {}, findings = {} }
    for _, name in ipairs(Engine.moduleOrder) do
        local ok, why = Engine:LoadModule(name)
        res.modules[#res.modules + 1] = { name = name, ok = ok and true or false, why = why }
        for id in pairs(Engine:GetAllGuides()) do if not from[id] then from[id] = name end end
    end
    if opts.extra then
        opts.extra(Engine)
        for id in pairs(Engine:GetAllGuides()) do if not from[id] then from[id] = "test" end end
    end
    local GEN = Engine.GuideGen
    local ids = {}
    for id in pairs(Engine:GetAllGuides()) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local g = Engine:GetGuide(id)
        local rec = { steps = type(g.steps) == "table" and #g.steps or 0, module = from[id], fatal = 0, advisory = 0, confirm = 0 }
        local ok, why = Engine:ValidateRouteData(g)
        rec.valid, rec.why = ok and true or false, why
        local list = GEN.Validate(g)
        for _, f in ipairs(list) do
            local sev = (f.severity == "fatal" or f.severity == "confirm") and f.severity or "advisory"
            rec[sev] = rec[sev] + 1
            local key = sev .. ":" .. tostring(f.code)
            local c = res.codes[key]
            if not c then c = { severity = sev, code = tostring(f.code), count = 0, guides = 0, example = id .. (f.idx and (" step " .. f.idx) or "") .. ": " .. tostring(f.text) }; res.codes[key] = c end
            c.count = c.count + 1
            if not c.seen then c.seen = {} end
            if not c.seen[id] then c.seen[id] = true; c.guides = c.guides + 1 end
            res.findings[#res.findings + 1] = { id, f.idx or "", sev, tostring(f.code), tostring(f.text) }
        end
        res.guides[id] = rec
    end
    for _, e in ipairs(UI.errors) do res.errors[#res.errors + 1] = e end
    print = realPrint
    return res
end

function GC.Totals(res)
    local t = { guides = 0, steps = 0, invalid = 0, fatal = 0, advisory = 0, confirm = 0, guidesFatal = 0, guidesClean = 0, guidesConfirm = 0 }
    for _, g in pairs(res.guides) do
        t.guides = t.guides + 1; t.steps = t.steps + g.steps
        if not g.valid then t.invalid = t.invalid + 1 end
        t.fatal = t.fatal + g.fatal; t.advisory = t.advisory + g.advisory; t.confirm = t.confirm + (g.confirm or 0)
        if g.fatal > 0 then t.guidesFatal = t.guidesFatal + 1 end
        if (g.confirm or 0) > 0 then t.guidesConfirm = t.guidesConfirm + 1 end
        if g.fatal == 0 and g.advisory == 0 and (g.confirm or 0) == 0 then t.guidesClean = t.guidesClean + 1 end
    end
    return t
end

-- The manifest's guides as { [id] = steps } (read with python3, which has a JSON reader).
function GC.Manifest(path)
    local p = io.popen(("python3 -c %q %q"):format(
        "import json,sys; m=json.load(open(sys.argv[1])); [print(k+chr(9)+str(len(v.get('steps',[])))) for k,v in sorted(m['guides'].items())]", path))
    local out = {}
    for line in p:lines() do
        local id, n = line:match("^(.-)\t(%d+)$")
        if id then out[id] = tonumber(n) end
    end
    p:close()
    return out
end

local function Commas(n)
    local s = tostring(math.floor(n or 0))
    while true do
        local k
        s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
        if k == 0 then return s end
    end
end
local function Cell(s) return (tostring(s):gsub("|", "/"):gsub("[\r\n]", " ")) end

function GC.Report(res, opts)
    opts = opts or {}
    local t = GC.Totals(res)
    local byModule = {}
    for _, g in pairs(res.guides) do
        local m = byModule[g.module] or { guides = 0, steps = 0, fatal = 0, advisory = 0, confirm = 0 }
        byModule[g.module] = m
        m.guides = m.guides + 1; m.steps = m.steps + g.steps; m.fatal = m.fatal + g.fatal; m.advisory = m.advisory + g.advisory
        m.confirm = m.confirm + (g.confirm or 0)
    end
    local lines = {
        "## 9057 Guide registration and validation",
        "",
        ("Made by `lua5.1 tools/guide_census.lua%s --write docs/9.0-CERTIFICATION-EVIDENCE.md` on %s%s; tests/guide_census_test.lua runs the same on the engine's own guides."):format(
            opts.content and " --content <AetherGuide_Content> --manifest <guide-manifest.json>" or "", os.date("%Y-%m-%d"),
            opts.label and (" over " .. opts.label) or ""),
        "Fatal: an error from the semantic checks or the guide checks (it blocks approving or publishing a draft, 9020). Advisory: a warning to look at. To confirm in game: our reference data disagree and QuestieDB has no record to settle it (docs/9.0-GUIDE-FINDINGS.md). Routes other than generated drafts are judged per character (side, race, class and route choice).",
        "",
        ("- Registered: **%s guides, %s steps** (%d modules loaded, %d failed; %d Lua errors)."):format(Commas(t.guides), Commas(t.steps),
            #res.modules, (function() local n = 0; for _, m in ipairs(res.modules) do if not m.ok then n = n + 1 end end; return n end)(), #res.errors),
        ("- Registration check (ValidateRouteData): %d of %s guides fail."):format(t.invalid, Commas(t.guides)),
        ("- Findings: **%s fatal** in %d guides, **%s to confirm in game** in %d guides, **%s advisory**; %d guides have none."):format(Commas(t.fatal), t.guidesFatal,
            Commas(t.confirm), t.guidesConfirm, Commas(t.advisory), t.guidesClean),
    }
    if res.manifest then
        local missing, differ, listed = {}, {}, 0
        for id, n in pairs(res.manifest) do
            listed = listed + 1
            local g = res.guides[id]
            if not g then missing[#missing + 1] = id elseif g.steps ~= n then differ[#differ + 1] = ("%s (%d listed, %d registered)"):format(id, n, g.steps) end
        end
        table.sort(missing); table.sort(differ)
        lines[#lines + 1] = ("- Guide manifest: %s guides listed; %d not registered, %d with a different step count%s."):format(Commas(listed), #missing, #differ,
            (#missing + #differ > 0) and (": " .. table.concat(missing, ", ") .. " " .. table.concat(differ, ", ")) or "")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "| Module | Guides | Steps | Fatal | To confirm | Advisory |"
    lines[#lines + 1] = "|---|---|---|---|---|---|"
    local names = {}
    for name in pairs(byModule) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local m = byModule[name]
        lines[#lines + 1] = ("| %s | %d | %s | %s | %s | %s |"):format(name, m.guides, Commas(m.steps), Commas(m.fatal), Commas(m.confirm), Commas(m.advisory))
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "| Severity | Check | Findings | Guides | Example |"
    lines[#lines + 1] = "|---|---|---|---|---|"
    local codes = {}
    for _, c in pairs(res.codes) do codes[#codes + 1] = c end
    table.sort(codes, function(a, b)
        if a.severity ~= b.severity then
            local rank = { fatal = 1, confirm = 2, advisory = 3 }
            return (rank[a.severity] or 4) < (rank[b.severity] or 4)
        end
        if a.count ~= b.count then return a.count > b.count end
        return a.code < b.code
    end)
    for _, c in ipairs(codes) do
        lines[#lines + 1] = ("| %s | %s | %s | %d | %s |"):format(c.severity, c.code, Commas(c.count), c.guides, Cell(c.example))
    end
    local invalid = {}
    for id, g in pairs(res.guides) do if not g.valid then invalid[#invalid + 1] = id .. ": " .. tostring(g.why) end end
    table.sort(invalid)
    for _, s in ipairs(invalid) do lines[#lines + 1] = "- not valid: " .. Cell(s) end
    for _, e in ipairs(res.errors) do lines[#lines + 1] = "- Lua error: " .. Cell(e) end
    if opts.note then lines[#lines + 1] = ""; lines[#lines + 1] = opts.note end
    lines[#lines + 1] = ""
    return table.concat(lines, "\n")
end

function GC.WriteSection(path, id, text)
    local fh = io.open(path, "r")
    local doc = fh and fh:read("*a") or ""
    if fh then fh:close() end
    local b, e = "<!-- " .. id .. ":begin -->", "<!-- " .. id .. ":end -->"
    local block = b .. "\n" .. text .. "\n" .. e
    local i, j = doc:find(b, 1, true), doc:find(e, 1, true)
    if i and j then doc = doc:sub(1, i - 1) .. block .. doc:sub(j + #e)
    else doc = doc .. (doc ~= "" and "\n" or "") .. block .. "\n" end
    fh = assert(io.open(path, "w"))
    fh:write(doc)
    fh:close()
end

if GUIDE_CENSUS_LIBRARY then return GC end
local args, opt = { ... }, {}
local i = 1
while i <= #args do
    local a = args[i]
    if a:match("^%-%-") then opt[a:sub(3)] = args[i + 1]; i = i + 2 else i = i + 1 end
end
local res = GC.Run({ content = opt.content })
if opt.manifest then res.manifest = GC.Manifest(opt.manifest) end
local label = opt.manifest and opt.manifest:match("guide%-manifest%-(.-)%.json$")
local text = GC.Report(res, { content = opt.content, label = label and ("content " .. label) or nil, note = opt.note })
io.write(text, "\n")
if opt.write then GC.WriteSection(opt.write, "9057", text) end
if opt.tsv then
    local fh = assert(io.open(opt.tsv, "w"))
    for _, f in ipairs(res.findings) do
        for k = 1, #f do f[k] = tostring(f[k]):gsub("[\t\n]", " ") end
        fh:write(table.concat(f, "\t"), "\n")
    end
    fh:close()
end
local t = GC.Totals(res)
os.exit((t.invalid == 0 and #res.errors == 0) and 0 or 1)
