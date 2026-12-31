-- AetherGuide/StudioPublish.lua
-- Route studio, more tools (7.0 phase 09), second part (StudioPro.lua has
-- the first):
--   Test scenarios (7087)  /ag studio scenario: save players to test a route
--                          as (side, class, race, level, quests already done,
--                          paths) and play the route through as each of them:
--                          what they'd miss, quests above their level, quests
--                          they can't take yet. "try" opens the test run as
--                          that player.
--   Reference check (7088) /ag studio refs: every quest, NPC, item, map and
--                          route a route names, checked against the add-on's
--                          data and the game. Also in the editor's warnings
--                          on Save, in /ag review and in /ag datacheck guides.
--   Translations (7089)    /ag studio translate: which step notes have a
--                          translation in each language, which are missing or
--                          out of date, a sheet for translators, and notes
--                          that can use a built-in note every language has.
--   Publishing (7090)      /ag studio publish: checks a route, then gives its
--                          share text with a revision number, the date, your
--                          author name if you set one, where it came from and
--                          a content check. It's only shown for you to copy:
--                          nothing is sent anywhere.
-- Also: the "guide" knowledge provider (search and inspect routes), the
-- /ag studio command and the dashboard's Route studio panel.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = E.StudioPro
if not SP then return end
local Say, Clean, Trim, Color, List = SP.Say, SP.Clean, SP.Trim, SP.Color, SP.List

SP.MAX_SCENARIOS = 20
SP.MAX_PUBLISHED = 15   -- routes whose last published text is kept
SP.MAX_HISTORY = 10     -- revisions listed in a published route
SP.MAX_PUBLISH_TEXT = 131072
SP.LEVEL_GAP = 2        -- a quest this many levels over the player is flagged

local function GS() return E.GuideStudio end
local function Editor() return E.RouteEditor end

local function Checksum(s)
    s = tostring(s or "")
    local a, b = 1, 0
    for i = 1, #s do a = (a + s:byte(i)) % 65521; b = (b + a) % 65521 end
    return ("%04x%04x"):format(b, a)
end
SP.Checksum = Checksum

---------------------------------------------------------------------------
-- 7087 Test scenarios
---------------------------------------------------------------------------
function SP.Scenarios()
    local s = SP.Store()
    if type(s.scenarios) ~= "table" then s.scenarios = {} end
    for i = #s.scenarios, 1, -1 do
        if type(s.scenarios[i]) ~= "table" or type(s.scenarios[i].name) ~= "string" then table.remove(s.scenarios, i) end
    end
    return s.scenarios
end

-- "<name>: horde, troll, mage, level 12, done 123 456, path westfall".
-- Returns a scenario or nil and why. Pure.
function SP.ParseScenario(text)
    local G = GS()
    text = Trim(text)
    local name, rest = text:match("^([^:]+):%s*(.*)$")
    if not name or Trim(name) == "" then return nil, L["/ag studio scenario add <name>: side, class, race, level <n>, done <quest ids>, path <option>"] end
    local sc = { name = Trim(name):gsub("|", "/"), done = {}, paths = {} }
    for part in (rest .. ","):gmatch("([^,]*),") do
        local p = Trim(part):lower()
        if p ~= "" then
            local lvl = p:match("^level%s+(%d+)$")
            local done = p:match("^done%s+(.+)$")
            local path = p:match("^path%s+(.+)$")
            if lvl then
                sc.level = tonumber(lvl)
                if sc.level < 1 or sc.level > 60 then return nil, L["Levels go from 1 to 60."] end
            elseif done then
                for q in done:gmatch("%d+") do sc.done[#sc.done + 1] = tonumber(q) end
            elseif path then sc.paths[#sc.paths + 1] = Trim(path)
            elseif G and G.FACTIONS[p] then sc.faction = G.FACTIONS[p]
            elseif G and G.CLASSES[p] then sc.class = G.CLASSES[p]
            elseif G and G.RACES[p] then sc.race = G.RACES[p]
            else return nil, L["\"%s\" isn't a side, class, race, level, done or path."]:format(Clean(part)) end
        end
    end
    return sc
end

function SP.ScenarioText(sc)
    local parts = {}
    if sc.faction then parts[#parts + 1] = sc.faction end
    if sc.race then parts[#parts + 1] = sc.race end
    if sc.class then parts[#parts + 1] = sc.class:sub(1, 1) .. sc.class:sub(2):lower() end
    if sc.level then parts[#parts + 1] = L["level %d"]:format(sc.level) end
    if sc.done and #sc.done > 0 then parts[#parts + 1] = L["%d quests done"]:format(#sc.done) end
    for _, p in ipairs(sc.paths or {}) do parts[#parts + 1] = L["path %s"]:format(Clean(p)) end
    if #parts == 0 then return L["anyone"] end
    return table.concat(parts, ", ")
end

function SP.AddScenario(sc)
    local list = SP.Scenarios()
    for i, x in ipairs(list) do
        if x.name:lower() == sc.name:lower() then list[i] = sc; return true end
    end
    if #list >= SP.MAX_SCENARIOS then table.remove(list, 1) end
    list[#list + 1] = sc
    return true
end

function SP.FindScenario(word)
    word = Trim(word):lower()
    local list = SP.Scenarios()
    local n = tonumber(word)
    if n then return list[n] end
    for _, sc in ipairs(list) do if sc.name:lower() == word then return sc end end
end

-- Set up a test run (GuideStudio.lua) as a scenario: its quests done, its
-- level, its paths. keepPicks leaves the run's paths as they are.
function SP.ApplyScenario(sim, sc, keepPicks)
    sim.level = tonumber(sc.level)
    sim.scenario = sc
    for _, q in ipairs(sc.done or {}) do sim.done[q] = true; sim.taken[q] = true end
    if not keepPicks then
        local G = GS()
        for _, p in ipairs(sc.paths or {}) do
            local id, c = G.FindOption(sim.guide, p)
            if id and c then sim.picks[c.group] = id end
        end
    end
    sim.idx = GS().SimFind(sim, 1)
end

-- What a scenario player would find wrong with step i: quests above their
-- level, quests they already did, quests the data says need others first.
function SP.ScenarioWarnings(sim, i)
    local out = {}
    local s = sim.guide.steps[i]
    if not s then return out end
    local q = tonumber(s.questId) or 0
    if q <= 0 then return out end
    local Q = E.GuideQuality
    local ref = Q and Q.Reference and Q:Reference(q)
    if s.action == "ACCEPT" and sim.scenario then
        for _, d in ipairs(sim.scenario.done or {}) do
            if d == q then out[#out + 1] = L["This player has done this quest already."]; break end
        end
    end
    if s.action == "ACCEPT" and ref then
        if sim.level and ref.level and ref.level > sim.level + SP.LEVEL_GAP then
            out[#out + 1] = L["Quest level %d; this player is level %d (from the quest data)."]:format(ref.level, sim.level)
        end
        local side = SP.RefSide(q)
        if side and sim.who.faction and side ~= sim.who.faction then
            out[#out + 1] = L["The quest data lists this quest for the other side."]
        end
        local missing = {}
        for _, p in ipairs(ref.pre or {}) do
            if not sim.done[p] then missing[#missing + 1] = SP.QuestName(p) end
        end
        if #missing > 0 then
            out[#out + 1] = L["The quest data says these come first and this player hasn't done them: %s."]:format(table.concat(missing, ", "))
        end
    end
    return out
end

-- Play a route through as a scenario. Returns { played, leftOut, steps,
-- warnings = { { step, text } }, routeNotes }. Saved progress isn't touched.
-- Pure apart from the quest data.
function SP.RunScenario(guide, sc)
    local G = GS()
    local sim = G.NewSim(E:CopyRouteData(guide), { faction = sc.faction, class = sc.class, race = sc.race })
    SP.ApplyScenario(sim, sc)
    local res = { played = 0, steps = #(guide.steps or {}), warnings = {}, routeNotes = {} }
    if sc.level and tonumber(guide.minLevel) and guide.minLevel > sc.level + SP.LEVEL_GAP then
        res.routeNotes[#res.routeNotes + 1] = L["The route starts at level %d; this player is level %d."]:format(guide.minLevel, sc.level)
    end
    if sc.faction and guide.faction and guide.faction ~= "Both" and guide.faction ~= sc.faction then
        res.routeNotes[#res.routeNotes + 1] = L["The route is for the other side."]
    end
    local guard = 0
    while sim.idx and guard <= res.steps do
        guard = guard + 1
        local i = sim.idx
        res.played = res.played + 1
        -- (The test run's warnings include the scenario's: see the end of this file.)
        for _, w in ipairs(G.SimWarnings(sim, i)) do res.warnings[#res.warnings + 1] = { step = i, text = w } end
        local before = sim.idx
        local after = G.SimNext(sim)
        if after and after <= before then break end
    end
    res.leftOut = G.SimLeftOut(sim)
    if res.played == 0 then res.routeNotes[#res.routeNotes + 1] = L["This player would get no step at all."] end
    return res
end

function SP.ScenarioLines(guide, list)
    local lines = { Color("ffd966", Clean(guide.title or guide.id)), " " }
    for n, sc in ipairs(list) do
        local r = SP.RunScenario(guide, sc)
        local bad = #r.warnings + #r.routeNotes
        lines[#lines + 1] = Color(bad > 0 and "ffd966" or "66ff99", L["%d. %s (%s): %d of %d steps, %d left out, %d things to look at."]
            :format(n, Clean(sc.name), SP.ScenarioText(sc), r.played, r.steps, r.leftOut, bad))
        for _, t in ipairs(r.routeNotes) do lines[#lines + 1] = "     " .. Color("ff7777", t) end
        for k, w in ipairs(r.warnings) do
            if k > 12 then
                lines[#lines + 1] = "     " .. L["...and %d more."]:format(#r.warnings - 12)
                break
            end
            lines[#lines + 1] = "     " .. L["Step %d: %s"]:format(w.step, w.text)
        end
    end
    return lines
end

-- The players a route can be checked as when you saved none: you at your
-- level, then each side, class and race the route names.
function SP.DefaultScenarios(guide)
    local G = GS()
    local me = { faction = UnitFactionGroup and E.Plain(UnitFactionGroup("player")),
        class = UnitClass and E.Plain(select(2, UnitClass("player"))), race = UnitRace and E.Plain(select(2, UnitRace("player"))) }
    local lvl = UnitLevel and E.Plain(UnitLevel("player"))
    local out = {}
    for _, id in ipairs(G.SimIdentities(guide, me)) do
        out[#out + 1] = { name = id.label, faction = id.who.faction, class = id.who.class, race = id.who.race, level = lvl, done = {}, paths = {} }
    end
    return out
end

function SP:ScenarioCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "add" then
        local sc, err = SP.ParseScenario(arg)
        if not sc then return Say(err) end
        SP.AddScenario(sc)
        return Say(L["scenario %s saved: %s."]:format(sc.name, SP.ScenarioText(sc)))
    elseif word == "delete" then
        local sc = SP.FindScenario(arg)
        if not sc then return Say(L["There's no scenario with that name."]) end
        local list = SP.Scenarios()
        for i = #list, 1, -1 do if list[i] == sc then table.remove(list, i) end end
        return Say(L["scenario deleted."])
    elseif word == "run" or word == "try" then
        local name, route = arg:match("^(%S+)%s*(.-)$")
        local guide = SP.FindRoute(route or "")
        if not guide or #(guide.steps or {}) == 0 then return Say(L["Open a route with steps in the editor first (/ag edit)."]) end
        if word == "try" then
            local sc = SP.FindScenario(name or "")
            if not sc then return Say(L["There's no scenario with that name."]) end
            local ok, err = GS():Test(guide, sc)
            if not ok and err then Say(err) end
            return
        end
        local list
        if (name or ""):lower() == "all" or not name then
            list = #SP.Scenarios() > 0 and SP.Scenarios() or SP.DefaultScenarios(guide)
        else
            local sc = SP.FindScenario(name)
            if not sc then return Say(L["There's no scenario with that name."]) end
            list = { sc }
        end
        return SP.Show("AetherGuideStudioScenarios", L["Test scenarios"], { SP.ScenarioLines(guide, list) })
    end
    local list = SP.Scenarios()
    if #list == 0 then
        Say(L["no scenarios yet. /ag studio scenario add <name>: horde, troll, mage, level 12, done 123 456, path <option>"])
        return Say(L["/ag studio scenario run all checks the draft as you and as each side, class and race it names."])
    end
    Say(L["scenarios (/ag studio scenario run <n||all> [route], try <n>, add, delete <n>):"])
    for i, sc in ipairs(list) do AetherGuide.Out(("  %d. %s: %s"):format(i, Clean(sc.name), SP.ScenarioText(sc))) end
end

---------------------------------------------------------------------------
-- 7088 Reference check
---------------------------------------------------------------------------
local function ItemName(id)
    local name
    if C_Item and C_Item.GetItemNameByID then
        local ok, n = pcall(C_Item.GetItemNameByID, id)
        name = ok and E.Plain(n)
    end
    if (type(name) ~= "string" or name == "") and GetItemInfo then
        local ok, n = pcall(GetItemInfo, id)
        name = ok and E.Plain(n)
    end
    return type(name) == "string" and name ~= "" and name or nil
end

-- The NPC data, only when it's loaded already (load says to load it).
local function NPCData(load)
    local R = E.ReferenceWorld
    if not R then return nil end
    if R.npcs == nil and load and R.Data then pcall(R.Data, R, "npcs") end
    return R.npcs
end

-- Everything a route names, checked. Returns { missing = { { kind, step,
-- id, text } }, unconfirmed = { ... }, counts = { quest, npc, item, map,
-- route } }. missing: the add-on's data or the game says it isn't there;
-- unconfirmed: nothing can say either way here (an item the game hasn't
-- sent yet, an NPC named only by text). opts.loadNPC loads the NPC data.
function SP.Inspect(guide, opts)
    opts = opts or {}
    local res = { missing = {}, unconfirmed = {}, counts = { quest = 0, npc = 0, item = 0, map = 0, route = 0 } }
    local seen = {}
    local function once(kind, id, step)
        local k = kind .. ":" .. tostring(id)
        if seen[k] then return false end
        seen[k] = true
        res.counts[kind] = res.counts[kind] + 1
        return true
    end
    local function miss(kind, step, id, text) res.missing[#res.missing + 1] = { kind = kind, step = step, id = id, text = text } end
    local function maybe(kind, step, id, text) res.unconfirmed[#res.unconfirmed + 1] = { kind = kind, step = step, id = id, text = text } end
    local ref = E.GuideQuestReference or {}
    local points = E.GuidePointReference or {}
    local npcs = NPCData(opts.loadNPC)
    local function quest(q, i)
        q = tonumber(q)
        if not q or q <= 0 or not once("quest", q, i) then return end
        if ref[q] then return end
        local t = E.QuestTitle and E:QuestTitle(q)
        if type(t) == "string" and t ~= "" then return end
        miss("quest", i, q, L["Step %d: quest %d isn't in the quest data and the game doesn't know it."]:format(i, q))
    end
    local options = {}
    for _, c in ipairs(guide.choices or {}) do for _, o in ipairs(c.options or {}) do options[o.id] = true end end
    for i, s in ipairs(guide.steps or {}) do
        quest(s.questId, i)
        for _, k in ipairs({ "pre", "excl", "eventQuests" }) do
            for _, q in ipairs(type(s[k]) == "table" and s[k] or {}) do quest(q, i) end
        end
        -- NPCs: the quest point data names who gives and takes a quest.
        local q = tonumber(s.questId) or 0
        local p = q > 0 and points[tostring(q) .. ":" .. tostring(s.action)]
        local npc = tonumber(s.npcId) or (type(p) == "table" and tonumber(p[4]))
        if npc and once("npc", npc, i) then
            if npcs then
                if not npcs[npc] then miss("npc", i, npc, L["Step %d: NPC %d isn't in the NPC data."]:format(i, npc)) end
            else
                maybe("npc", i, npc, L["Step %d: NPC %d can't be checked: the NPC data isn't loaded."]:format(i, npc))
            end
        elseif not npc and type(s.npcName) == "string" and s.npcName ~= "" and once("npc", s.npcName, i) then
            maybe("npc", i, s.npcName, L["Step %d: %s is named only by text, so it can't be checked."]:format(i, Clean(s.npcName)))
        end
        for _, k in ipairs({ "itemId", "item" }) do
            local item = tonumber(s[k])
            if item and once("item", item, i) and not ItemName(item) then
                maybe("item", i, item, L["Step %d: the game hasn't told us about item %d yet (it may not be in its cache)."]:format(i, item))
            end
        end
        local m = tonumber(s.zoneMapId)
        if m and m > 0 then
            if once("map", m, i) and C_Map and C_Map.GetMapInfo and not SP.MapName(m) then
                miss("map", i, m, L["Step %d: map %d doesn't exist in the game."]:format(i, m))
            end
        end
        -- (A step not placed at all is the editor's own "no place yet".)
        local placed = s.x ~= nil or s.y ~= nil or (tonumber(s.zoneMapId) or 0) > 0
        if E.ValidateWaypoint and placed and not E:ValidateWaypoint(s) then
            miss("map", i, m, L["Step %d: its place isn't a valid map spot."]:format(i))
        elseif m and m > 0 and tonumber(s.x) == 0 and tonumber(s.y) == 0 then
            maybe("map", i, m, L["Step %d: its place is the map's corner (0, 0), which is usually a step not placed yet."]:format(i))
        end
        for _, o in ipairs(List(s.choice)) do
            if not options[o] then miss("route", i, o, L["Step %d: the path \"%s\" isn't one of the route's paths."]:format(i, Clean(o))) end
        end
    end
    if type(guide.nextGuideId) == "string" and guide.nextGuideId ~= "" then
        res.counts.route = res.counts.route + 1
        if not E:GetGuide(guide.nextGuideId) then
            miss("route", 0, guide.nextGuideId, L["The next route, %s, isn't loaded."]:format(Clean(guide.nextGuideId)))
        end
    end
    return res
end

function SP.InspectLines(guide, res)
    res = res or SP.Inspect(guide, { loadNPC = true })
    local c = res.counts
    local lines = {
        Color("ffd966", Clean(guide.title or guide.id)),
        L["Checked: %d quests, %d NPCs, %d items, %d maps, %d routes."]:format(c.quest, c.npc, c.item, c.map, c.route),
        L["%d missing, %d can't be checked here."]:format(#res.missing, #res.unconfirmed),
        " ",
    }
    for _, m in ipairs(res.missing) do lines[#lines + 1] = Color("ff7777", m.text) end
    for _, m in ipairs(res.unconfirmed) do lines[#lines + 1] = Color("ffd966", m.text) end
    if #res.missing + #res.unconfirmed == 0 then lines[#lines + 1] = L["Everything this route names is in the data."] end
    return lines
end

-- The editor's warnings on Save get the missing references.
do
    local ED = Editor()
    if ED and ED.Problems and not ED.studioProRefs then
        ED.studioProRefs = true
        local problems = ED.Problems
        function ED:Problems()
            local out = problems(self)
            if self.work then
                local ok, res = pcall(SP.Inspect, self.work)
                if ok then
                    for i, m in ipairs(res.missing) do
                        if i > 5 then out[#out + 1] = L["...and %d more."]:format(#res.missing - 5); break end
                        out[#out + 1] = m.text
                    end
                end
            end
            return out
        end
    end
end

-- /ag datacheck guides: the check for your own routes and the current one.
do
    local A = E.EngineeringAudit
    if A and A.DataChecks and not A.studioProRefs then
        A.studioProRefs = true
        local checks = A.DataChecks
        function A:DataChecks(which)
            local out = checks(self, which == "guides" and "none" or which)
            if which == "guides" or not which then
                local ids, seen = SP.OwnIds(), {}
                local cur = E:GetActiveGuide()
                if cur then table.insert(ids, 1, cur.id) end
                local r = { problems = {}, unverified = {}, guides = 0 }
                for _, id in ipairs(ids) do
                    local g = E:GetGuide(id)
                    if g and not seen[id] then
                        seen[id] = true
                        r.guides = r.guides + 1
                        local res = SP.Inspect(g)
                        for _, m in ipairs(res.missing) do r.problems[#r.problems + 1] = id .. ": " .. m.text end
                        for _, m in ipairs(res.unconfirmed) do r.unverified[#r.unverified + 1] = id .. ": " .. m.text end
                    end
                end
                r.summary = ("%d guides"):format(r.guides)
                out[#out + 1] = { "guides", r, "unverified" }
            end
            return out
        end
    end
end

-- /ag review gets a line for the references.
do
    local RR = E.RouteReview
    if RR and RR.GuideCheck and RR.GuideLines and not RR.studioProRefs then
        RR.studioProRefs = true
        local check, lines = RR.GuideCheck, RR.GuideLines
        function RR:GuideCheck(guide, from)
            local c = check(self, guide, from)
            if c and type(guide) == "table" then
                local ok, res = pcall(SP.Inspect, guide)
                if ok then c.refs = { missing = #res.missing, unconfirmed = #res.unconfirmed } end
            end
            return c
        end
        function RR.GuideLines(c, pct)
            local out = lines(c, pct)
            if c and c.refs and (c.refs.missing + c.refs.unconfirmed) > 0 then
                out[#out + 1] = L["References: %d missing, %d can't be checked here (/ag studio refs)."]:format(c.refs.missing, c.refs.unconfirmed)
            end
            return out
        end
    end
end

---------------------------------------------------------------------------
-- 7089 Translations
---------------------------------------------------------------------------
function SP.LocaleCode(word)
    word = Trim(word):lower()
    for code in pairs(E.LOCALE_NAMES or {}) do
        if code:lower() == word and code ~= "enUS" then return code end
    end
end

function SP.Locales()
    local out = {}
    for code in pairs(E.LOCALE_NAMES or {}) do if code ~= "enUS" then out[#out + 1] = code end end
    table.sort(out)
    return out
end

local TEMPLATE_FOR = { ACCEPT = { "accept" }, TURNIN = { "turnin" }, COMPLETE = { "complete" }, HEARTH = { "hearth" }, TRAIN = { "train" } }

-- A built-in note that says exactly what the step's English note says, so
-- every language gets it without a translation. Pure apart from names.
function SP.TemplateFor(step)
    if step.noteTpl or type(step.note) ~= "string" or not E.RenderNoteTemplate then return nil end
    for _, id in ipairs(TEMPLATE_FOR[step.action] or {}) do
        local ok, text = pcall(E.RenderNoteTemplate, E, id, step, "enUS")
        if ok and text and text == step.note then return id end
    end
end

-- The translatable text of a route for one language: { { step, english,
-- text, state } }, state "done", "old" (the English changed since),
-- "missing", "auto" (a built-in note: every language has it) or
-- "template" (could use a built-in note). Pure.
function SP.TranslationItems(guide, code)
    local out = {}
    local book = type(guide["notes_" .. code]) == "table" and guide["notes_" .. code] or {}
    for i, s in ipairs(guide.steps or {}) do
        local english = type(s.note) == "string" and s.note ~= "" and s.note or nil
        if english then
            local text = (s.noteKey and book[s.noteKey]) or book[i] or s["note_" .. code]
            text = type(text) == "string" and text ~= "" and text or nil
            local state
            if text then
                local src = s["note_" .. code .. "_src"]
                state = (src and src ~= Checksum(english)) and "old" or "done"
            elseif s.noteTpl then state = "auto"
            elseif SP.TemplateFor(s) then state = "template"
            else state = "missing" end
            out[#out + 1] = { step = i, english = english, text = text, state = state }
        elseif s.noteTpl then
            out[#out + 1] = { step = i, english = "", state = "auto" }
        end
    end
    return out
end

function SP.TranslationCounts(guide, code)
    local c = { total = 0, done = 0, old = 0, missing = 0, auto = 0, template = 0 }
    for _, it in ipairs(SP.TranslationItems(guide, code)) do
        c.total = c.total + 1
        c[it.state] = c[it.state] + 1
    end
    return c
end

-- Write a translation of step i's note on the step, with a check of the
-- English it was made from (so a later change shows as out of date).
function SP.SetTranslation(guide, i, code, text)
    local s = guide.steps and guide.steps[tonumber(i) or 0]
    if not s then return false, L["There's no step with that number."] end
    if type(s.note) ~= "string" or s.note == "" then return false, L["That step has no note to translate."] end
    text = Trim(text):gsub("[\r\n]+", " ")
    if text == "" then
        s["note_" .. code], s["note_" .. code .. "_src"] = nil, nil
    else
        s["note_" .. code], s["note_" .. code .. "_src"] = text, Checksum(s.note)
    end
    local book = guide["notes_" .. code]
    if type(book) == "table" then book[s.noteKey or i] = nil; book[i] = nil end
    return true
end

-- Steps whose note matches a built-in note get it (the English note stays).
function SP.UseTemplates(guide)
    local n = 0
    for _, s in ipairs(guide.steps or {}) do
        local id = SP.TemplateFor(s)
        if id then s.noteTpl = id; n = n + 1 end
    end
    return n
end

function SP.TranslationLines(guide, code)
    local lines = { Color("ffd966", Clean(guide.title or guide.id)) }
    if not code then
        lines[#lines + 1] = L["Step notes with a translation, by language:"]
        for _, c in ipairs(SP.Locales()) do
            local n = SP.TranslationCounts(guide, c)
            lines[#lines + 1] = L["%s (%s): %d of %d done, %d out of date, %d built-in, %d could use a built-in note."]
                :format(E.LOCALE_NAMES[c], c, n.done, n.total, n.old, n.auto, n.template)
        end
        return lines
    end
    local n = SP.TranslationCounts(guide, code)
    lines[#lines + 1] = L["%s (%s): %d of %d done, %d out of date, %d built-in, %d could use a built-in note."]
        :format(E.LOCALE_NAMES[code], code, n.done, n.total, n.old, n.auto, n.template)
    lines[#lines + 1] = " "
    for _, it in ipairs(SP.TranslationItems(guide, code)) do
        if it.state == "missing" then
            lines[#lines + 1] = Color("ff7777", L["Step %d, to translate: %s"]:format(it.step, Clean(it.english)))
        elseif it.state == "old" then
            lines[#lines + 1] = Color("ffd966", L["Step %d, out of date: %s"]:format(it.step, Clean(it.english)))
        elseif it.state == "template" then
            lines[#lines + 1] = Color("66d9ff", L["Step %d, can use a built-in note: %s"]:format(it.step, Clean(it.english)))
        end
    end
    lines[#lines + 1] = " "
    lines[#lines + 1] = L["/ag studio translate %s <step> <text> sets one; sheet gives a list to copy for a translator."]:format(code)
    return lines
end

-- A sheet for a translator: one line a note, step, English, translation.
function SP.TranslationSheet(guide, code)
    local out = { ("# %s %s"):format(Clean(guide.id), code) }
    for _, it in ipairs(SP.TranslationItems(guide, code)) do
        if it.english ~= "" then
            out[#out + 1] = ("%d\t%s\t%s"):format(it.step, Clean(it.english), Clean(it.text or ""))
        end
    end
    return table.concat(out, "\n")
end

function SP:TranslateCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    local ED = Editor()
    local guide = ED and ED.work or E:GetActiveGuide()
    if not guide then return Say(L["Open a route in the editor or pick one first."]) end
    if (word or ""):lower() == "templates" then
        if not (ED and ED.work == guide) then return Say(L["Open the route in the editor to change it (/ag edit)."]) end
        local n = SP.UseTemplates(guide)
        ED.dirty = true
        return Say(L["%d notes now use a built-in note every language has."]:format(n))
    end
    if word == "" then return SP.Show("AetherGuideStudioTranslate", L["Translations"], { SP.TranslationLines(guide) }) end
    local code = SP.LocaleCode(word)
    if not code then return Say(L["Languages: %s."]:format(table.concat(SP.Locales(), ", "))) end
    local sub, more = arg:match("^(%S*)%s*(.-)$")
    if sub == "" then return SP.Show("AetherGuideStudioTranslate", L["Translations"], { SP.TranslationLines(guide, code) }) end
    if sub:lower() == "sheet" then
        if E.OpenCopyText then E.OpenCopyText(L["Translation sheet"], SP.TranslationSheet(guide, code)) end
        return
    end
    if not (ED and ED.work == guide) then return Say(L["Open the route in the editor to change it (/ag edit)."]) end
    local step, text = tonumber(sub), more
    if sub:lower() == "clear" then step, text = tonumber(more), "" end
    if not step then return Say(L["/ag studio translate %s <step> <text>"]:format(code)) end
    local ok, err = SP.SetTranslation(guide, step, code, text)
    if not ok then return Say(err) end
    ED.dirty = true
    if ED.Refresh then pcall(ED.Refresh) end
    Say(text == "" and L["translation removed."] or L["translation set. Save the route to keep it."])
end

---------------------------------------------------------------------------
-- 7090 Publishing
---------------------------------------------------------------------------
SP.BLOCKING = { self = true, cycle = true, later = true, endless = true, nextLoop = true }

function SP.Published()
    local s = SP.Store()
    if type(s.published) ~= "table" then s.published = {} end
    return s.published
end

-- The content check of a route: its share text read back, without the
-- publishing details, as one fingerprint. nil when the route isn't valid.
-- 9.0 (9299): a community route kept under its own id (CommunityContent.lua)
-- is checked as the text its author shared: its first id, without the note
-- of where it came from.
function SP.ContentHash(guide)
    local copy = E:CopyRouteData(guide)
    copy.publish = nil
    if type(copy.source) == "table" then
        if type(copy.source.id) == "string" and copy.source.id ~= "" then copy.id = copy.source.id end
        copy.source = nil
    end
    local text = E:ExportGuideToString(copy)
    if not text then return nil end
    local parsed = E:ParseGuideString(text)
    if not parsed then return nil end
    parsed.publish = nil
    return E:StepContentFingerprint(parsed)
end

-- Is a route fit to publish? Returns blockers and warnings (lists of text).
function SP.PublishCheck(guide)
    local blockers, warnings = {}, {}
    if guide.protected then blockers[#blockers + 1] = L["This route is protected and can't be shared."] return blockers, warnings end
    local copy = E:CopyRouteData(guide)
    copy.publish = nil
    local valid, err = E:ValidateRouteData(copy)
    if not valid then blockers[#blockers + 1] = L["The route doesn't read back: %s"]:format(Clean(err)) end
    local G = GS()
    if G and G.RouteIssues and valid then
        for _, p in ipairs(G.RouteIssues(copy)) do
            if SP.BLOCKING[p.kind] then blockers[#blockers + 1] = p.text else warnings[#warnings + 1] = p.text end
        end
    end
    local res = SP.Inspect(copy)
    for _, m in ipairs(res.missing) do
        if m.kind == "map" or m.kind == "route" then blockers[#blockers + 1] = m.text else warnings[#warnings + 1] = m.text end
    end
    -- 9.0 (9107): percent and 0-1 coordinates mixed up; a sure one blocks.
    local GR = E.GuideReliability
    if GR and GR.CoordUnitIssues then
        for _, f in ipairs(GR.CoordUnitIssues(copy)) do
            if f.severity >= 3 then blockers[#blockers + 1] = f.text elseif f.severity == 2 then warnings[#warnings + 1] = f.text end
        end
    end
    return blockers, warnings, res
end

local function Origin(guide)
    if type(guide.publish) == "table" and type(guide.publish.origin) == "string" then return guide.publish.origin end
    if type(AetherGuideDB) == "table" and type(AetherGuideDB.recordedGuides) == "table" and AetherGuideDB.recordedGuides[guide.id] ~= nil then
        return "recorded"
    end
    if SP.IsOwn(guide.id) then return "made" end
    if guide.pack then return "pack:" .. tostring(guide.pack) end
    return "loaded"
end

-- Make the published copy of a route. Returns { text, meta, warnings,
-- unchanged } or nil and the blockers. Never sends anything: the text is
-- for the player to copy. Saves the revision for the route.
SP.PUBLISH_EXTRAS = SP.PUBLISH_EXTRAS or {}
function SP.Publish(guide, now)
    -- 9.0 (9299): a community route you kept under its own id is published
    -- as yours, under that id; the note of where it came from goes into
    -- basedOn below.
    local source = type(guide.source) == "table" and guide.source or nil
    if source then guide = E:CopyRouteData(guide); guide.source = nil end
    local blockers, warnings, refs = SP.PublishCheck(guide)
    if #blockers > 0 then return nil, blockers end
    local hash = SP.ContentHash(guide)
    if not hash then return nil, { L["The route doesn't read back."] } end
    local store = SP.Published()
    local rec = type(store[guide.id]) == "table" and store[guide.id] or nil
    local prior = type(guide.publish) == "table" and guide.publish or nil
    local last = math.max(rec and tonumber(rec.revision) or 0, prior and tonumber(prior.revision) or 0)
    local lastHash = (rec and rec.revision == last and rec.hash) or (prior and prior.revision == last and prior.hash) or nil
    local unchanged = lastHash == hash and last > 0
    local revision = unchanged and last or (last + 1)
    now = now or SP.Now()
    local author = SP.Store().author
    local meta = {
        format = 1, revision = revision, date = now, hash = hash,
        author = type(author) == "string" and author ~= "" and author or nil,
        engine = E.PRODUCT_VERSION, origin = Origin(guide),
        checks = { steps = #guide.steps, quests = refs.counts.quest, warnings = #warnings, unconfirmed = #refs.unconfirmed },
        history = {},
    }
    -- Where it came from: someone else's published route stays named.
    -- (No record of publishing it here: it was published by someone else.)
    if prior and not rec then
        meta.basedOn = { id = guide.id, revision = prior.revision, author = prior.author, hash = prior.hash }
    elseif prior and type(prior.basedOn) == "table" then
        meta.basedOn = prior.basedOn
    end
    for _, h in ipairs(prior and type(prior.history) == "table" and prior.history or {}) do
        if type(h) == "table" and tonumber(h.revision) and h.revision < revision then meta.history[#meta.history + 1] = h end
    end
    -- What changed since the revision before.
    local changes
    local G = GS()
    if not unchanged and rec and type(rec.text) == "string" and G and G.Diff then
        local old = E:ParseGuideString(rec.text)
        if old then
            local _, c = G.Diff(old, guide)
            changes = L["%d steps changed, %d added, %d gone"]:format(c.changed, c.added, c.gone)
        end
    end
    meta.changes = unchanged and (prior and prior.changes) or changes
    if not unchanged then
        meta.history[#meta.history + 1] = { revision = revision, date = now, author = meta.author, hash = hash, changes = changes }
    end
    while #meta.history > SP.MAX_HISTORY do table.remove(meta.history, 1) end
    if source and type(meta.basedOn) == "table" and meta.basedOn.id == guide.id then meta.basedOn.id = source.id end
    -- 9.0 (9291, 9292): what else goes with it (compatibility, attribution).
    for _, extra in ipairs(SP.PUBLISH_EXTRAS) do
        local ok, more = pcall(extra, meta, guide, prior)
        if ok and type(more) == "table" then for _, w in ipairs(more) do warnings[#warnings + 1] = w end end
    end
    local copy = E:CopyRouteData(guide)
    copy.publish = meta
    local text, err = E:ExportGuideToString(copy)
    if not text then return nil, { Clean(err) } end
    store[guide.id] = { revision = revision, at = now, hash = hash, text = #text <= SP.MAX_PUBLISH_TEXT and text or nil }
    -- Too many routes kept: the one published longest ago goes.
    local n, oldest, oldestAt = 0, nil, nil
    for id, r in pairs(store) do
        n = n + 1
        local at = type(r) == "table" and tonumber(r.at) or 0
        if id ~= guide.id and (not oldestAt or at < oldestAt) then oldest, oldestAt = id, at end
    end
    if n > SP.MAX_PUBLISHED and oldest then store[oldest] = nil end
    return { text = text, meta = meta, warnings = warnings, unchanged = unchanged, guide = copy }
end

-- What a published route says about itself, and whether its content is
-- still what was published. raw: its share text when there is one.
function SP.Verify(guide, raw)
    local meta = type(guide) == "table" and guide.publish
    if type(meta) ~= "table" then return nil end
    local g = guide
    if type(raw) == "string" then g = E:ParseGuideString(raw) or guide end
    local hash = SP.ContentHash(g)
    return { revision = tonumber(meta.revision), author = meta.author, date = tonumber(meta.date), origin = meta.origin,
        basedOn = meta.basedOn, matches = hash ~= nil and hash == meta.hash, history = meta.history }
end

-- Lines about a route's publishing for the route summary.
function SP.PublishLines(guide)
    local out = {}
    local own = SP.IsOwn(guide.id) and type(AetherGuideDB) == "table" and AetherGuideDB.importedGuides and AetherGuideDB.importedGuides[guide.id]
    local v = SP.Verify(guide, type(own) == "string" and own or nil)
    if not v then return out end
    local G = GS()
    local when = G and G.When and G.When(v.date) or tostring(v.date or "?")
    if v.author then
        out[#out + 1] = L["Published: revision %d by %s, %s."]:format(v.revision or 0, Clean(v.author), when)
    else
        out[#out + 1] = L["Published: revision %d, %s."]:format(v.revision or 0, when)
    end
    if type(v.basedOn) == "table" then
        out[#out + 1] = L["Based on revision %s of %s by %s."]:format(tostring(v.basedOn.revision or "?"), Clean(v.basedOn.id or "?"), Clean(v.basedOn.author or L["someone"]))
    end
    out[#out + 1] = v.matches and L["Its content is what was published."] or L["It was changed after it was published."]
    return out
end

function SP:PublishCommand(arg)
    local ED = Editor()
    local guide, isDraft = SP.FindRoute(arg)
    if not guide then return Say(L["That route isn't loaded."]) end
    if isDraft and ED.dirty then return Say(L["Save the route first: only saved routes are published."]) end
    if isDraft and ED.originalId then guide = E:GetGuide(ED.originalId) or guide end
    local res, blockers = SP.Publish(guide)
    if not res then
        Say(L["not published yet. Fix these first:"])
        for i, b in ipairs(blockers) do
            if i > 8 then AetherGuide.Out("  " .. L["...and %d more."]:format(#blockers - 8)); break end
            AetherGuide.Out("  " .. b)
        end
        return
    end
    -- Your own route keeps its revision, so the next one counts on.
    if SP.IsOwn(guide.id) and not res.unchanged then SP.SaveOwn(res.guide) end
    if res.unchanged then Say(L["unchanged since revision %d: here is its text again."]:format(res.meta.revision))
    else Say(L["revision %d is ready to copy. Nothing is sent anywhere: share the text where you like."]:format(res.meta.revision)) end
    if #res.warnings > 0 then Say(L["%d things to look at (they don't stop publishing): /ag studio refs and /ag tryroute check."]:format(#res.warnings)) end
    if not SP.Store().author then Say(L["/ag studio author <name> puts your name on what you publish."]) end
    if E.OpenCopyText then E.OpenCopyText(L["Published route: %s"]:format(Clean(guide.title)), res.text) end
end

-- An imported route that was published says what it is.
do
    local import = E.ImportGuideString
    if import and not E.studioProImport then
        E.studioProImport = true
        function E:ImportGuideString(raw, persist)
            local ok, res = import(self, raw, persist)
            if ok and persist and type(res) == "table" and type(res.publish) == "table" then
                local v = SP.Verify(res, raw)
                if v then
                    local who = v.author and Clean(v.author) or L["someone"]
                    Say(L["this route was published: revision %d by %s."]:format(v.revision or 0, who))
                    if not v.matches then Say(L["Its content was changed after it was published."]) end
                end
            end
            return ok, res
        end
    end
end

---------------------------------------------------------------------------
-- Knowledge: routes, for universal search and the Knowledge Center
---------------------------------------------------------------------------
if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("guide", {
        search = function(query, limit)
            local out = {}
            local words = {}
            for w in tostring(query):lower():gmatch("%S+") do words[#words + 1] = w end
            for id, g in pairs(E:GetAllGuides() or {}) do
                local hay = (tostring(g.title or "") .. " " .. tostring(id) .. " " .. tostring(g.category or "")):lower()
                local all = #words > 0
                for _, w in ipairs(words) do if not hay:find(w, 1, true) then all = false; break end end
                if all then
                    local levels = (g.minLevel and g.maxLevel) and (" " .. L["levels %d-%d"]:format(g.minLevel, g.maxLevel)) or ""
                    out[#out + 1] = { kind = "guide", id = id, title = Clean(g.title or id),
                        detail = Clean(g.category or "") .. levels .. (SP.IsOwn(id) and (" " .. L["(yours)"]) or ""),
                        command = "/ag studio doc " .. id }
                end
            end
            table.sort(out, function(a, b) return a.title < b.title end)
            for i = #out, (tonumber(limit) or 20) + 1, -1 do out[i] = nil end
            return out
        end,
        inspect = function(id)
            local g = E:GetGuide(id)
            return g and SP.Document(g) or nil
        end,
    })
end

---------------------------------------------------------------------------
-- /ag studio
---------------------------------------------------------------------------
SP.HELP = {
    L["/ag studio chain: quest chains of the draft (link, unlink, fill, add)"],
    L["/ag studio batch: change several of your routes at once"],
    L["/ag studio template: start a route from a template, or save one"],
    L["/ag studio merge <route> to <route>: one route from two"],
    L["/ag studio diff [<route> to <route> || version <n>]: side by side"],
    L["/ag studio doc [route]: a readable summary to copy"],
    L["/ag studio scenario: test the route as other players"],
    L["/ag studio refs [route]: quests, NPCs, items and maps it names"],
    L["/ag studio translate [language]: its notes in other languages"],
    L["/ag studio publish [route]: checked share text with its revision"],
    L["/ag studio author <name>: your name on what you publish; clear deletes the studio's saved data"],
}

function SP:Command(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "chain" or word == "chains" then return SP:ChainCommand(arg)
    elseif word == "batch" then return SP:BatchCommand(arg)
    elseif word == "template" or word == "templates" then return SP:TemplateCommand(arg)
    elseif word == "merge" then return SP:MergeCommand(arg)
    elseif word == "diff" then
        local a, b = SP.DiffPair(arg)
        if not a then return Say(b) end
        return SP:ShowDiffView(a, b)
    elseif word == "doc" or word == "summary" then
        local g = SP.FindRoute(arg)
        if not g then return Say(L["That route isn't loaded."]) end
        return SP:ShowDoc(g)
    elseif word == "scenario" or word == "scenarios" then return SP:ScenarioCommand(arg)
    elseif word == "refs" then
        local g = SP.FindRoute(arg)
        if not g then return Say(L["That route isn't loaded."]) end
        return SP.Show("AetherGuideStudioRefs", L["What the route names"], { SP.InspectLines(g) })
    elseif word == "translate" then return SP:TranslateCommand(arg)
    elseif word == "publish" then return SP:PublishCommand(arg)
    elseif word == "clear" then
        if type(AetherGuideDB) == "table" then AetherGuideDB.studioPro = nil end
        SP.merge = nil
        return Say(L["the studio's saved batch, templates, scenarios, published revisions and author name are deleted. Your routes are kept."])
    elseif word == "author" then
        local name = Trim(arg):gsub("|", "/")
        if name == "" or name:lower() == "none" then
            SP.Store().author = nil
            return Say(L["no author name on what you publish."])
        end
        SP.Store().author = name:sub(1, 48)
        return Say(L["what you publish says it's by %s."]:format(SP.Store().author))
    end
    Say(L["route studio tools:"])
    for _, line in ipairs(SP.HELP) do AetherGuide.Out("  " .. line) end
end

E:RegisterSlash("studio", function(rest) if not (E.StudioDesk and E.StudioDesk:Command(rest)) then SP:Command(rest) end end,
    L["route studio: quest chains, batch edit, templates, merge, differences, summaries, test scenarios, reference check, translations and publishing"])

-- The test run reads scenarios through this (GuideStudio.lua).
do
    local G = GS()
    if G then
        G.ApplyScenario = SP.ApplyScenario
        if G.SimWarnings and not G.studioProWarnings then
            G.studioProWarnings = true
            local warnings = G.SimWarnings
            function G.SimWarnings(sim, i)
                local out = warnings(sim, i)
                if sim.scenario then
                    local extra = SP.ScenarioWarnings(sim, i)
                    -- "Done already" replaces the test run's "handed in earlier".
                    if #extra > 0 and extra[1] == L["This player has done this quest already."] then
                        for k = #out, 1, -1 do
                            if out[k] == L["This quest was already handed in earlier in the route."] then table.remove(out, k) end
                        end
                    end
                    for _, w in ipairs(extra) do out[#out + 1] = w end
                end
                return out
            end
        end
    end
end

---------------------------------------------------------------------------
-- Dashboard: Route studio
---------------------------------------------------------------------------
SP.ICON = "Interface\\Icons\\INV_Misc_Note_02"
local hashCache = {}
function SP.Items()
    local out = {}
    local m = SP.merge
    if m then
        local open = 0
        for _, c in ipairs(m.conflicts) do if not c.settled then open = open + 1 end end
        out[#out + 1] = { icon = SP.ICON, text = L["Merge: %d conflicts to settle"]:format(open),
            tip = function() return Clean(m.guide.title), { { text = L["Click to see the conflicts."], color = "muted" } } end,
            click = function() SP:ShowMerge() end }
    end
    local batch = SP.Batch()
    if #batch > 0 then
        out[#out + 1] = { icon = SP.ICON, text = L["Batch: %d routes picked"]:format(#batch),
            tip = function() return L["Batch edit"], { { text = L["/ag studio batch preview <change> shows what would change."], color = "muted" } } end,
            click = function() SP:BatchCommand("") end }
    end
    -- Your published routes that changed since.
    local imported = type(AetherGuideDB) == "table" and AetherGuideDB.importedGuides or {}
    for id, rec in pairs(SP.Published()) do
        if #out >= 5 then break end
        local text = imported[id]
        if type(rec) == "table" and type(text) == "string" then
            -- The check is worked out once per saved text.
            local c = hashCache[id]
            if not c or c.text ~= text then
                local g = E:ParseGuideString(text)
                c = { text = text, hash = g and SP.ContentHash(g), title = g and g.title }
                hashCache[id] = c
            end
            if c.hash and c.hash ~= rec.hash then
                local live = E:GetGuide(id) or c
                out[#out + 1] = { icon = SP.ICON, text = L["Changed since revision %d: %s"]:format(tonumber(rec.revision) or 0, Clean(live.title)),
                    tip = function() return Clean(live.title), { { text = L["Click to publish the next revision."], color = "muted" } } end,
                    click = function() SP:PublishCommand(id) end }
            end
        end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "studioPro", order = 76, head = L["Route studio"], items = SP.Items })
end
