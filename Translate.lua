-- AetherGuide/Translate.lua
-- How good is my language? (5.0 #132.) /ag translate says which language
-- AetherGuide is using, how many of its strings a native speaker has
-- reviewed, how many are still machine-written or in English, and how to
-- help. The reviewed counts come from TranslationCounts.lua, which
-- tools/translations.py writes from translations/reviewed.json.
--
--   /ag translate         the numbers and how to help
--   /ag translate link    the help page's address, ready to copy
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local T = {}
E.Translate = T
T.URL = "https://aetherguide.fantasyglassui.com/help/translate/"

-- Counts(english, strings, reviewed): english is the set of English strings
-- (key -> anything), strings the language's translations (key -> text),
-- reviewed how many a person has checked. Returns total, translated,
-- reviewed, machine (translated but not reviewed) and english (still shown
-- in English).
function T.Counts(english, strings, reviewed)
    local total, translated = 0, 0
    for key in pairs(english or {}) do
        total = total + 1
        local text = strings and strings[key]
        if type(text) == "string" and text ~= "" then translated = translated + 1 end
    end
    reviewed = math.max(0, math.min(tonumber(reviewed) or 0, translated))
    return { total = total, translated = translated, reviewed = reviewed,
        machine = translated - reviewed, english = total - translated }
end

-- Percent of total, rounded down, so 99.6% reads 99% and not "done".
function T.Percent(part, total)
    if not total or total <= 0 then return 0 end
    return math.floor(part * 100 / total)
end

-- A language's native review state (9054): "not started" until a person has
-- checked a string, "reviewed" once every string is, else "in review". The
-- same words as tools/translations.py status. Pure.
function T.State(c)
    if type(c) ~= "table" or (tonumber(c.reviewed) or 0) <= 0 then return "not started" end
    if c.reviewed >= (tonumber(c.total) or 0) and (tonumber(c.total) or 0) > 0 then return "reviewed" end
    return "in review"
end
T.STATE_TEXT = { ["not started"] = L["Native review: not started yet."], ["in review"] = L["Native review: in progress."],
    reviewed = L["Native review: done."] }

-- The lines /ag translate prints. name is the language's own name, c the
-- result of Counts (nil for English).
function T.Lines(code, name, c)
    local out = {}
    if code == "enUS" or not c then
        out[1] = L["AetherGuide is in English, the language it's written in."]
        out[2] = L["Speak another language? Help check its translation: %s"]:format(T.URL)
        return out
    end
    out[1] = L["Language: %s (%s)."]:format(name or code, code)
    out[2] = L["%d of %d strings reviewed by a native speaker (%d%%)."]:format(c.reviewed, c.total, T.Percent(c.reviewed, c.total))
    out[3] = L["%d machine-written, not checked yet."]:format(c.machine)
    out[#out + 1] = T.STATE_TEXT[T.State(c)]
    if c.english > 0 then out[#out + 1] = L["%d still shown in English."]:format(c.english) end
    if (tonumber(c.rejected) or 0) > 0 then
        out[#out + 1] = L["%d shown in English because their placeholders don't match the English text."]:format(c.rejected)
    end
    if c.reviewed >= c.total and c.total > 0 then
        out[#out + 1] = L["Every string is reviewed. Spot something odd anyway? Tell us: %s"]:format(T.URL)
    else
        out[#out + 1] = L["Help: download your language's sheet, fix what reads wrong and send it back. How: %s"]:format(T.URL)
    end
    out[#out + 1] = L["/ag translate link shows the address to copy."]
    return out
end

-- The numbers for the language in use.
function T:Current()
    local code = E.LOCALE or "enUS"
    if code == "enUS" then return code, nil end
    local strings = {}
    for key, text in pairs(L) do strings[key] = text end   -- the language's own strings (rawset in Locales.lua)
    local counts = E.TRANSLATION_REVIEWED or {}
    local c = T.Counts(E.locales and E.locales.enUS, strings, counts[code])
    local r = E.localeFormatRejects and E.localeFormatRejects[code]
    c.rejected = r and r.count or 0
    return code, c
end

-- The pseudo-language (9267, Locales.lua): a test mode for how the screens
-- cope with longer text, and which strings have no translation.
E:RegisterSetting({ key = "pseudoLocale", section = "other", default = false,
    label = L["Pseudo-language test mode"],
    tooltip = L["Shows AetherGuide's text longer, accented and in [brackets], and marks text with no translation [!! like this !!], so cut-off labels and missing translations stand out. For checking layouts; text drawn before you turn it on changes the next time it's drawn."],
    onChange = function(on)
        E:SetPseudoLocale(on)
        local D = E.Dashboard
        if D and D.Refresh then pcall(D.Refresh, D) end
        if E.RedrawTracker then pcall(E.RedrawTracker) end
    end })
E:RegisterCallback("ENGINE_READY", function()
    if E:GetSetting("pseudoLocale") == true then E:SetPseudoLocale(true) end
end)

-- How many of the strings looked up so far had no translation: the lines
-- /ag translate pseudo prints. Pure.
function T.PseudoLines(on)
    if not on then
        return { L["Pseudo-language test mode is off. /ag translate pseudo on turns it on."] }
    end
    return { L["Pseudo-language test mode is on: text is longer and in [brackets], and text with no translation is marked [!! like this !!]."],
        L["Open the dashboard, the tracker and your windows and look for text that is cut off or runs over. /ag translate pseudo off turns it off."] }
end

E:RegisterSlash("translate", function(rest)
    rest = (rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local pseudo = rest:match("^pseudo%s*(%a*)$")
    if pseudo then
        if pseudo == "on" or pseudo == "off" then E:SetSetting("pseudoLocale", pseudo == "on")
        elseif pseudo == "" then E:SetSetting("pseudoLocale", not E:GetSetting("pseudoLocale")) end
        for _, line in ipairs(T.PseudoLines(E:GetSetting("pseudoLocale") == true)) do E:Print(line) end
        return
    end
    if rest == "link" and E.OpenCopyText then
        E.OpenCopyText(L["Help translate AetherGuide"], T.URL)
        return
    end
    local code, c = T:Current()
    for _, line in ipairs(T.Lines(code, E.LOCALE_NAMES and E.LOCALE_NAMES[code], c)) do E:Print(line) end
end, L["your language: how much is reviewed and how to help translate (pseudo: a test mode for layouts)"])
