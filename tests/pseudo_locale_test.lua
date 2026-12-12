-- 9.0 9267: the pseudo-language test mode (Locales.lua, Translate.lua).
-- Every string comes back longer, accented and in [brackets], format
-- specifiers, {names} and colour codes untouched, so string.format and the
-- 9053 signature check still pass for every English string; a string the
-- locale files don't list (or, in another language, one with no
-- translation) is marked [!! ... !!]. Off again, L gives what it gave.
-- Run from the repo root: lua5.1 tests/pseudo_locale_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Translate.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local L = E.L
print("AetherGuide pseudo-language")

test("text gets longer, accented and bracketed; the codes inside stay", function()
    local p = E.PseudoText("Go to %s at %d%% {npc} |cffffd966/ag bug|r now")
    assert(p:sub(1, 1) == "[" and p:sub(-1) == "]", p)
    assert(#p > #"Go to %s at %d%% {npc} |cffffd966/ag bug|r now" * 1.3, "longer: " .. p)
    assert(p:find("%s", 1, true) and p:find("%d%%", 1, true) and p:find("{npc}", 1, true), "specifiers kept: " .. p)
    assert(p:find("|cffffd966", 1, true) and p:find("|r", 1, true), "colour kept: " .. p)
    assert(not p:find("Go to", 1, true), "letters changed: " .. p)
    eq(p:format("Goldshire", 50), p:gsub("%%s", "Goldshire"):gsub("%%d", "50"):gsub("%%%%", "%%"))
end)

test("every English string keeps its format signature and still formats", function()
    local n = 0
    for key in pairs(E.locales.enUS) do
        local p = E.PseudoText(key)
        assert(E.FormatMatches(key, p), "signature changed: " .. key .. " -> " .. p)
        n = n + 1
    end
    assert(n > 1000, n)
end)

test("on: lookups are pseudo, unknown strings are marked; off: back as they were", function()
    local known = "Next step"
    assert(E.locales.enUS[known], "a known string")
    eq(L[known], known)
    E:SetSetting("pseudoLocale", true)
    assert(E.pseudoLocale, "on")
    local p = L[known]
    assert(p ~= known and p:sub(1, 1) == "[" and not p:find("!!", 1, true), p)
    local m = L["A string nobody listed"]
    assert(m:find(E.PSEUDO_MISSING_OPEN, 1, true) == 1, m)
    E:SetSetting("pseudoLocale", false)
    eq(L[known], known)
    eq(L["A string nobody listed"], "A string nobody listed")
end)

test("in another language: translations are pseudo, untranslated text is marked, switching keeps the mode", function()
    E.keepAllLocales = true
    E:RegisterLocale("deDE", { ["Next step"] = "N\195\164chster Schritt" })
    E:SetLocale("deDE")
    eq(L["Next step"], "N\195\164chster Schritt")
    E:SetPseudoLocale(true)
    local p = L["Next step"]
    assert(p:find("\195\164", 1, true) and not p:find("!!", 1, true), "the translation, pseudo: " .. p)
    assert(L["Previous step"]:find("[!!", 1, true), "untranslated is marked")
    E:SetLocale("enUS")
    assert(E.pseudoLocale and not L["Next step"]:find("\195\164", 1, true), "still on after switching")
    E:SetPseudoLocale(false)
    eq(L["Next step"], "Next step")
    E.keepAllLocales = false
end)

test("/ag translate pseudo turns it on and off and says so", function()
    local out = {}
    local was = E.Print
    E.Print = function(_, t) out[#out + 1] = t end
    E.slashCommands.translate.fn("pseudo on")
    assert(E:GetSetting("pseudoLocale") == true and E.pseudoLocale, "on")
    E.slashCommands.translate.fn("pseudo off")
    E.Print = was
    assert(E:GetSetting("pseudoLocale") == false and not E.pseudoLocale, "off")
    assert(#out >= 2, "said so")
end)

H.done()
