-- 9.0 feature 8: the bug report in the copy window (UI.lua), selected for
-- Ctrl+C, with "Copy short" and "Copy full"; "Report a problem" in Tools >
-- More (Modern Glass). The whole add-on, loaded as the game loads it.
-- Run from the repo root: lua5.1 tests/bug_summary_window_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: bug report window")

function UnitFactionGroup() return "Alliance" end
AetherGuideDB = nil
UI.login()
local C, BR = E.ConceptA, E.BugReport

-- 10.0 (10-701): the inspector window is made the first time one opens.
assert(_G.AetherGuideInspectorDialog == nil, "not made at login")
E.MakeTrackerDialogs()
local dialog = _G.AetherGuideInspectorDialog
-- A shown button with this label (its own text or its label's).
local function Labelled(c, label)
    if c.text == label then return true end
    if c.fs and c.fs.text == label then return true end
    for _, k in ipairs(c.children or {}) do if k.kind == "FontString" and k.text == label then return true end end
    return false
end
local function Find(parent, label)
    for _, c in ipairs(parent.children or {}) do
        if c.scripts and c.scripts.OnClick and UI.shown(c) and Labelled(c, label) then return c end
        local inner = Find(c, label)
        if inner then return inner end
    end
end
local function Box()
    for _, c in ipairs(_G.AetherGuideInspectorScroll.children or {}) do
        if c.kind == "EditBox" then return c end
    end
end

test("/ag bug opens the report with the summary on top, selected, and the two copy buttons", function()
    SlashCmdList["AETHERGUIDE"]("bug")
    eq(UI.shown(dialog), true, "the copy window")
    local box = Box()
    assert(box, "the text box")
    eq((box.text or ""):sub(1, #BR.HEADER), BR.HEADER, "summary first")
    assert((box.text or ""):find("\n\n" .. BR.FULL_HEADER .. "\n", 1, true), "then the full report")
    assert(Find(dialog, "Copy short"), "Copy short")
    assert(Find(dialog, "Copy full"), "Copy full")
    eq(Find(dialog, "Validate routes"), nil, "the inspector's own buttons step aside")
end)

test("Copy short: only the summary; Copy full: everything", function()
    local box = Box()
    box.HighlightText = function(self) self.selected = self.text end
    local short = Find(dialog, "Copy short")
    short.scripts.OnClick(short)
    eq(box.selected, box.text, "selected for Ctrl+C")
    eq(box.text:find(BR.FULL_HEADER, 1, true), nil, "no full report")
    eq(box.text:sub(1, #BR.HEADER), BR.HEADER, "the summary")
    local n = 0
    for _ in (box.text .. "\n"):gmatch("(.-)\n") do n = n + 1 end
    assert(n <= 12, "about ten lines: " .. n)
    local full = Find(dialog, "Copy full")
    full.scripts.OnClick(full)
    assert(box.text:find(BR.FULL_HEADER, 1, true), "the full report")
end)

test("the inspector afterwards has its own buttons back", function()
    SlashCmdList["AETHERGUIDE"]("inspect")
    assert(Find(dialog, "Validate routes"), "inspector buttons")
    eq(Find(dialog, "Copy short"), nil, "copy buttons hidden")
    dialog:Hide()
end)

test("Tools > More has Report a problem, which opens the report", function()
    local cards = C.GlassMoreCards()
    local row
    for _, a in ipairs(cards[1].actions) do if a.label == "Report a problem" then row = a end end
    assert(row, "listed")
    row.run()
    eq(UI.shown(dialog), true, "opens it")
    assert(Find(dialog, "Copy short"), "in bug mode")
    dialog:Hide()
end)

test("no errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
