-- Translated text clipping (6.0 final #34): a button label longer than its
-- button shrinks and is cut instead of spilling out, and no shipped
-- translation of a fixed-width button label is too long for it.
-- Run from the repo root: lua5.1 tests/label_fit_test.lua
local H = dofile("tests/harness.lua")({ "Theme.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide label fit tests")

test("the font size for a label: whole when it fits, smaller to fit, never under the least", function()
    eq(Engine.FitFontSize(10, 100, 80), 10, "fits")
    eq(Engine.FitFontSize(10, 100, 100), 10, "just fits")
    eq(Engine.FitFontSize(10, 100, 125), 8, "a quarter too long: 8")
    eq(Engine.FitFontSize(10, 100, 400), 8, "far too long: the least, then it's cut")
    eq(Engine.FitFontSize(12, 100, 150), 8, "two thirds")
    eq(Engine.FitFontSize(10, nil, 400), 10, "no room known")
    eq(Engine.FitFontSize(7, 100, 400), 7, "never above its own size")
end)

test("a glass button's long label shrinks and is cut; a short one is put back", function()
    local btn = { w = 80, label = nil }
    local fs = { size = 10, width = 0, wrap = true }
    function fs:GetFont() return "f", self.size, "" end
    function fs:SetFont(_, size) self.size = size end
    function fs:GetStringWidth() return #(self.text or "") * 6 end
    function fs:SetWidth(w) self.width = w end
    function fs:SetWordWrap(v) self.wrap = v end
    function fs:SetText(t) self.text = t end
    function btn:GetWidth() return self.w end
    local fit = Engine.FitButtonLabel
    fs.text = "Texto para compartilhar" -- 23 characters = 138 wide, 72 available
    assert(fit(btn, fs), "ran")
    eq(fs.size, 8, "at the least size")
    eq(fs.width, 72, "the label is held to the button")
    eq(fs.wrap, false, "cut with ..., not wrapped over the next row")
    fs.text = "Close"
    fit(btn, fs)
    eq(fs.size, 10, "a short label is back at its own size")
end)

test("no translation of a fixed-width button label is too long for its button", function()
    local p = io.popen("python3 tools/locale_lengths.py --check 2>&1")
    local out = p:read("*a")
    local ok = p:close()
    assert(ok, out)
    assert(out:find("0 button labels that don't fit", 1, true), out)
end)

H.done()
