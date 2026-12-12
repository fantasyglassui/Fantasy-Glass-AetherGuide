-- The correction triage queue (9.0, 9103) for exported step reports: every
-- "AGR1 ..." line from /ag report export, from any number of players, grouped
-- by the step's stable id (the guide manifest's), worst first. Reports about
-- the same step link to one issue id (AG-xxxxxxxx), the same in every run.
--
--   lua5.1 tools/triage_reports.lua export1.txt [export2.txt ...] [--json]
--
-- Reads the files only. Exits 0, or 2 on bad usage or an unreadable file.
local here = (arg and arg[0] or ""):match("^(.*)[/\\]tools[/\\][^/\\]*$") or "."
local GR = dofile(here .. "/tools/reliability_stub.lua")(here)

local files, json = {}, false
for _, a in ipairs(arg or {}) do if a == "--json" then json = true else files[#files + 1] = a end end
if #files == 0 then io.stderr:write("usage: lua5.1 tools/triage_reports.lua <export.txt> [more ...] [--json]\n"); os.exit(2) end

local entries = {}
for _, f in ipairs(files) do
    local h = io.open(f, "rb")
    if not h then io.stderr:write("can't read " .. f .. "\n"); os.exit(2) end
    for _, e in ipairs(GR.Parse(h:read("*a"))) do entries[#entries + 1] = e end
    h:close()
end

local issues = GR.Triage(entries)
if json then
    local function q(s) return '"' .. tostring(s):gsub('[%c"\\]', function(c) return ("\\u%04x"):format(c:byte()) end) .. '"' end
    local out = {}
    for _, g in ipairs(issues) do
        local reasons = {}
        for r, n in pairs(g.reasons) do reasons[#reasons + 1] = q(r) .. ":" .. n end
        table.sort(reasons)
        out[#out + 1] = ("{%s:%s,%s:%s,%s:%s,%s:%d,%s:%d,%s:{%s}}"):format(q("issue"), q(g.issue), q("guide"), q(g.guide),
            q("step"), q(g.sid), q("severity"), g.severity, q("reports"), g.count, q("reasons"), table.concat(reasons, ","))
    end
    print("[" .. table.concat(out, ",\n") .. "]")
else
    print(("%d reports, %d issues"):format(#entries, #issues))
    for _, l in ipairs(GR.TriageLines(issues)) do print(l) end
end
