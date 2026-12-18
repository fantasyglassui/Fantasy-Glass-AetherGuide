-- 8.0 phase 23, Aether Guide Experience: how each step reads in the tracker
-- (StepExperience.lua: reading level, detail, glossary, help, previews,
-- confidence, mistakes, about you) and guide chapters with the difficulty
-- heatmap (GuideChapters.lua).
-- Run from the repo root: lua5.1 tests/step_experience_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "value", tostring(b), tostring(a)), 2) end end
local function has(text, part, what) if not tostring(text or ""):find(part, 1, true) then error(("%s: %q not in %q"):format(what or "text", part, tostring(text)), 2) end end
print("AetherGuide: guide experience")

function UnitLevel() return 14 end
UI.login()

local SX, GC = E.StepExperience, E.GuideChapters
local printed = {}
local function Slash(word, rest)
    printed = {}
    local old = E.Print
    E.Print = function(_, text) printed[#printed + 1] = tostring(text) end
    local ok, err = pcall(E.slashCommands[word].fn, rest or "")
    E.Print = old
    if not ok then error(err, 2) end
    return table.concat(printed, "\n")
end
local function LineIds(step, guide, idx)
    local out = {}
    for _, p in ipairs(E.noteProviders) do
        local ok, text = pcall(p.fn, step, guide, idx)
        if ok and type(text) == "string" and text ~= "" then out[p.id] = text end
    end
    return out
end

local NEW = { "stepGlossary", "stepContextHelp", "stepPreviews", "stepConfidence", "stepMistakes", "stepAboutYou" }

test("defaults keep today's tracker: standard text and none of the new lines", function()
    eq(E:GetSetting("stepReadingLevel"), "standard")
    for _, key in ipairs({ "stepContextHelp", "stepPreviews", "stepConfidence", "stepMistakes", "stepAboutYou", "trackerChapters" }) do
        eq(E:GetSetting(key), false, key)
        eq(E:GetSettingDef(key).section, "display", key .. " is with the others")
    end
    local step = { action = "COMPLETE", questId = 7, zoneMapId = 1429, x = 48, y = 40, elite = true, objective = "Kobold Vermin",
        objectiveType = "monster", note = "Kobold Camp Cleanup: Kill Kobold Vermin. Careful: an elite walks here." }
    local lines = LineIds(step, { steps = { step } }, 1)
    for _, id in ipairs(NEW) do eq(lines[id], nil, id .. " off") end
    eq(E:TrackerStepNote(step), step.note, "the note as it always was")
    eq(E:GuideHeaderTitle({ title = "Elwynn", steps = { step } }, 1), "Elwynn", "plain title")
end)

test("expert: the instruction itself, warnings kept; the route's own short text wins", function()
    eq(SX.Condense("Accept Kobold Camp Cleanup from Marshal McBride."), "Accept Kobold Camp Cleanup.")
    eq(SX.Condense("Turn in A Threat Within to Marshal McBride."), "Turn in A Threat Within.")
    eq(SX.Condense("Kobold Camp Cleanup: Kill Kobold Vermin.", "Kobold Camp Cleanup"), "Kill Kobold Vermin.")
    eq(SX.Condense("Warlock: The Stolen Tome: The books are in a tent. Defias guard it: pull them one at a time. Then go back.", "The Stolen Tome"),
        "Warlock: The books are in a tent.", "explanations go")
    eq(SX.Condense("Get the box. Don't touch the elite. It's red."), "Get the box. Don't touch the elite.", "a warning stays")
    eq(SX.Condense(""), "", "empty"); eq(SX.Condense(nil), nil, "nothing")
    E:SetSetting("stepReadingLevel", "expert")
    eq(E:TrackerStepNote({ action = "ACCEPT", note = "Accept X from Y." }), "Accept X.")
    eq(E:TrackerStepNote({ action = "ACCEPT", note = "Accept X from Y.", short = "Take X." }), "Take X.", "route's short text")
    E:SetSetting("stepReadingLevel", "standard")
end)

test("expanded detail: on demand at standard, by itself for beginners, a click toggles it", function()
    local step = { action = "COMPLETE", questId = 309, note = "Protect Miran.", detail = "Miran walks to the camp in the east." }
    E.Escorts.IsEscort = function(_, q) return q == 309 end
    local lines = SX:DetailLines(step)
    eq(lines[1], "Miran walks to the camp in the east.", "the route's detail first")
    has(lines[2], "escort", "escort explained")
    eq(SX:HasDetail({ action = "ACCEPT", questId = 1, note = "x" }), false, "a simple step has none")
    eq(E:TrackerStepNote(step), "Protect Miran.", "closed at standard")
    SX:Toggle(step)
    has(E:TrackerStepNote(step), "camp in the east", "opened on demand")
    SX:Toggle(step)
    eq(E:TrackerStepNote(step), "Protect Miran.", "closed again")
    E:SetSetting("stepReadingLevel", "beginner")
    has(E:TrackerStepNote(step), "camp in the east", "beginner: open by itself")
    SX:Toggle(step)
    eq(E:TrackerStepNote(step), "Protect Miran.", "a beginner can close it")
    E:FireEvent("STEP_CHANGED")
    eq(SX.expanded, nil, "a new step starts fresh")
    -- Quests with several parts list them (from your quest log).
    local isOn, getObj = C_QuestLog.IsOnQuest, C_QuestLog.GetQuestObjectives
    C_QuestLog.IsOnQuest = function(q) return q == 50 end
    C_QuestLog.GetQuestObjectives = function() return { { text = "Wolf Meat: 3/8", finished = false }, { text = "Boar Hide: 2/2", finished = true } } end
    local parts = SX:DetailLines({ action = "COMPLETE", questId = 50 })
    has(parts[1], "2 parts"); has(parts[3], "Boar Hide"); has(parts[3], "done")
    C_QuestLog.IsOnQuest, C_QuestLog.GetQuestObjectives = isOn, getObj
    E:SetSetting("stepReadingLevel", "standard")
end)

test("the tracker click opens the detail only over the note, not after a drag", function()
    -- 10.0: the classic tracker is made when it's used; the hook follows it.
    E.BuildClassicTracker()
    local parts = E.trackerParts
    eq(SX.hooked, true, "hooked into the tracker")
    local step = { action = "COMPLETE", questId = 309, note = "Protect Miran.", detail = "More." }
    local getStep = E.GetActiveStep
    E.GetActiveStep = function() return step, 1, { id = "click", title = "Click", steps = { step } } end
    parts.noteText.IsMouseOver = function() return true end
    for _, fn in ipairs(parts.frame.hooks.OnMouseUp) do fn(parts.frame, "LeftButton") end
    eq(SX.expanded, step, "clicked: open")
    for _, fn in ipairs(parts.frame.hooks.OnDragStart) do fn(parts.frame) end
    for _, fn in ipairs(parts.frame.hooks.OnMouseUp) do fn(parts.frame, "LeftButton") end
    eq(SX.expanded, step, "a drag doesn't toggle")
    parts.noteText.IsMouseOver = function() return false end
    for _, fn in ipairs(parts.frame.hooks.OnMouseUp) do fn(parts.frame, "LeftButton") end
    eq(SX.expanded, step, "elsewhere on the tracker: nothing")
    E.GetActiveStep = getStep
    SX.expanded = nil
end)

test("glossary: beginners only, words in the step, the first few times", function()
    local step = { action = "COMPLETE", questId = 9, elite = true, note = "Kill the elite ogre, then loot the key. Watch the patrol." }
    eq(SX:GlossaryLine(step), nil, "not at standard")
    E:SetSetting("stepReadingLevel", "beginner")
    eq(E:GetSetting("stepContextHelp"), true, "beginner turns on how-to help")
    eq(E:GetSetting("stepMistakes"), true, "and mistakes")
    local ids = SX.TermsFor(step)
    eq(ids[1], "elite"); eq(ids[2], "patrol"); eq(ids[3], "loot")
    eq(#SX.TermsFor({ note = "Elitest bloot" }), 0, "whole words only")
    AetherGuideCharDB.glossarySeen = {}
    local line = SX:GlossaryLine(step)
    has(line, "Elite:"); has(line, "Patrol:")
    SX:GlossaryLine(step)
    eq(AetherGuideCharDB.glossarySeen.elite, 1, "counted once per step, not each redraw")
    for i = 1, 3 do SX:GlossaryLine({ action = "COMPLETE", elite = true, note = "elite " .. i }) end
    eq(AetherGuideCharDB.glossarySeen.elite, 3, "capped at the times it's explained")
    local later = SX:GlossaryLine({ action = "COMPLETE", note = "elite and patrol and loot" })
    assert(not tostring(later):find("Elite:", 1, true), "explained enough times: " .. tostring(later))
    eq(SX.Lookup("hearth").id, "hearthstone"); eq(SX.Lookup("Flight Path").id, "flightpath"); eq(SX.Lookup("zzz"), nil)
    has(Slash("explain", "elite"), "gold dragon")
    has(Slash("explain", "words"), "elite")
    has(Slash("explain", "nonsense"), "No explanation")
    local found = E:KnowledgeSearch("hearthstone", 10, { term = true })
    eq(found[1] and found[1].kind, "term", "the Knowledge Center finds it")
    E:SetSetting("stepReadingLevel", "standard")
    for _, k in ipairs(SX.BEGINNER_TURNS_ON) do E:SetSetting(k, false) end
end)

test("how-to help: one line from what the step asks", function()
    eq(SX:HelpText({ action = "FLY" }):find("flight master", 1, true) ~= nil, true)
    has(SX:HelpText({ action = "HEARTH", hearth = "SET" }), "innkeeper")
    has(SX:HelpText({ action = "COMPLETE", objective = "Defias Trapper", objectiveType = "monster" }), "kill Defias Trapper")
    has(SX:HelpText({ action = "COMPLETE", objectName = "Milly's Harvest", object = 1 }), "right-click it")
    has(SX:HelpText({ action = "COMPLETE", itemId = 1234, note = "x" }), "right-click", "quest item")
    eq(SX:HelpText({ action = "COMPLETE" }), nil, "nothing known: nothing said")
    eq(SX:HelpText({ virtual = true, action = "FLY" }), nil, "level stops: nothing")
    E:SetSetting("stepContextHelp", true)
    has(LineIds({ action = "TURNIN", questId = 1 }).stepContextHelp, "yellow ?")
    E:SetSetting("stepContextHelp", false)
end)

test("objective preview: item icon, objective with its icon, map and spot", function()
    local icon = C_Item.GetItemIconByID
    C_Item.GetItemIconByID = function(id) return id == 1234 and 134400 or nil end
    local parts = SX:PreviewParts({ action = "COMPLETE", itemId = 1234, objective = "Kobold Vermin", objectiveType = "monster",
        zoneMapId = 1429, x = 48.2, y = 40.4 })
    eq(#parts, 3)
    has(parts[1], "|T134400:14"); has(parts[2], "Kobold Vermin"); has(parts[2], "Attack")
    has(parts[3], "Elwynn Forest 48, 40")
    eq(#SX:PreviewParts({ action = "ACCEPT" }), 0, "nothing to show")
    E:SetSetting("stepPreviews", true)
    has(LineIds({ action = "COMPLETE", itemId = 1234 }).stepPreviews, "134400")
    E:SetSetting("stepPreviews", false)
    C_Item.GetItemIconByID = icon
end)

test("confidence: the shared words, small and only when on", function()
    eq(SX:ConfidenceText({ verified = true }), "Step data: Verified")
    eq(SX:ConfidenceText({ x = 1, y = 2 }), "Step data: Estimated", "a place and nothing else")
    eq(SX:ConfidenceText({ action = "TRAIN" }), "Step data: Unverified")
    E:SetSetting("stepConfidence", true)
    has(LineIds({ verified = true }).stepConfidence, "Verified")
    E:SetSetting("stepConfidence", false)
end)

test("mistakes: only from the route's own data", function()
    local g = { id = "mist", steps = {
        { action = "ACCEPT", questId = 10, mistake = "The box starts a quest: don't sell it." },
        { action = "COMPLETE", questId = 10, itemId = 500 },
        { action = "ACCEPT", questId = 11, pre = { 10 } },
        { action = "ACCEPT", questId = 12, pre = { 10 } },
        { action = "HANDIN", itemId = 500 },
        { action = "HEARTH", hearth = "SET", zoneMapId = 1, x = 10, y = 10 },
        { action = "FLY", zoneMapId = 1, x = 20, y = 20 },
        { action = "HEARTH" },
        { action = "FLY", zoneMapId = 1, x = 20.5, y = 19.5 },
    } }
    local m = SX.Mistakes(g, 1)
    eq(m[1].kind, "route"); eq(m[2].kind, "chain"); eq(m[2].count, 2)
    local i = SX.Mistakes(g, 2)
    eq(i[1].kind, "item"); eq(i[1].at, 5)
    eq(SX.Mistakes(g, 6)[1].at, 8, "the inn is used again")
    eq(SX.Mistakes(g, 7)[1].kind, "fly"); eq(SX.Mistakes(g, 7)[1].at, 9)
    eq(#SX.Mistakes(g, 9), 0, "nothing ahead")
    eq(#SX.Mistakes(g, 3), 0, "one later quest isn't a warning")
    eq(#SX.Mistakes(g, 7, function(idx) return idx ~= 9 end), 0, "a later step that doesn't apply doesn't count")
    has(SX.MistakeText(i[1]), "step 5")
    eq(#SX.Mistakes(nil, 1), 0); eq(#SX.Mistakes(g, 99), 0)
end)

test("about you: flight paths, hearthstone, class, profession", function()
    local F = E.Flights
    local all, known = F.AllNodes, F.KnownIds
    F.AllNodes = function() return { { nodeID = 5, world = { x = 0, y = 0 } } } end
    F.NodeAt = F.NodeAt
    E.Travel.ToWorld = E.Travel.ToWorld or function() return { x = 0, y = 0 } end
    local toWorld = E.Travel.ToWorld
    E.Travel.ToWorld = function() return { cont = nil, x = 0, y = 0 } end
    local nodeAt = F.NodeAt
    F.NodeAt = function(nodes) return nodes[1] end
    F.KnownIds = function() return { [5] = true } end
    has(SX:AboutYouLines({ action = "FLY", zoneMapId = 1429, x = 1, y = 1 })[1], "already have")
    F.KnownIds = function() return {} end
    has(SX:AboutYouLines({ action = "FLY", zoneMapId = 1429, x = 1, y = 1 })[1], "don't have", "a new step asks again")
    F.AllNodes, F.KnownIds, F.NodeAt, E.Travel.ToWorld = all, known, nodeAt, toWorld
    GetBindLocation = function() return "Goldshire" end
    has(SX:AboutYouLines({ action = "HEARTH" })[1], "Goldshire")
    eq(#SX:AboutYouLines({ action = "HEARTH", hearth = "SET" }), 0, "setting it: nothing to say yet")
    has(SX:AboutYouLines({ action = "TRAIN", class = "WARRIOR" })[1], "just for you")
    local skill = E.Branches.GetProfessionSkill
    E.Branches.GetProfessionSkill = function(_, p) return p == "Mining" and 75 or nil end
    has(SX:AboutYouLines({ action = "GATHER", profession = "Mining" })[1], "Mining skill is 75")
    E.Branches.GetProfessionSkill = skill
    eq(#SX:AboutYouLines({ action = "ACCEPT" }), 0)
end)

-- A long guide: Elwynn, a short side trip, Westfall, then Redridge.
local function longGuide()
    local steps = {}
    local function add(n, map, extra)
        for i = 1, n do
            local s = { action = "TRAVEL", zoneMapId = map, x = 50, y = 50, note = "Go to spot " .. (#steps + 1) .. "." }
            for k, v in pairs(extra or {}) do s[k] = v end
            steps[#steps + 1] = s
        end
    end
    add(20, 1429); add(3, 1436); add(5, 1429); add(15, 1436); add(12, 1433, { elite = true, groupSize = 3 })
    return { id = "long", title = "Long", minLevel = 10, maxLevel = 20, steps = steps }
end

test("chapters: by zone, side trips stay in, short guides have none, the guide's marks win", function()
    local names = { [1429] = "Elwynn Forest", [1436] = "Westfall", [1433] = "Redridge Mountains" }
    local ch = GC.Build(longGuide(), function(id) return names[id] end)
    eq(#ch, 3, "three chapters")
    eq(ch[1].title, "Elwynn Forest"); eq(ch[1].last, 28, "the short trip and the way back stay in Elwynn")
    eq(ch[2].title, "Westfall"); eq(ch[2].first, 29); eq(ch[3].title, "Redridge Mountains"); eq(ch[3].last, 55)
    eq(#GC.Build({ steps = { { zoneMapId = 1 }, { zoneMapId = 2 } } }), 0, "short guide")
    local marked = { steps = { { note = "a" }, { note = "b", chapter = "The road" }, { note = "c" } } }
    local m = GC.Build(marked)
    eq(#m, 2); eq(m[1].title, "Part 1"); eq(m[2].title, "The road"); eq(m[2].first, 2); eq(m[2].last, 3)
    local listed = GC.Build({ chapters = { { at = 1, title = "Start" }, { at = 3, title = "End" }, { at = 99, title = "bad" } }, steps = { {}, {}, {} } })
    eq(#listed, 2, "a mark past the end is ignored"); eq(listed[2].title, "End")
    local c, n, total = GC.Find(ch, 30)
    eq(c.title, "Westfall"); eq(n, 2); eq(total, 3)
    eq(GC.Find(ch, 999), nil); eq(#GC.Build(nil), 0)
end)

test("chapter progress in the tracker title, when on", function()
    local g = longGuide()
    E:SetSetting("trackerChapters", true)
    local t = E:GuideHeaderTitle(g, 29)
    has(t, "Long"); has(t, "(2/3, 0%)")
    has(E:GuideHeaderTitle(g, 36), "47%")
    eq(E:GuideHeaderTitle({ title = "Short", steps = { {} } }, 1), "Short", "no chapters: the plain name")
    E:SetSetting("trackerChapters", false)
    eq(E:GuideHeaderTitle(g, 29), "Long")
end)

test("difficulty heatmap: elites, groups and long walks make a part hard", function()
    local p, why = GC.StepHeat({ elite = true, groupSize = 3 }, nil, nil, nil)
    eq(p, 5); eq(why.elite, true); eq(why.group, true)
    local w, wy = GC.StepHeat({ action = "COMPLETE", zoneMapId = 1, x = 10, y = 10 }, { action = "COMPLETE", zoneMapId = 1, x = 80, y = 80 })
    eq(w, 1); eq(wy.walk, true, "a long walk")
    eq((GC.StepHeat({ action = "FLY", zoneMapId = 2 }, { action = "COMPLETE", zoneMapId = 1 })), 0, "a flight isn't a walk")
    local d, dw = GC.StepHeat({ dungeon = "Deadmines" }, nil, 3, nil)
    eq(d, 3, "the danger score counts the dungeon once"); eq(dw.danger, nil, "no second reason for it"); eq(dw.dungeon, true)
    eq(GC.Rating(0), "calm"); eq(GC.Rating(0.5), "some"); eq(GC.Rating(1), "hard"); eq(GC.Rating(3), "veryhard")
    local g = longGuide()
    local heat, chapters = GC:GuideHeat(g)
    eq(chapters, true); eq(#heat, 3)
    eq(heat[1].rating, "calm"); eq(heat[3].rating, "veryhard")
    has(GC.ReasonText(heat[3].reasons), "elites (12)")
    has(GC.Strip(heat), "WHITE8X8")
    local rows = GC:OverviewRows(g)
    has(rows[1].text, "Hard parts"); has(rows[2].text, "(steps 44-55)"); has(rows[2].text, "very hard")
    local short = { steps = { {}, {}, {}, {}, {}, {}, {} } }
    local sh, sc = GC:GuideHeat(short)
    eq(sc, false); eq(#sh, 2, "even pieces for a short guide")
end)

test("/ag chapters and /ag explain on the step you're on", function()
    local g = longGuide()
    g.id, g.title = "exp_long", "Long guide"
    E:RegisterGuide(g)
    E:SelectGuide("exp_long", 30)
    local out = Slash("chapters")
    has(out, "Long guide"); has(out, "> 2."); has(out, "very hard")
    local ex = Slash("explain")
    has(ex, "Reading level: Standard")
    has(Slash("explain", "expert"), "Expert")
    eq(E:GetSetting("stepReadingLevel"), "expert")
    Slash("explain", "standard")
    eq(E.slashWordsRegisteredTwice.explain, nil); eq(E.slashWordsRegisteredTwice.chapters, nil)
end)

test("the guide check page shows the hard parts", function()
    local rows = E.GuideQuality:Rows(longGuide(), 1)
    local found = false
    for _, r in ipairs(rows) do if tostring(r.text):find("Hard parts", 1, true) then found = true end end
    eq(found, true)
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
