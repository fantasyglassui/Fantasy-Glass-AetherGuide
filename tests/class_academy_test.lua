-- 8.1 phase 18, Aether Class Academy (ClassAcademy.lua, ClassAcademyLessons.lua):
-- lessons and courses, the curriculum, the lesson window's pages and
-- question, class resources, survival and dungeon roles.
-- Run from the repo root: lua5.1 tests/class_academy_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "DataLayer.lua", "Panels.lua",
    "PackData.lua", "CharacterGrowth.lua", "Talents.lua", "PerCharacter.lua", "TalentOrder.lua", "ClassAdvice.lua", "ClassCards.lua",
    "AbilityCenter.lua", "EscapeHints.lua", "DungeonData.lua",
    "ClassAcademy.lua", "ClassAcademyLessons.lua", "ClassTimeline.lua", "TalentPlanner.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local CA = E.ClassAcademy
print("AetherGuide class academy")

AetherGuideCharDB = AetherGuideCharDB or {}

-- What the list window shows: capture it instead of drawing.
local shown = {}
E.CharacterHub.Show = function(key, title, lines) shown = { key = key, title = title, lines = lines } end
local function Texts()
    local out = {}
    for _, l in ipairs(shown.lines or {}) do out[#out + 1] = (type(l) == "table" and l.text or l):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    return table.concat(out, "\n")
end
local function Click(pattern)
    for _, l in ipairs(shown.lines or {}) do
        if type(l) == "table" and l.onClick and tostring(l.text):find(pattern, 1, true) then l.onClick(l); return true end
    end
    error("no clickable line with " .. pattern .. " in:\n" .. Texts())
end

-- A fake spellbook and the pack's class cards for a warrior.
local book = {}
function GetNumSpellTabs() return 1 end
function GetSpellTabInfo() return "General", "icon", 0, #book end
function GetSpellBookItemName(i) return book[i], "Rank 1" end
local packKnown = {}
function IsPlayerSpell(id) return packKnown[id] == true end
local CARDS = {
    WARRIOR = {
        spells = { ["Battle Stance"] = { 2457, 1 }, ["Defensive Stance"] = { 71, 10 }, ["Taunt"] = { 355, 10 },
            ["Heroic Strike"] = { 78, 1 }, ["Charge"] = { 100, 4 }, ["Bloodrage"] = { 2687, 10 }, ["Revenge"] = { 6572, 14 },
            ["Sunder Armor"] = { 7386, 10 }, ["Mortal Strike"] = { 12294, 40, 1 } },
        rotations = {
            { lo = 1, hi = 19, lines = { "Charge." }, spells = { "Charge" } },
            { spec = "arms", specName = "Arms", lo = 20, hi = 60, lines = { "Hit." }, spells = { "Charge", "Mortal Strike" } },
            { spec = "prot", specName = "Protection", lo = 20, hi = 60, lines = { "Hold." }, spells = { "Taunt", "Revenge", "Sunder Armor" } },
        },
    },
}
E:RegisterPackData("classCards", CARDS)

local function Warrior(level)
    H.player.class, H.player.level = "WARRIOR", level
    book = {}
    for k in pairs(packKnown) do packKnown[k] = nil end
end

test("lessons register, and bad ones are refused", function()
    assert(#CA.order >= 30, "lessons: " .. #CA.order)
    for _, id in ipairs(CA.order) do
        local l = CA.lessons[id]
        assert(CA.TOPICS[l.topic], id .. " topic")
        if l.pages then assert(#l.pages >= 2, id .. " pages") end
        if l.check then assert(l.check.a[l.check.right], id .. " answer") end
    end
    eq(E:RegisterClassLesson({ id = "x", title = "X" }), false, "no pages")
    eq(E:RegisterClassLesson({ id = "x", title = "X", pages = {} }), false, "empty pages")
    eq(E:RegisterClassLesson({ id = "x", title = "X", pages = { "a" }, check = { q = "q", a = { "1" }, right = 2 } }), false, "answer out of range")
    eq(E:RegisterClassLesson({ id = "test_extra", title = "Extra", class = "MAGE", pages = { "a", "b" } }), true, "a pack's lesson")
    eq(CA.lessons.test_extra.classes.MAGE, true, "class set")
end)

test("lessons for a class: its own and every class's, never another's", function()
    local ids = {}
    for _, l in ipairs(CA:Lessons("WARRIOR")) do ids[l.id] = true end
    assert(ids.warrior_stances and ids.res_rage and ids.basics_talents and ids.survival_pulls and ids.role_tank, "warrior lessons")
    assert(not ids.mage_food and not ids.res_energy and not ids.test_extra, "no other class's")
    local all = CA:Lessons("*", "resource")
    assert(#all >= 7, "every resource for the resource center")
end)

test("curriculum: abilities you know first, then your level; done and too early left out", function()
    local lessons = CA:Lessons("WARRIOR")
    local done = {}
    local f = { level = 10, roles = { tank = true },
        known = function(name) return name == "Charge" end,
        learnAt = function(name) return ({ ["Defensive Stance"] = 10, ["Heroic Strike"] = 1 })[name] end,
        done = function(id) return done[id] == true end }
    local rec = CA.Curriculum(lessons, f)
    eq(rec[1].lesson.id, "res_rage", "the lesson about an ability you know comes first")
    eq(rec[1].score, 3, "score")
    assert(rec[1].why:find("Charge", 1, true), rec[1].why)
    local pos = {}
    for i, r in ipairs(rec) do pos[r.lesson.id] = i end
    assert(pos.warrior_stances and pos.warrior_stances < pos.survival_pulls, "learnable now before general")
    assert(not pos.role_tank, "role lessons wait for level 15")
    done.res_rage = true
    f.level = 20
    rec = CA.Curriculum(lessons, f)
    pos = {}
    for i, r in ipairs(rec) do pos[r.lesson.id] = r end
    assert(not pos.res_rage, "done is left out")
    eq(pos.role_tank.score, 2, "your role")
    eq(pos.role_healer.score, 0.5, "another role, low")
end)

test("the lesson window: pages, next and back, the question, done", function()
    Warrior(12)
    packKnown[2457] = true -- Battle Stance, asked by the pack's spell ID
    CA:Forget()
    eq(CA:Open("warrior_stances", 1), true, "opens")
    local t = Texts()
    assert(t:find("Warrior stances", 1, true) and t:find("page 1 of 3", 1, true), t)
    assert(t:find("Warriors fight in stances", 1, true), t)
    Click("Next page")
    assert(Texts():find("page 2 of 3", 1, true), Texts())
    eq(AetherGuideCharDB.classAcademy.page, 2, "where you are is kept")
    Click("Back")
    assert(Texts():find("page 1 of 3", 1, true))
    CA:Step(1); CA:Step(1)
    t = Texts()
    assert(t:find("page 3 of 3", 1, true), t)
    assert(t:find("Which stance does Taunt need?", 1, true), t)
    assert(t:find("Your abilities: Battle Stance (known), Defensive Stance (level 10)", 1, true), t)
    Click("2) Battle Stance")
    t = Texts()
    assert(t:find("Not quite", 1, true) and t:find("Defensive Stance", 1, true), t)
    eq(CA:IsDone("warrior_stances"), true, "done")
    eq(AetherGuideCharDB.classAcademy.done.warrior_stances.right, nil, "answered wrong")
    eq(AetherGuideCharDB.classAcademy.current, nil, "closed")
    local right = CA:Answer("res_rage", 1)
    eq(right, true, "right answer")
    eq(AetherGuideCharDB.classAcademy.done.res_rage.right, true, "noted right")
    eq(CA:Open("nope", 1), false, "unknown lesson")
end)

test("slash: /ag academy, its parts, and the help", function()
    assert(E.slashCommands.academy, "/ag academy")
    assert(E.CharacterHub.subs.academy, "/ag character academy")
    E.slashCommands.academy.fn("")
    local t = Texts()
    assert(t:find("Lessons for you now", 1, true) and t:find("Courses", 1, true) and t:find("Class tools", 1, true), t)
    assert(t:find("Ability timeline", 1, true) and t:find("Talent preview", 1, true), t)
    E.slashCommands.academy.fn("course class")
    assert(Texts():find("Warrior stances [done]", 1, true), Texts())
    E.slashCommands.academy.fn("lesson rage")
    assert(Texts():find("Rage", 1, true), Texts())
    E.slashCommands.academy.fn("answer 1")
    assert(Texts():find("Right.", 1, true), Texts())
    local said = {}
    local real = print
    print = function(s) said[#said + 1] = tostring(s) end
    E.slashCommands.academy.fn("bogus")
    print = real
    assert(table.concat(said, "\n"):find("timeline", 1, true), "lists the parts")
    local found = false
    for line in io.lines("SlashHelp.lua") do if line:find('"academy"', 1, true) then found = true end end
    assert(found, "academy is in a help topic")
end)

test("finished lessons are capped, oldest first", function()
    local done = {}
    for i = 1, 5 do CA.Note(done, "l" .. i, true, 100 + i, 4) end
    local n = 0
    for _ in pairs(done) do n = n + 1 end
    eq(n, 4, "capped")
    eq(done.l1, nil, "oldest gone")
    eq(CA.KEEP_DONE, E.HistoryBounds and 200 or 200, "the cap HistoryBounds checks")
end)

test("resources: every class's, yours marked from the game's power type", function()
    Warrior(12)
    function UnitPowerType() return 1 end
    E.slashCommands.academy.fn("resources")
    local t = Texts()
    assert(t:find("Rage [your bar now]", 1, true), t)
    assert(t:find("Mana", 1, true) and t:find("Energy", 1, true) and t:find("Soul shards", 1, true), t)
    E.slashCommands.academy.fn("resources energy")
    assert(Texts():find("Energy fuels rogues", 1, true), "opens the lesson")
    local found = E:KnowledgeSearch("rage", 10, { classresource = true })
    local ok = false
    for _, r in ipairs(found) do if r.kind == "classresource" and r.id == "res_rage" then ok = true end end
    assert(ok, "the Knowledge Center finds it")
    local lines = E:KnowledgeInspect("classresource", "res_mana")
    assert(lines and lines[1]:find("Mana pays", 1, true), "inspect")
    local lessons = E:KnowledgeSearch("stance", 10, { lesson = true })
    assert(#lessons > 0 and lessons[1].kind == "lesson", "lessons are searchable")
end)

test("survival: lessons and your escapes from the pack, with known marks", function()
    Warrior(24)
    E:RegisterGuide({ id = "pack_dc_escape_warrior_alliance", title = "Warrior: Hardcore escapes", class = "WARRIOR",
        faction = "Alliance", kind = "class_extra", steps = { { action = "CHECKLIST", zoneMapId = 1429, x = 1, y = 1 } },
        escapes = {
            { level = 22, spellId = 5246, name = "Intimidating Shout", when = "Fear everything around you." },
            { level = 8, spellId = 1715, name = "Hamstring", when = "Slows one chaser." },
            { level = 1, spellId = 20589, name = "Escape Artist", when = "Breaks roots.", race = "Gnome" },
        } })
    packKnown[1715] = true
    E.slashCommands.academy.fn("survival")
    local t = Texts()
    assert(t:find("One fight at a time", 1, true) and t:find("Staying healthy", 1, true), t)
    assert(t:find("Hamstring (known): Slows one chaser.", 1, true), t)
    assert(t:find("Intimidating Shout (level 22): Fear everything", 1, true), t)
    assert(not t:find("Escape Artist", 1, true), "another race's escape is left out")
    assert(t:find("/ag escape on", 1, true), "the hint setting")
    CA:Open("survival_escapes", 2)
    assert(Texts():find("Hamstring", 1, true), "the escapes lesson is made from the pack")
end)

test("roles: builds that play it, their rotation card abilities, tips and next steps", function()
    Warrior(24)
    E:RegisterGuide({ id = "pack_dc_class_warrior_alliance", title = "Warrior", kind = "class", class = "WARRIOR",
        faction = "Alliance", steps = { { action = "CHECKLIST", zoneMapId = 1429, x = 1, y = 1 } },
        advice = { prot = { { kind = "group", text = "Take every dungeon you can." } } },
        talentBuilds = {
            { id = "arms", name = "Arms", role = "damage", default = true, picks = { "Arms: Improved Rend" } },
            { id = "prot", name = "Protection", role = "tank", picks = { "Protection: Shield Specialization" } },
        } })
    packKnown[355] = true
    E.slashCommands.academy.fn("role tank")
    local t = Texts()
    assert(t:find("Playing as: Tank", 1, true), t)
    assert(t:find("Tanking", 1, true), "the role lesson")
    assert(t:find("Your class guide's builds for it: Protection.", 1, true), t)
    assert(t:find("/ag academy switch prot", 1, true), "your spec isn't it")
    assert(t:find("Taunt (known), Revenge (level 14), Sunder Armor (level 10)", 1, true), t)
    assert(t:find("Take every dungeon you can.", 1, true), t)
    assert(t:find("/ag tanktips", 1, true), t)
    E.slashCommands.academy.fn("role healer")
    assert(Texts():find("None of your class guide's builds is made for this role.", 1, true), Texts())
    eq(#CA.BuildsFor({ { id = "a", role = "tank/damage" }, { id = "b", role = "healer" } }, "damage"), 1, "tank/damage plays damage")
end)

test("dashboard row 91 and the Adventure Director's lesson", function()
    Warrior(12)
    CA:Forget()
    book = { "Charge" }
    packKnown[100] = true
    local items = CA.HomeItems()
    assert(#items >= 1, "a line")
    assert(items[1].text:find("Lesson: ", 1, true), items[1].text)
    local found = false
    for _, s in ipairs(E.Dashboard and E.Dashboard.homeSections or {}) do if s.id == "classAcademy" then eq(s.order, 91, "order"); found = true end end
    local opp = E:Opportunities({ level = 12, limit = 50 })
    local mine
    for _, o in ipairs(opp) do if o.source == "classAcademy" then mine = o end end
    assert(mine and mine.command:find("/ag academy lesson", 1, true), "an opportunity")
    eq(mine.verified, true, "verified")
    -- Nothing fresh: no line and no opportunity.
    for _, l in ipairs(CA:Lessons("WARRIOR")) do CA:MarkDone(l.id, true) end
    for _, i in ipairs(CA.HomeItems()) do assert(not i.text:find("Lesson: ", 1, true), "no lesson line") end
end)

test("never touches talents or other protected actions", function()
    for _, f in ipairs({ "ClassAcademy.lua", "ClassAcademyLessons.lua", "ClassTimeline.lua", "TalentPlanner.lua" }) do
        local fh = assert(io.open(f)); local src = fh:read("*a"); fh:close()
        for _, bad in ipairs({ "LearnTalent", "LearnPreviewTalents", "AddPreviewTalentPoints", "ConfirmTalentWipe", "CastSpell", "BuyTrainerService" }) do
            assert(not src:find(bad, 1, true), f .. " calls " .. bad)
        end
        assert(not src:find("OnUpdate", 1, true), f .. " has an OnUpdate script")
    end
end)

H.done()
