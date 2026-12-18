-- 10.0 (10-704): native-speaker review files for German, French and Russian
-- (tools/translations.py review): every English string once, with where it
-- shows, about how much room it has and how visible it is, the Modern Glass
-- pages and the tracker first; they import back like any sheet.
-- Run from the repo root: lua5.1 tests/translation_review_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: translation review files (10-704)")

local function Run(py)
    local path = os.tmpname()
    local f = assert(io.open(path, "w"))
    f:write(py)
    f:close()
    local p = io.popen("python3 '" .. path .. "' 2>&1")
    local out = p:read("*a")
    p:close()
    os.remove(path)
    return out
end

local PY = [==[
import csv, importlib.util, io, pathlib, sys
spec = importlib.util.spec_from_file_location("tr", "tools/translations.py")
tr = importlib.util.module_from_spec(spec); spec.loader.exec_module(tr)
]==]

test("the review rows: every string once, the columns, sorted by visibility", function()
    local out = Run(PY .. [==[
keys = tr.english()
rows = tr.review_rows("deDE")
assert len(rows) == len(keys), (len(rows), len(keys))
assert len(set(r[0] for r in rows)) == len(keys), "each key once"
assert all(len(r) == len(tr.REVIEW_COLUMNS) for r in rows)
assert tr.REVIEW_COLUMNS == ["key", "english", "translation", "status", "note", "where", "limit", "visibility"]
vis = [int(r[7]) for r in rows]
assert vis == sorted(vis), "sorted by visibility"
assert vis[0] == 1 and set(vis) <= {1, 2, 3, 4}
by = {tr.from_cell(r[1]): r for r in rows}
skip = by["Skip"]
assert skip[7] == "1", skip
assert "UI.lua" in skip[5] or "GlassTracker.lua" in skip[5], skip
assert skip[6] and int(skip[6]) >= len("Skip"), skip
first = [r for r in rows if r[7] == "1"]
assert any("GlassTracker.lua" in r[5] or "ConceptA" in r[5] or "Glass" in r[5] for r in first[:200]), "Glass pages first"
print("OK", len(rows))
]==])
    assert(out:match("^OK %d+"), out)
end)

test("a filled review file imports: changed rows are written, ok rows marked, bad rows refused", function()
    local out = Run(PY .. [==[
keys = tr.english()
rows = tr.review_rows("deDE")
by = {tr.from_cell(r[1]): r for r in rows}
cur = tr.read_locale("deDE")
sheet = io.StringIO()
w = csv.writer(sheet)
w.writerow(tr.REVIEW_COLUMNS)
a = list(by["Skip"]); a[2] = "Weiter springen"; a[3] = "changed"; w.writerow(a)
b = list(by["Next"]); b[3] = "ok"; w.writerow(b)
fmt = [r for r in rows if "%d" in tr.from_cell(r[1])][0]
c = list(fmt); c[2] = "ohne Zahl"; c[3] = "changed"; w.writerow(c)
path = pathlib.Path("/tmp/ag_review_import_test.csv")
path.write_text(sheet.getvalue(), encoding="utf-8")
changes, reviews, refused = tr.plan_import("deDE", tr.read_sheet(path), keys=keys, current=cur, rev={})
path.unlink()
assert changes == {"Skip": "Weiter springen"}, changes
assert set(reviews) == {"Skip", "Next"}, reviews
assert len(refused) == 1 and "placeholders" in refused[0][2][0], refused
print("OK")
]==])
    assert(out:match("^OK"), out)
end)

test("the shipped review files are there for German, French and Russian, with the columns", function()
    for _, code in ipairs({ "deDE", "frFR", "ruRU" }) do
        local f = assert(io.open("translations/review/" .. code .. ".csv", "r"), code .. " review file")
        local head = f:read("*l")
        f:close()
        head = head:gsub("^\239\187\191", ""):gsub("\r$", "")
        assert(head == "key,english,translation,status,note,where,limit,visibility", code .. ": " .. head)
    end
end)

test("docs/TRANSLATION-REVIEW.md says how to fill them in and bring them back", function()
    local doc = assert(io.open("docs/TRANSLATION-REVIEW.md")):read("*a")
    for _, words in ipairs({ "translations/review/deDE.csv", "translations/review/ruRU.csv", "`changed`", "`ok`",
        "tools/translations.py import translations/review/deDE.csv", "visibility", "limit", "tools/translations.py review" }) do
        assert(doc:find(words, 1, true), "doc: " .. words)
    end
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
