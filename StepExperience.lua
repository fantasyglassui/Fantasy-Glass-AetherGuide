-- AetherGuide/StepExperience.lua
-- 8.0 phase 23 (Aether Guide Experience): how each step reads in the tracker.
--
--   Reading level (8221-8223), one setting that drives three things together:
--     beginner  complicated steps show their extra explanation by themselves,
--               and game words in the step (elite, escort, hearthstone...)
--               are explained in plain words the first few times you meet them
--     standard  today's tracker: the extra explanation only when you ask
--     expert    the step's note is cut down to the instruction itself
--   Expanded step detail (8221): click the step's note in the tracker (or
--     /ag explain) to show more about a complicated step: the route's own
--     detail, escorts, quest items to use, quests with several parts, the
--     way in to a cave. Click again to hide it.
--   Glossary (8222): /ag explain <word>, and the Knowledge Center finds the
--     words too ("Game term").
--   Step help (8224): one "How to" line for what the step asks of you.
--   Objective preview (8225): the quest item's icon, what to kill, loot or
--     use, and where it is on the map.
--   Step confidence (8226): verified, estimated or unverified, from the
--     shared confidence (E:StepConfidence).
--   Mistake warnings (8229): only from the route's own data and notes:
--     an item a later step needs again, a quest later quests need, an inn
--     or a flight path the route uses again later.
--   About you (8230): your flight paths, your hearthstone, your class, race
--     and professions where the step is about them.
--
-- Every setting is under Tracker and display, together, and every one is off
-- (or "standard") by default, so the tracker looks as it always has. The
-- extra lines are tracker note lines (E:RegisterNoteLine), so the tracker's
-- "Lines under the step" and minimal mode apply to them.
-- Saved: AetherGuideCharDB.glossarySeen = { [term] = times shown }, one
-- small number per glossary word (only while the reading level is beginner).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SX = {}
E.StepExperience = SX

SX.GLOSSARY_TIMES = 3   -- explain a word the first this many times it shows up
SX.GLOSSARY_PER_STEP = 2
SX.LOOK_AHEAD = 400     -- steps the mistake warnings look through
SX.LEVELS = { "beginner", "standard", "expert" }

local function Plain(v) return E.Plain(v) end
local function Redraw()
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    if E.RedrawTracker then E.RedrawTracker() end
end

---------------------------------------------------------------------------
-- Settings: all in one place (Tracker and display)
---------------------------------------------------------------------------
-- Picking beginner also turns on the help lines a new player wants.
SX.BEGINNER_TURNS_ON = { "stepContextHelp", "stepMistakes", "stepAboutYou", "stepPreviews" }

E:RegisterSetting({ key = "stepReadingLevel", section = "display", default = "standard",
    label = L["Step text: reading level"],
    tooltip = L["Beginner explains game words and shows more about complicated steps by itself. Standard is the usual step text. Expert keeps only the instruction. Click a step's note to see more about it at any level."],
    choices = { { value = "beginner", label = L["Beginner"] }, { value = "standard", label = L["Standard"] },
        { value = "expert", label = L["Expert"] } },
    onChange = function(v)
        if v == "beginner" then
            for _, key in ipairs(SX.BEGINNER_TURNS_ON) do
                if E:GetSetting(key) ~= true then E:SetSetting(key, true) end
            end
        end
        SX.expanded = nil
        Redraw()
    end })

E:RegisterSetting({ key = "stepContextHelp", section = "display", default = false,
    label = L["Step text: how-to help"],
    tooltip = L["A short line under the step on how to do it: use a quest item, talk to a flight master, make an inn your home and so on."],
    onChange = Redraw })

E:RegisterSetting({ key = "stepPreviews", section = "display", default = false,
    label = L["Step text: objective preview"],
    tooltip = L["A line with the quest item's icon, what to kill, loot or use, and where it is on the map."],
    onChange = Redraw })

E:RegisterSetting({ key = "stepConfidence", section = "display", default = false,
    label = L["Step text: how sure the step is"],
    tooltip = L["A small grey word under the step: verified, estimated or unverified, from how well the add-on's data agrees about it."],
    onChange = Redraw })

E:RegisterSetting({ key = "stepMistakes", section = "display", default = false,
    label = L["Step text: common mistakes"],
    tooltip = L["Warn before a mistake the route knows about: selling an item a later step needs, dropping a quest later quests need, skipping an inn or flight path the route uses again."],
    onChange = Redraw })

E:RegisterSetting({ key = "stepAboutYou", section = "display", default = false,
    label = L["Step text: about you"],
    tooltip = L["Add what the add-on knows about you to the step: flight paths you have, where your hearthstone goes, your class, race and professions."],
    onChange = Redraw })

E:RegisterSetting({ key = "trackerChapters", section = "display", default = false,
    label = L["Step text: chapters in the title"],
    tooltip = L["Split long guides into chapters (by zone, or the guide's own chapters) and show the chapter you're in after the guide's name."],
    onChange = Redraw })

function SX:Level()
    local v = E:GetSetting("stepReadingLevel")
    if v == "beginner" or v == "expert" then return v end
    return "standard"
end

---------------------------------------------------------------------------
-- Expert: the instruction itself (8223). Pure.
---------------------------------------------------------------------------
-- Sentences that say "watch out" are always kept.
SX.KEEP_WORDS = { "elite", "careful", "don't", "do not", "avoid", "danger", "only", "before", "keep", "group",
    "patrol", "wait", "first", "must", "need" }
local function Keeps(sentence)
    local low = sentence:lower()
    for _, w in ipairs(SX.KEEP_WORDS) do if low:find(w, 1, true) then return true end end
    return false
end

-- Split text into sentences, each with its full stop.
function SX.Sentences(text)
    local out = {}
    text = tostring(text or "")
    local pos = 1
    while pos <= #text do
        local s, e = text:find("[%.!%?]+%s+", pos)
        if not s then out[#out + 1] = text:sub(pos); break end
        out[#out + 1] = text:sub(pos, s)
        pos = e + 1
    end
    for i = #out, 1, -1 do
        out[i] = out[i]:gsub("^%s+", ""):gsub("%s+$", "")
        if out[i] == "" then table.remove(out, i) end
    end
    return out
end

-- The note cut down for an experienced player. title = the quest's name
-- (already in the tracker's title, so "Title: Kill X." becomes "Kill X.").
function SX.Condense(note, title)
    if type(note) ~= "string" or note == "" then return note end
    local text = note
    -- "Accept X from Y." / "Turn in X to Y." -> "Accept X." / "Turn in X."
    text = text:gsub("^(Accept .-) from [^%.]-%.", "%1.")
    text = text:gsub("^(Turn in .-) to [^%.]-%.", "%1.")
    -- "Quest: Kill Wolves." -> "Kill Wolves." (the title is shown above it)
    if type(title) == "string" and title ~= "" then
        local plainTitle = title:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
        text = text:gsub("^(%a+: )" .. plainTitle .. ": ", "%1")
        text = text:gsub("^" .. plainTitle .. ": ", "")
    end
    text = text:gsub(" where the arrow points", "")
    local parts = SX.Sentences(text)
    if #parts <= 1 then return parts[1] or text end
    local out = { parts[1] }
    for i = 2, #parts do
        if Keeps(parts[i]) then out[#out + 1] = parts[i] end
    end
    return table.concat(out, " ")
end

---------------------------------------------------------------------------
-- The step's note in the tracker: expert text, and the expanded detail
---------------------------------------------------------------------------
local function QuestOn(q)
    return q and C_QuestLog and C_QuestLog.IsOnQuest and Plain(C_QuestLog.IsOnQuest(q)) and true or false
end

local function Objectives(q)
    local out = {}
    if not (QuestOn(q) and C_QuestLog.GetQuestObjectives) then return out end
    local ok, list = pcall(C_QuestLog.GetQuestObjectives, q)
    for _, o in ipairs(ok and type(list) == "table" and list or {}) do
        local text = Plain(o.text)
        if type(text) == "string" and text ~= "" then out[#out + 1] = { text = text, done = Plain(o.finished) and true or false } end
    end
    return out
end
SX.Objectives = Objectives

local function Util(step)
    return E.GetStepUtilityInfo and E:GetStepUtilityInfo(step) or nil
end

local function IsEscort(step)
    local ES = E.Escorts
    return step.questId and ES and ES.IsEscort and ES:IsEscort(step.questId) or false
end

-- The route's own detail for a step, in your language when it has one.
local function AuthorDetail(step)
    local own = step["detail_" .. tostring(E.LOCALE or "enUS")]
    if type(own) == "string" and own ~= "" then return own end
    if type(step.detail) == "string" and step.detail ~= "" then return step.detail end
end

-- The extra explanation for a step: a list of lines (empty when there's
-- nothing more to say than the note).
function SX:DetailLines(step)
    local out = {}
    if type(step) ~= "table" or step.virtual then return out end
    local own = AuthorDetail(step)
    if own then out[#out + 1] = own end
    if IsEscort(step) and step.action ~= "TURNIN" then
        out[#out + 1] = L["This is an escort: stay close to the one you escort, let them lead, and fight what attacks them. If they die, the quest fails: drop it and take it again."]
    end
    local util = Util(step)
    if util and util.kind == "ITEM" then
        local name = util.itemId and E:ItemName(util.itemId) or L["the quest item"]
        out[#out + 1] = (L["Use %s: right-click it in your bags, or click the button beside the arrow. Some items have to be used on a target or at the marked spot."]):format(name)
    end
    if step.action == "COMPLETE" then
        local list = Objectives(step.questId)
        if #list > 1 then
            out[#out + 1] = (L["This quest has %d parts:"]):format(#list)
            for i, o in ipairs(list) do
                out[#out + 1] = ("  %d. %s%s"):format(i, o.text, o.done and (" (" .. L["done"] .. ")") or "")
            end
        end
    end
    if (tonumber(step.groupSize) or 0) > 1 then
        out[#out + 1] = (L["This is meant for %d players. Ask in chat or /ag lfg for a group."]):format(tonumber(step.groupSize))
    end
    if step.gameWaypoint then
        out[#out + 1] = L["The game places this one: open your map or quest log to see the marked area."]
    end
    local CE = E.CaveEntrance
    local way = CE and CE.Saved and select(2, pcall(CE.Saved, CE, step)) or nil
    if type(way) == "table" and tonumber(way.x) and tonumber(way.y) then
        out[#out + 1] = (L["The way in is at %.1f, %.1f."]):format(way.x * 100, way.y * 100)
    end
    return out
end

-- Is there more to show for this step? (Expanded detail, 8221.)
function SX:HasDetail(step) return #self:DetailLines(step) > 0 end

-- Expanded for the step you clicked (this session only).
SX.expanded = nil
function SX:IsExpanded(step)
    if type(step) ~= "table" then return false end
    if self.expanded == step then return true end
    if self.expanded == false then return false end
    -- Beginner: complicated steps open by themselves (until you close them).
    return self:Level() == "beginner"
end

function SX:Toggle(step)
    step = step or E:GetActiveStep()
    if type(step) ~= "table" then return false end
    if not self:IsExpanded(step) then self.expanded = step
    elseif self:Level() == "beginner" then self.expanded = false -- closed until the next step
    else self.expanded = nil end
    Redraw()
    return self:IsExpanded(step)
end

E:RegisterCallback("STEP_CHANGED", function() SX.expanded = nil end)

local function Title(step)
    local q = step and step.questId
    return q and E:QuestTitle(q) or nil
end

-- The note the tracker shows: expert text, then the expanded detail.
function E:TrackerStepNote(step, guide, idx)
    local note = (self.GetStepNote and self:GetStepNote(step, guide, idx)) or (type(step) == "table" and step.note) or ""
    if type(step) ~= "table" then return note end
    if SX:Level() == "expert" then
        if type(step.short) == "string" and step.short ~= "" then note = step.short
        elseif (self.LOCALE or "enUS") == "enUS" and not (self.NoteLanguage and self.NoteLanguage:Get()) then
            note = SX.Condense(note, Title(step)) or note
        end
    end
    if SX:IsExpanded(step) then
        local more = SX:DetailLines(step)
        if #more > 0 then
            local body = self:ColorText("muted", table.concat(more, "\n"))
            note = (note ~= "" and (note .. "\n") or "") .. body
        end
    end
    return note
end

---------------------------------------------------------------------------
-- Glossary (8222)
---------------------------------------------------------------------------
-- id, the words that name it (lower case), and the explanation.
SX.GLOSSARY = {
    { id = "elite", words = { "elite" }, text = "Elite: a much tougher enemy, with a gold dragon around its portrait. Often needs a group." },
    { id = "escort", words = { "escort" }, text = "Escort: walk with someone and keep them alive until they reach the end of their path." },
    { id = "hearthstone", words = { "hearthstone", "hearth" }, text = "Hearthstone: the stone in your bags that takes you to the inn you made your home." },
    { id = "home", words = { "your home", "bind" }, text = "Making an inn your home: talk to the innkeeper so your hearthstone takes you there." },
    { id = "flightpath", words = { "flight path", "flight master" }, text = "Flight path: a ride between towns. Talk to the flight master in each town once to learn it." },
    { id = "turnin", words = { "turn in", "hand in" }, text = "Turn in: give a finished quest back, usually to the one who gave it, for your reward." },
    { id = "rested", words = { "rested" }, text = "Rested: extra experience for kills, built up while you're logged out in an inn or a city." },
    { id = "dungeon", words = { "dungeon", "instance" }, text = "Dungeon: a place made for a group of five, with tougher enemies and better rewards." },
    { id = "group", words = { "group quest", "group" }, text = "Group: playing together with other players. A group quest is meant for more than one." },
    { id = "respawn", words = { "respawn" }, text = "Respawn: enemies and items come back a while after they've been killed or taken." },
    { id = "tag", words = { "tag" }, text = "Tagging: the first to hit an enemy gets the credit and the loot. Its name goes grey for everyone else." },
    { id = "pull", words = { "pull" }, text = "Pulling: drawing one enemy, or a few, to you so you don't fight too many at once." },
    { id = "aggro", words = { "aggro" }, text = "Aggro: an enemy noticing you and attacking." },
    { id = "patrol", words = { "patrol" }, text = "Patrol: an enemy that walks a set path. Watch where it goes before you fight." },
    { id = "loot", words = { "loot" }, text = "Looting: right-click a defeated enemy, or an object, to take what it has." },
    { id = "drop", words = { "drops", "drop from" }, text = "Drop: an item an enemy may leave when it dies. Not every kill gives one." },
    { id = "trainer", words = { "trainer", "train" }, text = "Trainer: teaches you new spells and skills for money as you level." },
    { id = "vendor", words = { "vendor" }, text = "Vendor: someone who sells things and buys what you don't need." },
    { id = "reputation", words = { "reputation" }, text = "Reputation: how a faction feels about you. Their quests raise it." },
    { id = "rare", words = { "rare" }, text = "Rare: a special enemy with a silver dragon around its portrait that only shows up now and then." },
    { id = "repair", words = { "repair" }, text = "Repairing: your gear wears down as you fight and die. A blacksmith or armour vendor fixes it for money." },
    { id = "corpse", words = { "corpse", "spirit healer" }, text = "Corpse run: after dying you're a ghost. Run back to your body to come back to life." },
    { id = "grey", words = { "grey quest", "gray quest" }, text = "Grey quest: too low for you to give much experience." },
    { id = "mob", words = { "mob", "mobs" }, text = "Mob: any enemy creature." },
    { id = "talent", words = { "talent" }, text = "Talents: points you get from level 10 to make your class stronger in the way you choose." },
    { id = "aoe", words = { "aoe" }, text = "AoE: an attack that hits everything in an area." },
    { id = "kite", words = { "kite", "kiting" }, text = "Kiting: keeping an enemy following you while you hit it from a distance." },
}
SX.TERM_BY_ID = {}
for _, t in ipairs(SX.GLOSSARY) do SX.TERM_BY_ID[t.id] = t end

-- Does lower-case text name the word (whole words only)? Pure.
local function Names(low, word)
    local pat = "%f[%w]" .. word:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1") .. "%f[%W]"
    return low:find(pat) ~= nil
end
SX.Names = Names

-- The glossary words a step brings up, in glossary order. Pure apart from
-- the escort list. Reads the note and the step's own fields.
function SX.TermsFor(step, note)
    local out, seen = {}, {}
    if type(step) ~= "table" then return out end
    local low = (" " .. tostring(note or step.note or "") .. " "):lower()
    local function add(id) if not seen[id] and SX.TERM_BY_ID[id] then seen[id] = true; out[#out + 1] = id end end
    if step.elite then add("elite") end
    if step.dungeon then add("dungeon") end
    if (tonumber(step.groupSize) or 0) > 1 then add("group") end
    if step.action == "FLY" then add("flightpath") end
    if step.action == "HEARTH" or step.hearth then add(step.hearth == "SET" and "home" or "hearthstone") end
    if step.action == "TURNIN" then add("turnin") end
    if step.action == "TRAIN" then add("trainer") end
    if IsEscort(step) then add("escort") end
    for _, t in ipairs(SX.GLOSSARY) do
        -- quiet words (8.2 combat words like "slow") are common in other meanings: only on request.
        for _, w in ipairs(t.quiet and {} or t.words) do
            if Names(low, w) then add(t.id); break end
        end
    end
    -- In glossary order, so the same step always explains the same words.
    local order = {}
    for i, t in ipairs(SX.GLOSSARY) do order[t.id] = i end
    table.sort(out, function(a, b) return order[a] < order[b] end)
    return out
end

local function Seen()
    if not AetherGuideCharDB then return {} end
    if type(AetherGuideCharDB.glossarySeen) ~= "table" then AetherGuideCharDB.glossarySeen = {} end
    return AetherGuideCharDB.glossarySeen
end

-- Pick the words to explain now: not yet shown GLOSSARY_TIMES times. Pure.
function SX.PickTerms(ids, seen, times, most)
    local out = {}
    for _, id in ipairs(ids) do
        if (tonumber(seen[id]) or 0) < times then out[#out + 1] = id end
        if #out >= most then break end
    end
    return out
end

-- Counted once per step you reach, not on each redraw.
SX.countedStep = nil
function SX:GlossaryLine(step, guide, idx)
    if self:Level() ~= "beginner" or type(step) ~= "table" or step.virtual then return nil end
    local note = E.GetStepNote and E:GetStepNote(step, guide, idx) or step.note
    local seen = Seen()
    local pick
    if self.countedStep == step and self.countedPick then
        pick = self.countedPick
    else
        pick = SX.PickTerms(SX.TermsFor(step, note), seen, SX.GLOSSARY_TIMES, SX.GLOSSARY_PER_STEP)
        for _, id in ipairs(pick) do
            if SX.TERM_BY_ID[id] then seen[id] = math.min(SX.GLOSSARY_TIMES, (tonumber(seen[id]) or 0) + 1) end
        end
        self.countedStep, self.countedPick = step, pick
    end
    if #pick == 0 then return nil end
    local parts = {}
    for _, id in ipairs(pick) do parts[#parts + 1] = L[SX.TERM_BY_ID[id].text] end
    return E:ColorText("muted", table.concat(parts, "\n"))
end
E:RegisterNoteLine("stepGlossary", function(step, guide, idx) return SX:GlossaryLine(step, guide, idx) end, 5)

-- Look a word up: the entry or nil.
function SX.Lookup(word)
    word = tostring(word or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if word == "" then return nil end
    if SX.TERM_BY_ID[word] then return SX.TERM_BY_ID[word] end
    for _, t in ipairs(SX.GLOSSARY) do
        for _, w in ipairs(t.words) do if w == word then return t end end
    end
    for _, t in ipairs(SX.GLOSSARY) do
        for _, w in ipairs(t.words) do if w:find(word, 1, true) == 1 then return t end end
    end
end

local function TermTitle(t) return (L[t.text]:match("^([^:]+):")) or t.id end

E:RegisterKnowledgeProvider("term", {
    search = function(query, limit)
        local out = {}
        for _, t in ipairs(SX.GLOSSARY) do
            local hay = (L[t.text] .. " " .. table.concat(t.words, " ")):lower()
            if hay:find(query, 1, true) then
                out[#out + 1] = { id = t.id, title = TermTitle(t), detail = L[t.text], command = "/ag explain " .. t.words[1] }
                if #out >= (limit or 20) then break end
            end
        end
        return out
    end,
    inspect = function(id)
        local t = SX.TERM_BY_ID[id]
        return t and { L[t.text] } or nil
    end,
})
if E.KnowledgeCenter and E.KnowledgeCenter.KIND_LABELS then E.KnowledgeCenter.KIND_LABELS.term = "Game term" end

---------------------------------------------------------------------------
-- Step help (8224): one "How to" line
---------------------------------------------------------------------------
SX.OBJECTIVE_HELP = {
    monster = "How to: kill %s near the marked spot.",
    item = "How to: loot %s from the enemies or objects near the marked spot.",
    object = "How to: find %s and right-click it.",
}

function SX:HelpText(step)
    if type(step) ~= "table" or step.virtual then return nil end
    local util = Util(step)
    if util and util.kind == "ITEM" then
        local name = util.itemId and E:ItemName(util.itemId) or L["the quest item"]
        return (L["How to: right-click %s in your bags to use it."]):format(name)
    end
    if IsEscort(step) and step.action ~= "TURNIN" then
        return L["How to: talk to the one you escort to start, then stay with them."]
    end
    local a = step.action
    if a == "COMPLETE" then
        local kind = step.objectiveType or (step.object and "object") or nil
        local what = step.objective or step.objectName
        if kind and type(what) == "string" and SX.OBJECTIVE_HELP[kind] then return (L[SX.OBJECTIVE_HELP[kind]]):format(what) end
        if step.gameWaypoint then return L["How to: open your map; the game marks where to go."] end
        return nil
    end
    if a == "ACCEPT" then return L["How to: talk to the one with a yellow ! above their head."] end
    if a == "TURNIN" then return L["How to: talk to the one with a yellow ? above their head."] end
    if a == "FLY" then return L["How to: talk to the flight master. Opening their map learns the flight path."] end
    if a == "HEARTH" or step.hearth then
        if step.hearth == "SET" then return L["How to: talk to the innkeeper and make this inn your home."] end
        return L["How to: use your hearthstone from your bags. It takes a few seconds and can't be used again for a while."]
    end
    if a == "TRAIN" then return L["How to: talk to the trainer and pick what to learn."] end
    if a == "BUY" then return L["How to: talk to the vendor and right-click what you want to buy."] end
    if a == "GRIND" then return L["How to: kill enemies near the marked spot until you reach the level."] end
end

E:RegisterNoteLine("stepContextHelp", function(step)
    if E:GetSetting("stepContextHelp") ~= true then return nil end
    local text = SX:HelpText(step)
    return text and E:ColorText("muted", text) or nil
end, 6)

---------------------------------------------------------------------------
-- Objective preview (8225): icons and the map
---------------------------------------------------------------------------
local function ItemIcon(id)
    id = tonumber(id)
    if not id then return nil end
    local f = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if not f then return nil end
    local ok, icon = pcall(f, id)
    icon = ok and Plain(icon) or nil
    return icon
end

local function Markup(icon)
    if not icon then return "" end
    if E.Icons and E.Icons:WordsOn() then return "" end
    return ("|T%s:14:14:0:-1|t "):format(tostring(icon))
end

local function MapName(id)
    if not (id and C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, id)
    return ok and type(info) == "table" and Plain(info.name) or nil
end
SX.MapName = MapName

SX.KIND_ICON = { monster = "kill", item = "loot", object = "use" }

-- The parts of the preview line: { text } each. Nil parts are left out.
function SX:PreviewParts(step)
    local out = {}
    if type(step) ~= "table" or step.virtual then return out end
    local item = tonumber(step.itemId) or tonumber(step.useItem) or tonumber(step.item)
    if item then out[#out + 1] = Markup(ItemIcon(item)) .. E:ItemName(item) end
    local what = step.objective or step.objectName
    if type(what) == "string" and what ~= "" then
        local kind = SX.KIND_ICON[step.objectiveType or (step.object and "object") or ""]
        local icon = kind and E.Icons and E.Icons:Markup(kind, 12, 0) or ""
        out[#out + 1] = icon .. what
    end
    if step.x and step.y and step.zoneMapId then
        local name = MapName(step.zoneMapId)
        if name then
            local arrow = E.Icons and E.Icons:Markup("arrow", 12, 0) or ""
            out[#out + 1] = ("%s%s %.0f, %.0f"):format(arrow, name, tonumber(step.x) or 0, tonumber(step.y) or 0)
        end
    end
    return out
end

E:RegisterNoteLine("stepPreviews", function(step)
    if E:GetSetting("stepPreviews") ~= true then return nil end
    local parts = SX:PreviewParts(step)
    if #parts == 0 then return nil end
    return table.concat(parts, "  ·  ")
end, 4)

---------------------------------------------------------------------------
-- Step confidence (8226)
---------------------------------------------------------------------------
function SX:ConfidenceText(step)
    if type(step) ~= "table" or step.virtual or not E.StepConfidence then return nil end
    local c = E:StepConfidence(step)
    return (L["Step data: %s"]):format(E:ConfidenceLabel(c)), E:ConfidenceLevel(c)
end

E:RegisterNoteLine("stepConfidence", function(step)
    if E:GetSetting("stepConfidence") ~= true then return nil end
    local text = SX:ConfidenceText(step)
    return text and E:ColorText("muted", text) or nil
end, 98)

---------------------------------------------------------------------------
-- Mistake warnings (8229): only what the route itself shows
---------------------------------------------------------------------------
local function Applies(guide, i, s)
    if E.IsStepApplicable and not E:IsStepApplicable(s) then return false end
    if E.IsStepSkipped and guide.id and E:IsStepSkipped(guide.id, i) then return false end
    return true
end

local function SameSpot(a, b)
    return a.zoneMapId and a.zoneMapId == b.zoneMapId and tonumber(a.x) and tonumber(b.x)
        and math.abs(a.x - b.x) <= 1.5 and math.abs(a.y - b.y) <= 1.5
end

-- { text, ... } of mistakes to warn about at step idx. applies(i, s) says
-- whether a later step counts (default: every step). Pure apart from it.
function SX.Mistakes(guide, idx, applies)
    local out = {}
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or not idx then return out end
    local step = guide.steps[idx]
    if type(step) ~= "table" then return out end
    applies = applies or function() return true end
    if type(step.mistake) == "string" and step.mistake ~= "" then out[#out + 1] = { kind = "route", text = step.mistake } end
    local last = math.min(#guide.steps, idx + SX.LOOK_AHEAD)
    local item = tonumber(step.itemId) or tonumber(step.item)
    local q = tonumber(step.questId)
    local needs, itemAt, innAt, flyAt = 0, nil, nil, nil
    for i = idx + 1, last do
        local s = guide.steps[i]
        if type(s) == "table" and applies(i, s) then
            if item and not itemAt and (tonumber(s.itemId) == item or tonumber(s.item) == item) then itemAt = i end
            if q and step.action == "ACCEPT" and type(s.pre) == "table" and s.action == "ACCEPT" then
                for _, p in ipairs(s.pre) do if tonumber(p) == q then needs = needs + 1; break end end
            end
            if step.hearth == "SET" and not innAt then
                if s.hearth == "SET" then innAt = false
                elseif s.action == "HEARTH" or s.hearth == "USE" then innAt = i end
            end
            if step.action == "FLY" and not flyAt and s.action == "FLY" and SameSpot(step, s) then flyAt = i end
        end
    end
    if itemAt then out[#out + 1] = { kind = "item", at = itemAt, item = item } end
    if needs >= 2 then out[#out + 1] = { kind = "chain", count = needs } end
    if innAt then out[#out + 1] = { kind = "inn", at = innAt } end
    if flyAt then out[#out + 1] = { kind = "fly", at = flyAt } end
    return out
end

function SX.MistakeText(m)
    if m.kind == "route" then return (L["Common mistake: %s"]):format(m.text) end
    if m.kind == "item" then return (L["Keep %s: step %d needs it again. Don't sell or bank it."]):format(E:ItemName(m.item), m.at) end
    if m.kind == "chain" then return (L["Don't drop this quest later: %d quests on this route need it first."]):format(m.count) end
    if m.kind == "inn" then return (L["Don't skip this: the route uses your hearthstone to come back here at step %d."]):format(m.at) end
    if m.kind == "fly" then return (L["Don't skip this: the route uses this flight path again at step %d."]):format(m.at) end
end

local mistakeCache = setmetatable({}, { __mode = "k" })
function SX:MistakeLines(step, guide, idx)
    if type(step) ~= "table" or type(guide) ~= "table" or not idx or guide.steps[idx] ~= step then return {} end
    local key = idx .. ":" .. tostring(E.registryRevision or 0)
    local c = mistakeCache[guide]
    if c and c.key == key then return c.lines end
    local lines = {}
    for _, m in ipairs(SX.Mistakes(guide, idx, function(i, s) return Applies(guide, i, s) end)) do
        lines[#lines + 1] = SX.MistakeText(m)
    end
    mistakeCache[guide] = { key = key, lines = lines }
    return lines
end
E:RegisterCallback("SETTING_CHANGED", function() for k in pairs(mistakeCache) do mistakeCache[k] = nil end end)

E:RegisterNoteLine("stepMistakes", function(step, guide, idx)
    if E:GetSetting("stepMistakes") ~= true then return nil end
    local lines = SX:MistakeLines(step, guide, idx)
    if #lines == 0 then return nil end
    return E:ColorText("warning", table.concat(lines, "\n"))
end, 12)

---------------------------------------------------------------------------
-- About you (8230)
---------------------------------------------------------------------------
local flyCache = setmetatable({}, { __mode = "k" })
-- true (you have it), false (you don't) or nil (can't tell) for a FLY step.
function SX:KnowsFlightPath(step)
    local F, T = E.Flights, E.Travel
    if not (F and F.NodeAt and F.KnownIds and T and T.ToWorld and E.GetStepPoint) then return nil end
    local hit = flyCache[step]
    if hit ~= nil then
        if hit == "?" then return nil end
        if hit.known then return true end
    end
    local node = hit and hit.node
    if not node then
        local faction = Plain(UnitFactionGroup and UnitFactionGroup("player"))
        local okN, nodes = pcall(F.AllNodes, F, faction)
        local mapId, nx, ny = E:GetStepPoint(step)
        node = okN and type(nodes) == "table" and mapId and F.NodeAt(nodes, T.ToWorld(mapId, nx, ny)) or nil
        if not node then flyCache[step] = "?"; return nil end
    end
    local known = F.KnownIds()[node.nodeID] or node.undiscovered == false
    flyCache[step] = { node = node, known = known and true or false }
    return known and true or false
end

function SX:AboutYouLines(step)
    local out = {}
    if type(step) ~= "table" or step.virtual then return out end
    if step.action == "FLY" then
        local k = self:KnowsFlightPath(step)
        if k == true then out[#out + 1] = L["You already have this flight path."]
        elseif k == false then out[#out + 1] = L["You don't have this flight path yet."] end
    end
    if (step.action == "HEARTH" or step.hearth) and step.hearth ~= "SET" and GetBindLocation then
        local bind = Plain(GetBindLocation())
        if type(bind) == "string" and bind ~= "" then out[#out + 1] = (L["Your hearthstone goes to %s."]):format(bind) end
    end
    if step.class and UnitClass then
        local name = Plain((UnitClass("player")))
        if type(name) == "string" then out[#out + 1] = (L["This step is just for you as a %s."]):format(name) end
    elseif step.race and UnitRace then
        local name = Plain((UnitRace("player")))
        if type(name) == "string" then out[#out + 1] = (L["This step is just for you as a %s."]):format(name) end
    end
    if step.profession and E.Branches and E.Branches.GetProfessionSkill then
        local names = type(step.profession) == "table" and step.profession or { step.profession }
        for _, p in ipairs(names) do
            local rank = E.Branches:GetProfessionSkill(p)
            if rank then out[#out + 1] = (L["Your %s skill is %d."]):format(tostring(p), rank); break end
        end
    end
    return out
end

E:RegisterNoteLine("stepAboutYou", function(step)
    if E:GetSetting("stepAboutYou") ~= true then return nil end
    local lines = SX:AboutYouLines(step)
    if #lines == 0 then return nil end
    return E:ColorText("accent", table.concat(lines, "\n"))
end, 11)
E:OnGameEvent("TAXIMAP_OPENED", "StepExperience", function() for k in pairs(flyCache) do flyCache[k] = nil end end)

---------------------------------------------------------------------------
-- Clicking the step's note in the tracker shows or hides the detail
---------------------------------------------------------------------------
function SX:HookTracker()
    local parts = E.trackerParts
    local frame, note = parts and parts.frame, parts and parts.noteText
    if self.hooked or not (frame and note and frame.HookScript) then return false end
    self.hooked = true
    local dragged = false
    frame:HookScript("OnDragStart", function() dragged = true end)
    frame:HookScript("OnMouseUp", function(_, button)
        if dragged then dragged = false; return end
        if button and button ~= "LeftButton" then return end
        if not (note.IsShown and note:IsShown() and note.IsMouseOver and note:IsMouseOver()) then return end
        local step = E:GetActiveStep()
        if step and SX:HasDetail(step) then SX:Toggle(step) end
    end)
    return true
end
SX:HookTracker()
E:RegisterCallback("ENGINE_READY", function() SX:HookTracker() end)
-- The classic tracker is made the first time it is used (UI.lua, 10.0).
E:RegisterCallback("CLASSIC_TRACKER_BUILT", function() SX:HookTracker() end)

---------------------------------------------------------------------------
-- /ag explain
---------------------------------------------------------------------------
local LEVEL_WORDS = { beginner = true, standard = true, expert = true }

E:RegisterSlash("explain", function(rest)
    local word = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local low = word:lower()
    if LEVEL_WORDS[low] then
        E:SetSetting("stepReadingLevel", low)
        return E:Print((L["Step text set to %s."]):format(L[low:gsub("^%l", string.upper)]))
    end
    if low == "words" or low == "glossary" then
        E:Print(L["Game words AetherGuide can explain (/ag explain <word>):"])
        local names = {}
        for _, t in ipairs(SX.GLOSSARY) do names[#names + 1] = t.words[1] end
        return E:Print("  " .. table.concat(names, ", "))
    end
    if low ~= "" then
        local t = SX.Lookup(low)
        if t then return E:Print(L[t.text]) end
        return E:Print((L["No explanation for \"%s\" yet. /ag explain words lists them."]):format(word))
    end
    local step, idx, guide = E:GetActiveStep()
    if not step then return E:Print(L["No step to explain: pick a guide first."]) end
    E:Print(E.DescribeStep and E:DescribeStep(step) or tostring(step.action))
    local more = SX:DetailLines(step)
    local help = SX:HelpText(step)
    if help then more[#more + 1] = help end
    for _, m in ipairs(SX.Mistakes(guide, idx)) do more[#more + 1] = SX.MistakeText(m) end
    if #more == 0 then E:Print("  " .. L["Nothing more to say about this step."]) end
    for _, line in ipairs(more) do E:Print("  " .. line) end
    E:Print((L["Reading level: %s. /ag explain beginner, standard or expert changes it."]):format(L[SX:Level():gsub("^%l", string.upper)]))
end, L["more about the step you're on, game words explained, and how much the step text says (beginner, standard, expert)"])
