-- AetherGuide/Locales.lua
-- Translations for the words AetherGuide shows. English is the base: every
-- string in the add-on is written in English and looked up as L["English"].
-- A language file (Locales/<code>.lua) gives the translation for each English
-- string; anything it leaves out stays in English.
--
-- Step notes in routes are translated separately (see GetStepNote below and
-- docs/2.0-LOCALIZATION.md).
local ADDON_NAME, NS = ...

AetherGuide = AetherGuide or {}
local Engine = AetherGuide
-- When the add-on's first file ran (Performance.lua's /ag perf live, 9045).
Engine.loadStartedMs = Engine.loadStartedMs or (debugprofilestop and debugprofilestop()) or nil

-- The game's language code (enUS, deDE, frFR, esES, esMX, ptBR, ruRU, koKR,
-- zhCN, zhTW). enGB clients report enUS.
local function ClientLocale()
    local code = GetLocale and GetLocale() or "enUS"
    if code == "enGB" then code = "enUS" end
    return code
end
Engine.LOCALE = Engine.LOCALE or ClientLocale()
-- The game's own code as it reports it (keeps enGB apart from enUS, for
-- date order).
Engine.CLIENT_LOCALE = Engine.CLIENT_LOCALE or (GetLocale and GetLocale()) or "enUS"

-- The language AetherGuide's text is in: every feature that picks words,
-- fonts or formats by language asks this, so one place decides (and the
-- tests, or a future in-game choice, can change Engine.LOCALE for all).
function Engine:TextLocale()
    return self.LOCALE or ClientLocale()
end

-- L["English text"] gives the text in the player's language, or the English
-- text when there's no translation.
local L = Engine.L or setmetatable({}, { __index = function(_, key) return key end })
Engine.L = L

-- The languages AetherGuide ships, with their own names (for /ag language).
Engine.LOCALE_NAMES = {
    enUS = "English", deDE = "Deutsch", frFR = "Français", esES = "Español (España)",
    esMX = "Español (México)", ptBR = "Português (Brasil)", ruRU = "Русский",
    koKR = "한국어", zhCN = "简体中文", zhTW = "繁體中文",
}

-- Every language table that has been registered. Only the player's own
-- language is copied into L; the others are kept only when keepAllLocales is
-- set (the tests check every language has every string).
Engine.locales = Engine.locales or {}

-- English strings that languages may still leave out: they show in English
-- until a translation is added (Locales/enUS.lua, the "waiting for
-- translation" list). The tests let languages skip these, and only these.
Engine.pendingTranslations = Engine.pendingTranslations or {}
Engine.noteTemplateText = Engine.noteTemplateText or {}

-- Format signatures (9.0 9053): a translation is used only when it carries
-- the English text's format specifiers in the same order (%s %d %.1f %%),
-- the same {template} names and no stray % (string.format would raise an
-- error in game). Otherwise the English text is shown, and the key is
-- noted in Engine.localeFormatRejects[code] (this session only, at most
-- LOCALE_REJECT_KEEP keys a language) for /ag translate and the tests.
-- tools/check_locale_formats.py checks the same before a release.
Engine.LOCALE_REJECT_KEEP = 50
Engine.localeFormatRejects = Engine.localeFormatRejects or {}

local SPEC_FLAGS = "^%%[-+#0]*%d*"
local function Specs(text)
    local out, stray, i = {}, false, 1
    while true do
        local at = text:find("%", i, true)
        if not at then break end
        if text:sub(at + 1, at + 1) == "%" then
            out[#out + 1] = "%%"; i = at + 2
        else
            local _, e = text:find(SPEC_FLAGS, at)
            local rest = text:sub(e + 1)
            local prec = rest:match("^%.%d+") or ""
            local conv = rest:sub(#prec + 1, #prec + 1)
            if conv ~= "" and ("cdiouxXeEfgGqs"):find(conv, 1, true) then
                out[#out + 1] = text:sub(at, e) .. prec .. conv
                i = e + #prec + 2
            else
                stray = true; i = at + 1
            end
        end
    end
    return out, stray
end

local function Templates(text)
    local out = {}
    for name in text:gmatch("{(%w+)}") do out[#out + 1] = name end
    table.sort(out)
    return table.concat(out, ",")
end

-- The signature of a text: its specifiers in order, its {names}, and
-- whether it has a stray %. Pure.
function Engine.FormatSignature(text)
    if type(text) ~= "string" then return "" end
    local specs, stray = Specs(text)
    return table.concat(specs, " ") .. "|" .. Templates(text), stray
end

-- Can this translation stand in for the English text? Pure.
function Engine.FormatMatches(english, text)
    if type(english) ~= "string" or type(text) ~= "string" then return false end
    -- Most strings have neither: nothing to compare.
    if not (english:find("[%%{]") or text:find("[%%{]")) then return true end
    local a, strayA = Engine.FormatSignature(english)
    local b, strayB = Engine.FormatSignature(text)
    if a ~= b then return false end
    if strayB and not strayA then return false end
    return true
end

local function Usable(code, key, text)
    if type(text) ~= "string" or text == "" then return false end
    if type(key) ~= "string" or Engine.FormatMatches(key, text) then return true end
    local r = Engine.localeFormatRejects[code]
    if not r then r = { count = 0, keys = {} }; Engine.localeFormatRejects[code] = r end
    r.count = r.count + 1
    if #r.keys < Engine.LOCALE_REJECT_KEEP then r.keys[#r.keys + 1] = key end
    return false
end
Engine.LocaleTextUsable = Usable

-- RegisterLocale(code, strings[, pending]). A language can register more than
-- one table; they're merged. pending = true (English only) marks the strings
-- as waiting for translation.
function Engine:RegisterLocale(code, strings, pending)
    assert(type(code) == "string" and type(strings) == "table", "RegisterLocale expects (code, table)")
    if code == "enUS" or self.keepAllLocales then
        local t = self.locales[code] or {}
        for key, text in pairs(strings) do t[key] = text end
        self.locales[code] = t
    end
    if code == "enUS" and pending then
        for key in pairs(strings) do self.pendingTranslations[key] = true end
    end
    -- Note templates are kept in every language, so step notes can be shown
    -- in another language than the game's (NoteLanguage.lua).
    if self.NOTE_TEMPLATES and code ~= "enUS" then
        local keep = self.noteTemplateText[code] or {}
        for _, english in pairs(self.NOTE_TEMPLATES) do
            if type(strings[english]) == "string" and strings[english] ~= "" and Engine.FormatMatches(english, strings[english]) then
                keep[english] = strings[english]
            end
        end
        self.noteTemplateText[code] = keep
    end
    if code ~= self.LOCALE or code == "enUS" then return end
    for key, text in pairs(strings) do
        if Usable(code, key, text) then rawset(L, key, text) end
    end
end

-- Switch the language now (for testing translations; normally it follows
-- the game client). Only languages that were kept can be switched to.
function Engine:SetLocale(code)
    for k in pairs(L) do rawset(L, k, nil) end
    self.LOCALE = code
    local strings = self.locales[code]
    if strings and code ~= "enUS" then
        self.localeFormatRejects[code] = nil
        for key, text in pairs(strings) do
            if Usable(code, key, text) then rawset(L, key, text) end
        end
    end
end

-- Text that comes with a content pack (class tips, talent reasons) is
-- translated by the pack itself: RegisterPackText{ deDE = { [english] = text }, ... }.
-- Only the player's language is kept, unless keepAllLocales is set.
Engine.packText = Engine.packText or {}

function Engine:RegisterPackText(byLocale)
    if type(byLocale) ~= "table" then return end
    for code, strings in pairs(byLocale) do
        if type(strings) == "table" and (code == self.LOCALE or self.keepAllLocales) then
            local t = self.packText[code] or {}
            for key, text in pairs(strings) do
                if Usable(code, key, text) then t[key] = text end
            end
            self.packText[code] = t
        end
    end
end

-- PackText("English") gives the pack's translation, then the add-on's own,
-- then the English text.
function Engine:PackText(english)
    if type(english) ~= "string" then return english end
    local own = self.packText[self.LOCALE]
    return (own and own[english]) or L[english]
end

---------------------------------------------------------------------------
-- Step notes in the player's language.
--
-- A route can translate its notes three ways (the first that gives text wins):
--  1. guide["notes_" .. locale] = { [stepIndex] = "...", [noteKey] = "..." }
--     A table per language, keyed by the step's noteKey or its index.
--  2. step["note_" .. locale] = "..."  A translation written on the step.
--  3. step.noteTpl = "accept_from" (or a list of them) with step.noteArgs:
--     a note template the engine knows in every language. Names come from
--     the game (quest, zone, item: already in the player's language) or
--     from noteArgs (with noteArgs[name .. "_" .. locale] for a translation).
-- Otherwise the English step.note is shown.
---------------------------------------------------------------------------
Engine.NOTE_TEMPLATES = {
    accept          = "Accept {quest}.",
    accept_from     = "Accept {quest} from {npc}.",
    turnin          = "Turn in {quest}.",
    turnin_to       = "Turn in {quest} to {npc}.",
    complete        = "Finish {quest}.",
    kill            = "Kill {target} for {quest}.",
    collect         = "Collect {count} {item} for {quest}.",
    loot            = "Loot {item} from {target}.",
    use_item        = "Use {item}.",
    talk_to         = "Talk to {npc}.",
    go_to           = "Go to {zone}.",
    go_to_place     = "Go to {place}.",
    fly_to          = "Fly to {place}.",
    flight_path     = "Get the flight path at {place}.",
    train           = "Visit your class trainer.",
    hearth          = "Use your Hearthstone.",
    set_hearth      = "Set your Hearthstone at {place}.",
    grind           = "Kill monsters until you reach level {level}.",
    buy             = "Buy {count} {item}.",
    group           = "Group quest: bring friends.",
    elite           = "Watch out: elite enemies here.",
}

local function QuestName(step)
    return Engine:QuestTitle(step.questId)
end

local function ItemName(step)
    local id = tonumber(step.itemId or step.item)
    if id and C_Item and C_Item.GetItemNameByID then
        local ok, name = pcall(C_Item.GetItemNameByID, id)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
end

local function ZoneName(step)
    local id = tonumber(step.zoneMapId)
    if id and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, id)
        if ok and type(info) == "table" and info.name then return info.name end
    end
end

-- The value for {name} in a template, or nil when it isn't known.
local function TemplateValue(name, step, locale)
    local args = type(step.noteArgs) == "table" and step.noteArgs or {}
    local own = args[name .. "_" .. locale]
    if type(own) == "string" or type(own) == "number" then return tostring(own) end
    if name == "quest" then return QuestName(step) or args.quest end
    if name == "item" then return ItemName(step) or args.item end
    if name == "zone" then return ZoneName(step) or args.zone end
    if name == "count" then return args.count or step.count end
    if name == "level" then return args.level or step.level end
    local v = args[name]
    if type(v) == "string" or type(v) == "number" then return tostring(v) end
end

-- Fill in one template. Returns nil when a name can't be filled in, so the
-- caller can fall back to the route's own note.
function Engine:RenderNoteTemplate(id, step, locale)
    local english = self.NOTE_TEMPLATES[id]
    if not english then return nil end
    locale = locale or self.LOCALE
    local own = self.noteTemplateText[locale]
    local text = (locale == "enUS" and english) or (own and own[english]) or L[english]
    local missing = false
    text = text:gsub("{(%w+)}", function(name)
        local v = TemplateValue(name, step, locale)
        if v == nil then missing = true; return "" end
        return tostring(v)
    end)
    if missing then return nil end
    return text
end

function Engine:GetStepNote(step, guide, idx)
    if type(step) ~= "table" then return nil end
    local locale = self.LOCALE
    if locale ~= "enUS" then
        local book = type(guide) == "table" and guide["notes_" .. locale]
        if type(book) == "table" then
            local text = (step.noteKey and book[step.noteKey]) or (idx and book[idx])
            if type(text) == "string" and text ~= "" then return text end
        end
        local own = step["note_" .. locale]
        if type(own) == "string" and own ~= "" then return own end
    end
    local tpl = step.noteTpl
    if tpl and (locale ~= "enUS" or not step.note) then
        local list = type(tpl) == "table" and tpl or { tpl }
        local parts = {}
        for _, id in ipairs(list) do
            local text = self:RenderNoteTemplate(id, step, locale)
            if not text then parts = nil; break end
            parts[#parts + 1] = text
        end
        if parts and #parts > 0 then return table.concat(parts, " ") end
    end
    return step.note
end
