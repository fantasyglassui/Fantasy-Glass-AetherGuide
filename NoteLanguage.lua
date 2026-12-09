-- AetherGuide/NoteLanguage.lua
-- Step text language (4.0): /ag notelang <language> shows step notes in
-- another language than your game, for example English on a German client
-- (to match a guide or video), or German on an English one. A route's own
-- translations are used when it has them (Locales.lua, GetStepNote); notes
-- built from templates come out in that language; anything a route hasn't
-- translated stays as the route wrote it. /ag notelang game goes back.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local NL = {}
Engine.NoteLanguage = NL

function NL:Get()
    local code = AetherGuideDB and AetherGuideDB.noteLocale
    if code and Engine.LOCALE_NAMES[code] then return code end
end

function NL:Set(code)
    if not AetherGuideDB then return false end
    if code and not Engine.LOCALE_NAMES[code] then return false end
    AetherGuideDB.noteLocale = code
    local step, idx, guide = Engine:GetActiveStep()
    if step then Engine:FireEvent("STEP_CHANGED", guide, step, idx) end -- redraw the note
    return true
end

-- Step notes in the chosen language: the note functions read Engine.LOCALE.
local getNote = Engine.GetStepNote
function Engine:GetStepNote(step, guide, idx)
    local code = NL:Get()
    if not code or code == self.LOCALE or not getNote then return getNote and getNote(self, step, guide, idx) end
    local game = self.LOCALE
    self.LOCALE = code
    local ok, text = pcall(getNote, self, step, guide, idx)
    self.LOCALE = game
    if ok then return text end
    return getNote(self, step, guide, idx)
end

-- "deutsch", "German", "de" or "deDE" -> "deDE".
local ALIASES = { english = "enUS", en = "enUS", german = "deDE", de = "deDE", french = "frFR", fr = "frFR",
    spanish = "esES", es = "esES", mexican = "esMX", portuguese = "ptBR", pt = "ptBR", russian = "ruRU", ru = "ruRU",
    korean = "koKR", ko = "koKR", chinese = "zhCN", zh = "zhCN", taiwanese = "zhTW" }
function NL.Code(word)
    word = tostring(word or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if word == "" then return nil end
    for code, name in pairs(Engine.LOCALE_NAMES) do
        if code:lower() == word:lower() or name:lower() == word:lower() then return code end
    end
    return ALIASES[word:lower()]
end

Engine:RegisterSlash("notelang", function(rest)
    local word = tostring(rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if word == "game" or word == "off" then
        NL:Set(nil)
        return G.Say(L["step notes follow your game's language again."])
    end
    local code = NL.Code(word)
    if not code then
        local names = {}
        for c in pairs(Engine.LOCALE_NAMES) do names[#names + 1] = c end
        table.sort(names)
        return G.Say(L["step notes in another language: /ag notelang <language> (%s), or /ag notelang game."]:format(table.concat(names, ", ")))
    end
    NL:Set(code)
    G.Say(L["step notes now in %s where the route has them."]:format(Engine.LOCALE_NAMES[code]))
end, L["read step notes in another language than your game (/ag notelang english)"])
