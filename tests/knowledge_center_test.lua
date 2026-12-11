-- 7.0 phase 10: Knowledge Center, suggestions feedback, notice rules,
-- workspaces and tracker profiles, Getting started and tutorials.
-- Run from the repo root: lua5.1 tests/knowledge_center_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua" })
local test, eq, E = H.test, H.eq, H.Engine
for _, f in ipairs({ "Ascension.lua", "Personal.lua", "Search.lua", "SettingsShare.lua", "DashboardPanels.lua",
    "TrackerLayout.lua", "Goals.lua", "SidePanel.lua", "Tour.lua", "FocusMode.lua",
    "KnowledgeCenter.lua", "RecFeedback.lua", "NoticeRules.lua", "Workspaces.lua", "Onboarding.lua" }) do
    assert(loadfile(f))("AetherGuide", {})
end
local KC, RF, NR, W, O = E.KnowledgeCenter, E.RecFeedback, E.NoticeRules, E.Workspaces, E.Onboarding
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
print("AetherGuide Knowledge Center and personalization")

---------------------------------------------------------------------------
-- 7092 / 7100: search and the Knowledge Center
---------------------------------------------------------------------------
H.newGuide({ H.at("ACCEPT", { questId = 9001, note = "Talk to Marshal Dughan" }) })

test("providers for what exists now are registered", function()
    local kinds = {}
    for _, k in ipairs(E:KnowledgeKinds()) do kinds[k] = true end
    for _, k in ipairs({ "guide", "step", "setting", "command", "recipe", "service", "npc", "tool" }) do
        assert(kinds[k], "provider " .. k)
    end
end)

test("one search finds guides, settings, commands and tools together", function()
    local r = KC:Search("test", 50)
    local guide
    for _, x in ipairs(r) do if x.kind == "guide" and x.title == "Test 1" then guide = x end end
    assert(guide, "the guide")
    assert(KC.CanAct(guide), "a guide can be started")
    local found = {}
    for _, x in ipairs(KC:Search("focus", 50)) do found[x.kind] = true end
    assert(found.setting, "the focus mode setting")
    assert(found.command, "/ag focus")
    local tool
    for _, x in ipairs(KC:Search("knowledge center", 10)) do if x.kind == "tool" then tool = x end end
    assert(tool and tool.title == "Knowledge Center", "the Knowledge Center as a tool")
    eq(KC.recent[1], "knowledge center", "remembered this session")
end)

test("guide steps are found and say which guide", function()
    local step
    for _, x in ipairs(KC:Search("dughan", 20)) do if x.kind == "step" then step = x end end
    assert(step, "the step")
    assert(step.detail:find("Test 1", 1, true), step.detail)
    local lines = KC:Lines(step)
    assert(lines[1]:find("step 1", 1, true), lines[1])
end)

test("the dashboard gets everything but guides and steps", function()
    for _, x in ipairs(KC:ForDashboard("focus")) do
        assert(x.kind ~= "guide" and x.kind ~= "step", "no " .. tostring(x.kind))
    end
    eq(#KC:ForDashboard("fo"), 0, "too short")
end)

test("settings say their value and where they are", function()
    local s
    for _, x in ipairs(KC:Search("focus mode", 20)) do if x.kind == "setting" and x.id == "focusMode" then s = x end end
    assert(s, "focusMode")
    assert(s.detail:find("Off", 1, true), s.detail)
    local lines = E:KnowledgeInspect("setting", "focusMode")
    assert(#lines >= 2, "explanation and value")
end)

test("services from the map data: role, zone, and the arrow", function()
    E.ReferenceWorld = E.ReferenceWorld or {}
    E.ReferenceWorld.services = { [1429] = { { 1, "Smith Argus", "trainer", "Alliance", 41.5, 65.9, "Blacksmithing" },
        { 2, "Grom Hordeson", "vendor", "Horde", 10, 10, "General Supplies" } } }
    local r = KC:Search("blacksmithing trainer", 10)
    local hit
    for _, x in ipairs(r) do if x.kind == "service" then hit = x end end
    assert(hit and hit.title == "Smith Argus", "found by role")
    assert(hit.detail:find("41.5", 1, true), hit.detail)
    local horde
    for _, x in ipairs(KC:Search("hordeson", 10)) do if x.kind == "service" then horde = x end end
    eq(horde, nil, "the other faction's vendor is left out")
    eq(KC.TooltipLine("Smith Argus"), "Trainer (Blacksmithing). /ag know target for more.", "tooltip line")
    local ent = KC:Entity("Smith Argus")
    assert(#ent >= 1 and ent[1].kind == "service", "the inspector finds it by name")
end)

test("NPCs only when their data is loaded", function()
    E.ReferenceWorld.npcs = nil
    local any
    for _, x in ipairs(KC:Search("hogger", 10)) do if x.kind == "npc" then any = x end end
    eq(any, nil, "nothing without the data")
    E.ReferenceWorld.npcs = { [448] = { name = "Hogger", minLevel = 11, maxLevel = 11, elite = true, questStarts = {}, questEnds = {}, spawns = "" } }
    for _, x in ipairs(KC:Search("hogger", 10)) do if x.kind == "npc" then any = x end end
    assert(any and any.detail:find("elite", 1, true), "found, elite")
    E.ReferenceWorld.npcs = nil
end)

test("results group by kind in a fixed order", function()
    local g = KC.Group({ { kind = "command", title = "a" }, { kind = "guide", title = "b" }, { kind = "zzz", title = "c" }, { kind = "guide", title = "d" } })
    eq(g[1].kind, "guide", "guides first"); eq(#g[1].items, 2, "both guides")
    eq(g[2].kind, "command", "then commands"); eq(g[3].kind, "zzz", "unknown last")
    eq(g[3].label, "Zzz", "unknown kinds get a name")
end)

test("links, colour codes and commands", function()
    local name, id, kind = KC.LinkName("|cffffffff|Hitem:6948::::|h[Hearthstone]|h|r")
    eq(name, "Hearthstone", "name"); eq(id, 6948, "id"); eq(kind, "item", "kind")
    eq(KC.Plain("|cffff0000Red|r text"), "Red text", "plain")
    local ran
    E:RegisterSlash("kctest", function(rest) ran = rest end, "test")
    SlashCmdList = nil
    assert(KC.RunCommand("/ag kctest hello"), "ran")
    eq(ran, "hello", "with its words")
    eq(KC.RunCommand("nope"), false, "not an /ag command")
end)

test("a broken provider never breaks the search", function()
    E:RegisterKnowledgeProvider("broken", { search = function() error("boom") end })
    assert(#KC:Search("focus", 10) > 0, "the rest still found")
    E.Ascension.providers.broken = nil
end)

---------------------------------------------------------------------------
-- 7096: feedback
---------------------------------------------------------------------------
E:RegisterOpportunitySource("kc_test", function()
    return { { id = "a", kind = "farm", title = "Farm wool", minutes = 20, reward = 0.5, relevance = 0.5 },
             { id = "b", kind = "dungeon", title = "Run Deadmines", minutes = 20, reward = 0.5, relevance = 0.5 } }
end)

test("ratings and kind nudges change the order, and are saved", function()
    RF:Clear()
    local before = E:Opportunities({})
    eq(before[1].id, "a", "same score: by id")
    RF:More({ kind = "dungeon" }, true)
    eq(E:Opportunities({})[1].id, "b", "more dungeons")
    eq(AetherGuideCharDB.recFeedback.scores["kind:dungeon"], 0.5, "saved per character")
    RF:Rate({ id = "b" }, 1)
    eq(E:Opportunities({})[1].id, "a", "not for me")
    eq(RF.RatingScore(5), 1, "five stars"); eq(RF.RatingScore(3), 0, "neutral"); eq(RF.RatingScore(9), 1, "clamped")
end)

test("dismissals hide one until brought back; clearing forgets everything", function()
    RF:Clear()
    RF:Dismiss({ id = "a" })
    local list = E:Opportunities({})
    eq(#list, 1, "one left"); eq(list[1].id, "b", "the other")
    RF:Restore()
    eq(#E:Opportunities({}), 2, "back")
    RF:Rate({ id = "a" }, 5); RF:Dismiss({ id = "b" })
    RF:Clear()
    local r, d = RF:Counts()
    eq(r + d, 0, "cleared")
end)

test("feedback is capped, oldest first", function()
    local map, at = {}, {}
    for i = 1, 5 do map["k" .. i] = 1; at["k" .. i] = i end
    eq(RF.Cap(map, 3, function(k) return at[k] end), 2, "two dropped")
    eq(map.k1, nil, "oldest gone"); eq(map.k5, 1, "newest kept")
    RF:Clear()
    for i = 1, RF.CAP + 10 do RF:Dismiss({ id = "x" .. i }) end
    local _, d = RF:Counts()
    eq(d, RF.CAP, "dismissals capped")
    RF:Clear()
end)

test("broken saved feedback is repaired", function()
    AetherGuideCharDB.recFeedback = { scores = { good = 0.5, bad = "x", [3] = 1, big = 9 }, dismissed = "nope" }
    local db = RF:Bind()
    eq(db.scores.good, 0.5, "kept"); eq(db.scores.bad, nil, "not a number"); eq(db.scores[3], nil, "not a string key")
    eq(db.scores.big, 1, "clamped"); eq(type(db.dismissed), "table", "dismissed repaired")
    RF:Clear()
end)

---------------------------------------------------------------------------
-- 7095: notice rules
---------------------------------------------------------------------------
test("rules are read from what you type", function()
    local r = NR.Parse("hide flight path when combat")
    eq(r.action, "hide", "action"); eq(r.words, "flight path", "words"); eq(r.when, "combat", "when"); eq(r.target, "notice", "notices")
    r = NR.Parse("lower dungeon when level<20")
    eq(r.target, "suggestion", "lower is for suggestions"); eq(r.maxLevel, 19, "under 20")
    r = NR.Parse("hide suggestions farm")
    eq(r.target, "suggestion", "hide suggestions")
    eq(NR.Parse("explode stuff"), nil, "unknown action")
    eq(select(2, NR.Parse("hide x when tuesday")), "when", "unknown condition")
    eq(select(2, NR.Parse("hide")), "words", "no words")
    eq(NR.Describe(NR.Parse("highlight rare when group")), "Highlight notices with \"rare\" in a group", "described")
end)

test("conditions and levels", function()
    local r = NR.Valid({ action = "hide", words = "x", when = "instance", maxLevel = 19 })
    eq(NR.Holds(r, { instance = true, level = 15 }), true, "in a dungeon at 15")
    eq(NR.Holds(r, { instance = false, level = 15 }), false, "outside")
    eq(NR.Holds(r, { instance = true, level = 25 }), false, "too high")
    r.off = true
    eq(NR.Holds(r, { instance = true, level = 15 }), false, "off")
end)

test("hidden notices stay in the list but not in chat; highlighted ones stand out", function()
    NR:Clear()
    AetherGuideCharDB.notices = {}
    local printed = {}
    local print0 = print
    print = function(...) printed[#printed + 1] = table.concat({ tostring((...)) }, " ") end
    assert(NR:Add(NR.Parse("hide flight path")))
    assert(NR:Add(NR.Parse("highlight rare")))
    E:Print("Take the flight path to Lakeshire.")
    E:Print("A rare is near.")
    E:Print("Plain words.")
    print = print0
    local list = AetherGuideCharDB.notices
    eq(#list, 3, "all three kept")
    eq(list[1].hidden, true, "hidden one marked")
    eq(list[2].highlight, true, "highlighted one marked")
    eq(list[2].text, "A rare is near.", "kept as said")
    for _, p in ipairs(printed) do assert(not p:find("flight path", 1, true), "hidden from chat: " .. p) end
    local high
    for _, p in ipairs(printed) do if p:find("rare", 1, true) then high = p end end
    assert(high and high:find(NR.HIGHLIGHT_COLOR, 1, true), "coloured")
    eq(NR:Add(NR.Parse("hide flight path")), false, "no doubles")
    NR:Clear()
end)

test("rules raise, lower and hide suggestions", function()
    RF:Clear(); NR:Clear()
    assert(NR:Add(NR.Parse("raise dungeon")))
    eq(E:Opportunities({})[1].id, "b", "dungeon raised")
    NR:Clear()
    assert(NR:Add(NR.Parse("hide suggestions wool")))
    local list = E:Opportunities({})
    eq(#list, 1, "wool hidden"); eq(list[1].id, "b", "the dungeon stays")
    NR:Clear()
end)

test("rules are capped and broken ones dropped", function()
    NR:Clear()
    AetherGuideDB.noticeRuleList = { { action = "hide", words = "ok" }, { action = "boom", words = "x" }, "junk" }
    eq(#NR:Rules(), 1, "only the good one")
    for i = 1, NR.MAX + 5 do NR:Add({ action = "hide", words = "w" .. i }) end
    eq(#NR:Rules(), NR.MAX, "capped")
    eq(select(2, NR:Add({ action = "hide", words = "more" })), "full", "says it's full")
    NR:Clear()
    eq(NR.Gist("AetherGuide: Your bags are almost full now"), "your bags are", "a rule from a notice")
end)

---------------------------------------------------------------------------
-- 7091 / 7094 / 7099: workspaces, tracker profiles, sharing
---------------------------------------------------------------------------
test("workspaces save and switch the dashboard's panels", function()
    AetherGuideCharDB.dashPanels = nil
    E.DashboardPanels:SetShown("goals", false)
    assert(W:Save("Dungeons", "dungeon"), "saved")
    E.DashboardPanels:Reset()
    eq(E.DashboardPanels:IsShown("goals"), true, "reset")
    assert(W:Use("dungeons", true), "by name, any case")
    eq(E.DashboardPanels:IsShown("goals"), false, "panels from the workspace")
    eq(W:ForActivity("dungeon").name, "Dungeons", "for dungeons")
    eq(W:Save("   "), false, "needs a name")
    eq(W.CleanName("a|b;c"), "abc", "no codes in names")
    for i = 1, W.MAX do W:Save("w" .. i) end
    eq(#W:Data().list, W.MAX, "capped")
    eq(select(2, W:Save("one more")), "full", "full")
    assert(W:Delete("w1"))
end)

test("the tracker settles on an activity before switching", function()
    local st = { current = "questing" }
    eq(W.Settle(st, "dungeon", 2), nil, "once is not enough")
    eq(W.Settle(st, "dungeon", 2), "dungeon", "twice switches")
    eq(W.Settle(st, "dungeon", 2), nil, "already there")
    eq(W.Settle(st, "traveling", 2), nil, "a blip")
    eq(W.Settle(st, "dungeon", 2), nil, "back before it counted")
    eq(W.Activity({ instanceType = "pvp" }), "battleground", "battlegrounds")
    eq(W.Activity({ instanceType = "raid" }), "dungeon", "raids count as dungeons")
    eq(W.Activity({ instanceType = "party" }), "dungeon", "dungeons")
    eq(W.Activity({}), "questing", "questing")
end)

test("profiles switch the tracker and leaving puts it back", function()
    AetherGuideDB.trackerProfileBase = nil
    E:SetSetting("trackerUpcoming", 3)
    assert(W:SetProfile("dungeon", "compact"))
    eq(W.ProfileValues(W:Profiles().dungeon).trackerUpcoming, 1, "compact: one upcoming step")
    W:Switch("dungeon")
    eq(E:GetSetting("trackerUpcoming"), 1, "switched")
    eq(AetherGuideDB.trackerProfileBase.trackerUpcoming, 3, "what you had is kept")
    W:Switch("questing")
    eq(E:GetSetting("trackerUpcoming"), 3, "put back")
    eq(AetherGuideDB.trackerProfileBase, nil, "nothing left over")
    local ch = W.Changes({ a = 1, b = 2 }, { a = 5 }, { a = 1, b = 9 })
    eq(ch.a, 5, "target"); eq(ch.b, 2, "base for the rest")
    eq(W:SetProfile("dungeon", "bogus"), false, "unknown preset")
    eq(W:CycleProfile("dungeon"), "standard", "next choice")
end)

test("a shared layout comes back the same, and junk is refused", function()
    E:SetSetting("trackerNoteLines", "two")
    local text = W:Export()
    assert(text:sub(1, 5) == "AGL1:", text)
    local p = assert(W:Parse(text))
    eq(p.settings.trackerNoteLines, "two", "tracker setting")
    eq(p.profiles.dungeon.preset, "standard", "profile")
    local names = {}
    for _, w in ipairs(p.workspaces) do names[w.name] = w end
    assert(names.Dungeons and names.Dungeons.activity == "dungeon", "workspace with its activity")
    eq(W:Parse("AGS1:focusMode=b1"), nil, "a settings text isn't a layout")
    local bad = assert(W:Parse("AGL1:set.trackerNoteLines=swild;set.focusMode=b1;ws.1.name=sX;ws.1.for=snowhere;tp.moon.preset=scompact"))
    eq(bad.settings.trackerNoteLines, nil, "not one of its choices")
    eq(bad.settings.focusMode, nil, "not a tracker setting")
    eq(bad.workspaces[1].activity, nil, "unknown activity dropped")
    eq(next(bad.profiles), nil, "unknown activity profile dropped")
    E:SetSetting("trackerNoteLines", "all")
    assert(W:Import(text))
    eq(E:GetSetting("trackerNoteLines"), "two", "imported")
    E:SetSetting("trackerNoteLines", "all")
end)

test("the panels settings get workspace rows on top", function()
    local rows = E.DashboardPanels:Rows()
    eq(rows[1].id, "panel:workspace", "workspace choice first")
    eq(rows[2].id, "panel:wssave", "save for this activity")
    eq(rows[3].id, "panel:wsshare", "share")
end)

---------------------------------------------------------------------------
-- 7097 / 7098: Getting started and tutorials
---------------------------------------------------------------------------
test("chapters tick off by doing what they teach", function()
    O:Reset()
    AetherGuideDB.onboarding = nil
    AetherGuideDB.tourSeen = nil
    local done0, total = O:Progress()
    eq(total, #O.CHAPTERS, "every chapter")
    eq(O:IsDone("search"), false, "not yet")
    O:Mark("searched"); O:Mark("knowledge")
    eq(O:IsDone("search"), true, "searched and opened the Knowledge Center")
    KC:Search("anything")
    eq(O:Marked("searched"), true, "a search marks it")
    AetherGuideDB.tourSeen = true
    eq(O:IsDone("basics"), true, "the first tour")
    eq(select(1, O:Progress()) > done0, true, "progress")
    for _, c in ipairs(O.CHAPTERS) do
        assert(c.id == "basics" or #O.Stops(c) > 0, c.id .. " has stops")
        for _, s in ipairs(O.Stops(c)) do assert(s.title and s.text, c.id .. " stop words") end
    end
    for _, c in ipairs(O.TUTORIALS) do assert(#O.Stops(c) >= 3, c.id .. " has stops") end
end)

test("a tutorial stop moves on by itself once done", function()
    local T = E.Tour
    O:Run("rules")
    eq(T.at, 1, "first stop")
    eq(T:CheckStop(), false, "waits")
    O:Mark("notices")
    eq(T:CheckStop(), true, "moves on")
    eq(T.at, 2, "second stop")
    T:CheckStop() -- the start hook notes how many rules there were
    NR:Add({ action = "hide", words = "tutorial" })
    eq(T:CheckStop(), true, "a rule made")
    T:Next()
    eq(T.at, nil, "finished")
    eq(O:IsDone("rules"), true, "ticked")
    NR:Clear()
end)

test("/ag tour keeps the first tour and adds chapters", function()
    local T = E.Tour
    E.slashCommands.tour.fn("guide")
    eq(T:Stops()[1].title, "Open the dashboard", "the guide chapter")
    T:Stop()
    E.slashCommands.tour.fn("")
    eq(T:Stops(), T.STOPS, "the first tour")
    T:Stop()
    E.slashCommands.tour.fn("reset")
    eq(next(O:Data().done), nil, "reset")
end)

H.done()
