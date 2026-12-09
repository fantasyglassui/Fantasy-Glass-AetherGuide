-- Step text language (NoteLanguage.lua).
-- Run from the repo root: lua5.1 tests/note_language_test.lua
AetherGuide = { keepAllLocales = true }
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Locales/deDE.lua", "Guidance.lua", "NoteLanguage.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("Step text language")

local step = { action = "ACCEPT", questId = 7, note = "Accept it.", note_deDE = "Nimm sie an.", noteTpl = "hearth" }
local tplOnly = { action = "HEARTH", noteTpl = "hearth" }

test("by default notes follow the game", function()
    eq(Engine:GetStepNote(step), "Accept it.", "English game")
end)

test("choosing German shows the route's German, and templates in German", function()
    Engine.slashCommands.notelang.fn("german")
    eq(Engine:GetStepNote(step), "Nimm sie an.", "route translation")
    local de = Engine.noteTemplateText.deDE and Engine.noteTemplateText.deDE[Engine.NOTE_TEMPLATES.hearth]
    assert(de, "German template kept")
    eq(Engine:GetStepNote(tplOnly), de, "template in German")
    eq(Engine.LOCALE, "enUS", "the game's language is unchanged")
end)

test("English on a German game, and back to the game's language", function()
    Engine.LOCALE = "deDE"
    Engine.slashCommands.notelang.fn("en")
    eq(Engine:GetStepNote(step), "Accept it.", "English note")
    Engine.slashCommands.notelang.fn("game")
    eq(Engine:GetStepNote(step), "Nimm sie an.", "German again")
    Engine.LOCALE = "enUS"
end)

test("language names and codes", function()
    eq(Engine.NoteLanguage.Code("Deutsch"), "deDE", "own name")
    eq(Engine.NoteLanguage.Code("frfr"), "frFR", "code")
    eq(Engine.NoteLanguage.Code("klingon"), nil, "unknown")
end)

H.done()
