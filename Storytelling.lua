-- AetherGuide/Storytelling.lua
-- 8.3 Aether Lore and Storytelling, built on the world lore encyclopedia
-- (Lore.lua), the zone stories (ZoneStories.lua), the quest story summaries
-- (QuestStories.lua), the chronicle (Chronicle.lua) and the guide drafts
-- (GuideGenerator.lua). Nothing here ships the game's quest text: the
-- stories are the Explorer pack's story chains (their short intros are the
-- pack's own words), and any quest text shown is what this player's own game
-- showed them and they chose to keep (Lore.lua's "Keep the quest stories you
-- read", QuestStories.lua's "Keep quest stories"; both off by default).
--
--   Story timeline (8201)        /ag lore timeline [mine]: every story chain
--                                for your side in the order a character meets
--                                them (by level), done, going or ahead, with
--                                the day you finished it when your chronicle
--                                kept it; "mine" lists them in the order you
--                                finished them.
--   Who's who (8202)             /ag lore who [name]: an NPC's place in the
--                                stories, only from who gives and takes which
--                                quest in the add-on's data (route notes and
--                                the NPC reference data): who they send you
--                                to, who sends you to them, which stories.
--                                With no name: your target.
--   Faction backgrounds (8203)   /ag lore faction [name]: a short background
--                                in our own words (FactionLore.lua), your
--                                standing and the documented quests.
--   Story-first route (8204)     /ag lore campaign [route] (also /ag studio
--                                gen story [route]): a draft of a route with
--                                each quest chain kept together, so a story
--                                is told start to end before the next one,
--                                at the cost of more walking. A chain waits
--                                when its next quest needs a higher level.
--   Regional recap (8206)        /ag lore recap [region or zone]: the stories
--                                you finished, region by region.
--   Story previews (8207)        /ag lore preview [zone] [hidden||themes||opening||full]:
--                                the stories coming up for your level, told
--                                only as far as "Story previews" allows.
--   Quest story archive (8208)   /ag lore archive [page||words||story]: the
--                                quest text your game showed you and you kept,
--                                from both keepers, newest first, searchable.
-- Lore tours and story places (8205, 8209) are in StoryPlaces.lua, the
-- storybook (8210) in Storybook.lua. Home section "Your story" (order 98).
-- Nothing is saved here.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local LO = E.Lore
if not LO then return end

local ST = {}
E.Storytelling = ST

ST.PREVIEW_AHEAD = 5     -- levels over you a preview looks
ST.PREVIEW_MAX = 6       -- stories a preview shows
ST.ARCHIVE_PAGE = 4      -- kept stories a page
ST.ARCHIVE_TEXT = 600    -- letters of a kept story shown
ST.RELATIONS = 6         -- names listed on each side
ST.NAME_MAX = 40         -- longest NPC name read from a route note
ST.MODES = { hidden = true, themes = true, opening = true, full = true }

E:RegisterSetting({
    key = "storyPreview", section = "quests", default = "themes",
    label = L["Story previews"],
    tooltip = L["How much /ag lore preview tells of stories you haven't started. Hidden: only where, levels and length. Themes: the name and what it's about in a word or two. Opening: its first line. Full: its whole introduction."],
    choices = { { value = "hidden", label = L["Hidden"] }, { value = "themes", label = L["Themes"] },
        { value = "opening", label = L["Opening"] }, { value = "full", label = L["Full"] } },
})

local function P(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function ZoneName(map) return (E.Discovery and E.Discovery.ZoneName(map)) or ("#" .. tostring(map)) end
local function QuestName(q) return (E.QuestTitle and E:QuestTitle(q)) or ("#" .. tostring(q)) end
local function Level() return tonumber(P(UnitLevel and UnitLevel("player"))) or 1 end
local function DateOf(t) return E.Dates and E.Dates:Date(t, true) or tostring(t) end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end
local function Lower(s) return tostring(s or ""):lower() end

---------------------------------------------------------------------------
-- The stories, with their levels
---------------------------------------------------------------------------
-- The zone stories' chains, each with lo and hi (the story guide's levels).
function ST:Chains()
    local ZS = E.ZoneStories
    local list = ZS and ZS:Chains() or LO:Chains()
    for _, c in ipairs(list) do
        if c.lo == nil then
            local g = E.GetGuide and E:GetGuide(c.id)
            c.lo = g and tonumber(g.minLevel) or false
            c.hi = g and tonumber(g.maxLevel) or false
        end
    end
    return list
end

function ST.State(c)
    if #c.quests > 0 and c.done >= #c.quests then return "done" end
    if c.done > 0 then return "going" end
    return "ahead"
end

-- The day each story was finished, from the chronicle's "story" entries:
-- { [chain id] = time }. Pure.
function ST.FinishedTimes(entries, chains)
    local out = {}
    for _, e in ipairs(entries or {}) do
        if e.k == "story" and type(e.text) == "string" then
            for _, c in ipairs(chains) do
                if not out[c.id] and e.text:find(c.title, 1, true) then out[c.id] = e.at end
            end
        end
    end
    return out
end

function ST:Finished(chains)
    local CR = E.Chronicle
    local ok, entries = pcall(function() return CR and CR:Gather() or {} end)
    return ST.FinishedTimes(ok and entries or {}, chains)
end

-- Find a story by (part of) its title. Pure on the list.
function ST.FindChain(chains, text)
    text = Lower(text):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    for _, c in ipairs(chains) do if Lower(c.title) == text then return c end end
    for _, c in ipairs(chains) do if Lower(c.title):find(text, 1, true) then return c end end
    return nil
end

---------------------------------------------------------------------------
-- 8201 Story timeline (pure parts first)
---------------------------------------------------------------------------
-- The stories in the order a character meets them: by level, then title.
function ST.Timeline(chains)
    local out = {}
    for _, c in ipairs(chains) do if #c.quests > 0 then out[#out + 1] = c end end
    table.sort(out, function(a, b)
        local la, lb = a.lo or 999, b.lo or 999
        if la ~= lb then return la < lb end
        local ha, hb = a.hi or 999, b.hi or 999
        if ha ~= hb then return ha < hb end
        return a.title < b.title
    end)
    return out
end

-- The stories you finished, in the order you finished them (those whose day
-- isn't kept come last). Pure.
function ST.MyTimeline(chains, finished)
    local out = {}
    for _, c in ipairs(chains) do if ST.State(c) == "done" then out[#out + 1] = c end end
    table.sort(out, function(a, b)
        local ta, tb = finished[a.id], finished[b.id]
        if ta and tb and ta ~= tb then return ta < tb end
        if (ta ~= nil) ~= (tb ~= nil) then return ta ~= nil end
        return a.title < b.title
    end)
    return out
end

local function Levels(c)
    if c.lo and c.hi and c.hi ~= c.lo then return (L["levels %d-%d"]):format(c.lo, c.hi) end
    if c.lo then return (L["level %d"]):format(c.lo) end
    return L["any level"]
end

function ST.TimelineLine(c, finished)
    local where = c.map and ZoneName(c.map) or L["somewhere"]
    local state = ST.State(c)
    local tail
    if state == "done" then
        tail = finished and finished[c.id] and (L["finished %s"]):format(DateOf(finished[c.id])) or L["finished"]
    elseif state == "going" then
        tail = (L["%d of %d quests"]):format(c.done, #c.quests)
    else
        tail = (L["ahead, %d quests"]):format(#c.quests)
    end
    return ("%s (%s, %s): %s"):format(c.title, where, Levels(c), tail)
end

-- Lines: a heading for each ten levels, "you are here" where you are. Pure
-- but for zone names and dates.
function ST.TimelineLines(list, finished, level)
    local out, band, here = {}, nil, false
    for _, c in ipairs(list) do
        local b = c.lo and math.floor(c.lo / 10) or 99
        if b ~= band then
            band = b
            out[#out + 1] = b == 99 and L["Any level:"] or (L["Levels %d-%d:"]):format(math.max(1, b * 10), b * 10 + 9)
        end
        if not here and level and c.lo and c.lo > level then
            out[#out + 1] = "  " .. (L["-- you are here (level %d) --"]):format(level)
            here = true
        end
        out[#out + 1] = "  " .. ST.TimelineLine(c, finished)
    end
    return out
end

function ST:ShowTimeline(arg)
    local chains = self:Chains()
    if #chains == 0 then Say(L["No story chains known. They come with the Explorer and achievements pack."]); return end
    local finished = self:Finished(chains)
    if Lower(arg) == "mine" then
        local list = ST.MyTimeline(chains, finished)
        if #list == 0 then Say(L["You haven't finished a story yet. /ag lore timeline shows them all."]); return end
        Say((L["The stories you finished, in order (%d):"]):format(#list))
        for i, c in ipairs(list) do AetherGuide.Out(("  %d. %s"):format(i, ST.TimelineLine(c, finished))) end
        return
    end
    local list = ST.Timeline(chains)
    local done = 0
    for _, c in ipairs(list) do if ST.State(c) == "done" then done = done + 1 end end
    Say((L["Story timeline for your side: %d of %d finished."]):format(done, #list))
    for _, l in ipairs(ST.TimelineLines(list, finished, Level())) do AetherGuide.Out(l) end
    AetherGuide.Out("  " .. L["/ag lore timeline mine: the ones you finished, in the order you did."])
end

---------------------------------------------------------------------------
-- 8207 Story previews (pure parts first)
---------------------------------------------------------------------------
-- Themes, in our words, from words in a story's intro. A word ending in *
-- matches any word it starts.
ST.THEMES = {
    { label = L["the undead"], words = { "undead", "scourge", "plague*", "ghoul*", "lich", "necroman*", "forsaken" } },
    { label = L["ghosts"], words = { "ghost*", "haunt*", "spirit*", "spectral" } },
    { label = L["a curse"], words = { "curse*" } },
    { label = L["betrayal"], words = { "betray*", "traitor*", "treacher*" } },
    { label = L["war"], words = { "war", "wars", "army", "armies", "invasion", "invade*", "siege", "battle*" } },
    { label = L["someone lost"], words = { "missing", "lost", "vanish*", "disappear*" } },
    { label = L["revenge"], words = { "reveng*", "vengeance", "avenge*" } },
    { label = L["a mystery"], words = { "myster*", "riddle*", "secret*", "strange" } },
    { label = L["dragons"], words = { "dragon*", "drake*", "whelp*" } },
    { label = L["demons"], words = { "demon*", "legion", "satyr*", "warlock*" } },
    { label = L["a land gone sick"], words = { "corrupt*", "poison*", "taint*", "blight*" } },
    { label = L["old magic"], words = { "arcane", "magic*", "sorcer*", "highborne", "artifact*" } },
    { label = L["outlaws"], words = { "bandit*", "thief", "thieves", "outlaw*", "pirate*", "brotherhood" } },
    { label = L["family"], words = { "brother", "sister", "father", "mother", "son", "daughter", "wife", "husband", "family" } },
    { label = L["the elements"], words = { "elemental*", "ragnaros", "fire lord*" } },
    { label = L["ancient ruins"], words = { "ruin*", "ancient", "titan*", "tomb*" } },
}
ST.THEMES_MAX = 3

local function HasWord(text, w)
    if w:sub(-1) == "*" then
        return text:find("%f[%a]" .. w:sub(1, -2)) ~= nil
    end
    return text:find("%f[%a]" .. w .. "%f[%A]") ~= nil
end

-- Up to ST.THEMES_MAX theme labels for a text. Pure.
function ST.Themes(text)
    text = " " .. Lower(text) .. " "
    local out = {}
    for _, t in ipairs(ST.THEMES) do
        for _, w in ipairs(t.words) do
            if HasWord(text, w) then out[#out + 1] = t.label; break end
        end
        if #out >= ST.THEMES_MAX then break end
    end
    return out
end

local function FirstSentence(text)
    local QS = E.QuestStories
    if QS and QS.Sentences then
        local list = QS.Sentences(text)
        return list[1]
    end
    return text and (text:match("^(.-[%.!%?])%s") or text) or nil
end

-- What's coming: stories not started yet, from level - 2 up to level +
-- ahead (or in one zone, at any level), lowest first. Pure.
function ST.Upcoming(chains, level, map, ahead)
    ahead = ahead or ST.PREVIEW_AHEAD
    local out = {}
    for _, c in ipairs(ST.Timeline(chains)) do
        if ST.State(c) == "ahead" then
            local fits
            if map then fits = c.map == map
            else fits = not c.lo or (c.lo <= level + ahead and (c.hi or c.lo) >= level - 2) end
            if fits then out[#out + 1] = c end
        end
    end
    return out
end

-- A preview's lines for one story at a spoiler mode. Pure but for zone names.
function ST.PreviewLines(c, mode)
    local where = c.map and ZoneName(c.map) or L["somewhere"]
    if mode == "hidden" then
        return { (L["A story in %s (%s, %d quests)."]):format(where, Levels(c), #c.quests) }
    end
    local out = { (L["%s (%s, %s, %d quests)."]):format(c.title, where, Levels(c), #c.quests) }
    if mode == "themes" then
        local th = ST.Themes((c.intro or "") .. " " .. c.title)
        out[#out + 1] = #th > 0 and (L["About: %s."]):format(table.concat(th, ", ")) or L["About: no themes we can name without telling it."]
    elseif mode == "opening" then
        local first = c.intro and FirstSentence(c.intro)
        if first then out[#out + 1] = first end
    elseif mode == "full" and c.intro then
        out[#out + 1] = c.intro
    end
    return out
end

function ST:ShowPreview(arg)
    local mode = E:GetSetting("storyPreview")
    local rest = {}
    for w in tostring(arg or ""):gmatch("%S+") do
        if ST.MODES[w:lower()] then mode = w:lower() else rest[#rest + 1] = w end
    end
    if not ST.MODES[mode] then mode = "themes" end
    local map
    if #rest > 0 then
        map = E.Discovery and E.Discovery:FindZone(table.concat(rest, " "))
        if not map then Say(L["No zone by that name."]); return end
    end
    local chains = self:Chains()
    if #chains == 0 then Say(L["No story chains known. They come with the Explorer and achievements pack."]); return end
    local list = ST.Upcoming(chains, Level(), map)
    if #list == 0 then
        Say(map and (L["No story you haven't started in %s."]):format(ZoneName(map)) or L["No new story for your level right now. /ag lore timeline shows them all."])
        return
    end
    Say(map and (L["Stories waiting in %s:"]):format(ZoneName(map)) or L["Stories coming up for your level:"])
    for i = 1, math.min(ST.PREVIEW_MAX, #list) do
        local lines = ST.PreviewLines(list[i], mode)
        AetherGuide.Out("  " .. lines[1])
        for k = 2, #lines do AetherGuide.Out("    " .. lines[k]) end
    end
    if #list > ST.PREVIEW_MAX then AetherGuide.Out("  " .. (L["and %d more"]):format(#list - ST.PREVIEW_MAX)) end
    AetherGuide.Out("  " .. L["Tell more or less: /ag lore preview hidden, themes, opening or full (the setting Story previews keeps your choice)."])
end

---------------------------------------------------------------------------
-- 8208 Quest story archive (pure parts first)
---------------------------------------------------------------------------
-- What you kept, from both keepers: Lore.lua's per-character log and
-- QuestStories.lua's account cache. { { q, title, text, at, map } }, newest
-- first; a quest kept by both shows once (the log's copy). Pure.
function ST.ArchiveEntries(log, cache, titleOf)
    local out, seen = {}, {}
    for _, e in ipairs(log or {}) do
        local q = tonumber(e.q)
        if q and type(e.text) == "string" and not seen[q] then
            seen[q] = true
            out[#out + 1] = { q = q, title = tostring(e.title or titleOf(q)), text = e.text, at = tonumber(e.at) or 0, map = e.map }
        end
    end
    for q, e in pairs(cache or {}) do
        q = tonumber(q)
        if q and type(e) == "table" and type(e.d) == "string" and not seen[q] then
            seen[q] = true
            local text = e.d
            if type(e.e) == "string" and e.e ~= "" then text = text .. " ... " .. e.e end
            out[#out + 1] = { q = q, title = tostring(titleOf(q)), text = text, at = tonumber(e.at) or 0 }
        end
    end
    table.sort(out, function(a, b) if a.at ~= b.at then return a.at > b.at end return a.q < b.q end)
    return out
end

-- Entries with every word in the title or text, or (quests) in that list's
-- order. Pure.
function ST.ArchiveFilter(list, words, quests)
    local out = {}
    if quests then
        local byQ = {}
        for _, e in ipairs(list) do byQ[e.q] = e end
        for _, q in ipairs(quests) do if byQ[q] then out[#out + 1] = byQ[q] end end
        return out
    end
    local want = {}
    for w in Lower(words):gmatch("%S+") do want[#want + 1] = w end
    for _, e in ipairs(list) do
        local hay = Lower(e.title) .. " " .. Lower(e.text)
        local ok = true
        for _, w in ipairs(want) do if not hay:find(w, 1, true) then ok = false; break end end
        if ok then out[#out + 1] = e end
    end
    return out
end

function ST:Archive()
    local log = type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.loreLog) == "table" and AetherGuideCharDB.loreLog or nil
    local cache = type(AetherGuideDB) == "table" and type(AetherGuideDB.storyCache) == "table" and AetherGuideDB.storyCache or nil
    return ST.ArchiveEntries(log, cache, QuestName)
end

local function KeepingOn()
    return E:GetSetting("loreJournal") == true or E:GetSetting("keepQuestStories") == true
end

function ST:ShowArchive(arg)
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local all = self:Archive()
    if #all == 0 then
        Say(KeepingOn() and L["Nothing kept yet: quest stories are kept as you take and hand in quests."]
            or L["Nothing kept. /ag lore on keeps the text of each quest your game shows you, on this computer only."])
        return
    end
    local list, head, page = all, L["Your quest story archive"], tonumber(arg)
    if arg ~= "" and not page then
        local c = ST.FindChain(self:Chains(), arg)
        if c then
            list = ST.ArchiveFilter(all, nil, c.quests)
            head = (L["The story %s, as you kept it"]):format(c.title)
        else
            list = ST.ArchiveFilter(all, arg)
            head = (L["Kept stories with \"%s\""]):format(arg)
        end
        page = 1
    end
    if #list == 0 then Say(L["No kept story like that."]); return end
    local pages = math.max(1, math.ceil(#list / ST.ARCHIVE_PAGE))
    page = math.max(1, math.min(pages, page or 1))
    Say((L["%s (page %d of %d, %d kept):"]):format(head, page, pages, #list))
    for i = (page - 1) * ST.ARCHIVE_PAGE + 1, math.min(#list, page * ST.ARCHIVE_PAGE) do
        local e = list[i]
        local text = e.text
        if #text > ST.ARCHIVE_TEXT then text = text:sub(1, ST.ARCHIVE_TEXT - 3):gsub("%s+%S*$", "") .. "..." end
        local when = e.at > 0 and (" (" .. DateOf(e.at) .. ")") or ""
        AetherGuide.Out("  " .. E:ThemeText("|cffffd966") .. e.title .. "|r" .. when .. " " .. text)
    end
    if page < pages and (arg == "" or tonumber(arg)) then AetherGuide.Out("  " .. (L["/ag lore archive %d for more."]):format(page + 1)) end
end

---------------------------------------------------------------------------
-- 8202 Who's who (pure parts first)
---------------------------------------------------------------------------
-- Name from a route note: "Accept <quest> from <NPC>." or "Turn in <quest>
-- to <NPC>." (the last "from"/"to"). Pure.
function ST.NoteNpc(note, action)
    if type(note) ~= "string" then return nil end
    local name
    if action == "ACCEPT" then name = note:match("[Aa]ccept .* from (.-)%.%s*$")
    elseif action == "TURNIN" then name = note:match("[Tt]urn in .* to (.-)%.%s*$") end
    if not name or name == "" or #name > ST.NAME_MAX or name:find("[:;%(%)]") then return nil end
    return name
end

-- From the guides' notes: { giver = { [q] = name }, taker = { [q] = name } }. Pure.
function ST.NoteIndex(guides)
    local idx = { giver = {}, taker = {} }
    for _, g in pairs(guides or {}) do
        if type(g) == "table" and type(g.steps) == "table" and not g.generated then
            for _, s in ipairs(g.steps) do
                local q = type(s) == "table" and tonumber(s.questId)
                if q and q > 0 and (s.action == "ACCEPT" or s.action == "TURNIN") then
                    local t = s.action == "ACCEPT" and idx.giver or idx.taker
                    if not t[q] then t[q] = ST.NoteNpc(s.note, s.action) end
                end
            end
        end
    end
    return idx
end

-- Every name in an index. Pure.
function ST.Names(idx)
    local seen, out = {}, {}
    for _, t in ipairs({ idx.giver, idx.taker }) do
        for _, n in pairs(t) do if not seen[n] then seen[n] = true; out[#out + 1] = n end end
    end
    table.sort(out)
    return out
end

-- The name a query means: exact first, then the shortest that holds it. Pure.
function ST.MatchName(query, names)
    query = Lower(query):gsub("^%s+", ""):gsub("%s+$", "")
    if query == "" then return nil end
    local best
    for _, n in ipairs(names) do
        local ln = Lower(n)
        if ln == query then return n end
        if ln:find(query, 1, true) and (not best or #n < #best) then best = n end
    end
    return best
end

-- One NPC's relationships in an index: { gives, takes, to = { [name] =
-- {q} }, from = { [name] = {q} } }. Pure.
function ST.Relations(name, idx)
    local r = { gives = {}, takes = {}, to = {}, from = {} }
    local me = Lower(name)
    local function Add(t, k, q) t[k] = t[k] or {}; table.insert(t[k], q) end
    local qs = {}
    for q in pairs(idx.giver) do qs[#qs + 1] = q end
    for q in pairs(idx.taker) do if not idx.giver[q] then qs[#qs + 1] = q end end
    table.sort(qs)
    for _, q in ipairs(qs) do
        local g, t = idx.giver[q], idx.taker[q]
        if g and Lower(g) == me then
            r.gives[#r.gives + 1] = q
            if t and Lower(t) ~= me then Add(r.to, t, q) end
        end
        if t and Lower(t) == me then
            r.takes[#r.takes + 1] = q
            if g and Lower(g) ~= me then Add(r.from, g, q) end
        end
    end
    return r
end

-- Others, most quests first: { { name, quests } }. Pure.
function ST.Ranked(t)
    local out = {}
    for n, qs in pairs(t) do out[#out + 1] = { name = n, quests = qs } end
    table.sort(out, function(a, b) if #a.quests ~= #b.quests then return #a.quests > #b.quests end return a.name < b.name end)
    return out
end

ST.index = nil
function ST:Index()
    local rev = E.registryRevision or 0
    if self.index and self.index.rev == rev then return self.index end
    local idx = ST.NoteIndex(E.GetAllGuides and E:GetAllGuides() or {})
    idx.rev = rev
    self.index = idx
    return idx
end

-- The NPC reference data's side of one name, added to a copy of the index.
function ST:WithNpcData(idx, name)
    local DS = E.DataSources
    local busy = InCombatLockdown and InCombatLockdown()
    local npcs = DS and DS.NpcData and DS.NpcData(not busy) or nil
    if type(npcs) ~= "table" or not E.EntityLinks then return idx end
    local out = { giver = {}, taker = {} }
    for q, n in pairs(idx.giver) do out.giver[q] = n end
    for q, n in pairs(idx.taker) do out.taker[q] = n end
    local want = Lower(name)
    local function NameOf(id)
        local n = npcs[tonumber(id) or -1]
        return type(n) == "table" and type(n.name) == "string" and n.name or nil
    end
    for id, n in pairs(npcs) do
        if type(n) == "table" and Lower(n.name) == want then
            for _, l in ipairs(E:EntityLinks("npc", id)) do
                if l.kind == "quest" and (l.rel == "gives" or l.rel == "takes") then
                    local q = tonumber(l.id)
                    if l.rel == "gives" then out.giver[q] = out.giver[q] or n.name else out.taker[q] = out.taker[q] or n.name end
                    for _, ql in ipairs(E:EntityLinks("quest", q)) do
                        if ql.kind == "npc" and ql.rel == "giver" and not out.giver[q] then out.giver[q] = NameOf(ql.id) end
                        if ql.kind == "npc" and ql.rel == "turnIn" and not out.taker[q] then out.taker[q] = NameOf(ql.id) end
                    end
                end
            end
        end
    end
    return out
end

-- The lines for one NPC, or nil.
function ST:WhoLines(query)
    local idx = self:Index()
    local name = ST.MatchName(query, ST.Names(idx))
    if not name then
        -- Only in the reference data?
        local DS = E.DataSources
        local npcs = DS and DS.NpcData and DS.NpcData(not (InCombatLockdown and InCombatLockdown())) or nil
        local q = Lower(query)
        for _, n in pairs(type(npcs) == "table" and npcs or {}) do
            if type(n) == "table" and Lower(n.name) == q then name = n.name; break end
        end
    end
    if not name then return nil end
    local r = ST.Relations(name, self:WithNpcData(idx, name))
    if #r.gives == 0 and #r.takes == 0 then return nil end
    local out = { (L["%s: gives %d quests and takes %d."]):format(name, #r.gives, #r.takes) }
    local function Side(t, fmt)
        local list = ST.Ranked(t)
        if #list == 0 then return end
        local bits = {}
        for i = 1, math.min(ST.RELATIONS, #list) do
            local x = list[i]
            bits[#bits + 1] = ("%s (%s)"):format(x.name, #x.quests == 1 and QuestName(x.quests[1]) or (L["%d quests"]):format(#x.quests))
        end
        local more = #list > ST.RELATIONS and (" " .. (L["and %d more"]):format(#list - ST.RELATIONS)) or ""
        out[#out + 1] = (fmt):format(table.concat(bits, ", ") .. more)
    end
    Side(r.to, L["Sends you to: %s."])
    Side(r.from, L["Sent to them by: %s."])
    local mine = {}
    for _, q in ipairs(r.gives) do mine[q] = true end
    for _, q in ipairs(r.takes) do mine[q] = true end
    local stories = {}
    for _, c in ipairs(self:Chains()) do
        for _, q in ipairs(c.quests) do if mine[q] then stories[#stories + 1] = c.title; break end end
    end
    if #stories > 0 then out[#out + 1] = (L["In the stories: %s."]):format(table.concat(stories, ", ")) end
    out[#out + 1] = L["Only who gives and takes each quest, from the add-on's route and NPC data. Nothing more is claimed."]
    return out
end

function ST:ShowWho(arg)
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if arg == "" then
        arg = UnitName and P(UnitName("target")) or ""
        if type(arg) ~= "string" or arg == "" then Say(L["Name someone: /ag lore who <name>, or target them first."]); return end
    end
    local lines = self:WhoLines(arg)
    if not lines then Say((L["No quests known for \"%s\"."]):format(arg)); return end
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

---------------------------------------------------------------------------
-- 8203 Faction backgrounds
---------------------------------------------------------------------------
function ST:FactionLines(f)
    local out = { ("%s: %s"):format(f.name, f.text) }
    if f.where then out[#out + 1] = (L["Its story is mostly told in %s."]):format(f.where) end
    local RC = E.RepCenter
    local rf = RC and RC.Factions and RC:Factions()[f.id]
    local r = rf and RC:Read(rf) or (E.RepProgress and E.RepProgress.Read and E.RepProgress.Read(f.id))
    if r and r.standing and RC and RC.NAMES[r.standing] then out[#out + 1] = (L["You are %s with them."]):format(L[RC.NAMES[r.standing]]) end
    if rf and #rf.quests > 0 then out[#out + 1] = (L["Your packs know %d quests for them: /ag reps %s."]):format(#rf.quests, f.name) end
    if E.RepMastery then out[#out + 1] = (L["How to start with them: /ag reps intro %s."]):format(f.name) end
    local stories = {}
    for _, c in ipairs(self:Chains()) do
        if c.intro and c.intro:find(f.name, 1, true) then stories[#stories + 1] = c.title end
    end
    if #stories > 0 then out[#out + 1] = (L["Stories that tell of them: %s."]):format(table.concat(stories, ", ")) end
    out[#out + 1] = L["Written by AetherGuide in its own words, from the world's well-known story. Standing and quests come from the game and your packs."]
    return out
end

function ST:ShowFaction(arg)
    local FL = E.FactionLore
    if not FL then return end
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if arg == "" then
        local names = {}
        for _, f in ipairs(FL.Sorted()) do names[#names + 1] = f.name end
        Say(L["Faction backgrounds (/ag lore faction <name>):"])
        AetherGuide.Out("  " .. table.concat(names, ", "))
        return
    end
    local f = FL.Find(arg)
    if not f then Say((L["No background written for \"%s\" yet."]):format(arg)); return end
    local lines = self:FactionLines(f)
    Say(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
end

---------------------------------------------------------------------------
-- 8206 Regional recap
---------------------------------------------------------------------------
-- How many of a story's quests you kept the text of. Pure.
function ST.KeptCount(chain, archive)
    local have = {}
    for _, e in ipairs(archive) do have[e.q] = true end
    local n = 0
    for _, q in ipairs(chain.quests) do if have[q] then n = n + 1 end end
    return n
end

-- Lines for regions: finished stories with their opening, stories still
-- going. regions from ZoneStories (ZS:Regions()). Pure but for names, dates.
function ST.RecapLines(regions, finished, archive, only)
    local out = {}
    only = only and Lower(only) or nil
    for _, r in ipairs(regions) do
        local zones = {}
        for _, z in ipairs(r.zones) do
            if not only or Lower(r.name):find(only, 1, true) or Lower(ZoneName(z.map)):find(only, 1, true) then zones[#zones + 1] = z end
        end
        local doneHere, going = {}, {}
        for _, z in ipairs(zones) do
            for _, c in ipairs(z.chains) do
                local s = ST.State(c)
                if s == "done" then doneHere[#doneHere + 1] = c elseif s == "going" then going[#going + 1] = c end
            end
        end
        if #doneHere + #going > 0 then
            out[#out + 1] = (L["%s: %d of %d stories finished."]):format(r.name, r.done, r.total)
            for _, c in ipairs(doneHere) do
                local when = finished[c.id] and (" " .. (L["(finished %s)"]):format(DateOf(finished[c.id]))) or ""
                out[#out + 1] = "  " .. (L["%s in %s%s."]):format(c.title, ZoneName(c.map), when)
                local first = c.intro and FirstSentence(c.intro)
                if first then out[#out + 1] = "    " .. first end
                local kept = ST.KeptCount(c, archive)
                if kept > 0 then out[#out + 1] = "    " .. (L["You kept %d of its %d quest stories: /ag lore archive %s."]):format(kept, #c.quests, c.title) end
            end
            for _, c in ipairs(going) do
                out[#out + 1] = "  " .. (L["Still going: %s, %d of %d quests."]):format(c.title, c.done, #c.quests)
            end
        end
    end
    return out
end

function ST:ShowRecap(arg)
    local ZS = E.ZoneStories
    if not ZS then return end
    self:Chains()
    local regions = ZS:Regions()
    if #regions == 0 then Say(L["No story chains known. They come with the Explorer and achievements pack."]); return end
    arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local finished = self:Finished(ZS:Chains())
    local lines = ST.RecapLines(regions, finished, self:Archive(), arg ~= "" and arg or nil)
    if #lines == 0 then
        Say(arg ~= "" and (L["No story finished or started in \"%s\" yet."]):format(arg) or L["No story finished or started yet. /ag lore preview shows what's coming."])
        return
    end
    Say(L["Your story so far, region by region:"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end

---------------------------------------------------------------------------
-- 8204 Story-first route: a draft with each chain kept together
---------------------------------------------------------------------------
-- Story lines in a route: quests linked one to one by `pre` (a quest with a
-- single quest before it, which leads only to it). { [q] = chain id },
-- { [chain id] = { quests } }. Pure.
function ST.RouteChains(steps)
    local inRoute, nextOf, preOf = {}, {}, {}
    for _, s in ipairs(steps) do
        local q = tonumber(s.questId)
        if q and q > 0 then inRoute[q] = true end
    end
    for _, s in ipairs(steps) do
        local q = tonumber(s.questId)
        if q and s.action == "ACCEPT" and type(s.pre) == "table" and #s.pre == 1 then
            local p = tonumber(s.pre[1])
            if p and inRoute[p] and p ~= q and not preOf[q] then
                preOf[q] = p
                nextOf[p] = nextOf[p] or {}
                nextOf[p][q] = true
            end
        end
    end
    local link = {}
    for q, p in pairs(preOf) do
        local n = 0
        for _ in pairs(nextOf[p]) do n = n + 1 end
        if n == 1 then link[q] = p end
    end
    local chainOf, chains = {}, {}
    local function Root(q)
        local guard = 0
        while link[q] and guard < 200 do q = link[q]; guard = guard + 1 end
        return q
    end
    local qs = {}
    for q in pairs(inRoute) do qs[#qs + 1] = q end
    table.sort(qs)
    for _, q in ipairs(qs) do
        local r = Root(q)
        chainOf[q] = r
        chains[r] = chains[r] or {}
        table.insert(chains[r], q)
    end
    for r, list in pairs(chains) do
        if #list < 2 then
            for _, q in ipairs(list) do chainOf[q] = nil end
            chains[r] = nil
        end
    end
    return chainOf, chains
end

-- The route's steps with each chain's later steps pulled up behind the step
-- that reaches them, in their own order. A step waits (stays where it was)
-- when it's on another branch of the route, or its quest needs a level the
-- route hasn't reached (the highest pickup level so far) or is more than
-- `over` levels above it. questLevel(q) -> level or nil. Returns steps (the
-- originals, reordered, with { moved = true } marks in a parallel list),
-- moved count, chains kept, chains that wait. Pure.
function ST.StoryOrder(steps, questLevel, over)
    over = over or 5
    questLevel = questLevel or function() return nil end
    local chainOf, chains = ST.RouteChains(steps)
    local stepsOf = {}
    for i, s in ipairs(steps) do
        local q = tonumber(s.questId)
        local c = q and chainOf[q]
        if c then stepsOf[c] = stepsOf[c] or {}; table.insert(stepsOf[c], i) end
    end
    -- The route's level at each step: the highest pickup level so far.
    local lvlAt, lvl = {}, 0
    for i, s in ipairs(steps) do
        if s.action == "ACCEPT" then lvl = math.max(lvl, tonumber(s.minLevel) or 0) end
        if s.action == "GRIND" and tonumber(s.level) then lvl = math.max(lvl, tonumber(s.level)) end
        lvlAt[i] = lvl
    end
    local placed, out, moved, marks = {}, {}, 0, {}
    local waited, kept = {}, {}
    local function Emit(i, isMoved)
        placed[i] = true
        out[#out + 1] = steps[i]
        marks[#out] = isMoved or nil
        if isMoved then moved = moved + 1 end
    end
    for i, s in ipairs(steps) do
        if not placed[i] then
            Emit(i, false)
            local q = tonumber(s.questId)
            local c = q and chainOf[q]
            if c then
                local at = lvlAt[i]
                for _, j in ipairs(stepsOf[c]) do
                    if j > i and not placed[j] then
                        local t = steps[j]
                        local need = t.action == "ACCEPT" and tonumber(t.minLevel) or 0
                        local ql = t.action == "ACCEPT" and questLevel(tonumber(t.questId)) or nil
                        if t.choice ~= s.choice or need > at or (ql and ql > at + over) then
                            waited[c] = true
                            break
                        end
                        -- Only a step that jumps over others has moved.
                        local jumped = false
                        for k = i + 1, j - 1 do if not placed[k] then jumped = true; break end end
                        Emit(j, jumped)
                        if jumped then kept[c] = true end
                    end
                end
            end
        end
    end
    local nKept, nWait = 0, 0
    for c in pairs(chains) do
        if waited[c] then nWait = nWait + 1 elseif kept[c] then nKept = nKept + 1 end
    end
    return out, moved, nKept, nWait, marks
end

-- A story-first draft of a route (GuideGenerator.lua's variants).
function ST.StoryFirstDraft(g)
    local GEN = E.GuideGen
    if not (GEN and GEN.CopyStep and GEN.NewDraft) then return nil, L["Route drafts aren't available."] end
    local keep = { choice = true, bossIndex = true }
    local copies = {}
    for _, s in ipairs(g.steps or {}) do copies[#copies + 1] = GEN.CopyStep(s, g, keep) end
    local ordered, moved, nKept, nWait, marks = ST.StoryOrder(copies, function(q) return q and GEN.QuestLevel and (GEN.QuestLevel(q)) or nil end)
    if moved == 0 then return nil, L["This route already tells each of its stories in one go, or has none to keep together."] end
    -- A written "go to" step where a moved stretch starts or ends in another zone.
    local steps, map = {}, nil
    for i, s in ipairs(ordered) do
        local m = tonumber(s.zoneMapId)
        local edge = marks[i] or marks[i - 1]
        if m and map and m ~= map and edge and i > 1 then
            steps[#steps + 1] = GEN.Written({ action = "TRAVEL", zoneMapId = m, x = s.x, y = s.y, choice = s.choice,
                note = marks[i] and (L["Follow the story to %s."]):format(GEN.ZoneName(m)) or (L["Back to %s."]):format(GEN.ZoneName(m)) })
        end
        steps[#steps + 1] = s
        if m then map = m end
    end
    local extra = { choices = g.choices and E:CopyRouteData(g.choices) or nil }
    return GEN.NewDraft(steps, { kind = "story", title = ("%s (%s)"):format(tostring(g.title or g.id), L["story first"]), side = g.faction,
        sources = { g }, minLevel = g.minLevel, maxLevel = g.maxLevel, extra = extra,
        note = (L["%d steps moved so %d stories are told start to end; %d stories wait for a level or another part of the route. Expect more walking than the original."]):format(moved, nKept, nWait) })
end

local GEN = E.GuideGen
if GEN and GEN.RegisterKind then
    GEN.RegisterKind("story", function(arg)
        local SP = E.StudioPro
        local g = (arg and arg ~= "" and SP and SP.FindRoute and SP.FindRoute(arg)) or E:GetActiveGuide()
        if not g then return nil, L["That route isn't loaded."] end
        if GEN.Unreviewed and GEN.Unreviewed(g) then return nil, L["Review the draft first: a variant of an unreviewed draft would be a guess on a guess."] end
        return ST.StoryFirstDraft(g)
    end, L["/ag studio gen story [route]: a route with each quest chain kept together"])
end

function ST:Campaign(arg)
    local G = E.GuideGen
    if not (G and G.Generate) then Say(L["Route drafts aren't available."]); return end
    return G:Generate("story " .. tostring(arg or ""))
end

---------------------------------------------------------------------------
-- /ag lore <word> (Lore.lua owns the word; ZoneStories adds "stories")
---------------------------------------------------------------------------
ST.WORDS = {
    timeline = function(a) return ST:ShowTimeline(a) end,
    who = function(a) return ST:ShowWho(a) end,
    npc = function(a) return ST:ShowWho(a) end,
    faction = function(a) return ST:ShowFaction(a) end,
    factions = function(a) return ST:ShowFaction(a) end,
    campaign = function(a) return ST:Campaign(a) end,
    recap = function(a) return ST:ShowRecap(a) end,
    preview = function(a) return ST:ShowPreview(a) end,
    archive = function(a) return ST:ShowArchive(a) end,
}

local command = LO.Command
function LO:Command(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local fn = ST.WORDS[(word or ""):lower()]
    if fn then return fn(arg) end
    return command(self, rest)
end

---------------------------------------------------------------------------
-- The dashboard's home (order 98) and search
---------------------------------------------------------------------------
function ST.HomeItems()
    local chains = ST:Chains()
    if #chains == 0 then return {} end
    local out = {}
    local list = ST.Upcoming(chains, Level(), nil)
    local nextOne = list[1]
    for _, c in ipairs(ST.Timeline(chains)) do
        if ST.State(c) == "going" then nextOne = c; break end
    end
    local done = 0
    for _, c in ipairs(chains) do if ST.State(c) == "done" then done = done + 1 end end
    out[#out + 1] = { text = (L["Story timeline: %d of %d"]):format(done, #chains),
        tip = function() return L["Story timeline"], { L["Every story chain for your side, in the order a character meets them."] } end,
        click = function() ST:ShowTimeline("") end }
    if nextOne then
        local mode = ST.State(nextOne) == "going" and "full" or E:GetSetting("storyPreview")
        out[#out + 1] = { text = ST.State(nextOne) == "going" and (L["Continue: %s"]):format(nextOne.title) or L["A story coming up"],
            tip = function() return L["Your next story"], ST.PreviewLines(nextOne, ST.MODES[mode] and mode or "themes") end,
            click = function() ST:ShowPreview("") end }
    end
    if done > 0 then
        out[#out + 1] = { text = L["Your story so far"], tip = function() return L["Regional recap"], { L["The stories you finished, region by region."] } end,
            click = function() ST:ShowRecap("") end }
    end
    local CR = E.Chronicle
    if E.Storybook and CR and CR.Anything and CR:Anything() then
        out[#out + 1] = { text = L["Your storybook"], tip = function() return L["Your storybook"], { L["Your adventure told place by place, a chapter for each part of the world you lived in."] } end,
            click = function() E.Storybook:Show("") end }
    end
    local SP = E.StoryPlaces
    if SP and SP.HomeItem then
        local item = SP.HomeItem()
        if item then out[#out + 1] = item end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "storytelling", order = 98, head = L["Your story"], items = function() return ST.HomeItems() end })
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("faction story", {
        search = function(query, limit)
            local FL = E.FactionLore
            local out = {}
            for _, f in ipairs(FL and FL.Sorted() or {}) do
                if #out >= (limit or 10) then break end
                if Lower(f.name):find(Lower(query), 1, true) then
                    out[#out + 1] = { id = f.id, title = f.name, detail = f.where, command = "/ag lore faction " .. f.name }
                end
            end
            return out
        end,
        inspect = function(id)
            local FL = E.FactionLore
            local f = FL and FL.Get(id)
            if not f then return nil end
            return ST:FactionLines({ id = tonumber(id), name = f.name, where = f.where, text = f.text })
        end,
    })
end
