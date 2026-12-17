-- 9.0 9053: format signatures at run time (Locales.lua). A translation whose
-- %s %d %.1f %% specifiers (in order), {template} names or stray % don't
-- match the English text is never used: the English text shows instead and
-- string.format can't fail. Every shipped translation passes; lookups fall
-- back to English for what a language leaves out.
-- Run from the repo root: lua5.1 tests/locale_runtime_formats_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Translate.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local L = E.L
print("AetherGuide locale formats at run time")

test("signatures: the same cases as tools/check_locale_formats.py", function()
    local bad = { { "Buy %dx %s", "Kaufe %sx %d" }, { "Buy %dx %s", "Kaufe %s" }, { "%d yds", "%1$d m" },
        { "Hello", "50% weniger" }, { "Hi {name}", "Hi {nom}" }, { "%.1f s", "%d s" }, { "%d%%", "%d%" } }
    local good = { { "Buy %dx %s", "Kaufe %dx %s" }, { "%d%%", "%d%%" }, { "Hi {name}", "Hallo {name}" },
        { "under 20% health", "unter 20 % Gesundheit" }, { "%5.2f yd", "%5.2f m" }, { "Plain", "Schlicht" } }
    for _, c in ipairs(bad) do eq(E.FormatMatches(c[1], c[2]), false, c[1] .. " / " .. c[2]) end
    for _, c in ipairs(good) do eq(E.FormatMatches(c[1], c[2]), true, c[1] .. " / " .. c[2]) end
end)

test("a translation that doesn't match isn't used; the English shows and formats", function()
    E.LOCALE = "deDE"
    E.localeFormatRejects.deDE = nil
    E:RegisterLocale("deDE", {
        ["Buy %dx %s"] = "Kaufe %sx %d",
        ["Hello %s"] = "Hallo %s",
        ["%d%% done"] = "%d% fertig",
        ["Score: %.1f"] = "Punkte: %.1f",
    })
    eq(L["Buy %dx %s"], "Buy %dx %s", "swapped specifiers: English")
    eq(L["Buy %dx %s"]:format(3, "bread"), "Buy 3x bread")
    eq(L["Hello %s"], "Hallo %s", "a good one is used")
    eq(L["%d%% done"], "%d%% done", "a stray %: English")
    eq(L["Score: %.1f"]:format(2.25), "Punkte: 2.2")
    eq(L["Never translated %s"], "Never translated %s", "a missing one falls back to English")
    local r = E.localeFormatRejects.deDE
    eq(r.count, 2)
    local c = E.Translate.Counts({ a = true }, {}, 0)
    c.rejected = r.count
    local lines = table.concat(E.Translate.Lines("deDE", "Deutsch", c), "\n")
    assert(lines:find("2 shown in English because their placeholders"), lines)
end)

test("switching languages checks the same, and pack text too", function()
    E.keepAllLocales = true
    E:RegisterLocale("frFR", { ["Buy %dx %s"] = "Achetez %dx %s", ["Hello %s"] = "Bonjour" })
    E:SetLocale("frFR")
    eq(L["Buy %dx %s"], "Achetez %dx %s")
    eq(L["Hello %s"], "Hello %s", "a lost %s: English")
    eq(E.localeFormatRejects.frFR.count, 1)
    E:RegisterPackText({ frFR = { ["%d points"] = "%s points", ["Fine"] = "Bien" } })
    eq(E:PackText("%d points"), "%d points")
    eq(E:PackText("Fine"), "Bien")
    E:SetLocale("enUS")
    eq(L["Buy %dx %s"], "Buy %dx %s")
    E.keepAllLocales = false
end)

test("note templates in another language keep their {names}", function()
    E.keepAllLocales = true
    E:RegisterLocale("esES", { ["Accept {quest}."] = "Acepta {mision}.", ["Turn in {quest}."] = "Entrega {quest}." })
    local own = E.noteTemplateText.esES
    eq(own["Accept {quest}."], nil, "a renamed {name} isn't kept")
    eq(own["Turn in {quest}."], "Entrega {quest}.")
    E.keepAllLocales = false
end)

test("every shipped translation is used at run time", function()
    local problems = {}
    for _, code in ipairs({ "deDE", "frFR", "esES", "esMX", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }) do
        E.LOCALE = code
        E.localeFormatRejects[code] = nil
        local chunk = assert(loadfile("Locales/" .. code .. ".lua"))
        chunk("AetherGuide", {})
        local r = E.localeFormatRejects[code]
        if r and r.count > 0 then problems[#problems + 1] = code .. ": " .. r.count .. " (" .. tostring(r.keys[1]) .. ")" end
    end
    E:SetLocale("enUS")
    assert(#problems == 0, table.concat(problems, "; "))
end)

H.done()
