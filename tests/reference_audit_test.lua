-- 9.0 work order 03 on the shipped data: the 8,824 quest facts records 8.0
-- added, recounted by table and checked against the other Forever data
-- (9011), and every dataset the entity sources use documented (9015).
-- The log of unsupported records is docs/9.0-REFERENCE-AUDIT.md; after a data
-- change, write it again with: AG_AUDIT_WRITE=1 lua5.1 tests/reference_audit_test.lua
-- Run from the repo root: lua5.1 tests/reference_audit_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local realPrint = print
print = function() end
local E = UI.loadAddon(UI.tocFiles())
UI.login()
print = realPrint

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function has(text, part, what) if not tostring(text):find(part, 1, true) then error((what or "text") .. ": no '" .. part .. "'", 2) end end
print("AetherGuide: reference data checks (9011, 9015)")
local DI, DS, DV, Leg = E.DataIntel, E.DataSources, E.DataIntelView, E.DataLayer
local DOC = "docs/9.0-REFERENCE-AUDIT.md"

local res = E:VerifyReferenceData()

-- The log, as Markdown.
local function AuditMarkdown(r)
    local out = { "# 9.0 reference data check (9011)", "",
        "Made by `AG_AUDIT_WRITE=1 lua5.1 tests/reference_audit_test.lua`; don't edit by hand. In the game: `/ag studio data verify`.", "",
        "The quest facts (AetherGuide_QuestFacts, built by tools/quest_facts.py from QuestieDB's Forever data) recounted by table and",
        "checked against the other Forever data the add-on ships: the quest list (AetherGuide_QuestNames), the Forever NPC data",
        "(AetherGuide_NPC, which also lists the quests each NPC gives and takes) and the Forever maps (the terrain zones and every map an",
        "NPC stands on). A record is unsupported when it points at something none of these have.", "",
        "| Table | Records | Shipped |", "| --- | ---: | ---: |" }
    for _, t in ipairs(DI.REFERENCE_TABLES) do
        out[#out + 1] = ("| %s | %d | %d |"):format(t, r.counts[t] or 0, DI.REFERENCE_COUNTS[t] or 0)
    end
    out[#out + 1] = ("| **All** | **%d** | **8824** |"):format(r.total)
    out[#out + 1] = ""
    out[#out + 1] = ("%d records unsupported (%d problems)."):format(r.records, r.unsupportedCount)
    out[#out + 1] = ""
    local whys = {}
    for w in pairs(r.byWhy) do whys[#whys + 1] = w end
    table.sort(whys)
    for _, w in ipairs(whys) do
        out[#out + 1] = ("## %s (%d)"):format(DV.WHY[w] or w, r.byWhy[w])
        out[#out + 1] = ""
        local ids = {}
        for _, u in ipairs(r.unsupported) do
            if u.why == w then ids[#ids + 1] = u.table .. " " .. tostring(u.id) .. (u.ref ~= nil and u.ref ~= u.id and (" > " .. tostring(u.ref)) or "") end
        end
        out[#out + 1] = table.concat(ids, ", ")
        out[#out + 1] = ""
    end
    out[#out + 1] = "Quests that no Forever NPC gives or takes may be started by an item or an object, which the shipped data doesn't list;"
    out[#out + 1] = "they need a Forever source for item- and object-started quests before they can be confirmed or removed."
    return table.concat(out, "\n") .. "\n"
end

if os.getenv("AG_AUDIT_WRITE") then
    local f = assert(io.open(DOC, "w"))
    f:write(AuditMarkdown(res))
    f:close()
    print("wrote " .. DOC)
end

test("9011 the quest facts recount to 8,824 records, table by table as shipped", function()
    eq(res.loaded, true, "the quest facts load")
    eq(res.total, 8824, "records")
    for _, t in ipairs(DI.REFERENCE_TABLES) do eq(res.counts[t], DI.REFERENCE_COUNTS[t], t) end
    eq(res.countsOK, true)
    eq(res.checked.quest and res.checked.npc and res.checked.map, true, "quests, NPCs and maps are all checked")
end)

test("9011 unsupported records are logged, and the log in docs is this run's", function()
    assert(res.unsupportedCount > 0 and res.records <= res.unsupportedCount)
    for _, u in ipairs(res.unsupported) do assert(DV.WHY[u.why], "a known reason: " .. tostring(u.why)) end
    local f = io.open(DOC, "r")
    assert(f, DOC .. " is missing: AG_AUDIT_WRITE=1 lua5.1 tests/reference_audit_test.lua")
    local text = f:read("*a")
    f:close()
    eq(text, AuditMarkdown(res), DOC .. " is out of date (AG_AUDIT_WRITE=1)")
end)

test("9011 every kind of problem is found in a planted record, and good records pass", function()
    local look = { quest = function(q) return q == 1 or q == 2 end, npc = function(n) return n == 10 end,
                   map = function(m) return m == 1429 end }
    local data = {
        questFacts = { [1] = { k = { 10 }, i = { 100 }, o = { 200 }, nx = 2, t = { "Go", 1429, 50, 50 } },
                       [3] = { k = { 11 }, i = { 101 }, o = { 201 }, x = { 9 }, t = { "Far", 9999, 150, 5 } },
                       [4] = "not a table" },
        questItems = { [100] = { "Cloth", { 10 }, {}, {}, {} }, [102] = { "", { 12 }, {}, {}, {} } },
        questObjects = { [200] = { "Crate", 1429, 10, 10, 1 }, [202] = { "Chest", 1, -1, 10, 1 } },
        escortPaths = { [2] = { 10, 1429, { 1, 2, 3, 4 } }, [5] = { 10, 1429, { 1, 2, 3 } } },
        escortFoes = { [2] = { 10 }, [6] = { 13 } },
        questRep = { [1] = { r = { 72, 250 }, mn = { 72, 4 }, g = { 1429, 5, 5 } }, [7] = { mn = { 72, 9 } } },
    }
    local r = DI.AuditReference(data, look)
    eq(r.total, 13)
    eq(r.countsOK, false, "not the shipped counts")
    for _, why in ipairs({ "unknownQuest", "unknownLinkedQuest", "unknownNpc", "unknownMap", "badSpot", "unknownItem",
                           "unknownObject", "noName", "badStanding", "badShape" }) do
        assert(r.byWhy[why], "found " .. why)
    end
    for _, u in ipairs(r.unsupported) do
        assert(not (u.table == "questFacts" and u.id == 1), "quest 1 is fine")
        assert(not (u.table == "questObjects" and u.id == 200), "object 200 is fine")
    end
    has(DI.AuditText(r), "questFacts 3 unknownNpc 11")
end)

test("9011 /ag studio data verify shows the counts and copies the log", function()
    local shown
    local SP = E.StudioPro
    local real = SP.Show
    SP.Show = function(name, title, pages, buttons) shown = { name = name, lines = pages[1], buttons = buttons } end
    local copied
    local realCopy = E.OpenCopyText
    E.OpenCopyText = function(title, text) copied = text end
    E.slashCommands.studio.fn("data verify")
    eq(shown and shown.name, "AetherGuideDataVerify")
    has(table.concat(shown.lines, "\n"), "8824 records")
    shown.buttons[1][2]()
    SP.Show, E.OpenCopyText = real, realCopy
    has(copied, "questFacts 3871 (shipped 3871)")
end)

test("9015 every source the add-on registers has a documented dataset; nothing is quarantined", function()
    eq(#E:QuarantinedSources(), 0, "quarantined")
    local rows = E:DataProvenance()
    local used = {}
    for _, r in ipairs(rows) do
        for _, f in ipairs(Leg.PROVENANCE) do assert(type(r[f]) == "string" and r[f] ~= "", r.id .. " has no " .. f) end
        for _, sid in ipairs(r.sources) do used[sid] = true end
    end
    for _, sid in ipairs(E:EntitySources()) do
        assert(used[sid] or sid:match("^ext:"), sid .. " names no dataset")
    end
end)

test("9015 the versions and licences match docs/DATA_SOURCES.md", function()
    local f = assert(io.open("docs/DATA_SOURCES.md", "r"))
    local doc = f:read("*a")
    f:close()
    for _, id in ipairs({ "questiedb", "foreverxp", "pointref" }) do
        local d = DS.DATASETS[id]
        local blob = tostring(d.version):match("(%x%x%x%x%x%x%x%x%x%x+)")
        assert(blob and doc:find(blob, 1, true), id .. ": its version is in DATA_SOURCES.md")
    end
    has(doc, "| AetherGuide_NPC/Data.lua | QuestieDB | GPL-3.0", "NPC data licence")
    has(DS.DATASETS.questiedb.licence, "GPL-3.0")
    has(doc, "| AetherGuide_Rewards/GuideRewardIndex.lua | forever-xp | GPL-3.0", "rewards licence")
    has(DS.DATASETS.foreverxp.licence, "GPL-3.0")
    has(doc, "| GuidePointReference.lua | forever-xp, QuestieDB | MIT", "reviewed spots licence")
    has(DS.DATASETS.pointref.licence, "MIT")
end)

test("9015 a built-in dataset that loses its licence or targets another client is quarantined, and shows so", function()
    local d = DS.DATASETS.questiedb
    local keep = d.licence
    d.licence = nil
    E:ForgetEntities()
    local why
    for _, q in ipairs(E:QuarantinedSources()) do if q.source == "npcdata" then why = q.reason end end
    eq(why, "noLicence")
    local lines = table.concat(DV.SourcesLines(), "\n")
    has(lines, "(quarantined)"); has(lines, "no licence given")
    d.licence = keep
    d.build = "classic"
    E:ForgetEntities()
    why = nil
    for _, q in ipairs(E:QuarantinedSources()) do if q.source == "npcdata" then why = q.reason end end
    eq(why, "otherBuild")
    d.build = "forever"
    E:ForgetEntities()
    eq(#E:QuarantinedSources(), 0, "back")
    has(table.concat(DV.SourcesLines(), "\n"), "Nothing quarantined")
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
