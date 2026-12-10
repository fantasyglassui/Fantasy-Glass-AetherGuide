-- Translations: every language has every English string, with the same
-- format codes, and step notes come out in the player's language.
-- Run from the repo root: lua5.1 tests/locales_test.lua
AetherGuide = { keepAllLocales = true }
local CODES = { "deDE", "frFR", "esES", "esMX", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }
local files = { "Locales.lua", "Locales/enUS.lua" }
for _, c in ipairs(CODES) do files[#files + 1] = "Locales/" .. c .. ".lua" end
for _, f in ipairs({ "Importer.lua", "Comms.lua", "Party.lua", "RouteEditor.lua" }) do files[#files + 1] = f end

local H = dofile("tests/harness.lua")(files)
local test, eq, Engine = H.test, H.eq, H.Engine
local L = Engine.L
print("AetherGuide translation tests")

local base = Engine.locales.enUS

local function ReadFile(path)
    local fh = assert(io.open(path, "r"))
    local s = fh:read("*a")
    fh:close()
    return s
end

-- Every L["..."] in a file, as the strings Lua would see.
local function LiteralKeys(src)
    local out = {}
    local i = 1
    while true do
        local s = src:find('L%["', i)
        if not s then break end
        local j = s + 3
        while true do
            local c = src:sub(j, j)
            if c == "\\" then j = j + 2
            elseif c == '"' or c == "" then break
            else j = j + 1 end
        end
        local lit = src:sub(s + 2, j)
        local ok, value = pcall(loadstring("return " .. lit))
        if ok and type(value) == "string" then out[#out + 1] = value end
        i = j + 1
    end
    return out
end

local function Specs(s)
    local out = {}
    for spec in s:gmatch("%%[%-%+#%d%.]*[%a%%]") do out[#out + 1] = spec end
    return table.concat(out, " ")
end
local function Count(s, pat)
    local n = 0
    for _ in s:gmatch(pat) do n = n + 1 end
    return n
end
local function Names(s)
    local out = {}
    for name in s:gmatch("{(%w+)}") do out[#out + 1] = name end
    table.sort(out)
    return table.concat(out, ",")
end

test("English base has strings", function()
    local n = 0
    for _ in pairs(base) do n = n + 1 end
    assert(n > 250, "only " .. n .. " strings")
end)

test("every language has every string, and nothing extra", function()
    for _, code in ipairs(CODES) do
        local t = Engine.locales[code]
        assert(t, code .. " not registered")
        for key in pairs(base) do
            -- Strings still waiting for translation may be left out (they show in English).
            if not Engine.pendingTranslations[key] then
                assert(type(t[key]) == "string" and t[key] ~= "", ("%s is missing %q"):format(code, key))
            end
        end
        for key in pairs(t) do
            assert(base[key], ("%s has %q, which isn't an English string"):format(code, key))
        end
    end
end)

test("translations keep format codes, colors and template names", function()
    for _, code in ipairs(CODES) do
        for key, text in pairs(Engine.locales[code]) do
            eq(Specs(text), Specs(key), code .. " format codes in " .. key)
            eq(Count(text, "|c%x%x%x%x%x%x%x%x"), Count(key, "|c%x%x%x%x%x%x%x%x"), code .. " colors in " .. key)
            eq(Count(text, "|r"), Count(key, "|r"), code .. " color ends in " .. key)
            eq(Names(text), Names(key), code .. " template names in " .. key)
            -- The format must still run.
            local args = {}
            for spec in key:gmatch("%%[%-%+#%d%.]*([%a%%])") do
                if spec == "d" or spec == "f" then args[#args + 1] = 1
                elseif spec == "s" then args[#args + 1] = "x" end
            end
            if #args > 0 then assert(pcall(string.format, text, unpack(args)), code .. " format fails: " .. text) end
        end
    end
end)

test("every L[...] string in the add-on is in the English base", function()
    -- Every Lua file the TOC loads (the language files themselves aside).
    local sources = {}
    for line in io.lines("AetherGuide.toc") do
        line = line:gsub("\r", "")
        if line:match("%.lua$") and not line:match("^Locales") then sources[#sources + 1] = line end
    end
    for _, f in ipairs(sources) do
        for _, key in ipairs(LiteralKeys(ReadFile(f))) do
            assert(base[key], ("%s uses L[%q], which isn't in Locales/enUS.lua"):format(f, key))
        end
    end
end)

test("settings, slash help, themes and note templates are in the English base", function()
    for _, def in ipairs(Engine.settingDefs) do
        assert(base[def.label], "setting label " .. def.label)
        if def.tooltip then assert(base[def.tooltip], "setting tooltip " .. def.tooltip) end
    end
    for word, cmd in pairs(Engine.slashCommands) do
        if cmd.help then assert(base[cmd.help], "slash help for " .. word) end
    end
    local ui = ReadFile("DashboardSettings.lua") -- the look's presets moved there in 5.0
    for name in ui:match("S%.PRESETS = (%b{})"):gmatch('name = "([^"]+)"') do
        assert(base[name], "theme name " .. name)
    end
    for name in ui:match("S%.PROFILES = (%b{})"):gmatch('name = "([^"]+)"') do
        assert(base[name], "layout name " .. name)
        assert(base[name:match("^%S+")], "short layout name " .. name)
    end
    for id, text in pairs(Engine.NOTE_TEMPLATES) do assert(base[text], "note template " .. id) end
end)

test("the TOC loads every language file", function()
    local toc = ReadFile("AetherGuide.toc")
    for _, code in ipairs(CODES) do
        assert(toc:find("Locales/" .. code .. ".lua", 1, true), code .. " not in the TOC")
    end
    assert(toc:find("Locales.lua\nLocales/enUS.lua", 1, true), "Locales.lua loads first")
end)

test("switching language changes L and falls back to English", function()
    Engine:SetLocale("deDE")
    eq(L["Close"], "Schließen", "German")
    eq(L["a string nobody translated"], "a string nobody translated", "fallback")
    Engine:SetLocale("koKR")
    eq(L["Close"], "닫기", "Korean")
    Engine:SetLocale("enUS")
    eq(L["Close"], "Close", "English")
end)

-- Step notes
local titles = { [100] = "Die Kobolde" }
C_QuestLog.GetTitleForQuestID = function(q) return titles[q] end
C_Map.GetMapInfo = function(id) return id == 1429 and { name = "Wald von Elwynn" } or nil end

test("English shows the route's own note", function()
    Engine:SetLocale("enUS")
    local step = { action = "ACCEPT", questId = 100, note = "Talk to Marshal McBride.", noteTpl = "accept" }
    eq(Engine:GetStepNote(step), "Talk to Marshal McBride.", "own note")
    eq(Engine:GetStepNote({ action = "ACCEPT", questId = 100, noteTpl = "accept" }), "Accept Die Kobolde.", "template when no note")
end)

test("a guide's notes_<locale> table wins, by noteKey then index", function()
    Engine:SetLocale("deDE")
    local guide = { notes_deDE = { [2] = "Zweiter Schritt", intro = "Willkommen" } }
    eq(Engine:GetStepNote({ note = "Second step" }, guide, 2), "Zweiter Schritt", "by index")
    eq(Engine:GetStepNote({ note = "Hello", noteKey = "intro" }, guide, 1), "Willkommen", "by key")
    eq(Engine:GetStepNote({ note = "Third" }, guide, 3), "Third", "untranslated stays English")
    Engine:SetLocale("enUS")
end)

test("note_<locale> on the step", function()
    Engine:SetLocale("frFR")
    eq(Engine:GetStepNote({ note = "Kill wolves.", note_frFR = "Tuez des loups." }), "Tuez des loups.", "french")
    Engine:SetLocale("enUS")
end)

test("note templates fill names from the game and noteArgs", function()
    Engine:SetLocale("deDE")
    local step = { action = "ACCEPT", questId = 100, zoneMapId = 1429, note = "Accept from Marshal McBride.",
        noteTpl = "accept_from", noteArgs = { npc = "Marshal McBride", npc_deDE = "Marschall McBride" } }
    eq(Engine:GetStepNote(step), "Nimm Die Kobolde bei Marschall McBride an.", "localized args")
    step.noteTpl = { "go_to", "accept" }
    eq(Engine:GetStepNote(step), "Geh nach Wald von Elwynn. Nimm Die Kobolde an.", "list of templates")
    eq(Engine:GetStepNote({ questId = 999, note = "Do the thing.", noteTpl = "turnin" }), "Do the thing.",
        "falls back to the note when the quest name isn't known")
    eq(Engine:GetStepNote({ note = "x", noteTpl = "no_such_template" }), "x", "unknown template")
    eq(Engine:RenderNoteTemplate("buy", { count = 5, noteArgs = { item = "Brot" } }), "Kaufe 5 Brot.", "count and item")
    Engine:SetLocale("enUS")
end)

H.done()
