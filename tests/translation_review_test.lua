-- 9.0 9054: native review status by language, and long text in narrow
-- places. tools/translations.py status (and --json) records each language's
-- native review state; /ag translate says it. The dashboard's rail shrinks a
-- label that's too long (a long translation, a large text size) before it
-- cuts it, and tools/locale_lengths.py checks every shipped translation of
-- the rail's labels fits once shrunk.
-- Run from the repo root: lua5.1 tests/translation_review_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Theme.lua", "Translate.lua", "DashboardText.lua", "Dashboard.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local T = E.Translate
print("AetherGuide translation review and narrow panels")

local function Run(cmd)
    local p = io.popen(cmd .. " 2>&1")
    local out = p:read("*a")
    local ok = p:close()
    return ok, out
end

test("the review state: not started, in review, reviewed", function()
    eq(T.State({ reviewed = 0, total = 10 }), "not started")
    eq(T.State({ reviewed = 4, total = 10 }), "in review")
    eq(T.State({ reviewed = 10, total = 10 }), "reviewed")
    eq(T.State(nil), "not started")
    local lines = table.concat(T.Lines("deDE", "Deutsch", T.Counts({ a = true, b = true }, { a = "A", b = "B" }, 1)), "\n")
    assert(lines:find("Native review: in progress.", 1, true), lines)
    lines = table.concat(T.Lines("deDE", "Deutsch", T.Counts({ a = true }, { a = "A" }, 0)), "\n")
    assert(lines:find("Native review: not started yet.", 1, true), lines)
end)

test("tools/translations.py status records every language's review state", function()
    local ok, out = Run("python3 tools/translations.py status --json")
    assert(ok, out)
    for _, code in ipairs({ "deDE", "frFR", "esES", "esMX", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }) do
        local block = out:match('"' .. code .. '": (%b{})')
        assert(block, code .. " missing")
        assert(block:find('"state": "not started"') or block:find('"state": "in review"') or block:find('"state": "reviewed"'), block)
        assert(block:find('"total": %d+'), block)
    end
end)

-- A stand-in label: 6.9 pixels a character at 12.5 points, scaled with the size.
local function Label(text, size)
    local fs = { text = text, size = size }
    function fs:GetFont() return "f", self.size, "" end
    function fs:SetFont(_, s) self.size = s end
    function fs:GetUnboundedStringWidth() return #self.text * 6.9 * self.size / 12.5 end
    return fs
end
local function Count(n) return { GetStringWidth = function() return #tostring(n) * 6 end } end

test("the dashboard's rail label shrinks to fit, then goes back", function()
    local D = E.Dashboard
    assert(D and D.FitRailLabel, "Dashboard.lua's rail fitting")
    local b = { label = Label("Reittiere und Haustiere", 12.5), count = Count(12) }
    D.FitRailLabel(b)
    assert(b.label.size < 12.5 and b.label.size >= D.RAIL_LABEL_MIN, "shrunk: " .. b.label.size)
    assert(b.label:GetUnboundedStringWidth() <= D.RailLabelRoom(12) + 1, "fits")
    b.label.text = "Gold"
    D.FitRailLabel(b)
    eq(b.label.size, 12.5, "a short label is back at its own size")
    -- A large text size (150%): English too long at 18.75 points.
    local big = { label = Label("Mounts and pets", 18.75), count = Count(140) }
    D.FitRailLabel(big)
    assert(big.label.size < 18.75, "shrunk at a large text size")
end)

test("every shipped translation of the rail's labels fits once shrunk", function()
    local ok, out = Run("python3 tools/locale_lengths.py --check")
    assert(ok, out)
    assert(out:find("0 rail labels that don't fit", 1, true), out)
end)

H.done()
