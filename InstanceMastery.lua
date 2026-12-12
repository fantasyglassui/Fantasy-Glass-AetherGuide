-- AetherGuide/InstanceMastery.lua
-- 8.1 phase 10: dungeon and raid mastery, on top of the dungeon companion
-- (DungeonIntel, DungeonPrep, DungeonAtlas, RoleCards, RaidJournal,
-- RunHistory, DungeonGear, Consumables, RaidReady, QuestGraph). Everything
-- comes from the walkthroughs and the packs' data (bosses, wings, role
-- cards, raid tactics and checklists, tank notes, loot, raid supplies,
-- attunement guides) or from your own play; what was learned from your play
-- is always labelled so, and nothing about a boss is made up.
--   * Progression tree (8091): what you need before the door, then each
--     wing's bosses in the usual order with what each one opens (quests,
--     wishlist drops) and where you stand; click a boss to learn it.
--       /ag instance tree [dungeon]
--   * Learning mode (8092): one boss at a time in stages, the basics first
--     and more on request: your role, the whole group, then your own notes.
--       /ag instance learn [boss]
--   * Loot comparison (8093): every listed drop you could use, slot by slot
--     across the bosses (and dungeons near your level), best for you first.
--       /ag instance loot [dungeon]
--   * Quest-chain explorer (8094): the quests that lead into the dungeon,
--     the ones you do inside and the ones they open afterwards.
--       /ag instance quests [dungeon]
--   * Route alternatives (8095): full clear, one wing at a time, just the
--     bosses you need, or your own usual order, each with its time.
--       /ag instance routes [dungeon]
--   * Role library (8096): each boss's documented job for one role.
--       /ag instance roles [tank|healer|damage] [dungeon]
--   * Supply scenarios (8097): the raid supply lists side by side.
--       /ag instance supplies [raid] [raid]
--   * Encounter journal (8098): your pulls, kills, wipes and times against
--     each boss. Off until you turn it on; this character only, capped.
--       /ag instance journal [on|off|clear]
--   * Mastery (8099): bosses killed, quests done, full clears and bosses
--     learned, per instance.
--       /ag instance mastery [dungeon]
--   * Raid preparation tree (8100): attunements, equipment and supplies for
--     one raid, each with what it still needs.
--       /ag instance raidprep [raid]
-- Home section: order 89 ("Instance mastery").
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = E.DungeonData
if not DD then return end

local IM = {}
E.InstanceMastery = IM
E.ActivityPages = E.ActivityPages or {}

IM.JOURNAL_MAX = 150     -- encounters the journal keeps
IM.STUDIED_MAX = 300     -- bosses marked as learned
IM.CHAIN_BACK = 3        -- steps back through prerequisites
IM.CHAIN_FORWARD = 3     -- steps on through what a quest opens
IM.CHAIN_MAX = 40        -- quests one chain list holds
IM.LOOT_PER_SLOT = 4
IM.ATTUNE_STEPS = 5      -- hand-ins listed under an unfinished attunement
IM.ROLES = { "tank", "healer", "damage" }
IM.PACK_ROLES = { tank = { tank = true }, healer = { healer = true }, damage = { melee = true, caster = true } }
IM.STAGES = 4

local function Name(g) return g and (g.dungeon or g.title) or "?" end
local function Lower(s) return type(s) == "string" and s:lower() or "" end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Now() return (time and time()) or 0 end
local function Clock() return (GetTime and GetTime()) or os.time() end
local function Say(text) DD.Say(text) end
local function Mark(ok)
    if ok == nil then return "" end
    return ok and E:ThemeText("|cff66ff99[x]|r ") or "[ ] "
end
local function Format(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return tostring(math.floor((tonumber(s) or 0) / 60)) .. "m"
end
local function IsRaid(g)
    return type(g) == "table" and (g.purpose == "raid_walkthrough" or (tonumber(g.raidSize) or 0) > 5)
end
IM.IsRaid = IsRaid
local function Open(page)
    if E.Adaptive and E.Adaptive.Open then E.Adaptive:Open(page) end
end
local function ItemName(id) return (E.ItemName and E:ItemName(id)) or ("#" .. tostring(id)) end
local function QuestName(q) return (E.QuestTitle and E:QuestTitle(q)) or ("#" .. tostring(q)) end
local function Have(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return nil end
    local ok, n = pcall(get, id, false)
    n = ok and E.Plain(n) or nil
    return type(n) == "number" and n or nil
end
local function Learned() return L["(learned from your play)"] end

-- The walkthrough asked for (by name or ID), or the one you're on.
local function Guide(want)
    want = Trim(want)
    if want == "" then return DD:Current() end
    return DD:GuideFor(want)
end
IM.Guide = Guide

-- Does a text name a boss? Pure.
function IM.Names(text, b)
    local t, n = Lower(text), Lower(b and b.name)
    return t ~= "" and n ~= "" and t:find(n, 1, true) ~= nil
end

-- A boss's key in your notes: instance and NPC (or name). Pure.
function IM.BossKey(iid, b)
    return tostring(iid or 0) .. ":" .. tostring((b and (b.npcId or b.name)) or "?")
end

---------------------------------------------------------------------------
-- Saved notes: the encounter journal (8098) and the bosses you learned
---------------------------------------------------------------------------
E:RegisterSetting({
    key = "encounterJournal", section = "party", default = false,
    label = L["Encounter journal"],
    tooltip = L["Note your pulls, kills, wipes and kill times against each boss, kept for this character (at most 150 bosses). Off until you turn it on; /ag instance journal clear forgets them."],
})
local function JournalOn() return E:GetSetting("encounterJournal") == true end
IM.JournalOn = JournalOn

local function CharTable(key, create)
    local db = AetherGuideCharDB
    if type(db) ~= "table" then return create and {} or nil end
    if type(db[key]) ~= "table" then
        if not create then return nil end
        db[key] = {}
    end
    return db[key]
end
function IM.Journal(create) return CharTable("encounterObservations", create) end
function IM.Studied(create) return CharTable("encounterStudied", create) end

local function Count(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end

-- Drop the entry touched longest ago while the map is over cap. Pure on store.
function IM.Trim(store, cap)
    while Count(store) > cap do
        local oldest, at
        for k, v in pairs(store) do
            local a = type(v) == "table" and tonumber(v.at) or 0
            if not at or a < at or (a == at and tostring(k) < tostring(oldest)) then oldest, at = k, a end
        end
        if oldest == nil then break end
        store[oldest] = nil
    end
end

-- One finished pull into the journal. rec = { id, name, instance, iid,
-- success, seconds, deaths, size }. Pure on store (now: a time() stamp).
function IM.Observe(store, rec, now)
    if type(store) ~= "table" or type(rec) ~= "table" then return nil end
    local id = tonumber(rec.id)
    local name = type(rec.name) == "string" and rec.name ~= "" and rec.name or nil
    if not id and not name then return nil end
    local key = id and tostring(id) or ("n:" .. Lower(name))
    local e = store[key]
    if type(e) ~= "table" then
        e = { pulls = 0, kills = 0, wipes = 0, deaths = 0, first = now }
        store[key] = e
    end
    e.name = name or e.name
    e.instance = type(rec.instance) == "string" and rec.instance or e.instance
    e.iid = tonumber(rec.iid) or e.iid
    e.pulls = e.pulls + 1
    local secs = tonumber(rec.seconds)
    if secs and secs >= 0 then secs = math.floor(secs + 0.5) else secs = nil end
    if rec.success then
        e.kills = e.kills + 1
        if secs then
            e.last = secs
            if not e.best or secs < e.best then e.best = secs end
        end
    else
        e.wipes = e.wipes + 1
    end
    e.deaths = e.deaths + math.max(0, tonumber(rec.deaths) or 0)
    e.size = tonumber(rec.size) or e.size
    e.at = now
    IM.Trim(store, IM.JOURNAL_MAX)
    return e
end

-- A boss's journal entry: by encounter ID (or an alternate one), then by name. Pure.
function IM.JournalFor(store, b)
    if type(store) ~= "table" or type(b) ~= "table" then return nil end
    local ids = { b.encounterId }
    for _, a in ipairs(type(b.alternateEncounterIds) == "table" and b.alternateEncounterIds or {}) do ids[#ids + 1] = a end
    for _, id in ipairs(ids) do
        local e = tonumber(id) and store[tostring(tonumber(id))]
        if type(e) == "table" then return e end
    end
    local want = Lower(b.name)
    if want == "" then return nil end
    if type(store["n:" .. want]) == "table" then return store["n:" .. want] end
    for _, e in pairs(store) do
        if type(e) == "table" and (Lower(e.name) == want or (b.encounterName and Lower(e.name) == Lower(b.encounterName))) then return e end
    end
end

-- The journal's lines for one entry. Pure (fmt formats seconds).
function IM.JournalLines(e, fmt)
    fmt = fmt or Format
    if type(e) ~= "table" then return {} end
    local out = { (L["Pulls %d: %d kills, %d wipes."]):format(e.pulls or 0, e.kills or 0, e.wipes or 0) }
    if e.best then out[#out + 1] = (L["Fastest kill %s, last %s."]):format(fmt(e.best), fmt(e.last or e.best)) end
    if (e.deaths or 0) > 0 then out[#out + 1] = (L["You died %d times in these fights."]):format(e.deaths) end
    return out
end

function IM:MarkLearned(iid, b)
    local store = IM.Studied(true)
    store[IM.BossKey(iid, b)] = { at = Now() }
    IM.Trim(store, IM.STUDIED_MAX)
end
function IM:IsLearned(iid, b)
    local store = IM.Studied(false)
    return store ~= nil and store[IM.BossKey(iid, b)] ~= nil
end

-- Recording: start, deaths and end of an encounter, only with the journal on.
IM.live = nil
E:OnGameEvent("ENCOUNTER_START", "InstanceMastery", function(_, id, name, _, size)
    if not JournalOn() then IM.live = nil return end
    IM.live = { id = tonumber(E.Plain(id)), name = E.Plain(name), size = tonumber(E.Plain(size)), started = Clock(), deaths = 0 }
end)
E:OnGameEvent("PLAYER_DEAD", "InstanceMastery", function()
    if IM.live then IM.live.deaths = IM.live.deaths + 1 end
end)
E:OnGameEvent("ENCOUNTER_END", "InstanceMastery", function(_, id, name, _, size, success)
    local live = IM.live
    IM.live = nil
    if not JournalOn() then return end
    id, name = tonumber(E.Plain(id)), E.Plain(name)
    local same = live and ((id and live.id == id) or (not id and live.name == name))
    local inst, iid = nil, nil
    if GetInstanceInfo then
        local info = { GetInstanceInfo() }
        inst, iid = E.Plain(info[1]), tonumber(E.Plain(info[8]))
    end
    IM.Observe(IM.Journal(true), { id = id, name = type(name) == "string" and name or nil, instance = type(inst) == "string" and inst or nil,
        iid = iid, success = E.Plain(success) == 1, seconds = same and (Clock() - live.started) or nil,
        deaths = same and live.deaths or 0, size = tonumber(E.Plain(size)) }, Now())
end)

---------------------------------------------------------------------------
-- What you've done there (read from the other features' notes)
---------------------------------------------------------------------------
local function SavedRuns()
    local db = AetherGuideCharDB
    return db and type(db.dungeonRuns) == "table" and db.dungeonRuns or {}
end

-- Kills of a boss: saved runs, the raid journal and the encounter journal. Pure on its inputs.
function IM.Kills(b, iid, runs, raidEntry, journal)
    local n = 0
    for _, e in ipairs(runs or {}) do
        if type(e) == "table" and (not iid or not e.instanceId or tonumber(e.instanceId) == iid) then
            for _, x in ipairs(type(e.bosses) == "table" and e.bosses or {}) do
                if Lower(x) == Lower(b.name) then n = n + 1 end
            end
        end
    end
    local rk = raidEntry and raidEntry.bosses and raidEntry.bosses[b.name or ""]
    if type(rk) == "table" then n = math.max(n, tonumber(rk.n) or 0) end
    local je = IM.JournalFor(journal, b)
    if je then n = math.max(n, je.kills or 0) end
    return n
end

local function RaidEntry(g)
    local RJ = E.RaidJournal
    local store = AetherGuideCharDB and AetherGuideCharDB.raidKillLog
    if not (RJ and RJ.Entry and type(store) == "table") then return nil end
    return RJ.Entry(store, Name(g))
end

local function DownNow(g, i)
    local WT = E.Walkthrough
    return WT and WT.IsKilled and WT:IsKilled(g, i) or false
end

-- The dungeon's quests with their state (DungeonBriefing).
local function Quests(g)
    local DC = E.DungeonCompanion
    if not DC then return {} end
    local ok, list = pcall(DC.Quests, DC, g, false)
    return ok and list or {}
end

-- For each boss: which quests need it (the walkthrough's quest steps naming
-- it) and how many wishlist drops it has. Pure on g, quests and wished(id).
function IM.BossLinks(g, quests, wished)
    local byQ = {}
    for _, q in ipairs(quests or {}) do byQ[q.questId] = q end
    local out = {}
    for i, b in ipairs(g.bosses or {}) do
        local link = { quests = {}, wishes = 0 }
        local seen = {}
        for _, s in ipairs(g.steps or {}) do
            local q = type(s) == "table" and tonumber(s.questId)
            if q and not seen[q] and s.action == "COMPLETE" and byQ[q] and IM.Names(s.note, b) then
                seen[q] = true
                link.quests[#link.quests + 1] = byQ[q]
            end
        end
        for _, id in ipairs(IM.Drops(g, b)) do if wished and wished(id) then link.wishes = link.wishes + 1 end end
        out[i] = link
    end
    return out
end

-- Every listed drop of a boss (DungeonIntel's list when it's there).
function IM.Drops(g, b)
    local DI = E.DungeonIntel
    if DI and DI.BossDrops then return DI.BossDrops(g, b) end
    return {}
end

local function Wished()
    local DG = E.DungeonGear
    if not DG or E:GetSetting("lootWishlist") == false then return nil end
    return function(id) return DG:IsWished(id) end
end

---------------------------------------------------------------------------
-- 8091 Progression tree
---------------------------------------------------------------------------
-- Bosses grouped by wing, in the walkthrough's order: { { wing, list = { i } } }. Pure.
function IM.Wings(g)
    local out, byWing = {}, {}
    for i, b in ipairs(g.bosses or {}) do
        local w = type(b.wing) == "string" and b.wing or ""
        local grp = byWing[w]
        if not grp then grp = { wing = w ~= "" and w or nil, list = {} }; byWing[w] = grp; out[#out + 1] = grp end
        grp.list[#grp.list + 1] = i
    end
    return out
end

-- The tree: { { depth, text, ok, page } } (ok nil: information). st = {
-- level, attune = { { title, done } }, needs = { text }, quests, links,
-- kills(i), down(i), learned(i) }. Pure.
function IM.Tree(g, st)
    local out = {}
    local function add(depth, text, ok, page) out[#out + 1] = { depth = depth, text = text, ok = ok, page = page } end
    local iid = tonumber(g.instanceId) or 0
    add(0, L["Before you go in"])
    local lo, hi = tonumber(g.minLevel), tonumber(g.maxLevel)
    if lo then add(1, (L["Level %d to %d (you're %d)"]):format(lo, hi or lo, st.level or 0), (st.level or 0) >= lo) end
    for _, a in ipairs(st.attune or {}) do add(1, (L["Attunement: %s"]):format(a.title or "?"), a.done == true, "imraidprep:" .. iid) end
    for _, n in ipairs(st.needs or {}) do add(1, (L["The walkthrough says: %s"]):format(n), nil) end
    local take = 0
    for _, q in ipairs(st.quests or {}) do if q.state == "take" then take = take + 1 end end
    if take > 0 then add(1, (L["%d quests to take first"]):format(take), false, "imquests:" .. iid) end
    for _, grp in ipairs(IM.Wings(g)) do
        add(0, grp.wing and (L["Wing: %s"]):format(grp.wing) or L["Bosses in the usual order"])
        local prev
        for _, i in ipairs(grp.list) do
            local b = g.bosses[i]
            local kills = st.kills and st.kills(i) or 0
            local text = ("%d. %s"):format(i, b.name or "?")
            if st.down and st.down(i) then text = text .. " " .. L["(down this run)"]
            elseif kills > 0 then text = text .. " " .. (L["(killed %d times)"]):format(kills) end
            if st.learned and st.learned(i) then text = text .. " " .. L["(learned)"] end
            add(1, text, kills > 0 or (st.down and st.down(i)) or false, "imlearn:" .. iid .. ":" .. i)
            if prev then add(2, (L["Usually after %s"]):format(g.bosses[prev].name or "?"), nil) end
            local link = st.links and st.links[i]
            for _, q in ipairs(link and link.quests or {}) do
                add(2, (L["Quest: %s"]):format(q.title or QuestName(q.questId)), q.state == "done")
            end
            if link and link.wishes > 0 then add(2, (L["%d drops on your wishlist"]):format(link.wishes), nil, "imloot:" .. iid) end
            prev = i
        end
    end
    local ready = 0
    for _, q in ipairs(st.quests or {}) do if q.state == "ready" then ready = ready + 1 end end
    add(0, L["After the run"])
    add(1, ready > 0 and (L["%d quests to hand in"]):format(ready) or L["Quests that open afterwards"], ready == 0 and nil or false, "imquests:" .. iid)
    return out
end

function IM:TreeState(g)
    local st = { level = DD.Level(), quests = Quests(g) }
    local RJ, RR = E.RaidJournal, E.RaidReady
    if IsRaid(g) and RJ then
        st.needs = RJ.Needs(g)
        if RR and RR.EndgameGuides then
            local ok, eg = pcall(RR.EndgameGuides, RR)
            if ok and eg then st.attune = RJ.AttunementsFor(eg.attune, Name(g), function(x) return RR:Finished(x) end) end
        end
    end
    st.links = IM.BossLinks(g, st.quests, Wished())
    local iid, runs, re, journal = tonumber(g.instanceId), SavedRuns(), RaidEntry(g), IM.Journal(false)
    st.kills = function(i) return IM.Kills(g.bosses[i], iid, runs, re, journal) end
    st.down = function(i) return DownNow(g, i) end
    st.learned = function(i) return self:IsLearned(iid, g.bosses[i]) end
    return st
end

local function TreeRows(nodes, rows, open)
    for _, n in ipairs(nodes) do
        local text = string.rep("    ", n.depth) .. Mark(n.ok) .. n.text
        if n.depth == 0 then text = E:ThemeText("|cffffd966" .. n.text .. "|r") end
        local page = n.page
        Row(rows, text, page and function() open(page) end or nil)
    end
end

---------------------------------------------------------------------------
-- 8092 Learning mode
---------------------------------------------------------------------------
IM.STAGE_TITLES = { L["The basics"], L["Your role"], L["The whole group"], L["Your own notes"] }

-- The stages for one boss: { { title, lines = { { text, learned } } } }.
-- d = { role, card = { tank, healer, damage } (pack role card), x (the
-- pack's extras), kills, avg (seconds), journal (entry) }. Only what the data
-- or your play says. Pure.
function IM.Stages(g, i, d)
    local b = g.bosses and g.bosses[i]
    if not b then return nil end
    d = d or {}
    local role = d.role or "damage"
    local tac = type(b.tactics) == "table" and b.tactics or {}
    local card = type(d.card) == "table" and d.card or {}
    local cl = type(b.checklist) == "table" and b.checklist or {}
    local stages = {}
    for k = 1, IM.STAGES do stages[k] = { title = IM.STAGE_TITLES[k], lines = {} } end
    local function add(k, text, learned, info)
        if type(text) == "string" and text ~= "" then stages[k].lines[#stages[k].lines + 1] = { text = text, learned = learned, info = info } end
    end
    -- 1: where, its place in the order and the walkthrough's general line.
    add(1, (L["Boss %d of %d in %s."]):format(i, #g.bosses, Name(g)), nil, true)
    if type(b.where) == "string" then add(1, (L["Where: %s."]):format(L[b.where]), nil, true) end
    if b.wing then add(1, (L["Wing: %s"]):format(b.wing), nil, true) end
    add(1, tac.all)
    for _, t in ipairs(cl.all or {}) do add(1, (L["Everyone: %s"]):format(t)) end
    -- 2: your role.
    local mine = card[role] or tac[role]
    if mine then add(2, mine) end
    for _, t in ipairs(cl[role] or {}) do add(2, (L["Before the pull: %s"]):format(t)) end
    -- 3: the other roles, the walkthrough's tips naming it and the pull notes.
    for _, r in ipairs(IM.ROLES) do
        if r ~= role then
            local line = card[r] or tac[r]
            if line then add(3, (L["%s: %s"]):format(DD.ROLE_NAMES[r] or r, line)) end
        end
    end
    for _, t in ipairs(g.tips or {}) do
        local text = type(t) == "table" and t.text or t
        if IM.Names(text, b) then add(3, text) end
    end
    local x, iid = d.x, tonumber(g.instanceId)
    if role == "tank" then
        for _, line in ipairs(x and x.tank and x.tank[iid] or {}) do add(3, (L["Pulls here: %s"]):format(line)) end
    end
    local master = x and x.master and x.master[iid]
    for _, line in ipairs(master and master.lines or {}) do
        if IM.Names(line, b) then add(3, (L["At 60: %s"]):format(line)) end
    end
    -- 4: your own play, labelled.
    if (d.kills or 0) > 0 then
        add(4, (L["Killed %d times in your saved runs."]):format(d.kills), true)
        if d.avg then add(4, (L["Usually down about %s into the run."]):format(Format(d.avg)), true) end
    end
    for _, line in ipairs(IM.JournalLines(d.journal)) do add(4, line, true) end
    return stages
end

-- Does the data say anything about how the fight goes (more than where the
-- boss is)? Pure.
function IM.Documented(stages)
    for k = 1, 3 do
        for _, line in ipairs(stages and stages[k] and stages[k].lines or {}) do
            if not line.info then return true end
        end
    end
    return false
end

function IM:StagesFor(g, i)
    local b = g.bosses and g.bosses[i]
    if not b then return nil end
    local x = DD:Extras(true)
    local RC = E.RoleCards
    local d = { role = DD:Role(), x = x, card = RC and RC:Card(g, b.npcId), journal = IM.JournalFor(IM.Journal(false), b) }
    local DA = E.DungeonAtlas
    if DA and DA.Record then d.kills, d.avg = DA.Record(SavedRuns(), tonumber(g.instanceId), b.name) end
    return IM.Stages(g, i, d)
end

local function LearnRows(g, i, stage, rows, open)
    local b = g.bosses[i]
    local iid = tonumber(g.instanceId)
    local stages = IM:StagesFor(g, i)
    Row(rows, (L["‹ %s: progression tree"]):format(Name(g)), function() open("imtree:" .. iid) end)
    Row(rows, (L["Learning %s"]):format(b.name or "?"))
    if not IM.Documented(stages) then Row(rows, L["No documented tactics for this boss yet; nothing here is guessed."]) end
    stage = math.max(1, math.min(IM.STAGES, stage or 1))
    for k = 1, stage do
        local s = stages[k]
        Row(rows, E:ThemeText("|cffffd966" .. (L["Stage %d: %s"]):format(k, s.title) .. "|r"))
        if #s.lines == 0 then
            Row(rows, "  " .. (k == 4 and L["Nothing from your play yet. Turn on the encounter journal to note your pulls."] or L["Nothing documented for this stage."]))
        end
        for _, line in ipairs(s.lines) do Row(rows, "  " .. line.text .. (line.learned and (" " .. Learned()) or "")) end
    end
    if stage < IM.STAGES then
        local nextStage = stage + 1
        Row(rows, (L["Show more: %s"]):format(stages[nextStage].title), function() open("imlearn:" .. iid .. ":" .. i .. ":" .. nextStage) end)
    end
    if IM:IsLearned(iid, b) then Row(rows, L["You marked this boss as learned."])
    else Row(rows, L["Mark this boss as learned"], function() IM:MarkLearned(iid, b); open("imlearn:" .. iid .. ":" .. i .. ":" .. stage) end) end
    if g.bosses[i + 1] then Row(rows, (L["Next boss: %s"]):format(g.bosses[i + 1].name or "?"), function() open("imlearn:" .. iid .. ":" .. (i + 1)) end) end
    Row(rows, L["Preparation preview for this boss"], function() open("prep:" .. iid .. ":" .. i) end)
end

---------------------------------------------------------------------------
-- 8093 Loot comparison
---------------------------------------------------------------------------
-- Slot names from the pack's inventory type numbers and the game's equip locations.
IM.INV_SLOT = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
    [9] = "Wrist", [10] = "Hands", [11] = "Finger", [12] = "Trinket", [13] = "One-hand", [14] = "Off hand", [15] = "Ranged",
    [16] = "Back", [17] = "Two-hand", [20] = "Chest", [21] = "Main hand", [22] = "Off hand", [23] = "Off hand",
    [25] = "Ranged", [26] = "Ranged", [28] = "Ranged" }
IM.EQUIP_SLOT = { INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder", INVTYPE_CLOAK = "Back",
    INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest", INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands", INVTYPE_WAIST = "Waist",
    INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger", INVTYPE_TRINKET = "Trinket",
    INVTYPE_2HWEAPON = "Two-hand", INVTYPE_WEAPON = "One-hand", INVTYPE_WEAPONMAINHAND = "Main hand",
    INVTYPE_WEAPONOFFHAND = "Off hand", INVTYPE_SHIELD = "Off hand", INVTYPE_HOLDABLE = "Off hand", INVTYPE_RANGED = "Ranged",
    INVTYPE_RANGEDRIGHT = "Ranged", INVTYPE_THROWN = "Ranged", INVTYPE_RELIC = "Ranged" }
IM.SLOT_ORDER = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet", "Finger",
    "Trinket", "Two-hand", "One-hand", "Main hand", "Off hand", "Ranged" }

-- Drops grouped by slot, best for you first: { { slot, items = { { id, iid,
-- npc, boss, dungeon, score, upgrade, level, wished } } } } in slot order.
-- entries = { { id, iid, npc, boss, dungeon } }; look = { slot(id), usable(id),
-- score(id), upgrade(id), level(id), wished(id) }. Pure.
function IM.LootBySlot(entries, look, perSlot)
    perSlot = perSlot or IM.LOOT_PER_SLOT
    local bySlot, seen = {}, {}
    for _, e in ipairs(entries or {}) do
        local slot = look.slot(e.id)
        if slot and not seen[e.id] and look.usable(e.id) ~= false then
            seen[e.id] = true
            bySlot[slot] = bySlot[slot] or {}
            local t = bySlot[slot]
            t[#t + 1] = { id = e.id, iid = e.iid, npc = e.npc, boss = e.boss, dungeon = e.dungeon, score = look.score(e.id),
                upgrade = look.upgrade(e.id), level = look.level(e.id), wished = look.wished(e.id) }
        end
    end
    local out = {}
    for _, slot in ipairs(IM.SLOT_ORDER) do
        local t = bySlot[slot]
        if t then
            table.sort(t, function(a, b)
                if (a.upgrade ~= nil) ~= (b.upgrade ~= nil) then return a.upgrade ~= nil end
                local sa, sb = a.score or -1, b.score or -1
                if sa ~= sb then return sa > sb end
                if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
                return a.id < b.id
            end)
            local more = math.max(0, #t - perSlot)
            for k = #t, perSlot + 1, -1 do t[k] = nil end
            out[#out + 1] = { slot = slot, items = t, more = more }
        end
    end
    return out
end

-- The drops of one instance, or of every dungeon that suits your level: { { id, iid, npc, boss, dungeon } }.
function IM:LootEntries(g)
    local list = {}
    local guides = {}
    if g then guides[1] = g
    else
        local DG = E.DungeonGear
        for _, wg in pairs(DD:Walkthroughs()) do
            if not IsRaid(wg) and DG and DG.Suits(wg, DD.Level()) then guides[#guides + 1] = wg end
        end
        table.sort(guides, function(a, b) return (tonumber(a.instanceId) or 0) < (tonumber(b.instanceId) or 0) end)
    end
    for _, wg in ipairs(guides) do
        for _, b in ipairs(wg.bosses or {}) do
            for _, id in ipairs(IM.Drops(wg, b)) do
                list[#list + 1] = { id = id, iid = tonumber(wg.instanceId), npc = b.npcId, boss = b.name, dungeon = Name(wg) }
            end
        end
    end
    return list
end

function IM:LootLook()
    local x = DD:Extras()
    local DG, Gear = E.DungeonGear, E.Gear
    local class = DD.PlayerClass()
    local role = E.Endgame and E.Endgame.Role and E.Endgame:Role()
    if role == "class" then role = nil end
    local wished = Wished()
    local function rec(id) return x and x.items and x.items[id] end
    return {
        slot = function(id)
            local r = rec(id)
            if r and IM.INV_SLOT[r[3]] then return IM.INV_SLOT[r[3]] end
            local inst = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
            if inst then
                local ok, _, _, _, loc = pcall(inst, id)
                if ok then return IM.EQUIP_SLOT[E.Plain(loc) or ""] end
            end
        end,
        usable = function(id)
            local r = rec(id)
            if r and DG then return DG.ClassMayUse(r, class) end
            return nil
        end,
        score = function(id)
            if not (Gear and Gear.Score and class) then return nil end
            local ok, s = pcall(Gear.Score, Gear, DD.Link(id), class, DD.Level(), role)
            return ok and tonumber(s) or nil
        end,
        upgrade = function(id)
            if not (Gear and Gear.Compare) then return nil end
            local ok, r = pcall(Gear.Compare, Gear, DD.Link(id), role)
            return ok and type(r) == "table" and r.gain or nil
        end,
        level = function(id) local r = rec(id); return r and r[2] or nil end,
        wished = function(id) return wished and wished(id) or false end,
    }
end

local function LootRows(g, rows, open)
    local entries = IM:LootEntries(g)
    local ids = {}
    for _, e in ipairs(entries) do ids[#ids + 1] = e.id end
    DD.Request(ids)
    local slots = IM.LootBySlot(entries, IM:LootLook())
    if g then Row(rows, (L["‹ %s: progression tree"]):format(Name(g)), function() open("imtree:" .. g.instanceId) end) end
    Row(rows, g and (L["Loot in %s, slot by slot (best for you first)"]):format(Name(g)) or L["Loot in the dungeons for your level, slot by slot"])
    Row(rows, L["Listed drops from the pack; scores from your class's stat weights."])
    if #slots == 0 then Row(rows, L["No listed drops you could use here."]) return end
    local PR = E.PreRaid
    for _, s in ipairs(slots) do
        Row(rows, E:ThemeText("|cffffd966" .. (PR and PR.SlotName(s.slot) or s.slot) .. "|r"))
        for _, it in ipairs(s.items) do
            local text = ("  %s - %s"):format(ItemName(it.id), g and (it.boss or "?") or ((it.boss or "?") .. ", " .. (it.dungeon or "?")))
            if it.level then text = text .. " " .. (L["(level %d)"]):format(it.level) end
            if it.upgrade then text = text .. " " .. L["upgrade for you"] end
            if it.wished then text = text .. " " .. L["(wishlist)"] end
            local id = it.id
            Row(rows, text, function()
                local DG = E.DungeonGear
                if DG and not DG:IsWished(id) then DG:Add(id); Say((L["%s is on your loot wishlist."]):format(ItemName(id))) end
            end, L["Click to put it on your loot wishlist."])
        end
        if s.more > 0 then Row(rows, "  " .. (L["%d more"]):format(s.more)) end
    end
end

---------------------------------------------------------------------------
-- 8094 Quest-chain explorer
---------------------------------------------------------------------------
-- The chains around a dungeon's quests: { before = { ids }, inside = { ids },
-- after = { ids }, cut }. look = { pre(q), opens(q) } (QuestGraph's). Each
-- quest once; inside wins over before and after. Pure.
function IM.Chains(inside, look, back, forward, max)
    back, forward, max = back or IM.CHAIN_BACK, forward or IM.CHAIN_FORWARD, max or IM.CHAIN_MAX
    local out = { before = {}, inside = {}, after = {}, cut = false }
    local placed = {}
    for _, q in ipairs(inside or {}) do
        q = tonumber(q)
        if q and not placed[q] then placed[q] = "inside"; out.inside[#out.inside + 1] = q end
    end
    local total = #out.inside
    local function walk(key, fn, steps)
        local frontier = {}
        for _, q in ipairs(out.inside) do frontier[#frontier + 1] = q end
        for _ = 1, steps do
            local nextList = {}
            for _, f in ipairs(frontier) do
                for _, p in ipairs(fn(f) or {}) do
                    p = tonumber(p)
                    if p and not placed[p] then
                        if total >= max then out.cut = true; return end
                        placed[p] = key
                        total = total + 1
                        out[key][#out[key] + 1] = p
                        nextList[#nextList + 1] = p
                    end
                end
            end
            frontier = nextList
            if #frontier == 0 then return end
        end
    end
    walk("before", look.pre, back)
    walk("after", look.opens, forward)
    return out
end

local function QuestState(q)
    if E.IsQuestDone and E:IsQuestDone(q) then return "done" end
    local ok, r = pcall(C_QuestLog and C_QuestLog.IsOnQuest or function() return false end, q)
    if ok and E.Plain(r) == true then return "log" end
    return "open"
end
local STATE_WORDS = { done = L["done"], log = L["in your quest log"], open = L["not done"] }

function IM:ChainsFor(g)
    local ids = {}
    for _, q in ipairs(Quests(g)) do ids[#ids + 1] = q.questId end
    local DC = E.DungeonCompanion
    if #ids == 0 and DC and DC.QuestSteps then
        local ok, _, order = pcall(DC.QuestSteps, DC, g)
        if ok then for _, q in ipairs(order or {}) do ids[#ids + 1] = q end end
    end
    local QG = E.QuestGraph
    local look = QG and QG.Look and QG:Look(g) or { pre = function() return {} end, opens = function() return {} end }
    return IM.Chains(ids, look)
end

local function ChainRows(g, rows, open)
    local c = IM:ChainsFor(g)
    Row(rows, (L["‹ %s: progression tree"]):format(Name(g)), function() open("imtree:" .. g.instanceId) end)
    Row(rows, (L["Quest chains around %s"]):format(Name(g)))
    local function section(title, list, empty)
        Row(rows, E:ThemeText("|cffffd966" .. title .. "|r"))
        if #list == 0 then Row(rows, "  " .. empty) end
        for _, q in ipairs(list) do
            local st = QuestState(q)
            local id = q
            Row(rows, "  " .. Mark(st == "done") .. QuestName(q) .. " (" .. STATE_WORDS[st] .. ")",
                function() if E.QuestGraph and E.QuestGraph.Show then E.QuestGraph:Show(id) end end, L["Click for the quest's whole chain."])
        end
    end
    section(L["Before the dungeon"], c.before, L["No quests needed first in our data."])
    section(L["For the dungeon"], c.inside, L["No quests for this dungeon in our data."])
    section(L["After the dungeon"], c.after, L["No follow-up quests in our data."])
    if c.cut then Row(rows, L["More quests link on; open one for its whole chain."]) end
end

---------------------------------------------------------------------------
-- 8095 Route alternatives
---------------------------------------------------------------------------
-- The ways through: { { key, title, bosses = { i }, seconds, timed, note } }.
-- info = { need = { [i] = true } (quests or wishlist), timeline (DungeonIntel's),
-- median (your usual full run) }. Times: your usual order and full clear are
-- from your runs; the others are estimates in proportion. Pure.
function IM.RouteOptions(g, info)
    info = info or {}
    local n = #(g.bosses or {})
    local all = {}
    for i = 1, n do all[i] = i end
    local out = {}
    local function est(list)
        if not info.median or n == 0 then return nil end
        return math.floor(info.median * #list / n + 0.5)
    end
    out[#out + 1] = { key = "full", title = L["Full clear in the usual order"], bosses = all, seconds = info.median, timed = info.median and "runs" or nil, verified = true }
    local wings = IM.Wings(g)
    if #wings > 1 then
        for _, w in ipairs(wings) do
            out[#out + 1] = { key = "wing:" .. (w.wing or ""), title = (L["Only the %s wing"]):format(w.wing or "?"), bosses = w.list,
                seconds = est(w.list), timed = info.median and "estimate" or nil, verified = true,
                when = L["When you only want this wing."] }
        end
    end
    -- 9.0 (9167): the simpler way, from the walkthrough's own marks: only
    -- the bosses its steps don't call optional (and that are for you).
    local required = {}
    if type(info.optional) == "table" then
        for i = 1, n do if not info.optional[i] and not (info.unavailable and info.unavailable[i]) then required[#required + 1] = i end end
        if #required > 0 and #required < n then
            out[#out + 1] = { key = "required", title = L["Only the bosses the walkthrough doesn't call optional (a simpler way)"], bosses = required,
                seconds = est(required), timed = info.median and "estimate" or nil, verified = true,
                when = info.belowLevel and L["Suggested: you're below the walkthrough's level range."]
                    or L["When you have nothing to chase on the optional bosses, or less time."],
                note = L["From the walkthrough's own optional marks."] }
        end
    end
    local need = {}
    for i = 1, n do if info.need and info.need[i] then need[#need + 1] = i end end
    if #need > 0 and #need < n then
        out[#out + 1] = { key = "need", title = L["Only the bosses you need (quests and wishlist)"], bosses = need,
            seconds = est(need), timed = info.median and "estimate" or nil,
            when = L["When you have quests or wishlist drops here."],
            note = L["Bosses on the way may still block the path."] }
    end
    local t = info.timeline
    if t and t.rows then
        local timed = {}
        for _, row in ipairs(t.rows) do if row.median then timed[#timed + 1] = row end end
        if #timed >= 2 then
            table.sort(timed, function(a, b) return a.median < b.median end)
            local order, differs = {}, false
            for k, row in ipairs(timed) do
                order[k] = row.index
                if k > 1 and row.index < timed[k - 1].index then differs = true end
            end
            if differs then
                out[#out + 1] = { key = "usual", title = L["The order you usually take"], bosses = order,
                    seconds = timed[#timed].median, timed = "runs" }
            end
        end
    end
    return out
end

-- Which bosses the walkthrough's steps call optional, and which have no
-- step for you (9162, 9167): { optional = { [i] = true }, unavailable = { [i] = why } }.
-- applies(step) says whether a step is for you. Pure.
function IM.BossMarks(g, applies)
    local optional, unavailable, seen = {}, {}, {}
    for _, s in ipairs(g.steps or {}) do
        local i = type(s) == "table" and s.action == "BOSS" and tonumber(s.bossIndex)
        if i then
            if not applies or applies(s) then
                seen[i] = true
                if s.optional then optional[i] = true else optional[i] = nil end
            elseif not seen[i] then
                unavailable[i] = unavailable[i] or "notyou"
            end
        end
    end
    for i, b in ipairs(g.bosses or {}) do
        if b.unavailable or b.removed then unavailable[i] = "data"; seen[i] = nil
        elseif seen[i] then unavailable[i] = nil
        elseif not unavailable[i] then unavailable[i] = "nostep" end
    end
    return { optional = optional, unavailable = unavailable }
end

function IM:RouteInfo(g)
    local info = { need = {} }
    local marks = IM.BossMarks(g, function(s) return E:IsStepApplicable(s) end)
    info.optional, info.unavailable = marks.optional, marks.unavailable
    local level = DD.Level and DD.Level() or nil
    info.belowLevel = level and tonumber(g.minLevel) and level < tonumber(g.minLevel) or false
    local links = IM.BossLinks(g, Quests(g), Wished())
    for i, link in ipairs(links) do
        local open = false
        for _, q in ipairs(link.quests) do if q.state ~= "done" then open = true end end
        if open or link.wishes > 0 then info.need[i] = true end
    end
    local DI = E.DungeonIntel
    if DI then
        info.median = DI:RunTime(g)
        local names = {}
        for _, b in ipairs(g.bosses or {}) do names[#names + 1] = b.name or "?" end
        info.timeline = DI.Timeline(names, DI.RunsFor(SavedRuns(), g.instanceId, Name(g)))
    end
    return info
end

local function RouteRows(g, rows, open)
    Row(rows, (L["‹ %s: progression tree"]):format(Name(g)), function() open("imtree:" .. g.instanceId) end)
    Row(rows, (L["Ways through %s"]):format(Name(g)))
    for _, o in ipairs(IM.RouteOptions(g, IM:RouteInfo(g))) do
        local names = {}
        for _, i in ipairs(o.bosses) do names[#names + 1] = g.bosses[i] and g.bosses[i].name or "?" end
        local time
        if o.timed == "runs" then time = (L["about %s from your runs"]):format(Format(o.seconds))
        elseif o.timed == "estimate" then time = (L["about %s (%s)"]):format(Format(o.seconds), E:ConfidenceLabel(0.6))
        else time = L["no time yet"] end
        Row(rows, E:ThemeText("|cffffd966" .. o.title .. "|r") .. " - " .. time)
        Row(rows, "  " .. (L["%d bosses: %s"]):format(#o.bosses, table.concat(names, " > ")))
        if o.when then Row(rows, "  " .. o.when) end
        if o.note then Row(rows, "  " .. o.note) end
    end
    Row(rows, L["The usual order comes from the walkthrough; times come from your saved runs."])
end

---------------------------------------------------------------------------
-- 8096 Role library
---------------------------------------------------------------------------
-- One role's documented jobs: { { boss, text } } for a walkthrough, from the
-- pack's role cards, raid tactics and checklists. Pure.
function IM.RoleLines(g, x, role)
    local out = {}
    local cards = x and x.roles and x.roles[tonumber(g.instanceId)]
    for _, b in ipairs(g.bosses or {}) do
        local card = cards and b.npcId and cards[tonumber(b.npcId)]
        local tac = type(b.tactics) == "table" and b.tactics or {}
        local line = (card and card[role]) or tac[role]
        if line then out[#out + 1] = { boss = b.name or "?", text = line } end
        for _, t in ipairs(type(b.checklist) == "table" and b.checklist[role] or {}) do
            out[#out + 1] = { boss = b.name or "?", text = (L["Before the pull: %s"]):format(t) }
        end
    end
    return out
end

-- The library: { { guide, lines } } for each walkthrough with lines for the role. Pure.
function IM.RoleLibrary(guides, x, role)
    local out = {}
    for _, g in ipairs(guides or {}) do
        local lines = IM.RoleLines(g, x, role)
        if #lines > 0 then out[#out + 1] = { guide = g, lines = lines } end
    end
    return out
end

local function SortedGuides()
    local list = {}
    for _, g in pairs(DD:Walkthroughs()) do list[#list + 1] = g end
    table.sort(list, function(a, b)
        local ra, rb = IsRaid(a), IsRaid(b)
        if ra ~= rb then return not ra end
        local la, lb = tonumber(a.minLevel) or 99, tonumber(b.minLevel) or 99
        if la ~= lb then return la < lb end
        return Name(a) < Name(b)
    end)
    return list
end

local function RoleRows(role, g, rows, open)
    role = DD.ROLES[role] and role or DD:Role()
    local x = DD:Extras(true)
    for _, r in ipairs(IM.ROLES) do
        local rr = r
        Row(rows, (r == role and "> " or "  ") .. (L["Role: %s"]):format(DD.ROLE_NAMES[r]), function() open("imroles:" .. rr .. (g and (":" .. g.instanceId) or "")) end)
    end
    Row(rows, (L["What a %s does, boss by boss (only what the walkthroughs document)"]):format(DD.ROLE_NAMES[role]))
    if role == "tank" and not g then
        for _, line in ipairs(x and x.tankGeneral or {}) do Row(rows, "  " .. line) end
    end
    local lib = IM.RoleLibrary(g and { g } or SortedGuides(), x, role)
    if #lib == 0 then Row(rows, L["Nothing documented for this role here yet."]) end
    for _, entry in ipairs(lib) do
        local eg = entry.guide
        Row(rows, E:ThemeText("|cffffd966" .. Name(eg) .. "|r"), function() open("imtree:" .. eg.instanceId) end)
        for _, l in ipairs(entry.lines) do Row(rows, ("  %s: %s"):format(l.boss, l.text)) end
    end
end

---------------------------------------------------------------------------
-- 8097 Supply scenarios
---------------------------------------------------------------------------
-- One raid's supply list for a role: { { id, n, have, why, src } }. Pure on
-- the pack's entry (have(id) -> count or nil).
function IM.SupplyList(entry, role, have, forRoles)
    local out = {}
    local roles = IM.PACK_ROLES[role] or { [role] = true }
    for _, row in ipairs(type(entry) == "table" and entry.items or {}) do
        if type(row) == "table" and tonumber(row.id) and (not forRoles or forRoles(row, roles)) then
            out[#out + 1] = { id = row.id, n = tonumber(row.n) or 1, have = have and have(row.id) or nil, why = row.why, src = row.src }
        end
    end
    return out
end

-- Totals: { kinds, units, missing, unknown }. Pure.
function IM.SupplyTotals(list)
    local t = { kinds = 0, units = 0, missing = 0, unknown = 0 }
    for _, r in ipairs(list or {}) do
        t.kinds, t.units = t.kinds + 1, t.units + r.n
        if r.have == nil then t.unknown = t.unknown + 1
        else t.missing = t.missing + math.max(0, r.n - r.have) end
    end
    return t
end

-- Two lists side by side: { { id, a, b, have } } (a, b: counts or nil),
-- shared first, then only a, then only b. Pure.
function IM.CompareSupplies(a, b)
    local rows, byId = {}, {}
    local function put(list, side)
        for _, r in ipairs(list or {}) do
            local row = byId[r.id]
            if not row then row = { id = r.id, have = r.have }; byId[r.id] = row; rows[#rows + 1] = row end
            row[side] = (row[side] or 0) + r.n
        end
    end
    put(a, "a"); put(b, "b")
    local function rank(r) if r.a and r.b then return 1 elseif r.a then return 2 end return 3 end
    table.sort(rows, function(x, y)
        if rank(x) ~= rank(y) then return rank(x) < rank(y) end
        return x.id < y.id
    end)
    return rows
end

-- Is a supply row for one of these roles ({ [role] = true })? No roles: everyone. Pure.
function IM.ForRoles(row, roles)
    local CP = E.Consumables
    if CP and CP.ForRoles then return CP.ForRoles(row, roles) end
    if type(row.roles) ~= "table" or #row.roles == 0 then return true end
    for _, r in ipairs(row.roles) do if roles[r] then return true end end
    return false
end
local function ForRoles() return IM.ForRoles end

-- Raids with a supply list: { { guide, entry } }.
function IM:SupplyRaids()
    if E.LoadEndgame then pcall(E.LoadEndgame, E) end
    local data = E.PackData and E:PackData("consumables") or {}
    local out = {}
    for _, g in ipairs(SortedGuides()) do
        local entry = g.id and data[g.id]
        if type(entry) == "table" then out[#out + 1] = { guide = g, entry = entry } end
    end
    return out
end

local function SupplyRows(a, b, rows, open)
    local role = DD:Role()
    local raids = IM:SupplyRaids()
    local byIid = {}
    for _, r in ipairs(raids) do byIid[tonumber(r.guide.instanceId)] = r end
    if #raids == 0 then Row(rows, L["The raid supply lists come with the Endgame pack."]) return end
    local ra, rb = a and byIid[a], b and byIid[b]
    if ra and rb then
        Row(rows, L["‹ All raid supply lists"], function() open("imsupplies") end)
        Row(rows, (L["%s compared with %s (%s)"]):format(Name(ra.guide), Name(rb.guide), DD.ROLE_NAMES[role]))
        local la, lb = IM.SupplyList(ra.entry, role, Have, ForRoles()), IM.SupplyList(rb.entry, role, Have, ForRoles())
        for _, r in ipairs(IM.CompareSupplies(la, lb)) do
            local text = ("%s: %s / %s"):format(ItemName(r.id), r.a and tostring(r.a) or "-", r.b and tostring(r.b) or "-")
            if r.have then text = text .. " " .. (L["(you have %d)"]):format(r.have) end
            Row(rows, "  " .. Mark(r.have ~= nil and r.have >= math.max(r.a or 0, r.b or 0)) .. text)
        end
        Row(rows, L["Counts are the pack's suggestion for one raid night."])
        return
    end
    Row(rows, (L["Raid supplies for a %s, raid by raid"]):format(DD.ROLE_NAMES[role]))
    Row(rows, ra and (L["Pick a second raid to compare with %s."]):format(Name(ra.guide)) or L["Pick a raid, then a second one to compare."])
    for _, r in ipairs(raids) do
        local t = IM.SupplyTotals(IM.SupplyList(r.entry, role, Have, ForRoles()))
        local id = tonumber(r.guide.instanceId)
        local text = (L["%s: %d kinds, %d in all, %d still to get"]):format(Name(r.guide), t.kinds, t.units, t.missing)
        if ra == r then text = "> " .. text end
        Row(rows, text, function()
            if ra and ra ~= r then open("imsupplies:" .. a .. ":" .. id) else open("imsupplies:" .. id) end
        end)
    end
end

---------------------------------------------------------------------------
-- 8099 Mastery
---------------------------------------------------------------------------
IM.WEIGHTS = { bosses = 50, quests = 25, learned = 15, full = 10 }

-- facts = { bosses, killed, quests (total), questsDone, learned, full }.
-- Returns 0..100 and a word. Parts with nothing to count are left out. Pure.
function IM.MasteryScore(f)
    local got, max = 0, 0
    local function part(w, have, total)
        if (total or 0) <= 0 then return end
        got, max = got + w * math.min(1, (have or 0) / total), max + w
    end
    part(IM.WEIGHTS.bosses, f.killed, f.bosses)
    part(IM.WEIGHTS.quests, f.questsDone, f.quests)
    part(IM.WEIGHTS.learned, f.learned, f.bosses)
    part(IM.WEIGHTS.full, f.full and 1 or 0, (f.bosses or 0) > 0 and 1 or 0)
    local score = max > 0 and math.floor(got * 100 / max + 0.5) or 0
    local word
    if score >= 100 then word = L["mastered"] elseif score >= 60 then word = L["seasoned"]
    elseif score > 0 then word = L["learning"] else word = L["not started"] end
    return score, word
end

function IM:MasteryFacts(g)
    local iid, runs, re, journal = tonumber(g.instanceId), SavedRuns(), RaidEntry(g), IM.Journal(false)
    local f = { bosses = #(g.bosses or {}), killed = 0, learned = 0, quests = 0, questsDone = 0, full = false }
    for _, b in ipairs(g.bosses or {}) do
        if IM.Kills(b, iid, runs, re, journal) > 0 then f.killed = f.killed + 1 end
        if self:IsLearned(iid, b) then f.learned = f.learned + 1 end
    end
    for _, q in ipairs(Quests(g)) do
        f.quests = f.quests + 1
        if q.state == "done" then f.questsDone = f.questsDone + 1 end
    end
    for _, e in ipairs(SavedRuns()) do
        if type(e) == "table" and e.full and tonumber(e.instanceId) == iid then f.full = true end
    end
    if not f.full and f.bosses > 0 and f.killed == f.bosses and IsRaid(g) then f.full = true end
    return f
end

local function MasteryRows(g, rows, open)
    if g then
        local f = IM:MasteryFacts(g)
        local score, word = IM.MasteryScore(f)
        Row(rows, L["‹ Instance mastery"], function() open("immastery") end)
        Row(rows, (L["%s: %d%% (%s)"]):format(Name(g), score, word))
        Row(rows, "  " .. Mark(f.killed >= f.bosses) .. (L["Bosses killed: %d of %d"]):format(f.killed, f.bosses), function() open("imtree:" .. g.instanceId) end)
        if f.quests > 0 then Row(rows, "  " .. Mark(f.questsDone >= f.quests) .. (L["Quests done: %d of %d"]):format(f.questsDone, f.quests), function() open("imquests:" .. g.instanceId) end) end
        Row(rows, "  " .. Mark(f.learned >= f.bosses) .. (L["Bosses learned: %d of %d"]):format(f.learned, f.bosses), function() open("imlearn:" .. g.instanceId .. ":1") end)
        Row(rows, "  " .. Mark(f.full) .. L["A full clear"])
        Row(rows, L["Kills come from your saved runs, the raid journal and the encounter journal."])
        return
    end
    Row(rows, L["Instance mastery: every dungeon and raid"])
    local any = false
    for _, wg in ipairs(SortedGuides()) do
        any = true
        local score, word = IM.MasteryScore(IM:MasteryFacts(wg))
        local id = wg.instanceId
        Row(rows, (L["%s: %d%% (%s)"]):format(Name(wg), score, word), function() open("immastery:" .. id) end)
    end
    if not any then Row(rows, L["The dungeon walkthroughs come with the Dungeons and classes pack."]) end
end

---------------------------------------------------------------------------
-- 8100 Raid preparation tree
---------------------------------------------------------------------------
-- The tree: { { depth, text, ok, page } }. f = { raid, attune = { { title,
-- done, open = { quest titles } } }, needs = { text }, ilvl, ilvlTo, resist =
-- { text }, fire, wishes, supplies = { { id, n, have, why, src } }, name(id) }. Pure.
function IM.RaidPrepTree(f)
    local out = {}
    local function add(depth, text, ok, page) out[#out + 1] = { depth = depth, text = text, ok = ok, page = page } end
    add(0, L["Getting in"])
    if #(f.attune or {}) == 0 and #(f.needs or {}) == 0 then add(1, L["No attunement or key in our data for this raid."], nil) end
    for _, a in ipairs(f.attune or {}) do
        add(1, (L["Attunement: %s"]):format(a.title or "?"), a.done == true)
        for _, q in ipairs(a.open or {}) do add(2, (L["Hand in: %s"]):format(q), false) end
    end
    for _, n in ipairs(f.needs or {}) do add(1, (L["The walkthrough says: %s"]):format(n), nil) end
    add(0, L["Equipment"])
    if f.ilvl then
        add(1, (L["Your gear averages item level %d (raid ready around %d)."]):format(math.floor(f.ilvl + 0.5), f.ilvlTo or 63), f.ilvl >= (f.ilvlTo or 63) - 3, "preraid")
    else
        add(1, L["Your gear level shows once the game has your items."], nil)
    end
    for _, t in ipairs(f.resist or {}) do add(1, (L["The walkthrough says: %s"]):format(t), nil) end
    if f.fire then add(1, (L["Fire resistance: %d"]):format(f.fire), f.fire >= 50) end
    if (f.wishes or 0) > 0 then add(1, (L["%d drops here are on your wishlist"]):format(f.wishes), nil) end
    add(0, L["Supplies for one raid night"])
    if #(f.supplies or {}) == 0 then add(1, L["No supply list for this raid and role."], nil) end
    local name = f.name or function(id) return "#" .. tostring(id) end
    for _, r in ipairs(f.supplies or {}) do
        local count = r.have and ("%d/%d"):format(r.have, r.n) or ("?/%d"):format(r.n)
        add(1, ("%s %s"):format(count, name(r.id)) .. (r.why and (", " .. r.why) or ""), r.have ~= nil and r.have >= r.n)
        if r.src and not (r.have and r.have >= r.n) then add(2, (L["Where to get it: %s"]):format(r.src), nil) end
    end
    return out
end

-- An attunement's hand-ins still to do (titles), from its own steps.
local function OpenHandIns(ag)
    local out = {}
    for _, s in ipairs(ag.steps or {}) do
        if #out >= IM.ATTUNE_STEPS then break end
        if type(s) == "table" and s.action == "TURNIN" and s.questId and E:IsStepApplicable(s) and not (E.IsQuestDone and E:IsQuestDone(s.questId)) then
            out[#out + 1] = QuestName(s.questId)
        end
    end
    return out
end

local RESIST_WORDS = { "resist" }
function IM:RaidPrepFacts(g)
    local f = { raid = Name(g), attune = {}, resist = {}, name = ItemName }
    local RJ, RR = E.RaidJournal, E.RaidReady
    if RJ then f.needs = RJ.Needs(g) end
    if RR and RR.EndgameGuides then
        local ok, eg = pcall(RR.EndgameGuides, RR)
        local want = Lower(Name(g)):gsub("^the ", "")
        for _, ag in ipairs(ok and eg and eg.attune or {}) do
            if want ~= "" and Lower(ag.title):find(want, 1, true) then
                local done = RR:Finished(ag)
                f.attune[#f.attune + 1] = { title = ag.title, done = done, open = done and {} or OpenHandIns(ag) }
            end
        end
    end
    if RR then
        local ok, avg = pcall(RR.AverageItemLevel, RR)
        f.ilvl, f.ilvlTo = ok and avg or nil, RR.ILVL_TO
    end
    for _, t in ipairs(g.tips or {}) do
        local text = type(t) == "table" and t.text or t
        for _, w in ipairs(RESIST_WORDS) do
            if Lower(text):find(w, 1, true) then
                f.resist[#f.resist + 1] = text
                if Lower(text):find("fire", 1, true) and RR and RR.FireResistance then
                    local ok, fire = pcall(RR.FireResistance, RR)
                    if ok then f.fire = tonumber(fire) end
                end
                break
            end
        end
    end
    local wished = Wished()
    if wished then
        f.wishes = 0
        for _, b in ipairs(g.bosses or {}) do
            for _, id in ipairs(IM.Drops(g, b)) do if wished(id) then f.wishes = f.wishes + 1 end end
        end
    end
    local data = g.id and E.PackData and E:PackData("consumables")[g.id]
    f.supplies = IM.SupplyList(data, DD:Role(), Have, ForRoles())
    return f
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local function GuideFromPage(page, prefix)
    local iid = tonumber(tostring(page):match("^" .. prefix .. ":(%d+)"))
    return iid and DD:Walkthroughs()[iid] or nil
end

local function Picker(rows, open, prefix, title, filter)
    Row(rows, title)
    local any = false
    for _, g in ipairs(SortedGuides()) do
        if not filter or filter(g) then
            any = true
            local id = g.instanceId
            Row(rows, "  " .. Name(g) .. (IsRaid(g) and (" " .. L["(raid)"]) or ""), function() open(prefix .. ":" .. id) end)
        end
    end
    if not any then Row(rows, L["The dungeon walkthroughs come with the Dungeons and classes pack."]) end
end

IM.GuideFromPage, IM.Picker, IM.Row, IM.Name = GuideFromPage, Picker, Row, Name

E.ActivityPages.imtree = function(page, rows, open)
    DD:Extras(true)
    local g = GuideFromPage(page, "imtree")
    if not g then return Picker(rows, open, "imtree", L["Progression tree: pick a dungeon or raid"]) end
    Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. g.instanceId) end)
    Row(rows, (L["Progression tree: %s"]):format(Name(g)))
    TreeRows(IM.Tree(g, IM:TreeState(g)), rows, open)
    local iid = g.instanceId
    Row(rows, L["Ways through it"], function() open("imroutes:" .. iid) end)
    Row(rows, L["Loot, slot by slot"], function() open("imloot:" .. iid) end)
    Row(rows, L["Your mastery here"], function() open("immastery:" .. iid) end)
    if IsRaid(g) then Row(rows, L["Raid preparation tree"], function() open("imraidprep:" .. iid) end) end
end

E.ActivityPages.imlearn = function(page, rows, open)
    local iid, i, stage = tostring(page):match("^imlearn:(%d+):(%d+):?(%d*)")
    local g = iid and DD:Walkthroughs()[tonumber(iid)]
    i = tonumber(i)
    if not (g and i and g.bosses and g.bosses[i]) then
        return Picker(rows, open, "imtree", L["Learning mode: pick a dungeon or raid, then a boss"])
    end
    LearnRows(g, i, tonumber(stage) or 1, rows, open)
end

E.ActivityPages.imloot = function(page, rows, open)
    DD:Extras(true)
    LootRows(GuideFromPage(page, "imloot"), rows, open)
end

E.ActivityPages.imquests = function(page, rows, open)
    local g = GuideFromPage(page, "imquests")
    if not g then return Picker(rows, open, "imquests", L["Quest chains: pick a dungeon or raid"]) end
    ChainRows(g, rows, open)
end

E.ActivityPages.imroutes = function(page, rows, open)
    DD:Extras(true)
    local g = GuideFromPage(page, "imroutes")
    if not g then return Picker(rows, open, "imroutes", L["Ways through: pick a dungeon or raid"]) end
    RouteRows(g, rows, open)
end

E.ActivityPages.imroles = function(page, rows, open)
    local role, iid = tostring(page):match("^imroles:?(%a*):?(%d*)")
    RoleRows(role, iid and DD:Walkthroughs()[tonumber(iid)], rows, open)
end

E.ActivityPages.imsupplies = function(page, rows, open)
    local a, b = tostring(page):match("^imsupplies:?(%d*):?(%d*)")
    SupplyRows(tonumber(a), tonumber(b), rows, open)
end

E.ActivityPages.immastery = function(page, rows, open)
    MasteryRows(GuideFromPage(page, "immastery"), rows, open)
end

E.ActivityPages.imjournal = function(page, rows, open)
    Row(rows, L["Encounter journal (learned from your play)"])
    if not JournalOn() then
        Row(rows, L["The journal is off. Click to note your pulls from now on."], function() E:SetSetting("encounterJournal", true); open("imjournal") end)
    end
    local store = IM.Journal(false) or {}
    local list = {}
    for _, e in pairs(store) do if type(e) == "table" then list[#list + 1] = e end end
    table.sort(list, function(a, b) return (a.at or 0) > (b.at or 0) end)
    if #list == 0 then Row(rows, L["Nothing noted yet."]) end
    for _, e in ipairs(list) do
        Row(rows, E:ThemeText("|cffffd966" .. (e.name or "?") .. "|r") .. (e.instance and (" - " .. e.instance) or ""))
        for _, line in ipairs(IM.JournalLines(e)) do Row(rows, "  " .. line) end
    end
    if JournalOn() then Row(rows, L["Forget the journal: /ag instance journal clear"]) end
end

E.ActivityPages.imraidprep = function(page, rows, open)
    DD:Extras(true)
    if E.LoadEndgame then pcall(E.LoadEndgame, E) end
    local g = GuideFromPage(page, "imraidprep")
    if not (g and IsRaid(g)) then return Picker(rows, open, "imraidprep", L["Raid preparation tree: pick a raid"], IsRaid) end
    Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. g.instanceId) end)
    Row(rows, (L["Raid preparation tree: %s (%s)"]):format(Name(g), DD.ROLE_NAMES[DD:Role()]))
    TreeRows(IM.RaidPrepTree(IM:RaidPrepFacts(g)), rows, open)
    Row(rows, L["Compare with another raid's supplies"], function() open("imsupplies:" .. g.instanceId) end)
end

-- Links on the instance knowledge center page (DungeonIntel calls this).
function IM:InstanceRows(g, rows, open)
    local iid = g.instanceId
    Row(rows, L["Mastery"])
    Row(rows, "  " .. L["Progression tree"], function() open("imtree:" .. iid) end)
    Row(rows, "  " .. L["Learn the bosses, a stage at a time"], function() open("imlearn:" .. iid .. ":1") end)
    Row(rows, "  " .. L["Quest chains before and after"], function() open("imquests:" .. iid) end)
    Row(rows, "  " .. L["Ways through it"], function() open("imroutes:" .. iid) end)
    Row(rows, "  " .. L["Loot, slot by slot"], function() open("imloot:" .. iid) end)
    Row(rows, "  " .. (L["Role library: %s"]):format(DD.ROLE_NAMES[DD:Role()]), function() open("imroles:" .. DD:Role() .. ":" .. iid) end)
    if IsRaid(g) then Row(rows, "  " .. L["Raid preparation tree"], function() open("imraidprep:" .. iid) end) end
    Row(rows, "  " .. L["Your mastery here"], function() open("immastery:" .. iid) end)
end

---------------------------------------------------------------------------
-- /ag instance <word> (DungeonIntel hands these here)
---------------------------------------------------------------------------
IM.COMMANDS = IM.COMMANDS or {}
IM.WORDS = { tree = "imtree", learn = "imlearn", loot = "imloot", quests = "imquests", routes = "imroutes",
    roles = "imroles", supplies = "imsupplies", journal = "imjournal", mastery = "immastery", raidprep = "imraidprep" }

-- Returns true when the word was one of ours.
function IM:Command(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = Lower(word)
    -- 9.0: words with their own argument (InstanceRoutes.lua).
    if IM.COMMANDS[word] then
        DD:Extras(true)
        IM.COMMANDS[word](Trim(arg))
        return true
    end
    local base = IM.WORDS[word]
    if not base then return false end
    DD:Extras(true)
    arg = Trim(arg)
    if word == "journal" then
        local a = Lower(arg)
        if a == "on" or a == "off" then
            E:SetSetting("encounterJournal", a == "on")
            Say(a == "on" and L["the encounter journal now notes your pulls."] or L["the encounter journal is off."])
            return true
        elseif a == "clear" then
            if AetherGuideCharDB then AetherGuideCharDB.encounterObservations = {} end
            Say(L["the encounter journal is empty."])
            return true
        end
        Open(base)
        return true
    elseif word == "learn" then
        local DP = E.DungeonPrep
        local g, i
        if DP and DP.FindBoss then g, i = DP.FindBoss(arg) end
        if not g then
            Say(arg ~= "" and (L["no boss called %s in the walkthroughs."]):format(arg) or L["which boss? Type /ag instance learn <boss>."])
            return true
        end
        Open("imlearn:" .. g.instanceId .. ":" .. i)
        return true
    elseif word == "roles" then
        local r, d = arg:match("^(%S*)%s*(.-)$")
        r = Lower(r)
        if r == "dps" or r == "dd" then r = "damage" end
        if not DD.ROLES[r] then d, r = arg, DD:Role() end
        local g = Trim(d) ~= "" and Guide(d) or nil
        if Trim(d) ~= "" and not g then Say((L["no dungeon called %s."]):format(Trim(d))) return true end
        Open("imroles:" .. r .. (g and (":" .. g.instanceId) or ""))
        return true
    elseif word == "supplies" then
        local raids = IM:SupplyRaids()
        local a, b
        for w in Lower(arg):gmatch("%S+") do
            if w ~= "the" then
                for _, r in ipairs(raids) do
                    local id = tonumber(r.guide.instanceId)
                    if Lower(Name(r.guide)):find(w, 1, true) and id ~= a and id ~= b then
                        if not a then a = id elseif not b then b = id end
                        break
                    end
                end
            end
        end
        Open("imsupplies" .. (a and (":" .. a) or "") .. (b and (":" .. b) or ""))
        return true
    elseif word == "loot" and arg == "" and not DD:Current() then
        Open("imloot")
        return true
    end
    local g = Guide(arg)
    if arg ~= "" and not g then Say((L["no dungeon called %s."]):format(arg)) return true end
    if word == "raidprep" and g and not IsRaid(g) then Say((L["%s isn't a raid."]):format(Name(g))) return true end
    Open(g and (base .. ":" .. g.instanceId) or base)
    return true
end

---------------------------------------------------------------------------
-- Home section 89: the next boss to learn where you are
---------------------------------------------------------------------------
function IM.HomeItems()
    local g = DD:Current()
    if not g or not g.bosses then return {} end
    for i, b in ipairs(g.bosses) do
        if not DownNow(g, i) and not IM:IsLearned(tonumber(g.instanceId), b) then
            local iid = g.instanceId
            return { { text = (L["Learn %s, the basics first"]):format(b.name or "?"),
                click = function() Open("imlearn:" .. iid .. ":" .. i) end } }
        end
    end
    return {}
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "instanceMastery", order = 89, head = L["Instance mastery"], items = function() return IM.HomeItems() end })
end
