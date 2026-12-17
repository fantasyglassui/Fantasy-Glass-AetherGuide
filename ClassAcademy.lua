-- AetherGuide/ClassAcademy.lua
-- 8.1 phase 18, Aether Class Academy: short lessons about your class, and
-- the class tools gathered under one command, /ag academy.
--
--   * Class training courses (8171): lessons of a few short pages, grouped
--     into courses (your class, talents, resources, survival, dungeon roles).
--     A lesson ends with one question; click an answer (or /ag academy
--     answer <n>). Click "Next page" or use /ag academy next and back.
--   * Class resource knowledge center (8177): /ag academy resources, mana,
--     rage, energy, combo points, pet focus, soul shards and ammunition,
--     with the one you use now marked (the game says which). The Knowledge
--     Center finds them too ("Class resource").
--   * Class survival courses (8178): /ag academy survival, the survival
--     lessons and your class's escapes from the Dungeons and classes pack's
--     Hardcore escapes guide, each with its level and whether you know it.
--   * Class role transition assistant (8179): /ag academy role <role>, what
--     a tank, healer or damage dealer does, which of your class guide's
--     builds plays it, the abilities on those builds' rotation cards and the
--     class tips for them.
--   * Personalized class curriculum (8180): /ag academy, the lessons that
--     fit you now: lessons about abilities you know first, then the ones for
--     your level and your role. Finished lessons drop off the list.
-- ClassTimeline.lua adds the ability timeline (8172) and class quest
-- preparation (8173); TalentPlanner.lua the talent simulator (8174), the
-- build checker (8175) and the spec change guide (8176).
--
-- Lesson text is general and written for WoW: Forever's rules; class
-- and ability facts (levels, which build plays which role, escapes) come
-- from the game or the Dungeons and classes pack, never from the lessons.
-- Packs and other add-ons can add lessons: E:RegisterClassLesson(def).
--
-- Saved: AetherGuideCharDB.classAcademy = { done = { [lesson id] = { at,
-- right } }, current, page }: the lessons you finished (newest KEEP_DONE)
-- and where you are in the open one. Nothing else is recorded.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CA = E.ClassAcademy or {}
E.ClassAcademy = CA

CA.KEEP_DONE = 200   -- finished lessons kept per character
CA.WRAP = 88         -- characters on one line of the lesson window
CA.SHOW = 6          -- lessons the curriculum names
CA.FRESH = 2.5       -- a curriculum score this high is worth a dashboard line
CA.lessons = CA.lessons or {}
CA.order = CA.order or {}
CA.parts, CA.partOrder = CA.parts or {}, CA.partOrder or {}

CA.TOPIC_ORDER = { "class", "talents", "resource", "survival", "role" }
CA.TOPICS = {
    class = "Your class", talents = "Talents", resource = "Class resources",
    survival = "Survival", role = "Dungeon roles",
}
CA.ROLES = { tank = true, healer = true, damage = true }
CA.ROLE_WORDS = { tank = "Tank", healer = "Healer", damage = "Damage dealer" }

local function P(v) return E.Plain(v) end
local function Lower(s) return tostring(s or ""):lower() end
local function Now() return (time and time()) or os.time() end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function ClassFile()
    if not UnitClass then return nil end
    local _, c = UnitClass("player")
    c = P(c)
    return type(c) == "string" and c:upper() or nil
end
CA.Level, CA.ClassFile = Level, ClassFile

---------------------------------------------------------------------------
-- Small shared helpers (ClassTimeline.lua and TalentPlanner.lua use them)
---------------------------------------------------------------------------
-- Split text into lines of at most width characters, at spaces. Pure.
function CA.Wrap(text, width)
    width = width or CA.WRAP
    local out, line = {}, ""
    for word in tostring(text or ""):gmatch("%S+") do
        if line == "" then line = word
        elseif #line + 1 + #word <= width then line = line .. " " .. word
        else out[#out + 1] = line; line = word end
    end
    if line ~= "" then out[#out + 1] = line end
    return out
end

function CA.Head(text)
    local CH = E.CharacterHub
    if CH and CH.Head then return CH.Head(text) end
    return text
end

-- Show lines (text or { text, onClick, tooltip }) in the list window, or chat.
function CA.Show(key, title, lines)
    local CH = E.CharacterHub
    if CH and CH.Show then return CH.Show(key, title, lines) end
    E:Print(title)
    for _, l in ipairs(lines or {}) do AetherGuide.Out("  " .. (type(l) == "table" and (l.text or "") or tostring(l))) end
end

-- A line that runs /ag academy <rest> when clicked.
function CA.Link(text, rest)
    return { text = text, onClick = function() CA:Run(rest) end }
end

-- The pack's class data for this class (Dungeons and classes: classCards), or nil.
function CA.ClassData(load)
    local CC = E.ClassCards
    local data = CC and CC.Data and CC:Data(load) or nil
    local class = ClassFile()
    return type(data) == "table" and class and data[class] or nil
end

-- Is an ability known? The pack's spell ID first, then the spellbook by name.
-- true, false, or nil when nothing can say.
function CA.Known(name, cd)
    cd = cd == nil and CA.ClassData(false) or cd
    local rec = cd and cd.spells and cd.spells[name]
    local CC = E.ClassCards
    if rec and CC and CC.Known then
        local k = CC.Known(rec[1])
        if k ~= nil then return k end
    end
    local AC = E.AbilityCenter
    if AC and AC.Known then
        local low = Lower(name)
        for _, a in ipairs(AC:Known()) do if Lower(a.name) == low then return true end end
        if #AC:Known() > 0 then return false end
    end
    return nil
end

-- "Charge (known)", "Execute (level 24)", "Mortal Strike (talent)".
function CA.SpellStatus(name, cd)
    cd = cd == nil and CA.ClassData(false) or cd
    local rec = cd and cd.spells and cd.spells[name]
    local CC = E.ClassCards
    local shown = rec and CC and CC.LocalName and CC.LocalName(name, rec) or name
    local known = CA.Known(name, cd)
    if known then return (L["%s (known)"]):format(shown) end
    if rec and rec[3] then return (L["%s (talent)"]):format(shown) end
    if rec then return (L["%s (level %d)"]):format(shown, rec[2]) end
    return nil
end

---------------------------------------------------------------------------
-- Lessons
---------------------------------------------------------------------------
-- def = { id, title, topic ("class", "talents", "resource", "survival",
--   "role"), class = "MAGE" or { "WARRIOR", "DRUID" } (nil: every class),
--   level = from which level it fits, spells = { English ability names the
--   lesson is about }, role = "tank"|"healer"|"damage", power = the game's
--   power type number (resources), pages = { text, ... } or build =
--   function() return pages, extra end (pages made at the time),
--   check = { q = question, a = { answers }, right = index } }.
function E:RegisterClassLesson(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or type(def.title) ~= "string" then return false end
    if type(def.pages) ~= "table" and type(def.build) ~= "function" then return false end
    if type(def.pages) == "table" and #def.pages == 0 then return false end
    local c = def.check
    if c ~= nil and not (type(c) == "table" and type(c.q) == "string" and type(c.a) == "table"
        and tonumber(c.right) and c.a[tonumber(c.right)]) then return false end
    if type(def.class) == "string" then def.classes = { [def.class:upper()] = true }
    elseif type(def.class) == "table" then
        def.classes = {}
        for _, x in ipairs(def.class) do def.classes[tostring(x):upper()] = true end
    end
    def.topic = CA.TOPICS[def.topic] and def.topic or "class"
    if not CA.lessons[def.id] then CA.order[#CA.order + 1] = def.id end
    CA.lessons[def.id] = def
    return true
end

function CA.ForClass(lesson, class)
    return lesson.classes == nil or (class ~= nil and lesson.classes[class] == true)
end

-- The lessons for a class (every class's general ones too), in order; one
-- topic if given. Class "*": every class's lessons (resources are for all to read).
function CA:Lessons(class, topic)
    local out = {}
    class = class or ClassFile()
    for _, id in ipairs(self.order) do
        local l = self.lessons[id]
        if l and (class == "*" or CA.ForClass(l, class)) and (not topic or l.topic == topic) then out[#out + 1] = l end
    end
    return out
end

function CA:Find(word, class)
    local w = Lower(word):gsub("^%s+", ""):gsub("%s+$", "")
    if w == "" then return nil end
    if self.lessons[w] then return self.lessons[w] end
    local list = self:Lessons(class)
    for _, l in ipairs(list) do if Lower(L[l.title]) == w or Lower(l.title) == w then return l end end
    for _, l in ipairs(list) do if Lower(L[l.title]):find(w, 1, true) then return l end end
end

-- A lesson's pages in your language (and any extra lines the builder gives).
function CA.Pages(lesson)
    if type(lesson.build) == "function" then
        local ok, pages = pcall(lesson.build)
        if ok and type(pages) == "table" and #pages > 0 then return pages end
        return { L["Nothing to show here yet for your character."] }
    end
    local out = {}
    for i, p in ipairs(lesson.pages) do out[i] = L[p] end
    return out
end

---------------------------------------------------------------------------
-- Progress
---------------------------------------------------------------------------
local function DB()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    local t = AetherGuideCharDB.classAcademy
    if type(t) ~= "table" then t = {}; AetherGuideCharDB.classAcademy = t end
    if type(t.done) ~= "table" then t.done = {} end
    return t
end
CA.DB = DB

function CA:IsDone(id)
    local db = DB()
    return db and db.done[id] ~= nil or false
end

-- Finished: kept with when, and whether the question was answered right.
-- The oldest go when there are more than KEEP_DONE. Pure on done.
function CA.Note(done, id, right, now, keep)
    done[id] = { at = now, right = right and true or nil }
    local n, oldest, oldAt = 0, nil, nil
    for k, v in pairs(done) do
        n = n + 1
        local at = type(v) == "table" and tonumber(v.at) or 0
        if not oldAt or at < oldAt then oldest, oldAt = k, at end
    end
    if n > (keep or CA.KEEP_DONE) and oldest then done[oldest] = nil end
end

function CA:MarkDone(id, right)
    local db = DB()
    if not db then return end
    CA.Note(db.done, id, right, Now(), self.KEEP_DONE)
    if db.current == id then db.current, db.page = nil, nil end
    if E.FireEvent then E:FireEvent("CLASS_LESSON_DONE", id) end
end

function CA:Forget()
    local db = DB()
    if db then db.done, db.current, db.page = {}, nil, nil end
end

-- How many of a list of lessons are done.
function CA:DoneCount(list)
    local n = 0
    for _, l in ipairs(list) do if self:IsDone(l.id) then n = n + 1 end end
    return n
end

---------------------------------------------------------------------------
-- 8180 Personalized curriculum
---------------------------------------------------------------------------
-- facts = { level, known(name) -> true/false/nil, learnAt(name) -> level or
-- nil, done(id) -> bool, roles = { tank = true, ... } }.
-- Returns { { lesson, why, score } }, best first. Pure.
function CA.Curriculum(lessons, f)
    local out = {}
    local level = tonumber(f.level) or 1
    for i, l in ipairs(lessons) do
        if not f.done(l.id) then
            local score, why
            for _, name in ipairs(l.spells or {}) do
                if f.known(name) then score, why = 3, (L["You know %s."]):format(name); break end
            end
            if not why then
                for _, name in ipairs(l.spells or {}) do
                    local at = f.learnAt(name)
                    if at and at <= level then score, why = 2.5, (L["You can learn %s now."]):format(name); break end
                end
            end
            local early = (tonumber(l.level) or 1) > level + 1
            if not why and not early then
                if l.role then
                    if f.roles and f.roles[l.role] then score, why = 2, L["Your build plays this role in dungeons."]
                    else score, why = 0.5, L["Good to know before your first dungeons."] end
                elseif l.topic == "class" or l.topic == "resource" then score, why = 2, L["Fits your level."]
                else score, why = 1.5, L["Fits your level."] end
            end
            if why then out[#out + 1] = { lesson = l, why = why, score = score, order = i } end
        end
    end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        local la, lb = tonumber(a.lesson.level) or 1, tonumber(b.lesson.level) or 1
        if la ~= lb then return la < lb end
        return a.order < b.order
    end)
    return out
end

-- The roles your class guide's builds give your spec, and your dungeon role.
function CA.MyRoles()
    local out = {}
    local TO = E.TalentOrder
    local spec = TO and TO.Spec and TO:Spec(true)
    for word in Lower(spec and spec.role):gmatch("%a+") do if CA.ROLES[word] then out[word] = true end end
    local own = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.dungeonRole
    if own and CA.ROLES[own] then out[own] = true end
    return out
end

function CA:Facts()
    local cd = CA.ClassData(false)
    return {
        level = Level(),
        known = function(name) return CA.Known(name, cd) end,
        learnAt = function(name)
            local rec = cd and cd.spells and cd.spells[name]
            return rec and not rec[3] and rec[2] or nil
        end,
        done = function(id) return self:IsDone(id) end,
        roles = CA.MyRoles(),
    }
end

function CA:Recommended()
    return CA.Curriculum(self:Lessons(), self:Facts())
end

local function TopicLabel(topic) return L[CA.TOPICS[topic] or topic] end
CA.TopicLabel = TopicLabel

function CA:HomeLines()
    local out = {}
    out[#out + 1] = CA.Head(L["Lessons for you now"])
    local rec = self:Recommended()
    if #rec == 0 then out[#out + 1] = "  " .. L["You've done every lesson that fits your level. More open up as you level."] end
    for i = 1, math.min(CA.SHOW, #rec) do
        local r = rec[i]
        local id = r.lesson.id
        out[#out + 1] = { text = ("  %s - %s"):format(L[r.lesson.title], r.why), onClick = function() CA:Open(id, 1) end,
            tooltip = L["Click to start the lesson."] }
    end
    out[#out + 1] = CA.Head(L["Courses"])
    local class = ClassFile()
    for _, topic in ipairs(CA.TOPIC_ORDER) do
        local list = self:Lessons(class, topic)
        if #list > 0 then
            out[#out + 1] = CA.Link(("  %s: %s"):format(TopicLabel(topic),
                (L["%d of %d done"]):format(self:DoneCount(list), #list)), "course " .. topic)
        end
    end
    out[#out + 1] = CA.Head(L["Class tools"])
    for _, word in ipairs(self.partOrder) do
        local p = self.parts[word]
        if p.label then out[#out + 1] = CA.Link("  " .. p.label .. ": " .. (p.help or ""), word) end
    end
    return out
end

---------------------------------------------------------------------------
-- 8171 Courses and the lesson window
---------------------------------------------------------------------------
function CA:CourseLines(topic)
    if not CA.TOPICS[topic] then
        local out = { L["Courses:"] }
        for _, t in ipairs(CA.TOPIC_ORDER) do out[#out + 1] = CA.Link("  " .. TopicLabel(t), "course " .. t) end
        return out
    end
    local out = { CA.Head(TopicLabel(topic)) }
    local list = self:Lessons(nil, topic)
    if #list == 0 then out[#out + 1] = "  " .. L["No lessons here for your class yet."] end
    local level = Level()
    for _, l in ipairs(list) do
        local mark = self:IsDone(l.id) and L["[done]"] or ((tonumber(l.level) or 1) > level and (L["[from level %d]"]):format(l.level) or "")
        local id = l.id
        out[#out + 1] = { text = ("  %s %s"):format(L[l.title], mark), onClick = function() CA:Open(id, 1) end }
    end
    return out
end

-- The lines of one page: the text, the abilities the lesson is about on its
-- last page, then Next/Back, or the question and its answers.
function CA:PageLines(lesson, page)
    local pages = CA.Pages(lesson)
    page = math.max(1, math.min(tonumber(page) or 1, #pages))
    local out = { CA.Head(L[lesson.title]) .. "  " .. (L["page %d of %d"]):format(page, #pages) }
    for _, line in ipairs(CA.Wrap(pages[page])) do out[#out + 1] = "  " .. line end
    local id = lesson.id
    if page == #pages then
        local about = {}
        local cd = CA.ClassData(false)
        for _, name in ipairs(lesson.spells or {}) do
            local s = CA.SpellStatus(name, cd)
            if s then about[#about + 1] = s end
        end
        if #about > 0 then
            for _, line in ipairs(CA.Wrap((L["Your abilities: %s"]):format(table.concat(about, ", ")))) do out[#out + 1] = "  " .. line end
        end
    end
    out[#out + 1] = " "
    if page < #pages then
        out[#out + 1] = { text = L["> Next page"], onClick = function() CA:Open(id, page + 1) end }
    elseif lesson.check then
        for _, line in ipairs(CA.Wrap(L[lesson.check.q])) do out[#out + 1] = line end
        for i, a in ipairs(lesson.check.a) do
            out[#out + 1] = { text = ("  %d) %s"):format(i, L[a]), onClick = function() CA:Answer(id, i) end,
                tooltip = L["Click your answer."] }
        end
    else
        out[#out + 1] = { text = L["> Finish the lesson"], onClick = function() CA:Answer(id, nil) end }
    end
    if page > 1 then out[#out + 1] = { text = L["< Back"], onClick = function() CA:Open(id, page - 1) end } end
    out[#out + 1] = CA.Link(L["All lessons (/ag academy)"], "")
    return out, page, #pages
end

function CA:Open(id, page)
    local lesson = self.lessons[id]
    if not lesson then return false end
    local lines, p = self:PageLines(lesson, page)
    local db = DB()
    if db then db.current, db.page = id, p end
    CA.Show("AcademyLesson", L["Class lesson"], lines)
    return true
end

-- Answer the question (nil: a lesson without one). Returns right or not, and the lines shown.
function CA:Answer(id, choice)
    local lesson = self.lessons[id]
    if not lesson then return nil end
    local out, right = {}, true
    local c = lesson.check
    if c then
        right = tonumber(choice) == tonumber(c.right)
        if right then out[#out + 1] = L["Right."]
        else out[#out + 1] = (L["Not quite: the answer is \"%s\"."]):format(L[c.a[tonumber(c.right)]]) end
    end
    self:MarkDone(id, c and right or nil)
    out[#out + 1] = (L["Lesson done: %s."]):format(L[lesson.title])
    local nextOne = self:Recommended()[1]
    if nextOne then
        local nid = nextOne.lesson.id
        out[#out + 1] = { text = (L["> Next lesson: %s"]):format(L[nextOne.lesson.title]), onClick = function() CA:Open(nid, 1) end }
    end
    out[#out + 1] = CA.Link(L["All lessons (/ag academy)"], "")
    CA.Show("AcademyLesson", L["Class lesson"], out)
    return right, out
end

-- /ag academy next, back, answer <n>: the open lesson.
function CA:Step(delta)
    local db = DB()
    local id = db and db.current
    if not (id and self.lessons[id]) then
        local r = self:Recommended()[1]
        if not r then return false end
        return self:Open(r.lesson.id, 1)
    end
    return self:Open(id, (tonumber(db.page) or 1) + delta)
end

---------------------------------------------------------------------------
-- 8177 Class resources
---------------------------------------------------------------------------
-- The game's power type number for your main bar now (0 mana, 1 rage, 2
-- focus, 3 energy), or nil.
function CA.PowerType()
    if not UnitPowerType then return nil end
    local ok, t = pcall(UnitPowerType, "player")
    return ok and tonumber(P(t)) or nil
end

function CA:ResourceLines(word)
    if word and word ~= "" then
        local l = self:Find(word, "*")
        if l and l.topic == "resource" then self:Open(l.id, 1); return nil end
    end
    local class, power = ClassFile(), CA.PowerType()
    local out = { L["What each class spends, and how it comes back. Click one to read it."] }
    for _, id in ipairs(self.order) do
        local l = self.lessons[id]
        if l.topic == "resource" then
            local mine = (power ~= nil and l.power == power) and L["[your bar now]"]
                or (CA.ForClass(l, class) and l.classes and L["[your class]"]) or ""
            local lid = l.id
            out[#out + 1] = { text = ("  %s %s %s"):format(L[l.title], mine, self:IsDone(lid) and L["[done]"] or ""),
                onClick = function() CA:Open(lid, 1) end }
        end
    end
    return out
end

E:RegisterKnowledgeProvider("classresource", {
    search = function(query, limit)
        local out = {}
        for _, id in ipairs(CA.order) do
            local l = CA.lessons[id]
            if l.topic == "resource" then
                local hay = Lower(L[l.title] .. " " .. table.concat(CA.Pages(l), " "))
                if hay:find(query, 1, true) then
                    out[#out + 1] = { id = l.id, title = L[l.title], detail = CA.Pages(l)[1], command = "/ag academy resources " .. l.id }
                    if #out >= (limit or 20) then break end
                end
            end
        end
        return out
    end,
    inspect = function(id)
        local l = CA.lessons[id]
        return l and CA.Pages(l) or nil
    end,
})

E:RegisterKnowledgeProvider("lesson", {
    search = function(query, limit)
        local out = {}
        for _, l in ipairs(CA:Lessons()) do
            if l.topic ~= "resource" and not l.build then
                local hay = Lower(L[l.title] .. " " .. table.concat(CA.Pages(l), " "))
                if hay:find(query, 1, true) then
                    out[#out + 1] = { id = l.id, title = L[l.title], detail = TopicLabel(l.topic), command = "/ag academy lesson " .. l.id }
                    if #out >= (limit or 20) then break end
                end
            end
        end
        return out
    end,
    inspect = function(id)
        local l = CA.lessons[id]
        return l and CA.Pages(l) or nil
    end,
})
if E.KnowledgeCenter and E.KnowledgeCenter.KIND_LABELS then
    E.KnowledgeCenter.KIND_LABELS.classresource = "Class resource"
    E.KnowledgeCenter.KIND_LABELS.lesson = "Class lesson"
end

---------------------------------------------------------------------------
-- 8178 Survival: the lessons and your escapes
---------------------------------------------------------------------------
-- Your escapes from the pack's guide: { { name, level, when, known } }.
function CA.Escapes(list, level, race, known)
    local out = {}
    for _, e in ipairs(type(list) == "table" and list or {}) do
        if type(e) == "table" and (not e.race or e.race == race) then
            local name = e.name
            if e.spellId and GetSpellInfo then
                local ok, n = pcall(GetSpellInfo, e.spellId)
                n = ok and P(n) or nil
                if type(n) == "string" and n ~= "" then name = n end
            end
            out[#out + 1] = { name = name or "?", level = tonumber(e.level), when = e.when, item = e.itemId ~= nil,
                known = known and known(e) }
        end
    end
    return out
end

local function Race()
    if not UnitRace then return nil end
    local _, r = UnitRace("player")
    return P(r)
end

local function EscapeKnown(e)
    local EH = E.EscapeHints
    if not (EH and EH.State) then return nil end
    local _, k = EH.State(e, Level(), Race())
    return k
end

function CA:MyEscapes(load)
    local EH = E.EscapeHints
    if not EH then return {} end
    if load and EH.Load and not (InCombatLockdown and InCombatLockdown()) then pcall(EH.Load, EH) end
    return CA.Escapes(EH:List(), Level(), Race(), EscapeKnown)
end

function CA.EscapeLine(e)
    local head = e.known and (L["%s (known)"]):format(e.name)
        or (e.level and e.level > 1 and (L["%s (level %d)"]):format(e.name, e.level)) or e.name
    return e.when and (head .. ": " .. E:PackText(e.when)) or head
end

function CA:SurvivalLines()
    local out = {}
    out[#out + 1] = CA.Head(L["Survival lessons"])
    for _, l in ipairs(self:Lessons(nil, "survival")) do
        local id = l.id
        out[#out + 1] = { text = ("  %s %s"):format(L[l.title], self:IsDone(id) and L["[done]"] or ""), onClick = function() CA:Open(id, 1) end }
    end
    out[#out + 1] = CA.Head(L["Your escapes"])
    local list = self:MyEscapes(true)
    if #list == 0 then
        out[#out + 1] = "  " .. L["Your class's escapes come with the Dungeons and classes pack (its Hardcore escapes guide)."]
    else
        for _, e in ipairs(list) do
            for i, line in ipairs(CA.Wrap(CA.EscapeLine(e))) do out[#out + 1] = (i == 1 and "  " or "    ") .. line end
        end
        out[#out + 1] = "  " .. L["From the Dungeons and classes pack's Hardcore escapes guide; known from your spellbook."]
    end
    local on = E.GetSetting and E:GetSetting("escapeHints")
    out[#out + 1] = "  " .. (on and L["Low-health escape hints are on."]
        or L["/ag escape on names your ready escapes when your health drops low in a fight."])
    return out
end

-- The escapes lesson: made from the pack's list for your class.
E:RegisterClassLesson({
    id = "survival_escapes", topic = "survival", level = 1, title = "Your escapes",
    build = function()
        local list = CA:MyEscapes(true)
        if #list == 0 then return nil end
        local pages, cur = {}, {}
        for _, e in ipairs(list) do
            cur[#cur + 1] = CA.EscapeLine(e)
            if #cur == 3 then pages[#pages + 1] = table.concat(cur, " "); cur = {} end
        end
        if #cur > 0 then pages[#pages + 1] = table.concat(cur, " ") end
        table.insert(pages, 1, L["When a fight goes wrong, the way out is something you've practised. These are your class's escapes, in the order your class guide gives them."])
        return pages
    end,
})

---------------------------------------------------------------------------
-- 8179 Role transition
---------------------------------------------------------------------------
-- The builds of a list that play a role. Pure.
function CA.BuildsFor(builds, role)
    local out = {}
    for _, b in ipairs(builds or {}) do
        for word in Lower(b.role):gmatch("%a+") do
            if word == role then out[#out + 1] = b; break end
        end
    end
    return out
end

-- Abilities on the rotation cards of builds (by spec id), at a level. Pure.
-- Returns names in card order, each once.
function CA.CardSpells(classData, specs, level)
    local out, seen = {}, {}
    local CC = E.ClassCards
    for _, spec in ipairs(specs) do
        local card = CC and CC.Pick and CC.Pick(classData, spec, math.max(20, tonumber(level) or 1))
        if card and card.spec == spec then
            for _, name in ipairs(card.spells or {}) do
                if not seen[name] then seen[name] = true; out[#out + 1] = name end
            end
        end
    end
    return out
end

function CA:RoleLines(role)
    role = Lower(role)
    if role == "dps" or role == "dd" then role = "damage" end
    if not CA.ROLES[role] then
        local DD = E.DungeonData
        role = DD and DD.Role and DD:Role() or "damage"
    end
    local out = { CA.Head((L["Playing as: %s"]):format(L[CA.ROLE_WORDS[role]])) }
    for _, l in ipairs(self:Lessons(nil, "role")) do
        if l.role == role then
            local id = l.id
            out[#out + 1] = { text = ("  %s %s"):format(L[l.title], self:IsDone(id) and L["[done]"] or ""), onClick = function() CA:Open(id, 1) end }
        end
    end
    local TO = E.TalentOrder
    local builds, g = nil, nil
    if TO and TO.Builds then builds, g = TO:Builds() end
    if not builds then
        out[#out + 1] = "  " .. L["Which of your class's builds plays it comes with the Dungeons and classes pack."]
    else
        local fit = CA.BuildsFor(builds, role)
        local spec = TO:Spec(true)
        if #fit == 0 then
            out[#out + 1] = "  " .. L["None of your class guide's builds is made for this role."]
        else
            local names, specs, yours = {}, {}, false
            for _, b in ipairs(fit) do
                names[#names + 1] = b.name or b.id
                specs[#specs + 1] = b.id
                if spec and spec.id == b.id then yours = true end
            end
            out[#out + 1] = "  " .. (L["Your class guide's builds for it: %s."]):format(table.concat(names, ", "))
            out[#out + 1] = "  " .. (yours and L["Your spec is one of them."]
                or (L["Your spec isn't: /ag academy switch %s shows what changing takes."]):format(fit[1].id))
            local cd = CA.ClassData(true)
            local spells = cd and CA.CardSpells(cd, specs, Level()) or {}
            if #spells > 0 then
                local parts = {}
                for _, name in ipairs(spells) do parts[#parts + 1] = CA.SpellStatus(name, cd) or name end
                out[#out + 1] = CA.Head(L["Abilities on its rotation card"])
                for _, line in ipairs(CA.Wrap(table.concat(parts, ", "))) do out[#out + 1] = "  " .. line end
            end
            local Adv = E.ClassAdvice
            if Adv and Adv.Lines and g and g.advice then
                local tips = Adv.Lines(g.advice, fit[1].id, 3)
                if #tips > 0 then out[#out + 1] = CA.Head(L["Class tips for it"]) end
                for _, a in ipairs(tips) do
                    local text = Adv.Format and Adv.Format(a, true) or E:PackText(a.text)
                    for i, line in ipairs(CA.Wrap(text)) do out[#out + 1] = (i == 1 and "  " or "    ") .. line end
                end
            end
        end
    end
    out[#out + 1] = CA.Head(L["Next"])
    out[#out + 1] = "  " .. (L["/ag role %s makes it your dungeon role (boss cards follow it)."]):format(role)
    out[#out + 1] = "  " .. L["/ag role ready shows how ready you are for each role."]
    if role == "tank" then out[#out + 1] = "  " .. L["/ag tanktips gives the pull plan for your dungeon."] end
    return out
end

---------------------------------------------------------------------------
-- 9.0 (9209) Knowledge checks: short optional quizzes from the lessons'
-- own questions, each answer explained from the lesson's reviewed pages.
-- Nothing is saved and no lesson is marked done by a quiz.
---------------------------------------------------------------------------
CA.QUIZ_SIZE = 3

local function Words(text)
    local out = {}
    for w in Lower(text):gmatch("%a+") do if #w > 3 then out[w] = true end end
    return out
end

-- The explanation for a lesson's question: its own `why` when it has one,
-- else the page that shares the most words with the right answer and the
-- question. Returns text (English, to go through L) and the page number. Pure.
function CA.Explanation(lesson)
    local c = lesson and lesson.check
    if not c then return nil end
    if type(c.why) == "string" then return c.why, nil end
    if type(lesson.pages) ~= "table" then return nil end
    local want = Words(c.a[tonumber(c.right)] or "")
    for w in pairs(Words(c.q)) do want[w] = true end
    local best, bestN
    for i, page in ipairs(lesson.pages) do
        local n = 0
        for w in pairs(Words(page)) do if want[w] then n = n + 1 end end
        if not bestN or n > bestN then best, bestN = i, n end
    end
    if not best or bestN == 0 then return nil end
    return lesson.pages[best], best
end

-- Up to n lessons with a question, from static pages only: the ones you
-- finished first (a review), then the rest; `offset` turns the list so the
-- next quiz asks others. Pure on its inputs.
function CA.QuizPick(lessons, done, n, offset)
    local finished, rest = {}, {}
    for _, l in ipairs(lessons or {}) do
        if l.check and type(l.pages) == "table" then
            if done(l.id) then finished[#finished + 1] = l else rest[#rest + 1] = l end
        end
    end
    local all = {}
    for _, l in ipairs(finished) do all[#all + 1] = l end
    for _, l in ipairs(rest) do all[#all + 1] = l end
    local out = {}
    if #all == 0 then return out end
    offset = (tonumber(offset) or 0) % #all
    for i = 1, math.min(n or CA.QUIZ_SIZE, #all) do out[#out + 1] = all[(offset + i - 1) % #all + 1] end
    return out
end

CA.quiz = nil      -- { ids, at, right } for this session only
CA.quizTurn = 0

function CA:QuestionLines()
    local q = self.quiz
    local lesson = q and self.lessons[q.ids[q.at]]
    if not lesson then return { L["No quiz open: /ag academy quiz [course]."] } end
    local c = lesson.check
    local out = { CA.Head((L["Question %d of %d (%s)"]):format(q.at, #q.ids, L[lesson.title])), L[c.q] }
    for i, a in ipairs(c.a) do
        out[#out + 1] = { text = ("  %d. %s"):format(i, L[a]), onClick = function() CA:QuizAnswer(i) end }
    end
    out[#out + 1] = L["Click an answer, or /ag academy quiz <number>. /ag academy quiz stop ends it."]
    return out
end

function CA:StartQuiz(topic)
    local class = ClassFile()
    local list = self:Lessons(class, CA.TOPICS[topic] and topic or nil)
    local pick = CA.QuizPick(list, function(id) return self:IsDone(id) end, CA.QUIZ_SIZE, self.quizTurn)
    self.quizTurn = self.quizTurn + CA.QUIZ_SIZE
    if #pick == 0 then self.quiz = nil; return { L["No questions for that course yet."] } end
    local ids = {}
    for _, l in ipairs(pick) do ids[#ids + 1] = l.id end
    self.quiz = { ids = ids, at = 1, right = 0 }
    return self:QuestionLines()
end

-- Answer the open question: right or not, and the lines shown.
function CA:QuizAnswer(choice)
    local q = self.quiz
    local lesson = q and self.lessons[q.ids[q.at]]
    if not lesson then
        CA.Show("AcademyQuiz", L["Knowledge check"], { L["No quiz open: /ag academy quiz [course]."] })
        return nil
    end
    local c = lesson.check
    local right = tonumber(choice) == tonumber(c.right)
    if right then q.right = q.right + 1 end
    local out = { right and L["Right."] or (L["Not quite: the answer is \"%s\"."]):format(L[c.a[tonumber(c.right)]]) }
    local why = CA.Explanation(lesson)
    if why then out[#out + 1] = (L["Why: %s"]):format(L[why]) end
    q.at = q.at + 1
    if q.at > #q.ids then
        out[#out + 1] = (L["Done: %d of %d right. Another: /ag academy quiz."]):format(q.right, #q.ids)
        self.quiz = nil
    else
        for _, l in ipairs(self:QuestionLines()) do out[#out + 1] = l end
    end
    CA.Show("AcademyQuiz", L["Knowledge check"], out)
    return right, out
end

---------------------------------------------------------------------------
-- 9.0 (9210) Role words: one glossary of the words class, dungeon and
-- combat lessons use for roles, each with the word to use and the ones to
-- avoid, so every lesson (and every translation) says it the same way.
---------------------------------------------------------------------------
CA.ROLE_TERMS = {
    { id = "tank", term = "tank", text = "Tank: the player who holds the enemies' attention and takes their hits, so the rest of the group stays safe." },
    { id = "healer", term = "healer", text = "Healer: the player who keeps the group alive with heals, and watches everyone's health." },
    { id = "damage", term = "damage dealer", avoid = { "dps", "dd", "nuker" }, text = "Damage dealer: the player whose job is to bring enemies down, without pulling them off the tank." },
    { id = "threat", term = "threat", text = "Threat: how much an enemy wants to attack you. The tank keeps the most; everyone else stays under it." },
    { id = "taunt", term = "taunt", text = "Taunt: an ability that makes an enemy attack you for a while. Tanks use it to take an enemy back." },
    { id = "crowdcontrol", term = "crowd control", avoid = { "cc" }, text = "Crowd control: taking an enemy out of the fight for a while, so the group fights fewer at once." },
}
CA.ROLE_TERM_BY_ID = {}
for _, t in ipairs(CA.ROLE_TERMS) do CA.ROLE_TERM_BY_ID[t.id] = t end

-- The role word in your language.
function CA.Term(id)
    local t = CA.ROLE_TERM_BY_ID[id]
    return t and L[t.term] or id
end

-- The glossary in StepExperience gets these words too (quiet: explained when
-- asked, not on every step). Returns how many were added.
function CA.ExtendGlossary(SX)
    SX = SX or E.StepExperience
    if not (SX and type(SX.GLOSSARY) == "table") then return 0 end
    SX.TERM_BY_ID = SX.TERM_BY_ID or {}
    local n = 0
    for _, t in ipairs(CA.ROLE_TERMS) do
        if not SX.TERM_BY_ID[t.id] then
            local g = { id = t.id, words = { t.term }, text = t.text, quiet = true }
            SX.GLOSSARY[#SX.GLOSSARY + 1] = g
            SX.TERM_BY_ID[t.id] = g
            n = n + 1
        end
    end
    return n
end
CA.ExtendGlossary()

local function WholeWord(low, word)
    local pat = "%f[%w]" .. word:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1") .. "%f[%W]"
    return low:find(pat) ~= nil
end

-- Texts that use a word to avoid: { { source, word, term } }. texts = { {
-- source, text } }. Pure.
function CA.TermAudit(texts)
    local out = {}
    for _, x in ipairs(texts or {}) do
        local low = Lower(x.text)
        for _, t in ipairs(CA.ROLE_TERMS) do
            for _, w in ipairs(t.avoid or {}) do
                if WholeWord(low, w) then out[#out + 1] = { source = x.source, word = w, term = t.term } end
            end
        end
    end
    return out
end

-- The texts of the class, dungeon and combat lessons, to audit.
function CA:LessonTexts()
    local out = {}
    local function Add(source, text) if type(text) == "string" then out[#out + 1] = { source = source, text = text } end end
    for _, id in ipairs(self.order) do
        local l = self.lessons[id]
        Add(id, l.title)
        for _, p in ipairs(type(l.pages) == "table" and l.pages or {}) do Add(id, p) end
        if l.check then
            Add(id, l.check.q)
            for _, a in ipairs(l.check.a) do Add(id, a) end
        end
    end
    for role, w in pairs(CA.ROLE_WORDS) do Add("role:" .. role, w) end
    local SX = E.StepExperience
    for _, g in ipairs(SX and SX.GLOSSARY or {}) do Add("glossary:" .. tostring(g.id), g.text) end
    return out
end

-- Translations of the role words: per language, the words with no
-- translation and the strings that use a word in English but not its
-- translation. locales = { [code] = { [english] = text } }. Pure.
function CA.TranslationAudit(locales)
    local out = {}
    for code, strings in pairs(locales or {}) do
        if code ~= "enUS" and type(strings) == "table" then
            local r = { missing = {}, inconsistent = {} }
            for _, t in ipairs(CA.ROLE_TERMS) do
                local tr = strings[t.term]
                if type(tr) ~= "string" or tr == "" then
                    r.missing[#r.missing + 1] = t.id
                else
                    local trLow = Lower(tr)
                    for key, text in pairs(strings) do
                        if key ~= t.term and type(key) == "string" and type(text) == "string" and WholeWord(Lower(key), t.term)
                            and not Lower(text):find(trLow, 1, true) then
                            r.inconsistent[#r.inconsistent + 1] = { id = t.id, key = key }
                        end
                    end
                end
            end
            table.sort(r.missing)
            table.sort(r.inconsistent, function(a, b) if a.id ~= b.id then return a.id < b.id end return a.key < b.key end)
            out[code] = r
        end
    end
    return out
end

function CA:GlossaryLines(arg)
    local out = {}
    if Lower(arg):match("^check") then
        local audit = CA.TermAudit(self:LessonTexts())
        out[#out + 1] = CA.Head(L["Role words in the lessons"])
        if #audit == 0 then out[#out + 1] = L["Every lesson uses the same role words."] end
        for i, f in ipairs(audit) do
            if i > 10 then break end
            out[#out + 1] = ("  %s: \"%s\" -> \"%s\""):format(f.source, f.word, f.term)
        end
        local code = E.TextLocale and E:TextLocale() or "enUS"
        if code ~= "enUS" and E.locales and E.locales[code] then
            local r = CA.TranslationAudit({ [code] = E.locales[code] })[code]
            out[#out + 1] = CA.Head((L["Translations (%s)"]):format(code))
            out[#out + 1] = (L["%d role words untranslated, %d texts that word a role differently."]):format(#r.missing, #r.inconsistent)
            for i, x in ipairs(r.inconsistent) do
                if i > 8 then break end
                out[#out + 1] = ("  %s: %s"):format(CA.Term(x.id), x.key)
            end
        end
        return out
    end
    out[#out + 1] = L["The words lessons use for roles:"]
    for _, t in ipairs(CA.ROLE_TERMS) do
        out[#out + 1] = "  " .. L[t.text]
        if t.avoid then out[#out + 1] = "    " .. (L["(not \"%s\")"]):format(table.concat(t.avoid, "\", \"")) end
    end
    out[#out + 1] = L["For translators: /ag academy glossary check."]
    return out
end

---------------------------------------------------------------------------
-- /ag academy
---------------------------------------------------------------------------
-- A part of /ag academy: word, fn(arg), help, label for the tools list.
function CA:AddPart(word, fn, help, label)
    if type(word) ~= "string" or type(fn) ~= "function" then return false end
    if not self.parts[word] then self.partOrder[#self.partOrder + 1] = word end
    self.parts[word] = { fn = fn, help = help, label = label }
    return true
end

function CA:Run(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = Lower(word)
    if word == "" then return CA.Show("ClassAcademy", L["Class academy"], self:HomeLines()) end
    local part = self.parts[word]
    if not part then
        E:Print(L["Parts of /ag academy:"])
        for _, w in ipairs(self.partOrder) do AetherGuide.Out(("  %s: %s"):format(w, self.parts[w].help or "")) end
        return
    end
    local ok, err = pcall(part.fn, arg or "")
    if not ok and E.ReportError then E:ReportError("academy " .. word, err) end
end

CA:AddPart("lesson", function(arg)
    local l = CA:Find(arg) or CA:Find(arg, "*")
    if not l then
        local r = CA:Recommended()[1]
        if arg ~= "" or not r then return E:Print((L["No lesson called %s. /ag academy lists them."]):format(arg)) end
        l = r.lesson
    end
    CA:Open(l.id, 1)
end, L["open a lesson (/ag academy lesson [name])"])
CA:AddPart("next", function() CA:Step(1) end, L["the next page of your lesson"])
CA:AddPart("back", function() CA:Step(-1) end, L["the page before"])
CA:AddPart("answer", function(arg)
    local db = DB()
    if not (db and db.current) then return E:Print(L["Open a lesson first: /ag academy."]) end
    CA:Answer(db.current, tonumber(arg))
end, L["answer the lesson's question (/ag academy answer <number>)"])
CA:AddPart("course", function(arg)
    CA.Show("AcademyCourse", L["Class courses"], CA:CourseLines(Lower(arg)))
end, L["the lessons of one course (/ag academy course [class||talents||resource||survival||role])"])
CA:AddPart("resources", function(arg)
    local lines = CA:ResourceLines(arg)
    if lines then CA.Show("AcademyResources", L["Class resources"], lines) end
end, L["mana, rage, energy and the rest, explained (/ag academy resources [name])"], L["Class resources"])
CA:AddPart("survival", function()
    CA.Show("AcademySurvival", L["Survival course"], CA:SurvivalLines())
end, L["survival lessons and your class's escapes"], L["Survival course"])
CA:AddPart("role", function(arg)
    CA.Show("AcademyRole", L["Dungeon roles"], CA:RoleLines(arg))
end, L["what playing a dungeon role takes for your class (/ag academy role tank||healer||damage)"], L["Dungeon roles"])
CA:AddPart("quiz", function(arg)
    local w = Lower(arg)
    if w == "stop" then CA.quiz = nil; return E:Print(L["Quiz ended."]) end
    if tonumber(w) then return CA:QuizAnswer(tonumber(w)) end
    CA.Show("AcademyQuiz", L["Knowledge check"], CA:StartQuiz(w))
end, L["a short optional quiz with explanations (/ag academy quiz [course], quiz <number> to answer)"], L["Knowledge check"])
CA:AddPart("glossary", function(arg)
    CA.Show("AcademyGlossary", L["Role words"], CA:GlossaryLines(arg))
end, L["the words lessons use for roles, the same everywhere (/ag academy glossary [check])"], L["Role words"])
CA:AddPart("reset", function()
    CA:Forget()
    E:Print(L["Your finished lessons are cleared."])
end, L["start the lessons over"])

E:RegisterSlash("academy", function(rest) CA:Run(rest) end,
    L["class lessons and class tools: abilities, class quests, talents, roles (/ag academy [part])"])

local CH = E.CharacterHub
if CH and CH.Add then
    CH:Add("academy", function(arg) CA:Run(arg) end, L["class lessons and class tools (/ag character academy [part])"], L["Class academy"])
end

---------------------------------------------------------------------------
-- The dashboard and Adventure Director
---------------------------------------------------------------------------
-- Extra home lines from ClassTimeline.lua: fn() -> item or nil.
CA.homeHooks = CA.homeHooks or {}
function CA:AddHomeHook(fn) self.homeHooks[#self.homeHooks + 1] = fn end

function CA.HomeItems()
    local out = {}
    local r = CA:Recommended()[1]
    if r and r.score >= CA.FRESH then
        local id, why, title = r.lesson.id, r.why, L[r.lesson.title]
        out[#out + 1] = { text = (L["Lesson: %s"]):format(title), click = function() CA:Open(id, 1) end,
            tip = function() return title, { why, L["Click to start it."] } end }
    end
    for _, fn in ipairs(CA.homeHooks) do
        local ok, item = pcall(fn)
        if ok and type(item) == "table" then out[#out + 1] = item end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "classAcademy", order = 91, head = L["Class academy"], items = function() return CA.HomeItems() end })
end

E:RegisterOpportunitySource("classAcademy", function(ctx)
    local r = CA:Recommended()[1]
    if not (r and r.score >= CA.FRESH) then return {} end
    return { { id = "lesson:" .. r.lesson.id, kind = "learning", title = (L["Class lesson: %s"]):format(L[r.lesson.title]),
        why = r.why, minutes = 3, difficulty = 1, reward = 0.3, relevance = 0.5, verified = true,
        command = "/ag academy lesson " .. r.lesson.id } }
end)
